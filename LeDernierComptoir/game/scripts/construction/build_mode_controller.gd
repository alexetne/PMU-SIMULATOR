class_name BuildModeController
extends Node3D
## Une sélection vide permet de choisir un meuble existant au sol.
## Interaction : sélectionner ou confirmer. Suppr : revendre. Échap : annuler.

const VALID := Color(0.19, 0.95, 0.42, 0.52)
const INVALID := Color(1.0, 0.18, 0.12, 0.52)

var _definition: Dictionary = {}
var _moving_uid: String = ""
var _cell: Vector2i = Vector2i.MAX
var _turns: int = 0
var _valid: bool = false
var _ghost: Node3D
var _material := StandardMaterial3D.new()
var _request: int = 0
var _refresh_in: float = 0.0


func _bus() -> Node:
	return get_node_or_null("/root/EventBus")


func _data() -> Node:
	return get_node_or_null("/root/DataLoader")


func _router() -> Node:
	return get_node_or_null("/root/CommandRouter")


func _ready() -> void:
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var bus: Node = _bus()
	if bus != null:
		bus.build_mode_changed.connect(_on_mode_changed)
		bus.command_completed.connect(_on_command_completed)
	_on_mode_changed(false, "")


func _construction() -> ConstructionSystem:
	var router: Node = _router()
	var simulation: SimulationRoot = router.get_simulation() if router != null else null
	return simulation.get_system("construction") as ConstructionSystem if simulation != null else null


func _on_mode_changed(active: bool, furniture_id: String) -> void:
	if is_instance_valid(_ghost):
		_ghost.hide()
		_ghost.queue_free()
		_ghost = null
	_definition = {}
	_moving_uid = ""
	_cell = Vector2i.MAX
	_turns = 0
	_request = 0
	_valid = false
	set_process(active)
	set_process_input(active)
	set_process_unhandled_input(active)
	if not active or furniture_id.is_empty():
		return
	var catalog: Node = _data()
	if catalog == null:
		return
	_definition = catalog.get_furniture(furniture_id)
	if _definition.is_empty() and _construction() != null:
		var existing: Dictionary = _construction().get_furniture_by_uid(furniture_id)
		if not existing.is_empty():
			_definition = catalog.get_furniture(existing.furniture_id)
			_moving_uid = existing.uid
			_turns = existing.rotation
	if not _definition.is_empty():
		_create_ghost()


func _create_ghost() -> void:
	_ghost = Node3D.new()
	_ghost.top_level = true
	_ghost.hide()
	add_child(_ghost)
	if ResourceLoader.exists(_definition.model_path, "PackedScene"):
		var scene: PackedScene = load(_definition.model_path) as PackedScene
		if scene != null:
			_ghost.add_child(scene.instantiate())
	if _ghost.find_children("*", "MeshInstance3D", true, false).is_empty():
		var box := BoxMesh.new()
		box.size = Vector3(_definition.grid_w * GameConstants.CELL_SIZE, 0.8, _definition.grid_h * GameConstants.CELL_SIZE)
		var fallback := MeshInstance3D.new()
		fallback.mesh = box
		fallback.position.y = box.size.y * 0.5
		_ghost.add_child(fallback)
	for mesh: MeshInstance3D in _ghost.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for shape: CollisionShape3D in _ghost.find_children("*", "CollisionShape3D", true, false):
		shape.disabled = true


func _floor_cell() -> Vector2i:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return Vector2i.MAX
	var screen: Vector2 = get_viewport().get_mouse_position()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		screen = get_viewport().get_visible_rect().get_center()
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(
			camera.project_ray_origin(screen), camera.project_ray_normal(screen))
	return GameConstants.world_to_cell(hit) if hit is Vector3 else Vector2i.MAX


func _process(delta: float) -> void:
	var cell: Vector2i = _floor_cell()
	_refresh_in -= delta
	if cell != _cell or _refresh_in <= 0.0:
		_refresh(cell)


func _refresh(cell: Vector2i) -> void:
	_cell = cell
	_refresh_in = 0.2
	_valid = false
	if _ghost == null:
		return
	_ghost.visible = cell != Vector2i.MAX
	if not _ghost.visible:
		return
	var size := Vector2i(_definition.grid_w, _definition.grid_h)
	var area: Rect2i = GameConstants.get_footprint(cell, size, _turns)
	_ghost.global_position = GameConstants.get_footprint_center(area)
	if _definition.id == "wall_tv":
		_ghost.global_position.y = 2.0
	_ghost.rotation.y = _turns * PI / 2.0
	var construction: ConstructionSystem = _construction()
	if construction != null:
		_valid = construction.can_place(_definition.id, cell, _turns, _moving_uid).ok
	_material.albedo_color = VALID if _valid else INVALID


func _target_uid() -> String:
	if _moving_uid != "":
		return _moving_uid
	var construction: ConstructionSystem = _construction()
	if construction == null or _cell == Vector2i.MAX or not _definition.is_empty():
		return ""
	var catalog: Node = _data()
	if catalog == null:
		return ""
	for entry: Dictionary in construction.get_furniture_list():
		var definition: Dictionary = catalog.get_furniture(entry.furniture_id)
		var size := Vector2i(definition.grid_w, definition.grid_h)
		if GameConstants.get_footprint(entry.cell, size, entry.rotation).has_point(_cell):
			return entry.uid
	return ""


func _confirm() -> void:
	if _request != 0:
		return
	_refresh(_floor_cell())
	if _definition.is_empty():
		var uid: String = _target_uid()
		if uid != "" and _bus() != null:
			_bus().build_mode_changed.emit(true, uid)
		return
	if not _valid or _router() == null:
		return
	var payload: Dictionary = {"cell_x": _cell.x, "cell_z": _cell.y, "rotation": _turns}
	if _moving_uid == "":
		payload["furniture_id"] = _definition.id
		_request = _router().submit(CommandTypes.CMD_PLACE_FURNITURE, payload)
	else:
		payload["furniture_uid"] = _moving_uid
		_request = _router().submit(CommandTypes.CMD_MOVE_FURNITURE, payload)


func _on_command_completed(request_id: int, _cmd_type: String, result: Dictionary) -> void:
	if _request != 0 and request_id == _request:
		_request = 0
		if result.ok:
			if _bus() != null:
				_bus().build_mode_changed.emit(false, "")
		else:
			_refresh_in = 0.0


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		if _bus() != null:
			_bus().build_mode_changed.emit(false, "")
	elif event.is_action_pressed("rotate_left") or event.is_action_pressed("rotate_right"):
		if _definition.get("rotatable", false):
			_turns = posmod(_turns + (1 if event.is_action_pressed("rotate_right") else -1), 4)
			_refresh(_floor_cell())
	elif event.is_action_pressed("interact"):
		_confirm()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_DELETE:
		_refresh(_floor_cell())
		var uid: String = _target_uid()
		if uid != "" and _request == 0 and _router() != null:
			_request = _router().submit(CommandTypes.CMD_REMOVE_FURNITURE, {"furniture_uid": uid})
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed:
		return
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			_confirm()
		MOUSE_BUTTON_RIGHT:
			if _bus() != null:
				_bus().build_mode_changed.emit(false, "")
		_:
			return
	get_viewport().set_input_as_handled()
