class_name DeliveryZone
extends StationNode

var crate_ids: Array[String] = []


func _init() -> void:
	super("delivery_zone")


func _ready() -> void:
	super()
	EventBus.crate_spawned.connect(_on_crate)
	EventBus.crate_received.connect(_on_received)


func _on_crate(crate: Dictionary) -> void:
	if not crate_ids.has(crate.crate_id):
		crate_ids.append(crate.crate_id)


func _on_received(id: String, _peer: int) -> void:
	crate_ids.erase(id)


func _actions(held: Dictionary) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	var id: String = crate_ids[0] if not crate_ids.is_empty() else ""
	if held.get("kind") == "crate":
		id = held.get("crate_id", held.item_id)
	if id != "":
		options.append(_command("receive", CommandTypes.CMD_RECEIVE_CRATE, {"crate_id": id}))
	options.append(_inspect(GameConstants.PANEL_SUPPLIERS))
	return options
