class_name EmployeeSystem
extends SimSystem

const STAFF: Dictionary = {"barista": ["Lou", "#875146"], "cleaner": ["Sam", "#417F78"], "stocker": ["Jo", "#4A6688"]}

var rules: Dictionary
var _hired: Dictionary = {}
var _brains: Dictionary = {}
var _next_id: int
var _wages_day: int
var _fallback := FloorNavigationGrid.new()


func get_system_id() -> String:
	return "employees"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_HIRE_EMPLOYEE, CommandTypes.CMD_FIRE_EMPLOYEE]


func _is_authority() -> bool:
	return root == null or root.is_authority()


func _system(id: String) -> SimSystem:
	return root.get_system(id) if root != null else null


func setup() -> void:
	for id: String in _hired:
		NpcMover.remove(root, id, NpcMover.navigation(root, _fallback))
	_fallback.setup()
	rules = get_data_loader().get_economy_balance().employees
	_hired.clear()
	_brains.clear()
	_next_id = 1
	_wages_day = 0


func get_employees() -> Array[Dictionary]:
	var employees: Array[Dictionary] = []
	employees.assign(_hired.values().duplicate(true))
	return employees


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		CommandTypes.CMD_HIRE_EMPLOYEE:
			return _hire(payload.role)
		CommandTypes.CMD_FIRE_EMPLOYEE:
			if not _hired.has(payload.employee_id):
				return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
			_remove(payload.employee_id)
			var revision: int = _commit({"removed": payload.employee_id}, [["employee_fired", payload.employee_id, "fired"]])
			return CommandTypes.make_result(true, GameConstants.OK, {}, revision)
	return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)


func _hire(role: String) -> Dictionary:
	if not rules.hire_fees.has(role):
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	var upgrades: Node = _system("upgrades")
	if upgrades != null and not upgrades.has_flag("unlock_employee_" + role):
		return CommandTypes.make_result(false, GameConstants.ERR_PREREQ_MISSING)
	var count: int = 0
	for other: Dictionary in _hired.values():
		if other.role == role:
			count += 1
	if count >= int(rules.max_per_role):
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	var economy: Node = _system("economy")
	if economy == null:
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var id: String = "emp_%d" % _next_id
	var result: Dictionary = economy.debit(rules.hire_fees[role], "hire", {"employee_id": id, "role": role})
	if not result.ok:
		return result
	_next_id += 1
	var employee: Dictionary = {"employee_id": id, "role": role, "name": STAFF[role][0],
		"shirt_color": STAFF[role][1], "state": "idle", "elapsed": 0.0, "task": {},
		"position": GameConstants.PLAYER_SPAWNS[GameConstants.EMPLOYEE_ROLES.find(role) + 1], "yaw": 0.0}
	_hired[id] = employee
	_brains[id] = EmployeeBrain.new()
	NpcMover.sync(root, id, employee, NpcMover.navigation(root, _fallback))
	var revision: int = _commit({"employee": employee.duplicate(true), "next_id": _next_id},
		[["employee_hired", employee.duplicate(true)]])
	return CommandTypes.make_result(true, GameConstants.OK, {"employee_id": id}, revision)


func _remove(id: String) -> void:
	_hired.erase(id)
	_brains.erase(id)
	NpcMover.remove(root, id, NpcMover.navigation(root, _fallback))


func tick(delta: float) -> void:
	var cycle: Node = _system("day_cycle")
	if cycle != null:
		delta = cycle.simulation_delta(delta)
	if delta <= 0.0:
		return
	var grid: FloorNavigationGrid = NpcMover.navigation(root, _fallback)
	for id: String in _hired:
		var employee: Dictionary = _hired[id]
		if employee.state != "suspended":
			_brains[id].tick(self, employee, grid, delta)
			NpcMover.sync(root, id, employee, grid)


func pay_daily_wages() -> float:
	var economy: Node = _system("economy")
	var cycle: Node = _system("day_cycle")
	var day: int = cycle.get_day() if cycle != null else 1
	if not _is_authority() or economy == null or _wages_day == day:
		return 0.0
	_wages_day = day
	if _hired.is_empty():
		return 0.0
	var total: float = 0.0
	var factor: float = cycle.get_day_duration() / get_data_loader().get_economy_balance().day_cycle.day_duration_sec if cycle != null else 1.0
	for employee: Dictionary in _hired.values():
		var wage: float = GameConstants.round_money(rules.daily_wages[employee.role] * factor)
		var paid: Dictionary = economy.debit(wage, "wages", {"employee_id": employee.employee_id})
		if paid.ok:
			total = GameConstants.round_money(total + wage)
		employee.task = {}
		transition(employee, "idle" if paid.ok else "suspended")
	economy.record_wages(total)
	_commit({"wages_day": day}, [["wages_paid", total]])
	return total


func transition(employee: Dictionary, state: String, events: Array = []) -> void:
	if employee.state != state:
		events.push_front(["employee_state_changed", employee.employee_id, employee.state, state])
	employee.state = state
	employee.elapsed = 0.0
	_commit({"employee": employee.duplicate(true)}, events)


func _commit(delta: Dictionary, events: Array) -> int:
	delta.events = events
	var revision: int = publish_delta(delta)
	_notify(delta)
	return revision


func _notify(delta: Dictionary) -> void:
	if delta.has("employee"):
		NpcBody.update_view(root, delta.employee)
	var bus: Node = get_event_bus()
	if bus == null:
		return
	for event: Array in delta.get("events", []):
		bus.callv("emit_signal", event)


func apply_delta(delta: Dictionary) -> void:
	if delta.has("employee"):
		_hired[delta.employee.employee_id] = delta.employee.duplicate(true)
	if delta.has("removed"):
		_remove(delta.removed)
	_next_id = int(delta.get("next_id", _next_id))
	_wages_day = int(delta.get("wages_day", _wages_day))
	_notify(delta)


func to_save_dict() -> Dictionary:
	var records: Array[Dictionary] = []
	for employee: Dictionary in _hired.values():
		records.append(NpcMover.serialize(employee))
	return {"hired": records, "next_id": _next_id, "wages_day": _wages_day}


func from_save_dict(data: Dictionary) -> void:
	setup()
	_next_id = int(data.get("next_id", 1))
	_wages_day = int(data.get("wages_day", 0))
	for record: Dictionary in data.get("hired", []):
		var employee: Dictionary = NpcMover.deserialize(record)
		if employee.task.has("quantity"):
			employee.task.quantity = int(employee.task.quantity)
		_hired[employee.employee_id] = employee
		_brains[employee.employee_id] = EmployeeBrain.new()
		NpcMover.sync(root, employee.employee_id, employee, NpcMover.navigation(root, _fallback))
		NpcBody.update_view(root, employee)
