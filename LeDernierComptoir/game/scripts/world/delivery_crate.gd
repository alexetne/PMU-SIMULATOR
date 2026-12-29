class_name DeliveryCrate
extends StationNode

@export var crate_id: String = ""


func _init() -> void:
	super("delivery_crate")
	collision_layer = 8


func _actions(held: Dictionary) -> Array[Dictionary]:
	var id: String = crate_id if crate_id != "" else station_id
	var options: Array[Dictionary] = []
	if held.is_empty():
		options.append(_command("pickup", CommandTypes.CMD_PICKUP_ITEM, {"item_id": id}))
	elif held.get("crate_id", held.get("item_id")) == id:
		options.append(_command("drop", CommandTypes.CMD_DROP_ITEM,
			{"item_id": held.item_id, "position": global_position if is_inside_tree() else position}))
	else:
		return [_inspect()]
	options.append(_command("unpack", CommandTypes.CMD_RECEIVE_CRATE, {"crate_id": id}))
	return options
