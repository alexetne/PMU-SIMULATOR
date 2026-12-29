class_name InventorySystem
extends SimSystem
## Les lots par produit sont la source des quantités. Une réservation porte sur le rayon vendable.

const RESERVE: String = GameConstants.LOCATION_RESERVE
const SHELF: String = GameConstants.LOCATION_SHELF

var _catalog: Node
var _lots: Dictionary = {}
var _reservations: Dictionary = {}
var _thresholds: Dictionary = {}
var _crates: Dictionary = {}
var _items: Dictionary = {}
var _next_crate: int = 1
var _next_item: int = 1
var _last_spoilage_day: int = 0


func get_system_id() -> String:
	return "inventory"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_SET_REORDER_THRESHOLD]


func _authority() -> bool:
	return root == null or root.is_authority()


func setup() -> void:
	_catalog = get_data_loader()
	_lots.clear()
	_reservations.clear()
	_thresholds.clear()
	_crates.clear()
	_items.clear()
	_next_crate = 1
	_next_item = 1
	_last_spoilage_day = 0
	var starting: Dictionary = _catalog.get_economy_balance().starting_inventory
	for id: String in starting:
		var product: Dictionary = _catalog.get_product(id)
		for station: Dictionary in GameConstants.DEFAULT_STATIONS:
			if station.type == product.station_type:
				_put(id, station.id, starting[id], 0.0)
				break


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if cmd_type != CommandTypes.CMD_SET_REORDER_THRESHOLD:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	return set_reorder_threshold(payload.product_id, payload.threshold)


func get_quantity(product_id: String, location: String) -> int:
	var quantity: int = 0
	if location == GameConstants.LOCATION_CRATE:
		for crate: Dictionary in _crates.values():
			if crate.product_id == product_id:
				quantity += crate.quantity
		return quantity
	for lot: Dictionary in _lots.get(product_id, []):
		if lot.location == location or (location == SHELF and lot.location != RESERVE):
			quantity += lot.quantity
	return quantity


func get_total(product_id: String) -> int:
	return get_quantity(product_id, RESERVE) + get_quantity(product_id, SHELF)


func get_available_to_reserve(product_id: String) -> int:
	var available: int = get_quantity(product_id, SHELF)
	for reservation: Dictionary in _reservations.values():
		if reservation.product_id == product_id:
			available -= reservation.quantity
	return available


func _bonus(key: String) -> int:
	var upgrades: Node = root.get_system("upgrades") if root != null else null
	return int(upgrades.get_modifier(key, 0.0)) if upgrades != null else 0


func get_shelf_capacity(product_id: String) -> int:
	var product: Dictionary = _catalog.get_product(product_id)
	return 0 if product.is_empty() else product.shelf_capacity + _bonus("shelf_capacity_bonus")


func get_reserve_capacity() -> int:
	return int(_catalog.get_economy_balance().capacity.reserve_base_units) + _bonus("reserve_capacity_bonus")


func _space_left() -> int:
	var space: int = get_reserve_capacity()
	for id: String in _lots:
		space -= get_quantity(id, RESERVE)
	return space


func _put(id: String, location: String, quantity: int, age: float) -> void:
	if quantity <= 0:
		return
	var lots: Array = _lots.get_or_add(id, [])
	var index: int = 0
	for lot: Dictionary in lots:
		if lot.age_days < age:
			break
		if lot.location == location and lot.age_days == age:
			lot.quantity += quantity
			return
		index += 1
	lots.insert(index, {"location": location, "quantity": quantity, "age_days": age})


# La disponibilité a déjà été vérifiée. Le transfert conserve l'âge de chaque fraction.
func _take(id: String, location: String, quantity: int, destination: String = "") -> void:
	var moved: Array[Dictionary] = []
	for lot: Dictionary in _lots[id]:
		if (lot.location == RESERVE) != (location == RESERVE):
			continue
		var units: int = mini(quantity, lot.quantity)
		lot.quantity -= units
		quantity -= units
		if not destination.is_empty():
			moved.append({"quantity": units, "age_days": lot.age_days})
		if quantity == 0:
			break
	_lots[id] = _lots[id].filter(func(lot: Dictionary) -> bool: return lot.quantity > 0)
	for part: Dictionary in moved:
		_put(id, destination, part.quantity, part.age_days)


func reserve(product_id: String, quantity: int, reservation_id: String) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if quantity <= 0 or reservation_id.is_empty() or _catalog.get_product(product_id).is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if _reservations.has(reservation_id):
		return CommandTypes.make_result(false, GameConstants.ERR_LOCKED)
	if quantity > get_available_to_reserve(product_id):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_STOCK)
	var entry: Dictionary = {"product_id": product_id, "quantity": quantity}
	_reservations[reservation_id] = entry
	return _commit({"reservation_id": reservation_id, "reservation": entry.duplicate()},
			{"reservation_id": reservation_id})


func consume_reservation(reservation_id: String) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if not _reservations.has(reservation_id):
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	var entry: Dictionary = _reservations[reservation_id]
	_reservations.erase(reservation_id)
	_take(entry.product_id, SHELF, entry.quantity)
	var delta: Dictionary = {"released": [reservation_id]}
	_stock_delta(delta, entry.product_id, [SHELF])
	return _commit(delta, entry)


func release_reservation(reservation_id: String) -> void:
	if _authority() and _reservations.erase(reservation_id):
		_commit({"released": [reservation_id]})


func add_to_reserve(product_id: String, quantity: int, age_days: float = 0.0) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if quantity <= 0 or age_days < 0.0 or not is_finite(age_days) or _catalog.get_product(product_id).is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if quantity > _space_left():
		return CommandTypes.make_result(false, GameConstants.ERR_CAPACITY_FULL)
	_put(product_id, RESERVE, quantity, age_days)
	var delta: Dictionary = {}
	_stock_delta(delta, product_id, [RESERVE])
	return _commit(delta, {"quantity": get_quantity(product_id, RESERVE)})


func remove_from_reserve(product_id: String, quantity: int) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if quantity <= 0:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if quantity > get_quantity(product_id, RESERVE):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_STOCK)
	_take(product_id, RESERVE, quantity)
	var delta: Dictionary = {}
	_stock_delta(delta, product_id, [RESERVE])
	return _commit(delta, {"quantity": get_quantity(product_id, RESERVE)})


func move_to_shelf(station_id: String, product_id: String, quantity: int) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if quantity <= 0 or station_id.is_empty() or station_id in [RESERVE, "held", "crate"]:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if quantity > get_quantity(product_id, RESERVE):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_STOCK)
	if quantity > get_shelf_capacity(product_id) - get_quantity(product_id, SHELF):
		return CommandTypes.make_result(false, GameConstants.ERR_CAPACITY_FULL)
	_take(product_id, RESERVE, quantity, station_id)
	var delta: Dictionary = {"station_id": station_id, "product_id": product_id, "moved": quantity}
	_stock_delta(delta, product_id, [RESERVE, SHELF])
	return _commit(delta, {"moved": quantity, "quantity": get_quantity(product_id, SHELF)})


func add_crate(order_id: String, product_id: String, quantity: int, position: Vector3 = Vector3.ZERO) -> String:
	if not _authority() or quantity <= 0 or not position.is_finite() or _catalog.get_product(product_id).is_empty():
		return ""
	var id: String = "crate_%d" % _next_crate
	_next_crate += 1
	_crates[id] = {"crate_id": id, "order_id": order_id, "product_id": product_id,
			"quantity": quantity, "position": position}
	_commit({"crate": get_crate(id), "next_crate": _next_crate})
	return id


func get_crate(crate_id: String) -> Dictionary:
	return _crates.get(crate_id, {}).duplicate(true)


func get_crates() -> Array[Dictionary]:
	var crates: Array[Dictionary] = []
	crates.assign(_crates.values().duplicate(true))
	return crates


func unpack_crate(crate_id: String, peer_id: int = GameConstants.SERVER_PEER_ID) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if not _crates.has(crate_id):
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	var crate: Dictionary = _crates[crate_id]
	if crate.quantity > _space_left():
		return CommandTypes.make_result(false, GameConstants.ERR_CAPACITY_FULL)
	_crates.erase(crate_id)
	_put(crate.product_id, RESERVE, crate.quantity, 0.0)
	var delta: Dictionary = {"removed_crate": crate_id, "peer_id": peer_id}
	_stock_delta(delta, crate.product_id, [RESERVE])
	return _commit(delta, {"product_id": crate.product_id, "quantity": crate.quantity})


func remove_crate(crate_id: String) -> bool:
	if not _authority() or not _crates.erase(crate_id):
		return false
	_commit({"removed_crate": crate_id, "peer_id": 0})
	return true


func spawn_item(item: Dictionary) -> String:
	if not _authority() or item.get("kind") not in ["drink", "product", "crate", "trash"]:
		return ""
	var position: Variant = item.get("position", Vector3.ZERO)
	if not position is Vector3 or not position.is_finite() or not item.get("quantity", 1) is int \
			or item.get("quantity", 1) <= 0:
		return ""
	var id: String = "item_%d" % _next_item
	_next_item += 1
	var entry: Dictionary = item.duplicate(true)
	entry.merge({"quantity": 1, "position": position, "product_id": ""})
	entry["item_id"] = id
	_items[id] = entry
	_commit({"item": get_item(id), "next_item": _next_item})
	return id


func get_item(item_id: String) -> Dictionary:
	return _items.get(item_id, {}).duplicate(true)


func get_items() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	items.assign(_items.values().duplicate(true))
	return items


func remove_item(item_id: String) -> bool:
	if not _authority() or not _items.erase(item_id):
		return false
	_commit({"removed_item": item_id})
	return true


func set_reorder_threshold(product_id: String, threshold: int) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if threshold < 0 or _catalog.get_product(product_id).is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	_thresholds[product_id] = threshold
	return _commit({"product_id": product_id, "threshold": threshold}, {"threshold": threshold})


func get_reorder_threshold(product_id: String) -> int:
	return _thresholds.get(product_id, 0)


func process_end_of_day_spoilage(current_day: int, fridge_spoilage_mult: float = 1.0) -> Dictionary:
	var summary: Dictionary = {"spoiled": {}, "spoiled_value": 0.0, "total_loss": 0.0}
	if not _authority() or current_day <= _last_spoilage_day or not is_finite(fridge_spoilage_mult) \
			or fridge_spoilage_mult < 0.0:
		return summary
	_last_spoilage_day = current_day
	var delta: Dictionary = {"last_spoilage_day": current_day, "spoiled": {}, "released": []}
	for id: String in _lots:
		var product: Dictionary = _catalog.get_product(id)
		if product.is_empty() or product.perishable_days == 0:
			continue
		var kept: Array[Dictionary] = []
		var expired: int = 0
		var locations: Array[String] = []
		for lot: Dictionary in _lots[id]:
			lot.age_days += fridge_spoilage_mult if product.refrigerated else 1.0
			if lot.age_days < product.perishable_days:
				kept.append(lot)
				continue
			expired += lot.quantity
			var location: String = RESERVE if lot.location == RESERVE else SHELF
			if not locations.has(location):
				locations.append(location)
		_lots[id] = kept
		_stock_delta(delta, id, locations)
		if expired == 0:
			continue
		var loss: float = GameConstants.round_money(expired * product.wholesale_price)
		delta.spoiled[id] = {"quantity": expired, "loss": loss}
		summary.spoiled[id] = expired
		summary.spoiled_value = GameConstants.round_money(summary.spoiled_value + loss)
		# Une commande encore ouverte ne doit jamais pouvoir consommer un lot jeté.
		var available: int = get_quantity(id, SHELF)
		for key: String in _reservations.keys():
			var entry: Dictionary = _reservations[key]
			if entry.product_id == id:
				if entry.quantity <= available:
					available -= entry.quantity
				else:
					_reservations.erase(key)
					delta.released.append(key)
	summary.total_loss = summary.spoiled_value
	_commit(delta)
	return summary


func _stock_delta(delta: Dictionary, id: String, locations: Array[String]) -> void:
	delta.get_or_add("stock", {})[id] = {"lots": _lots[id].duplicate(true), "locations": locations}


func _commit(delta: Dictionary, data: Dictionary = {}) -> Dictionary:
	var revision: int = publish_delta(delta)
	_notify(delta)
	return CommandTypes.make_result(true, GameConstants.OK, data, revision)


func apply_delta(delta: Dictionary) -> void:
	for id: String in delta.get("stock", {}):
		_lots[id] = delta.stock[id].lots.duplicate(true)
	if delta.has("reservation"):
		_reservations[delta.reservation_id] = delta.reservation.duplicate()
	for key: String in delta.get("released", []):
		_reservations.erase(key)
	if delta.has("threshold"):
		_thresholds[delta.product_id] = int(delta.threshold)
	if delta.has("crate"):
		_crates[delta.crate.crate_id] = delta.crate.duplicate(true)
		_next_crate = int(delta.next_crate)
	if delta.has("removed_crate"):
		_crates.erase(delta.removed_crate)
	if delta.has("item"):
		_items[delta.item.item_id] = delta.item.duplicate(true)
		_next_item = int(delta.next_item)
	if delta.has("removed_item"):
		_items.erase(delta.removed_item)
	_last_spoilage_day = int(delta.get("last_spoilage_day", _last_spoilage_day))
	_notify(delta)


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	for id: String in delta.get("stock", {}):
		for location: String in delta.stock[id].locations:
			var quantity: int = get_quantity(id, location)
			bus.stock_changed.emit(id, location, quantity)
			if quantity == 0:
				bus.stock_depleted.emit(id, location)
		if not delta.stock[id].locations.is_empty() and get_total(id) <= get_reorder_threshold(id):
			bus.stock_low.emit(id, get_total(id), get_reorder_threshold(id))
	if delta.has("reservation"):
		bus.stock_reserved.emit(delta.reservation_id, delta.reservation.product_id, delta.reservation.quantity)
	for key: String in delta.get("released", []):
		bus.stock_reservation_released.emit(key)
	if delta.has("moved"):
		bus.shelf_restocked.emit(delta.station_id, delta.product_id, delta.moved)
	if delta.has("threshold"):
		bus.reorder_threshold_changed.emit(delta.product_id, delta.threshold)
	for id: String in delta.get("spoiled", {}):
		bus.stock_spoiled.emit(id, delta.spoiled[id].quantity, delta.spoiled[id].loss)
	if delta.has("crate"):
		bus.crate_spawned.emit(delta.crate)
	if delta.has("removed_crate"):
		bus.crate_received.emit(delta.removed_crate, delta.peer_id)
	if delta.has("item"):
		bus.world_item_spawned.emit(delta.item)
	if delta.has("removed_item"):
		bus.world_item_removed.emit(delta.removed_item)


func to_save_dict() -> Dictionary:
	var reserve_stock: Dictionary = {}
	var shelves: Dictionary = {}
	var batches: Array[Dictionary] = []
	for id: String in _lots:
		for lot: Dictionary in _lots[id]:
			var stock: Dictionary = reserve_stock if lot.location == RESERVE else shelves.get_or_add(lot.location, {})
			stock[id] = stock.get(id, 0) + lot.quantity
			batches.append(lot.merged({"product_id": id}))
	var crates: Array[Dictionary] = get_crates()
	var items: Array[Dictionary] = get_items()
	for entry: Dictionary in crates + items:
		var pos: Vector3 = entry.position
		entry.position = [pos.x, pos.y, pos.z]
	return {"reserve": reserve_stock, "shelves": shelves, "batches": batches,
			"crates": crates, "items": items, "next_item": _next_item, "next_crate": _next_crate,
			"reservations": _reservations.duplicate(true), "thresholds": _thresholds.duplicate(),
			"last_spoilage_day": _last_spoilage_day}


func from_save_dict(data: Dictionary) -> void:
	setup()
	if data.has("reserve") or data.has("shelves") or data.has("batches"):
		_lots.clear()
		for lot: Dictionary in data.get("batches", []):
			_put(lot.product_id, lot.location, int(lot.quantity), lot.age_days)
		# Les sauvegardes sans lots (notamment v1) ont uniquement les quantités.
		var locations: Dictionary = data.get("shelves", {}).duplicate()
		locations[RESERVE] = data.get("reserve", {})
		for location: String in locations:
			for id: String in locations[location]:
				var missing: int = int(locations[location][id]) - get_quantity(id, location)
				_put(id, location, missing, 0.0)
	for key: String in data.get("reservations", {}):
		var entry: Dictionary = data.reservations[key].duplicate()
		entry.quantity = int(entry.quantity)
		if entry.quantity > 0 and entry.quantity <= get_available_to_reserve(entry.product_id):
			_reservations[key] = entry
	for id: String in data.get("thresholds", {}):
		_thresholds[id] = int(data.thresholds[id])
	_last_spoilage_day = int(data.get("last_spoilage_day", 0))
	_next_crate = int(data.get("next_crate", 1))
	_next_item = int(data.get("next_item", 1))
	for raw: Dictionary in data.get("crates", []):
		_crates[raw.crate_id] = _restore_object(raw)
		_next_crate = maxi(_next_crate, raw.crate_id.get_slice("_", 1).to_int() + 1)
	for raw: Dictionary in data.get("items", []):
		_items[raw.item_id] = _restore_object(raw)
		_next_item = maxi(_next_item, raw.item_id.get_slice("_", 1).to_int() + 1)


func _restore_object(raw: Dictionary) -> Dictionary:
	var entry: Dictionary = raw.duplicate(true)
	var pos: Array = entry.position
	entry.position = Vector3(pos[0], pos[1], pos[2])
	entry.quantity = int(entry.quantity)
	return entry
