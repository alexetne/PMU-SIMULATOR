class_name RemotePlayerAvatar
extends Node3D
## Tampon de 100 ms pour les paquets irréguliers. Pas d'extrapolation.

const DELAY_MS: int = 100
@export var peer_id: int = 0
var _sync: Node
var _samples: Array[Dictionary] = []
var _nameplate: Label3D = Label3D.new()
var _hand: HeldItemView = HeldItemView.new()
var _head: MeshInstance3D = MeshInstance3D.new()


func _init() -> void:
	var torso: MeshInstance3D = MeshInstance3D.new()
	var capsule: CapsuleMesh = CapsuleMesh.new()
	capsule.height = 1.45
	capsule.radius = 0.27
	var apron: StandardMaterial3D = StandardMaterial3D.new()
	apron.albedo_color = Color("#28665e")
	capsule.material = apron
	torso.mesh = capsule
	torso.position.y = 0.755
	add_child(torso)
	var head: SphereMesh = SphereMesh.new()
	head.radius = 0.18
	head.height = 0.38
	_head.mesh = head
	_head.position.y = 1.59
	add_child(_head)
	_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nameplate.position.y = 1.98
	_nameplate.pixel_size = 0.003
	add_child(_nameplate)
	_hand.position = Vector3(0.32, 1.12, -0.32)
	add_child(_hand)


func _ready() -> void:
	_sync = get_node_or_null("/root/NetworkManager/TransformSync")
	EventBus.held_item_changed.connect(_on_held_item)


func setup(id: int, player_name: String, item: Dictionary = {}) -> void:
	peer_id = id
	_nameplate.text = player_name
	_hand.set_item(item)


func _on_held_item(id: int, item: Dictionary) -> void:
	if id == peer_id:
		_hand.set_item(item)


func push_transform(pos: Vector3, yaw: float, pitch: float) -> void:
	if _samples.is_empty() or pos.distance_squared_to(_samples.back().pos) > 9.0:
		_samples.clear()
		global_position = pos
		rotation.y = yaw
		_head.rotation.x = pitch
	_samples.append({"time": Time.get_ticks_msec(), "pos": pos, "yaw": yaw, "pitch": pitch})
	if _samples.size() > 8:
		_samples.pop_front()


func _process(_delta: float) -> void:
	# TransformSync fournit déjà une interpolation à 100 ms.
	if _sync != null and _sync.has_method("get_interpolated_player"):
		var state: Dictionary = _sync.call("get_interpolated_player", peer_id)
		if not state.is_empty():
			global_position = state.position
			rotation.y = state.yaw
			_head.rotation.x = state.pitch
			scale.y = 0.67 if int(state.flags) & 1 else 1.0
			return
	var now: int = Time.get_ticks_msec() - DELAY_MS
	while _samples.size() > 2 and _samples[1].time <= now:
		_samples.pop_front()
	if _samples.size() < 2:
		return
	var a: Dictionary = _samples[0]
	var b: Dictionary = _samples[1]
	var t: float = clampf(float(now - a.time) / maxi(1, b.time - a.time), 0.0, 1.0)
	global_position = a.pos.lerp(b.pos, t)
	rotation.y = lerp_angle(a.yaw, b.yaw, t)
	_head.rotation.x = lerpf(a.pitch, b.pitch, t)
