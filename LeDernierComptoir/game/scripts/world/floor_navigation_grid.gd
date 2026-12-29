class_name FloorNavigationGrid
extends RefCounted
## Owned by ConstructionSystem. Only movable occupants contribute to the counts.
## Update these maps by instance id as furniture and actors move or disappear.
var required_access_cells: Dictionary[String, Vector2i] = {}
var chair_footprints: Dictionary[String, Rect2i] = {}
var actor_cells: Dictionary[String, Vector2i] = {}

var _grid := AStarGrid2D.new()
var _occupants: Dictionary[Vector2i, int] = {}


func setup() -> void:
	_grid.region = GameConstants.GRID_REGION
	_grid.cell_size = Vector2.ONE * GameConstants.CELL_SIZE
	_grid.offset = _grid.cell_size / 2.0
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	_occupants.clear()
	actor_cells.clear()
	required_access_cells.clear()
	chair_footprints.clear()
	for y: int in range(_grid.region.position.y, _grid.region.end.y):
		for x: int in range(_grid.region.position.x, _grid.region.end.x):
			var cell := Vector2i(x, y)
			_grid.set_point_solid(cell, _fixed(cell))
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		required_access_cells[station.id] = station.use_cell
	for chair: Dictionary in GameConstants.DEFAULT_CHAIRS:
		chair_footprints[chair.id] = Rect2i(chair.cell, Vector2i.ONE)


func _fixed(cell: Vector2i) -> bool:
	return GameConstants.DEFAULT_COUNTER_CELLS.has_point(cell) or GameConstants.is_structural_cell(cell)


func set_cells_solid(area: Rect2i, is_solid: bool) -> void:
	var clipped := area.intersection(_grid.region)
	for y: int in range(clipped.position.y, clipped.end.y):
		for x: int in range(clipped.position.x, clipped.end.x):
			var cell := Vector2i(x, y)
			var count := int(_occupants.get(cell, 0)) + (1 if is_solid else -1)
			if count > 0:
				_occupants[cell] = count
			else:
				_occupants.erase(cell)
			_grid.set_point_solid(cell, count > 0 or _fixed(cell))


func is_walkable(cell: Vector2i) -> bool:
	return _grid.region.has_point(cell) and not _grid.is_point_solid(cell)


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var start := GameConstants.world_to_cell(from)
	var end := GameConstants.world_to_cell(to)
	var result := PackedVector3Array()
	if is_walkable(start) and is_walkable(end):
		for cell: Vector2i in _grid.get_id_path(start, end):
			result.append(GameConstants.cell_to_world(cell))
	return result


func get_access_cell(footprint: Rect2i, from: Vector3) -> Vector2i:
	var start := GameConstants.world_to_cell(from)
	if not footprint.has_area() or not is_walkable(start):
		return Vector2i.MAX
	var best := Vector2i.MAX
	var distance := INF
	var border := footprint.grow(1).intersection(_grid.region)
	for y: int in range(border.position.y, border.end.y):
		for x: int in range(border.position.x, border.end.x):
			var cell := Vector2i(x, y)
			# One axis inside the footprint and one outside excludes diagonal corners.
			if (x >= footprint.position.x and x < footprint.end.x) == (y >= footprint.position.y and y < footprint.end.y):
				continue
			if not is_walkable(cell):
				continue
			var path := _grid.get_point_path(start, cell)
			if path.is_empty():
				continue
			var length := 0.0
			for i: int in range(1, path.size()):
				length += path[i - 1].distance_to(path[i])
			if length < distance:
				distance = length
				best = cell
	return best


func would_block(area: Rect2i, ignored_area: Rect2i = Rect2i()) -> bool:
	for cell: Vector2i in actor_cells.values():
		if area.has_point(cell):
			return true
	# Simulate a move directly on the A* mask. Counts stay intact even for a
	# partially occupied source, an overlapping move or an empty source.
	var restore: Dictionary[Vector2i, bool] = {}
	for rect: Rect2i in [ignored_area, area]:
		var clipped := rect.intersection(_grid.region)
		for y: int in range(clipped.position.y, clipped.end.y):
			for x: int in range(clipped.position.x, clipped.end.x):
				var cell := Vector2i(x, y)
				if not restore.has(cell):
					restore[cell] = _grid.is_point_solid(cell)
				_grid.set_point_solid(cell, area.has_point(cell) or _fixed(cell) or int(_occupants.get(cell, 0)) > 1)
	var blocked := not _all_reachable()
	for cell: Vector2i in restore:
		_grid.set_point_solid(cell, restore[cell])
	return blocked


func _all_reachable() -> bool:
	var start := GameConstants.STREET_SPAWNS[0]
	for point: Vector3 in [GameConstants.QUEUE_HEAD, GameConstants.DELIVERY_DROP_POINT]:
		if find_path(start, point).is_empty():
			return false
	for cell: Vector2i in required_access_cells.values():
		if find_path(start, GameConstants.cell_to_world(cell)).is_empty():
			return false
	for footprint: Rect2i in chair_footprints.values():
		if get_access_cell(footprint, start) == Vector2i.MAX:
			return false
	return true
