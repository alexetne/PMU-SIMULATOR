class_name TransformSync
extends Node
## Unreliable position streams, child "TransformSync" of NetworkManager
## (NETWORKING.md §5.2).
##
## Players: each client moves itself at once and reports 20 times per second;
## the server checks, then rebroadcasts. NPCs: server to clients, 10 per second.
## The 3D world reads get_interpolated_player() and get_interpolated_npc() in
## every mode, solo included.

## The server refused a move: the local controller must go back there.
signal local_position_corrected(position: Vector3)

const FLAG_CROUCH: int = 1
const FLAG_SPRINT: int = 2
const FLAG_GROUNDED: int = 4
const FLAGS_MASK: int = FLAG_CROUCH | FLAG_SPRINT | FLAG_GROUNDED

const INTERPOLATION_DELAY_MSEC: int = 100
const SNAP_DISTANCE: float = 3.0
## Running speed in m/s. The server tolerates SPEED_MARGIN times as much.
const MAX_PLAYER_SPEED: float = 5.5
const SPEED_MARGIN: float = 1.25
## Longest silence, in seconds, a client may catch up in a single move.
const MAX_CATCH_UP_SEC: float = 1.0
const MIN_HEIGHT: float = -0.5
const MAX_HEIGHT: float = GameConstants.WALL_HEIGHT
## Wall bands are thicker than the walls: allow leaning into the band.
const WALL_TOLERANCE: float = 0.15

const REMINDER_MSEC: int = 1000
const CORRECTION_INTERVAL_MSEC: int = 100
const NPC_STALE_MSEC: int = 3500
## Beyond about 1200 bytes a packet is fragmented, and more likely to be lost.
const MAX_BATCH_BYTES: int = 1000
const PLAYER_STRIDE: int = 9
const NPC_STRIDE: int = 5


## Short history of one moving body, to display it slightly in the past.
class Track:
	const MAX_SAMPLES: int = 12

	var samples: Array[Dictionary] = []

	func push(state: Dictionary) -> void:
		state["time"] = Time.get_ticks_msec()
		if not samples.is_empty():
			var last: Vector3 = samples.back()["position"]
			if last.distance_to(state["position"]) > SNAP_DISTANCE:
				samples.clear()
		samples.append(state)
		if samples.size() > MAX_SAMPLES:
			samples.pop_front()

	func sample_at(time_msec: int) -> Dictionary:
		if samples.is_empty():
			return {}
		for index: int in range(samples.size() - 1, 0, -1):
			var from: Dictionary = samples[index - 1]
			var to: Dictionary = samples[index]
			if from["time"] <= time_msec and time_msec < to["time"]:
				var weight: float = float(time_msec - from["time"]) / float(to["time"] - from["time"])
				var mixed: Dictionary = to.duplicate()
				mixed["position"] = from["position"].lerp(to["position"], weight)
				mixed["yaw"] = lerp_angle(from["yaw"], to["yaw"], weight)
				if to.has("pitch"):
					mixed["pitch"] = lerpf(from["pitch"], to["pitch"], weight)
				return mixed
		var edge: Dictionary = samples.back() if time_msec >= samples.back()["time"] else samples.front()
		return edge.duplicate()


# Server: last accepted state per peer. Client: last state received.
var _players: Dictionary[int, Dictionary] = {}
var _player_tracks: Dictionary[int, Track] = {}
var _players_changed: bool = false
var _players_sent_msec: int = 0
var _player_accumulator: float = 0.0

var _npcs: Dictionary[String, Dictionary] = {}
var _npc_tracks: Dictionary[String, Track] = {}
var _npc_dirty: Dictionary[String, bool] = {}
var _npcs_sent_msec: int = 0
var _npc_accumulator: float = 0.0

# Client: what the local controller last reported.
var _local_state: Dictionary = {}
var _local_changed: bool = false
var _local_sent_msec: int = 0
var _sequence: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_player_accumulator += delta
	if _player_accumulator >= 1.0 / GameConstants.PLAYER_SYNC_HZ:
		_player_accumulator = fmod(_player_accumulator, 1.0 / GameConstants.PLAYER_SYNC_HZ)
		if _is_server():
			_broadcast_players()
		elif _is_connected_client():
			_send_local_state()
	_npc_accumulator += delta
	if _npc_accumulator >= 1.0 / GameConstants.NPC_SYNC_HZ:
		_npc_accumulator = fmod(_npc_accumulator, 1.0 / GameConstants.NPC_SYNC_HZ)
		if _is_server():
			_broadcast_npcs()
		elif _is_connected_client():
			_drop_stale_npcs()


# --- Players ------------------------------------------------------------------

## Called by the local controller, every physics frame, in every mode.
func submit_local_transform(
	position: Vector3, yaw: float, pitch: float, velocity: Vector3 = Vector3.ZERO, flags: int = 0
) -> void:
	if not _is_motion_finite(position, yaw, pitch, velocity):
		return
	var state: Dictionary = _make_state(position, yaw, pitch, velocity, flags)
	if get_parent().call("is_authority"):
		_store_player(GameConstants.SERVER_PEER_ID, state)
		return
	_local_changed = _local_changed or not _is_same_state(_local_state, state)
	_local_state = state


## Server: moves a player somewhere else, bypassing the speed check.
func teleport_player(peer_id: int, position: Vector3, yaw: float = 0.0) -> void:
	_store_player(peer_id, _make_state(position, yaw, 0.0, Vector3.ZERO, FLAG_GROUNDED))
	_players[peer_id]["budget"] = 0.0
	if peer_id == GameConstants.SERVER_PEER_ID:
		local_position_corrected.emit(position)
	elif get_parent().call("is_peer_ready", peer_id):
		_rpc_player_correction.rpc_id(peer_id, position)


## Last known state: position, yaw, pitch, velocity, flags. {} when unknown.
func get_player_state(peer_id: int) -> Dictionary:
	if not _players.has(peer_id):
		return {}
	var state: Dictionary = _players[peer_id]
	return _make_state(state["position"], state["yaw"], state["pitch"], state["velocity"], state["flags"])


## Same keys as get_player_state(), smoothed for display.
func get_interpolated_player(peer_id: int) -> Dictionary:
	if not _player_tracks.has(peer_id):
		return {}
	return _player_tracks[peer_id].sample_at(Time.get_ticks_msec() - INTERPOLATION_DELAY_MSEC)


func remove_player(peer_id: int) -> void:
	_players.erase(peer_id)
	_player_tracks.erase(peer_id)


# --- NPCs ---------------------------------------------------------------------

## Server: called by the simulation whenever an NPC moves.
func set_npc_transform(npc_id: String, position: Vector3, yaw: float, speed: float = 0.0) -> void:
	if not position.is_finite() or not is_finite(yaw) or not is_finite(speed):
		return
	var state: Dictionary = {"position": position, "yaw": yaw, "speed": speed}
	if _npcs.has(npc_id):
		var known: Dictionary = _npcs[npc_id]
		if known["position"] == position and known["yaw"] == yaw and known["speed"] == speed:
			return
	_npcs[npc_id] = state
	_npc_dirty[npc_id] = true
	_push_npc(npc_id, state.duplicate())


func remove_npc(npc_id: String) -> void:
	_npcs.erase(npc_id)
	_npc_tracks.erase(npc_id)
	_npc_dirty.erase(npc_id)


## position, yaw, speed, smoothed for display. {} when unknown.
func get_interpolated_npc(npc_id: String) -> Dictionary:
	if not _npc_tracks.has(npc_id):
		return {}
	return _npc_tracks[npc_id].sample_at(Time.get_ticks_msec() - INTERPOLATION_DELAY_MSEC)


## npc_id -> [position, yaw, speed], for LateJoinSnapshot.
func get_npc_snapshot() -> Dictionary:
	var snapshot: Dictionary = {}
	for npc_id: String in _npcs:
		snapshot[npc_id] = [_npcs[npc_id]["position"], _npcs[npc_id]["yaw"], _npcs[npc_id]["speed"]]
	return snapshot


func apply_npc_snapshot(snapshot: Dictionary) -> void:
	_npcs.clear()
	_npc_tracks.clear()
	for npc_id: Variant in snapshot:
		var entry: Variant = snapshot[npc_id]
		if npc_id is String and entry is Array and entry.size() == 3 and entry[0] is Vector3:
			_receive_npc(npc_id, entry[0], float(entry[1]), float(entry[2]))


func reset_players() -> void:
	_players.clear()
	_player_tracks.clear()
	_local_state = {}
	_local_changed = false


func reset() -> void:
	reset_players()
	_npcs.clear()
	_npc_tracks.clear()
	_npc_dirty.clear()
	_sequence = 0


# --- Server side --------------------------------------------------------------

@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_player_input(
	sequence: int, position: Vector3, yaw: float, pitch: float, velocity: Vector3, flags: int
) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _is_server() or not get_parent().call("is_peer_ready", peer_id):
		return
	if not _is_motion_finite(position, yaw, pitch, velocity):
		get_parent().call("report_invalid_message", peer_id)
		return
	_seed_from_player_system(peer_id)
	var now: int = Time.get_ticks_msec()
	if _players.has(peer_id):
		var known: Dictionary = _players[peer_id]
		if sequence <= int(known.get("sequence", 0)):
			return
		# A travel budget rather than a per-packet speed: jitter delivers
		# packets in bursts, and lost ones make the next step longer.
		var limit: float = MAX_PLAYER_SPEED * SPEED_MARGIN
		var elapsed: float = (now - int(known["time"])) / 1000.0
		var budget: float = minf(float(known["budget"]) + elapsed * limit, MAX_CATCH_UP_SEC * limit)
		var last: Vector3 = known["position"]
		var distance: float = Vector2(position.x - last.x, position.z - last.z).length()
		known["sequence"] = sequence
		known["time"] = now
		known["budget"] = budget
		if distance > budget or not _is_position_allowed(position):
			_correct(peer_id, now)
			return
		known["budget"] = budget - distance
	elif not _is_position_allowed(position):
		return
	var state: Dictionary = _make_state(
		position, wrapf(yaw, -PI, PI), clampf(pitch, -PI / 2.0, PI / 2.0),
		velocity.limit_length(MAX_PLAYER_SPEED * SPEED_MARGIN), flags & FLAGS_MASK
	)
	_store_player(peer_id, state)
	_players[peer_id]["sequence"] = sequence


## Before the first message, the reference is where PlayerSystem spawned them.
func _seed_from_player_system(peer_id: int) -> void:
	if _players.has(peer_id):
		return
	var system: Node = _get_player_system()
	if system == null or not system.has_method("get_player") or system.call("get_player", peer_id).is_empty():
		return
	var spawn: Vector3 = system.call("get_position", peer_id)
	_store_player(peer_id, _make_state(spawn, 0.0, 0.0, Vector3.ZERO, FLAG_GROUNDED))
	_players[peer_id]["budget"] = 1.0


func _store_player(peer_id: int, state: Dictionary) -> void:
	var previous: Dictionary = _players.get(peer_id, {})
	if not _is_same_state(previous, state):
		_players_changed = true
	var stored: Dictionary = state.duplicate()
	stored["time"] = previous.get("time", Time.get_ticks_msec())
	stored["budget"] = previous.get("budget", 0.0)
	stored["sequence"] = previous.get("sequence", 0)
	stored["corrected_at"] = previous.get("corrected_at", 0)
	_players[peer_id] = stored
	_push_player(peer_id, state)
	var system: Node = _get_player_system()
	if system != null and system.has_method("set_player_transform"):
		system.call("set_player_transform", peer_id, state["position"], state["yaw"], state["pitch"])


func _correct(peer_id: int, now: int) -> void:
	var known: Dictionary = _players[peer_id]
	if now - int(known["corrected_at"]) < CORRECTION_INTERVAL_MSEC:
		return
	known["corrected_at"] = now
	_rpc_player_correction.rpc_id(peer_id, known["position"])


func _is_position_allowed(position: Vector3) -> bool:
	if position.y < MIN_HEIGHT or position.y > MAX_HEIGHT:
		return false
	if not GameConstants.WORLD_BOUNDS.has_point(Vector2(position.x, position.z)):
		return false
	for offset: Vector3 in [
		Vector3.ZERO, Vector3(WALL_TOLERANCE, 0, 0), Vector3(-WALL_TOLERANCE, 0, 0),
		Vector3(0, 0, WALL_TOLERANCE), Vector3(0, 0, -WALL_TOLERANCE),
	]:
		if not GameConstants.is_structural_cell(GameConstants.world_to_cell(position + offset)):
			return true
	return false


func _broadcast_players() -> void:
	var now: int = Time.get_ticks_msec()
	if _players.is_empty() or (not _players_changed and now - _players_sent_msec < REMINDER_MSEC):
		return
	_players_changed = false
	_players_sent_msec = now
	var ids: PackedInt32Array = PackedInt32Array()
	var data: PackedFloat32Array = PackedFloat32Array()
	for peer_id: int in _players:
		var state: Dictionary = _players[peer_id]
		var position: Vector3 = state["position"]
		var velocity: Vector3 = state["velocity"]
		ids.append(peer_id)
		data.append_array(PackedFloat32Array([
			position.x, position.y, position.z, state["yaw"], state["pitch"],
			velocity.x, velocity.y, velocity.z, state["flags"],
		]))
	for peer_id: int in get_parent().call("get_ready_remote_peers"):
		_rpc_player_states.rpc_id(peer_id, ids, data)


func _broadcast_npcs() -> void:
	var now: int = Time.get_ticks_msec()
	if now - _npcs_sent_msec >= REMINDER_MSEC:
		_npcs_sent_msec = now
		for npc_id: String in _npcs:
			_npc_dirty[npc_id] = true
	if _npc_dirty.is_empty():
		return
	var ids: PackedStringArray = PackedStringArray()
	var data: PackedFloat32Array = PackedFloat32Array()
	var size: int = 0
	for npc_id: String in _npc_dirty:
		var state: Dictionary = _npcs[npc_id]
		var position: Vector3 = state["position"]
		var entry_size: int = npc_id.to_utf8_buffer().size() + 8 + NPC_STRIDE * 4
		if size + entry_size > MAX_BATCH_BYTES and not ids.is_empty():
			_send_npc_batch(ids, data)
			ids.clear()
			data.clear()
			size = 0
		ids.append(npc_id)
		data.append_array(PackedFloat32Array([position.x, position.y, position.z, state["yaw"], state["speed"]]))
		size += entry_size
	_send_npc_batch(ids, data)
	_npc_dirty.clear()


func _send_npc_batch(ids: PackedStringArray, data: PackedFloat32Array) -> void:
	for peer_id: int in get_parent().call("get_ready_remote_peers"):
		_rpc_npc_states.rpc_id(peer_id, ids, data)


# --- Client side --------------------------------------------------------------

func _send_local_state() -> void:
	var now: int = Time.get_ticks_msec()
	if _local_state.is_empty() or (not _local_changed and now - _local_sent_msec < REMINDER_MSEC):
		return
	_local_changed = false
	_local_sent_msec = now
	_sequence += 1
	_rpc_player_input.rpc_id(
		GameConstants.SERVER_PEER_ID, _sequence, _local_state["position"], _local_state["yaw"],
		_local_state["pitch"], _local_state["velocity"], _local_state["flags"]
	)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_player_correction(position: Vector3) -> void:
	if not _local_state.is_empty():
		_local_state["position"] = position
	local_position_corrected.emit(position)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_player_states(ids: PackedInt32Array, data: PackedFloat32Array) -> void:
	if data.size() != ids.size() * PLAYER_STRIDE:
		return
	var seen: Dictionary[int, bool] = {}
	for index: int in ids.size():
		var at: int = index * PLAYER_STRIDE
		var state: Dictionary = _make_state(
			Vector3(data[at], data[at + 1], data[at + 2]), data[at + 3], data[at + 4],
			Vector3(data[at + 5], data[at + 6], data[at + 7]), int(data[at + 8])
		)
		seen[ids[index]] = true
		_players[ids[index]] = state
		_push_player(ids[index], state)
	for peer_id: int in _players.keys():
		if not seen.has(peer_id):
			remove_player(peer_id)


@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _rpc_npc_states(ids: PackedStringArray, data: PackedFloat32Array) -> void:
	if data.size() != ids.size() * NPC_STRIDE:
		return
	for index: int in ids.size():
		var at: int = index * NPC_STRIDE
		_receive_npc(ids[index], Vector3(data[at], data[at + 1], data[at + 2]), data[at + 3], data[at + 4])


func _receive_npc(npc_id: String, position: Vector3, yaw: float, speed: float) -> void:
	var state: Dictionary = {"position": position, "yaw": yaw, "speed": speed}
	_npcs[npc_id] = state
	_push_npc(npc_id, state)


## A departure is announced by a delta; this only cleans up after a lost one.
func _drop_stale_npcs() -> void:
	var limit: int = Time.get_ticks_msec() - NPC_STALE_MSEC
	for npc_id: String in _npc_tracks.keys():
		if _npc_tracks[npc_id].samples.back()["time"] < limit:
			remove_npc(npc_id)


# --- Helpers ------------------------------------------------------------------

func _push_player(peer_id: int, state: Dictionary) -> void:
	if not _player_tracks.has(peer_id):
		_player_tracks[peer_id] = Track.new()
	_player_tracks[peer_id].push(state.duplicate())


func _push_npc(npc_id: String, state: Dictionary) -> void:
	if not _npc_tracks.has(npc_id):
		_npc_tracks[npc_id] = Track.new()
	_npc_tracks[npc_id].push(state)


func _make_state(position: Vector3, yaw: float, pitch: float, velocity: Vector3, flags: int) -> Dictionary:
	return {"position": position, "yaw": yaw, "pitch": pitch, "velocity": velocity, "flags": flags}


func _is_same_state(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	for key: String in ["position", "yaw", "pitch", "velocity", "flags"]:
		if a[key] != b[key]:
			return false
	return true


func _is_motion_finite(position: Vector3, yaw: float, pitch: float, velocity: Vector3) -> bool:
	return position.is_finite() and velocity.is_finite() and is_finite(yaw) and is_finite(pitch)


func _is_server() -> bool:
	return get_parent().call("is_networked_server")


func _is_connected_client() -> bool:
	return get_parent().call("get_mode") == "client" and get_parent().call("get_connection_state") == "connected"


func _get_player_system() -> Node:
	var router: Node = get_node_or_null("../../CommandRouter")
	var simulation: SimulationRoot = router.call("get_simulation") if router != null else null
	return simulation.get_system("players") if simulation != null else null
