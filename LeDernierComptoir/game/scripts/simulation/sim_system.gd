class_name SimSystem
extends Node
## Base contract for every authoritative simulation system (ARCHITECTURE.md §7.1).
##
## Subclasses must remain completely headless-safe (no UI or 3D scene imports)
## and must route every shared state mutation through CommandRouter.publish_delta().

var root: SimulationRoot = null


func get_system_id() -> String:
	return ""


func get_handled_commands() -> Array[String]:
	return []


func setup() -> void:
	pass


func tick(_delta: float) -> void:
	pass


func handle_command(_peer_id: int, _cmd_type: String, _payload: Dictionary) -> Dictionary:
	return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)


func to_save_dict() -> Dictionary:
	return {}


func from_save_dict(_data: Dictionary) -> void:
	pass


func apply_delta(_delta: Dictionary) -> void:
	pass


func get_rng_state() -> Dictionary:
	return {}


func restore_rng_state(_state: Dictionary) -> void:
	pass


func publish_delta(delta: Dictionary) -> int:
	if root == null:
		return GameConstants.NO_REVISION
	return root.publish_delta(get_system_id(), delta)


func get_event_bus() -> Node:
	return get_node_or_null("/root/EventBus")


func get_data_loader() -> Node:
	return get_node_or_null("/root/DataLoader")


func get_logger() -> Node:
	return get_node_or_null("/root/AppLogger")
