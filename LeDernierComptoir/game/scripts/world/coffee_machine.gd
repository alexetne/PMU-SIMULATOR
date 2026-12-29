class_name CoffeeMachine
extends StationNode


func _init() -> void:
	super(GameConstants.STATION_COFFEE_MACHINE)


func _actions(held: Dictionary) -> Array[Dictionary]:
	return _drinks(held)
