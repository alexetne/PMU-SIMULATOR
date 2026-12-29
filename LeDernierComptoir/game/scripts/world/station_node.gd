class_name StationNode
extends StaticBody3D
## Présentation uniquement. Les actions décrivent des commandes ou un panneau local.

@export var station_id: String = ""
@export var station_type: String = ""
@export var indicator_height: float = 0.65
var broken: bool = false:
	set(value):
		broken = value
		_refresh_indicator()
var busy: bool = false:
	set(value):
		busy = value
		_refresh_indicator()
var ready_item_id: String = ""
var _indicator: Label3D


func _init(type: String = "") -> void:
	station_type = type
	collision_layer = 4
	collision_mask = 0


func _ready() -> void:
	EventBus.station_broken_down.connect(_on_broken)
	EventBus.repair_started.connect(_on_repair)
	EventBus.station_repaired.connect(_on_repaired)
	EventBus.preparation_started.connect(_on_preparing)
	EventBus.preparation_completed.connect(_on_ready_item)
	EventBus.preparation_cancelled.connect(_on_cancelled)
	EventBus.world_item_removed.connect(_on_removed)
	EventBus.held_item_changed.connect(_on_held_item)
	_refresh_indicator()


func get_display_name_key() -> String:
	return "STATION_" + station_type.to_upper()


func get_interactions(held_item: Dictionary) -> Array[Dictionary]:
	if busy:
		return []
	if broken:
		return [_command("repair", CommandTypes.CMD_REPAIR_STATION, {"station_id": station_id})]
	if not ready_item_id.is_empty() and held_item.is_empty():
		return [_command("pickup", CommandTypes.CMD_PICKUP_ITEM, {"item_id": ready_item_id})]
	return _actions(held_item)


func _actions(_held: Dictionary) -> Array[Dictionary]:
	if station_type == GameConstants.STATION_SINK or station_type == GameConstants.STATION_TRASH_BIN:
		return [_use("use")]
	return [_inspect()]


func _command(action: String, cmd: String, payload: Dictionary, label: String = "") -> Dictionary:
	return {"action": action, "label_key": label if label != "" else "ACTION_" + action.to_upper(),
		"cmd_type": cmd, "payload": payload}


func _use(action: String) -> Dictionary:
	return _command(action, CommandTypes.CMD_INTERACT_STATION, {"station_id": station_id, "action": action})


func _inspect(panel: String = GameConstants.PANEL_INVENTORY) -> Dictionary:
	return _command("inspect", "", {"panel_id": panel})


func _products(action: String, cmd: String) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	for product: Dictionary in DataLoader.get_all_products():
		if product.station_type != station_type:
			continue
		var payload: Dictionary = {"station_id": station_id, "product_id": product.id}
		if cmd != CommandTypes.CMD_PREPARE_DRINK:
			payload["quantity"] = 1
		if cmd == CommandTypes.CMD_INTERACT_STATION:
			payload["action"] = action
		options.append(_command(action, cmd, payload, product.name_key))
	return options


func _drinks(held: Dictionary) -> Array[Dictionary]:
	if not ready_item_id.is_empty() or not held.is_empty():
		return []
	return _products("prepare", CommandTypes.CMD_PREPARE_DRINK)


func _refresh_indicator() -> void:
	if not is_inside_tree():
		return
	if not busy and not broken:
		if _indicator != null:
			_indicator.hide()
		return
	if _indicator == null:
		_indicator = Label3D.new()
		_indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_indicator.pixel_size = 0.004
		_indicator.position.y = indicator_height
		add_child(_indicator)
	_indicator.text = "…" if busy else "!"
	_indicator.modulate = Color("#ffc24b") if busy else Color("#ff5642")
	_indicator.show()


func _on_broken(id: String) -> void:
	if id == station_id:
		busy = false
		broken = true


func _on_repair(id: String, _seconds: float, _peer: int) -> void:
	if id == station_id:
		busy = true


func _on_repaired(id: String, _peer: int) -> void:
	if id == station_id:
		broken = false
		busy = false


func _on_preparing(id: String, _product: String, _seconds: float, _peer: int) -> void:
	if id == station_id:
		busy = true


func _on_ready_item(id: String, _product: String, item_id: String) -> void:
	if id == station_id:
		ready_item_id = item_id
		busy = false


func _on_cancelled(id: String, _reason: String) -> void:
	if id == station_id:
		busy = false


func _on_removed(item_id: String) -> void:
	if item_id == ready_item_id:
		ready_item_id = ""


func _on_held_item(_peer: int, item: Dictionary) -> void:
	_on_removed(item.get("item_id", ""))
