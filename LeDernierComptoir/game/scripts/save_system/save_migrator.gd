class_name SaveMigrator
extends RefCounted
## Migration sur copie. Le gestionnaire vérifie le fichier avant toute conversion.


static func compute_checksum(systems_dict: Dictionary) -> String:
	# La relecture normalise les entiers JSON en flottants avant le tri des clés.
	var normalized: Variant = JSON.parse_string(JSON.stringify(systems_dict))
	return JSON.stringify(normalized, "", true).sha256_text()


static func migrate(data: Dictionary) -> Dictionary:
	var version: Variant = data.get("schema_version")
	if not (version is int or version is float) or not is_finite(version):
		return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	if version > GameConstants.SAVE_SCHEMA_VERSION:
		return CommandTypes.make_result(false, GameConstants.ERR_SAVE_TOO_RECENT)
	if version < GameConstants.MIN_SAVE_SCHEMA_VERSION or version != int(version):
		return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	var save: Dictionary = data.duplicate(true)
	if version == 1:
		save = _migrate_1_to_2(save)
	if not save.get("systems") is Dictionary or not save.get("rng", {}) is Dictionary:
		return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	for section: Variant in save.systems.values():
		if not section is Dictionary:
			return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	# Le checksum couvre les systèmes seulement. Valider le RNG avant de toucher au monde.
	for state: Variant in save.get("rng", {}).values():
		if not state is Dictionary:
			return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
		for key: String in ["seed", "state"]:
			if state.has(key) and (not state[key] is String or not state[key].is_valid_int()):
				return CommandTypes.make_result(false, GameConstants.ERR_SAVE_CORRUPTED)
	return CommandTypes.make_result(true, GameConstants.OK, {"save": save})


static func _migrate_1_to_2(data: Dictionary) -> Dictionary:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var loader: Node = tree.root.get_node("DataLoader")
	var logger: Node = tree.root.get_node("AppLogger")
	var balance: Dictionary = loader.get_economy_balance()
	if not data.get("stock", {}) is Dictionary or not data.get("upgrades", []) is Array \
			or not data.get("furniture", []) is Array:
		return {}
	for key: String in ["day", "cash", "reputation"]:
		if data.has(key) and not _is_number(data[key]):
			return {}
	var systems: Dictionary = {
		"day_cycle": {
			"day": int(data.get("day", 1)), "phase": GameConstants.PHASE_PREPARATION,
			"game_hour": balance.day_cycle.clock_start_hour,
			"day_duration_sec": balance.day_cycle.day_duration_sec,
		},
		"economy": {
			"cash": GameConstants.round_money(data.get("cash", balance.starting_cash)),
			"reputation": clampf(data.get("reputation", balance.initial_reputation),
					balance.reputation.min, balance.reputation.max),
			"debt": GameConstants.round_money(balance.starting_debt), "prices": {},
		},
	}
	if data.has("stock"):
		var reserve: Dictionary = {}
		for id: String in data.stock:
			if loader.get_product(id).is_empty():
				logger.warn("save_system", "Unknown legacy product", {"product_id": id})
			elif not _is_number(data.stock[id]) or data.stock[id] < 0:
				return {}
			else:
				reserve[id] = int(data.stock[id])
		systems["inventory"] = {"reserve": reserve, "shelves": {}, "batches": []}
	if data.has("upgrades"):
		var owned: Array[String] = []
		for id: Variant in data.upgrades:
			if not id is String or loader.get_upgrade(id).is_empty():
				logger.warn("save_system", "Unknown legacy upgrade", {"upgrade_id": id})
			elif not owned.has(id):
				owned.append(id)
		systems["upgrades"] = {"owned": owned}
	if data.has("furniture"):
		var furniture: Array[Dictionary] = []
		for entry: Variant in data.furniture:
			if not entry is Dictionary or not entry.get("id") is String \
					or not _is_number(entry.get("x")) or not _is_number(entry.get("z")) \
					or not _is_number(entry.get("rot_deg", 0)):
				return {}
			var definition: Dictionary = loader.get_furniture(entry.id)
			if definition.is_empty():
				logger.warn("save_system", "Unknown legacy furniture", {"furniture_id": entry.id})
				continue
			var rotation: int = posmod(roundi(float(entry.get("rot_deg", 0)) / 90.0), 4)
			var size: Vector2i = Vector2i(definition.grid_w, definition.grid_h)
			size = GameConstants.get_footprint(Vector2i.ZERO, size, rotation).size
			var center: Vector3 = Vector3(entry.x, 0, entry.z)
			var half: Vector3 = Vector3(size.x, 0, size.y) * GameConstants.CELL_SIZE * 0.5
			var cell: Vector2i = GameConstants.world_to_cell(center - half + Vector3(0.01, 0, 0.01))
			furniture.append({"uid": "furn_%d" % (furniture.size() + 1), "furniture_id": entry.id,
					"cell": GameConstants.cell_to_key(cell), "rotation": rotation})
		systems["construction"] = {"furniture": furniture}
	return {
		"schema_version": 2, "game_version": ProjectSettings.get_setting("application/config/version"),
		"saved_at": data.get("saved_at", ""), "systems": systems, "rng": {},
		"checksum": compute_checksum(systems),
	}


static func _is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value)
