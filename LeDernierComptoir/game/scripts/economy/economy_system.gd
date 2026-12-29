class_name EconomySystem
extends SimSystem
## Le livre suit les mouvements de caisse. Le bilan ne compte le stock qu'à la vente ou à la perte.

var _balance: Dictionary
var _catalog: Node
var _cash: float
var _debt: float
var _reputation: float
var _prices: Dictionary = {}
var _ledger: Array[Dictionary] = []
var _tx_ids: Dictionary = {}
var _reports: Array[Dictionary] = []
var _daily: Dictionary = {}
var _aid_uses: int = 0


func get_system_id() -> String:
	return "economy"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_SET_PRICE, CommandTypes.CMD_PAY_DEBT]


func setup() -> void:
	_catalog = get_data_loader()
	_balance = _catalog.get_economy_balance()
	_cash = GameConstants.round_money(_balance.starting_cash)
	_debt = GameConstants.round_money(_balance.starting_debt)
	_reputation = _balance.initial_reputation
	_prices.clear()
	_ledger.clear()
	_tx_ids.clear()
	_reports.clear()
	_aid_uses = 0
	_reset_daily()


func _reset_daily() -> void:
	_daily = {"revenue": 0.0, "cost_of_goods": 0.0, "fixed_charges": 0.0, "wages": 0.0,
			"other_expenses": 0.0, "spoiled_value": 0.0, "customers_served": 0,
			"customers_lost": 0, "satisfaction_sum": 0.0}


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		CommandTypes.CMD_SET_PRICE:
			return set_price(payload.product_id, payload.price)
		CommandTypes.CMD_PAY_DEBT:
			return pay_debt(payload.amount)
	return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)


func _authority() -> bool:
	return root == null or root.is_authority()


func _system(id: String) -> Node:
	return root.get_system(id) if root != null else null


func _day() -> int:
	var cycle: Node = _system("day_cycle")
	return cycle.get_day() if cycle != null else _reports.size() + 1


func get_cash() -> float:
	return _cash


func can_afford(amount: float) -> bool:
	return is_finite(amount) and amount >= 0.0 and GameConstants.round_money(amount) <= _cash


func get_debt() -> float:
	return _debt


func get_ledger() -> Array[Dictionary]:
	return _ledger.duplicate(true)


func get_reports() -> Array[Dictionary]:
	return _reports.duplicate(true)


func has_transaction_id(tx_id: String) -> bool:
	return _tx_ids.has(tx_id)


func credit(amount: float, reason: String, context: Dictionary = {}) -> Dictionary:
	return _transfer(amount, reason, context, false)


func debit(amount: float, reason: String, context: Dictionary = {}) -> Dictionary:
	return _transfer(amount, reason, context, true)


func _transfer(amount: float, reason: String, context: Dictionary, outgoing: bool) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	amount = GameConstants.round_money(amount)
	if amount <= 0.0 or not is_finite(amount) or reason.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if context.has("tx_id"):
		if not context.tx_id is String or context.tx_id.is_empty():
			return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
		if has_transaction_id(context.tx_id):
			return CommandTypes.make_result(false, GameConstants.ERR_LOCKED)
	if outgoing and not can_afford(amount):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_FUNDS)
	var delta: Dictionary = {}
	_post(-amount if outgoing else amount, reason, context, _day(), delta)
	if not outgoing and reason in ["sale", "tip", "race_commission", "event", "quest"]:
		_add_metric("revenue", amount)
	elif outgoing and reason in ["repair", "fine", "hire", "event"]:
		_add_metric("other_expenses", amount)
	elif outgoing and reason == "supplier":
		_add_metric("other_expenses", context.get("delivery_fee", 0.0))
	return _commit(delta, {"balance": _cash, "transaction": _ledger.back().duplicate(true)})


func _post(amount: float, reason: String, context: Dictionary, day: int, delta: Dictionary) -> void:
	var cycle: Node = _system("day_cycle")
	var hour: float = cycle.get_game_hour() if cycle != null else _balance.day_cycle.clock_start_hour
	var index: int = _ledger.size() + 1
	var id: String = context.get("tx_id", "tx_%d" % index)
	while _tx_ids.has(id):
		index += 1
		id = "tx_%d" % index
	_cash = GameConstants.round_money(_cash + amount)
	var tx: Dictionary = {"id": id, "day": day, "game_hour": hour, "amount": amount,
			"balance": _cash, "reason": reason, "context": _context_value(context)}
	_ledger.append(tx)
	_tx_ids[id] = true
	delta.get_or_add("transactions", []).append(tx.duplicate(true))
	delta.cash = _cash


# Les appelants peuvent joindre une cellule ou une position au justificatif.
func _context_value(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value:
			result[str(key)] = _context_value(value[key])
		return result
	if value is Array:
		return value.map(_context_value)
	if value is Vector3:
		return [value.x, value.y, value.z]
	if value is Vector2i:
		return GameConstants.cell_to_key(value)
	return value


func pay_debt(amount: float) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	amount = GameConstants.round_money(amount)
	if not is_finite(amount) or amount <= 0.0:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if _debt <= 0.0:
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	amount = minf(_debt, amount)
	if not can_afford(amount):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_FUNDS)
	var before: float = GameConstants.round_money(_balance.starting_debt - _debt)
	_debt = GameConstants.round_money(_debt - amount)
	var paid: float = GameConstants.round_money(_balance.starting_debt - _debt)
	var delta: Dictionary = {"debt": _debt, "paid": amount, "milestones": []}
	_post(-amount, "debt", {}, _day(), delta)
	for threshold: float in _balance.debt_milestones:
		if before < threshold and paid >= threshold:
			delta.milestones.append(threshold)
	_adjust_reputation(delta.milestones.size() * _balance.debt_milestone_reputation_reward, "debt", delta)
	return _commit(delta, {"remaining": _debt, "paid": amount})


func get_price(product_id: String) -> float:
	var product: Dictionary = _catalog.get_product(product_id)
	return GameConstants.round_money(_prices.get(product_id, product.get("default_retail_price", 0.0)))


func set_price(product_id: String, new_price: float) -> Dictionary:
	if not _authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	new_price = GameConstants.round_money(new_price)
	if not is_finite(new_price) or new_price <= 0.0 or _catalog.get_product(product_id).is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	var old: float = get_price(product_id)
	_prices[product_id] = new_price
	return _commit({"product_id": product_id, "old_price": old, "price": new_price}, {"price": new_price})


func get_price_buy_chance(product_id: String) -> float:
	var product: Dictionary = _catalog.get_product(product_id)
	if product.is_empty():
		return 0.0
	var pricing: Dictionary = _balance.pricing
	var price: float = get_price(product_id)
	if price > GameConstants.round_money(product.max_fair_price):
		return 1.0 - pricing.above_max_fair_refusal_chance
	var demand: float = 1.0 - pricing.price_elasticity_slope * (price / product.default_retail_price - 1.0)
	return clampf(demand, pricing.demand_mult_min, pricing.demand_mult_max)


func get_reputation() -> float:
	return _reputation


func _adjust_reputation(change: float, reason: String, delta: Dictionary) -> void:
	var limits: Dictionary = _balance.reputation
	var previous: float = _reputation
	_reputation = clampf(previous + change, limits.min, limits.max)
	if previous != _reputation:
		delta.reputation = _reputation
		delta.rep_delta = _reputation - previous
		delta.rep_reason = reason


func change_reputation(delta: float, reason: String) -> void:
	if _authority() and is_finite(delta):
		var changes: Dictionary = {}
		_adjust_reputation(delta, reason, changes)
		if not changes.is_empty():
			_commit(changes)


func _add_metric(key: String, amount: float) -> void:
	_daily[key] = GameConstants.round_money(_daily[key] + GameConstants.round_money(amount))


func _record(key: String, amount: float) -> void:
	if _authority() and is_finite(amount) and amount > 0.0:
		_add_metric(key, amount)
		_commit({})


func record_cost_of_goods(amount: float) -> void:
	_record("cost_of_goods", amount)


func record_wages(amount: float) -> void:
	_record("wages", amount)


func record_spoilage_loss(amount: float) -> void:
	_record("spoiled_value", amount)


func record_customer_served(satisfaction: float) -> void:
	if not _authority() or not is_finite(satisfaction):
		return
	var rules: Dictionary = _balance.reputation
	var neutral: float = rules.neutral_satisfaction
	var x: float = (satisfaction - neutral) / neutral
	var change: float = rules.loss_per_customer * x
	if x > 0.0:
		var upgrades: Node = _system("upgrades")
		var bonus: float = upgrades.get_modifier("reputation_gain_mult", 1.0) if upgrades != null else 1.0
		change = rules.gain_per_customer * x * (1.0 - _reputation / rules.soft_cap) * bonus
	_daily.customers_served += 1
	_daily.satisfaction_sum += satisfaction
	var delta: Dictionary = {"average": _daily.satisfaction_sum / _daily.customers_served}
	_adjust_reputation(change, "service", delta)
	_commit(delta)


func record_customer_lost() -> void:
	if _authority():
		_daily.customers_lost += 1
		var delta: Dictionary = {}
		_adjust_reputation(-_balance.reputation.abandoned_queue_penalty, "abandoned_queue", delta)
		_commit(delta)


func build_day_report() -> Dictionary:
	var report: Dictionary = _daily.duplicate()
	report["day"] = _day()
	report["average_satisfaction"] = _daily.satisfaction_sum / maxi(1, _daily.customers_served)
	report.erase("satisfaction_sum")
	report["profit"] = GameConstants.round_money(report.revenue - report.cost_of_goods - report.fixed_charges
			- report.wages - report.other_expenses - report.spoiled_value)
	report["cash"] = _cash
	report["debt"] = _debt
	report["reputation"] = _reputation
	var maintenance: Node = _system("maintenance")
	report["cleanliness"] = maintenance.get_cleanliness() if maintenance != null else _balance.initial_cleanliness
	return report


func finalize_day(day: int, cleanliness: float) -> Dictionary:
	if not _authority():
		return {}
	for previous: Dictionary in _reports:
		if previous.day == day:
			return previous.duplicate()
	var delta: Dictionary = {}
	var network: Node = get_node_or_null("/root/NetworkManager")
	var count: int = network.get_players().size() if network != null else 1
	var scale: Array = _balance.coop_scaling.fixed_charges_mult_by_player_count
	var charges: float = 0.0
	for charge: float in _balance.daily_fixed_charges.values():
		charges += charge
	_daily.fixed_charges = GameConstants.round_money(charges * scale[clampi(count - 1, 0, scale.size() - 1)])
	# Les charges obligatoires peuvent créer un découvert. L'aide n'est pas une vente.
	_post(-_daily.fixed_charges, "rent", {}, day, delta)
	var aid: Dictionary = _balance.soft_fail
	if _cash < aid.cash_threshold and _aid_uses < aid.max_uses:
		_aid_uses += 1
		delta.aid_uses = _aid_uses
		_post(GameConstants.round_money(aid.aid_amount), "event", {"aid": true}, day, delta)
		_adjust_reputation(-aid.reputation_penalty, "aid", delta)
	var report: Dictionary = build_day_report()
	report["day"] = day
	report["cleanliness"] = cleanliness
	_reports.append(report)
	delta.report = report.duplicate()
	_reset_daily()
	delta.value = get_establishment_value()
	_commit(delta)
	return report.duplicate()


func get_establishment_value() -> float:
	var weights: Dictionary = _balance.valuation
	var value: float = weights.base_value + _cash * weights.cash_weight + _debt * weights.remaining_debt_weight
	value += _reputation * weights.reputation_point_value
	var inventory: Node = _system("inventory")
	if inventory != null:
		for product: Dictionary in _catalog.get_all_products():
			value += inventory.get_total(product.id) * product.wholesale_price * weights.inventory_wholesale_weight
	var upgrades: Node = _system("upgrades")
	if upgrades != null:
		for upgrade: Dictionary in _catalog.get_all_upgrades():
			if upgrades.has_upgrade(upgrade.id):
				value += upgrade.cost * weights.upgrades_cost_weight
	var construction: Node = _system("construction")
	if construction != null:
		for item: Dictionary in construction.get_furniture_list():
			value += _catalog.get_furniture(item.furniture_id).get("cost", 0.0) * weights.furniture_cost_weight
	var window: int = mini(_reports.size(), int(weights.average_profit_window_days))
	var profit: float = 0.0
	for i: int in range(window):
		profit += _reports[-1 - i].profit
	return GameConstants.round_money(value + profit / maxi(1, window) * weights.average_daily_profit_multiplier)


func _commit(delta: Dictionary, data: Dictionary = {}) -> Dictionary:
	delta.daily = _daily.duplicate()
	var revision: int = publish_delta(delta)
	_notify(delta)
	return CommandTypes.make_result(true, GameConstants.OK, data, revision)


func apply_delta(delta: Dictionary) -> void:
	_cash = delta.get("cash", _cash)
	_debt = delta.get("debt", _debt)
	_reputation = delta.get("reputation", _reputation)
	_aid_uses = int(delta.get("aid_uses", _aid_uses))
	if delta.has("price"):
		_prices[delta.product_id] = delta.price
	if delta.has("daily"):
		_daily = delta.daily.duplicate()
	for tx: Dictionary in delta.get("transactions", []):
		if not has_transaction_id(tx.id):
			_ledger.append(tx.duplicate(true))
			_tx_ids[tx.id] = true
	if delta.has("report") and (_reports.is_empty() or _reports.back().day < delta.report.day):
		_reports.append(delta.report.duplicate())
	_notify(delta)


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	for tx: Dictionary in delta.get("transactions", []):
		bus.cash_changed.emit(tx.balance, tx.amount, tx.reason)
		bus.transaction_recorded.emit(tx)
		if tx.balance <= _balance.soft_fail.cash_threshold:
			bus.funds_warning.emit(tx.balance)
	if delta.has("debt"):
		bus.debt_changed.emit(delta.debt, delta.paid)
		for milestone: float in delta.milestones:
			bus.debt_milestone_reached.emit(milestone)
	if delta.has("price"):
		bus.price_changed.emit(delta.product_id, delta.old_price, delta.price)
	if delta.has("reputation"):
		bus.reputation_changed.emit(delta.reputation, delta.rep_delta, delta.rep_reason)
	if delta.has("average"):
		bus.satisfaction_changed.emit(delta.average)
	if delta.has("value"):
		bus.establishment_value_changed.emit(delta.value)


func to_save_dict() -> Dictionary:
	return {"cash": _cash, "debt": _debt, "reputation": _reputation, "prices": _prices,
			"ledger": _ledger, "reports": _reports, "daily": _daily, "aid_uses": _aid_uses}.duplicate(true)


func from_save_dict(data: Dictionary) -> void:
	setup()
	_cash = GameConstants.round_money(data.get("cash", _cash))
	_debt = GameConstants.round_money(data.get("debt", _debt))
	_reputation = clampf(data.get("reputation", _reputation), _balance.reputation.min, _balance.reputation.max)
	_aid_uses = int(data.get("aid_uses", 0))
	for id: String in data.get("prices", {}):
		_prices[id] = GameConstants.round_money(data.prices[id])
	for key: String in _daily:
		if data.get("daily", {}).has(key):
			_daily[key] = data.daily[key]
			if key not in ["satisfaction_sum", "customers_served", "customers_lost"]:
				_daily[key] = GameConstants.round_money(_daily[key])
	_daily.customers_served = int(_daily.customers_served)
	_daily.customers_lost = int(_daily.customers_lost)
	for tx: Dictionary in data.get("ledger", []):
		var entry: Dictionary = tx.duplicate(true)
		entry.amount = GameConstants.round_money(entry.amount)
		entry.balance = GameConstants.round_money(entry.balance)
		entry.day = int(entry.day)
		_ledger.append(entry)
		_tx_ids[entry.id] = true
	for row: Dictionary in data.get("reports", []):
		var report: Dictionary = row.duplicate()
		for key: String in ["day", "customers_served", "customers_lost"]:
			report[key] = int(report[key])
		for key: String in ["cash", "debt", "revenue", "cost_of_goods", "fixed_charges", "wages",
				"other_expenses", "profit", "spoiled_value"]:
			if report.has(key):
				report[key] = GameConstants.round_money(report[key])
		_reports.append(report)
