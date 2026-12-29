class_name ShelfRack
extends StationNode


func _init(type: String = GameConstants.STATION_SHELF) -> void:
	super(type)


func _actions(held: Dictionary) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	if held.get("kind") == "crate":
		if DataLoader.get_product(held.product_id).get("station_type") == station_type:
			options.append(_command("restock", CommandTypes.CMD_STOCK_SHELF,
				{"station_id": station_id, "product_id": held.product_id, "quantity": int(held.quantity)}))
	else:
		options = _products("restock", CommandTypes.CMD_STOCK_SHELF)
	options.insert(mini(1, options.size()), _inspect())
	return options
