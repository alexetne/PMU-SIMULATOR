class_name NpcMover
extends RefCounted

var position: Vector3
var yaw: float = 0.0
var _path := PackedVector3Array()
var _index: int = 0
var _goal: Vector3 = Vector3.INF


func set_path(points: PackedVector3Array) -> void:
	_path = points
	_index = 0
	_goal = points[-1] if not points.is_empty() else Vector3.INF


func tick(delta: float, speed: float = 1.8) -> bool:
	var distance: float = maxf(0.0, delta * speed)
	while _index < _path.size():
		var offset: Vector3 = _path[_index] - position
		var length: float = offset.length()
		if length > 0.00001:
			yaw = atan2(offset.x, offset.z)
		if length > distance:
			position = position.move_toward(_path[_index], distance)
			return false
		position = _path[_index]
		distance -= length
		_index += 1
	return true


func walk(actor: Dictionary, target: Vector3, grid: FloorNavigationGrid, delta: float, speed: float = 1.8) -> bool:
	position = actor.position
	var start_cell: Vector2i = GameConstants.world_to_cell(position)
	if not grid.is_walkable(start_cell):
		var recovered: Vector2i = _nearest_walkable(start_cell, grid)
		if recovered == Vector2i.MAX:
			actor.speed = 0.0
			return false
		position = GameConstants.cell_to_world(recovered)
		actor.position = position
	var cell: Vector2i = GameConstants.world_to_cell(target)
	if not grid.is_walkable(cell):
		cell = grid.get_access_cell(Rect2i(cell, Vector2i.ONE), position)
		if cell == Vector2i.MAX:
			actor.speed = 0.0
			return false
	var goal: Vector3 = GameConstants.cell_to_world(cell)
	if goal != _goal or not _path_valid(grid):
		set_path(grid.find_path(position, goal))
		if _path.is_empty():
			actor.speed = 0.0
			return false
	var arrived: bool = tick(delta, speed)
	actor.position = position
	actor.yaw = yaw
	actor.speed = 0.0 if arrived else speed
	return arrived


func _nearest_walkable(origin: Vector2i, grid: FloorNavigationGrid) -> Vector2i:
	for offset: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		var candidate: Vector2i = origin + offset
		if grid.is_walkable(candidate):
			return candidate
	return Vector2i.MAX


func _path_valid(grid: FloorNavigationGrid) -> bool:
	for i: int in range(_index, _path.size()):
		if not grid.is_walkable(GameConstants.world_to_cell(_path[i])):
			return false
	return true


static func navigation(root: SimulationRoot, fallback: FloorNavigationGrid) -> FloorNavigationGrid:
	if root == null:
		return fallback
	var construction: Node = root.get_system("construction")
	return construction.get_navigation() if construction != null and construction.has_method("get_navigation") else fallback


static func sync(root: SimulationRoot, id: String, actor: Dictionary, grid: FloorNavigationGrid) -> void:
	grid.actor_cells[id] = GameConstants.world_to_cell(actor.position)
	if root == null or not root.is_authority():
		return
	var transforms: Node = root.get_node_or_null("/root/NetworkManager/TransformSync")
	if transforms != null:
		transforms.set_npc_transform(id, actor.position, actor.get("yaw", 0.0), actor.get("speed", 0.0))


static func remove(root: SimulationRoot, id: String, grid: FloorNavigationGrid) -> void:
	grid.actor_cells.erase(id)
	if root == null:
		return
	var transforms: Node = root.get_node_or_null("/root/NetworkManager/TransformSync")
	if transforms != null:
		transforms.remove_npc(id)
	var body: Node = root.get_node_or_null("../NPCs/" + id)
	if body != null:
		body.get_parent().remove_child(body)
		body.queue_free()


static func serialize(actor: Dictionary) -> Dictionary:
	var record: Dictionary = actor.duplicate(true)
	var pos: Vector3 = record.position
	record.position = [pos.x, pos.y, pos.z]
	return record


static func deserialize(record: Dictionary) -> Dictionary:
	var actor: Dictionary = record.duplicate(true)
	var pos: Array = actor.position
	actor.position = Vector3(pos[0], pos[1], pos[2])
	return actor
