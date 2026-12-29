extends SceneTree

const WARMUP := 30
const SAMPLES := 120
const RESOLUTION := Vector2i(1920, 1080)

var _scene := Node3D.new()
var _people: Array[MeshInstance3D] = []
var _headless := DisplayServer.get_name() == "headless"
var _frames := 0
var _last_us := 0
var _times := PackedFloat64Array()
var _draws := 0
var _primitives := 0


func _initialize() -> void:
	root.add_child(_scene)
	_build_cafe()
	_build_lighting()
	_build_people()
	Engine.max_fps = 0
	if not _headless:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		root.scaling_3d_scale = 1.0
		root.msaa_3d = Viewport.MSAA_DISABLED
		RenderingServer.frame_post_draw.connect(_after_draw)


func _process(_delta: float) -> bool:
	# Advance by frame index so all methods render the same poses.
	for i in _people.size():
		var phase := i * 1.7 + _frames * 0.045
		_people[i].position = Vector3(
			(i % 5 - 2) * 2.15 + 0.55 * sin(phase),
			0.87 + 0.025 * absf(sin(phase * 3.0)),
			-4.05 + floorf(i / 5.0) * 4.4 + 0.22 * cos(phase)
		)
	if _headless:
		_frames += 1
		if _frames == WARMUP + SAMPLES:
			var props := 0
			for child in _scene.get_children():
				if child is MultiMeshInstance3D:
					props += child.multimesh.instance_count
			if props != 80 or _people.size() != 15:
				printerr("Incomplete benchmark scene")
				quit(1)
				return false
			print(JSON.stringify({"headless": true, "frames": _frames,
				"npcs": _people.size(), "props": props}))
			quit(0)
	return false


func _after_draw() -> void:
	var now := Time.get_ticks_usec()
	_frames += 1
	if _frames > WARMUP:
		_times.append((now - _last_us) / 1000.0)
		_draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		_primitives += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	_last_us = now
	if _times.size() != SAMPLES:
		return

	RenderingServer.frame_post_draw.disconnect(_after_draw)
	var method := RenderingServer.get_current_rendering_method()
	var requested := OS.get_cmdline_user_args()
	if not requested.is_empty() and requested[0] != method:
		printerr("Requested %s, got %s" % [requested[0], method])
		quit(1)
		return
	if root.size != RESOLUTION or _draws == 0 or _primitives == 0:
		printerr("Invalid benchmark: viewport=%s draws=%d primitives=%d" % [root.size, _draws, _primitives])
		quit(1)
		return

	var total_ms := 0.0
	for ms in _times:
		total_ms += ms
	_times.sort()
	print(JSON.stringify({
		"renderer": method,
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"frames": SAMPLES,
		"avg_fps": snappedf(1000.0 * SAMPLES / total_ms, 0.01),
		"avg_frame_ms": snappedf(total_ms / SAMPLES, 0.001),
		"p95_frame_ms": _times[ceili(SAMPLES * 0.95) - 1],
		"draw_calls": roundi(float(_draws) / SAMPLES),
		"primitives": roundi(float(_primitives) / SAMPLES),
		"static_mem_mb": snappedf(OS.get_static_memory_usage() / 1048576.0, 0.01),
		"video_mem_mb": snappedf(RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.01),
	}))
	quit(0)


func _material(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


func _mesh(shape: Mesh, pos: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	instance.position = pos
	_scene.add_child(instance)
	return instance


func _box(pos: Vector3, size: Vector3, material: Material) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	shape.material = material
	_mesh(shape, pos)


func _batch(shape: Mesh, positions: Array[Vector3]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = shape
	batch.instance_count = positions.size()
	for i in positions.size():
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, positions[i]))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	_scene.add_child(instance)


func _build_cafe() -> void:
	var plaster := _material(Color("e5d7b6"), 0.91)
	var stone := _material(Color("aa9883"), 0.82)
	var oak := _material(Color("7f472e"), 0.48)
	var brass := _material(Color("c89853"), 0.28, 0.85)
	var steel := _material(Color("555b61"), 0.35, 0.7)
	# Room, wide open shopfront, pavement and street.
	_box(Vector3(0, -0.1, -4), Vector3(14, 0.2, 8), oak)
	_box(Vector3(0, 4.1, -4), Vector3(14, 0.2, 8), plaster)
	_box(Vector3(0, 2, -8), Vector3(14, 4, 0.2), plaster)
	for side in [-1, 1]:
		_box(Vector3(7 * side, 2, -4), Vector3(0.2, 4, 8), plaster)
		_box(Vector3(6 * side, 2, 0), Vector3(2, 4, 0.2), plaster)
	_box(Vector3(0, 3.7, 0), Vector3(10, 0.6, 0.2), oak)
	_box(Vector3(0, -0.1, 2.5), Vector3(18, 0.2, 5), stone)
	_box(Vector3(0, -0.2, 8), Vector3(22, 0.2, 6), _material(Color("454543"), 0.95))
	_box(Vector3(0, 0.53, -5.3), Vector3(8, 1.06, 0.85), oak)
	_box(Vector3(0, 1.11, -5.3), Vector3(8.2, 0.1, 1), brass)
	_box(Vector3(5, 1.1, -7), Vector3(1.3, 2.2, 1.2), steel)
	_box(Vector3(4.55, 1.2, -6.34), Vector3(0.08, 0.8, 0.1), brass)

	var cups: Array[Vector3] = []
	var bottles: Array[Vector3] = []
	var crates: Array[Vector3] = []
	for row in 2:
		var y := 1.25 + 0.75 * row
		_box(Vector3(0, y, -7.5), Vector3(8, 0.1, 0.8), oak)
		for i in 16:
			bottles.append(Vector3(-3.75 + i * 0.5, y + 0.22, -7.6))
		for i in 8:
			crates.append(Vector3(-3.5 + i, y + 0.17, -7.32))

	for z in [-2.1, 2.2]:
		for x in [-4.5, -1.5, 1.5, 4.5]:
			var base := Vector3(x, 0, z)
			_box(base + Vector3.UP * 0.8, Vector3(1.3, 0.1, 1.1), oak)
			_box(base + Vector3.UP * 0.38, Vector3(0.2, 0.76, 0.2), steel)
			for side in [-1, 1]:
				var seat := base + Vector3(0.98 * side, 0, 0)
				_box(seat + Vector3.UP * 0.46, Vector3(0.5, 0.08, 0.5), oak)
				_box(seat + Vector3(0.22 * side, 0.74, 0), Vector3(0.06, 0.55, 0.5), oak)
				for offset in [-0.18, 0.18]:
					_box(seat + Vector3(0, 0.21, offset), Vector3(0.42, 0.42, 0.05), steel)
				for offset in [-0.24, 0.24]:
					cups.append(base + Vector3(0.34 * side, 0.92, offset))

	# 32 cups, 32 bottles and 16 crates, one MultiMesh per silhouette.
	var cup := CylinderMesh.new()
	cup.top_radius = 0.07
	cup.bottom_radius = 0.05
	cup.height = 0.14
	cup.material = _material(Color.IVORY, 0.2)
	_batch(cup, cups)
	var bottle := CylinderMesh.new()
	bottle.top_radius = 0.035
	bottle.bottom_radius = 0.08
	bottle.height = 0.34
	bottle.material = _material(Color("24553c"), 0.18)
	_batch(bottle, bottles)
	var crate := BoxMesh.new()
	crate.size = Vector3(0.4, 0.24, 0.22)
	crate.material = oak
	_batch(crate, crates)


func _build_lighting() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("98bace")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c5d1dd")
	environment.ambient_light_energy = 0.45
	var world := WorldEnvironment.new()
	world.environment = environment
	_scene.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -25, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	_scene.add_child(sun)
	var iron := _material(Color("343332"), 0.42, 0.8)
	for x in [-1, 1]:
		_box(Vector3(5.5 * x, 1.5, 4.5), Vector3(0.1, 3, 0.1), iron)
		_box(Vector3(5.5 * x, 3, 4.5), Vector3(0.38, 0.42, 0.38), iron)
		for z in [-6, -1, 4]:
			var light := OmniLight3D.new()
			light.position = Vector3((5.5 if z == 4 else 3.0) * x, 2.7, z)
			light.light_color = Color("ffd8a4")
			light.light_energy = 3.0
			light.omni_range = 6.5
			_scene.add_child(light)
	var camera := Camera3D.new()
	_scene.add_child(camera)
	camera.look_at_from_position(Vector3(0, 3.0, 10.3), Vector3(0, 1.1, -2))
	camera.current = true


func _build_people() -> void:
	var body := CapsuleMesh.new()
	body.radius = 0.29
	body.height = 1.74
	body.material = _material(Color("385e72"), 0.73)
	for i in 15:
		_people.append(_mesh(body, Vector3.ZERO))
