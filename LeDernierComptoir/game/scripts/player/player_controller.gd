class_name PlayerController
extends CharacterBody3D

signal transform_sampled(pos: Vector3, yaw: float, pitch: float, flags: int)

@export var walk_speed: float = 3.2
@export var sprint_speed: float = 5.5
@export var crouch_speed: float = 1.65
@export var sensitivity: float = 0.002
@export var head_bob: bool = true
@export var peer_id: int = GameConstants.SERVER_PEER_ID

@onready var camera: Camera3D = $Camera3D
@onready var interaction: InteractionController = $Camera3D/InteractionController
@onready var hand: HeldItemView = $Camera3D/HandSocket
@onready var _collider: CollisionShape3D = $CollisionShape3D

var _ui: Dictionary[String, bool] = {}
var _step_distance: float = 0.0
var _eye_height: float = 1.64
var _elapsed: float = 0.0
var _since_sent: float = 1.0
var _last_sample: Array = []
var _sync: Node
var _network: Node
var _avatars: Dictionary[int, RemotePlayerAvatar] = {}


func _ready() -> void:
	_network = get_node_or_null("/root/NetworkManager")
	if _network != null:
		_sync = _network.get_node_or_null("TransformSync")
		if _sync != null and _sync.has_signal("local_position_corrected"):
			_sync.connect("local_position_corrected", _correct_position)
		if _network.has_method("get_local_peer_id"):
			peer_id = _network.call("get_local_peer_id")
	EventBus.ui_panel_visibility_changed.connect(_panel_changed)
	EventBus.checkout_started.connect(_checkout_started)
	EventBus.modal_requested.connect(_modal_requested)
	EventBus.modal_closed.connect(_modal_closed)
	EventBus.held_item_changed.connect(_on_held_item)
	EventBus.snapshot_applied.connect(_restore)
	EventBus.player_spawned.connect(_on_spawn)
	EventBus.player_despawned.connect(_on_despawn)
	_capture()
	_restore(0)


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _correct_position(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_last_sample.clear()


func _on_spawn(id: int) -> void:
	var players: PlayerSystem = _players()
	if players == null:
		return
	var record: Dictionary = players.get_player(id)
	if record.is_empty():
		return
	if id == peer_id:
		_correct_position(record.position)
		rotation.y = record.yaw
		camera.rotation.x = record.pitch
		_on_held_item(peer_id, record.held_item)
	else:
		if not _avatars.has(id):
			var avatar: RemotePlayerAvatar = RemotePlayerAvatar.new()
			avatar.top_level = true
			add_child(avatar)
			_avatars[id] = avatar
		_avatars[id].setup(id, record.name, record.held_item)
		_avatars[id].push_transform(record.position, record.yaw, record.pitch)


func _on_despawn(id: int) -> void:
	if _avatars.has(id):
		_avatars[id].queue_free()
		_avatars.erase(id)


func _players() -> PlayerSystem:
	var simulation: SimulationRoot = get_node_or_null("../Simulation") as SimulationRoot
	var router: Node = get_node_or_null("/root/CommandRouter")
	if simulation == null and router != null and router.has_method("get_simulation"):
		simulation = router.call("get_simulation")
	return simulation.get_system("players") as PlayerSystem if simulation != null else null


func _restore(_revision: int) -> void:
	var players: PlayerSystem = _players()
	if players == null:
		return
	if _network != null and _network.has_method("get_local_peer_id"):
		peer_id = _network.call("get_local_peer_id")
	for id: int in _avatars.keys():
		_on_despawn(id)
	for id: int in players.get_active_peer_ids():
		_on_spawn(id)


func _on_held_item(id: int, item: Dictionary) -> void:
	if peer_id == id:
		hand.set_item(item)
		interaction.held_item = item.duplicate(true)


func _checkout_started(_customer_id: String, id: int) -> void:
	if peer_id == id and not _ui.has("panel/" + GameConstants.PANEL_CHECKOUT):
		EventBus.ui_panel_toggle_requested.emit(GameConstants.PANEL_CHECKOUT)


func _panel_changed(id: String, opened: bool) -> void:
	_set_ui("panel/" + id, opened)


func _modal_requested(modal: Dictionary) -> void:
	_set_ui("modal/" + str(modal.get("modal_id", "")), true)


func _modal_closed(id: String, _choice: String) -> void:
	_set_ui("modal/" + id, false)


func _set_ui(id: String, opened: bool) -> void:
	if opened:
		_ui[id] = true
	else:
		_ui.erase(id)
	_capture()


func _capture() -> void:
	interaction.set_active(_ui.is_empty())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _ui.is_empty() else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if _ui.is_empty() and event is InputEventMouseMotion:
		var motion: Vector2 = event.screen_relative * sensitivity
		rotate_y(-motion.x)
		camera.rotation.x = clampf(camera.rotation.x - motion.y, -1.5, 1.5)


func _physics_process(delta: float) -> void:
	var axis: Vector2 = Vector2.ZERO
	if _ui.is_empty():
		axis = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var crouching: bool = _crouch(_ui.is_empty() and Input.is_action_pressed("crouch"))
	var sprinting: bool = not crouching and axis != Vector2.ZERO and Input.is_action_pressed("sprint")
	var speed: float = crouch_speed if crouching else (sprint_speed if sprinting else walk_speed)
	var desired: Vector3 = basis * Vector3(axis.x, 0.0, axis.y) * speed
	velocity.x = move_toward(velocity.x, desired.x, delta * 24.0)
	velocity.z = move_toward(velocity.z, desired.z, delta * 24.0)
	if not is_on_floor():
		velocity += get_gravity() * delta
	move_and_slide()
	_step(delta, crouching)
	_sync_transform(delta, int(crouching) | (int(sprinting) << 1) | (int(is_on_floor()) << 2))


func _crouch(requested: bool) -> bool:
	var shape: CapsuleShape3D = _collider.shape as CapsuleShape3D
	var crouched: bool = shape.height < 1.7
	if requested == crouched:
		return crouched
	if not requested and test_move(global_transform, Vector3.UP * 0.6):
		return true
	shape.height = 1.2 if requested else 1.8
	_collider.position.y = shape.height * 0.5
	return requested


func _step(delta: float, crouching: bool) -> void:
	var travel: Vector3 = get_position_delta()
	var distance: float = Vector2(travel.x, travel.z).length() if is_on_floor() else 0.0
	_step_distance += distance
	if _step_distance >= 1.5:
		_step_distance -= 1.5
		EventBus.sound_requested.emit("footstep", global_position)
	var bob: float = 0.0
	if head_bob and distance > 0.001:
		bob = sin(_step_distance * TAU / 1.5) * 0.018
	_eye_height = move_toward(_eye_height, 1.06 if crouching else 1.64, delta * 4.0)
	camera.position.y = lerpf(camera.position.y, _eye_height + bob, 1.0 - exp(-22.0 * delta))


func _sync_transform(delta: float, flags: int) -> void:
	_elapsed += delta
	_since_sent += delta
	var interval: float = 1.0 / GameConstants.PLAYER_SYNC_HZ
	if _elapsed < interval:
		return
	_elapsed = fmod(_elapsed, interval)
	var sample: Array = [global_position, rotation.y, camera.rotation.x, velocity, flags]
	if sample == _last_sample and _since_sent < 1.0:
		return
	_since_sent = 0.0
	_last_sample = sample
	transform_sampled.emit(global_position, rotation.y, camera.rotation.x, flags)
	if _sync != null and _sync.has_method("submit_local_transform"):
		_sync.callv("submit_local_transform", sample)
	elif _network != null and _network.has_method("submit_local_transform"):
		_network.callv("submit_local_transform", sample)
