class_name HeldItemView
extends Node3D
## Le même modèle sert à la main locale et aux avatars distants.

var _model: Node3D


func set_item(item: Dictionary) -> void:
	if _model != null:
		_model.queue_free()
		_model = null
	visible = not item.is_empty()
	if not visible:
		return
	var product: Dictionary = DataLoader.get_product(item.get("product_id", ""))
	var kind: String = item.get("kind", "product")
	var hint: String = "delivery_crate" if kind == "crate" else product.get("model_hint", kind)
	var path: String = "res://assets/models/%s.glb" % hint
	if not ResourceLoader.exists(path, "PackedScene"):
		if hint.begins_with("cup_"):
			path = "res://assets/models/coffee_cup.glb"
		elif hint.begins_with("glass_"):
			path = "res://assets/models/drink_glass.glb"
	if ResourceLoader.exists(path, "PackedScene"):
		var scene: PackedScene = load(path) as PackedScene
		if scene != null:
			_model = scene.instantiate() as Node3D
	if _model == null:
		_model = Node3D.new()
		_build_fallback(kind, hint)
	elif kind == "crate":
		_model.scale = Vector3.ONE * 0.62
		_model.position.y = -0.11
	else:
		_model.position.y = -0.05
	add_child(_model)


func _build_fallback(kind: String, hint: String) -> void:
	if kind == "crate":
		_box(Vector3(0.31, 0.19, 0.23), Vector3.ZERO, Color("#bd804c"))
		_box(Vector3(0.052, 0.193, 0.233), Vector3.ZERO, Color("#e5be84"))
		_box(Vector3(0.09, 0.055, 0.004), Vector3(0.08, 0.01, 0.116), Color("#faf0d8"))
	elif hint.begins_with("glass_"):
		_cylinder(0.042, 0.034, 0.14, 0.0, Color("#57a776") if hint.contains("mint") else Color("#eaa93b"))
		_cylinder(0.043, 0.043, 0.011, 0.07, Color("#fcf1d2"))
	elif kind == "drink" or hint.begins_with("cup_"):
		_cylinder(0.052, 0.037, 0.09, 0.0, Color("#fff1da"))
		_cylinder(0.047, 0.047, 0.004, 0.045, Color("#542c19"))
		var handle: TorusMesh = TorusMesh.new()
		handle.inner_radius = 0.016
		handle.outer_radius = 0.025
		var loop: MeshInstance3D = _part(handle, Vector3(0.05, 0.0, 0.0), Color("#fff1da"))
		loop.rotation.x = PI * 0.5
	elif hint.begins_with("magazine") or hint.begins_with("newspaper"):
		_box(Vector3(0.17, 0.012, 0.23), Vector3.ZERO, Color("#fff1da"))
		_box(Vector3(0.15, 0.002, 0.035), Vector3(0, 0.006, -0.07), Color("#354c68"))
	else:
		_box(Vector3(0.1, 0.14, 0.065), Vector3.ZERO, Color("#477a76"))
		_box(Vector3(0.102, 0.05, 0.067), Vector3.ZERO, Color("#fff1da"))


func _cylinder(top: float, bottom: float, height: float, y: float, color: Color) -> void:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 16
	_part(mesh, Vector3.UP * y, color)


func _box(size: Vector3, pos: Vector3, color: Color) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	_part(mesh, pos, color)


func _part(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var part: MeshInstance3D = MeshInstance3D.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	part.mesh = mesh
	part.material_override = material
	part.position = pos
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(part)
	return part
