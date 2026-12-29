class_name ConstructionSystem
extends SimSystem

const STATION_BY_CAPACITY: Dictionary = {
	"shelf": GameConstants.STATION_SHELF, "reserve": GameConstants.STATION_RESERVE_SHELF,
	"fridge": GameConstants.STATION_FRIDGE, "press": GameConstants.STATION_NEWSPAPER_STAND,
	"regulated": GameConstants.STATION_TOBACCO_COUNTER,
}
const FACING: Array[Vector2i] = [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT]

var _catalog: Node
var _navigation := FloorNavigationGrid.new()
var _furniture: Dictionary = {}
var _surfaces: Dictionary = {}
var _rooms: Array[String] = []
var _next_uid: int = 1
var _upgrades: UpgradeSystem
var _economy: EconomySystem


func _data() -> Node:
	if _catalog == null:
		_catalog = get_data_loader()
	return _catalog


func get_system_id() -> String:
	return "construction"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_PLACE_FURNITURE, CommandTypes.CMD_MOVE_FURNITURE,
			CommandTypes.CMD_REMOVE_FURNITURE, CommandTypes.CMD_RENOVATE_SURFACE]


func setup() -> void:
	_catalog = get_data_loader()
	_upgrades = root.get_system("upgrades") as UpgradeSystem
	_economy = root.get_system("economy") as EconomySystem
	_surfaces.clear()
	_rooms.clear()
	_next_uid = 1
	for style: Dictionary in _data().get_all_renovations():
		if style.is_default:
			_surfaces[style.type] = style.id
	_reset_grid()
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station.furniture_id != "":
			_insert(_entry(station.id, station.furniture_id, station.cell, station.rotation))
	for chair: Dictionary in GameConstants.DEFAULT_CHAIRS:
		var entry: Dictionary = _entry(chair.id, "bistro_chair", chair.cell, chair.rotation)
		entry["table_id"] = chair.table_id
		_insert(entry)


func _reset_grid() -> void:
	_furniture.clear()
	_navigation.setup() # Le comptoir est fixe, y compris après un chargement.
	_navigation.chair_footprints.clear()
	_navigation.required_access_cells.clear()
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station.furniture_id == "":
			_navigation.required_access_cells[station.id] = station.use_cell
			if station.solid:
				_navigation.set_cells_solid(GameConstants.get_footprint(station.cell, station.size, station.rotation), true)


func _entry(uid: String, id: String, cell: Vector2i, rotation: int) -> Dictionary:
	var definition: Dictionary = _data().get_furniture(id)
	var type: String = STATION_BY_CAPACITY.get(definition.capacity_type, "")
	if definition.category == "seating" and definition.capacity_type != "seats":
		type = GameConstants.STATION_TABLE
	elif id == "wall_tv":
		type = GameConstants.STATION_TELEVISION
	elif id == "trash_bin":
		type = GameConstants.STATION_TRASH_BIN
	return {"uid": uid, "furniture_id": id, "cell": cell, "rotation": rotation,
			"station_id": uid if type != "" else "", "station_type": type}


func _area(entry: Dictionary) -> Rect2i:
	var definition: Dictionary = _data().get_furniture(entry.furniture_id)
	return GameConstants.get_footprint(entry.cell, Vector2i(definition.grid_w, definition.grid_h), entry.rotation)


func _is_seat(entry: Dictionary) -> bool:
	return _data().get_furniture(entry.furniture_id).capacity_type == "seats"


func _track_access(entry: Dictionary) -> void:
	var area: Rect2i = _area(entry)
	if _is_seat(entry):
		_navigation.chair_footprints[entry.uid] = area
	elif entry.station_id != "":
		for station: Dictionary in GameConstants.DEFAULT_STATIONS:
			if station.id == entry.station_id and station.cell == entry.cell and station.rotation == entry.rotation:
				_navigation.required_access_cells[entry.station_id] = station.use_cell
				return
		var face: Vector2i = FACING[entry.rotation]
		var access: Vector2i = area.position + Vector2i(Vector2(area.size) * 0.5)
		if face.x != 0:
			access.x = area.end.x if face.x > 0 else area.position.x - 1
		else:
			access.y = area.end.y if face.y > 0 else area.position.y - 1
		_navigation.required_access_cells[entry.station_id] = access


func _forget_access(entry: Dictionary) -> void:
	_navigation.chair_footprints.erase(entry.uid)
	_navigation.required_access_cells.erase(entry.station_id)


func _insert(entry: Dictionary) -> void:
	_furniture[entry.uid] = entry
	_track_access(entry)
	if entry.furniture_id != "wall_tv":
		_navigation.set_cells_solid(_area(entry), true)


func get_navigation() -> FloorNavigationGrid:
	return _navigation


func get_furniture_list() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.assign(_furniture.values().duplicate(true))
	return result


func get_furniture_by_uid(uid: String) -> Dictionary:
	return _furniture.get(uid, {}).duplicate(true)


func get_station_ids(station_type: String) -> Array[String]:
	var ids: Array[String] = []
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station.furniture_id == "" and station.type == station_type:
			ids.append(station.id)
	for entry: Dictionary in _furniture.values():
		if entry.station_type == station_type and entry.station_id != "":
			ids.append(entry.station_id)
	return ids


func _occupied(entry: Dictionary) -> bool:
	var customers: Node = root.get_system("customers")
	if _is_seat(entry) and customers != null and customers.has_method("is_seat_occupied"):
		if customers.is_seat_occupied(entry.uid):
			return true
	for cell: Vector2i in _navigation.actor_cells.values():
		if _area(entry).has_point(cell):
			return true
	return false


func get_free_seat() -> Dictionary:
	for entry: Dictionary in _furniture.values():
		if not _is_seat(entry) or _occupied(entry):
			continue
		var access: Vector2i = _navigation.get_access_cell(_area(entry), GameConstants.STREET_SPAWNS[0])
		if access != Vector2i.MAX:
			var seat: Dictionary = entry.duplicate()
			seat.id = seat.uid
			seat.use_cell = access
			seat.position = GameConstants.cell_to_world(entry.cell)
			return seat
	return {}


func get_surfaces() -> Dictionary:
	return _surfaces.duplicate()


func is_room_unlocked(room_id: String) -> bool:
	if room_id in [GameConstants.ZONE_BAR, GameConstants.ZONE_RESERVE, GameConstants.ZONE_RESTROOM]:
		return true
	if room_id not in ["terrace", "backroom"]:
		return false
	return room_id in _rooms or (_upgrades != null and _upgrades.has_flag("unlock_" + room_id))


func get_total_appeal_bonus() -> float:
	var appeal: float = 0.0
	for entry: Dictionary in _furniture.values():
		appeal += _data().get_furniture(entry.furniture_id).appeal_bonus
	for id: String in _surfaces.values():
		appeal += _data().get_renovation(id).appeal_bonus
	return minf(appeal, _data().get_economy_balance().ambiance.appeal_cap)


func _missing_upgrade(definition: Dictionary) -> bool:
	return definition.requires_upgrade != "" and (_upgrades == null or not _upgrades.has_upgrade(definition.requires_upgrade))


func _error(code: String) -> Dictionary:
	return CommandTypes.make_result(false, code)


func can_place(furniture_id: String, cell: Vector2i, rotation: int, ignored_uid: String = "") -> Dictionary:
	var definition: Dictionary = _data().get_furniture(furniture_id)
	if definition.is_empty():
		return _error(GameConstants.ERR_NOT_FOUND)
	if rotation < 0 or rotation > 3 or (not definition.rotatable and rotation != 0):
		return _error(GameConstants.ERR_INVALID_PAYLOAD)
	if _missing_upgrade(definition):
		return _error(GameConstants.ERR_PREREQ_MISSING)
	var previous: Dictionary = _furniture.get(ignored_uid, {})
	if ignored_uid != "" and previous.get("furniture_id") != furniture_id:
		return _error(GameConstants.ERR_NOT_FOUND)
	if not previous.is_empty() and _occupied(previous):
		return _error(GameConstants.ERR_WRONG_STATE)
	var candidate: Dictionary = _entry(ignored_uid if ignored_uid != "" else "preview", furniture_id, cell, rotation)
	var area: Rect2i = _area(candidate)
	if not GameConstants.is_cell_in_bounds(cell) or not GameConstants.GRID_REGION.encloses(area):
		return _error(GameConstants.ERR_ZONE_FORBIDDEN)
	var old: Rect2i = Rect2i() if previous.is_empty() else _area(previous)
	var wall: bool = furniture_id == "wall_tv"
	for x: int in range(cell.x, area.end.x):
		for z: int in range(cell.y, area.end.y):
			var point := Vector2i(x, z)
			var center: Vector3 = GameConstants.cell_to_world(point)
			for door: Rect2 in GameConstants.DOORS.values():
				if door.has_point(Vector2(center.x, center.z)):
					return _error(GameConstants.ERR_NAV_BLOCKED)
			var zone: String = GameConstants.get_zone_at(center)
			if not GameConstants.is_placement_allowed(definition.zone, zone) or not is_room_unlocked(zone):
				return _error(GameConstants.ERR_ZONE_FORBIDDEN)
			if GameConstants.is_structural_cell(point) or GameConstants.DEFAULT_COUNTER_CELLS.has_point(point):
				return _error(GameConstants.ERR_CELL_BLOCKED)
			if not wall and not old.has_point(point) and not _navigation.is_walkable(point):
				return _error(GameConstants.ERR_CELL_BLOCKED)
	if wall:
		for entry: Dictionary in _furniture.values():
			if entry.uid != ignored_uid and entry.furniture_id == furniture_id and _area(entry).intersects(area):
				return _error(GameConstants.ERR_CELL_BLOCKED)
	else:
		var players: Node = root.get_system("players")
		if players != null and players.has_method("get_active_peer_ids"):
			for peer: int in players.get_active_peer_ids():
				if area.has_point(GameConstants.world_to_cell(players.get_position(peer))):
					return _error(GameConstants.ERR_NAV_BLOCKED)
	# Tester le nouvel accès au lieu de conserver l'ancien pendant le déplacement.
	_track_access(candidate)
	var blocked: bool = _navigation.would_block(Rect2i() if wall else area, Rect2i() if wall else old)
	_forget_access(candidate)
	if not previous.is_empty():
		_track_access(previous)
	if blocked:
		return _error(GameConstants.ERR_NAV_BLOCKED)
	if previous.is_empty() and _economy != null and not _economy.can_afford(definition.cost):
		return _error(GameConstants.ERR_INSUFFICIENT_FUNDS)
	return CommandTypes.make_result(true, GameConstants.OK)


func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not root.is_authority():
		return _error(GameConstants.ERR_UNAUTHORIZED)
	if cmd_type not in get_handled_commands():
		return _error(GameConstants.ERR_INVALID_CMD)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	if _economy == null:
		return _error(GameConstants.ERR_WRONG_STATE)
	if cmd_type == CommandTypes.CMD_RENOVATE_SURFACE:
		return _renovate(payload.surface_id, payload.style_id)
	var uid: String = payload.get("furniture_uid", "")
	var id: String = payload.get("furniture_id", "")
	if cmd_type != CommandTypes.CMD_PLACE_FURNITURE:
		if not _furniture.has(uid):
			for station: Dictionary in GameConstants.DEFAULT_STATIONS:
				if station.id == uid and station.furniture_id == "":
					return _error(GameConstants.ERR_WRONG_STATE)
			return _error(GameConstants.ERR_NOT_FOUND)
		id = _furniture[uid].furniture_id
		if cmd_type == CommandTypes.CMD_REMOVE_FURNITURE:
			return _remove(_furniture[uid])
	var cell := Vector2i(payload.cell_x, payload.cell_z)
	if cell.x != payload.cell_x or cell.y != payload.cell_z:
		return _error(GameConstants.ERR_ZONE_FORBIDDEN)
	check = can_place(id, cell, payload.rotation, uid)
	if not check.ok:
		return check
	if uid == "":
		uid = "furn_%d" % _next_uid
		var payment: Dictionary = _economy.debit(_data().get_furniture(id).cost, "furniture", {"uid": uid, "furniture_id": id})
		if not payment.ok:
			return payment
		return _commit({"placed": _entry(uid, id, cell, payload.rotation), "next_uid": _next_uid + 1}, {"uid": uid})
	return _commit({"moved": _entry(uid, id, cell, payload.rotation)})


func _remove(entry: Dictionary) -> Dictionary:
	if _occupied(entry):
		return _error(GameConstants.ERR_WRONG_STATE)
	var inventory: Node = root.get_system("inventory")
	if inventory != null and entry.station_id != "":
		for product: Dictionary in _data().get_all_products():
			if inventory.get_quantity(product.id, entry.station_id) > 0:
				return _error(GameConstants.ERR_WRONG_STATE)
	var definition: Dictionary = _data().get_furniture(entry.furniture_id)
	var refund: float = GameConstants.round_money(definition.cost * definition.sell_refund_ratio)
	var credit: Dictionary = _economy.credit(refund, "refund", {"uid": entry.uid})
	if not credit.ok:
		return credit
	return _commit({"removed": entry.uid, "refund": refund}, {"refund": refund})


func _renovate(surface: String, id: String) -> Dictionary:
	var style: Dictionary = _data().get_renovation(id)
	if style.is_empty():
		return _error(GameConstants.ERR_NOT_FOUND)
	var room_id: String = style.get("room_id", "")
	if style.type != surface and not (style.type == "room" and room_id != "" and surface == room_id):
		return _error(GameConstants.ERR_INVALID_PAYLOAD)
	if _missing_upgrade(style):
		return _error(GameConstants.ERR_PREREQ_MISSING)
	var surface_key: String = room_id if style.type == "room" and room_id != "" else style.type
	if _surfaces.get(surface_key) == id:
		return _error(GameConstants.ERR_ALREADY_DONE)
	if style.cost > 0:
		var payment: Dictionary = _economy.debit(style.cost, "renovation", {"style_id": id})
		if not payment.ok:
			return payment
	var delta: Dictionary = {"surface": surface, "surface_key": surface_key, "style": id}
	if style.type == "room" and room_id != "" and not is_room_unlocked(room_id):
		delta["room"] = room_id
	return _commit(delta)


func _commit(delta: Dictionary, data: Dictionary = {}) -> Dictionary:
	var region: Rect2i = _update(delta)
	var revision: int = publish_delta(delta)
	_notify(delta, region)
	return CommandTypes.make_result(true, GameConstants.OK, data, revision)


func apply_delta(delta: Dictionary) -> void:
	var region: Rect2i = _update(delta)
	_notify(delta, region)


func _update(delta: Dictionary) -> Rect2i:
	if delta.has("surface"):
		_surfaces[delta.get("surface_key", delta.surface)] = delta.style
		if delta.has("room") and delta.room not in _rooms:
			_rooms.append(delta.room)
		return Rect2i()
	var entry: Dictionary = delta.get("placed", delta.get("moved", {}))
	var uid: String = delta.get("removed", entry.get("uid", ""))
	var region := Rect2i()
	if _furniture.has(uid):
		var old: Dictionary = _furniture[uid]
		region = _area(old)
		_forget_access(old)
		if old.furniture_id != "wall_tv":
			_navigation.set_cells_solid(region, false)
		_furniture.erase(uid)
	if not entry.is_empty():
		_insert(entry.duplicate())
		region = region.merge(_area(entry)) if region.has_area() else _area(entry)
	_next_uid = int(delta.get("next_uid", _next_uid))
	return region


func _notify(delta: Dictionary, region: Rect2i) -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	if region.has_area():
		bus.navigation_changed.emit(region)
	if delta.has("placed"):
		bus.furniture_placed.emit(delta.placed.duplicate())
	elif delta.has("moved"):
		bus.furniture_moved.emit(delta.moved.uid, delta.moved.cell, delta.moved.rotation)
	elif delta.has("removed"):
		bus.furniture_removed.emit(delta.removed, delta.refund)
	elif delta.has("surface"):
		bus.surface_renovated.emit(delta.surface, delta.style)
		if delta.has("room"):
			bus.room_unlocked.emit(delta.room)


func to_save_dict() -> Dictionary:
	var furniture: Array[Dictionary] = get_furniture_list()
	for entry: Dictionary in furniture:
		entry.cell = GameConstants.cell_to_key(entry.cell)
	var rooms: Array[String] = []
	for room: String in ["terrace", "backroom"]:
		if is_room_unlocked(room):
			rooms.append(room)
	return {"furniture": furniture, "surfaces": get_surfaces(), "rooms": rooms, "next_uid": _next_uid}


func from_save_dict(data: Dictionary) -> void:
	setup()
	_rooms.assign(data.get("rooms", []))
	_surfaces.merge(data.get("surfaces", {}), true)
	_next_uid = int(data.get("next_uid", 1))
	if not data.has("furniture"):
		return
	_reset_grid()
	for raw: Dictionary in data.furniture:
		var cell: Vector2i = GameConstants.key_to_cell(raw.cell)
		if not GameConstants.is_cell_in_bounds(cell) or _data().get_furniture(raw.furniture_id).is_empty():
			continue
		var entry: Dictionary = _entry(raw.uid, raw.furniture_id, cell, posmod(int(raw.rotation), 4))
		entry.station_id = raw.get("station_id", entry.station_id)
		if raw.has("table_id"):
			entry["table_id"] = raw.table_id
		_insert(entry)
		if raw.uid.begins_with("furn_"):
			_next_uid = maxi(_next_uid, raw.uid.get_slice("_", 1).to_int() + 1)
