class_name BarWorld
extends Node3D
## Metric construction, +Z towards the street. All geometry is local to this world.

const C = preload("res://scripts/core/game_constants.gd")
const WALL := C.WALL_THICKNESS
const HEIGHT := C.WALL_HEIGHT
const FINISHES := {
	"wood_oak": "oak_floor", "tile_worn": "terracotta", "tile_checkered": "checkerboard",
	"wood_panel": "oak_floor", "wallpaper_old": "aged_plaster", "plaster_worn": "facade_stucco",
}
const EQUIPMENT := {
	C.STATION_COFFEE_MACHINE: ["coffee_machine_basic", "coffee_machine_pro", "coffee"],
	C.STATION_REGISTER: ["cash_register_vintage", "cash_register_modern", "register"],
	C.STATION_FRIDGE: ["fridge_basic", "fridge_pro", "fridge"],
	C.STATION_TAP_DISPENSER: ["tap_dispenser"],
	C.STATION_RESERVE_SHELF: ["shelf_unit"],
	C.STATION_SINK: ["wc_sink"],
}

var _materials: Dictionary[String, StandardMaterial3D] = {}
@onready var _tiers: VisualTierApplier = $VisualTierApplier


func _ready() -> void:
	for style: Dictionary in DataLoader.get_all_renovations():
		if style.is_default and style.type in ["floor", "wall", "facade"]:
			update_surface_material(style.type, style)
	_materials["paving"] = _paint("eeeeee", "cobblestone")
	_materials["tile"] = _paint("ffffff", "checkerboard")
	_materials["wood"] = _paint("ffffff", "oak_floor")
	_materials["glow"] = _paint("ffe9ab")
	_materials["glow"].emission_enabled = true
	_materials["glow"].emission = Color("ffce79")
	_details()
	_structure()
	_frontage()
	_equipment()
	_village()
	_lighting()
	_markers()


func get_player_spawn(index: int = 0) -> Vector3:
	return to_global(C.PLAYER_SPAWNS[posmod(index, C.PLAYER_SPAWNS.size())])


func get_street_spawn(index: int = 0) -> Vector3:
	return to_global(C.STREET_SPAWNS[posmod(index, C.STREET_SPAWNS.size())])


func get_station_container() -> Node3D:
	return $Stations


func get_furniture_container() -> Node3D:
	return $Furniture


func _markers() -> void:
	var positions := {"DeliveryDrop": C.DELIVERY_DROP_POINT, "QueueHead": C.QUEUE_HEAD}
	for i: int in C.PLAYER_SPAWNS.size():
		positions["Player%d" % (i + 1)] = C.PLAYER_SPAWNS[i]
	for i: int in C.STREET_SPAWNS.size():
		positions["Street%d" % (i + 1)] = C.STREET_SPAWNS[i]
	for id: String in C.DOORS:
		var p := C.DOORS[id].get_center()
		positions[id] = Vector3(p.x, 0, p.y)
	for id: String in positions:
		var marker := Marker3D.new()
		marker.name = id
		marker.position = positions[id]
		$SpawnMarkers.add_child(marker)
	for i: int in 4:
		var strip := _box($Building, C.DELIVERY_DROP_POINT + Vector3.UP * 0.003,
			Vector3(1.3, 0.006, 0.055), "eab44f")
		strip.rotation.y = i * PI / 2
		strip.translate_object_local(Vector3(0, 0, 0.63))


func _paint(color: String, texture: String = "", mat := StandardMaterial3D.new()) -> StandardMaterial3D:
	mat.albedo_texture = null
	mat.albedo_color = Color(color)
	if not texture.is_empty():
		mat.albedo_texture = load("res://assets/textures/%s.png" % texture)
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3.ONE / 2.8
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


func update_surface_material(surface: String, style: Dictionary) -> void:
	if surface not in ["wall", "floor", "facade"] or style.get("type") != surface:
		return
	var texture: String = FINISHES.get(style.get("material_hint", ""), "")
	var color: String = style.get("color", "#ffffff")
	if surface == "floor" and not texture.is_empty():
		color = "ffffff"
	# Keep the resource referenced by every segment of this surface.
	if not _materials.has(surface):
		_materials[surface] = StandardMaterial3D.new()
	_paint(color, texture, _materials[surface])


func _solid(parent: Node3D, at: Vector3, size: Vector3, id: String = "") -> StaticBody3D:
	var body := StaticBody3D.new()
	if not id.is_empty():
		body.name = id
	body.position = at
	body.collision_layer = 1
	parent.add_child(body)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	return body


func _box(parent: Node3D, at: Vector3, size: Vector3, finish: String, solid: bool = false) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	piece.mesh = mesh
	if not _materials.has(finish):
		_materials[finish] = _paint(finish)
	piece.material_override = _materials[finish]
	if solid:
		_solid(parent, at, size).add_child(piece)
	else:
		piece.position = at
		parent.add_child(piece)
	return piece


func _model(parent: Node3D, id: String, at: Vector3 = Vector3.ZERO) -> Node3D:
	var scene := load("res://assets/models/%s.glb" % id) as PackedScene
	var model := scene.instantiate() as Node3D
	model.name = id
	model.position = at
	parent.add_child(model, true)
	return model


func _structure() -> void:
	var floors := {"bar": "floor", "terrace": "paving", "reserve": "wood", "restroom": "tile", "street": "paving"}
	for id: String in C.ZONE_BOUNDS:
		var zone := C.ZONE_BOUNDS[id]
		var center := zone.get_center()
		var slab := Vector3(zone.size.x, 0.16, zone.size.y)
		_box($Building, Vector3(center.x, -0.08, center.y), slab, floors[id], true)
		if id not in [C.ZONE_TERRACE, C.ZONE_STREET]:
			_box($Building, Vector3(center.x, HEIGHT + 0.08, center.y), slab, "ecddbd", true)
	var bar := C.ZONE_BOUNDS[C.ZONE_BAR]
	var stock := C.ZONE_BOUNDS[C.ZONE_RESERVE]
	var wc := C.ZONE_BOUNDS[C.ZONE_RESTROOM]
	for zone: Rect2 in [stock, wc]:
		_wall(zone.position.x, zone.end.x, zone.position.y - WALL / 2)
	_wall(wc.end.x, bar.end.x, bar.position.y - WALL / 2)
	_wall(stock.position.y, bar.end.y, bar.position.x - WALL / 2, true)
	_wall(bar.position.y, bar.end.y, bar.end.x + WALL / 2, true)
	_wall(wc.position.y, wc.end.y, wc.end.x + WALL / 2, true)
	_wall(stock.position.y, wc.position.y, stock.end.x + WALL / 2, true)
	for band: Rect2 in C.WALL_BANDS:
		if band.size.x < band.size.y:
			_wall(band.position.y, band.end.y, band.position.x + WALL / 2, true)
		elif band.position.y < bar.position.y:
			var start := band.position.x
			var z := band.end.y - WALL / 2
			for id: String in [C.DOOR_RESERVE, C.DOOR_RESTROOM]:
				var opening := C.DOORS[id]
				_wall(start, opening.position.x, z)
				_lintel(opening, z)
				start = opening.end.x
			_wall(start, band.end.x, z)
	# Keep the lavatory equipment against the far wall, clear of the doorway.
	for i: int in 2:
		var p := Vector3(wc.position.x + 1.0 + i * 1.35, 0, wc.position.y + 0.32)
		var fixture := _solid($Building, p, Vector3(0.48, 0.85, 0.6))
		fixture.get_child(0).position.y = 0.425
		_model(fixture, "wc_toilet" if i == 0 else "wc_sink")
	_box($Building, Vector3(2.35, 1.48, -7.975), Vector3(0.66, 0.72, 0.04), "a9c8c8", true)


func _wall(start: float, end: float, axis: float, side: bool = false) -> void:
	var mid := (start + end) / 2.0
	for part: Array in [[HEIGHT / 2, HEIGHT, WALL, "wall"], [0.47, 0.94, WALL + 0.016, "553628"],
			[0.95, 0.065, WALL + 0.048, "ac7846"], [2.91, 0.17, WALL + 0.04, "633e2e"]]:
		var at := Vector3(mid, part[0], axis)
		var size := Vector3(end - start, part[1], part[2])
		if side:
			at = Vector3(axis, at.y, mid)
			size = Vector3(size.z, size.y, size.x)
		_box($Building, at, size, part[3], part[3] == "wall")


func _lintel(door: Rect2, z: float) -> void:
	_box($Building, Vector3(door.get_center().x, 2.68, z), Vector3(door.size.x, 0.64, WALL), "wall", true)
	_box($Building, Vector3(door.get_center().x, 2.36, z), Vector3(door.size.x + 0.18, 0.1, 0.27), "583629")
	for side: int in [-1, 1]:
		var x := door.get_center().x + side * (door.size.x / 2 + 0.045)
		_box($Building, Vector3(x, 1.18, z), Vector3(0.09, 2.36, 0.26), "583629")


func _frontage() -> void:
	var opening := C.DOORS[C.DOOR_MAIN]
	var z := opening.position.y + WALL / 2
	_lintel(opening, z)
	for side: int in [-1, 1]:
		var span := C.ZONE_BOUNDS[C.ZONE_BAR].size.x / 2 - opening.size.x / 2
		var x := side * (span + opening.size.x) / 2
		# Clear glazed openings transmit sunlight. The collision spans the glass.
		_solid($Building, Vector3(x, HEIGHT / 2, z), Vector3(span, HEIGHT, WALL))
		for y: float in [0.39, 2.61]:
			_box($Building, Vector3(x, y, z), Vector3(span, 0.78, WALL), "facade")
		for dx: float in [-2.21, 2.21]:
			_box($Building, Vector3(x + dx, 1.5, z), Vector3(0.58, 1.44, WALL), "facade")
		for y: float in [0.78, 1.89, 2.22]:
			_box($Building, Vector3(x, y, z), Vector3(3.96, 0.065, 0.27), "513129")
		for i: int in range(-2, 3):
			_box($Building, Vector3(x + i * 0.96, 1.5, z), Vector3(0.064, 1.44, 0.25), "513129")
	_box($Building, Vector3(0, 3.64, z), Vector3(12.4, 1.28, 0.35), "facade", true)
	_box($Building, Vector3(0, 4.27, z), Vector3(12.6, 0.18, 0.57), "65352b")
	var sign := _paint("ffffff", "enseigne_comptoir")
	sign.uv1_triplanar = false
	sign.uv1_scale = Vector3.ONE
	_box($Building, Vector3(0, 3.73, z + 0.21), Vector3(7.86, 0.96, 0.09), "65352b")
	_panel(Vector3(0, 3.73, z + 0.26), Vector2(7.76, 0.91), sign)
	var at := Vector3(0, 2.23, z + 0.91)
	_tiers.register_variant("facade", _model($Building, "facade_awning_old", at),
		_model($Building, "facade_awning_new", at))
	for side: int in [-1, 1]:
		_box($TerraceDeck, Vector3(side * 3.46, 0.006, 6.45), Vector3(4.84, 0.012, 2.3), "wood")
		_box($TerraceExpansion, Vector3(side * 3.46, 0.006, 8.25), Vector3(4.84, 0.012, 1.3), "wood")


func _equipment() -> void:
	var area := C.DEFAULT_COUNTER_CELLS
	var width := area.size.x * C.CELL_SIZE
	var counter := _solid($Furniture, C.get_footprint_center(area),
		Vector3(width, 1.05, area.size.y * C.CELL_SIZE), "Counter")
	counter.get_child(0).position.y = 0.525
	var modules := roundi(width / 1.5)
	for i: int in modules:
		var offset := Vector3((i + 0.5) * 1.5 - width / 2, 0, 0)
		_contact(counter, Vector2(2.85, 0.95), offset)
		_tiers.register_variant("counter", _model(counter, "counter_old", offset),
			_model(counter, "counter_renovated", offset))
	for entry: Dictionary in C.DEFAULT_STATIONS:
		var footprint := C.get_footprint(entry.cell, entry.size, entry.rotation)
		var center: Vector3 = C.get_footprint_center(footprint) + Vector3.UP * entry.elevation
		var ids: Array = EQUIPMENT.get(entry.type, [entry.furniture_id])
		var station := StaticBody3D.new()
		station.name = entry.id
		station.position = center
		station.rotation.y = entry.rotation * PI / 2
		station.collision_layer = 5 # scenery and interaction ray
		station.set_meta("station_id", entry.id)
		station.set_meta("station_type", entry.type)
		station.set_meta("use_cell", entry.use_cell)
		$Stations.add_child(station)
		if entry.elevation == 0:
			_contact(station, Vector2(entry.size) * 0.85)
		var basic := _model(station, ids[0])
		_model_shape(station, basic)
		if ids.size() == 3:
			var improved := _model(station, ids[1])
			if entry.type == C.STATION_FRIDGE:
				improved.scale.x = 0.5 # preserve one-cell starting slot
			_model_shape(station, improved)
			_tiers.register_variant(ids[2], basic, improved)
		if entry.type == C.STATION_COFFEE_MACHINE:
			_box($Building, center - Vector3.UP * entry.elevation / 2,
				Vector3(0.5, entry.elevation, 0.5), "wood", true)
	for chair: Dictionary in C.DEFAULT_CHAIRS:
		var seat := _solid($Furniture, C.cell_to_world(chair.cell), Vector3(0.44, 0.86, 0.44), chair.id)
		seat.get_child(0).position.y = 0.43
		seat.rotation.y = chair.rotation * PI / 2
		_model(seat, "bistro_chair")
		_contact(seat, Vector2(0.79, 0.79))


func _model_shape(station: StaticBody3D, model: Node3D) -> void:
	# Generated GLBs each contain one joined mesh. Keep colliders paired with variants.
	var mesh := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var shape := BoxShape3D.new()
	shape.size = mesh.get_aabb().size * model.scale
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = shape.size.y / 2
	station.add_child(collider)
	model.visibility_changed.connect(func() -> void: collider.set_deferred("disabled", not model.visible))


func _village() -> void:
	var street := C.ZONE_BOUNDS[C.ZONE_STREET]
	var terrace := C.ZONE_BOUNDS[C.ZONE_TERRACE]
	for side: int in [-1, 1]:
		# Low boundary parapets and shopfronts sit outside the walkable paving.
		_box($Village, Vector3(side * 14.15, 1, 12), Vector3(0.3, 2, 6), "a68a72", true)
		_box($Village, Vector3(side * 10, 0.46, 8.86), Vector3(8, 0.92, 0.28), "996b51", true)
		_box($Village, Vector3(side * 6.14, 0.46, 7), Vector3(0.28, 0.92, 4), "996b51", true)
		_box($Village, Vector3(side * 10, 0.96, 8.86), Vector3(8, 0.1, 0.32), "e1caaa")
		var at := Vector3(side * (terrace.end.x + 0.38), 0, street.position.y - 0.49)
		_model($Village, "street_lamp", at)
		_light($Lighting, at + Vector3.UP * 2.74, 0.85)
		_box($Village, Vector3(side * 10, 2.6, 5), Vector3(7.6, 5.2, 5), "ceaf87", true)
		_box($Village, Vector3(side * 10, 5.22, 5), Vector3(7.76, 0.26, 5.32), "884131")
		for i: int in 3:
			var x := side * (7.55 + i * 2.4)
			for y: float in [1.7, 3.96]:
				_box($Village, Vector3(x, y, 7.52), Vector3(1.13, 1.59, 0.08), "453a32")
				_box($Village, Vector3(x, y, 7.59), Vector3(0.048, 1.58, 0.06), "eac990")
				_box($Village, Vector3(x, y + 0.18, 7.59), Vector3(1.13, 0.05, 0.06), "eac990")
				for s: int in [-1, 1]:
					_box($Village, Vector3(x + s * 0.81, y, 7.56), Vector3(0.46, 1.64, 0.11), "35554a")
	for i: int in 5:
		var x := street.position.x + (i + 0.5) * street.size.x / 5
		var z := street.end.y
		var height := 6.0 + (i % 3) * 0.43
		var trim: String = ["315352", "72353b", "44586a", "646b4e", "864333"][i]
		var plaster: String = ["e3bc87", "e5c4aa", "e8d9be", "dba482", "e7cda4"][i]
		_box($Village, Vector3(x, height / 2, z + 2.5), Vector3(5.6, height, 5), plaster, true)
		_box($Village, Vector3(x, height, z + 2.3), Vector3(5.64, 0.4, 5.5), "884131")
		_box($Village, Vector3(x, 2.86, z - 0.09), Vector3(5.55, 0.49, 0.18), trim)
		_box($Village, Vector3(x, 1.3, z - 0.04), Vector3(1.13, 2.6, 0.09), trim)
		_box($Village, Vector3(x, 1.74, z - 0.1), Vector3(0.86, 1.21, 0.06), "453b33")
		for side: int in [-1, 1]:
			var mid := x + side * 1.55
			for y: float in [1.46, 4.52]:
				_box($Village, Vector3(mid, y, z - 0.05), Vector3(1.3, 1.76, 0.11), "443b39")
				_box($Village, Vector3(mid, y, z - 0.13), Vector3(0.06, 1.76, 0.07), "fff0cf")
				_box($Village, Vector3(mid, y, z - 0.13), Vector3(1.3, 0.055, 0.07), "fff0cf")
				for s: int in [-1, 1]:
					_box($Village, Vector3(mid + s * 0.92, y, z - 0.04), Vector3(0.52, 1.79, 0.1), trim)
				_box($Village, Vector3(mid, y - 0.94, z - 0.13), Vector3(1.53, 0.12, 0.31), "ead1ae")
		_box($Village, Vector3(x, 2.85, z - 0.2), Vector3(3.41, 0.032, 0.05), "ddb066")
		_box($Village, Vector3(x, 2.85, z - 0.24), Vector3(0.26, 0.26, 0.05), "ddb066").rotation.z = PI / 4
		_light($Lighting/ShopLights, Vector3(x, 2.32, z - 0.94), 0.2)


func _light(parent: Node3D, at: Vector3, energy: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("ffdb9d")
	lamp.position = at
	lamp.light_energy = energy
	lamp.omni_range = 4.5
	parent.add_child(lamp)


func _lighting() -> void:
	for x: float in [-4.25, -0.5, 3.5]:
		for z: float in [-2.25, 2.4]:
			var at := Vector3(x, 2.4, z)
			_box($Building, at + Vector3.UP * 0.31, Vector3(0.022, 0.62, 0.022), "392b23")
			var shade := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.09
			cone.bottom_radius = 0.285
			cone.height = 0.215
			shade.mesh = cone
			shade.material_override = _paint("28544b")
			shade.position = at
			$Building.add_child(shade)
			_bulb($Building, at - Vector3.UP * 0.105, 0.14)
			_light($Lighting/Pendants, at - Vector3.UP * 0.24, 1.65)
	for id: String in [C.ZONE_RESERVE, C.ZONE_RESTROOM]:
		var mid := C.ZONE_BOUNDS[id].get_center()
		_light($Lighting, Vector3(mid.x, 2.5, mid.y), 1.9)
	_box($Garland, Vector3(0, 2.37, 6.89), Vector3(10, 0.018, 0.018), "392b23")
	for i: int in range(-10, 11):
		_bulb($Garland, Vector3(i * 0.5, 2.31, 6.89), 0.064)


func _bulb(parent: Node3D, at: Vector3, radius: float) -> void:
	var bulb := MeshInstance3D.new()
	var globe := SphereMesh.new()
	globe.radius = radius
	globe.height = 2 * radius
	bulb.mesh = globe
	bulb.position = at
	bulb.material_override = _materials.glow
	parent.add_child(bulb)


func _panel(at: Vector3, size: Vector2, mat: Material, yaw: float = 0.0) -> void:
	var panel := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	panel.mesh = quad
	panel.material_override = mat
	panel.position = at
	panel.rotation.y = yaw
	$Building.add_child(panel)


func _contact(parent: Node3D, size: Vector2, at := Vector3.ZERO) -> void:
	var shadow := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	shadow.mesh = plane
	shadow.material_override = _materials.contact
	shadow.position = at + Vector3.UP * 0.004
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(shadow)


func _details() -> void:
	# Soft contact shading on the mobile renderer without screen-space effects.
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color("260e04ac"), Color("260e0400")])
	gradient.fill = GradientTexture2D.FILL_RADIAL
	gradient.fill_from = Vector2(0.5, 0.5)
	gradient.fill_to = Vector2(1, 0.5)
	var contact := StandardMaterial3D.new()
	contact.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	contact.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	contact.albedo_texture = gradient
	_materials["contact"] = contact
	var poster := _paint("ffffff")
	poster.albedo_texture = load("res://assets/textures/affiche_loirette.png")
	for side: int in [-1, 1]:
		var z := 1.65 if side < 0 else 2.75
		_box($Building, Vector3(side * 5.972, 1.94, z), Vector3(0.05, 1.53, 1.16), "553628")
		_panel(Vector3(side * 5.94, 1.94, z), Vector2(1.07, 1.44), poster, -side * PI / 2)
		# Planted window boxes stay inside the non-walkable facade band.
		for i: int in 2:
			var x := side * (2.43 + 2.08 * i)
			_box($Building, Vector3(x, 0.57, 5.32), Vector3(1.74, 0.24, 0.24), "844533")
			_box($Building, Vector3(x, 0.68, 5.32), Vector3(1.79, 0.045, 0.27), "b76043")
			for j: int in 10:
				var p := Vector3(x - 0.76 + j * 0.17, 0.75 + 0.045 * sin(j * 2), 5.35)
				_box($Building, p, Vector3(0.21, 0.17, 0.18), "485838" if j % 2 else "667343").rotation.z = j
				_box($Building, p + Vector3(0, 0.074, 0.075), Vector3.ONE * 0.105, "ae2236" if j % 3 else "ffd69f").rotation.z = j
		_box($Building, Vector3(side * 3.5, 0.15, 5.22), Vector3(5, 0.27, 0.055), "613528")
		_box($Building, Vector3(side * 3.5, 0.33, 5.22), Vector3(5, 0.036, 0.055), "ad7742")
	# Enamel clock above the service hatch.
	var center := Vector3(-2.16, 2.24, -4.92)
	for radius: float in [0.34, 0.3]:
		var clock_face := MeshInstance3D.new()
		var circle := CylinderMesh.new()
		circle.top_radius = radius
		circle.bottom_radius = radius
		circle.height = 0.038
		clock_face.mesh = circle
		clock_face.material_override = _paint("6f2b29" if radius > 0.3 else "ffebbb")
		clock_face.rotation.x = PI / 2
		clock_face.position = center - Vector3.BACK * (radius - 0.3)
		$Building.add_child(clock_face)
	for i: int in 12:
		var tick := _box($Building, center + Vector3.BACK * 0.023, Vector3(0.016, 0.048, 0.01), "553628")
		tick.rotation.z = i * PI / 6
		tick.translate_object_local(Vector3.UP * 0.25)
	for angle: float in [1.04, -0.5]:
		var hand := _box($Building, center + Vector3.BACK * 0.036, Vector3(0.024, 0.19, 0.01), "553628")
		hand.rotation.z = angle
		hand.translate_object_local(Vector3.UP * 0.083)
