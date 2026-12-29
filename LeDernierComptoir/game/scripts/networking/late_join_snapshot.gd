class_name LateJoinSnapshot
extends RefCounted
## Full world state sent to a joining or reconnecting client (NETWORKING.md §6.1).
##
## Uses WorldSerializer, the save game code, when it is present; otherwise asks
## every system directly. RNG states never leave the server.

const WORLD_SERIALIZER_PATH: String = "res://scripts/save_system/world_serializer.gd"
const CHUNK_SIZE: int = 16 * 1024
## Limit on the uncompressed size, checked before any allocation.
const MAX_RAW_SIZE: int = 4 * 1024 * 1024
## Incompressible data plus a safety margin.
const MAX_CHUNKS: int = 2 * MAX_RAW_SIZE / CHUNK_SIZE


## Keys: protocol_version, revision, systems, players, runtime, and meta (what
## WorldSerializer returned besides "systems").
## runtime.systems holds what a save omits, for systems exposing the optional
## get_runtime_state() / apply_runtime_state(state) pair.
static func build(root: SimulationRoot, revision: int) -> Dictionary:
	var meta: Dictionary = {}
	var systems: Dictionary = {}
	var serializer: GDScript = _load_serializer()
	if serializer != null:
		var state: Dictionary = serializer.call("serialize", root)
		systems = state.get("systems", {})
		meta = state.duplicate()
		for private_key: String in ["systems", "rng", "checksum"]:
			meta.erase(private_key)
	var runtime_systems: Dictionary = {}
	for system: SimSystem in root.get_systems():
		var system_id: String = system.get_system_id()
		if serializer == null:
			systems[system_id] = system.to_save_dict().duplicate(true)
		if system.has_method("get_runtime_state"):
			runtime_systems[system_id] = system.call("get_runtime_state")
	var router: Node = _get_service(root, "CommandRouter")
	var network: Node = _get_service(root, "NetworkManager")
	var players: Array = []
	var npcs: Dictionary = {}
	if network != null:
		players = network.call("get_players")
		npcs = network.call("get_transform_sync").call("get_npc_snapshot")
	return {
		"protocol_version": GameConstants.PROTOCOL_VERSION,
		"revision": revision,
		"systems": systems,
		"players": players,
		"runtime": {
			"systems": runtime_systems,
			"npcs": npcs,
			# Informative: lock changes are not replicated, only refusals are.
			"locks": router.call("get_lock_table").call("to_dict") if router != null else {},
		},
		"meta": meta,
	}


static func is_valid(snapshot: Dictionary) -> bool:
	if snapshot.get("protocol_version") != GameConstants.PROTOCOL_VERSION:
		return false
	if not snapshot.get("revision") is int or snapshot["revision"] < 0:
		return false
	if not snapshot.get("runtime", {}) is Dictionary or not snapshot.get("meta", {}) is Dictionary:
		return false
	if not snapshot.get("systems") is Dictionary:
		return false
	var systems: Dictionary = snapshot["systems"]
	for system_id: Variant in systems:
		if not system_id is String or not systems[system_id] is Dictionary:
			return false
	return true


## Checks everything first, then replaces the whole state in one call without
## yielding. Returns false, with nothing changed, when the snapshot is invalid.
static func apply(root: SimulationRoot, snapshot: Dictionary) -> bool:
	if root == null or not is_valid(snapshot):
		return false
	var systems: Dictionary = snapshot["systems"]
	var serializer: GDScript = _load_serializer()
	if serializer != null:
		var state: Dictionary = snapshot.get("meta", {}).duplicate(true)
		state["systems"] = systems
		serializer.call("deserialize", root, state)
	else:
		for system: SimSystem in root.get_systems():
			var system_id: String = system.get_system_id()
			if systems.has(system_id):
				system.from_save_dict(systems[system_id].duplicate(true))
	var runtime: Dictionary = snapshot.get("runtime", {})
	var runtime_systems: Dictionary = runtime.get("systems", {})
	for system: SimSystem in root.get_systems():
		var runtime_state: Variant = runtime_systems.get(system.get_system_id())
		if runtime_state is Dictionary and system.has_method("apply_runtime_state"):
			system.call("apply_runtime_state", runtime_state)
	root.set_started(true)
	var revision: int = snapshot["revision"]
	var network: Node = _get_service(root, "NetworkManager")
	if network != null:
		network.call("get_transform_sync").call("apply_npc_snapshot", runtime.get("npcs", {}))
	var router: Node = _get_service(root, "CommandRouter")
	if router != null:
		router.call("set_revision", revision)
	# from_save_dict() is silent: this is what makes the UI and the world rebuild.
	var bus: Node = _get_service(root, "EventBus")
	if bus != null:
		bus.emit_signal("snapshot_applied", revision)
	return true


static func to_chunks(snapshot: Dictionary) -> Array[PackedByteArray]:
	var encoded: Dictionary = encode(snapshot)
	return encoded["chunks"]


## {"chunks": Array[PackedByteArray], "raw_size": int}. No chunk when the
## snapshot exceeds MAX_RAW_SIZE.
static func encode(snapshot: Dictionary) -> Dictionary:
	var chunks: Array[PackedByteArray] = []
	var raw: PackedByteArray = var_to_bytes(snapshot)
	if raw.size() <= MAX_RAW_SIZE:
		var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
		for offset: int in range(0, packed.size(), CHUNK_SIZE):
			chunks.append(packed.slice(offset, offset + CHUNK_SIZE))
	return {"chunks": chunks, "raw_size": raw.size()}


## Inverse of to_chunks(). Returns {} when anything is wrong.
static func from_chunks(chunks: Array[PackedByteArray], raw_size: int) -> Dictionary:
	if raw_size <= 0 or raw_size > MAX_RAW_SIZE or chunks.is_empty() or chunks.size() > MAX_CHUNKS:
		return {}
	var packed: PackedByteArray = PackedByteArray()
	for chunk: PackedByteArray in chunks:
		packed.append_array(chunk)
	var raw: PackedByteArray = packed.decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return {}
	# Never bytes_to_var_with_objects(): it would run code sent by the network.
	var value: Variant = bytes_to_var(raw)
	if not value is Dictionary or not is_valid(value):
		return {}
	return value


static func _load_serializer() -> GDScript:
	if not ResourceLoader.exists(WORLD_SERIALIZER_PATH):
		return null
	return load(WORLD_SERIALIZER_PATH) as GDScript


static func _get_service(root: Node, service_name: String) -> Node:
	return root.get_node_or_null("/root/" + service_name) if root.is_inside_tree() else null
