class_name MainController
extends Node
## Point d'entrée principal : branche serveur dédié headless ou session client/solo/hôte.

const BAR_WORLD_SCENE: String = "res://scenes/world/BarWorld.tscn"
const PLAYER_SCENE: String = "res://scenes/player/Player.tscn"
const MAIN_MENU_SCENE: String = "res://scenes/ui/MainMenuUI.tscn"
const SAVE_LOAD_SCENE: String = "res://scenes/ui/SaveLoadUI.tscn"
const LOBBY_SCENE: String = "res://scenes/ui/LobbyUI.tscn"
const SETTINGS_SCENE: String = "res://scenes/ui/SettingsUI.tscn"
const HUD_SCENE: String = "res://scenes/ui/HUDController.tscn"
const TUTORIAL_SCENE: String = "res://scenes/ui/TutorialOverlayUI.tscn"

@onready var _world_container: Node3D = $WorldContainer
@onready var _ui_layer: CanvasLayer = $UILayer

var _world: BarWorld = null
var _sim_root: SimulationRoot = null
var _binder: WorldSessionBinder = null
var _build_controller: BuildModeController = null
var _player: PlayerController = null

var _main_menu: Control = null
var _save_load_ui: Control = null
var _lobby_ui: Control = null
var _settings_ui: Control = null
var _hud: Control = null
var _tutorial: Control = null

var _is_dedicated_server: bool = false
var _in_game: bool = false
var _awaiting_client_snapshot: bool = false


func _ready() -> void:
	if ServerBootstrap.is_server_requested():
		_start_dedicated_server()
		return
	UIUtils.load_controls()
	_setup_frontend_ui()
	_connect_network_signals()


func _exit_tree() -> void:
	_disconnect_network_signals()


# --- Dedicated Server Branch (zero UI, zero FPS player) -----------------------

func _start_dedicated_server() -> void:
	_is_dedicated_server = true
	if _ui_layer != null:
		_ui_layer.queue_free()
		_ui_layer = null
	var world_packed: PackedScene = load(BAR_WORLD_SCENE) as PackedScene
	_world = world_packed.instantiate() as BarWorld
	_world_container.add_child(_world)
	_sim_root = _ensure_simulation_root(_world)
	_sim_root.attach_all_systems()
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net != null and net.get_node_or_null("TransformSync") == null:
		var ts := TransformSync.new()
		ts.name = "TransformSync"
		net.add_child(ts)
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null and router.call("get_simulation") != _sim_root:
		router.call("bind_simulation", _sim_root)
	ServerBootstrap.new().run(get_tree())


# --- Frontend UI Setup (Client / Solo / Host) ---------------------------------

func _setup_frontend_ui() -> void:
	var theme: Theme = UITheme.get_theme()
	_main_menu = _spawn_ui_scene(MAIN_MENU_SCENE, theme)
	_save_load_ui = _spawn_ui_scene(SAVE_LOAD_SCENE, theme)
	_lobby_ui = _spawn_ui_scene(LOBBY_SCENE, theme)
	_settings_ui = _spawn_ui_scene(SETTINGS_SCENE, theme)

	_save_load_ui.hide()
	_lobby_ui.hide()
	_settings_ui.hide()

	_main_menu.connect("new_game_requested", start_new_solo_game)
	_main_menu.connect("load_game_requested", func() -> void: open_save_load(false))
	_main_menu.connect("host_game_requested", func() -> void: open_lobby("host"))
	_main_menu.connect("join_game_requested", func() -> void: open_lobby("join"))
	_main_menu.connect("settings_requested", open_settings)
	_main_menu.connect("quit_requested", _quit_game)

	_save_load_ui.connect("load_slot_requested", _on_load_slot_requested)
	_save_load_ui.connect("closed", _on_overlay_closed)

	_lobby_ui.connect("start_hosted_game_requested", start_hosted_game)
	_lobby_ui.connect("closed", _on_overlay_closed)

	_settings_ui.connect("closed", _on_overlay_closed)
	_settings_ui.connect("mouse_sensitivity_changed", _on_mouse_sensitivity_changed)

	_main_menu.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _spawn_ui_scene(path: String, theme: Theme) -> Control:
	var packed: PackedScene = load(path) as PackedScene
	var ctrl: Control = packed.instantiate() as Control
	ctrl.theme = theme
	_ui_layer.add_child(ctrl)
	return ctrl


func _connect_network_signals() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.session_started.connect(_on_session_started)
	bus.session_ended.connect(_on_session_ended)
	bus.snapshot_applied.connect(_on_client_snapshot_applied)


func _disconnect_network_signals() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if bus.session_started.is_connected(_on_session_started):
		bus.session_started.disconnect(_on_session_started)
	if bus.session_ended.is_connected(_on_session_ended):
		bus.session_ended.disconnect(_on_session_ended)
	if bus.snapshot_applied.is_connected(_on_client_snapshot_applied):
		bus.snapshot_applied.disconnect(_on_client_snapshot_applied)


# --- Public Session Flows -----------------------------------------------------

func start_new_solo_game() -> void:
	teardown_session(false)
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net != null:
		net.call("start_solo")
	_instantiate_world_and_systems()
	_sim_root.start_new_game()
	_apply_saved_day_duration()
	if _binder != null:
		_binder.sync_from_simulation()
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null:
		router.call("register_players")
	_finish_entering_game(true)


func load_saved_game(slot: String) -> bool:
	var was_host: bool = false
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net != null and str(net.call("get_mode")) == "host":
		was_host = true
	if not was_host:
		teardown_session(false)
		if net != null:
			net.call("start_solo")
		_instantiate_world_and_systems()
		_sim_root.start_new_game()
	elif _sim_root == null:
		_instantiate_world_and_systems()
		_sim_root.start_new_game()

	var saver: Node = get_node_or_null("/root/SaveManager")
	if saver == null:
		return false
	var result: Dictionary = saver.call("load_world", slot, _sim_root)
	if not result.get("ok", false):
		var bus: Node = get_node_or_null("/root/EventBus")
		if bus != null:
			bus.toast_requested.emit("RESULT_" + str(result.get("code", GameConstants.ERR_IO)), {}, GameConstants.SEVERITY_ERROR)
		if not was_host:
			teardown_session(true)
		return false
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null:
		router.call("register_players")
	if _binder != null:
		_binder.sync_from_simulation()
	if not _in_game:
		_finish_entering_game(false)
	return true


func start_hosted_game(slot: String = "") -> void:
	if _world != null:
		teardown_world_only()
	_instantiate_world_and_systems()
	_sim_root.start_new_game()
	_apply_saved_day_duration()
	if not slot.is_empty():
		var saver: Node = get_node_or_null("/root/SaveManager")
		if saver != null:
			saver.call("load_world", slot, _sim_root)
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null:
		router.call("register_players")
	if _binder != null:
		_binder.sync_from_simulation()
	_finish_entering_game(slot.is_empty())


func leave_to_main_menu() -> void:
	teardown_session(true)
	if _main_menu != null:
		_main_menu.show()
	if _save_load_ui != null:
		_save_load_ui.hide()
	if _lobby_ui != null:
		_lobby_ui.hide()
	if _settings_ui != null:
		_settings_ui.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func teardown_session(leave_network: bool = true) -> void:
	_awaiting_client_snapshot = false
	_in_game = false
	if _tutorial != null and is_instance_valid(_tutorial):
		_tutorial.queue_free()
		_tutorial = null
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
		_hud = null
	teardown_world_only()
	if leave_network:
		var net: Node = get_node_or_null("/root/NetworkManager")
		if net != null and str(net.call("get_mode")) != "":
			net.call("leave_session", "user")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func teardown_world_only() -> void:
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null:
		router.call("unbind_simulation")
	if _player != null and is_instance_valid(_player):
		_player.queue_free()
		_player = null
	if _build_controller != null and is_instance_valid(_build_controller):
		_build_controller.queue_free()
		_build_controller = null
	if _binder != null and is_instance_valid(_binder):
		_binder.queue_free()
		_binder = null
	if _world != null and is_instance_valid(_world):
		_world_container.remove_child(_world)
		_world.queue_free()
		_world = null
	_sim_root = null


# --- World & Game Setup Helpers -----------------------------------------------

func _instantiate_world_and_systems() -> void:
	var world_packed: PackedScene = load(BAR_WORLD_SCENE) as PackedScene
	_world = world_packed.instantiate() as BarWorld
	_world_container.add_child(_world)

	_sim_root = _ensure_simulation_root(_world)
	_sim_root.attach_all_systems()

	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null and router.call("get_simulation") != _sim_root:
		router.call("bind_simulation", _sim_root)

	_build_controller = BuildModeController.new()
	_build_controller.name = "BuildModeController"
	_world.add_child(_build_controller)

	_binder = WorldSessionBinder.new()
	_binder.name = "WorldSessionBinder"
	_world.add_child(_binder)
	_binder.bind(_world, _sim_root)


func _ensure_simulation_root(world: BarWorld) -> SimulationRoot:
	var sim: SimulationRoot = world.get_node_or_null("Simulation") as SimulationRoot
	if sim == null:
		sim = SimulationRoot.new()
		sim.name = "Simulation"
		world.add_child(sim)
	return sim


func _finish_entering_game(show_tutorial_if_day1: bool) -> void:
	_spawn_local_player()
	if _main_menu != null:
		_main_menu.hide()
	if _save_load_ui != null:
		_save_load_ui.hide()
	if _lobby_ui != null:
		_lobby_ui.hide()
	if _settings_ui != null:
		_settings_ui.hide()

	var theme: Theme = UITheme.get_theme()
	_hud = _spawn_ui_scene(HUD_SCENE, theme)
	_hud.connect("save_requested", func() -> void: open_save_load(true))
	_hud.connect("load_requested", func() -> void: open_save_load(false))
	_hud.connect("settings_requested", open_settings)
	_hud.connect("main_menu_requested", leave_to_main_menu)
	_hud.connect("quit_requested", _quit_game)

	var day_cycle: DayCycleSystem = _sim_root.get_system("day_cycle") as DayCycleSystem if _sim_root != null else null
	var is_day1: bool = day_cycle == null or day_cycle.get_day() == 1
	if show_tutorial_if_day1 and is_day1 and not UIUtils.is_tutorial_dismissed():
		_tutorial = _spawn_ui_scene(TUTORIAL_SCENE, theme)
		_tutorial.connect("closed", func() -> void:
			if _tutorial != null and is_instance_valid(_tutorial):
				_tutorial.queue_free()
				_tutorial = null
		)
	_in_game = true


func _spawn_local_player() -> void:
	if _world == null:
		return
	var players_node: Node3D = _world.get_node_or_null("Players") as Node3D
	if players_node == null:
		return
	var packed: PackedScene = load(PLAYER_SCENE) as PackedScene
	_player = packed.instantiate() as PlayerController
	_player.name = "LocalPlayer"
	_player.sensitivity = UIUtils.get_saved_mouse_sensitivity()
	_player.position = _world.get_player_spawn(0)
	players_node.add_child(_player)


func _apply_saved_day_duration() -> void:
	var sec: float = UIUtils.get_saved_day_duration()
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null and _sim_root != null and _sim_root.is_authority():
		router.call("execute", GameConstants.SERVER_PEER_ID, CommandTypes.CMD_SET_DAY_DURATION, {"seconds": sec})


# --- Network Client Join Handling ---------------------------------------------

func _on_session_started(mode: String) -> void:
	if _is_dedicated_server or mode != "client":
		return
	# Client distant : préparer BarWorld + 14 systèmes et attendre LateJoinSnapshot.
	if _world == null:
		_instantiate_world_and_systems()
	_awaiting_client_snapshot = true


func _on_client_snapshot_applied(_revision: int) -> void:
	if _is_dedicated_server or not _awaiting_client_snapshot:
		return
	_awaiting_client_snapshot = false
	if _binder != null:
		_binder.sync_from_simulation()
	if not _in_game:
		_finish_entering_game(false)


func _on_session_ended(_reason: String) -> void:
	if _is_dedicated_server:
		return
	if _in_game or _awaiting_client_snapshot:
		leave_to_main_menu()


# --- Overlay Navigation -------------------------------------------------------

func open_save_load(allow_save: bool) -> void:
	if _save_load_ui == null:
		return
	if not _in_game and _main_menu != null:
		_main_menu.hide()
	_save_load_ui.call("open_panel", allow_save)
	_ui_layer.move_child(_save_load_ui, _ui_layer.get_child_count() - 1)


func open_lobby(mode: String) -> void:
	if _lobby_ui == null:
		return
	if not _in_game and _main_menu != null:
		_main_menu.hide()
	_lobby_ui.call("open_lobby", mode)
	_ui_layer.move_child(_lobby_ui, _ui_layer.get_child_count() - 1)


func open_settings() -> void:
	if _settings_ui == null:
		return
	if not _in_game and _main_menu != null:
		_main_menu.hide()
	_settings_ui.call("open_settings", _in_game)
	_ui_layer.move_child(_settings_ui, _ui_layer.get_child_count() - 1)


func _on_load_slot_requested(slot: String) -> void:
	if _save_load_ui != null:
		_save_load_ui.hide()
	load_saved_game(slot)


func _on_overlay_closed() -> void:
	if not _in_game and _main_menu != null:
		_main_menu.show()


func _on_mouse_sensitivity_changed(value: float) -> void:
	if _player != null and is_instance_valid(_player):
		_player.sensitivity = value


func _quit_game() -> void:
	teardown_session(true)
	get_tree().quit(0)


# --- Accessors ----------------------------------------------------------------

func is_in_game() -> bool:
	return _in_game


func get_world() -> BarWorld:
	return _world


func get_simulation() -> SimulationRoot:
	return _sim_root


func get_hud() -> Control:
	return _hud


func get_player() -> PlayerController:
	return _player
