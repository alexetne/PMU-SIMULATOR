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
	var cell: Vector2i = GameConstants.world_to_cell(target)
	if not grid.is_walkable(cell):
		cell = grid.get_access_cell(Rect2i(cell, Vector2i.ONE), position)
		if cell == Vector2i.MAX:
			return false
	var goal: Vector3 = GameConstants.cell_to_world(cell)
	if goal != _goal or not _path_valid(grid):
		set_path(grid.find_path(position, goal))
		if _path.is_empty():
			return false
	var arrived: bool = tick(delta, speed)
	actor.position = position
	actor.yaw = yaw
	return arrived


func _path_valid(grid: FloorNavigationGrid) -> bool:
	for i: int in range(_index, _path.size()):
		if not grid.is_walkable(GameConstants.world_to_cell(_path[i])):
			return false
	return true


static func navigation(root: SimulationRoot, fallback: FloorNavigationGrid) -> FloorNavigationGrid:
	var construction: Node = root.get_system("construction")
	return construction.get_navigation() if construction != null else fallback


static func sync(root: SimulationRoot, id: String, actor: Dictionary, grid: FloorNavigationGrid) -> void:
	grid.actor_cells[id] = GameConstants.world_to_cell(actor.position)
	var transforms: Node = root.get_node_or_null("/root/NetworkManager/TransformSync")
	if transforms != null and root.is_authority():
		transforms.set_npc_transform(id, actor.position, actor.get("yaw", 0.0))


static func remove(root: SimulationRoot, id: String, grid: FloorNavigationGrid) -> void:
	grid.actor_cells.erase(id)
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
