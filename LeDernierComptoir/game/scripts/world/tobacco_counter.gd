class_name TobaccoCounter
extends ShelfRack

@export var customer_id: String = ""


func _init() -> void:
	super(GameConstants.STATION_TOBACCO_COUNTER)


func _ready() -> void:
	super()
	EventBus.customer_ordered.connect(_on_order)
	EventBus.customer_left.connect(_on_left)
	EventBus.customer_served.connect(_on_served)


func _on_order(id: String, order: Dictionary) -> void:
	for line: Dictionary in order.get("lines", []):
		if DataLoader.get_product(line.product_id).get("station_type") == station_type:
			customer_id = id
			return


func _on_left(id: String, _reason: String, _satisfaction: float) -> void:
	if id == customer_id:
		customer_id = ""


func _on_served(id: String, product: String, _peer: int) -> void:
	if customer_id == id and DataLoader.get_product(product).get("station_type") == station_type:
		customer_id = ""


func _actions(held: Dictionary) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	if held.is_empty():
		options = _products("take", CommandTypes.CMD_INTERACT_STATION)
	elif customer_id != "" and DataLoader.get_product(held.get("product_id", "")).get("requires_age_check", false):
		options.append(_command("serve", CommandTypes.CMD_SERVE_CUSTOMER,
			{"customer_id": customer_id, "item_id": held.item_id}))
	for option: Dictionary in options:
		option.age_check = true
	options.append_array(super(held))
	return options
