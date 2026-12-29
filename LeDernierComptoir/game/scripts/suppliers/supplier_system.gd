class_name SupplierSystem
extends SimSystem

const REPORT_WINDOW_SEC: float = 60.0

var _rng := RandomNumberGenerator.new()
var _errors: Dictionary = {}
var _orders: Dictionary = {}
var _history: Dictionary = {}
var _claims: Dictionary = {}
var _next_order: int = 1
var _clock: float = 0.0
var _last_reorder_day: int = 0
var _catalog: Node
var _inventory: InventorySystem
var _economy: EconomySystem
var _upgrades: UpgradeSystem


func _data() -> Node:
	if _catalog == null:
		_catalog = get_data_loader()
	return _catalog


func get_system_id() -> String:
	return "suppliers"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_ORDER_SUPPLIER, CommandTypes.CMD_REPORT_DISCREPANCY]


func setup() -> void:
	_catalog = get_data_loader()
	_inventory = root.get_system("inventory") as InventorySystem
	_economy = root.get_system("economy") as EconomySystem
	_upgrades = root.get_system("upgrades") as UpgradeSystem
	_orders.clear()
	_history.clear()
	_claims.clear()
	_next_order = 1
	_clock = 0.0
	_last_reorder_day = 0
	_rng.randomize()
	_errors.clear()
	# Les erreurs sont à la racine du catalogue, hors des fiches fournisseurs.
	for entry: Dictionary in _data()._get_root("suppliers").get("delivery_error_types", []):
		_errors[entry.id] = entry
	var bus: Node = get_event_bus()
	if bus != null and not bus.day_started.is_connected(_on_day_started):
		bus.day_started.connect(_on_day_started)


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if cmd_type not in get_handled_commands():
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	if cmd_type == CommandTypes.CMD_ORDER_SUPPLIER:
		return place_order(payload.supplier_id, payload.items)
	var order: Dictionary = _history.get(payload.order_id, {})
	if order.has("delivered"):
		for id: String in payload.counted.keys() + order.delivered.keys():
			if payload.counted.get(id, 0) != order.delivered.get(id, 0):
				return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	return report_discrepancy(payload.order_id)



func get_pending_orders() -> Array[Dictionary]:
	var orders: Array[Dictionary] = []
	for order: Dictionary in _orders.values():
		var copy: Dictionary = order.duplicate(true)
		copy.eta_sec = maxf(0.0, order.due_sec - _clock)
		orders.append(copy)
	return orders


func get_order_history() -> Array[Dictionary]:
	var history: Array[Dictionary] = []
	history.assign(_history.values().duplicate(true))
	return history


func _crate_cost(id: String) -> float:
	var product: Dictionary = _data().get_product(id)
	return GameConstants.round_money(product.wholesale_price * product.crate_qty)


func place_order(supplier_id: String, items: Dictionary) -> Dictionary:
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if _inventory == null or _economy == null or not _errors.has("late"):
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var supplier: Dictionary = _data().get_supplier(supplier_id)
	if supplier.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	var check: Dictionary = CommandTypes.validate_payload(CommandTypes.CMD_ORDER_SUPPLIER,
			{"supplier_id": supplier_id, "items": items})
	if not check.ok:
		return check
	var crates: Dictionary = {}
	var count: int = 0
	var cost: float = 0.0
	for id: String in items:
		if id not in supplier.product_ids or _data().get_product(id).is_empty():
			return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
		if items[id] > 0:
			crates[id] = items[id]
			count += items[id]
			cost += _crate_cost(id) * items[id]
	if count < supplier.min_order_qty:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	# Même ordre de tirage et de déchargement après le tri des clés par JSON.
	crates.sort()
	var fee: float = supplier.delivery_fee
	var eta: float = supplier.lead_time_sec
	if _upgrades != null:
		fee = GameConstants.round_money(fee * _upgrades.get_modifier("delivery_fee_mult"))
		eta /= _upgrades.get_modifier("delivery_speed_mult")
	var total: float = GameConstants.round_money(cost + fee)
	var order_id: String = "order_%d" % _next_order
	var payment: Dictionary = _economy.debit(total, "supplier",
			{"supplier_id": supplier_id, "order_id": order_id, "delivery_fee": fee})
	if not payment.ok:
		return payment
	var probability: float = supplier.error_probability
	var narrative: Node = root.get_system("narrative")
	if supplier_id == "messageries_loirette" and narrative != null \
			and narrative.has_method("get_relationship") and narrative.get_relationship("luc") >= 75:
		probability *= 0.5
	var late: Dictionary = _errors.late
	var delay: float = 0.0
	if _rng.randf() < probability * late.weight:
		delay = eta * (late.effects.lead_time_mult - 1.0)
		eta += delay
	var order: Dictionary = {"order_id": order_id, "supplier_id": supplier_id, "items": crates,
			"total": total, "delivery_fee": fee, "eta_sec": eta, "due_sec": _clock + eta,
			"delay_sec": delay, "error_probability": probability}
	return _commit({"placed": order, "next_order": _next_order + 1},
			{"order_id": order_id, "total": total, "eta_sec": eta})


func _arrival_error(order: Dictionary) -> String:
	if order.delay_sec > 0.0:
		return "late"
	# Tirage conditionnel après exclusion du retard, déjà tiré à la commande.
	var roll: float = _rng.randf() * (1.0 - order.error_probability * _errors.late.weight)
	for id: String in _errors:
		if id != "late":
			roll -= order.error_probability * _errors[id].weight
			if roll < 0.0:
				return id
	return ""


func _manifest(order: Dictionary) -> Array[String]:
	var products: Array[String] = []
	for id: String in order.items:
		for i: int in range(order.items[id]):
			products.append(id)
	order["error_type"] = _arrival_error(order)
	order["refund"] = 0.0
	order["reported"] = false
	if order.error_type in ["", "late"]:
		return products
	var index: int = _rng.randi_range(0, products.size() - 1)
	var original: String = products[index]
	order["affected_product"] = original
	var effects: Dictionary = _errors[order.error_type].effects
	if effects.get("swap_crates", 0) > 0:
		var choices: Array = _data().get_supplier(order.supplier_id).product_ids.duplicate()
		choices.erase(original)
		products[index] = choices[_rng.randi_range(0, choices.size() - 1)]
		order["refund"] = _crate_cost(original)
	elif effects.crate_delta < 0:
		products.remove_at(index)
		order["refund"] = _crate_cost(original)
	else:
		products.append(original)
	order["report_until"] = _clock + REPORT_WINDOW_SEC
	return products


func _drop_position(slot: int) -> Vector3:
	# Neuf cartons par couche, empilés à partir du point de livraison.
	var offset: Vector3 = Vector3(slot % 3, 0, floori(slot / 3.0) % 3) * GameConstants.CELL_SIZE
	return GameConstants.DELIVERY_DROP_POINT + offset + Vector3.UP * 0.25 * floori(slot / 9.0)


func _deliver(pending: Dictionary) -> void:
	var order: Dictionary = pending.duplicate(true)
	var products: Array[String] = _manifest(order)
	var occupied: Dictionary = {}
	for crate: Dictionary in _inventory.get_crates():
		occupied[crate.position] = true
	var slot: int = 0
	var ids: Array[String] = []
	var counted: Dictionary = {}
	for id: String in products:
		while occupied.has(_drop_position(slot)):
			slot += 1
		ids.append(_inventory.add_crate(order.order_id, id, _data().get_product(id).crate_qty, _drop_position(slot)))
		counted[id] = counted.get(id, 0) + 1
		slot += 1
	order["crate_ids"] = ids
	order["delivered"] = counted
	order["eta_sec"] = 0.0
	_commit({"arrived": order})
	if _upgrades != null and _upgrades.has_flag("auto_delivery"):
		# Le carton en trop reste disponible au retour pendant la réclamation.
		for id: String in ids:
			if order.error_type != "surplus_crate" or id != ids.back():
				_inventory.unpack_crate(id, 0)


func report_discrepancy(order_id: String) -> Dictionary:
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if not _history.has(order_id) and not _orders.has(order_id):
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	var order: Dictionary = _history.get(order_id, {})
	if order.get("reported", false):
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	if not _claims.has(order_id) or _clock >= _claims[order_id]:
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	if order.error_type == "surplus_crate":
		if not _inventory.remove_crate(order.crate_ids.back()):
			return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
		_economy.change_reputation(_errors.surplus_crate.effects.return_reputation, "supplier")
	else:
		var credit: Dictionary = _economy.credit(order.refund, "refund", {"order_id": order_id, "tx_id": "refund_" + order_id})
		if not credit.ok:
			return credit
	return _commit({"reported": order_id, "refund": order.refund}, {"refund": order.refund})


func tick(delta: float) -> void:
	if not root.is_authority() or delta <= 0.0:
		return
	var cycle: Node = root.get_system("day_cycle")
	if cycle != null and cycle.get_phase() == GameConstants.PHASE_SUMMARY:
		return
	if cycle != null and cycle.get_day() > _last_reorder_day:
		_on_day_started(cycle.get_day())
	if _orders.is_empty() and _claims.is_empty():
		return
	_commit({"clock": _clock + delta})
	for id: String in _claims.keys():
		if _clock + 0.000001 >= _claims[id]:
			if _history[id].error_type == "surplus_crate":
				_economy.change_reputation(_errors.surplus_crate.effects.keep_reputation, "supplier")
			_commit({"expired": id})
	for order: Dictionary in _orders.values():
		if _clock + 0.000001 >= order.due_sec:
			_deliver(order)


func _on_day_started(day: int) -> void:
	if not root.is_authority() or day <= _last_reorder_day:
		return
	_commit({"reorder_day": day})
	if _upgrades == null or not _upgrades.has_flag("auto_reorder") or _inventory == null:
		return
	for supplier: Dictionary in _data().get_all_suppliers():
		var items: Dictionary = {}
		var count: int = 0
		for id: String in supplier.product_ids:
			var threshold: int = _inventory.get_reorder_threshold(id)
			if threshold <= 0:
				continue
			var stock: int = _inventory.get_total(id) + _inventory.get_quantity(id, GameConstants.LOCATION_CRATE)
			var units: int = _data().get_product(id).crate_qty
			for pending: Dictionary in _orders.values():
				stock += pending.items.get(id, 0) * units
			if stock <= threshold:
				items[id] = floori((threshold - stock) / float(units)) + 1
				count += items[id]
		if count > 0:
			items[items.keys()[0]] += maxi(0, supplier.min_order_qty - count)
			place_order(supplier.id, items)


func _commit(delta: Dictionary, data: Dictionary = {}) -> Dictionary:
	_update(delta)
	var revision: int = publish_delta(delta)
	_notify(delta)
	return CommandTypes.make_result(true, GameConstants.OK, data, revision)


func apply_delta(delta: Dictionary) -> void:
	_update(delta)
	_notify(delta)


func _update(delta: Dictionary) -> void:
	if delta.has("clock"):
		_clock = delta.clock
	if delta.has("reorder_day"):
		_last_reorder_day = int(delta.reorder_day)
	if delta.has("placed"):
		_orders[delta.placed.order_id] = delta.placed.duplicate(true)
		_next_order = int(delta.next_order)
	if delta.has("arrived"):
		var order: Dictionary = delta.arrived.duplicate(true)
		_orders.erase(order.order_id)
		_history[order.order_id] = order
		if order.has("report_until"):
			_claims[order.order_id] = order.report_until
	if delta.has("reported"):
		_history[delta.reported].reported = true
		_claims.erase(delta.reported)
	if delta.has("expired"):
		_history[delta.expired]["expired"] = true
		_claims.erase(delta.expired)


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	if delta.has("placed"):
		var order: Dictionary = delta.placed
		bus.supplier_order_placed.emit(order.duplicate(true))
		bus.delivery_scheduled.emit(order.order_id, order.eta_sec)
		if order.delay_sec > 0.0:
			bus.delivery_delayed.emit(order.order_id, order.delay_sec)
	if delta.has("arrived"):
		var ids: Array[String] = []
		ids.assign(delta.arrived.crate_ids)
		bus.delivery_arrived.emit(delta.arrived.order_id, ids)
		bus.delivery_completed.emit(delta.arrived.order_id)
	if delta.has("reported"):
		bus.discrepancy_reported.emit(delta.reported, delta.refund)


## WorldSerializer conserve le RNG à part, hors des instantanés clients.
func get_rng_state() -> Dictionary:
	return {"seed": str(_rng.seed), "state": str(_rng.state)}


func restore_rng_state(state: Dictionary) -> void:
	if state.has("seed") and state.has("state"):
		_rng.seed = str(state.seed).to_int()
		_rng.state = str(state.state).to_int()


func to_save_dict() -> Dictionary:
	return {"orders": get_pending_orders(), "history": get_order_history(), "next_order": _next_order,
			"clock": _clock, "reorder_day": _last_reorder_day}


func from_save_dict(data: Dictionary) -> void:
	setup()
	_clock = data.get("clock", 0.0)
	_next_order = int(data.get("next_order", 1))
	_last_reorder_day = int(data.get("reorder_day", 0))
	for raw: Dictionary in data.get("history", []):
		var order: Dictionary = _restore_order(raw)
		_history[order.order_id] = order
		if order.has("report_until") and not order.get("reported", false) and not order.get("expired", false):
			_claims[order.order_id] = order.report_until
	for raw: Dictionary in data.get("orders", []):
		var order: Dictionary = _restore_order(raw)
		order["due_sec"] = order.get("due_sec", _clock + order.eta_sec)
		order["delay_sec"] = order.get("delay_sec", 0.0)
		var supplier: Dictionary = _data().get_supplier(order.supplier_id)
		order["error_probability"] = order.get("error_probability", supplier.get("error_probability", 0.0))
		_orders[order.order_id] = order


func _restore_order(raw: Dictionary) -> Dictionary:
	var order: Dictionary = raw.duplicate(true)
	_next_order = maxi(_next_order, order.order_id.get_slice("_", 1).to_int() + 1)
	for field: String in ["items", "delivered"]:
		if order.has(field) and order[field] is Dictionary:
			for id: String in order[field]:
				order[field][id] = int(order[field][id])
			order[field].sort()
	return order
