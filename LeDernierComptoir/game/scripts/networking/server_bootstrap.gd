class_name ServerBootstrap
extends RefCounted
## Dedicated server: options, world loading, automatic saves, clean shutdown
## (NETWORKING.md §7).
##
## The startup scene instantiates the world, so that its SimulationRoot is
## bound, then calls ServerBootstrap.new().run(get_tree()) instead of showing
## the menu when is_server_requested() is true.
##
## Godot cannot run code on SIGTERM: automatic saves are the real protection.

const DEFAULT_SLOT: String = "server"
const DEFAULT_SAVE_DIR: String = "user://saves"
const DEFAULT_AUTOSAVE_SEC: float = 60.0
const LOG_LEVELS: Array[String] = ["debug", "info", "warn", "error", "off"]
## Option -> key of the parse_args() result. run_dedicated_server.sh uses the
## "-sec" names.
const VALUE_OPTIONS: Dictionary[String, String] = {
	"--port": "port",
	"--max-players": "max_players",
	"--save-dir": "save_dir",
	"--log-level": "log_level",
	"--day-duration": "day_duration_sec",
	"--day-duration-sec": "day_duration_sec",
	"--autosave-interval": "autosave_interval_sec",
	"--autosave-interval-sec": "autosave_interval_sec",
	"--slot": "slot",
}
## Read by other scripts; listed so that they are not reported as unknown.
const FOREIGN_OPTIONS: Array[String] = ["--app-log-file", "--identity-file"]


## Receives the window and timer events a RefCounted cannot, and keeps the
## bootstrap alive for as long as the server runs.
class Runner:
	extends Node

	var bootstrap: ServerBootstrap = null

	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_CLOSE_REQUEST and bootstrap != null:
			bootstrap.shutdown()


var _tree: SceneTree = null
var _runner: Runner = null
var _slot: String = DEFAULT_SLOT
var _saved_revision: int = GameConstants.NO_REVISION


## Accepts "--flag=value" and "--flag value". Pure function.
##
## Keys: server (bool), port, max_players (int), save_dir, log_level, slot
## (String), day_duration_sec (float, 0.0 = value of the data files),
## autosave_interval_sec (float), errors and unknown (Array[String]). A faulty
## option keeps its default here and adds an entry to errors: start() refuses it.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var errors: Array[String] = []
	var unknown: Array[String] = []
	var options: Dictionary = {
		"server": false,
		"port": GameConstants.DEFAULT_PORT,
		"max_players": GameConstants.MAX_PLAYERS,
		"save_dir": DEFAULT_SAVE_DIR,
		"log_level": "info",
		"day_duration_sec": 0.0,
		"autosave_interval_sec": DEFAULT_AUTOSAVE_SEC,
		"slot": DEFAULT_SLOT,
		"errors": errors,
		"unknown": unknown,
	}
	var index: int = 0
	while index < args.size():
		var argument: String = args[index]
		index += 1
		if argument == "--server":
			options["server"] = true
			continue
		var option: String = argument.get_slice("=", 0)
		var is_foreign: bool = option in FOREIGN_OPTIONS
		if not VALUE_OPTIONS.has(option) and not is_foreign:
			unknown.append(argument)
			continue
		var value: String = ""
		if argument.contains("="):
			value = argument.substr(option.length() + 1)
		elif index < args.size() and not args[index].begins_with("--"):
			value = args[index]
			index += 1
		if is_foreign:
			continue
		var key: String = VALUE_OPTIONS[option]
		var parsed: Variant = _parse_value(key, value.strip_edges())
		if parsed == null:
			errors.append("%s: invalid value '%s'" % [option, value])
		else:
			options[key] = parsed
	return options


static func is_server_requested(args: PackedStringArray = OS.get_cmdline_user_args()) -> bool:
	return "--server" in args


## Starts from the command line, or stops the process with exit code 1.
func run(tree: SceneTree) -> bool:
	var result: Dictionary = start(tree, parse_args(OS.get_cmdline_user_args()))
	if not result["ok"]:
		_log(tree, "error", "Server startup failed", {"code": result["code"], "detail": result["data"]})
		tree.quit(1)
	return result["ok"]


## Loads or creates the world, then opens the port. Nothing is replaced
## silently: any wrong option or unreadable save is a refusal.
func start(tree: SceneTree, options: Dictionary) -> Dictionary:
	_tree = tree
	if not options["errors"].is_empty():
		return _fail(GameConstants.ERR_INVALID_PAYLOAD, {"errors": options["errors"]})
	if not options["unknown"].is_empty():
		_log(tree, "warn", "Unknown options ignored", {"options": options["unknown"]})
	var network: Node = tree.root.get_node_or_null("NetworkManager")
	var router: Node = tree.root.get_node_or_null("CommandRouter")
	if network == null or router == null:
		return _fail(GameConstants.ERR_INTERNAL, {"reason": "missing networking autoloads"})
	var simulation: SimulationRoot = router.call("get_simulation")
	if simulation == null:
		return _fail(GameConstants.ERR_INTERNAL, {"reason": "no simulation bound"})
	var logger: Node = tree.root.get_node_or_null("AppLogger")
	if logger != null:
		logger.call("set_min_level_by_name", options["log_level"])

	_slot = options["slot"]
	router.set("default_save_slot", _slot)
	simulation.start_new_game()
	var loaded: Dictionary = _load_world(options["save_dir"])
	if not loaded["ok"]:
		return loaded
	if options["day_duration_sec"] > 0.0:
		var changed: Dictionary = router.call(
			"execute", GameConstants.SERVER_PEER_ID, CommandTypes.CMD_SET_DAY_DURATION,
			{"seconds": options["day_duration_sec"]}
		)
		if changed["code"] == GameConstants.ERR_INVALID_PAYLOAD:
			return _fail(changed["code"], {"option": "--day-duration-sec"})
		if not changed["ok"]:
			_log(tree, "warn", "Day duration not applied", {"code": changed["code"]})
	var started: Dictionary = network.call("start_dedicated_server", options["port"], options["max_players"])
	if not started["ok"]:
		return started
	_saved_revision = GameConstants.NO_REVISION
	_attach_runner(options["autosave_interval_sec"])
	return started


## Saves through the same pipeline as a player. Skips an unchanged world.
func save_now() -> bool:
	var router: Node = _tree.root.get_node("CommandRouter")
	var revision: int = router.call("get_revision")
	if revision == _saved_revision:
		return true
	var result: Dictionary = router.call(
		"execute", GameConstants.SERVER_PEER_ID, CommandTypes.CMD_SAVE_GAME, {"slot": _slot}
	)
	if result["ok"]:
		_saved_revision = revision
	else:
		_log(_tree, "error", "Automatic save failed", {"slot": _slot, "code": result["code"]})
	return result["ok"]


## Saves, tells the players, closes the port, then leaves the process.
func shutdown(quit_process: bool = true) -> void:
	if _runner == null:
		return
	_log(_tree, "info", "Server shutting down")
	var is_saved: bool = save_now()
	var bus: Node = _tree.root.get_node_or_null("EventBus")
	if bus != null:
		bus.disconnect("peer_joined", _on_player_arrived)
		bus.disconnect("peer_reconnected", _on_player_arrived)
		bus.disconnect("peer_left", _on_player_left)
	_tree.root.get_node("NetworkManager").call("leave_session", "server_closed")
	_tree.auto_accept_quit = true
	var runner: Runner = _runner
	_runner = null
	runner.bootstrap = null
	runner.queue_free()
	if quit_process:
		_tree.quit(0 if is_saved else 1)


func _load_world(save_dir: String) -> Dictionary:
	var saver: Node = _tree.root.get_node_or_null("SaveManager")
	if saver == null:
		_log(_tree, "warn", "SaveManager is not available: nothing will be saved")
		return CommandTypes.make_result(true, GameConstants.OK)
	saver.call("set_save_dir", save_dir)
	# load_game() applies the state to the simulation in place.
	var result: Dictionary = saver.call("load_game", _slot)
	if result["ok"]:
		_log(_tree, "info", "World loaded", {"slot": _slot})
	elif result["code"] == GameConstants.ERR_NOT_FOUND:
		_log(_tree, "info", "New world created", {"slot": _slot})
	else:
		# Continuing would overwrite a file that may still be repaired.
		return _fail(result["code"], {"slot": _slot})
	return CommandTypes.make_result(true, GameConstants.OK)


func _attach_runner(autosave_interval_sec: float) -> void:
	_runner = Runner.new()
	_runner.name = "ServerRunner"
	_runner.bootstrap = self
	_runner.process_mode = Node.PROCESS_MODE_ALWAYS
	var timer: Timer = Timer.new()
	timer.name = "AutosaveTimer"
	timer.wait_time = autosave_interval_sec
	timer.autostart = true
	timer.timeout.connect(save_now)
	_runner.add_child(timer)
	# Deferred: run() is usually called from _ready(), while root is busy.
	_tree.root.add_child.call_deferred(_runner)
	_tree.auto_accept_quit = false
	var bus: Node = _tree.root.get_node_or_null("EventBus")
	if bus != null:
		bus.connect("peer_joined", _on_player_arrived)
		bus.connect("peer_reconnected", _on_player_arrived)
		bus.connect("peer_left", _on_player_left)
	_update_pause()


## Without players the world stands still: neither cash nor stock changes.
func _update_pause() -> void:
	var simulation: SimulationRoot = _tree.root.get_node("CommandRouter").call("get_simulation")
	if simulation != null:
		var players: Array = _tree.root.get_node("NetworkManager").call("get_players")
		simulation.set_physics_process(not players.is_empty())


func _on_player_arrived(_peer_id: int, _player_name: String) -> void:
	_update_pause()


func _on_player_left(_peer_id: int, _reason: String) -> void:
	_update_pause()
	if _tree.root.get_node("NetworkManager").call("get_players").is_empty():
		# Deferred so that PlayerSystem has put the held item down.
		save_now.call_deferred()


## Null when the value is not acceptable for this key.
static func _parse_value(key: String, value: String) -> Variant:
	match key:
		"port":
			return _parse_int(value, 1, 65535)
		"max_players":
			return _parse_int(value, 1, GameConstants.MAX_PLAYERS)
		"day_duration_sec", "autosave_interval_sec":
			if value.is_valid_float() and is_finite(value.to_float()) and value.to_float() > 0.0:
				return value.to_float()
		"log_level":
			if value.to_lower() in LOG_LEVELS:
				return value.to_lower()
		"slot":
			if _is_slot_valid(value):
				return value
		"save_dir":
			if not value.is_empty():
				return value
	return null


static func _parse_int(value: String, minimum: int, maximum: int) -> Variant:
	if not value.is_valid_int() or value.to_int() < minimum or value.to_int() > maximum:
		return null
	return value.to_int()


static func _is_slot_valid(slot: String) -> bool:
	if slot.is_empty() or slot.length() > 32:
		return false
	for character: String in slot:
		if not character in "abcdefghijklmnopqrstuvwxyz0123456789_-":
			return false
	return true


func _fail(code: String, data: Dictionary = {}) -> Dictionary:
	return CommandTypes.make_result(false, code, data)


func _log(tree: SceneTree, level: String, message: String, context: Dictionary = {}) -> void:
	var logger: Node = tree.root.get_node_or_null("AppLogger")
	if logger != null:
		logger.call(level, "networking", message, context)
