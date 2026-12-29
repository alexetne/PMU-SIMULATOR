class_name CleaningSpot
extends StationNode

@export var spot_id: String = ""
@export_enum("dirty_table", "floor", "trash") var kind: String = "floor"


func _init() -> void:
	super("cleaning_spot")


func _actions(_held: Dictionary) -> Array[Dictionary]:
	return [_command("clean", CommandTypes.CMD_CLEAN_SPOT,
		{"spot_id": spot_id if spot_id != "" else station_id}, "CLEAN_" + kind.to_upper())]
