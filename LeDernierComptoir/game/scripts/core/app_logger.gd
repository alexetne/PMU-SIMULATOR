extends Node
## Autoload "AppLogger": structured logging. First autoload, depends on nothing.
##
## Line format: 2026-12-29T14:03:21 [WARN] [economy] message {"key":"value"}
## Command line (after "--"): --log-level=debug|info|warn|error|off
##                            --app-log-file=<path>
## "--log-level debug" works too. --log-file is not reused: Godot owns it.
## Main thread only. Never log player tokens or IP addresses at info level.

signal entry_logged(entry: Dictionary)

enum Level { DEBUG, INFO, WARN, ERROR, OFF }

const LEVEL_NAMES: Array[String] = ["debug", "info", "warn", "error", "off"]
const RING_CAPACITY: int = 500

var min_level: Level = Level.INFO

var _entries: Array[Dictionary] = []
var _next_index: int = 0
var _file: FileAccess = null


func _init() -> void:
	# Done in _init so that every later autoload already logs at the right level.
	configure_from_args(OS.get_cmdline_args() + OS.get_cmdline_user_args())


func _exit_tree() -> void:
	disable_file_output()


func debug(module: String, message: String, context: Dictionary = {}) -> void:
	write(Level.DEBUG, module, message, context)


func info(module: String, message: String, context: Dictionary = {}) -> void:
	write(Level.INFO, module, message, context)


func warn(module: String, message: String, context: Dictionary = {}) -> void:
	write(Level.WARN, module, message, context)


func error(module: String, message: String, context: Dictionary = {}) -> void:
	write(Level.ERROR, module, message, context)


func write(level: Level, module: String, message: String, context: Dictionary = {}) -> void:
	if level < min_level or level >= Level.OFF:
		return
	var entry: Dictionary = {
		"timestamp": Time.get_datetime_string_from_system(),
		"ticks_msec": Time.get_ticks_msec(),
		"level": LEVEL_NAMES[level],
		"module": module,
		"message": message,
		"context": context.duplicate(true),
	}
	_store(entry)
	var line: String = format_entry(entry)
	if level >= Level.WARN:
		printerr(line)
	else:
		print(line)
	if _file != null:
		_file.store_line(line)
		if level >= Level.WARN:
			_file.flush()
	entry_logged.emit(entry)


## Last entries, oldest first.
func get_recent_logs(count: int = 50) -> Array[Dictionary]:
	var ordered: Array[Dictionary] = _entries.slice(_next_index) + _entries.slice(0, _next_index)
	return ordered.slice(maxi(0, ordered.size() - maxi(0, count)))


func clear_recent_logs() -> void:
	_entries.clear()
	_next_index = 0


## Accepts "debug", "info", "warn", "error" or "off". Returns false otherwise.
func set_min_level_by_name(level_name: String) -> bool:
	var index: int = LEVEL_NAMES.find(level_name.strip_edges().to_lower())
	if index < 0:
		return false
	min_level = index as Level
	return true


func configure_from_args(args: PackedStringArray) -> void:
	for index: int in args.size():
		var option: String = args[index].get_slice("=", 0)
		if option != "--log-level" and option != "--app-log-file":
			continue
		var value: String = ""
		if args[index].contains("="):
			value = args[index].substr(option.length() + 1)
		elif index + 1 < args.size():
			value = args[index + 1]
		if option == "--app-log-file":
			enable_file_output(value)
		elif not set_min_level_by_name(value):
			warn("logger", "Unknown log level, keeping the current one", {"value": value})


## Appends to the file when it exists. Accepts user:// and absolute paths.
func enable_file_output(path: String) -> bool:
	disable_file_output()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path).get_base_dir())
	var exists: bool = FileAccess.file_exists(path)
	_file = FileAccess.open(path, FileAccess.READ_WRITE if exists else FileAccess.WRITE)
	if _file == null:
		error("logger", "Cannot open the log file", {"path": path, "error": error_string(FileAccess.get_open_error())})
		return false
	_file.seek_end()
	return true


func disable_file_output() -> void:
	if _file != null:
		_file.close()
		_file = null


func format_entry(entry: Dictionary) -> String:
	var level_name: String = entry["level"]
	var line: String = "%s [%s] [%s] %s" % [entry["timestamp"], level_name.to_upper(), entry["module"], entry["message"]]
	var context: Dictionary = entry["context"]
	if not context.is_empty():
		line += " " + JSON.stringify(context)
	return line


func _store(entry: Dictionary) -> void:
	if _entries.size() < RING_CAPACITY:
		_entries.append(entry)
		return
	_entries[_next_index] = entry
	_next_index = (_next_index + 1) % RING_CAPACITY
