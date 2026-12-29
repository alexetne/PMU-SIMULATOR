extends Node
## Autoload SaveManager. Une sauvegarde de secours valide survit à un échec d'écriture.

var _save_dir: String = "user://saves"
var _slot_pattern: RegEx = RegEx.create_from_string("^[a-z0-9_-]{1,32}\\z")


func set_save_dir(path: String) -> void:
	_save_dir = path


func get_save_dir() -> String:
	return _save_dir


func _simulation(node: Node) -> SimulationRoot:
	if node is SimulationRoot:
		return node
	for child: Node in node.get_children():
		var found: SimulationRoot = _simulation(child)
		if found != null:
			return found
	return null


func save_game(slot: String) -> Dictionary:
	return save_world(slot, _simulation(get_tree().root))


func load_game(slot: String) -> Dictionary:
	return load_world(slot, _simulation(get_tree().root))


func save_world(slot: String, root: SimulationRoot) -> Dictionary:
	var bus: Node = get_node("/root/EventBus")
	bus.save_started.emit(slot)
	if _slot_pattern.search(slot) == null:
		return _failure(slot, GameConstants.ERR_INVALID_PAYLOAD, true)
	if root == null:
		return _failure(slot, GameConstants.ERR_WRONG_STATE, true)
	if not root.is_authority():
		return _failure(slot, GameConstants.ERR_UNAUTHORIZED, true)
	var path: String = _save_dir.path_join(slot + ".json")
	var previous: Dictionary = _read(path)
	if previous.code in [GameConstants.ERR_SAVE_TOO_RECENT, GameConstants.ERR_IO]:
		return _failure(slot, previous.code, true)
	if not _write(path, WorldSerializer.serialize(root), previous.ok):
		return _failure(slot, GameConstants.ERR_IO, true)
	bus.save_completed.emit(slot, path)
	return CommandTypes.make_result(true, GameConstants.OK, {"slot": slot, "path": path})


func load_world(slot: String, root: SimulationRoot) -> Dictionary:
	var bus: Node = get_node("/root/EventBus")
	bus.load_started.emit(slot)
	if _slot_pattern.search(slot) == null:
		return _failure(slot, GameConstants.ERR_INVALID_PAYLOAD, false)
	if root != null and not root.is_authority():
		return _failure(slot, GameConstants.ERR_UNAUTHORIZED, false)
	var path: String = _save_dir.path_join(slot + ".json")
	var result: Dictionary = _read_with_backup(path)
	if not result.ok:
		return _failure(slot, result.code, false)
	var state: Dictionary = result.data.save
	if result.data.version < GameConstants.SAVE_SCHEMA_VERSION:
		# Si le fichier lu était déjà le secours, ne jamais le remplacer par le primaire corrompu.
		if not _write(path, state, not result.data.backup):
			return _failure(slot, GameConstants.ERR_IO, false)
		bus.save_migrated.emit(result.data.version, GameConstants.SAVE_SCHEMA_VERSION)
	if root != null:
		WorldSerializer.deserialize(root, state)
		root.set_started(true)
	bus.load_completed.emit(slot, int(state.systems.get("day_cycle", {}).get("day", 1)))
	return CommandTypes.make_result(true, GameConstants.OK, {
		"state": state, "slot": slot, "backup": result.data.backup,
	})


func _failure(slot: String, code: String, saving: bool) -> Dictionary:
	var bus: Node = get_node("/root/EventBus")
	if saving:
		bus.save_failed.emit(slot, code)
	else:
		bus.load_failed.emit(slot, code)
	if code == GameConstants.ERR_IO:
		get_node("/root/AppLogger").error("save_system", "Save I/O failed", {"slot": slot})
	return CommandTypes.make_result(false, code)


func _read(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		var code: String = GameConstants.ERR_IO if FileAccess.file_exists(path) else GameConstants.ERR_NOT_FOUND
		return CommandTypes.make_result(false, code)
	var json: JSON = JSON.new()
	var error: Error = json.parse(file.get_as_text())
	file.close()
	if error != OK or not json.data is Dictionary:
		return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	var data: Dictionary = json.data
	if data.get("schema_version") == GameConstants.SAVE_SCHEMA_VERSION:
		if not data.get("systems") is Dictionary or not data.get("checksum") is String \
				or data.checksum != SaveMigrator.compute_checksum(data.systems):
			return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	var result: Dictionary = SaveMigrator.migrate(data)
	if result.ok:
		result.data.version = int(data.schema_version)
	return result


func _read_with_backup(path: String) -> Dictionary:
	var result: Dictionary = _read(path)
	if result.ok:
		result.data.backup = false
	elif result.code != GameConstants.ERR_SAVE_TOO_RECENT and FileAccess.file_exists(path + ".bak"):
		result = _read(path + ".bak")
		if result.ok:
			result.data.backup = true
	return result


func _write(path: String, state: Dictionary, rotate: bool) -> bool:
	var directory: String = ProjectSettings.globalize_path(_save_dir)
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	var target: String = ProjectSettings.globalize_path(path)
	var temp: String = target + ".tmp"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(state))
	file.flush()
	var written: bool = file.get_error() == OK
	file.close()
	if not written or not _read(temp).ok:
		DirAccess.remove_absolute(temp)
		return false
	if rotate and DirAccess.rename_absolute(target, target + ".bak") != OK:
		DirAccess.remove_absolute(temp)
		return false
	if DirAccess.rename_absolute(temp, target) != OK:
		if rotate:
			DirAccess.rename_absolute(target + ".bak", target)
		DirAccess.remove_absolute(temp)
		return false
	return true


func list_saves() -> Array[Dictionary]:
	var saves: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(_save_dir)
	if dir == null:
		return saves
	var slots: Dictionary = {}
	for file: String in dir.get_files():
		if file.ends_with(".json") or file.ends_with(".json.bak"):
			var slot: String = file.trim_suffix(".bak").trim_suffix(".json")
			if _slot_pattern.search(slot) != null:
				slots[slot] = true
	for slot: String in slots:
		var result: Dictionary = _read_with_backup(_save_dir.path_join(slot + ".json"))
		if not result.ok:
			continue
		var state: Dictionary = result.data.save
		saves.append({
			"slot": slot, "saved_at": state.get("saved_at", ""), "schema_version": result.data.version,
			"day": int(state.systems.get("day_cycle", {}).get("day", 1)),
			"cash": GameConstants.round_money(state.systems.get("economy", {}).get("cash", 0.0)),
		})
	return saves


func delete_save(slot: String) -> Dictionary:
	if _slot_pattern.search(slot) == null:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	var path: String = ProjectSettings.globalize_path(_save_dir.path_join(slot + ".json"))
	var deleted: bool = false
	for suffix: String in [".tmp", ".bak", ""]:
		if FileAccess.file_exists(path + suffix):
			if DirAccess.remove_absolute(path + suffix) != OK:
				return CommandTypes.make_result(false, GameConstants.ERR_IO)
			deleted = true
	return CommandTypes.make_result(deleted, GameConstants.OK if deleted else GameConstants.ERR_NOT_FOUND)
