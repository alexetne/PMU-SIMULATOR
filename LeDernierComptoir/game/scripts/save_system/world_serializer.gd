class_name WorldSerializer
extends RefCounted
## Le disque et les arrivées en cours de partie utilisent le même instantané.


static func serialize(root: SimulationRoot) -> Dictionary:
	var systems: Dictionary = {}
	for system: SimSystem in root.get_systems():
		systems[system.get_system_id()] = system.to_save_dict().duplicate(true)
	var rng: Dictionary = root.get_all_rng_states().duplicate(true)
	for state: Dictionary in rng.values():
		for key: String in ["seed", "state"]:
			if state.has(key):
				state[key] = str(state[key])
	return {
		"schema_version": GameConstants.SAVE_SCHEMA_VERSION,
		"game_version": ProjectSettings.get_setting("application/config/version"),
		"saved_at": Time.get_datetime_string_from_system(true),
		"systems": systems, "rng": rng, "checksum": SaveMigrator.compute_checksum(systems),
	}


static func deserialize(root: SimulationRoot, state: Dictionary) -> void:
	var systems: Dictionary = state.get("systems", {})
	# Réinitialiser même les systèmes absents d'une ancienne sauvegarde.
	for system: SimSystem in root.get_systems():
		system.setup()
		var id: String = system.get_system_id()
		if systems.has(id):
			system.from_save_dict(systems[id].duplicate(true))
	var rng: Dictionary = state.get("rng", {}).duplicate(true)
	for entry: Dictionary in rng.values():
		for key: String in ["seed", "state"]:
			if entry.has(key):
				entry[key] = str(entry[key]).to_int()
	root.restore_all_rng_states(rng)
