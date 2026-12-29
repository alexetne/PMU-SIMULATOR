class_name RaceTV
extends StationNode

@export var screen_origin: Vector3 = Vector3(0, 0.296, 0.07)
var _screen: Label3D
var _race_id: String = ""
var _lanes: Array[String] = []
var _next: Dictionary = {}


func _init() -> void:
	super(GameConstants.STATION_TELEVISION)


func _ready() -> void:
	super()
	_screen = Label3D.new()
	_screen.name = "RaceScreen"
	_screen.position = screen_origin
	_screen.font_size = 32
	_screen.pixel_size = 0.001
	_screen.outline_size = 5
	_screen.modulate = Color("#ffd978")
	_screen.text = tr("RACE_SCHEDULE")
	add_child(_screen)
	EventBus.race_scheduled.connect(_on_scheduled)
	EventBus.race_started.connect(_on_started)
	EventBus.race_progressed.connect(_on_progress)
	EventBus.race_finished.connect(_on_finished)


func _actions(_held: Dictionary) -> Array[Dictionary]:
	return [_use("watch")]


func _on_scheduled(race: Dictionary) -> void:
	_next = race
	if _race_id.is_empty():
		_show_next()


func _show_next() -> void:
	var minutes: int = roundi(float(_next.start_hour) * 60.0)
	_screen.text = "%s\n%02d:%02d" % [tr("RACE_SCHEDULE"), minutes / 60, minutes % 60]


func _on_started(id: String, horses: Array[String]) -> void:
	_race_id = id
	_lanes = horses.duplicate()
	if _next.get("race_id") == id:
		_next = {}
	_on_progress(id, {})


func _on_progress(id: String, progress: Dictionary) -> void:
	if id != _race_id:
		return
	var lines: PackedStringArray = [tr("RACE_LIVE")]
	for horse: String in _lanes:
		var step: int = roundi(clampf(progress.get(horse, 0.0), 0.0, 1.0) * 12)
		lines.append("%s   %s●%s" % [_horse_name(horse), "━".repeat(step), "·".repeat(12 - step)])
	_screen.text = "\n".join(lines)


func _horse_name(id: String) -> String:
	return DataLoader.get_horse(id).get("name", id)


func _on_finished(id: String, ranking: Array[String]) -> void:
	if id != _race_id:
		return
	_race_id = ""
	var lines: PackedStringArray = [tr("RACE_RESULTS")]
	for i: int in mini(3, ranking.size()):
		lines.append("%d   %s" % [i + 1, _horse_name(ranking[i])])
	_screen.text = "\n".join(lines)
	if not _next.is_empty():
		get_tree().create_timer(8.0).timeout.connect(_after_results)


func _after_results() -> void:
	if _race_id.is_empty() and not _next.is_empty():
		_show_next()
