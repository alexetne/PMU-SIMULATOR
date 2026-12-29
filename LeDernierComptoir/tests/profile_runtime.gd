extends SceneTree
## Phase 6 real integrated runtime profiler for Le Dernier Comptoir.
##
## Modes (passed after `--`):
##   --mode=render --preset=low|medium|high --optimized=0|1
##     Loads real BarWorld.tscn + 14 SimSystems + 16 CustomerNPCs + 3 EmployeeNPCs
##     + sweeping Camera3D; warms up 30 frames, samples 120 frames on the active renderer.
##   --mode=sim_bench
##     Headless CPU simulation tick benchmark (500 x step_fixed(0.1)) with 16-20 active
##     customers + 3 employees + active horse race + day cycle + ENet payload budget.

const WARMUP_FRAMES: int = 30
const SAMPLE_FRAMES: int = 120
const RESOLUTION: Vector2i = Vector2i(1920, 1080)

const CUSTOMER_COUNT: int = 16
const SIM_WARMUP_TICKS: int = 20
const SIM_SAMPLE_TICKS: int = 500
const SIM_FIXED_DT: float = 0.1
const ENET_RPC_OVERHEAD_BYTES: int = 24

const PRESET_MAP: Dictionary = {
	"low": 0,
	"medium": 1,
	"high": 2,
}

const AUTOLOAD_SPECS: Array[Array] = [
	["AppLogger", "res://scripts/core/app_logger.gd"],
	["EventBus", "res://scripts/core/event_bus.gd"],
	["DataLoader", "res://scripts/core/data_loader.gd"],
	["GraphicsSettings", "res://scripts/core/graphics_settings.gd"],
	["LocalizationManager", "res://scripts/localization/localization_manager.gd"],
	["SaveManager", "res://scripts/save_system/save_manager.gd"],
	["NetworkManager", "res://scripts/networking/network_manager.gd"],
	["CommandRouter", "res://scripts/networking/command_router.gd"],
]

var _mode: String = "render"
var _preset_name: String = "medium"
var _preset: int = 1
var _optimized: bool = false
var _headless: bool = DisplayServer.get_name() == "headless"
var _started: bool = false

# Use base Node types at script scope so SceneTree parses cleanly before autoload singletons exist.
var _world: Node3D = null
var _sim: Node = null
var _optimizer: Node = null
var _camera: Camera3D = null
var _npcs_container: Node3D = null
var _npc_bodies: Array[Node3D] = []
var _npc_ids: Array[String] = []
var _transform_sync: Node = null

var _frames: int = 0
var _last_us: int = 0
var _frame_times_ms: PackedFloat64Array = PackedFloat64Array()
var _gpu_times_ms: PackedFloat64Array = PackedFloat64Array()
var _cpu_render_times_ms: PackedFloat64Array = PackedFloat64Array()
var _total_draws: int = 0
var _total_primitives: int = 0
var _total_objects: int = 0
var _culled_labels_sum: int = 0
var _throttled_npcs_sum: int = 0


func _initialize() -> void:
	_parse_args()


func _parse_args() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.get_slice("=", 1)
		elif arg.begins_with("--preset="):
			_preset_name = arg.get_slice("=", 1).to_lower()
			_preset = int(PRESET_MAP.get(_preset_name, 1))
		elif arg.begins_with("--optimized="):
			_optimized = arg.get_slice("=", 1) == "1"


func _ensure_autoloads() -> void:
	for spec: Array in AUTOLOAD_SPECS:
		var node_name: String = spec[0]
		var script_path: String = spec[1]
		if root.get_node_or_null(node_name) != null:
			continue
		var script_res: GDScript = load(script_path) as GDScript
		if script_res == null:
			printerr("Failed to load autoload script: %s" % script_path)
			continue
		var inst: Node = script_res.new() as Node
		inst.name = node_name
		root.add_child(inst)


func _build_world_and_sim() -> void:
	var net: Node = root.get_node_or_null("NetworkManager")
	if net != null and net.has_method("start_solo"):
		net.call("start_solo")
	_transform_sync = root.get_node_or_null("NetworkManager/TransformSync")

	var packed: PackedScene = load("res://scenes/world/BarWorld.tscn") as PackedScene
	_world = packed.instantiate() as Node3D
	root.add_child(_world)

	# Activate terrace deck and garland so mid-game lighting/props are represented equally in Before & After.
	var terrace: Node3D = _world.get_node_or_null("TerraceDeck") as Node3D
	if terrace != null:
		terrace.visible = true
	var garland: Node3D = _world.get_node_or_null("Garland") as Node3D
	if garland != null:
		garland.visible = true

	_sim = _world.get_node_or_null("Simulation")
	_sim.call("set_authority_override", 1)
	_sim.call("attach_all_systems")
	_sim.call("start_new_game")
	# Disable automatic physics ticking so benchmarks control stepping deterministically.
	_sim.set_physics_process(false)

	var router: Node = root.get_node_or_null("CommandRouter")
	if router != null and router.has_method("bind_simulation"):
		router.call("bind_simulation", _sim)

	_npcs_container = _world.get_node_or_null("NPCs") as Node3D


func _unlock_and_hire_employees() -> int:
	var economy: Node = _sim.call("get_system", "economy")
	var upgrades: Node = _sim.call("get_system", "upgrades")
	var employees: Node = _sim.call("get_system", "employees")
	if economy == null or upgrades == null or employees == null:
		return 0
	economy.call("credit", 5000.0, "profiler_setup")
	for upg_id: String in [
		"svc_moulin_regle",
		"log_etageres_reserve",
		"staff_petite_annonce_menage",
		"staff_petite_annonce_barista",
		"staff_petite_annonce_reserve",
	]:
		upgrades.call("handle_command", 1, CommandTypes.CMD_BUY_UPGRADE, {"upgrade_id": upg_id})
	for role: String in ["barista", "cleaner", "stocker"]:
		employees.call("handle_command", 1, CommandTypes.CMD_HIRE_EMPLOYEE, {"role": role})
	return (employees.call("get_employees") as Array).size()


func _open_bar_at_hour(target_hour: float) -> void:
	var day_cycle: Node = _sim.call("get_system", "day_cycle")
	if day_cycle == null:
		return
	day_cycle.call("handle_command", 1, CommandTypes.CMD_OPEN_BAR, {})
	var state: Dictionary = day_cycle.call("to_save_dict")
	state["game_hour"] = target_hour
	state["phase"] = GameConstants.PHASE_OPEN
	state["paused"] = false
	day_cycle.call("from_save_dict", state)


# =============================================================================
# MODE A: REAL INTEGRATED RENDERING BENCHMARK (Before vs After, Low/Med/High)
# =============================================================================

func _setup_render_benchmark() -> void:
	_build_world_and_sim()
	_open_bar_at_hour(11.0)
	_unlock_and_hire_employees()

	var customers: Node = _sim.call("get_system", "customers")
	for i: int in CUSTOMER_COUNT:
		customers.call("spawn_customer")

	# Ensure visual NpcBody instances exist for every customer and employee.
	var cust_scene: PackedScene = load("res://scenes/npc/CustomerNPC.tscn") as PackedScene
	var emp_scene: PackedScene = load("res://scenes/npc/EmployeeNPC.tscn") as PackedScene
	for c: Dictionary in customers.call("get_customers"):
		_ensure_npc_body(String(c.customer_id), c, cust_scene)
	var employees: Node = _sim.call("get_system", "employees")
	for e: Dictionary in employees.call("get_employees"):
		_ensure_npc_body(String(e.employee_id), e, emp_scene)

	# Attach sweeping camera covering interior bar, counter, tables, frontage and terrace.
	_camera = Camera3D.new()
	_camera.name = "ProfilerCamera"
	_camera.fov = 75.0
	_world.add_child(_camera)
	_camera.current = true
	_update_camera_and_npcs(0)

	# Apply baseline GraphicsSettings preset (without mutating user://settings.cfg).
	var gfx: Node = root.get_node_or_null("GraphicsSettings")
	if gfx != null and gfx.has_method("apply_quality_transient"):
		gfx.call("apply_quality_transient", _preset)

	# Attach PerformanceOptimizer only in the "After" pass.
	if _optimized:
		var opt_script: GDScript = load("res://scripts/world/performance_optimizer.gd") as GDScript
		_optimizer = opt_script.new() as Node
		_optimizer.name = "PerformanceOptimizer"
		_world.add_child(_optimizer)
		_optimizer.call("apply_preset", _preset)

	Engine.max_fps = 0
	if not _headless:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		RenderingServer.frame_post_draw.connect(_on_frame_post_draw)


func _ensure_npc_body(npc_id: String, actor: Dictionary, scene: PackedScene) -> void:
	if _npcs_container == null:
		return
	var body: Node3D = _npcs_container.get_node_or_null(npc_id) as Node3D
	if body == null:
		body = scene.instantiate() as Node3D
		body.name = npc_id
		_npcs_container.add_child(body)
	body.call("configure", actor)
	if not _npc_bodies.has(body):
		_npc_bodies.append(body)
		_npc_ids.append(npc_id)


func _update_camera_and_npcs(frame_idx: int) -> void:
	var t: float = float(frame_idx) / float(WARMUP_FRAMES + SAMPLE_FRAMES)
	var angle: float = t * TAU
	# Sweep from inside bar (-3.2..+4.2) out to terrace (+6.8) and back across counter/village.
	var cam_pos := Vector3(
		sin(angle) * 4.2,
		1.75 + 0.25 * sin(angle * 2.0),
		1.6 + cos(angle) * 5.2
	)
	var look_target := Vector3(
		sin(angle + 0.65) * 2.5,
		1.25,
		-1.8 + sin(angle) * 3.8
	)
	if _camera != null:
		_camera.look_at_from_position(cam_pos, look_target, Vector3.UP)

	# Move all 16 customers + 3 employees continuously across bar, terrace and street.
	for i: int in _npc_bodies.size():
		var body: Node3D = _npc_bodies[i]
		if not is_instance_valid(body):
			continue
		var phase: float = i * 1.37 + frame_idx * 0.05
		var pos: Vector3
		if i < CUSTOMER_COUNT:
			var band: int = i % 3
			var base_z: float = -2.4 if band == 0 else (2.4 if band == 1 else 7.6)
			var base_x: float = ((i / 3) - 2.0) * 2.1
			pos = Vector3(
				clampf(base_x + sin(phase) * 1.4, -5.2, 5.2),
				0.0,
				clampf(base_z + cos(phase * 0.8) * 1.5, -3.5, 11.5)
			)
		else:
			# 3 employees patrolling behind counter / reserve / bar floor.
			var emp_idx: int = i - CUSTOMER_COUNT
			pos = Vector3(
				-3.6 + emp_idx * 2.8 + sin(phase) * 0.8,
				0.0,
				-3.4 + cos(phase) * 0.9
			)
		var yaw: float = atan2(cos(phase), -sin(phase * 0.8))
		if _transform_sync != null and _transform_sync.has_method("set_npc_transform"):
			_transform_sync.call("set_npc_transform", _npc_ids[i], pos, yaw, 1.4)
		# Keep visible NPCs moving directly and apply cosmetic walk bob unless throttled.
		var throttled: bool = bool(body.get_meta("perf_throttled", false))
		if not throttled:
			body.position = pos
			body.rotation.y = yaw
			var model: Node3D = body.get_node_or_null("Model") as Node3D
			if model != null:
				model.position.y = absf(sin(phase * 3.0)) * 0.035


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_ensure_autoloads()
		if _mode == "sim_bench":
			_run_sim_and_network_benchmark()
			_cleanup_before_quit()
			quit(0)
			return true
		_setup_render_benchmark()
		return false

	if _mode != "render":
		return false
	_update_camera_and_npcs(_frames)
	if _headless:
		_frames += 1
		if _frames >= WARMUP_FRAMES + SAMPLE_FRAMES:
			var stats: Dictionary = _optimizer.call("get_stats") if _optimizer != null else {}
			print(JSON.stringify({
				"mode": "render",
				"headless": true,
				"preset": _preset_name,
				"optimized": _optimized,
				"frames": _frames,
				"sim_systems": (_sim.call("get_systems") as Array).size(),
				"npc_count": _npc_bodies.size(),
				"active_lights": _count_active_lights(),
				"optimizer_stats": stats,
			}))
			_cleanup_before_quit()
			quit(0)
			return true
	return false


func _on_frame_post_draw() -> void:
	var now_us: int = Time.get_ticks_usec()
	_frames += 1
	if _frames > WARMUP_FRAMES:
		_frame_times_ms.append((now_us - _last_us) / 1000.0)
		var vp_rid: RID = root.get_viewport_rid()
		_gpu_times_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
		_cpu_render_times_ms.append(
			RenderingServer.viewport_get_measured_render_time_cpu(vp_rid)
			+ RenderingServer.get_frame_setup_time_cpu()
		)
		_total_draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		_total_primitives += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		_total_objects += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		if _optimizer != null:
			var st: Dictionary = _optimizer.call("get_stats")
			_culled_labels_sum += int(st.get("culled_labels", 0))
			_throttled_npcs_sum += int(st.get("throttled_npcs", 0))
	_last_us = now_us
	if _frame_times_ms.size() < SAMPLE_FRAMES:
		return

	RenderingServer.frame_post_draw.disconnect(_on_frame_post_draw)
	if root.size != RESOLUTION or _total_draws == 0 or _total_primitives == 0:
		printerr("Invalid render profile: viewport=%s draws=%d primitives=%d" % [
			root.size, _total_draws, _total_primitives])
		_cleanup_before_quit()
		quit(1)
		return

	var total_ms: float = 0.0
	for ms: float in _frame_times_ms:
		total_ms += ms
	_frame_times_ms.sort()
	var total_gpu_ms: float = 0.0
	for g: float in _gpu_times_ms:
		total_gpu_ms += g
	_gpu_times_ms.sort()
	var total_cpu_ms: float = 0.0
	for c_ms: float in _cpu_render_times_ms:
		total_cpu_ms += c_ms
	var p95_idx: int = clampi(ceili(SAMPLE_FRAMES * 0.95) - 1, 0, SAMPLE_FRAMES - 1)
	var active_lights: int = _count_active_lights()
	var total_lights: int = _count_total_lights()
	var opt_stats: Dictionary = _optimizer.call("get_stats") if _optimizer != null else {}

	print(JSON.stringify({
		"mode": "render",
		"preset": _preset_name,
		"preset_id": _preset,
		"optimized": _optimized,
		"renderer": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"resolution": "%dx%d" % [root.size.x, root.size.y],
		"warmup_frames": WARMUP_FRAMES,
		"frames": SAMPLE_FRAMES,
		"sim_systems": (_sim.call("get_systems") as Array).size(),
		"customer_count": CUSTOMER_COUNT,
		"employee_count": _npc_bodies.size() - CUSTOMER_COUNT,
		"npc_count": _npc_bodies.size(),
		"avg_fps": snappedf(1000.0 * SAMPLE_FRAMES / total_ms, 0.01),
		"avg_frame_ms": snappedf(total_ms / SAMPLE_FRAMES, 0.001),
		"p95_frame_ms": snappedf(_frame_times_ms[p95_idx], 0.001),
		"avg_gpu_ms": snappedf(total_gpu_ms / SAMPLE_FRAMES, 0.001),
		"p95_gpu_ms": snappedf(_gpu_times_ms[p95_idx], 0.001),
		"avg_cpu_render_ms": snappedf(total_cpu_ms / SAMPLE_FRAMES, 0.001),
		"draw_calls": roundi(float(_total_draws) / SAMPLE_FRAMES),
		"objects_in_frame": roundi(float(_total_objects) / SAMPLE_FRAMES),
		"primitives": roundi(float(_total_primitives) / SAMPLE_FRAMES),
		"static_mem_mb": snappedf(OS.get_static_memory_usage() / 1048576.0, 0.01),
		"static_mem_peak_mb": snappedf(OS.get_static_memory_peak_usage() / 1048576.0, 0.01),
		"video_mem_mb": snappedf(RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.01),
		"active_lights": active_lights,
		"total_lights": total_lights,
		"avg_culled_labels": snappedf(float(_culled_labels_sum) / SAMPLE_FRAMES, 0.1) if _optimized else 0.0,
		"avg_throttled_npcs": snappedf(float(_throttled_npcs_sum) / SAMPLE_FRAMES, 0.1) if _optimized else 0.0,
		"culled_meshes_configured": int(opt_stats.get("culled_meshes_configured", 0)),
	}))
	_cleanup_before_quit()
	quit(0)


func _count_active_lights() -> int:
	if _world == null:
		return 0
	var count: int = 0
	for node: Node in _world.find_children("*", "Light3D", true, false):
		var light: Light3D = node as Light3D
		if light != null and light.visible and light.is_visible_in_tree():
			count += 1
	return count


func _count_total_lights() -> int:
	if _world == null:
		return 0
	return _world.find_children("*", "Light3D", true, false).size()


func _cleanup_before_quit() -> void:
	if _world != null and is_instance_valid(_world):
		if _world.get_parent() != null:
			_world.get_parent().remove_child(_world)
		_world.free()
		_world = null


# =============================================================================
# MODE B: HEADLESS CPU SIMULATION BENCHMARK + ENET PAYLOAD BUDGET
# =============================================================================

func _run_sim_and_network_benchmark() -> void:
	_build_world_and_sim()

	# Verify PerformanceOptimizer is 100% headless-safe across all presets.
	var opt_script: GDScript = load("res://scripts/world/performance_optimizer.gd") as GDScript
	_optimizer = opt_script.new() as Node
	_optimizer.name = "PerformanceOptimizer"
	_world.add_child(_optimizer)
	var headless_opt_ok: bool = true
	for p: int in [0, 1, 2]:
		_optimizer.call("apply_preset", p)
		var st: Dictionary = _optimizer.call("get_stats")
		if _headless and not bool(st.get("headless", false)):
			headless_opt_ok = false

	# Register 4 coop players in PlayerSystem.
	var players: Node = _sim.call("get_system", "players")
	for peer_id: int in [1, 2, 3, 4]:
		if players != null:
			players.call("register_player", peer_id, "Joueur_%d" % peer_id, "tok_%d" % peer_id)

	# Open bar just before first scheduled horse race (9.5h) so a horse race runs actively.
	_open_bar_at_hour(9.49)
	var emp_count: int = _unlock_and_hire_employees()

	# Spawn 16 active customers (target 16-20 active throughout 500 ticks as arrivals join).
	var customers: Node = _sim.call("get_system", "customers")
	for i: int in 16:
		customers.call("spawn_customer")

	# Warmup 20 fixed ticks (2.0s simulated).
	for w: int in SIM_WARMUP_TICKS:
		_sim.call("step_fixed", SIM_FIXED_DT)

	var races: Node = _sim.call("get_system", "horse_races")
	var day_cycle: Node = _sim.call("get_system", "day_cycle")
	var race_running_ticks: int = 0

	var tick_times_ms: PackedFloat64Array = PackedFloat64Array()
	tick_times_ms.resize(SIM_SAMPLE_TICKS)
	var min_customers: int = 999
	var max_customers: int = 0
	var sum_customers: int = 0

	for i: int in SIM_SAMPLE_TICKS:
		# Keep customer population in 16-20 range during the full 500-tick run.
		var cur_cust: int = (customers.call("get_customers") as Array).size()
		while cur_cust < 16:
			customers.call("spawn_customer")
			cur_cust = (customers.call("get_customers") as Array).size()

		# Keep a horse race actively running (when race 1 finishes at 35s, jump to next race).
		if races != null and not _has_running_race(races) and day_cycle != null:
			var next_start: float = _next_scheduled_race_hour(races)
			if next_start > 0.0:
				var st_dc: Dictionary = day_cycle.call("to_save_dict")
				st_dc["game_hour"] = next_start
				st_dc["phase"] = GameConstants.PHASE_OPEN
				day_cycle.call("from_save_dict", st_dc)

		var t0: int = Time.get_ticks_usec()
		_sim.call("step_fixed", SIM_FIXED_DT)
		var t1: int = Time.get_ticks_usec()
		tick_times_ms[i] = (t1 - t0) / 1000.0

		cur_cust = (customers.call("get_customers") as Array).size()
		min_customers = mini(min_customers, cur_cust)
		max_customers = maxi(max_customers, cur_cust)
		sum_customers += cur_cust
		if races != null and _has_running_race(races):
			race_running_ticks += 1

	var total_sim_ms: float = 0.0
	for ms: float in tick_times_ms:
		total_sim_ms += ms
	tick_times_ms.sort()
	var avg_tick_ms: float = total_sim_ms / SIM_SAMPLE_TICKS
	var median_tick_ms: float = tick_times_ms[SIM_SAMPLE_TICKS / 2]
	var p95_tick_ms: float = tick_times_ms[ceili(SIM_SAMPLE_TICKS * 0.95) - 1]
	var p99_tick_ms: float = tick_times_ms[ceili(SIM_SAMPLE_TICKS * 0.99) - 1]
	var max_tick_ms: float = tick_times_ms[SIM_SAMPLE_TICKS - 1]

	# --- ENet payload budget & WorldSerializer / LateJoinSnapshot sizes ---
	var serializer_script: GDScript = load("res://scripts/save_system/world_serializer.gd") as GDScript
	var serialized: Dictionary = serializer_script.call("serialize", _sim)
	var save_json_bytes: int = JSON.stringify(serialized).to_utf8_buffer().size()
	var save_var_raw: PackedByteArray = var_to_bytes(serialized)
	var save_var_zstd: PackedByteArray = save_var_raw.compress(FileAccess.COMPRESSION_ZSTD)

	var late_script: GDScript = load("res://scripts/networking/late_join_snapshot.gd") as GDScript
	var late_snap: Dictionary = late_script.call("build", _sim, 500)
	var late_encoded: Dictionary = late_script.call("encode", late_snap)
	var late_raw_bytes: int = int(late_encoded["raw_size"])
	var late_chunks: Array = late_encoded["chunks"]
	var late_zstd_bytes: int = 0
	for ch: PackedByteArray in late_chunks:
		late_zstd_bytes += ch.size()

	# Measure exact TransformSync wire payloads for 4 players @ 20 Hz + N NPCs @ 10 Hz.
	var p_ids := PackedInt32Array([1, 2, 3, 4])
	var p_data := PackedFloat32Array()
	for p_i: int in 4:
		p_data.append_array(PackedFloat32Array([
			-1.25 - p_i, 0.0, -3.75, 0.5, -0.1, 1.8, 0.0, 0.4, 4.0
		]))
	var player_state_payload_bytes: int = var_to_bytes([p_ids, p_data]).size() + ENET_RPC_OVERHEAD_BYTES
	var player_input_payload_bytes: int = var_to_bytes([
		1024, Vector3(-1.25, 0.0, -3.75), 0.5, -0.1, Vector3(1.8, 0.0, 0.4), 4
	]).size() + ENET_RPC_OVERHEAD_BYTES

	var active_npc_ids: PackedStringArray = PackedStringArray()
	for c: Dictionary in customers.call("get_customers"):
		active_npc_ids.append(String(c.customer_id))
	var employees: Node = _sim.call("get_system", "employees")
	for e: Dictionary in employees.call("get_employees"):
		active_npc_ids.append(String(e.employee_id))
	var npc_batches: Array[int] = _measure_npc_batch_bytes(active_npc_ids)
	var npc_tick_bytes: int = 0
	for b: int in npc_batches:
		npc_tick_bytes += b

	var player_sync_hz: float = GameConstants.PLAYER_SYNC_HZ
	var npc_sync_hz: float = GameConstants.NPC_SYNC_HZ
	var c2s_per_client_bps: float = player_input_payload_bytes * player_sync_hz
	var s2c_players_per_client_bps: float = player_state_payload_bytes * player_sync_hz
	var s2c_npcs_per_client_bps: float = npc_tick_bytes * npc_sync_hz
	var s2c_total_per_client_bps: float = s2c_players_per_client_bps + s2c_npcs_per_client_bps

	print(JSON.stringify({
		"mode": "sim_bench",
		"headless": _headless,
		"headless_optimizer_ok": headless_opt_ok,
		"sim_systems": (_sim.call("get_systems") as Array).size(),
		"ticks": SIM_SAMPLE_TICKS,
		"fixed_dt_ms": SIM_FIXED_DT * 1000.0,
		"avg_tick_ms": snappedf(avg_tick_ms, 0.001),
		"median_tick_ms": snappedf(median_tick_ms, 0.001),
		"p95_tick_ms": snappedf(p95_tick_ms, 0.001),
		"p99_tick_ms": snappedf(p99_tick_ms, 0.001),
		"max_tick_ms": snappedf(max_tick_ms, 0.001),
		"tick_budget_pct_avg": snappedf(100.0 * avg_tick_ms / (SIM_FIXED_DT * 1000.0), 0.01),
		"tick_budget_pct_p95": snappedf(100.0 * p95_tick_ms / (SIM_FIXED_DT * 1000.0), 0.01),
		"customers_min": min_customers,
		"customers_max": max_customers,
		"customers_avg": snappedf(float(sum_customers) / SIM_SAMPLE_TICKS, 0.1),
		"employees": emp_count,
		"race_running_ticks": race_running_ticks,
		"end_game_hour": snappedf(float(day_cycle.call("get_game_hour")), 0.01) if day_cycle != null else 0.0,
		"static_mem_mb": snappedf(OS.get_static_memory_usage() / 1048576.0, 0.01),
		"static_mem_peak_mb": snappedf(OS.get_static_memory_peak_usage() / 1048576.0, 0.01),
		"world_serializer_json_kb": snappedf(save_json_bytes / 1024.0, 0.01),
		"world_serializer_raw_kb": snappedf(save_var_raw.size() / 1024.0, 0.01),
		"world_serializer_zstd_kb": snappedf(save_var_zstd.size() / 1024.0, 0.01),
		"late_join_raw_kb": snappedf(late_raw_bytes / 1024.0, 0.01),
		"late_join_zstd_kb": snappedf(late_zstd_bytes / 1024.0, 0.01),
		"late_join_chunks": late_chunks.size(),
		"enet_npc_count": active_npc_ids.size(),
		"enet_npc_batches_per_tick": npc_batches.size(),
		"enet_player_input_bytes": player_input_payload_bytes,
		"enet_player_states_bytes": player_state_payload_bytes,
		"enet_npc_states_bytes": npc_tick_bytes,
		"enet_c2s_per_client_kbps": snappedf(c2s_per_client_bps / 1024.0, 0.01),
		"enet_s2c_players_per_client_kbps": snappedf(s2c_players_per_client_bps / 1024.0, 0.01),
		"enet_s2c_npcs_per_client_kbps": snappedf(s2c_npcs_per_client_bps / 1024.0, 0.01),
		"enet_s2c_total_per_client_kbps": snappedf(s2c_total_per_client_bps / 1024.0, 0.01),
		"enet_server_out_3_remote_kbps": snappedf((s2c_total_per_client_bps * 3.0) / 1024.0, 0.01),
		"enet_server_out_4_remote_kbps": snappedf((s2c_total_per_client_bps * 4.0) / 1024.0, 0.01),
		"enet_server_in_4_remote_kbps": snappedf((c2s_per_client_bps * 4.0) / 1024.0, 0.01),
	}))


func _measure_npc_batch_bytes(npc_ids: PackedStringArray) -> Array[int]:
	var batch_sizes: Array[int] = []
	var ids := PackedStringArray()
	var data := PackedFloat32Array()
	var est_size: int = 0
	for npc_id: String in npc_ids:
		var entry_size: int = npc_id.to_utf8_buffer().size() + 8 + TransformSync.NPC_STRIDE * 4
		if est_size + entry_size > TransformSync.MAX_BATCH_BYTES and not ids.is_empty():
			batch_sizes.append(var_to_bytes([ids, data]).size() + ENET_RPC_OVERHEAD_BYTES)
			ids.clear()
			data.clear()
			est_size = 0
		ids.append(npc_id)
		data.append_array(PackedFloat32Array([1.2, 0.0, 2.5, 1.57, 1.8]))
		est_size += entry_size
	if not ids.is_empty():
		batch_sizes.append(var_to_bytes([ids, data]).size() + ENET_RPC_OVERHEAD_BYTES)
	return batch_sizes


func _has_running_race(races: Node) -> bool:
	for race: Dictionary in races.call("get_schedule"):
		if race.get("state") == "running":
			return true
	return false


func _next_scheduled_race_hour(races: Node) -> float:
	for race: Dictionary in races.call("get_schedule"):
		if race.get("state") == "scheduled":
			return float(race.get("start_hour", -1.0))
	return -1.0
