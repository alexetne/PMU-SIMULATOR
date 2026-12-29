class_name MaintenanceSystem
extends SimSystem

const DRINK_STATIONS: Array[String] = ["coffee_machine", "tap_dispenser"]

var _balance: Dictionary
var _stations: Dictionary = {}
var _spots: Dictionary = {}
var _next_spot: int
var _cleanliness: float
var _violations: int
var _last_day: int
var _breakdowns: int
var _next_check: float
var _rng := RandomNumberGenerator.new()


func get_system_id() -> String:
	return "maintenance"


func get_handled_commands() -> Array[String]:
	return [
		CommandTypes.CMD_PREPARE_DRINK,
		CommandTypes.CMD_CLEAN_SPOT,
		CommandTypes.CMD_REPAIR_STATION,
	]


func _is_authority() -> bool:
	return root == null or root.is_authority()


func _system(id: String) -> SimSystem:
	return root.get_system(id) if root != null else null


func setup() -> void:
	_balance = get_data_loader().get_economy_balance()
	_cleanliness = _balance.initial_cleanliness
	_violations = 0
	_last_day = 0
	_breakdowns = 0
	_next_check = 0.0
	_next_spot = 1
	_spots.clear()
	_stations.clear()
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		_register(station.id, station.type, station.use_cell, station.elevation)
	var bus: Node = get_event_bus()
	if bus != null and not bus.age_check_resolved.is_connected(_on_age_check):
		bus.age_check_resolved.connect(_on_age_check)
		bus.customer_spawned.connect(_on_customer)
		bus.navigation_changed.connect(_refresh_stations)


func _register(id: String, type: String, cell: Vector2i, elevation: float) -> void:
	var state: Dictionary = _stations.get_or_add(id, {"type": type, "condition": 100.0,
		"uses": 0, "broken": false, "job": {}})
	state.access = GameConstants.cell_to_key(cell)
	state.elevation = elevation


func _refresh_stations(_area: Rect2i) -> void:
	if not _is_authority():
		return
	var construction: Node = _system("construction")
	if construction == null:
		return
	var grid: FloorNavigationGrid = construction.get_navigation()
	for type: String in GameConstants.STATION_TYPES:
		for id: String in construction.get_station_ids(type):
			if grid.required_access_cells.has(id):
				_register(id, type, grid.required_access_cells[id], _stations.get(id, {}).get("elevation", 1.0))
	for id: String in _stations.keys():
		if not grid.required_access_cells.has(id) and _stations[id].job.is_empty():
			_stations.erase(id)
	_commit({"stations": get_stations_state()})


func _modifier(key: String) -> float:
	var upgrades: Node = _system("upgrades")
	var value: float = upgrades.get_modifier(key, 1.0) if upgrades != null else 1.0
	if key == "cleanliness_decay_mult":
		var construction: Node = _system("construction")
		if construction != null and construction.has_method("get_cleanliness_decay_mult"):
			value *= float(construction.call("get_cleanliness_decay_mult"))
		var events_sys: Node = _system("events")
		if events_sys != null and events_sys.has_method("get_modifier"):
			value *= float(events_sys.call("get_modifier", "cleanliness_decay_mult", 1.0))
		var caps: Dictionary = _balance.get("modifier_caps", {})
		value = clampf(value, caps.get("cleanliness_decay_mult_min", 0.6), caps.get("cleanliness_decay_mult_max", 1.5))
	return value


func get_cleanliness() -> float:
	return _cleanliness


func is_dirty() -> bool:
	return _cleanliness < _balance.cleanliness.dirty_threshold


func get_violations() -> int:
	return _violations


func get_stations_state() -> Dictionary:
	return _stations.duplicate(true)


func get_dirt_spots() -> Array[Dictionary]:
	var spots: Array[Dictionary] = []
	spots.assign(_spots.values().duplicate(true))
	return spots


func get_spots() -> Array[Dictionary]:
	return get_dirt_spots()


func is_station_usable(station_id: String) -> bool:
	return _stations.has(station_id) and not _stations[station_id].broken and _stations[station_id].job.is_empty()


func handle_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		CommandTypes.CMD_PREPARE_DRINK:
			return start_preparation(payload.station_id, payload.product_id, peer_id)
		CommandTypes.CMD_CLEAN_SPOT:
			return clean_spot(payload.spot_id, peer_id)
		CommandTypes.CMD_REPAIR_STATION:
			return repair_station(payload.station_id, peer_id)
	return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)


func start_preparation(station_id: String, product_id: String, peer_id: int) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var station: Dictionary = _stations.get(station_id, {})
	var product: Dictionary = get_data_loader().get_product(product_id)
	var inventory: Node = _system("inventory")
	if station.is_empty() or product.is_empty() or inventory == null:
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	if station.type not in DRINK_STATIONS or product.station_type != station.type:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	if station.broken:
		return CommandTypes.make_result(false, GameConstants.ERR_STATION_BROKEN)
	if not station.job.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_STATION_BUSY)
	# Une commande a déjà réservé son unité. Une préparation libre réserve la sienne.
	var customers: Node = _system("customers")
	var claimed: Array[String] = []
	for other: Dictionary in _stations.values():
		if other.job.has("reservation"):
			claimed.append(other.job.reservation)
	var reservation: String = customers.pending_reservation(product_id, claimed) if customers != null else ""
	var standalone: bool = reservation.is_empty()
	if standalone:
		reservation = "prep_" + station_id
		var result: Dictionary = inventory.reserve(product_id, 1, reservation)
		if not result.ok:
			return result
	var factor: String = "coffee_prep_time_mult" if station.type == "coffee_machine" else "drink_prep_time_mult"
	var duration: float = product.prep_time_sec * _modifier(factor)
	if peer_id == 0:
		duration /= _balance.employees.efficiency.barista
	station.job = {"product_id": product_id, "remaining": duration, "peer_id": peer_id,
		"reservation": reservation, "standalone": standalone}
	return _station_delta(station_id, [["preparation_started", station_id, product_id, duration, peer_id]],
		{"duration_sec": duration})


func break_down(station_id: String) -> void:
	if not _is_authority() or not _stations.has(station_id) or _stations[station_id].broken:
		return
	var station: Dictionary = _stations[station_id]
	var events: Array = []
	if not station.job.is_empty():
		var inventory: Node = _system("inventory")
		if station.job.get("standalone", false) and inventory != null:
			inventory.release_reservation(station.job.reservation)
		events.append(["preparation_cancelled", station_id, "breakdown"])
		station.job = {}
	station.condition = 0.0
	station.broken = true
	_breakdowns += 1
	events.append(["station_condition_changed", station_id, 0.0])
	events.append(["station_broken_down", station_id])
	_station_delta(station_id, events)


func repair_station(station_id: String, peer_id: int) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if not _stations.has(station_id):
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	var station: Dictionary = _stations[station_id]
	if not station.broken or not station.job.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var duration: float = _balance.breakdown.self_repair_time_sec
	if peer_id == 0:
		duration /= _balance.employees.efficiency.cleaner
	station.job = {"remaining": duration, "peer_id": peer_id}
	return _station_delta(station_id, [["repair_started", station_id, duration, peer_id]],
		{"duration_sec": duration, "cost": 0.0})


func repair_with_patrick(station_id: String, peer_id: int) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if not _stations.has(station_id):
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	var station: Dictionary = _stations[station_id]
	if not station.broken or not station.job.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var economy: Node = _system("economy")
	if economy == null:
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var cost: float = _balance.breakdown.repair_cost
	var narrative: Node = _system("narrative")
	if narrative != null and narrative.has_method("get_relationship") and float(narrative.call("get_relationship", "patrick")) >= 75.0:
		cost *= 0.5
	cost = GameConstants.round_money(cost)
	var paid: Dictionary = economy.debit(cost, "repair", {"station_id": station_id})
	if not paid.ok:
		return paid
	station.broken = false
	station.uses = 0
	station.condition = 100.0
	return _station_delta(station_id, [["station_condition_changed", station_id, 100.0],
		["station_repaired", station_id, peer_id]], {"duration_sec": 0.0, "cost": cost})


func tick(delta: float) -> void:
	var cycle: Node = _system("day_cycle")
	if cycle != null:
		delta = cycle.simulation_delta(delta)
	if delta <= 0.0:
		return
	if cycle != null and cycle.is_open():
		_tick_open(cycle, delta)
	for id: String in _stations:
		var job: Dictionary = _stations[id].job
		if not job.is_empty():
			job.remaining -= delta
			if job.remaining <= 0.00001:
				_complete(id, job)


func _tick_open(cycle: Node, delta: float) -> void:
	var rules: Dictionary = _balance.breakdown
	if _last_day != cycle.get_day():
		_last_day = cycle.get_day()
		_breakdowns = 0
		_next_check = _rng.randf_range(_balance.day_cycle.doors_open_hour, _balance.day_cycle.doors_close_hour)
	var hours: float = delta / cycle.seconds_per_hour()
	_change_cleanliness(-hours * _balance.cleanliness.decay_per_game_hour * _modifier("cleanliness_decay_mult"))
	if _last_day < rules.first_possible_day or _breakdowns >= rules.max_breakdowns_per_day or cycle.get_game_hour() < _next_check:
		return
	_next_check = 24.0
	var candidates: Array[String] = []
	var uses: int = 0
	for id: String in _stations:
		var station: Dictionary = _stations[id]
		if station.type in DRINK_STATIONS and not station.broken:
			candidates.append(id)
			uses += station.uses
	var chance: float = minf(rules.max_chance_per_day, rules.base_chance_per_day + rules.wear_per_100_uses * uses / 100.0)
	if not candidates.is_empty() and _rng.randf() < chance * _modifier("breakdown_chance_mult"):
		break_down(candidates[_rng.randi_range(0, candidates.size() - 1)])


func _complete(id: String, job: Dictionary) -> void:
	var station: Dictionary = _stations[id]
	station.job = {}
	if station.broken:
		station.broken = false
		station.uses = 0
		station.condition = 100.0
		_station_delta(id, [["station_condition_changed", id, 100.0], ["station_repaired", id, job.peer_id]])
		return
	var inventory: Node = _system("inventory")
	if inventory == null or not inventory.consume_reservation(job.reservation).ok:
		_station_delta(id, [["preparation_cancelled", id, "reservation_released"]])
		return
	var position: Vector3 = GameConstants.cell_to_world(GameConstants.key_to_cell(station.access))
	position.y = station.elevation
	var item: String = inventory.spawn_item({"product_id": job.product_id, "kind": "drink",
		"position": position, "station_id": id, "quantity": 1})
	station.uses += 1
	station.condition = maxf(0.0, station.condition - _balance.breakdown.wear_per_100_uses)
	_station_delta(id, [["station_condition_changed", id, station.condition],
		["preparation_completed", id, job.product_id, item]])


func _on_customer(_customer: Dictionary) -> void:
	if _is_authority():
		_change_cleanliness(-_balance.cleanliness.decay_per_customer * _modifier("cleanliness_decay_mult"))


func _change_cleanliness(change: float, delta: Dictionary = {}, events: Array = []) -> Dictionary:
	var old: float = _cleanliness
	var limits: Dictionary = _balance.cleanliness
	_cleanliness = clampf(old + change, limits.min, limits.max)
	var diff: float = _cleanliness - old
	if is_zero_approx(diff) and delta.is_empty() and events.is_empty():
		return CommandTypes.make_result(true, GameConstants.OK, {"cleanliness": _cleanliness})
	if not is_zero_approx(diff):
		delta.cleanliness = _cleanliness
		events.append(["cleanliness_changed", _cleanliness, diff])
	return _commit(delta, events, {"cleanliness": _cleanliness})


func add_dirt_spot(kind: String, position: Vector3, station_id: String = "") -> String:
	if not _is_authority() or kind not in ["dirty_table", "trash", "floor"] or not position.is_finite():
		return ""
	var id: String = "spot_%d" % _next_spot
	_next_spot += 1
	_spots[id] = {"spot_id": id, "kind": kind, "position": position, "station_id": station_id}
	_commit({"spot": _spots[id].duplicate(), "next_spot": _next_spot}, [["spot_dirtied", _spots[id].duplicate()]])
	return id


func clean_spot(spot_id: String, peer_id: int) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var resolved_id: String = spot_id
	if not _spots.has(resolved_id):
		resolved_id = ""
		for id: String in _spots:
			if _spots[id].station_id == spot_id:
				resolved_id = id
				break
	if resolved_id.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	var spot: Dictionary = _spots[resolved_id]
	var players: Node = _system("players")
	if peer_id > 0 and players != null and not players.is_in_range(peer_id, spot.position):
		return CommandTypes.make_result(false, GameConstants.ERR_OUT_OF_RANGE)
	_spots.erase(resolved_id)
	var gain: float = _balance.cleanliness.trash_action_gain if spot.kind == "trash" else _balance.cleanliness.mop_action_gain
	return _change_cleanliness(gain, {"removed": resolved_id}, [["spot_cleaned", resolved_id, peer_id]])


func apply_cleaner_tidy(gain: float) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if not is_finite(gain) or gain <= 0.0:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	var capped: float = minf(gain, _balance.cleanliness.cleaner_gain_per_game_hour)
	return _change_cleanliness(capped)


func _on_age_check(_id: String, approved: bool, correct: bool) -> void:
	if _is_authority() and approved and not correct:
		_violations += 1
		_commit({"violations": _violations})


func run_compliance_inspection() -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var fine: float = GameConstants.round_money(_violations * _balance.age_check.minor_sale_inspection_fine)
	var compliant: bool = _violations == 0 and _cleanliness >= _balance.cleanliness.dirty_threshold
	var economy: Node = _system("economy")
	if fine > 0.0 and economy != null:
		var paid: Dictionary = economy.debit(fine, "fine")
		if not paid.ok:
			var available: float = GameConstants.round_money(economy.get_cash())
			if available > 0.0:
				economy.debit(minf(fine, available), "fine")
		_violations = 0
	var result: Dictionary = {"is_compliant": compliant, "fine": fine, "cleanliness": _cleanliness}
	_commit({"violations": _violations}, [["compliance_inspected", compliant, fine]])
	return result


func _station_delta(id: String, events: Array, data: Dictionary = {}) -> Dictionary:
	return _commit({"id": id, "station": _stations[id].duplicate(true), "breakdowns": _breakdowns}, events, data)


func _commit(delta: Dictionary, events: Array = [], data: Dictionary = {}) -> Dictionary:
	delta.events = events
	var revision: int = publish_delta(delta)
	_notify(events)
	return CommandTypes.make_result(true, GameConstants.OK, data, revision)


func _notify(events: Array) -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	for event: Array in events:
		bus.callv("emit_signal", event)


func apply_delta(delta: Dictionary) -> void:
	if delta.has("stations"):
		_stations = delta.stations.duplicate(true)
	if delta.has("station"):
		_stations[delta.id] = delta.station.duplicate(true)
		_breakdowns = int(delta.breakdowns)
	if delta.has("spot"):
		_spots[delta.spot.spot_id] = delta.spot.duplicate()
		_next_spot = int(delta.next_spot)
	if delta.has("removed"):
		_spots.erase(delta.removed)
	_cleanliness = float(delta.get("cleanliness", _cleanliness))
	_violations = int(delta.get("violations", _violations))
	_notify(delta.get("events", []))


func get_rng_state() -> Dictionary:
	return {"seed": str(_rng.seed), "state": str(_rng.state)}


func restore_rng_state(state: Dictionary) -> void:
	if state.has("seed"):
		_rng.seed = str(state.seed).to_int()
	if state.has("state"):
		_rng.state = str(state.state).to_int()


func to_save_dict() -> Dictionary:
	var spots: Array[Dictionary] = get_dirt_spots()
	for spot: Dictionary in spots:
		spot.position = [spot.position.x, spot.position.y, spot.position.z]
	return {"cleanliness": _cleanliness, "stations": get_stations_state(), "spots": spots, "next_spot": _next_spot,
		"violations": _violations, "last_day": _last_day, "breakdowns": _breakdowns, "next_check": _next_check, "rng": get_rng_state()}


func from_save_dict(data: Dictionary) -> void:
	setup()
	_cleanliness = data.get("cleanliness", _cleanliness)
	_stations.merge(data.get("stations", {}).duplicate(true), true)
	for station: Dictionary in _stations.values():
		station.uses = int(station.uses)
		if not station.job.is_empty():
			station.job.peer_id = int(station.job.peer_id)
	_next_spot = int(data.get("next_spot", 1))
	for raw: Dictionary in data.get("spots", []):
		var spot: Dictionary = raw.duplicate()
		spot.position = Vector3(spot.position[0], spot.position[1], spot.position[2])
		_spots[spot.spot_id] = spot
	_violations = int(data.get("violations", 0))
	_last_day = int(data.get("last_day", 0))
	_breakdowns = int(data.get("breakdowns", 0))
	_next_check = data.get("next_check", 0.0)
	restore_rng_state(data.get("rng", {}))
