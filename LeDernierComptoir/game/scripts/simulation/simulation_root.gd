class_name SimulationRoot
extends Node
## Owns and ticks all SimSystem nodes in canonical ARCHITECTURE.md §7.2 order.
##
## Runs identically in solo, host and dedicated-server modes. Clients keep the
## same node hierarchy to receive apply_delta() updates without ticking locally.

const SYSTEM_ORDER: Array[String] = [
	"day_cycle",
	"upgrades",
	"economy",
	"inventory",
	"suppliers",
	"construction",
	"maintenance",
	"players",
	"customers",
	"employees",
	"horse_races",
	"events",
	"narrative",
	"quests",
]

const SYSTEM_SCRIPTS: Dictionary[String, String] = {
	"day_cycle": "res://scripts/simulation/day_cycle_system.gd",
	"upgrades": "res://scripts/economy/upgrade_system.gd",
	"economy": "res://scripts/economy/economy_system.gd",
	"inventory": "res://scripts/inventory/inventory_system.gd",
	"suppliers": "res://scripts/suppliers/supplier_system.gd",
	"construction": "res://scripts/construction/construction_system.gd",
	"maintenance": "res://scripts/simulation/maintenance_system.gd",
	"players": "res://scripts/player/player_system.gd",
	"customers": "res://scripts/customers/customer_system.gd",
	"employees": "res://scripts/employees/employee_system.gd",
	"horse_races": "res://scripts/simulation/horse_race_system.gd",
	"events": "res://scripts/events/game_event_system.gd",
	"narrative": "res://scripts/narrative/narrative_system.gd",
	"quests": "res://scripts/quests/quest_system.gd",
}

var _systems_by_id: Dictionary[String, SimSystem] = {}
var _ordered_systems: Array[SimSystem] = []
var _accumulator: float = 0.0
var _tick_interval: float = 1.0 / GameConstants.SIM_TICK_HZ
var _authority_override: int = -1
var _bound_to_router: bool = false
var _started: bool = false


func _ready() -> void:
	_collect_child_systems()
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null and router.has_method("bind_simulation"):
		router.call("bind_simulation", self)
		_bound_to_router = true


func _exit_tree() -> void:
	if _bound_to_router:
		var router: Node = get_node_or_null("/root/CommandRouter")
		if router != null and router.has_method("unbind_simulation"):
			router.call("unbind_simulation")
		_bound_to_router = false


func _physics_process(delta: float) -> void:
	if not _started or not is_authority():
		return
	step_fixed(delta)


func register_system(sys: SimSystem) -> void:
	if sys == null:
		return
	var sys_id: String = sys.get_system_id()
	if sys_id.is_empty():
		var logger: Node = get_node_or_null("/root/AppLogger") if is_inside_tree() else null
		if logger != null and logger.has_method("warn"):
			logger.call("warn", "simulation", "Refused SimSystem with empty system_id")
		return
	sys.root = self
	if sys.get_parent() == null:
		add_child(sys)
	_systems_by_id[sys_id] = sys
	_rebuild_order()


func attach_all_systems() -> void:
	## Instantiates and registers all 14 canonical SimSystems not yet attached.
	_collect_child_systems()
	for sys_id: String in SYSTEM_ORDER:
		if _systems_by_id.has(sys_id):
			continue
		var script_path: String = SYSTEM_SCRIPTS.get(sys_id, "")
		if script_path.is_empty() or not ResourceLoader.exists(script_path):
			continue
		var sys_script: GDScript = load(script_path) as GDScript
		if sys_script == null:
			continue
		var sys: SimSystem = sys_script.new() as SimSystem
		if sys == null:
			continue
		sys.name = sys_id.to_pascal_case() + "System"
		register_system(sys)


func _collect_child_systems() -> void:
	_systems_by_id.clear()
	for child: Node in get_children():
		if child is SimSystem:
			var sys: SimSystem = child as SimSystem
			var sys_id: String = sys.get_system_id()
			if not sys_id.is_empty():
				sys.root = self
				_systems_by_id[sys_id] = sys
	_rebuild_order()


func _rebuild_order() -> void:
	_ordered_systems.clear()
	for sys_id: String in SYSTEM_ORDER:
		if _systems_by_id.has(sys_id):
			_ordered_systems.append(_systems_by_id[sys_id])
	for sys_id: String in _systems_by_id.keys():
		if not SYSTEM_ORDER.has(sys_id):
			_ordered_systems.append(_systems_by_id[sys_id])


func get_system(system_id: String) -> SimSystem:
	if _systems_by_id.has(system_id):
		return _systems_by_id[system_id]
	return null


func has_system(system_id: String) -> bool:
	return _systems_by_id.has(system_id)


func get_systems() -> Array[SimSystem]:
	return _ordered_systems.duplicate()


func start_new_game() -> void:
	_collect_child_systems()
	_accumulator = 0.0
	for sys: SimSystem in _ordered_systems:
		sys.setup()
	_started = true


func set_started(active: bool) -> void:
	_started = active


func is_started() -> bool:
	return _started


func set_authority_override(mode: int) -> void:
	## -1 = defer to NetworkManager/multiplayer, 0 = force client, 1 = force authority.
	_authority_override = mode


func is_authority() -> bool:
	if _authority_override >= 0:
		return _authority_override == 1
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net != null and net.has_method("is_authority"):
		return bool(net.call("is_authority"))
	if multiplayer.has_multiplayer_peer():
		return multiplayer.is_server()
	return true


func step_fixed(delta: float) -> void:
	if not is_authority():
		return
	_accumulator += maxf(delta, 0.0)
	var max_steps: int = 10
	var steps: int = 0
	while _accumulator >= _tick_interval and steps < max_steps:
		_accumulator -= _tick_interval
		for sys: SimSystem in _ordered_systems:
			sys.tick(_tick_interval)
		steps += 1


func publish_delta(system_id: String, delta: Dictionary) -> int:
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null and router.has_method("publish_delta"):
		return int(router.call("publish_delta", system_id, delta))
	return GameConstants.NO_REVISION


func get_all_rng_states() -> Dictionary:
	var states: Dictionary = {}
	for sys: SimSystem in _ordered_systems:
		var state: Dictionary = sys.get_rng_state()
		if not state.is_empty():
			states[sys.get_system_id()] = state
	return states


func restore_all_rng_states(states: Dictionary) -> void:
	for sys_id: Variant in states.keys():
		var sys: SimSystem = get_system(str(sys_id))
		if sys != null and states[sys_id] is Dictionary:
			sys.restore_rng_state(states[sys_id] as Dictionary)
