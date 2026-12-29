class_name PlayerSystem
extends SimSystem
## Fiches actives par connexion, persistantes par empreinte de reconnexion.
## Les déplacements empruntent le canal TransformSync, hors des deltas fiables.

var _next_product: int = 1
var _players: Dictionary[int, Dictionary] = {}
var _records: Dictionary[String, Dictionary] = {}
# Sans inventaire (scène de test), conserver les objets déposés par ce système.
var _loose_items: Dictionary[String, Dictionary] = {}


func get_system_id() -> String:
	return "players"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_PICKUP_ITEM, CommandTypes.CMD_DROP_ITEM,
		CommandTypes.CMD_STOCK_SHELF, CommandTypes.CMD_RECEIVE_CRATE,
		CommandTypes.CMD_INTERACT_STATION]


func setup() -> void:
	_next_product = 1
	_players.clear()
	_records.clear()
	_loose_items.clear()


func _system(id: String) -> SimSystem:
	return root.get_system(id) if root != null else null


func _error(code: String) -> Dictionary:
	return CommandTypes.make_result(false, code)


func get_active_peer_ids() -> Array[int]:
	return _players.keys()


func get_player(peer_id: int) -> Dictionary:
	return _players.get(peer_id, {}).duplicate(true)


func get_position(peer_id: int) -> Vector3:
	return _players.get(peer_id, {}).get("position", Vector3.ZERO)


func is_in_range(peer_id: int, target: Vector3) -> bool:
	var reach: float = GameConstants.INTERACTION_RANGE + GameConstants.INTERACTION_RANGE_TOLERANCE
	return _players.has(peer_id) and get_position(peer_id).distance_squared_to(target) <= reach * reach


func get_held_item(peer_id: int) -> Dictionary:
	return _players.get(peer_id, {}).get("held_item", {}).duplicate(true)


func register_player(peer_id: int, player_name: String, token_hash: String = "") -> void:
	if peer_id <= 0:
		return
	if _players.has(peer_id):
		if token_hash.is_empty() or _players[peer_id].token_hash == token_hash:
			return
		unregister_player(peer_id)
	var key: String = token_hash if token_hash != "" else "peer_%d" % peer_id
	var record: Dictionary = _records.get(key, {})
	if record.is_empty():
		var spawn: Vector3 = GameConstants.PLAYER_SPAWNS[0]
		for point: Vector3 in GameConstants.PLAYER_SPAWNS:
			if not _players.values().any(func(other: Dictionary) -> bool: return other.position.distance_to(point) < 0.6):
				spawn = point
				break
		record = {"position": spawn, "yaw": 0.0, "pitch": 0.0, "held_item": {}}
	elif _players.erase(record.peer_id):
		# Une sauvegarde peut contenir le même joueur avec son ancien identifiant.
		_publish({"event": "despawn", "peer_id": record.peer_id})
	record.merge({"peer_id": peer_id, "name": player_name, "token_hash": token_hash}, true)
	_records[key] = record
	_players[peer_id] = record
	var public_record: Dictionary = record.duplicate(true)
	public_record.erase("token_hash")
	_publish({"event": "spawn", "peer_id": peer_id, "player": public_record})


func unregister_player(peer_id: int) -> void:
	if not _players.has(peer_id):
		return
	if not get_held_item(peer_id).is_empty():
		_drop(peer_id, {"position": get_position(peer_id)})
	_players[peer_id].peer_id = 0
	_players.erase(peer_id)
	_publish({"event": "despawn", "peer_id": peer_id})


func set_player_transform(peer_id: int, pos: Vector3, yaw: float, pitch: float) -> void:
	if not _players.has(peer_id) or not pos.is_finite() or not is_finite(yaw) or not is_finite(pitch):
		return
	_players[peer_id].position = pos
	_players[peer_id].yaw = yaw
	_players[peer_id].pitch = pitch


func _publish(delta: Dictionary) -> int:
	var revision: int = publish_delta(delta)
	_notify(delta)
	return revision


func _notify(delta: Dictionary) -> void:
	var peer_id: int = delta.peer_id
	match delta.event:
		"spawn":
			EventBus.player_spawned.emit(peer_id)
			if not delta.player.held_item.is_empty():
				EventBus.held_item_changed.emit(peer_id, get_held_item(peer_id))
		"despawn":
			EventBus.player_despawned.emit(peer_id)
		"hands":
			EventBus.held_item_changed.emit(peer_id, get_held_item(peer_id))
		"station":
			EventBus.station_interacted.emit(delta.station_id, delta.action, peer_id)


func apply_delta(delta: Dictionary) -> void:
	var peer_id: int = delta.get("peer_id", 0)
	match delta.get("event"):
		"spawn":
			_players[peer_id] = delta.player.duplicate(true)
			_players[peer_id].token_hash = ""
		"despawn":
			_players.erase(peer_id)
		"hands":
			if not _players.has(peer_id):
				return
			_players[peer_id].held_item = delta.item.duplicate(true)
		"station":
			pass
		_:
			return
	_notify(delta)


func _set_hands(peer_id: int, item: Dictionary) -> int:
	_players[peer_id].held_item = item.duplicate(true)
	return _publish({"event": "hands", "peer_id": peer_id, "item": item.duplicate(true)})


func _world_item(item_id: String) -> Dictionary:
	var inventory: SimSystem = _system("inventory")
	if inventory == null:
		return _loose_items.get(item_id, {}).duplicate(true)
	if inventory.has_method("get_item"):
		var item: Dictionary = inventory.call("get_item", item_id)
		if not item.is_empty():
			return item.duplicate(true)
	if inventory.has_method("get_crate"):
		var crate: Dictionary = inventory.call("get_crate", item_id)
		if not crate.is_empty():
			return crate.merged({"item_id": item_id, "kind": "crate"})
	return {}


func give_item(peer_id: int, item_id: String) -> Dictionary:
	if root != null and not root.is_authority():
		return _error(GameConstants.ERR_UNAUTHORIZED)
	if not _players.has(peer_id) or item_id.is_empty():
		return _error(GameConstants.ERR_NOT_FOUND)
	if not get_held_item(peer_id).is_empty():
		return _error(GameConstants.ERR_HANDS_FULL)
	var item: Dictionary = _world_item(item_id)
	var inventory: SimSystem = _system("inventory")
	if inventory == null:
		# Appel interne de création uniquement. La commande exige un objet existant.
		if item.is_empty():
			item = {"item_id": item_id, "kind": "product", "product_id": item_id,
				"quantity": 1, "position": get_position(peer_id)}
		_loose_items.erase(item_id)
	elif item.is_empty():
		return _error(GameConstants.ERR_NOT_FOUND)
	elif item.has("crate_id"):
		if not inventory.has_method("remove_crate") or not inventory.call("remove_crate", item_id):
			return _error(GameConstants.ERR_NOT_FOUND)
	elif not inventory.call("remove_item", item_id):
		return _error(GameConstants.ERR_NOT_FOUND)
	var revision: int = _set_hands(peer_id, item)
	return CommandTypes.make_result(true, GameConstants.OK, {"item": item, "item_id": item_id}, revision)


func take_held_item(peer_id: int, item_id: String = "") -> Dictionary:
	if root != null and not root.is_authority():
		return _error(GameConstants.ERR_UNAUTHORIZED)
	var item: Dictionary = get_held_item(peer_id)
	if item.is_empty():
		return _error(GameConstants.ERR_HANDS_EMPTY)
	if item_id != "" and item_id != item.item_id:
		return _error(GameConstants.ERR_NOT_FOUND)
	var revision: int = _set_hands(peer_id, {})
	return CommandTypes.make_result(true, GameConstants.OK, {"item": item, "item_id": item.item_id}, revision)


func handle_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if root != null and not root.is_authority():
		return _error(GameConstants.ERR_UNAUTHORIZED)
	if not _players.has(peer_id):
		return _error(GameConstants.ERR_NOT_CONNECTED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		CommandTypes.CMD_PICKUP_ITEM:
			if not get_held_item(peer_id).is_empty():
				return _error(GameConstants.ERR_HANDS_FULL)
			var item: Dictionary = _world_item(payload.item_id)
			if item.is_empty():
				return _error(GameConstants.ERR_NOT_FOUND)
			if not is_in_range(peer_id, _vector(item.position)):
				return _error(GameConstants.ERR_OUT_OF_RANGE)
			return give_item(peer_id, payload.item_id)
		CommandTypes.CMD_DROP_ITEM:
			return _drop(peer_id, payload)
		CommandTypes.CMD_RECEIVE_CRATE:
			return _receive(peer_id, payload.crate_id)
		CommandTypes.CMD_STOCK_SHELF, CommandTypes.CMD_INTERACT_STATION:
			return _station(peer_id, cmd_type, payload)
	return _error(GameConstants.ERR_INVALID_CMD)


func _drop(peer_id: int, payload: Dictionary) -> Dictionary:
	var item: Dictionary = get_held_item(peer_id)
	if item.is_empty():
		return _error(GameConstants.ERR_HANDS_EMPTY)
	if payload.get("item_id", item.item_id) != item.item_id:
		return _error(GameConstants.ERR_NOT_FOUND)
	if not is_in_range(peer_id, payload.position):
		return _error(GameConstants.ERR_OUT_OF_RANGE)
	var target_id: String = payload.get("target_id", "")
	if target_id != "":
		var target: Dictionary = _find_station(target_id)
		if target.get("type") != GameConstants.STATION_TRASH_BIN:
			return _error(GameConstants.ERR_NOT_FOUND)
		if not is_in_range(peer_id, target.position):
			return _error(GameConstants.ERR_OUT_OF_RANGE)
		return take_held_item(peer_id)
	if GameConstants.is_structural_cell(GameConstants.world_to_cell(payload.position)):
		return _error(GameConstants.ERR_CELL_BLOCKED)
	item.position = payload.position
	var inventory: SimSystem = _system("inventory")
	if inventory != null:
		var id: String
		if item.has("crate_id"):
			id = inventory.call("add_crate", item.order_id, item.product_id, item.quantity, item.position)
		else:
			id = inventory.call("spawn_item", item)
		if id.is_empty():
			return _error(GameConstants.ERR_CELL_BLOCKED)
		item.item_id = id
	else:
		_loose_items[item.item_id] = item
	var result: Dictionary = take_held_item(peer_id)
	result.data = {"item_id": item.item_id}
	return result


func _receive(peer_id: int, crate_id: String) -> Dictionary:
	var inventory: SimSystem = _system("inventory")
	if inventory == null:
		return _error(GameConstants.ERR_NOT_FOUND)
	var held: Dictionary = get_held_item(peer_id)
	if held.get("kind") == "crate" and held.get("crate_id", held.get("item_id")) == crate_id:
		if not inventory.has_method("add_to_reserve"):
			return _error(GameConstants.ERR_WRONG_STATE)
		var result: Dictionary = inventory.call("add_to_reserve", held.product_id, held.quantity)
		if result.ok:
			result.data = {"product_id": held.product_id, "quantity": held.quantity}
			result.revision = _set_hands(peer_id, {})
		return result
	var crate: Dictionary = _world_item(crate_id)
	if not crate.is_empty() and not is_in_range(peer_id, _vector(crate.position)):
		return _error(GameConstants.ERR_OUT_OF_RANGE)
	if inventory.has_method("unpack_crate"):
		return inventory.call("unpack_crate", crate_id, peer_id)
	return inventory.handle_command(peer_id, CommandTypes.CMD_RECEIVE_CRATE, {"crate_id": crate_id})


func _find_station(id: String) -> Dictionary:
	var construction: SimSystem = _system("construction")
	if construction != null and construction.has_method("get_furniture_list"):
		for entry: Dictionary in construction.call("get_furniture_list"):
			if entry.get("station_id") == id:
				var data: Dictionary = DataLoader.get_furniture(entry.furniture_id)
				var size: Vector2i = Vector2i(data.get("grid_w", 1), data.get("grid_h", 1))
				var cell: Variant = entry.get("cell")
				if cell is String:
					cell = GameConstants.key_to_cell(cell)
				if not cell is Vector2i or cell == Vector2i.MAX:
					return {}
				var area: Rect2i = GameConstants.get_footprint(cell, size, int(entry.get("rotation", 0)))
				var type: String = entry.get("station_type", id.get_slice("_", 0))
				for known: String in GameConstants.STATION_TYPES:
					if id.begins_with(known + "_"):
						type = known
						break
				return {"type": type, "position": GameConstants.get_footprint_center(area)}
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station.id == id and (construction == null or station.furniture_id == ""):
			var area: Rect2i = GameConstants.get_footprint(station.cell, station.size, station.rotation)
			return {"type": station.type, "position": GameConstants.get_footprint_center(area)}
	return {}


func _station(peer_id: int, cmd: String, payload: Dictionary) -> Dictionary:
	if payload.station_id.is_empty():
		return _error(GameConstants.ERR_INVALID_PAYLOAD)
	var station: Dictionary = _find_station(payload.station_id)
	if station.is_empty():
		return _error(GameConstants.ERR_NOT_FOUND)
	if not is_in_range(peer_id, station.position):
		return _error(GameConstants.ERR_OUT_OF_RANGE)
	var action: String = payload.get("action", cmd)
	if action == CommandTypes.CMD_STOCK_SHELF and cmd != action:
		return _error(GameConstants.ERR_INVALID_PAYLOAD)
	var inventory: SimSystem = _system("inventory")
	var maintenance: SimSystem = _system("maintenance")
	var result: Dictionary
	match action:
		"prepare", "prepare_drink", "repair", "clean":
			if maintenance == null:
				return _error(GameConstants.ERR_NOT_FOUND)
			if action == "repair":
				result = maintenance.handle_command(peer_id, CommandTypes.CMD_REPAIR_STATION, {"station_id": payload.station_id})
			elif action == "clean":
				result = maintenance.call("clean_spot", payload.station_id, peer_id)
			else:
				var drink: String = payload.get("product_id", "")
				if DataLoader.get_product(drink).get("station_type") != station.type:
					return _error(GameConstants.ERR_INVALID_PAYLOAD)
				result = maintenance.call("start_preparation", payload.station_id, drink, peer_id)
		"stock_shelf", "take":
			if inventory == null:
				return _error(GameConstants.ERR_NOT_FOUND)
			var product: String = payload.get("product_id", "")
			var quantity: int = payload.get("quantity", 0)
			if quantity <= 0 or DataLoader.get_product(product).get("station_type") != station.type:
				return _error(GameConstants.ERR_INVALID_PAYLOAD)
			if action == "take":
				result = _take_product(peer_id, inventory, product, quantity)
			else:
				result = _restock(peer_id, inventory, payload)
		"watch":
			if station.type != GameConstants.STATION_TELEVISION:
				return _error(GameConstants.ERR_WRONG_STATE)
			result = CommandTypes.make_result(true, GameConstants.OK)
		"use":
			if station.type == GameConstants.STATION_TRASH_BIN:
				result = take_held_item(peer_id)
			elif station.type == GameConstants.STATION_SINK:
				result = CommandTypes.make_result(true, GameConstants.OK)
			else:
				return _error(GameConstants.ERR_WRONG_STATE)
		_:
			return _error(GameConstants.ERR_INVALID_PAYLOAD)
	if result.ok:
		result.revision = _publish({"event": "station", "peer_id": peer_id,
			"station_id": payload.station_id, "action": action})
	return result


func _take_product(peer_id: int, inventory: SimSystem, product: String, quantity: int) -> Dictionary:
	if not get_held_item(peer_id).is_empty():
		return _error(GameConstants.ERR_HANDS_FULL)
	var reservation: String = "hand_%d" % peer_id
	var result: Dictionary = inventory.call("reserve", product, quantity, reservation)
	if not result.ok:
		return result
	result = inventory.call("consume_reservation", reservation)
	if not result.ok:
		inventory.call("release_reservation", reservation)
		return result
	var item: Dictionary = {"kind": "product", "item_id": "product_%d" % _next_product,
		"product_id": product, "quantity": quantity, "position": get_position(peer_id)}
	_next_product += 1
	return CommandTypes.make_result(true, GameConstants.OK, {"item_id": item.item_id}, _set_hands(peer_id, item))


func _restock(peer_id: int, inventory: SimSystem, payload: Dictionary) -> Dictionary:
	var held: Dictionary = get_held_item(peer_id)
	var id: String = payload.product_id
	var count: int = payload.quantity
	if held.get("kind") != "crate":
		return inventory.call("move_to_shelf", payload.station_id, id, count)
	if held.product_id != id or held.quantity < count:
		return _error(GameConstants.ERR_INSUFFICIENT_STOCK)
	if not inventory.has_method("add_to_reserve") or not inventory.has_method("get_shelf_capacity"):
		return _error(GameConstants.ERR_WRONG_STATE)
	var capacity: int = inventory.call("get_shelf_capacity", id)
	if capacity - inventory.call("get_quantity", id, GameConstants.LOCATION_SHELF) < count:
		return _error(GameConstants.ERR_CAPACITY_FULL)
	var result: Dictionary = inventory.call("add_to_reserve", id, count)
	if not result.ok:
		return result
	result = inventory.call("move_to_shelf", payload.station_id, id, count)
	if not result.ok:
		inventory.call("remove_from_reserve", id, count)
		return result
	held.quantity -= count
	result.revision = _set_hands(peer_id, held if held.quantity > 0 else {})
	return result


func _vector(value: Variant) -> Vector3:
	if value is Array and value.size() == 3:
		return Vector3(value[0], value[1], value[2])
	return value if value is Vector3 else Vector3.INF


func to_save_dict() -> Dictionary:
	var records: Dictionary = {}
	for key: String in _records:
		var record: Dictionary = _records[key].duplicate(true)
		record.erase("token_hash")
		var pos: Vector3 = record.position
		record.position = [pos.x, pos.y, pos.z]
		if record.held_item.has("position"):
			pos = _vector(record.held_item.position)
			record.held_item.position = [pos.x, pos.y, pos.z]
		records[key] = record
	return {"records": records, "next_product": _next_product}


func from_save_dict(data: Dictionary) -> void:
	setup()
	_next_product = int(data.get("next_product", 1))
	for key: String in data.get("records", {}):
		var record: Dictionary = data.records[key].duplicate(true)
		var peer_id: int = int(record.get("peer_id", 0))
		record.peer_id = peer_id
		record.token_hash = "" if key.begins_with("peer_") else key
		record.position = _vector(record.get("position", GameConstants.PLAYER_SPAWNS[0]))
		record.merge({"held_item": {}, "yaw": 0.0, "pitch": 0.0, "name": ""})
		if record.held_item.has("position"):
			record.held_item.position = _vector(record.held_item.position)
		if record.held_item.has("quantity"):
			record.held_item.quantity = int(record.held_item.quantity)
		_records[key] = record
		if peer_id > 0:
			_players[peer_id] = record
