extends Node
## Client-local sound bank. Only ambience players may hold a looping stream.

const SETTINGS_PATH := "user://settings.cfg"
const BUSES: Array[String] = ["Master", "SFX", "Ambience", "UI"]
const SHOTS: Array[String] = [
	"coffee_brew", "cup_clink", "cash_register", "door_bell", "footstep_wood",
	"pickup_item", "place_furniture", "clean_scrub", "machine_breakdown",
	"repair_wrench", "race_fanfare", "ui_click", "quest_complete", "day_end_bell",
]
const LOOPS: Array[String] = ["crowd_murmur_loop", "rain_ambience_loop", "village_street_loop"]
const TRIM_DB := {
	"footstep_wood": -15.0, "door_bell": -13.0, "ui_click": -15.0,
	"race_fanfare": -12.0, "quest_complete": -11.0, "coffee_brew": -11.0,
}

var _sounds: Dictionary[String, AudioStreamWAV] = {}
var _ui: Array[AudioStreamPlayer] = []
var _sfx: Array[AudioStreamPlayer] = []
var _spatial: Array[AudioStreamPlayer3D] = []
var _ambience: Dictionary[String, AudioStreamPlayer] = {}
var _targets: Dictionary[String, float] = {}
var _customers := 0
var _raining := false
var _outdoor := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_restore_volumes()
	for id: String in SHOTS + LOOPS:
		var path := "res://assets/audio/%s.wav" % id
		var sound: AudioStreamWAV
		if ResourceLoader.exists(path):
			sound = load(path) as AudioStreamWAV
		if sound == null:
			AppLogger.warn("audio", "Sound unavailable", {"path": path})
			continue
		_sounds[id] = sound
		if id in LOOPS:
			var layer := _new_player("Ambience")
			layer.stream = sound
			layer.volume_linear = 0.0
			_ambience[id] = layer
			_targets[id] = 0.0

	# Keep UI responsive even when the world pools are saturated.
	for i: int in 4:
		_ui.append(_new_player("UI"))
	for i: int in 8:
		_sfx.append(_new_player("SFX"))
	for i: int in 12:
		var player := AudioStreamPlayer3D.new()
		player.bus = &"SFX"
		player.unit_size = 3.0
		player.max_distance = 30.0
		add_child(player)
		_spatial.append(player)
	_connect_events()


func _new_player(bus: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


func get_loaded_sound_ids() -> Array[String]:
	return _sounds.keys()


func play_ui(sound_id: String) -> void:
	_play_flat(_ui, sound_id)


func play_sfx(sound_id: String) -> void:
	_play_flat(_sfx, sound_id)


func _play_flat(pool: Array[AudioStreamPlayer], sound_id: String) -> void:
	if not _sounds.has(sound_id) or sound_id in LOOPS:
		return
	# Drop excess requests instead of interrupting an active attack or tail.
	for player: AudioStreamPlayer in pool:
		if not player.playing:
			player.stream = _sounds[sound_id]
			player.volume_db = TRIM_DB.get(sound_id, -8.0)
			player.play()
			return


func play_at(sound_id: String, position: Vector3) -> void:
	if not _sounds.has(sound_id) or sound_id in LOOPS:
		return
	if not position.is_finite():
		play_sfx(sound_id)
		return
	for player: AudioStreamPlayer3D in _spatial:
		if not player.playing:
			player.stream = _sounds[sound_id]
			player.global_position = position
			player.volume_db = TRIM_DB.get(sound_id, -8.0)
			player.max_db = player.volume_db
			player.play()
			return


func set_bus_volume(bus_name: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0 or bus_name not in BUSES or not is_finite(linear):
		return
	var level := clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_volume_linear(index, level)
	# Reload so a graphics or locale change made since startup survives the write.
	var config := ConfigFile.new()
	var result := config.load(SETTINGS_PATH)
	if result == OK or result == ERR_FILE_NOT_FOUND:
		config.set_value("audio", bus_name, level)
		result = config.save(SETTINGS_PATH)
	if result != OK:
		AppLogger.warn("audio", "Cannot save volume", {"error": error_string(result)})


func get_bus_volume(bus_name: String) -> float:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0 or bus_name not in BUSES:
		return 0.0
	return AudioServer.get_bus_volume_linear(index)


func _restore_volumes() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	for bus: String in BUSES:
		var index := AudioServer.get_bus_index(bus)
		var level: Variant = config.get_value("audio", bus, 1.0)
		if index >= 0 and (level is float or level is int) and is_finite(level):
			AudioServer.set_bus_volume_linear(index, clampf(level, 0.0, 1.0))


func set_ambience_state(customer_count: int, is_raining: bool, is_outdoor: bool) -> void:
	_customers = maxi(0, customer_count)
	_raining = is_raining
	_outdoor = is_outdoor
	var crowd := minf(1.0, sqrt(float(_customers) / 10.0))
	_targets["crowd_murmur_loop"] = crowd * (0.045 if _outdoor else 0.18)
	_targets["rain_ambience_loop"] = (0.17 if _outdoor else 0.065) if _raining else 0.0
	_targets["village_street_loop"] = 0.14 if _outdoor else 0.0
	set_process(true)


func _process(delta: float) -> void:
	# Ramp linear gains in place. Changes in occupancy never restart a running loop.
	var fading := false
	for id: String in _ambience:
		var layer := _ambience[id]
		var target := _targets[id]
		if target > 0.0 and not layer.playing:
			layer.play()
		var level := move_toward(layer.volume_linear, target, delta * 0.25)
		layer.volume_linear = level
		if level == 0.0 and layer.playing:
			layer.stop()
		if level != target:
			fading = true
	set_process(fading)


func _connect_events() -> void:
	EventBus.sound_requested.connect(_on_sound_requested)
	EventBus.bar_opened.connect(play_sfx.bind("door_bell").unbind(1))
	EventBus.bar_closed.connect(play_sfx.bind("day_end_bell").unbind(1))
	EventBus.day_ended.connect(set_ambience_state.bind(0, false, false).unbind(2))
	EventBus.checkout_completed.connect(play_sfx.bind("cash_register").unbind(4))
	EventBus.preparation_completed.connect(_on_prepared)
	EventBus.station_broken_down.connect(play_sfx.bind("machine_breakdown").unbind(1))
	EventBus.station_repaired.connect(play_sfx.bind("repair_wrench").unbind(2))
	EventBus.spot_cleaned.connect(play_sfx.bind("clean_scrub").unbind(2))
	EventBus.furniture_placed.connect(play_sfx.bind("place_furniture").unbind(1))
	EventBus.quest_completed.connect(play_ui.bind("quest_complete").unbind(2))
	EventBus.race_started.connect(play_sfx.bind("race_fanfare").unbind(2))
	EventBus.race_finished.connect(play_sfx.bind("race_fanfare").unbind(2))
	EventBus.customer_spawned.connect(_on_customer_spawned)
	EventBus.customer_left.connect(_on_customer_left)


func _on_sound_requested(sound_id: String, position: Vector3) -> void:
	if sound_id == "ui_click":
		play_ui(sound_id)
	else:
		# PlayerController emits the generic action name.
		play_at("footstep_wood" if sound_id == "footstep" else sound_id, position)


func _on_prepared(station_id: String, product_id: String, _item_id: String) -> void:
	if station_id.begins_with("coffee_machine") or product_id in [
		"espresso_vallee", "grand_creme", "chocolat_mamie_jeanne"
	]:
		play_sfx("coffee_brew")
	else:
		play_sfx("cup_clink")


func _on_customer_spawned(_customer: Dictionary) -> void:
	set_ambience_state(_customers + 1, _raining, _outdoor)


func _on_customer_left(_customer_id: String, _reason: String, _satisfaction: float) -> void:
	set_ambience_state(_customers - 1, _raining, _outdoor)
