extends Node
## Autoload as GraphicsSettings. Display preferences are independent of quality.

signal quality_changed(preset: int)

enum Quality { LOW, MEDIUM, HIGH }

const PATH := "user://settings.cfg"
const SECTION := "graphics"
const MSAA := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]
const SCALE := [0.75, 1.0, 1.0]
const ATLAS := [1024, 2048, 4096]
const SHADOW_DISTANCE := [20.0, 40.0, 65.0]

var quality: int = Quality.MEDIUM
var resolution := Vector2i(1920, 1080)
var fullscreen := false
var vsync_mode: DisplayServer.VSyncMode = DisplayServer.VSYNC_ENABLED
var max_fps := 60
var _preserve_cli_uncapped := false


func _ready() -> void:
	if _is_headless():
		return
	# Preserve CLI --disable-vsync / --max-fps 0 overrides during initial load (benchmarks/profiling).
	_preserve_cli_uncapped = DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED
	load_settings()
	var tree := get_tree()
	if tree != null:
		tree.node_added.connect(_on_node_added)
	var window := get_window()
	if window != null:
		window.size_changed.connect(_apply_scale)


func load_settings() -> void:
	var config := ConfigFile.new()
	var result := config.load(PATH)
	if result != OK and result != ERR_FILE_NOT_FOUND:
		push_warning("Graphics settings: %s" % error_string(result))
	if result == OK:
		quality = clampi(_read_int(config, "quality", quality), Quality.LOW, Quality.HIGH)
		var size: Variant = config.get_value(SECTION, "resolution", resolution)
		if size is Vector2i and size.x > 0 and size.y > 0:
			resolution = size
		var mode: Variant = config.get_value(SECTION, "fullscreen", fullscreen)
		if mode is bool:
			fullscreen = mode
		vsync_mode = clampi(_read_int(config, "vsync_mode", vsync_mode),
			DisplayServer.VSYNC_DISABLED, DisplayServer.VSYNC_MAILBOX) as DisplayServer.VSyncMode
		max_fps = maxi(0, _read_int(config, "max_fps", max_fps))
	_apply_display()
	_apply_quality()


func _read_int(config: ConfigFile, key: String, fallback: int) -> int:
	var value: Variant = config.get_value(SECTION, key, fallback)
	return value if value is int else fallback


func save_settings() -> Error:
	# Other autoloads can own sections of the same file.
	var config := ConfigFile.new()
	var result := config.load(PATH)
	if result != OK and result != ERR_FILE_NOT_FOUND:
		push_warning("Cannot update settings: %s" % error_string(result))
		return result
	config.set_value(SECTION, "quality", quality)
	config.set_value(SECTION, "resolution", resolution)
	config.set_value(SECTION, "fullscreen", fullscreen)
	config.set_value(SECTION, "vsync_mode", vsync_mode)
	config.set_value(SECTION, "max_fps", max_fps)
	result = config.save(PATH)
	if result != OK:
		push_warning("Cannot save settings: %s" % error_string(result))
	return result


func set_quality(preset: int) -> void:
	if preset < Quality.LOW or preset > Quality.HIGH or preset == quality:
		return
	quality = preset
	_apply_quality()
	save_settings()
	quality_changed.emit(quality)


func apply_quality_transient(preset: int) -> void:
	## Applies a preset at runtime without overwriting user://settings.cfg (benchmarks/tests).
	if preset < Quality.LOW or preset > Quality.HIGH:
		return
	var changed := preset != quality
	quality = preset
	_apply_quality()
	if changed:
		quality_changed.emit(quality)


func set_display_options(size: Vector2i, use_fullscreen: bool,
		vsync: DisplayServer.VSyncMode, fps_cap: int) -> void:
	if size.x <= 0 or size.y <= 0 or fps_cap < 0:
		return
	_preserve_cli_uncapped = false
	resolution = size
	fullscreen = use_fullscreen
	vsync_mode = vsync
	max_fps = fps_cap
	_apply_display()
	save_settings()


func _apply_display() -> void:
	if not _preserve_cli_uncapped:
		Engine.max_fps = max_fps
	if _is_headless():
		return
	var window := get_window()
	if window == null:
		return
	window.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	if not fullscreen:
		window.size = resolution
	if not _preserve_cli_uncapped:
		DisplayServer.window_set_vsync_mode(vsync_mode)
	_apply_scale()


func _apply_scale() -> void:
	if _is_headless():
		return
	var window := get_window()
	if window == null:
		return
	var scale_factor: float = SCALE[quality]
	# Fullscreen uses the desktop mode. Limit 3D resolution, keeping UI native.
	if fullscreen and window.size.x > 0 and window.size.y > 0:
		scale_factor *= minf(1.0, minf(float(resolution.x) / window.size.x,
			float(resolution.y) / window.size.y))
	var fsr := scale_factor < 1.0 and _is_forward_plus()
	window.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr else Viewport.SCALING_3D_MODE_BILINEAR
	window.scaling_3d_scale = clampf(scale_factor, 0.25, 1.0)


func _apply_quality() -> void:
	if _is_headless():
		return
	var window := get_window()
	if window == null:
		return
	window.msaa_3d = MSAA[quality]
	window.positional_shadow_atlas_size = ATLAS[quality]
	RenderingServer.directional_shadow_atlas_set_size(ATLAS[quality], true)
	_apply_scale()
	for type in ["DirectionalLight3D", "WorldEnvironment", "Camera3D"]:
		for node in window.find_children("*", type, true, false):
			_apply_to_node(node)


func _on_node_added(node: Node) -> void:
	if _is_headless():
		return
	# Defer until scene nodes have assigned their environment in _ready().
	if node is DirectionalLight3D or node is WorldEnvironment or node is Camera3D:
		_apply_to_node.call_deferred(node)


func _apply_to_node(node: Node) -> void:
	if _is_headless() or not is_instance_valid(node) or not node.is_inside_tree():
		return
	if node is DirectionalLight3D:
		node.directional_shadow_max_distance = SHADOW_DISTANCE[quality]
	elif _is_forward_plus():
		var environment: Environment = node.environment
		if environment != null:
			environment.glow_enabled = quality >= Quality.MEDIUM
			environment.ssao_enabled = quality == Quality.HIGH
			environment.ssil_enabled = quality == Quality.HIGH


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _is_forward_plus() -> bool:
	return not _is_headless() and RenderingServer.get_current_rendering_method() == "forward_plus"
