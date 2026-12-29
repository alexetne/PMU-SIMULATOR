class_name DayCycleSystem
extends SimSystem

var _rules: Dictionary
var _day: int
var _hour: float
var _phase: String
var _duration: float
var _next_duration: float
var _paused: bool
var _scale: float = 1.0
var _announce: bool


func get_system_id() -> String:
	return "day_cycle"


func get_handled_commands() -> Array[String]:
	return ["open_bar", "close_bar", "next_day", "set_day_duration", "set_time_paused"]


func setup() -> void:
	_rules = get_data_loader().get_economy_balance().day_cycle
	_day = 1
	_hour = _rules.clock_start_hour
	_phase = GameConstants.PHASE_PREPARATION
	_duration = _rules.day_duration_sec
	_next_duration = _duration
	_paused = false
	_announce = true


func get_day() -> int:
	return _day


func get_game_hour() -> float:
	return _hour


func get_phase() -> String:
	return _phase


func is_open() -> bool:
	return _phase == GameConstants.PHASE_OPEN


func get_day_progress() -> float:
	return inverse_lerp(_rules.clock_start_hour, _rules.clock_end_hour, _hour)


func get_day_duration() -> float:
	return _duration


func is_paused() -> bool:
	return _paused


func set_time_scale(scale: float) -> void:
	if is_finite(scale) and scale >= 0.0:
		_scale = scale


func simulation_delta(delta: float) -> float:
	return 0.0 if _paused or _phase == "summary" else delta * _scale


func seconds_per_hour() -> float:
	return _duration / (_rules.clock_end_hour - _rules.clock_start_hour)


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		"open_bar":
			if _phase != "preparation":
				return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
			_start_if_needed()
			_hour = _rules.doors_open_hour
			return _transition("open")
		"close_bar":
			if not is_open():
				return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
			return _transition("closing")
		"next_day":
			if _phase != "summary":
				return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
			_day += 1
			_hour = _rules.clock_start_hour
			_duration = _next_duration
			_paused = false
			return _transition("preparation", {"start": true, "paused": false})
		"set_day_duration":
			if payload.seconds < _rules.day_duration_min_sec or payload.seconds > _rules.day_duration_max_sec:
				return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
			_next_duration = payload.seconds
			if _phase == "preparation":
				_duration = _next_duration
			return _publish({"seconds": _next_duration})
		"set_time_paused":
			if _phase == "summary":
				return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
			_paused = payload.paused
			return _publish({"paused": _paused})
	return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)


func _start_if_needed() -> void:
	if _announce:
		_announce = false
		_publish({"start": true, "clock": true})


func tick(delta: float) -> void:
	_start_if_needed()
	delta = simulation_delta(delta)
	if delta <= 0.0 or _phase == "preparation":
		return
	_hour = minf(_hour + delta / seconds_per_hour(), _rules.clock_end_hour)
	if is_open() and _hour >= _rules.doors_close_hour:
		_transition("closing")
		return
	if _phase == "closing":
		var customers: Node = root.get_system("customers")
		if customers == null or customers.get_customers().is_empty():
			_finish_day()
			return
		if _hour >= _rules.clock_end_hour:
			customers.send_everyone_home()
	_publish({"clock": true})


func _finish_day() -> void:
	var economy: Node = root.get_system("economy")
	var staff: Node = root.get_system("employees")
	var inventory: Node = root.get_system("inventory")
	var upgrades: Node = root.get_system("upgrades")
	var maintenance: Node = root.get_system("maintenance")
	if staff != null:
		staff.pay_daily_wages()
	if inventory != null:
		var factor: float = upgrades.get_modifier("fridge_spoilage_mult") if upgrades != null else 1.0
		var loss: Dictionary = inventory.process_end_of_day_spoilage(_day, factor)
		if economy != null:
			economy.record_spoilage_loss(loss.spoiled_value)
	var report: Dictionary = {"day": _day}
	if economy != null:
		var cleanliness: float = maintenance.get_cleanliness() if maintenance != null else get_data_loader().get_economy_balance().initial_cleanliness
		report = economy.finalize_day(_day, cleanliness)
	_paused = true
	_transition("summary", {"report": report, "paused": true})
	var manager: Node = get_node_or_null("/root/SaveManager")
	if manager != null and manager.has_method("save_world"):
		manager.save_world("autosave", root)


func _transition(phase: String, events: Dictionary = {}) -> Dictionary:
	events.previous = _phase
	events.clock = true
	_phase = phase
	return _publish(events)


func _publish(events: Dictionary) -> Dictionary:
	var revision: int = publish_delta(to_save_dict().merged({"events": events}))
	_notify(events)
	return CommandTypes.make_result(true, GameConstants.OK, {"day": _day, "seconds": _next_duration}, revision)


func _notify(events: Dictionary) -> void:
	var bus: Node = get_event_bus()
	if events.has("previous"):
		bus.day_phase_changed.emit(events.previous, _phase)
		if _phase == "open":
			bus.bar_opened.emit(_day)
		elif _phase == "closing":
			bus.bar_closed.emit(_day)
	if events.has("start"):
		bus.day_started.emit(_day)
	if events.has("clock"):
		bus.clock_ticked.emit(_day, _hour, get_day_progress())
	if events.has("paused"):
		bus.simulation_paused_changed.emit(_paused)
	if events.has("seconds"):
		bus.day_duration_changed.emit(_next_duration)
	if events.has("report"):
		bus.day_ended.emit(_day, events.report)


func apply_delta(delta: Dictionary) -> void:
	from_save_dict(delta)
	_notify(delta.events)


func to_save_dict() -> Dictionary:
	return {"day": _day, "game_hour": _hour, "phase": _phase, "day_duration_sec": _duration,
		"next_duration": _next_duration, "paused": _paused, "announce": _announce}


func from_save_dict(data: Dictionary) -> void:
	if _rules.is_empty():
		setup()
	_day = int(data.get("day", 1))
	_hour = data.get("game_hour", _rules.clock_start_hour)
	_phase = data.get("phase", "preparation")
	_duration = data.get("day_duration_sec", _rules.day_duration_sec)
	_next_duration = data.get("next_duration", _duration)
	_paused = data.get("paused", _phase == "summary")
	_announce = data.get("announce", false)
