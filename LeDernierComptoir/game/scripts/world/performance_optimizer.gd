class_name PerformanceOptimizer
extends Node
## Runtime scene optimizer attached to BarWorld (or any parent Node3D).
## Scales lights, shadow cascades, mesh visibility ranges and NPC culling/throttling
## according to GraphicsSettings quality presets (LOW=0, MEDIUM=1, HIGH=2).
## Headless-safe: dedicated servers skip all viewport/camera work cleanly.

const PRESET_LOW: int = 0
const PRESET_MEDIUM: int = 1
const PRESET_HIGH: int = 2
const PRESET_NAMES: Array[String] = ["low", "medium", "high"]

const SHADOW_ATLAS_SIZE: Array[int] = [1024, 2048, 4096]
const SUN_SHADOW_DISTANCE: Array[float] = [20.0, 40.0, 65.0]
const SUN_SHADOW_MODES: Array[int] = [
	DirectionalLight3D.SHADOW_ORTHOGONAL,
	DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
	DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
]

const OMNI_RANGE_CAP: Array[float] = [3.8, 4.5, 16.0]
const OMNI_FADE_BEGIN: Array[float] = [9.0, 14.0, 28.0]
const OMNI_FADE_LENGTH: Array[float] = [3.5, 4.5, 6.0]

const NPC_LABEL_DIST: Array[float] = [10.0, 14.0, 20.0]
const NPC_COSMETIC_DIST: Array[float] = [12.0, 18.0, 28.0]
const NPC_SHADOW_DIST: Array[float] = [12.0, 20.0, 35.0]
const NPC_OFFSCREEN_STRIDE: Array[int] = [4, 2, 2]

const SMALL_PROP_EXTENT: float = 0.45
const MEDIUM_PROP_EXTENT: float = 1.4
const BUILDING_TRIM_EXTENT: float = 1.6
const VILLAGE_DETAIL_EXTENT: float = 2.5

var _target: Node3D = null
var _preset: int = PRESET_MEDIUM
var _headless: bool = false
var _connected_gfx: Node = null
var _tree_connected: bool = false

# instance_id -> baseline Dictionary
var _lights: Dictionary = {}
var _meshes: Dictionary = {}
var _npcs: Dictionary = {}

# Counters reported by get_stats()
var _active_lights: int = 0
var _total_lights: int = 0
var _culled_labels: int = 0
var _throttled_npcs: int = 0
var _culled_meshes_configured: int = 0
var _tick_counter: int = 0


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	_target = get_parent() as Node3D

	var gfx: Node = get_node_or_null("/root/GraphicsSettings")
	if gfx != null:
		if gfx.has_signal("quality_changed") and not gfx.quality_changed.is_connected(_on_quality_changed):
			gfx.quality_changed.connect(_on_quality_changed)
			_connected_gfx = gfx
		var current_q: Variant = gfx.get("quality")
		if current_q is int:
			_preset = clampi(int(current_q), PRESET_LOW, PRESET_HIGH)

	var tree := get_tree()
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)
		_tree_connected = true

	if _target != null:
		_scan_subtree(_target)
	apply_preset(_preset)


func _exit_tree() -> void:
	if _connected_gfx != null and is_instance_valid(_connected_gfx):
		if _connected_gfx.quality_changed.is_connected(_on_quality_changed):
			_connected_gfx.quality_changed.disconnect(_on_quality_changed)
	_connected_gfx = null
	var tree := get_tree()
	if _tree_connected and tree != null and tree.node_added.is_connected(_on_node_added):
		tree.node_added.disconnect(_on_node_added)
	_tree_connected = false


func _process(_delta: float) -> void:
	if _headless or _target == null or not is_instance_valid(_target):
		return
	_tick_counter += 1
	_update_npcs()


func apply_preset(preset: int) -> void:
	_preset = clampi(preset, PRESET_LOW, PRESET_HIGH)
	if _target == null:
		_target = get_parent() as Node3D
	if _target != null and is_instance_valid(_target):
		_scan_subtree(_target)
	_prune_freed()
	_apply_shadow_atlas()
	_apply_lights()
	_apply_meshes()
	if not _headless:
		_update_npcs()
	else:
		_culled_labels = 0
		_throttled_npcs = 0


func get_stats() -> Dictionary:
	_prune_freed()
	return {
		"preset": _preset,
		"preset_name": PRESET_NAMES[_preset],
		"active_lights": _active_lights,
		"total_lights": _total_lights,
		"culled_labels": _culled_labels,
		"npc_count": _npcs.size(),
		"throttled_npcs": _throttled_npcs,
		"managed_meshes": _meshes.size(),
		"culled_meshes_configured": _culled_meshes_configured,
		"headless": _headless,
	}


func _on_quality_changed(preset: int) -> void:
	apply_preset(preset)


func _on_node_added(node: Node) -> void:
	if _target == null or not is_instance_valid(_target):
		return
	if node == self or not _is_descendant_of_target(node):
		return
	if node is Light3D or node is MeshInstance3D or _is_npc_node(node):
		_register_node.call_deferred(node)


func _register_node(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	if _target == null or not is_instance_valid(_target) or not _is_descendant_of_target(node):
		return
	if _is_npc_node(node):
		_record_npc(node as Node3D)
		if not _headless:
			_update_npcs()
		return
	if node is Light3D:
		_record_light(node as Light3D)
		_apply_lights()
		return
	if node is MeshInstance3D and not _is_inside_actor_container(node):
		_record_mesh(node as MeshInstance3D)
		_apply_mesh_entry(_meshes.get(node.get_instance_id(), {}))


func _scan_subtree(root_node: Node) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current == self:
			continue
		if _is_npc_node(current):
			_record_npc(current as Node3D)
			continue
		if current is Light3D:
			_record_light(current as Light3D)
		elif current is MeshInstance3D and not _is_inside_actor_container(current):
			_record_mesh(current as MeshInstance3D)
		for child: Node in current.get_children():
			stack.append(child)


# --- Shadow atlas & lighting -------------------------------------------------

func _apply_shadow_atlas() -> void:
	if _headless or not is_inside_tree():
		return
	var atlas: int = SHADOW_ATLAS_SIZE[_preset]
	var vp := get_viewport()
	if vp != null:
		vp.positional_shadow_atlas_size = atlas
	RenderingServer.directional_shadow_atlas_set_size(atlas, true)


func _record_light(light: Light3D) -> void:
	var id: int = light.get_instance_id()
	if _lights.has(id):
		return
	var group: String = _classify_light(light)
	var entry: Dictionary = {
		"node": light,
		"group": group,
		"visible": light.visible,
		"shadow_enabled": light.shadow_enabled,
	}
	if light is OmniLight3D:
		var omni := light as OmniLight3D
		entry["omni_range"] = omni.omni_range
		entry["fade_enabled"] = omni.distance_fade_enabled
		entry["fade_begin"] = omni.distance_fade_begin
		entry["fade_length"] = omni.distance_fade_length
		entry["fade_shadow"] = omni.distance_fade_shadow
	elif light is DirectionalLight3D:
		var sun := light as DirectionalLight3D
		entry["dir_distance"] = sun.directional_shadow_max_distance
		entry["dir_mode"] = sun.directional_shadow_mode
	_lights[id] = entry


func _classify_light(light: Light3D) -> String:
	if light is DirectionalLight3D:
		return "sun"
	var p: Node = light.get_parent()
	while p != null and p != _target:
		if p.name == "ShopLights":
			return "shop"
		if p.name == "Pendants":
			return "pendant"
		if p.name == "Garland":
			return "garland"
		p = p.get_parent()
	if light.position.z > 6.0:
		return "street"
	return "interior"


func _apply_lights() -> void:
	var group_indices: Dictionary = {}
	var active: int = 0
	var total: int = 0

	# Count group sizes first so alternating patterns are deterministic.
	var group_lists: Dictionary = {}
	for id: Variant in _lights.keys():
		var entry: Dictionary = _lights[id]
		var light: Light3D = entry.get("node") as Light3D
		if light == null or not is_instance_valid(light):
			continue
		var group: String = entry["group"]
		if not group_lists.has(group):
			group_lists[group] = []
		group_lists[group].append(entry)

	for group: String in group_lists.keys():
		var entries: Array = group_lists[group]
		for idx: int in entries.size():
			var entry: Dictionary = entries[idx]
			var light: Light3D = entry["node"] as Light3D
			total += 1
			if light is DirectionalLight3D:
				var sun := light as DirectionalLight3D
				sun.visible = bool(entry["visible"])
				sun.shadow_enabled = bool(entry["shadow_enabled"])
				sun.directional_shadow_max_distance = SUN_SHADOW_DISTANCE[_preset]
				sun.directional_shadow_mode = SUN_SHADOW_MODES[_preset] as DirectionalLight3D.ShadowMode
				if sun.visible:
					active += 1
				continue

			if light is OmniLight3D:
				var omni := light as OmniLight3D
				var base_visible: bool = bool(entry["visible"])
				var base_range: float = float(entry["omni_range"])
				var base_shadow: bool = bool(entry["shadow_enabled"])

				match _preset:
					PRESET_LOW:
						var keep: bool = base_visible
						if group == "shop" or group == "garland":
							keep = false
						elif group == "pendant":
							# Keep a balanced 3-of-6 checkerboard on BarWorld, or even indices otherwise.
							keep = base_visible and ((idx in [0, 3, 4]) if entries.size() == 6 else (idx % 2 == 0))
						elif group == "street":
							keep = base_visible and idx == 0
						omni.visible = keep
						omni.shadow_enabled = false
						omni.omni_range = minf(base_range, OMNI_RANGE_CAP[PRESET_LOW])
						omni.distance_fade_enabled = true
						omni.distance_fade_begin = OMNI_FADE_BEGIN[PRESET_LOW]
						omni.distance_fade_length = OMNI_FADE_LENGTH[PRESET_LOW]
						omni.distance_fade_shadow = OMNI_FADE_BEGIN[PRESET_LOW]
					PRESET_MEDIUM:
						var keep: bool = base_visible
						if group == "shop":
							# Keep central shop lights (indices 1, 3 of 5), cull outer distant ones.
							keep = base_visible and (idx % 2 == 1)
						elif group == "garland":
							keep = base_visible and (idx % 2 == 0)
						omni.visible = keep
						omni.shadow_enabled = false
						omni.omni_range = minf(base_range, OMNI_RANGE_CAP[PRESET_MEDIUM])
						omni.distance_fade_enabled = true
						omni.distance_fade_begin = OMNI_FADE_BEGIN[PRESET_MEDIUM]
						omni.distance_fade_length = OMNI_FADE_LENGTH[PRESET_MEDIUM]
						omni.distance_fade_shadow = OMNI_FADE_BEGIN[PRESET_MEDIUM]
					_:
						omni.visible = base_visible
						omni.shadow_enabled = false if group in ["shop", "garland"] else base_shadow
						omni.omni_range = minf(base_range, OMNI_RANGE_CAP[PRESET_HIGH])
						if group == "shop":
							omni.distance_fade_enabled = true
							omni.distance_fade_begin = OMNI_FADE_BEGIN[PRESET_HIGH]
							omni.distance_fade_length = OMNI_FADE_LENGTH[PRESET_HIGH]
							omni.distance_fade_shadow = OMNI_FADE_BEGIN[PRESET_HIGH]
						else:
							omni.distance_fade_enabled = bool(entry["fade_enabled"])
							omni.distance_fade_begin = float(entry["fade_begin"])
							omni.distance_fade_length = float(entry["fade_length"])
							omni.distance_fade_shadow = float(entry["fade_shadow"])

				if omni.visible and omni.is_visible_in_tree():
					active += 1
			else:
				if light.visible and light.is_visible_in_tree():
					active += 1

	_active_lights = active
	_total_lights = total
	group_indices.clear()


# --- Mesh visibility range & shadow culling ----------------------------------

func _record_mesh(mesh_inst: MeshInstance3D) -> void:
	var id: int = mesh_inst.get_instance_id()
	if _meshes.has(id):
		return
	var category: String = _classify_mesh(mesh_inst)
	if category.is_empty():
		return
	_meshes[id] = {
		"node": mesh_inst,
		"category": category,
		"vis_end": mesh_inst.visibility_range_end,
		"vis_margin": mesh_inst.visibility_range_end_margin,
		"fade_mode": mesh_inst.visibility_range_fade_mode,
		"cast_shadow": mesh_inst.cast_shadow,
	}


func _classify_mesh(mesh_inst: MeshInstance3D) -> String:
	var top: String = _top_container_name(mesh_inst)
	if top == "Stations" or top == "NPCs" or top == "Players":
		return ""
	var max_extent: float = 0.0
	if mesh_inst.mesh != null:
		var sz: Vector3 = mesh_inst.mesh.get_aabb().size * mesh_inst.scale.abs()
		max_extent = maxf(sz.x, maxf(sz.y, sz.z))
	if top == "Village":
		return "village_detail" if max_extent < VILLAGE_DETAIL_EXTENT else "village_shell"
	if top in ["Building", "Garland", "Furniture", "Crates", "DirtSpots", "TerraceDeck", "TerraceExpansion"]:
		if max_extent > 0.0 and max_extent <= SMALL_PROP_EXTENT:
			return "small_prop"
		if top in ["Furniture", "Crates", "DirtSpots", "Garland"] and max_extent <= MEDIUM_PROP_EXTENT:
			return "medium_prop"
		if top == "Building" and max_extent > 0.0 and max_extent <= BUILDING_TRIM_EXTENT:
			return "building_trim"
	return ""


func _apply_meshes() -> void:
	var configured: int = 0
	for id: Variant in _meshes.keys():
		var entry: Dictionary = _meshes[id]
		if _apply_mesh_entry(entry):
			configured += 1
	_culled_meshes_configured = configured


func _apply_mesh_entry(entry: Dictionary) -> bool:
	if entry.is_empty():
		return false
	var mesh_inst: MeshInstance3D = entry.get("node") as MeshInstance3D
	if mesh_inst == null or not is_instance_valid(mesh_inst):
		return false
	var category: String = entry["category"]
	var base_shadow: GeometryInstance3D.ShadowCastingSetting = entry["cast_shadow"]

	if _preset == PRESET_HIGH:
		mesh_inst.visibility_range_end = float(entry["vis_end"])
		mesh_inst.visibility_range_end_margin = float(entry["vis_margin"])
		mesh_inst.visibility_range_fade_mode = entry["fade_mode"]
		# Sub-45 cm micro-props (flower petals, clock ticks, garland bulbs) never need sun shadow passes.
		if category == "small_prop":
			mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mesh_inst.cast_shadow = base_shadow
		return false

	var vis_end: float = 0.0
	var vis_margin: float = 2.0
	var disable_shadow: bool = false

	match category:
		"village_detail":
			vis_end = 15.0 if _preset == PRESET_LOW else 24.0
			vis_margin = 2.0 if _preset == PRESET_LOW else 3.0
			disable_shadow = true
		"village_shell":
			vis_end = 36.0 if _preset == PRESET_LOW else 50.0
			vis_margin = 3.0 if _preset == PRESET_LOW else 4.0
			disable_shadow = true
		"small_prop":
			vis_end = 9.0 if _preset == PRESET_LOW else 16.0
			vis_margin = 1.5 if _preset == PRESET_LOW else 2.0
			disable_shadow = true
		"medium_prop":
			vis_end = 18.0 if _preset == PRESET_LOW else 26.0
			vis_margin = 2.0 if _preset == PRESET_LOW else 2.5
			disable_shadow = _preset == PRESET_LOW
		"building_trim":
			vis_end = 14.0 if _preset == PRESET_LOW else 22.0
			vis_margin = 2.0
			disable_shadow = true

	mesh_inst.visibility_range_end = vis_end
	mesh_inst.visibility_range_end_margin = vis_margin
	mesh_inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	if disable_shadow:
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		mesh_inst.cast_shadow = base_shadow
	return vis_end > 0.0


# --- NPC label & off-screen / distance throttling ----------------------------

func _record_npc(npc: Node3D) -> void:
	var id: int = npc.get_instance_id()
	if _npcs.has(id):
		return
	var label: Label3D = npc.get_node_or_null("Label3D") as Label3D
	var anims: Array[AnimationPlayer] = []
	for child: Node in npc.find_children("*", "AnimationPlayer", true, false):
		if child is AnimationPlayer:
			anims.append(child as AnimationPlayer)
	var meshes: Array[MeshInstance3D] = []
	for child: Node in npc.find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			meshes.append(child as MeshInstance3D)
	_npcs[id] = {
		"node": npc,
		"label": label,
		"anims": anims,
		"meshes": meshes,
		"model": npc.get_node_or_null("Model") as Node3D,
	}


func _update_npcs() -> void:
	_culled_labels = 0
	_throttled_npcs = 0
	if _headless or _npcs.is_empty():
		return
	var vp: Viewport = get_viewport() if is_inside_tree() else null
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	var label_dist: float = NPC_LABEL_DIST[_preset]
	var label_dist_sq: float = label_dist * label_dist
	var cosmetic_dist: float = NPC_COSMETIC_DIST[_preset]
	var cosmetic_dist_sq: float = cosmetic_dist * cosmetic_dist
	var shadow_dist: float = NPC_SHADOW_DIST[_preset]
	var shadow_dist_sq: float = shadow_dist * shadow_dist
	var stride: int = NPC_OFFSCREEN_STRIDE[_preset]
	var cam_pos: Vector3 = cam.global_position if cam != null else Vector3.ZERO

	var idx: int = 0
	for id: Variant in _npcs.keys():
		var entry: Dictionary = _npcs[id]
		var npc: Node3D = entry.get("node") as Node3D
		if npc == null or not is_instance_valid(npc) or not npc.is_inside_tree():
			continue

		var label: Label3D = entry.get("label") as Label3D
		var pos: Vector3 = npc.global_position
		var dist_sq: float = cam_pos.distance_squared_to(pos) if cam != null else 0.0
		var in_frustum: bool = true
		if cam != null:
			in_frustum = (
				cam.is_position_in_frustum(pos)
				or cam.is_position_in_frustum(pos + Vector3.UP * 1.1)
				or cam.is_position_in_frustum(pos + Vector3.UP * 2.0)
			)

		# Label3D distance + frustum culling
		if label != null and is_instance_valid(label):
			label.visibility_range_end = label_dist
			var show_label: bool = (cam == null) or (in_frustum and dist_sq <= label_dist_sq)
			label.visible = show_label
			if not show_label:
				_culled_labels += 1

		# Off-screen / distant cosmetic bob & animation throttling
		var should_throttle: bool = cam != null and ((not in_frustum) or (dist_sq > cosmetic_dist_sq))
		npc.set_meta("perf_throttled", should_throttle)
		if should_throttle:
			_throttled_npcs += 1
			var allow_tick: bool = ((_tick_counter + idx) % stride) == 0
			npc.set_process(allow_tick)
			var model: Node3D = entry.get("model") as Node3D
			if model != null and is_instance_valid(model) and model.position.y != 0.0:
				model.position.y = 0.0
		else:
			npc.set_process(true)

		for anim: AnimationPlayer in entry.get("anims", []):
			if is_instance_valid(anim):
				anim.active = not should_throttle

		# Distant NPC shadow culling on LOW / MEDIUM
		var cast_shadow: bool = true
		if cam != null:
			if _preset == PRESET_LOW:
				cast_shadow = in_frustum and dist_sq <= shadow_dist_sq
			elif _preset == PRESET_MEDIUM:
				cast_shadow = dist_sq <= shadow_dist_sq
		var shadow_setting: GeometryInstance3D.ShadowCastingSetting = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		for mesh_inst: MeshInstance3D in entry.get("meshes", []):
			if is_instance_valid(mesh_inst) and mesh_inst.cast_shadow != shadow_setting:
				mesh_inst.cast_shadow = shadow_setting

		idx += 1


# --- Tree helpers ------------------------------------------------------------

func _is_descendant_of_target(node: Node) -> bool:
	var p: Node = node.get_parent()
	while p != null:
		if p == _target:
			return true
		p = p.get_parent()
	return false


func _top_container_name(node: Node) -> String:
	var current: Node = node
	while current != null and current.get_parent() != _target:
		current = current.get_parent()
	return String(current.name) if current != null else ""


func _is_inside_actor_container(node: Node) -> bool:
	var top: String = _top_container_name(node)
	return top == "NPCs" or top == "Players"


func _is_npc_node(node: Node) -> bool:
	if node is NpcBody:
		return true
	if node is Node3D and node.get_parent() != null and node.get_parent().name == "NPCs":
		return true
	return false


func _prune_freed() -> void:
	for table: Dictionary in [_lights, _meshes, _npcs]:
		for id: Variant in table.keys():
			var node: Variant = table[id].get("node")
			if node == null or not is_instance_valid(node):
				table.erase(id)
