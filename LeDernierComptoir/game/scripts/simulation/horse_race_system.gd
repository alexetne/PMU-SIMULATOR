class_name HorseRaceSystem
extends SimSystem

var _rules: Dictionary
var _rng := RandomNumberGenerator.new()
var _schedule: Array[Dictionary] = []
var _tickets: Array[Dictionary] = []
var _day: int
var _next_ticket: int
var _announced: bool


func get_system_id() -> String:
	return "horse_races"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_PLACE_VIRTUAL_RACE_TICKET]


func _is_authority() -> bool:
	return root == null or root.is_authority()


func _system(id: String) -> SimSystem:
	return root.get_system(id) if root != null else null


func setup() -> void:
	_rules = get_data_loader().get_horse_races()
	_next_ticket = 1
	_schedule_day(1)
	var bus: Node = get_event_bus()
	if bus != null and not bus.day_started.is_connected(_on_day):
		bus.day_started.connect(_on_day)
		bus.customer_ordered.connect(_on_order)


func get_schedule() -> Array[Dictionary]:
	return _schedule.duplicate(true)


func get_tickets() -> Array[Dictionary]:
	return _tickets.duplicate(true)


func _schedule_day(day: int) -> void:
	_day = day
	_schedule.clear()
	_tickets.clear()
	_announced = false
	for hour: float in _rules.schedule_hours:
		var pool: Array = _rules.horses.duplicate()
		var horses: Array[String] = []
		for i: int in int(_rules.horses_per_race):
			horses.append(str(pool.pop_at(_rng.randi_range(0, pool.size() - 1)).id))
		var track: Dictionary = _rules.tracks[_rng.randi_range(0, _rules.tracks.size() - 1)]
		var number: int = (day - 1) * _rules.schedule_hours.size() + _schedule.size() + 1
		var ranking: Array[String] = []
		_schedule.append({"race_id": "race_%d" % number, "track_id": track.id, "horse_ids": horses,
			"start_hour": hour, "state": "scheduled", "elapsed": 0.0, "progress": {}, "ranking": ranking})


func _on_day(day: int) -> void:
	if not _is_authority():
		return
	if _day != day:
		_schedule_day(day)
	if not _announced:
		_announced = true
		_commit({"schedule": get_schedule(), "day": _day})


func tick(delta: float) -> void:
	var cycle: Node = _system("day_cycle")
	if cycle == null:
		return
	if not _announced or _day != cycle.get_day():
		_on_day(cycle.get_day())
	delta = cycle.simulation_delta(delta)
	if delta <= 0.0:
		return
	for i: int in _schedule.size():
		var race: Dictionary = _schedule[i]
		if race.state == "scheduled" and cycle.is_open() and cycle.get_game_hour() >= race.start_hour:
			_start(i, race)
		elif race.state == "running":
			_advance(i, race, delta)


func _start(index: int, race: Dictionary) -> void:
	var scores: Dictionary = {}
	for track: Dictionary in _rules.tracks:
		if track.id == race.track_id:
			for id: String in race.horse_ids:
				var horse: Dictionary = get_data_loader().get_horse(id)
				scores[id] = horse.speed_base * track.speed_mult + _rng.randfn(0.0, horse.variance * track.variance_mult)
				race.progress[id] = 0.0
			break
	race.state = "running"
	race.scores = scores
	_commit({"index": index, "race": race.duplicate(true), "started": true})


func _advance(index: int, race: Dictionary, delta: float) -> void:
	var before: int = floori(race.elapsed * 2.0 + 0.00001)
	race.elapsed = minf(_rules.race_duration_sec, race.elapsed + delta)
	var fraction: float = race.elapsed / _rules.race_duration_sec
	if fraction < 1.0 and before == floori(race.elapsed * 2.0 + 0.00001):
		return
	var best: float = maxf(float(race.scores.values().max()), 0.001)
	for id: String in race.horse_ids:
		race.progress[id] = clampf(fraction * float(race.scores[id]) / best, 0.0, 1.0)
	if fraction >= 1.0:
		race.state = "finished"
		var ranking: Array[String] = _to_string_array(race.horse_ids)
		ranking.sort_custom(func(a: String, b: String) -> bool: return float(race.scores[a]) > float(race.scores[b]))
		race.ranking = ranking
	_commit({"index": index, "race": race.duplicate(true)})


func _on_order(customer_id: String, _order: Dictionary) -> void:
	if not _is_authority():
		return
	var customers: Node = _system("customers")
	if customers == null:
		return
	var customer: Dictionary = customers.get_customer(customer_id)
	if customer.is_empty() or AgeCheckLogic.is_minor(customer.age):
		return
	var profile: Dictionary = get_data_loader().get_customer_profile(customer.profile_id)
	if _rng.randf() >= profile.race_interest:
		return
	for race: Dictionary in _schedule:
		if _sales_open(race):
			var horse: String = race.horse_ids[_rng.randi_range(0, race.horse_ids.size() - 1)]
			handle_command(0, CommandTypes.CMD_PLACE_VIRTUAL_RACE_TICKET,
				{"race_id": race.race_id, "horse_id": horse, "customer_id": customer_id})
			return


func _sales_open(race: Dictionary) -> bool:
	var cycle: Node = _system("day_cycle")
	return cycle != null and cycle.is_open() and race.state == "scheduled" and (
		(race.start_hour - cycle.get_game_hour()) * cycle.seconds_per_hour() > _rules.ticket_sales_close_before_sec)


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not _is_authority() or not _rules.is_fictional or _rules.uses_real_money or _rules.player_can_bet:
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	if cmd_type != CommandTypes.CMD_PLACE_VIRTUAL_RACE_TICKET:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	var customers: Node = _system("customers")
	var economy: Node = _system("economy")
	if customers == null or economy == null or payload.get("customer_id", "").is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var customer: Dictionary = customers.get_customer(payload.customer_id)
	if customer.is_empty() or customer.state in [
		GameConstants.CUSTOMER_LEAVING, GameConstants.CUSTOMER_LEAVING_ANGRY, GameConstants.CUSTOMER_GONE
	]:
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	if AgeCheckLogic.is_minor(customer.age):
		return CommandTypes.make_result(false, GameConstants.ERR_AGE_CHECK_REQUIRED)
	for previous: Dictionary in _tickets:
		if previous.customer_id == payload.customer_id and previous.race_id == payload.race_id:
			return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	for race: Dictionary in _schedule:
		if payload.race_id != race.race_id or payload.horse_id not in race.horse_ids:
			continue
		if not _sales_open(race):
			return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
		var upgrades: Node = _system("upgrades")
		var bonus: float = upgrades.get_modifier("virtual_race_commission_bonus", 0.0) if upgrades != null else 0.0
		var amount: float = GameConstants.round_money(_rules.virtual_ticket_price * (_rules.commission_rate + bonus))
		var ticket: Dictionary = payload.merged({"ticket_id": "ticket_%d" % _next_ticket, "price": _rules.virtual_ticket_price})
		var credit: Dictionary = economy.credit(amount, "race_commission", {"ticket_id": ticket.ticket_id, "race_id": race.race_id})
		if not credit.ok:
			return credit
		_next_ticket += 1
		_tickets.append(ticket)
		var revision: int = _commit({"ticket": ticket.duplicate(), "commission": amount, "next_ticket": _next_ticket})
		return CommandTypes.make_result(true, GameConstants.OK, ticket.duplicate(), revision)
	return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)


func _commit(delta: Dictionary) -> int:
	var revision: int = publish_delta(delta)
	_notify(delta)
	return revision


func _to_string_array(raw: Array) -> Array[String]:
	var out: Array[String] = []
	for item: Variant in raw:
		out.append(str(item))
	return out


func _normalize_race(race: Dictionary) -> Dictionary:
	var copy: Dictionary = race.duplicate(true)
	copy["horse_ids"] = _to_string_array(copy.get("horse_ids", []))
	copy["ranking"] = _to_string_array(copy.get("ranking", []))
	return copy


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	if delta.has("schedule"):
		for race: Dictionary in delta.schedule:
			bus.race_scheduled.emit(_normalize_race(race))
	elif delta.has("ticket"):
		bus.virtual_race_ticket_placed.emit(delta.ticket)
		bus.virtual_race_commission_earned.emit(delta.ticket.race_id, delta.commission)
	elif delta.has("race"):
		var race: Dictionary = _normalize_race(delta.race)
		if delta.has("started"):
			bus.race_started.emit(race.race_id, race.horse_ids)
		else:
			bus.race_progressed.emit(race.race_id, race.progress)
			if race.state == "finished":
				bus.race_finished.emit(race.race_id, race.ranking)


func apply_delta(delta: Dictionary) -> void:
	if delta.has("schedule"):
		_day = int(delta.day)
		_schedule.clear()
		for race: Dictionary in delta.schedule:
			_schedule.append(_normalize_race(race))
		_tickets.clear()
		_announced = true
	elif delta.has("ticket"):
		_tickets.append(delta.ticket.duplicate())
		_next_ticket = int(delta.next_ticket)
	elif delta.has("race"):
		var idx: int = int(delta.index)
		if idx >= 0 and idx < _schedule.size():
			_schedule[idx] = _normalize_race(delta.race)
	_notify(delta)


func get_rng_state() -> Dictionary:
	return {"seed": str(_rng.seed), "state": str(_rng.state)}


func restore_rng_state(state: Dictionary) -> void:
	if state.has("seed"):
		_rng.seed = str(state.seed).to_int()
	if state.has("state"):
		_rng.state = str(state.state).to_int()


func to_save_dict() -> Dictionary:
	return {"schedule": get_schedule(), "tickets": get_tickets(), "day": _day,
		"announced": _announced, "next_ticket": _next_ticket, "rng": get_rng_state()}


func from_save_dict(data: Dictionary) -> void:
	if _rules.is_empty():
		setup()
	_day = int(data.get("day", 1))
	_announced = data.get("announced", false)
	_next_ticket = int(data.get("next_ticket", 1))
	_tickets.assign(data.get("tickets", []).duplicate(true))
	_schedule.clear()
	for raw_race: Dictionary in data.get("schedule", []):
		_schedule.append(_normalize_race(raw_race))
	restore_rng_state(data.get("rng", {}))
	if _schedule.is_empty():
		_schedule_day(_day)
