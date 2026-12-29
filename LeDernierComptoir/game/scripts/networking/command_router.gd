extends Node
## Autoload "CommandRouter": the only way to change the shared world.
##
## Solo, host and remote commands all go through execute(): the checks, the
## locks, the deltas and the signals are therefore the same everywhere
## (NETWORKING.md §3 to §5). Clients send commands, then apply numbered deltas.

const MAX_COMMANDS_PER_SEC: int = 30
const RESULT_CACHE_SIZE: int = 64
const REQUEST_TIMEOUT_MSEC: int = 5000
const RESYNC_RETRY_MSEC: int = 5000
const RESYNC_MIN_INTERVAL_MSEC: int = 2000
const ROSTER_CHECK_SEC: float = 0.25
const MAX_BUFFERED_DELTAS: int = 4096
## A station stays locked slightly longer than the action, whose end releases it.
const STATION_LOCK_MARGIN_SEC: float = 1.0
## Optional payload fields making a command safe to repeat.
const DEDUPE_FIELDS: Array[String] = ["request_id", "tx_id"]
## Commands done with one's hands: the target must be within reach.
const PHYSICAL_COMMANDS: Array[String] = [
	CommandTypes.CMD_INTERACT_STATION, CommandTypes.CMD_PREPARE_DRINK,
	CommandTypes.CMD_SERVE_CUSTOMER, CommandTypes.CMD_CHECKOUT_CUSTOMER,
	CommandTypes.CMD_AGE_CHECK, CommandTypes.CMD_PICKUP_ITEM, CommandTypes.CMD_DROP_ITEM,
	CommandTypes.CMD_STOCK_SHELF, CommandTypes.CMD_RECEIVE_CRATE, CommandTypes.CMD_CLEAN_SPOT,
	CommandTypes.CMD_REPAIR_STATION, CommandTypes.CMD_START_DIALOGUE,
]

## Internal: ends submit_and_wait().
signal _request_finished(request_id: int, result: Dictionary)

## Slot of "save_game" without an explicit one. "server" on a dedicated server.
var default_save_slot: String = "autosave"

var _simulation: SimulationRoot = null
var _revision: int = 0
var _next_request_id: int = 1
var _roster_accumulator: float = 0.0

# Server only.
var _locks: LockTable = LockTable.new()
var _results: Dictionary[int, Dictionary] = {}        # peer_id -> {key: result}
var _command_times: Dictionary[int, Array] = {}       # peer_id -> recent ticks
var _awaiting_sync: Dictionary[int, bool] = {}
var _synced_peers: Dictionary[int, bool] = {}
var _resync_times: Dictionary[int, int] = {}

# Client only.
var _pending_requests: Dictionary[int, Dictionary] = {}
var _is_synced: bool = false
var _had_snapshot: bool = false
var _pending_snapshot: Dictionary = {}
var _incoming_chunks: Array[PackedByteArray] = []
var _buffered_deltas: Array[Array] = []               # [system_id, delta, revision]
var _next_resync_msec: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.connect("customer_left", func(id: String, _reason: String, _satisfaction: float) -> void:
		_force_release("customer:" + id))
	bus.connect("preparation_completed", func(id: String, _product_id: String, _item_id: String) -> void:
		_force_release("station:" + id))
	bus.connect("preparation_cancelled", func(id: String, _reason: String) -> void:
		_force_release("station:" + id))
	bus.connect("station_repaired", func(id: String, _peer_id: int) -> void:
		_force_release("station:" + id))
	bus.connect("load_completed", _on_load_completed)


func _process(delta: float) -> void:
	_locks.purge_expired()
	if _is_authority():
		_flush_sync()
		_roster_accumulator += delta
		if _roster_accumulator >= ROSTER_CHECK_SEC:
			_roster_accumulator = 0.0
			register_players()
	else:
		_check_request_timeouts()
		_update_client_sync()


# --- Public API ---------------------------------------------------------------

func bind_simulation(root: Node) -> void:
	_simulation = root as SimulationRoot
	if _simulation == null:
		_log("error", "Not a SimulationRoot", {"node": str(root)})
		return
	_locks.clear()
	if _is_authority():
		# Another world: everyone needs all of it.
		for peer_id: int in _synced_peers:
			_awaiting_sync[peer_id] = true
		_synced_peers.clear()
	elif _had_snapshot and _pending_snapshot.is_empty():
		_is_synced = false
		_request_resync()


func unbind_simulation() -> void:
	_simulation = null
	_is_synced = false
	_buffered_deltas.clear()
	_locks.clear()


func get_simulation() -> SimulationRoot:
	return _simulation if is_instance_valid(_simulation) else null


## Returns a request_id at once. The outcome always comes later, in
## EventBus.command_completed, even in solo: callers may compare the id.
func submit(cmd_type: String, payload: Dictionary = {}) -> int:
	var request_id: int = _next_request_id
	_next_request_id += 1
	if _is_authority():
		var result: Dictionary = _process_command(
			GameConstants.SERVER_PEER_ID, request_id, cmd_type, payload, true
		)
		_complete.call_deferred(request_id, cmd_type, result)
	elif _net().call("get_connection_state") == "connected":
		_pending_requests[request_id] = {
			"cmd_type": cmd_type, "deadline": Time.get_ticks_msec() + REQUEST_TIMEOUT_MSEC,
		}
		_rpc_submit_command.rpc_id(GameConstants.SERVER_PEER_ID, request_id, cmd_type, payload)
	else:
		_complete.call_deferred(request_id, cmd_type, _fail(GameConstants.ERR_NOT_CONNECTED))
	return request_id


## Same as submit(), to call with await.
func submit_and_wait(cmd_type: String, payload: Dictionary = {}) -> Dictionary:
	var request_id: int = submit(cmd_type, payload)
	var finished: Array = [0, {}]
	while finished[0] != request_id:
		finished = await _request_finished
	return finished[1]


## Server only. Repeating a payload holding the same "request_id" or "tx_id"
## returns the first result without a second effect.
func execute(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	return _process_command(peer_id, 0, cmd_type, payload, peer_id != GameConstants.SERVER_PEER_ID)


## Server only. A delta holds new absolute values, never differences. Returns
## the new revision, or NO_REVISION on a client.
func publish_delta(system_id: String, delta: Dictionary) -> int:
	if not _is_authority():
		_log("warn", "Delta published by a client", {"system_id": system_id})
		return GameConstants.NO_REVISION
	_revision += 1
	for peer_id: int in _synced_peers:
		_rpc_apply_delta.rpc_id(peer_id, system_id, delta, _revision)
	_emit("delta_applied", system_id, _revision)
	return _revision


func get_revision() -> int:
	return _revision


## Back to a blank router. The bound simulation stays bound.
func reset_state() -> void:
	reset_session()
	_revision = 0
	_locks.clear()


# --- Services for the other networking scripts --------------------------------

func get_lock_table() -> LockTable:
	return _locks


## Used by LateJoinSnapshot.apply().
func set_revision(revision: int) -> void:
	_revision = revision


## Forgets every peer, request and cached result. Keeps the world, its revision
## and its locks.
func reset_session() -> void:
	_results.clear()
	_command_times.clear()
	_awaiting_sync.clear()
	_synced_peers.clear()
	_resync_times.clear()
	_is_synced = false
	_had_snapshot = false
	_pending_snapshot = {}
	_incoming_chunks.clear()
	_buffered_deltas.clear()
	_next_resync_msec = 0
	var pending: Dictionary[int, Dictionary] = _pending_requests.duplicate()
	_pending_requests.clear()
	for request_id: int in pending:
		_complete(request_id, pending[request_id]["cmd_type"], _fail(GameConstants.ERR_TIMEOUT))


## Server: sends the world as soon as there is one, then every later delta.
func sync_peer(peer_id: int) -> void:
	_awaiting_sync[peer_id] = true
	_flush_sync()


## Server: a peer disconnected.
func forget_peer(peer_id: int) -> void:
	_locks.release_all_for_peer(peer_id)
	_results.erase(peer_id)
	_command_times.erase(peer_id)
	_awaiting_sync.erase(peer_id)
	_synced_peers.erase(peer_id)
	_resync_times.erase(peer_id)
	var players: SimSystem = _get_system("players")
	if players != null and players.has_method("unregister_player"):
		players.call("unregister_player", peer_id)


## Server: gives PlayerSystem every connected player it does not know, which
## happens after a connection, a new game or a load.
func register_players() -> void:
	var net: Node = _net()
	var players: SimSystem = _get_system("players")
	if net == null or players == null or not players.has_method("register_player") or not _simulation.is_started():
		return
	for player: Dictionary in net.call("get_players"):
		var peer_id: int = player["peer_id"]
		if players.call("get_player", peer_id).is_empty():
			players.call("register_player", peer_id, player["name"], net.call("get_player_token_hash", peer_id))


# --- Command pipeline (NETWORKING.md §3.1) ------------------------------------

func _process_command(
	peer_id: int, request_id: int, cmd_type: String, payload: Dictionary, is_rate_limited: bool
) -> Dictionary:
	if not _is_authority():
		_log("error", "execute() called on a client", {"cmd_type": cmd_type.left(64)})
		return _fail(GameConstants.ERR_UNAUTHORIZED)
	if _net() != null and not _net().call("is_peer_ready", peer_id):
		return _fail(GameConstants.ERR_NOT_CONNECTED)
	if is_rate_limited and not _consume_rate(peer_id):
		return _fail(GameConstants.ERR_RATE_LIMITED)

	var fields: Dictionary = payload.duplicate()
	var keys: Array[String] = []
	if request_id > 0:
		keys.append("submit:%d" % request_id)
	for field: String in DEDUPE_FIELDS:
		if not fields.has(field):
			continue
		var value: Variant = fields[field]
		fields.erase(field)
		var is_usable: bool = value is int or (value is String and value.length() <= CommandTypes.MAX_STRING_LENGTH)
		if not is_usable:
			_report_invalid(peer_id)
			return _fail(GameConstants.ERR_INVALID_PAYLOAD, {"field": field, "reason": "invalid"})
		keys.append("%s:%s" % [field, value])
	var cache: Dictionary = _results.get_or_add(peer_id, {})
	for key: String in keys:
		if cache.has(key):
			return cache[key].duplicate(true)

	var result: Dictionary = _run_command(peer_id, cmd_type, fields)
	for key: String in keys:
		cache[key] = result.duplicate(true)
	while cache.size() > RESULT_CACHE_SIZE:
		cache.erase(cache.keys()[0])
	return result


func _run_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check["ok"]:
		_report_invalid(peer_id)
		_log("warn", "Malformed command", {
			"peer_id": peer_id, "cmd_type": cmd_type.left(64), "code": check["code"], "detail": check["data"],
		})
		return check
	if CommandTypes.is_admin_only(cmd_type) and not _is_admin(peer_id):
		return _fail(GameConstants.ERR_UNAUTHORIZED)
	if _is_pause_refused(cmd_type, payload):
		return _fail(GameConstants.ERR_WRONG_STATE)
	if not _is_target_in_range(peer_id, cmd_type, payload):
		return _fail(GameConstants.ERR_OUT_OF_RANGE)

	var keys: Array[String] = _get_lock_keys(cmd_type, payload)
	var acquired: Array[String] = []
	for key: String in keys:
		var was_free: bool = _locks.get_owner(key) == LockTable.NO_OWNER
		if not _locks.try_acquire(key, peer_id):
			_release_locks(acquired, peer_id)
			return _fail(GameConstants.ERR_LOCKED, {"key": key})
		if was_free:
			acquired.append(key)

	var revision_before: int = _revision
	var result: Dictionary = _dispatch(peer_id, cmd_type, payload)
	var has_changed: bool = result["ok"] and _revision != revision_before
	result["revision"] = _revision if has_changed else GameConstants.NO_REVISION
	_settle_locks(peer_id, cmd_type, payload, result, keys, acquired)
	if not result["ok"]:
		_log("debug", "Command refused", {"peer_id": peer_id, "cmd_type": cmd_type, "code": result["code"]})
	return result


func _dispatch(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if cmd_type == CommandTypes.CMD_SAVE_GAME:
		return _save_game(payload)
	var system: SimSystem = _find_handler(cmd_type)
	if system == null:
		_log("error", "No system handles this command", {"cmd_type": cmd_type})
		return _fail(GameConstants.ERR_INTERNAL)
	return _check_result(system.handle_command(peer_id, cmd_type, payload), cmd_type)


func _save_game(payload: Dictionary) -> Dictionary:
	var saver: Node = get_node_or_null("/root/SaveManager")
	if saver == null or not saver.has_method("save_game"):
		_log("warn", "SaveManager is not available")
		return _fail(GameConstants.ERR_IO)
	var slot: String = payload.get("slot", default_save_slot)
	var result: Dictionary = _check_result(saver.call("save_game", slot), CommandTypes.CMD_SAVE_GAME)
	# The path only concerns the server.
	return CommandTypes.make_result(result["ok"], result["code"], {"slot": slot})


func _check_result(result: Variant, cmd_type: String) -> Dictionary:
	if result is Dictionary and result.get("ok") is bool and result.get("code") is String \
			and result.get("data", {}) is Dictionary:
		return CommandTypes.make_result(result["ok"], result["code"], result.get("data", {}))
	_log("error", "Malformed system response", {"cmd_type": cmd_type})
	return _fail(GameConstants.ERR_INTERNAL)


## Systems may be added after bind_simulation(): always ask the current ones.
func _find_handler(cmd_type: String) -> SimSystem:
	var root: SimulationRoot = get_simulation()
	if root != null:
		for system: SimSystem in root.get_systems():
			if cmd_type in system.get_handled_commands():
				return system
	return null


func _is_admin(peer_id: int) -> bool:
	# Peer 1 is the server itself: automatic saves of a dedicated server.
	return peer_id == GameConstants.SERVER_PEER_ID or (_net() != null and _net().call("get_admin_peer_id") == peer_id)


## A dedicated server does not stop the clock of several players (§3.4).
func _is_pause_refused(cmd_type: String, payload: Dictionary) -> bool:
	if cmd_type != CommandTypes.CMD_SET_TIME_PAUSED or not payload["paused"] or _net() == null:
		return false
	return _net().call("get_mode") == "dedicated" and _net().call("get_players").size() > 1


func _consume_rate(peer_id: int) -> bool:
	var now: int = Time.get_ticks_msec()
	var times: Array = _command_times.get_or_add(peer_id, [])
	while not times.is_empty() and times[0] <= now - 1000:
		times.pop_front()
	if times.size() >= MAX_COMMANDS_PER_SEC:
		return false
	times.append(now)
	return true


func _report_invalid(peer_id: int) -> void:
	if _net() != null:
		_net().call("report_invalid_message", peer_id)


# --- Reach --------------------------------------------------------------------

## Refuses only a target known to be too far. The owning system reports the
## unknown ones, and checks what it alone can locate.
func _is_target_in_range(peer_id: int, cmd_type: String, payload: Dictionary) -> bool:
	if cmd_type not in PHYSICAL_COMMANDS:
		return true
	var players: SimSystem = _get_system("players")
	if players == null or not players.has_method("is_in_range") or players.call("get_player", peer_id).is_empty():
		return true
	var target: Vector3 = Vector3.INF
	if payload.has("station_id"):
		target = _locate_station(payload["station_id"])
	elif payload.has("customer_id"):
		var customers: SimSystem = _get_system("customers")
		if customers != null and customers.has_method("get_customer"):
			target = _to_vector(customers.call("get_customer", payload["customer_id"]).get("position"))
	elif payload.has("position"):
		target = payload["position"]
	return not target.is_finite() or players.call("is_in_range", peer_id, target)


## Centre of a station, or Vector3.INF. Stations may have been moved.
func _locate_station(station_id: String) -> Vector3:
	var construction: SimSystem = _get_system("construction")
	var loader: Node = get_node_or_null("/root/DataLoader")
	if construction != null and construction.has_method("get_furniture_list") and loader != null:
		for entry: Dictionary in construction.call("get_furniture_list"):
			if entry.get("station_id", "") != station_id:
				continue
			var definition: Dictionary = loader.call("get_furniture", str(entry.get("furniture_id", "")))
			var size: Vector2i = Vector2i(int(definition.get("grid_w", 1)), int(definition.get("grid_h", 1)))
			var cell: Variant = entry.get("cell")
			if cell is String:
				cell = GameConstants.key_to_cell(cell)
			if not cell is Vector2i or cell == Vector2i.MAX:
				return Vector3.INF
			return GameConstants.get_footprint_center(
				GameConstants.get_footprint(cell, size, int(entry.get("rotation", 0)))
			)
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station["id"] == station_id and (construction == null or station["furniture_id"] == ""):
			return GameConstants.get_footprint_center(
				GameConstants.get_footprint(station["cell"], station["size"], station["rotation"])
			)
	return Vector3.INF


func _to_vector(value: Variant) -> Vector3:
	if value is Array and value.size() == 3:
		return Vector3(value[0], value[1], value[2])
	return value if value is Vector3 else Vector3.INF


# --- Locks (NETWORKING.md §4) -------------------------------------------------

func _get_lock_keys(cmd_type: String, payload: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	match cmd_type:
		CommandTypes.CMD_CHECKOUT_CUSTOMER:
			keys.append("customer:" + payload["customer_id"])
		CommandTypes.CMD_SERVE_CUSTOMER:
			keys.append("customer:" + payload["customer_id"])
			if payload.has("item_id"):
				keys.append("item:" + payload["item_id"])
		CommandTypes.CMD_PICKUP_ITEM:
			keys.append("item:" + payload["item_id"])
		CommandTypes.CMD_RECEIVE_CRATE:
			keys.append("crate:" + payload["crate_id"])
		CommandTypes.CMD_PLACE_FURNITURE:
			keys.append(_get_cell_key(payload))
		CommandTypes.CMD_MOVE_FURNITURE:
			keys.append("furniture:" + payload["furniture_uid"])
			keys.append(_get_cell_key(payload))
		CommandTypes.CMD_REMOVE_FURNITURE:
			keys.append("furniture:" + payload["furniture_uid"])
		CommandTypes.CMD_PREPARE_DRINK, CommandTypes.CMD_REPAIR_STATION:
			keys.append("station:" + payload["station_id"])
	return keys


func _get_cell_key(payload: Dictionary) -> String:
	return "cell:" + GameConstants.cell_to_key(Vector2i(payload["cell_x"], payload["cell_z"]))


## Decides what outlives the command: an open checkout, a preparation or a
## repair. Everything else is released, except what was already held.
func _settle_locks(
	peer_id: int, cmd_type: String, payload: Dictionary, result: Dictionary,
	keys: Array[String], acquired: Array[String]
) -> void:
	if cmd_type == CommandTypes.CMD_CHECKOUT_CUSTOMER:
		var phase: String = payload.get("phase", CommandTypes.CHECKOUT_CONFIRM)
		if phase == CommandTypes.CHECKOUT_BEGIN and result["ok"]:
			return
		if phase == CommandTypes.CHECKOUT_CANCEL or (phase == CommandTypes.CHECKOUT_CONFIRM and result["ok"]):
			_release_locks(keys, peer_id)
			return
	elif cmd_type == CommandTypes.CMD_PREPARE_DRINK or cmd_type == CommandTypes.CMD_REPAIR_STATION:
		var duration: Variant = result["data"].get("duration_sec", 0.0)
		if result["ok"] and (duration is float or duration is int) and duration > 0.0:
			_locks.try_acquire(keys[0], peer_id, float(duration) + STATION_LOCK_MARGIN_SEC)
			return
	_release_locks(acquired, peer_id)


func _release_locks(keys: Array[String], peer_id: int) -> void:
	for key: String in keys:
		_locks.release(key, peer_id)


func _force_release(key: String) -> void:
	_locks.release(key, _locks.get_owner(key))


# --- Server side of the network -----------------------------------------------

@rpc("any_peer", "call_remote", "reliable", 1)
func _rpc_submit_command(request_id: int, cmd_type: String, payload: Dictionary) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _is_networked_server() or not _net().call("has_peer", peer_id):
		return
	if request_id <= 0:
		_report_invalid(peer_id)
		return
	var result: Dictionary = _process_command(peer_id, request_id, cmd_type, payload, true)
	# The command itself may have been one malformed message too many.
	if _net().call("has_peer", peer_id):
		_rpc_command_result.rpc_id(peer_id, request_id, cmd_type.left(CommandTypes.MAX_STRING_LENGTH), result)


@rpc("any_peer", "call_remote", "reliable", 1)
func _rpc_request_snapshot() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _is_networked_server() or not _net().call("has_peer", peer_id):
		return
	var now: int = Time.get_ticks_msec()
	if _resync_times.has(peer_id) and now - _resync_times[peer_id] < RESYNC_MIN_INTERVAL_MSEC:
		return
	_resync_times[peer_id] = now
	sync_peer(peer_id)


func _flush_sync() -> void:
	var root: SimulationRoot = get_simulation()
	if _awaiting_sync.is_empty() or root == null or not root.is_started():
		return
	var peers: Array = _awaiting_sync.keys()
	_awaiting_sync.clear()
	var encoded: Dictionary = LateJoinSnapshot.encode(LateJoinSnapshot.build(root, _revision))
	var chunks: Array[PackedByteArray] = encoded["chunks"]
	for peer_id: int in peers:
		_emit("snapshot_requested", peer_id)
		if chunks.is_empty():
			_log("error", "Snapshot too large", {"raw_size": encoded["raw_size"]})
			_net().call("kick", peer_id, "error")
			continue
		for index: int in chunks.size():
			_rpc_snapshot_chunk.rpc_id(peer_id, index, chunks.size(), encoded["raw_size"], chunks[index])
		# Same reliable channel: later deltas arrive after the last chunk.
		_synced_peers[peer_id] = true
		_net().call("notify_snapshot_sent", peer_id)


## A save was loaded: every client's world is obsolete.
func _on_load_completed(_slot: String, _day: int) -> void:
	if not _is_authority():
		return
	_locks.clear()
	if _net() != null:
		_net().call("get_transform_sync").call("reset_players")
	register_players()
	for peer_id: int in _synced_peers:
		_awaiting_sync[peer_id] = true


# --- Client side of the network -----------------------------------------------

@rpc("authority", "call_remote", "reliable", 1)
func _rpc_command_result(request_id: int, cmd_type: String, result: Dictionary) -> void:
	# Unknown ids already ended with ERR_TIMEOUT.
	if _pending_requests.erase(request_id):
		_complete(request_id, cmd_type, result)


@rpc("authority", "call_remote", "reliable", 1)
func _rpc_apply_delta(system_id: String, delta: Dictionary, revision: int) -> void:
	if _is_authority():
		return
	if _is_synced:
		_apply_delta(system_id, delta, revision)
		return
	_buffered_deltas.append([system_id, delta, revision])
	if _buffered_deltas.size() > MAX_BUFFERED_DELTAS:
		# The world took too long to load: start again from a newer snapshot.
		_buffered_deltas.clear()
		_pending_snapshot = {}
		_request_resync()


@rpc("authority", "call_remote", "reliable", 1)
func _rpc_snapshot_chunk(index: int, count: int, raw_size: int, chunk: PackedByteArray) -> void:
	if _is_authority():
		return
	if index == 0:
		_incoming_chunks.clear()
	if index != _incoming_chunks.size() or count > LateJoinSnapshot.MAX_CHUNKS or chunk.size() > LateJoinSnapshot.CHUNK_SIZE:
		return
	_incoming_chunks.append(chunk)
	if _incoming_chunks.size() < count:
		return
	var snapshot: Dictionary = LateJoinSnapshot.from_chunks(_incoming_chunks, raw_size)
	_incoming_chunks.clear()
	_is_synced = false
	if snapshot.is_empty():
		_log("error", "Unreadable snapshot", {"chunks": count, "raw_size": raw_size})
		_request_resync()
		return
	_pending_snapshot = snapshot


## Waits for the next frame after bind_simulation(), so that the scene being
## loaded cannot reset the world after the snapshot.
func _update_client_sync() -> void:
	if _next_resync_msec > 0 and Time.get_ticks_msec() >= _next_resync_msec:
		_request_resync()
	var root: SimulationRoot = get_simulation()
	if _pending_snapshot.is_empty() or root == null or not root.is_node_ready():
		return
	var snapshot: Dictionary = _pending_snapshot
	_pending_snapshot = {}
	if not LateJoinSnapshot.apply(root, snapshot):
		_request_resync()
		return
	_is_synced = true
	_had_snapshot = true
	_next_resync_msec = 0
	_log("info", "Snapshot applied", {"revision": _revision})
	var deltas: Array[Array] = _buffered_deltas.duplicate()
	_buffered_deltas.clear()
	for entry: Array in deltas:
		if _is_synced:
			_apply_delta(entry[0], entry[1], entry[2])
		else:
			_buffered_deltas.append(entry)
	_net().call("notify_snapshot_applied", _revision)


func _apply_delta(system_id: String, delta: Dictionary, revision: int) -> void:
	if revision <= _revision:
		return
	var root: SimulationRoot = get_simulation()
	if root == null or revision != _revision + 1:
		_log("error", "Missing delta", {"expected": _revision + 1, "received": revision})
		_is_synced = false
		_request_resync()
		return
	_revision = revision
	var system: SimSystem = root.get_system(system_id)
	if system != null:
		system.apply_delta(delta)
	else:
		_log("warn", "Delta for an unknown system", {"system_id": system_id})
	_emit("delta_applied", system_id, revision)


## Asks again until a snapshot is applied.
func _request_resync() -> void:
	_next_resync_msec = 0
	var state: String = _net().call("get_connection_state")
	if state == "connected" or state == "loading":
		_next_resync_msec = Time.get_ticks_msec() + RESYNC_RETRY_MSEC
		_rpc_request_snapshot.rpc_id(GameConstants.SERVER_PEER_ID)


func _check_request_timeouts() -> void:
	var now: int = Time.get_ticks_msec()
	for request_id: int in _pending_requests.keys():
		if now >= _pending_requests[request_id]["deadline"]:
			var cmd_type: String = _pending_requests[request_id]["cmd_type"]
			_pending_requests.erase(request_id)
			_complete(request_id, cmd_type, _fail(GameConstants.ERR_TIMEOUT))


# --- Helpers ------------------------------------------------------------------

func _complete(request_id: int, cmd_type: String, result: Dictionary) -> void:
	_emit("command_completed", request_id, cmd_type, result)
	if not result.get("ok", false):
		_emit("command_rejected", request_id, cmd_type, str(result.get("code", GameConstants.ERR_INTERNAL)))
	_request_finished.emit(request_id, result)


func _fail(code: String, data: Dictionary = {}) -> Dictionary:
	return CommandTypes.make_result(false, code, data)


func _get_system(system_id: String) -> SimSystem:
	var root: SimulationRoot = get_simulation()
	return root.get_system(system_id) if root != null else null


## See NetworkManager._get_router() about siblings.
func _net() -> Node:
	return get_node_or_null("../NetworkManager")


func _is_authority() -> bool:
	return _net() == null or _net().call("is_authority")


func _is_networked_server() -> bool:
	return _net() != null and _net().call("is_networked_server")


func _emit(signal_name: StringName, ...arguments: Array) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.callv("emit_signal", [signal_name] + arguments)


func _log(level: String, message: String, context: Dictionary = {}) -> void:
	var logger: Node = get_node_or_null("/root/AppLogger")
	if logger != null:
		logger.call(level, "networking", message, context)
