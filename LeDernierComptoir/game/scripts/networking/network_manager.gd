extends Node
## Autoload "NetworkManager": session lifecycle, handshake, roster and
## administrator role. The protocol is described in NETWORKING.md §6.
##
## Solo, host and dedicated modes own the world (is_authority()). A client only
## mirrors it. Players are identified by a secret token: only its SHA-256 is
## kept by the server, and neither is ever logged.

const MODE_NONE: String = ""
const MODE_SOLO: String = "solo"
const MODE_HOST: String = "host"
const MODE_CLIENT: String = "client"
const MODE_DEDICATED: String = "dedicated"

const STATE_DISCONNECTED: String = "disconnected"
const STATE_CONNECTING: String = "connecting"
const STATE_HANDSHAKING: String = "handshaking"
const STATE_LOADING: String = "loading"
const STATE_CONNECTED: String = "connected"
const STATE_RECONNECTING: String = "reconnecting"

const REASON_USER: String = "user"
const REASON_TIMEOUT: String = "timeout"
const REASON_KICKED: String = "kicked"
const REASON_SERVER_CLOSED: String = "server_closed"
const REASON_ERROR: String = "error"

const DEFAULT_PLAYER_NAME: String = "Joueur"
const MAX_NAME_LENGTH: int = 24
const DATA_DIR: String = "res://data"
const LOCAL_IDENTITY: String = "local"

const CONNECT_TIMEOUT_MSEC: int = 8000
const HELLO_TIMEOUT_MSEC: int = 5000
const LOAD_TIMEOUT_MSEC: int = 30000
const RECONNECT_DELAYS_SEC: Array[int] = [1, 2, 4, 8, 15]
const LATENCY_INTERVAL_MSEC: int = 2000
## Time left to a refused peer to read why before the connection is cut.
const CLOSE_DELAY_MSEC: int = 500
const FAREWELL_MSEC: int = 100
const MAX_INVALID_MESSAGES: int = 20
const INVALID_WINDOW_MSEC: int = 60000
## Extra ENet slots, so that a full server can still explain its refusal.
const SPARE_CONNECTIONS: int = 2


class PlayerRecord:
	var peer_id: int = 0
	var player_name: String = ""
	var token_hash: String = ""
	var latency_ms: int = 0
	var is_ready: bool = false
	var is_reconnection: bool = false
	## 0 until the snapshot is sent.
	var load_deadline_msec: int = 0
	var invalid_times: Array[int] = []


var _mode: String = MODE_NONE
var _state: String = STATE_DISCONNECTED
var _is_authority: bool = true
var _max_players: int = GameConstants.MAX_PLAYERS
var _admin_peer_id: int = 0
var _local_name: String = DEFAULT_PLAYER_NAME
var _token: String = ""
var _identity_path: String = "user://player_identity.cfg"
var _data_hash: String = ""
var _transform_sync: TransformSync = null

# Insertion order is arrival order: the first ready one administers a server.
var _players: Dictionary[int, PlayerRecord] = {}

# Server only.
var _pending_hello: Dictionary[int, int] = {}      # peer_id -> deadline
var _closing: Dictionary[int, int] = {}            # peer_id -> when to cut
var _departed: Dictionary[String, int] = {}        # token_hash -> slot reserved until
var _next_latency_msec: int = 0

# Client only.
var _address: String = ""
var _port: int = GameConstants.DEFAULT_PORT
var _deadline_msec: int = 0
var _was_welcomed: bool = false
var _reconnect_attempt: int = 0
var _reconnect_at_msec: int = 0
var _is_ending: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_transform_sync = TransformSync.new()
	_transform_sync.name = "TransformSync"
	add_child(_transform_sync)
	for index: int in OS.get_cmdline_user_args().size():
		var argument: String = OS.get_cmdline_user_args()[index]
		if argument.begins_with("--identity-file="):
			_identity_path = argument.get_slice("=", 1)
	var api: SceneMultiplayer = multiplayer as SceneMultiplayer
	if api != null:
		# Clients never talk to each other, and objects are never decoded.
		api.server_relay = false
		api.allow_object_decoding = false
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	if is_networked_server():
		_check_server_deadlines(now)
	elif _mode == MODE_CLIENT:
		_check_client_deadlines(now)


# --- Public API ---------------------------------------------------------------

func start_solo() -> Dictionary:
	leave_session(REASON_USER)
	_begin_authority(MODE_SOLO, 1)
	return _success({"mode": _mode, "peer_id": GameConstants.SERVER_PEER_ID})


func host_game(port: int = GameConstants.DEFAULT_PORT, max_players: int = GameConstants.MAX_PLAYERS) -> Dictionary:
	return _start_server(MODE_HOST, port, max_players)


func start_dedicated_server(
	port: int = GameConstants.DEFAULT_PORT, max_players: int = GameConstants.MAX_PLAYERS
) -> Dictionary:
	var result: Dictionary = _start_server(MODE_DEDICATED, port, max_players)
	if result["ok"]:
		# Scripts and tests wait for this exact line.
		_log("info", "Server ready", {"port": port, "max_players": max_players})
	return result


## OK only means that the attempt started: the outcome is session_started or
## connection_failed. An address may be IPv4, IPv6 or a host name.
func join_game(
	address: String, port: int = GameConstants.DEFAULT_PORT, player_name: String = DEFAULT_PLAYER_NAME
) -> Dictionary:
	leave_session(REASON_USER)
	var host: String = address.strip_edges()
	if host.is_empty() or not _is_port_valid(port):
		return _failure(GameConstants.ERR_INVALID_PAYLOAD)
	if player_name != DEFAULT_PLAYER_NAME:
		_local_name = sanitize_name(player_name)
	_address = host
	_port = port
	_token = _load_token("%s:%d" % [host.to_lower(), port])
	_mode = MODE_CLIENT
	_is_authority = false
	_was_welcomed = false
	_reconnect_attempt = 0
	_set_state(STATE_CONNECTING)
	if not _open_client():
		_end_client(REASON_ERROR, GameConstants.ERR_NOT_CONNECTED)
		return _failure(GameConstants.ERR_NOT_CONNECTED)
	return _success({"address": host, "port": port})


## The simulation stays bound and untouched: only the session ends.
func leave_session(reason: String = REASON_USER) -> void:
	if _mode == MODE_NONE:
		return
	if _mode == MODE_CLIENT:
		if _is_link_up():
			_rpc_leave.rpc_id(GameConstants.SERVER_PEER_ID)
			_flush_farewell()
		_end_client(reason)
		return
	var was_networked: bool = is_networked_server()
	if _mode == MODE_HOST:
		_save_before_closing()
	if was_networked and not multiplayer.get_peers().is_empty():
		for peer_id: int in multiplayer.get_peers():
			_rpc_session_closed.rpc_id(peer_id, REASON_SERVER_CLOSED)
		_flush_farewell()
	_detach_peer()
	_clear_session()
	_log("info", "Session ended", {"reason": reason})
	_set_state(STATE_DISCONNECTED)
	_emit("session_ended", reason)


## True without a session too: tools and tests own their world. Stays false
## after a client session, whose world is only a copy.
func is_authority() -> bool:
	return _is_authority


## "" without a session, else solo, host, client or dedicated.
func get_mode() -> String:
	return _mode


func get_connection_state() -> String:
	return _state


## 0 on a client that is not connected.
func get_local_peer_id() -> int:
	if _mode != MODE_CLIENT:
		return GameConstants.SERVER_PEER_ID
	return multiplayer.get_unique_id() if _is_link_up() else 0


## 0 when a dedicated server is empty.
func get_admin_peer_id() -> int:
	return _admin_peer_id if _mode != MODE_NONE else GameConstants.SERVER_PEER_ID


## [{peer_id, name, latency_ms}], in arrival order, without those still loading.
func get_players() -> Array[Dictionary]:
	var players: Array[Dictionary] = []
	for record: PlayerRecord in _players.values():
		if record.is_ready:
			players.append({
				"peer_id": record.peer_id, "name": record.player_name, "latency_ms": record.latency_ms,
			})
	return players


## Secret identifying the local player on the current server. Never display,
## log or replicate it.
func get_player_token() -> String:
	if _token.is_empty():
		_token = _load_token(LOCAL_IDENTITY)
	return _token


## Renames the local player, at once when a session is running.
func set_player_name(player_name: String) -> void:
	_local_name = sanitize_name(player_name)
	if _mode == MODE_CLIENT:
		if _is_link_up() and _state == STATE_CONNECTED:
			_rpc_rename.rpc_id(GameConstants.SERVER_PEER_ID, _local_name)
	elif _players.has(GameConstants.SERVER_PEER_ID):
		_rename(GameConstants.SERVER_PEER_ID, _local_name)


# --- Services for the other networking scripts --------------------------------

func get_transform_sync() -> TransformSync:
	return _transform_sync


## Identity files must differ to run several clients on one machine: see also
## the --identity-file=<path> option.
func set_identity_path(path: String) -> void:
	_identity_path = path
	_token = ""


func is_networked_server() -> bool:
	return _mode == MODE_HOST or _mode == MODE_DEDICATED


## True once the peer may send commands.
func is_peer_ready(peer_id: int) -> bool:
	if not is_networked_server():
		return _is_authority
	if peer_id == GameConstants.SERVER_PEER_ID:
		return true
	return _players.has(peer_id) and _players[peer_id].is_ready


## True once the handshake is accepted, even while loading.
func has_peer(peer_id: int) -> bool:
	return _players.has(peer_id)


func get_ready_remote_peers() -> Array[int]:
	var peers: Array[int] = []
	for record: PlayerRecord in _players.values():
		if record.is_ready and record.peer_id != GameConstants.SERVER_PEER_ID:
			peers.append(record.peer_id)
	return peers


## Key of the player's record in save games. "" when unknown.
func get_player_token_hash(peer_id: int) -> String:
	return _players[peer_id].token_hash if _players.has(peer_id) else ""


## The loading countdown starts when the snapshot leaves.
func notify_snapshot_sent(peer_id: int) -> void:
	if _players.has(peer_id) and not _players[peer_id].is_ready:
		_players[peer_id].load_deadline_msec = Time.get_ticks_msec() + LOAD_TIMEOUT_MSEC


## Client: the world is in place, start playing.
func notify_snapshot_applied(revision: int) -> void:
	if _mode != MODE_CLIENT or _state != STATE_LOADING:
		return
	_reconnect_attempt = 0
	_set_state(STATE_CONNECTED)
	_rpc_ready.rpc_id(GameConstants.SERVER_PEER_ID, revision)


## Disconnects a peer that keeps sending malformed messages.
func report_invalid_message(peer_id: int) -> void:
	if not _players.has(peer_id) or peer_id == GameConstants.SERVER_PEER_ID:
		return
	var now: int = Time.get_ticks_msec()
	var times: Array[int] = _players[peer_id].invalid_times
	times.append(now)
	while times[0] < now - INVALID_WINDOW_MSEC:
		times.pop_front()
	if times.size() >= MAX_INVALID_MESSAGES:
		_log("warn", "Too many invalid messages", {"peer_id": peer_id})
		kick(peer_id, REASON_KICKED)


func kick(peer_id: int, reason: String = REASON_KICKED) -> void:
	if not is_networked_server() or peer_id == GameConstants.SERVER_PEER_ID or not _players.has(peer_id):
		return
	_rpc_session_closed.rpc_id(peer_id, reason)
	_closing[peer_id] = Time.get_ticks_msec() + CLOSE_DELAY_MSEC
	_remove_player(peer_id, reason)


## 24 characters at most, without control characters nor BBCode brackets.
static func sanitize_name(player_name: String) -> String:
	var clean: String = ""
	for character: String in player_name.left(MAX_NAME_LENGTH * 4):
		var code: int = character.unicode_at(0)
		var is_control: bool = code < 32 or (code >= 127 and code < 160)
		var is_invisible: bool = (code >= 0x200B and code <= 0x200F) or (code >= 0x2028 and code <= 0x202E) \
				or (code >= 0x2060 and code <= 0x206F) or code == 0xFEFF
		if not is_control and not is_invisible and character != "[" and character != "]":
			clean += character
	clean = clean.strip_edges().left(MAX_NAME_LENGTH).strip_edges()
	return DEFAULT_PLAYER_NAME if clean.is_empty() else clean


# --- Server -------------------------------------------------------------------

func _start_server(mode: String, port: int, max_players: int) -> Dictionary:
	leave_session(REASON_USER)
	if not _is_port_valid(port) or max_players < 1 or max_players > GameConstants.MAX_PLAYERS:
		return _failure(GameConstants.ERR_INVALID_PAYLOAD, {"port": port, "max_players": max_players})
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var error: Error = peer.create_server(port, max_players + SPARE_CONNECTIONS)
	if error != OK:
		_log("error", "Cannot open the port", {"port": port, "error": error_string(error)})
		return _failure(GameConstants.ERR_IO, {"port": port})
	multiplayer.multiplayer_peer = peer
	_begin_authority(mode, max_players)
	return _success({"mode": mode, "port": port, "max_players": max_players})


func _begin_authority(mode: String, max_players: int) -> void:
	_mode = mode
	_is_authority = true
	_max_players = max_players
	_next_latency_msec = 0
	_token = _load_token(LOCAL_IDENTITY)
	if mode != MODE_DEDICATED:
		var record: PlayerRecord = PlayerRecord.new()
		record.peer_id = GameConstants.SERVER_PEER_ID
		record.player_name = _local_name
		record.token_hash = _token.sha256_text()
		record.is_ready = true
		_players[record.peer_id] = record
	_log("info", "Session started", {"mode": mode})
	_set_state(STATE_CONNECTED)
	_emit("session_started", mode)
	_set_admin(GameConstants.SERVER_PEER_ID if mode != MODE_DEDICATED else 0)
	if mode != MODE_DEDICATED:
		_call_router("register_players")
		_emit("peer_joined", GameConstants.SERVER_PEER_ID, _local_name)


func _check_server_deadlines(now: int) -> void:
	for peer_id: int in _pending_hello.keys():
		if now >= _pending_hello[peer_id]:
			_log("warn", "No handshake received", {"peer_id": peer_id})
			_pending_hello.erase(peer_id)
			_closing[peer_id] = now
	for record: PlayerRecord in _players.values():
		if not record.is_ready and record.load_deadline_msec > 0 and now >= record.load_deadline_msec:
			_log("warn", "Loading took too long", {"peer_id": record.peer_id})
			kick(record.peer_id, REASON_TIMEOUT)
	for peer_id: int in _closing.keys():
		if now >= _closing[peer_id]:
			_closing.erase(peer_id)
			if peer_id in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(peer_id)
	if now >= _next_latency_msec:
		_next_latency_msec = now + LATENCY_INTERVAL_MSEC
		_measure_latency()


func _on_peer_connected(peer_id: int) -> void:
	if is_networked_server():
		_pending_hello[peer_id] = Time.get_ticks_msec() + HELLO_TIMEOUT_MSEC


func _on_peer_disconnected(peer_id: int) -> void:
	_pending_hello.erase(peer_id)
	_closing.erase(peer_id)
	if is_networked_server() and _players.has(peer_id):
		_remove_player(peer_id, REASON_TIMEOUT)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_hello(info: Dictionary) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not is_networked_server():
		return
	if not _pending_hello.has(peer_id):
		report_invalid_message(peer_id)
		return
	_pending_hello.erase(peer_id)
	var version: Variant = info.get("protocol_version")
	var data_hash: Variant = info.get("data_hash")
	var token: Variant = info.get("player_token")
	var player_name: Variant = info.get("player_name")
	if not version is int or version != GameConstants.PROTOCOL_VERSION \
			or not data_hash is String or data_hash != _get_data_hash():
		_refuse(peer_id, GameConstants.ERR_VERSION_MISMATCH)
		return
	if not token is String or not _is_token(token) or not player_name is String:
		_refuse(peer_id, GameConstants.ERR_INVALID_PAYLOAD)
		return
	var token_hash: String = token.sha256_text()
	for other: PlayerRecord in _players.values():
		if other.token_hash != token_hash:
			continue
		if other.peer_id == GameConstants.SERVER_PEER_ID:
			_refuse(peer_id, GameConstants.ERR_UNAUTHORIZED)
			return
		# A crashed client coming back before ENet noticed the loss.
		_log("info", "Replacing a previous connection", {"old": other.peer_id, "new": peer_id})
		kick(other.peer_id, REASON_KICKED)
	if _players.size() + _count_reserved_slots(token_hash) >= _max_players:
		_refuse(peer_id, GameConstants.ERR_SERVER_FULL)
		return
	var record: PlayerRecord = PlayerRecord.new()
	record.peer_id = peer_id
	record.player_name = sanitize_name(player_name)
	record.token_hash = token_hash
	record.is_reconnection = _departed.has(token_hash)
	_departed.erase(token_hash)
	_players[peer_id] = record
	_rpc_welcome.rpc_id(peer_id, {
		"peer_id": peer_id,
		"admin_peer_id": _admin_peer_id,
		"is_reconnection": record.is_reconnection,
		"players": get_players(),
	})
	_call_router("sync_peer", peer_id)


## Slots kept for players who lost their connection less than
## RECONNECT_GRACE_SEC ago.
func _count_reserved_slots(except_token_hash: String) -> int:
	var now: int = Time.get_ticks_msec()
	var count: int = 0
	for token_hash: String in _departed:
		if token_hash != except_token_hash and _departed[token_hash] > now:
			count += 1
	return count


func _refuse(peer_id: int, code: String) -> void:
	_log("info", "Connection refused", {"peer_id": peer_id, "code": code})
	_rpc_refuse.rpc_id(peer_id, code)
	_closing[peer_id] = Time.get_ticks_msec() + CLOSE_DELAY_MSEC


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_ready(_revision: int) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not is_networked_server() or not _players.has(peer_id):
		return
	var record: PlayerRecord = _players[peer_id]
	if record.is_ready or record.load_deadline_msec == 0:
		report_invalid_message(peer_id)
		return
	record.is_ready = true
	var event: String = "peer_reconnected" if record.is_reconnection else "peer_joined"
	_log("info", "Player ready", {"peer_id": peer_id, "name": record.player_name, "event": event})
	_call_router("register_players")
	if _admin_peer_id == 0:
		_set_admin(peer_id)
	_broadcast_roster(event, peer_id, record.player_name)
	_emit(event, peer_id, record.player_name)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_leave() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if is_networked_server() and _players.has(peer_id):
		_closing[peer_id] = Time.get_ticks_msec() + CLOSE_DELAY_MSEC
		_remove_player(peer_id, REASON_USER)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_rename(player_name: String) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if is_networked_server() and is_peer_ready(peer_id):
		_rename(peer_id, sanitize_name(player_name))


func _rename(peer_id: int, player_name: String) -> void:
	_players[peer_id].player_name = player_name
	if is_networked_server():
		_broadcast_roster("renamed", peer_id, player_name)


## Order of NETWORKING.md §6.2: locks, record, administrator, then peer_left,
## which makes PlayerSystem put the held item down.
func _remove_player(peer_id: int, reason: String) -> void:
	var record: PlayerRecord = _players[peer_id]
	_players.erase(peer_id)
	_call_router("forget_peer", peer_id)
	_transform_sync.remove_player(peer_id)
	if record.is_ready or record.is_reconnection:
		var grace_msec: int = int(GameConstants.RECONNECT_GRACE_SEC * 1000.0)
		_departed[record.token_hash] = Time.get_ticks_msec() + grace_msec if reason == REASON_TIMEOUT else 0
	if not record.is_ready:
		return
	_log("info", "Player left", {"peer_id": peer_id, "reason": reason})
	if _admin_peer_id == peer_id:
		var remaining: Array[int] = get_ready_remote_peers()
		_set_admin(0 if remaining.is_empty() else remaining[0])
	_broadcast_roster("peer_left", peer_id, reason)
	_emit("peer_left", peer_id, reason)


func _set_admin(peer_id: int) -> void:
	if _admin_peer_id == peer_id:
		return
	_admin_peer_id = peer_id
	_emit("admin_changed", peer_id)


func _broadcast_roster(event: String, peer_id: int, detail: String) -> void:
	for other_id: int in _players:
		if other_id != GameConstants.SERVER_PEER_ID:
			_rpc_roster.rpc_id(other_id, get_players(), _admin_peer_id, event, peer_id, detail)


## ENet already measures the round trip: no extra ping message is needed.
func _measure_latency() -> void:
	var ids: PackedInt32Array = PackedInt32Array()
	var values: PackedInt32Array = PackedInt32Array()
	var peer: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	for peer_id: int in get_ready_remote_peers():
		var link: ENetPacketPeer = peer.get_peer(peer_id)
		var latency: int = int(link.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
		_players[peer_id].latency_ms = latency
		ids.append(peer_id)
		values.append(latency)
		_emit("latency_updated", peer_id, latency)
	for peer_id: int in ids:
		_rpc_latencies.rpc_id(peer_id, ids, values)


func _save_before_closing() -> void:
	var router: Node = _get_router()
	if router != null and router.call("get_simulation") != null and get_node_or_null("/root/SaveManager") != null:
		var result: Dictionary = router.call(
			"execute", GameConstants.SERVER_PEER_ID, CommandTypes.CMD_SAVE_GAME, {}
		)
		if not result["ok"]:
			_log("error", "Final save failed", {"code": result["code"]})


# --- Client -------------------------------------------------------------------

func _open_client() -> bool:
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var error: Error = peer.create_client(_address, _port)
	if error != OK:
		_log("warn", "Cannot open a connection", {"error": error_string(error)})
		return false
	multiplayer.multiplayer_peer = peer
	_deadline_msec = Time.get_ticks_msec() + CONNECT_TIMEOUT_MSEC
	return true


func _check_client_deadlines(now: int) -> void:
	if _reconnect_at_msec > 0:
		if now >= _reconnect_at_msec:
			_reconnect_at_msec = 0
			if not _open_client():
				_on_link_lost(GameConstants.ERR_NOT_CONNECTED)
	elif _deadline_msec > 0 and now >= _deadline_msec:
		_on_link_lost(GameConstants.ERR_TIMEOUT)


func _on_connected_to_server() -> void:
	if _mode != MODE_CLIENT:
		return
	_deadline_msec = Time.get_ticks_msec() + HELLO_TIMEOUT_MSEC
	_set_state(STATE_HANDSHAKING)
	_rpc_hello.rpc_id(GameConstants.SERVER_PEER_ID, {
		"protocol_version": GameConstants.PROTOCOL_VERSION,
		"game_version": str(ProjectSettings.get_setting("application/config/version", "")),
		"data_hash": _get_data_hash(),
		"player_token": _token,
		"player_name": _local_name,
	})


func _on_connection_failed() -> void:
	if _mode == MODE_CLIENT:
		_on_link_lost(GameConstants.ERR_NOT_CONNECTED)


func _on_server_disconnected() -> void:
	if _mode == MODE_CLIENT:
		_on_link_lost(GameConstants.ERR_NOT_CONNECTED)


## Before the first welcome this is a failure; afterwards, retry.
func _on_link_lost(code: String) -> void:
	if _is_ending:
		return
	if not _was_welcomed:
		_end_client(REASON_ERROR, code)
		return
	_detach_peer()
	_call_router("reset_session")
	if _reconnect_attempt >= RECONNECT_DELAYS_SEC.size():
		_end_client(REASON_TIMEOUT)
		return
	var delay_sec: int = RECONNECT_DELAYS_SEC[_reconnect_attempt]
	_reconnect_attempt += 1
	_reconnect_at_msec = Time.get_ticks_msec() + delay_sec * 1000
	_log("info", "Connection lost, retrying", {"attempt": _reconnect_attempt, "delay_sec": delay_sec})
	_set_state(STATE_RECONNECTING)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_welcome(info: Dictionary) -> void:
	if _mode != MODE_CLIENT or _state != STATE_HANDSHAKING:
		return
	_deadline_msec = 0
	_read_roster(info.get("players", []))
	_set_state(STATE_LOADING)
	if not _was_welcomed:
		_was_welcomed = true
		_log("info", "Session started", {"mode": _mode})
		_emit("session_started", _mode)
	_set_admin(int(info.get("admin_peer_id", 0)))


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_refuse(code: String) -> void:
	_end_client_later(REASON_ERROR, code)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_session_closed(reason: String) -> void:
	_end_client_later(reason, "")


## Deferred: replacing the multiplayer peer while it is delivering this very
## message is unsafe.
func _end_client_later(reason: String, code: String) -> void:
	if _mode == MODE_CLIENT and not _is_ending:
		_is_ending = true
		_end_client.call_deferred(reason, code)


func _end_client(reason: String, failure_code: String = "") -> void:
	if _mode != MODE_CLIENT:
		return
	var had_session: bool = _was_welcomed
	_detach_peer()
	_clear_session()
	_log("info", "Session ended", {"reason": reason, "code": failure_code})
	_set_state(STATE_DISCONNECTED)
	if not failure_code.is_empty():
		_emit("connection_failed", failure_code)
	if had_session:
		_emit("session_ended", reason)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_roster(players: Array, admin_peer_id: int, event: String, peer_id: int, detail: String) -> void:
	if _mode != MODE_CLIENT:
		return
	_read_roster(players)
	_set_admin(admin_peer_id)
	if event == "peer_left":
		_transform_sync.remove_player(peer_id)
	if event in ["peer_left", "peer_joined", "peer_reconnected"]:
		_emit(event, peer_id, detail)


@rpc("authority", "call_remote", "unreliable", 0)
func _rpc_latencies(ids: PackedInt32Array, values: PackedInt32Array) -> void:
	for index: int in mini(ids.size(), values.size()):
		if _players.has(ids[index]):
			_players[ids[index]].latency_ms = values[index]
			_emit("latency_updated", ids[index], values[index])


func _read_roster(players: Array) -> void:
	_players.clear()
	for entry: Variant in players:
		if not entry is Dictionary:
			continue
		var record: PlayerRecord = PlayerRecord.new()
		record.peer_id = int(entry.get("peer_id", 0))
		record.player_name = str(entry.get("name", ""))
		record.latency_ms = int(entry.get("latency_ms", 0))
		record.is_ready = true
		_players[record.peer_id] = record


# --- Helpers ------------------------------------------------------------------

func _is_link_up() -> bool:
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return peer is ENetMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Godot cuts connections abruptly on close(): let the goodbye leave first, far
## enough ahead for the other side to read it in an earlier frame.
func _flush_farewell() -> void:
	var peer: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer != null and peer.host != null:
		peer.host.flush()
		OS.delay_msec(FAREWELL_MSEC)


func _detach_peer() -> void:
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if peer is ENetMultiplayerPeer:
		peer.close()


func _clear_session() -> void:
	_mode = MODE_NONE
	_players.clear()
	_pending_hello.clear()
	_closing.clear()
	_departed.clear()
	_admin_peer_id = 0
	_token = ""
	_deadline_msec = 0
	_reconnect_at_msec = 0
	_reconnect_attempt = 0
	_was_welcomed = false
	_is_ending = false
	_transform_sync.reset()
	_call_router("reset_session")


func _set_state(state: String) -> void:
	if _state != state:
		_state = state
		_emit("connection_state_changed", state)


## One 128-bit token per server, so that a server cannot impersonate its
## players elsewhere.
func _load_token(identity: String) -> String:
	var file: ConfigFile = ConfigFile.new()
	file.load(_identity_path)
	var stored: String = str(file.get_value("tokens", identity, ""))
	if _is_token(stored):
		return stored
	var token: String = Crypto.new().generate_random_bytes(16).hex_encode()
	file.set_value("tokens", identity, token)
	var error: Error = file.save(_identity_path)
	if error != OK:
		_log("warn", "Cannot store the player identity", {"error": error_string(error)})
	return token


static func _is_token(token: String) -> bool:
	if token.length() != 32:
		return false
	for character: String in token:
		if not character in "0123456789abcdef":
			return false
	return true


## Two different balances cannot play together.
func _get_data_hash() -> String:
	if _data_hash.is_empty():
		var names: PackedStringArray = DirAccess.get_files_at(DATA_DIR)
		names.sort()
		var context: HashingContext = HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		for file_name: String in names:
			var bytes: PackedByteArray = FileAccess.get_file_as_bytes(DATA_DIR.path_join(file_name))
			if file_name.ends_with(".json") and not bytes.is_empty():
				context.update(bytes)
		_data_hash = context.finish().hex_encode()
	return _data_hash


func _is_port_valid(port: int) -> bool:
	return port >= 1 and port <= 65535


## A sibling rather than /root/CommandRouter: the same node for autoloads, and
## several sessions may then live in one process during tests.
func _get_router() -> Node:
	return get_node_or_null("../CommandRouter")


func _call_router(method: StringName, ...arguments: Array) -> void:
	var router: Node = _get_router()
	if router != null:
		router.callv(method, arguments)


func _success(data: Dictionary) -> Dictionary:
	return CommandTypes.make_result(true, GameConstants.OK, data)


func _failure(code: String, data: Dictionary = {}) -> Dictionary:
	return CommandTypes.make_result(false, code, data)


func _emit(signal_name: StringName, ...arguments: Array) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.callv("emit_signal", [signal_name] + arguments)


func _log(level: String, message: String, context: Dictionary = {}) -> void:
	var logger: Node = get_node_or_null("/root/AppLogger")
	if logger != null:
		logger.call(level, "networking", message, context)
