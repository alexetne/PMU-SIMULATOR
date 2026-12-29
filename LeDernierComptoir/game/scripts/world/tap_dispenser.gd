class_name TapDispenser
extends StationNode


func _init() -> void:
	super(GameConstants.STATION_TAP_DISPENSER)


func _actions(held: Dictionary) -> Array[Dictionary]:
	return _drinks(held)
