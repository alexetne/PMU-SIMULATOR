extends SceneTree
## T4-01 — Sauvegarde v2, migration v1, corruption, RNG 64 bits et noms d'emplacement.

var _passed: int = 0
var _failures: Array[String] = []
var _anomalies: Array[String] = []
var _sim: SimulationRoot
var _bus: Node
var _data: Node
var _router: Node


func _setup(slug: String) -> void:
	await process_frame
	_bus = root.get_node("EventBus")
	_data = root.get_node("DataLoader")
	_router = root.get_node("CommandRouter")
	root.get_node("SaveManager").set_save_dir("/tmp/ldc_qa_%s_%d" % [slug, OS.get_process_id()])


func _new_game() -> void:
	if _sim != null:
		_sim.free()
	_router.reset_state()
	_sim = SimulationRoot.new()
	root.add_child(_sim)
	_sim.set_physics_process(false)
	_sim.attach_all_systems()
	_sim.start_new_game()
	_seed(20260117)
	_sim.get_system("players").register_player(1, "QA")


func _seed(value: int) -> void:
	for system: SimSystem in _sim.get_systems():
		if not system.get_rng_state().is_empty():
			var rng := RandomNumberGenerator.new()
			rng.seed = value
			system.restore_rng_state({"seed": str(rng.seed), "state": str(rng.state)})


func _section(title: String, body: Callable) -> void:
	_new_game()
	var before: int = _failures.size()
	var count: int = _passed
	await body.call()
	print("%s  %s (%d vérifications)" % ["ok  " if _failures.size() == before else "FAIL", title,
			_passed - count + _failures.size() - before])


func _check(condition: bool, label: String, detail: Variant = "") -> bool:
	if condition:
		_passed += 1
	else:
		_failures.append(label)
		print("    FAIL: %s %s" % [label, detail])
	return condition


## Comportement douteux sans règle écrite qui le contredise : signalé, jamais masqué.
func _anomaly(is_present: bool, label: String, detail: Variant = "") -> void:
	if is_present:
		_anomalies.append(label)
		print("    ANOMALIE: %s %s" % [label, detail])


func _near(actual: float, expected: float, label: String, tolerance: float = 0.0001) -> void:
	_check(is_finite(actual) and absf(actual - expected) <= tolerance, label, "(attendu %s, obtenu %s)" % [expected, actual])


func _code(result: Dictionary, expected: String, label: String) -> bool:
	return _check(result.get("code") == expected and result.get("ok") == (expected == GameConstants.OK), label,
			"(attendu %s, obtenu %s)" % [expected, result])


func _cmd(cmd: String, payload: Dictionary = {}, peer: int = 1) -> Dictionary:
	return _router.execute(peer, cmd, payload)


func _goto(position: Vector3, peer: int = 1) -> void:
	_sim.get_system("players").set_player_transform(peer, position, 0.0, 0.0)


func _finish(name: String) -> void:
	if _sim != null:
		_sim.free()
	print("%s: %d réussies, %d échouées, %d anomalies" % [name, _passed, _failures.size(), _anomalies.size()])
	for label: String in _failures:
		print("  ÉCHEC " + label)
	_remove_tree(root.get_node("SaveManager").get_save_dir())
	if _failures.is_empty():
		print("TEST_OK " + name)
	quit(0 if _failures.is_empty() else 1)


func _remove_tree(path: String) -> void:
	if not path.begins_with("/tmp/ldc_qa_") or not DirAccess.dir_exists_absolute(path):
		return
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


var _saver: Node
var _dir: String


func _initialize() -> void:
	await _setup("save")
	_saver = root.get_node("SaveManager")
	_dir = _saver.get_save_dir()
	await _section("aller-retour des 14 systèmes", _test_round_trip)
	await _section("partie reprise en plein service", _test_resume_mid_service)
	await _section("RNG 64 bits à travers JSON", _test_rng_precision)
	await _section("migration v1 -> v2", _test_migration)
	await _section("migrations invalides", _test_bad_migrations)
	await _section("version de schéma textuelle", _test_text_version)
	await _section("corruption et secours .bak", _test_corruption)
	await _section("écriture atomique et rotation", _test_rotation)
	await _section("sauvegarde trop récente", _test_too_recent)
	await _section("noms d'emplacement", _test_slots)
	await _section("liste et suppression", _test_listing)
	await _section("joueurs fantômes après rechargement", _test_ghost_players)
	_finish("test_save_and_migration")


func _path(slot: String, suffix: String = "") -> String:
	return _dir.path_join(slot + ".json" + suffix)


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(_dir)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _state_of(system_id: String) -> Dictionary:
	return JSON.parse_string(JSON.stringify(_sim.get_system(system_id).to_save_dict(), "", true, true))


## Chemin de la première différence, "" si les états sont identiques. JSON.stringify
## garde 14 chiffres : les nombres sont comparés à un milliardième près.
func _difference(a: Variant, b: Variant, path: String = "") -> String:
	if a is float and b is float:
		return "" if absf(a - b) <= 1e-9 * maxf(1.0, absf(a)) else "%s : %s -> %s" % [path, a, b]
	if typeof(a) != typeof(b):
		return "%s : type %s -> %s" % [path, type_string(typeof(a)), type_string(typeof(b))]
	if a is Dictionary:
		for key: Variant in a.keys() + b.keys():
			if not a.has(key) or not b.has(key):
				return "%s/%s : présent d'un seul côté" % [path, key]
			var found: String = _difference(a[key], b[key], "%s/%s" % [path, key])
			if found != "":
				return found
		return ""
	if a is Array:
		if a.size() != b.size():
			return "%s : %d -> %d éléments" % [path, a.size(), b.size()]
		for index: int in a.size():
			var found: String = _difference(a[index], b[index], "%s[%d]" % [path, index])
			if found != "":
				return found
		return ""
	return "" if a == b else "%s : %s -> %s" % [path, a, b]


func _is_all_finite(value: Variant) -> bool:
	if value is Dictionary:
		return value.values().all(_is_all_finite)
	if value is Array:
		return value.all(_is_all_finite)
	return not value is float or is_finite(value)


func _run(seconds: float) -> void:
	for i: int in int(seconds * 10.0):
		_sim.step_fixed(0.1)


## Touche chacun des 14 systèmes pour qu'aucun ne soit à sa valeur par défaut.
func _build_rich_world() -> void:
	var eco: EconomySystem = _sim.get_system("economy")
	eco.credit(6000.0, "gift")
	eco.pay_debt(800.0)
	eco.set_price("espresso_vallee", 2.7)
	for id: String in ["log_etageres_reserve", "log_accord_livreurs", "svc_moulin_regle", "staff_petite_annonce_menage", "staff_petite_annonce_barista", "reno_comptoir_cire", "reno_terrasse"]:
		_code(_cmd("buy_upgrade", {"upgrade_id": id}), GameConstants.OK, "achat " + id)
	_code(_cmd("place_furniture", {"furniture_id": "terrace_table", "cell_x": 6, "cell_z": 13, "rotation": 0}), GameConstants.OK, "table de terrasse")
	_code(_cmd("renovate_surface", {"surface_id": "floor", "style_id": "floor_checkered"}), GameConstants.OK, "damier")
	_code(_cmd("move_furniture", {"furniture_uid": "chair_8", "cell_x": -7, "cell_z": 4, "rotation": 3}), GameConstants.OK, "chaise déplacée")
	_code(_cmd("hire_employee", {"role": "cleaner"}), GameConstants.OK, "embauche")
	_code(_cmd("order_supplier", {"supplier_id": "torrefaction_vallee", "items": {"limonade_petillante": 2}}), GameConstants.OK, "commande 1")
	_code(_cmd("set_reorder_threshold", {"product_id": "limonade_petillante", "threshold": 7}), GameConstants.OK, "seuil")
	_code(_cmd("read_letter", {"letter_id": "letter_1"}), GameConstants.OK, "lettre lue")
	_code(_cmd("open_bar"), GameConstants.OK, "ouverture")
	_run(90.0)
	_code(_cmd("order_supplier", {"supplier_id": "messageries_loirette", "items": {"sucette_fanfare": 2}}), GameConstants.OK, "commande 2")
	_sim.get_system("events").trigger_event("village_festival")
	_bus.customer_served.emit("cust_test", "espresso_vallee", 1)
	_sim.get_system("maintenance").break_down("tap_dispenser_1")
	_sim.get_system("maintenance").add_dirt_spot("floor", Vector3(1.25, 0, 1.25))
	_sim.get_system("narrative").change_relationship("luc", 12.5)
	_sim.get_system("inventory").spawn_item({"kind": "drink", "product_id": "espresso_vallee", "position": Vector3(-1.2, 1.05, -2.6)})
	_goto(Vector3(-1.25, 0, -4.25))
	_code(_cmd("interact_station", {"station_id": "tobacco_counter_1", "action": "take", "product_id": "loterie_du_clocher", "quantity": 1}), GameConstants.OK, "article en main")
	_run(5.0)


func _test_round_trip() -> void:
	_build_rich_world()
	_check(_sim.get_systems().size() == 14, "14 systèmes")
	_check(not _sim.get_system("customers").get_customers().is_empty(), "des clients sont présents au moment de sauver")
	var before: Dictionary = {}
	for system: SimSystem in _sim.get_systems():
		before[system.get_system_id()] = _state_of(system.get_system_id())
	_check(_saver.save_world("rich", _sim).ok, "sauvegarde")
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("rich")))
	_check(file.schema_version == 2 and file.systems.size() == 14 and file.checksum is String, "schéma 2, 14 sections, somme de contrôle")
	_check(_is_all_finite(file), "aucun NaN ni infini dans le fichier")
	var fresh: Dictionary = {}
	_new_game()
	for system: SimSystem in _sim.get_systems():
		fresh[system.get_system_id()] = _state_of(system.get_system_id())
	_check(_saver.load_world("rich", _sim).ok, "chargement dans un monde neuf")
	for id: String in before:
		_check(_difference(before[id], fresh[id]) != "", "le système %s avait bien changé avant la sauvegarde" % id)
		var found: String = _difference(before[id], _state_of(id))
		_check(found == "", "aller-retour identique : " + id, found)


func _test_resume_mid_service() -> void:
	_build_rich_world()
	_check(_saver.save_world("mid", _sim).ok, "sauvegarde en plein service")
	_new_game()
	_check(_saver.load_world("mid", _sim).ok, "reprise")
	var players: SimSystem = _sim.get_system("players")
	_check(players.get_held_item(1).get("product_id") == "loterie_du_clocher", "article toujours en main", players.get_held_item(1))
	_check(_sim.get_system("maintenance").get_stations_state().tap_dispenser_1.broken, "tireuse toujours en panne")
	_check(_sim.get_system("construction").get_furniture_by_uid("chair_8").cell == Vector2i(-7, 4), "chaise toujours déplacée")
	_check(_sim.get_system("events").is_event_active("village_festival"), "festival toujours en cours")
	_check(_sim.get_system("suppliers").get_pending_orders().size() == 1, "commande en cours conservée")
	var customers: CustomerSystem = _sim.get_system("customers")
	var ids: Array = customers.get_customers().map(func(c: Dictionary) -> String: return c.customer_id)
	_run(200.0)
	_check(_sim.get_system("suppliers").get_pending_orders().is_empty(), "commande livrée après la reprise")
	for id: String in ids:
		_check(customers.get_customer(id).is_empty(), "client %s mené jusqu'à son départ après la reprise" % id)
	# Aucune réservation ne reste accrochée à un client parti.
	var inventory: InventorySystem = _sim.get_system("inventory")
	for key: String in inventory._reservations:
		var owner: String = key.get_slice("_", 0) + "_" + key.get_slice("_", 1)
		_check(not key.begins_with("cust_") or not customers.get_customer(owner).is_empty(), "pas de réservation orpheline " + key)


func _test_rng_precision() -> void:
	# Valeurs impossibles à représenter dans un flottant JSON.
	var values: Array[int] = [9007199254740993, -9007199254740995, 9223372036854775807, -9223372036854775807]
	for value: int in values:
		for system: SimSystem in _sim.get_systems():
			if not system.get_rng_state().is_empty():
				system.restore_rng_state({"seed": str(value), "state": str(value)})
		_check(_saver.save_world("rng64", _sim).ok, "sauvegarde RNG %d" % value)
		var expected: Dictionary = _sim.get_all_rng_states().duplicate(true)
		_check(expected.size() >= 5, "cinq systèmes aléatoires au moins", expected.keys())
		_seed(3)
		_check(_saver.load_world("rng64", _sim).ok, "chargement RNG")
		var restored: Dictionary = _sim.get_all_rng_states()
		for id: String in expected:
			_check(str(restored[id].seed) == str(value) and str(restored[id].state) == str(expected[id].state), "RNG 64 bits exact : %s (%d)" % [id, value], restored[id])
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("rng64")))
	_check(raw.rng.values().all(func(state: Dictionary) -> bool: return state.seed is String and state.state is String), "graines écrites en texte")
	# Le tirage suivant est le même avant et après.
	_seed(424242)
	_saver.save_world("draw", _sim)
	var customers: CustomerSystem = _sim.get_system("customers")
	var draws: Array = [customers.rng.randi(), customers.rng.randf(), customers.rng.randi()]
	_saver.load_world("draw", _sim)
	_check([customers.rng.randi(), customers.rng.randf(), customers.rng.randi()] == draws, "même suite de tirages après rechargement")


func _legacy() -> Dictionary:
	return {
		"schema_version": 1, "saved_at": "2025-01-01T00:00:00", "day": 4, "cash": 812.345, "reputation": 41.5,
		"stock": {"espresso_vallee": 33, "croissant_fournil": 7, "produit_disparu": 5},
		"upgrades": ["svc_moulin_regle", "amelioration_disparue", "svc_moulin_regle"],
		"furniture": [
			{"id": "shelf_unit", "x": 5.75, "z": -3.0, "rot_deg": 270},
			{"id": "bistro_table", "x": 3.5, "z": 1.5, "rot_deg": 0},
			{"id": "bistro_chair", "x": 2.75, "z": 1.25, "rot_deg": 90.0},
			{"id": "wall_tv", "x": 4.5, "z": -4.75, "rot_deg": -360},
			{"id": "meuble_disparu", "x": 0.0, "z": 0.0, "rot_deg": 0},
		],
	}


func _test_migration() -> void:
	var source: Dictionary = _legacy()
	_write_text(_path("old"), JSON.stringify(source))
	var migrated: Array = []
	var listener: Callable = func(from: int, to: int) -> void: migrated.append([from, to])
	_bus.save_migrated.connect(listener)
	var logger: Node = root.get_node("AppLogger")
	logger.clear_recent_logs()
	var result: Dictionary = _saver.load_world("old", _sim)
	_bus.save_migrated.disconnect(listener)
	_code(result, GameConstants.OK, "chargement d'une sauvegarde v1")
	_check(migrated == [[1, 2]], "save_migrated(1, 2) émis", migrated)
	var warnings: Array = logger.get_recent_logs(50).filter(func(entry: Dictionary) -> bool: return entry.level == "warn" and entry.module == "save_system")
	_check(warnings.size() == 3, "un avertissement par identifiant inconnu (produit, amélioration, meuble)", warnings.map(func(entry: Dictionary) -> String: return entry.message))
	_check(_sim.get_system("day_cycle").get_day() == 4 and _sim.get_system("day_cycle").get_phase() == "preparation", "jour 4, en préparation")
	_near(_sim.get_system("economy").get_cash(), GameConstants.round_money(812.345), "caisse arrondie au centime")
	_near(_sim.get_system("economy").get_reputation(), 41.5, "réputation")
	_near(_sim.get_system("economy").get_debt(), 3000.0, "dette par défaut")
	var inventory: InventorySystem = _sim.get_system("inventory")
	_check(inventory.get_quantity("espresso_vallee", "reserve") == 33 and inventory.get_quantity("espresso_vallee", "shelf") == 0, "tout l'ancien stock va en réserve")
	_check(inventory.get_quantity("croissant_fournil", "reserve") == 7, "croissants en réserve")
	_check(inventory.get_total("grand_creme") == 0, "produit absent de la v1 : aucun stock inventé", inventory.get_total("grand_creme"))
	_check(_sim.get_system("upgrades").get_owned_upgrades() == ["svc_moulin_regle"], "amélioration connue gardée une seule fois")
	var furniture: Dictionary = {}
	for entry: Dictionary in _sim.get_system("construction").get_furniture_list():
		furniture[entry.furniture_id] = entry
	_check(furniture.size() == 4, "quatre meubles connus", furniture.keys())
	_check(furniture.shelf_unit.cell == Vector2i(11, -7) and furniture.shelf_unit.rotation == 3, "étagère : centre -> coin, 270° -> 3 quarts de tour", furniture.shelf_unit)
	_check(furniture.bistro_table.cell == Vector2i(6, 2) and furniture.bistro_table.rotation == 0, "table : centre -> coin", furniture.bistro_table)
	_check(furniture.bistro_chair.cell == Vector2i(5, 2) and furniture.bistro_chair.rotation == 1, "chaise : 90° -> 1", furniture.bistro_chair)
	_check(furniture.wall_tv.cell == Vector2i(8, -10) and furniture.wall_tv.rotation == 0, "télévision : -360° -> 0", furniture.wall_tv)
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("old")))
	_check(file.schema_version == 2 and file.checksum == SaveMigrator.compute_checksum(file.systems), "fichier réécrit en v2 avec une somme valide")
	var backup: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("old", ".bak")))
	_check(backup.schema_version == 1 and backup.cash == 812.345, "l'original v1 reste dans le .bak")
	_code(_cmd("open_bar"), GameConstants.OK, "le monde migré est jouable")
	_run(120.0)
	_check(is_finite(_sim.get_system("economy").get_cash()) and _sim.get_system("day_cycle").get_game_hour() > 8.0, "deux minutes jouées après migration")
	# La migration ne doit pas modifier son entrée.
	var copy: Dictionary = source.duplicate(true)
	SaveMigrator.migrate(source)
	_check(source == copy, "migration sur copie")
	_new_game()
	_write_text(_path("tiny"), JSON.stringify({"schema_version": 1}))
	_code(_saver.load_world("tiny", _sim), GameConstants.OK, "v1 minimale : valeurs par défaut")
	_near(_sim.get_system("economy").get_cash(), 450.0, "caisse par défaut")


func _test_bad_migrations() -> void:
	for row: Array in [
		[{"stock": []}, "stock de mauvais type"], [{"stock": {"espresso_vallee": -4}}, "stock négatif"],
		[{"stock": {"espresso_vallee": "beaucoup"}}, "quantité textuelle"], [{"cash": "riche"}, "caisse textuelle"],
		[{"day": null}, "jour nul"], [{"furniture": [{"id": "bistro_chair"}]}, "meuble sans position"],
		[{"furniture": [3]}, "meuble qui n'est pas un objet"], [{"upgrades": {}}, "améliorations de mauvais type"],
	]:
		var data: Dictionary = _legacy().merged(row[0], true)
		_write_text(_path("bad"), JSON.stringify(data))
		var cash: float = _sim.get_system("economy").get_cash()
		_code(_saver.load_world("bad", _sim), GameConstants.ERR_SAVE_CORRUPTED, "refusé : " + row[1])
		_check(_sim.get_system("economy").get_cash() == cash, "monde intact après refus : " + row[1])
	for version: Variant in [0, -1, 1.5, null]:
		_write_text(_path("bad"), JSON.stringify({"schema_version": version, "systems": {}}))
		_code(_saver.load_world("bad", _sim), GameConstants.ERR_SAVE_CORRUPTED, "version %s refusée" % str(version))


## SaveManager._read compare schema_version à un entier avant d'en vérifier le type.
func _test_text_version() -> void:
	_clear_dir()
	_saver.save_world("valide", _sim)
	_write_text(_path("texte"), JSON.stringify({"schema_version": "2", "systems": {}}))
	var result: Dictionary = _saver.load_world("texte", _sim)
	_check(result.get("code") == GameConstants.ERR_SAVE_CORRUPTED, "BUG version textuelle : schema_version \"2\" donne ERR_SAVE_CORRUPTED", result)
	var saves: Array = _saver.list_saves()
	_check(saves.any(func(entry: Dictionary) -> bool: return entry.slot == "valide"), "BUG version textuelle : un seul fichier mal formé ne masque pas les autres sauvegardes", saves)


func _test_corruption() -> void:
	var eco: EconomySystem = _sim.get_system("economy")
	_saver.save_world("safe", _sim)
	eco.credit(100.0, "gift")
	_saver.save_world("safe", _sim)
	_check(FileAccess.file_exists(_path("safe", ".bak")), "la première version devient .bak")
	var good: String = FileAccess.get_file_as_string(_path("safe"))
	for row: Array in [
		["{ tronq", "JSON tronqué"], ["", "fichier vide"], ["[1, 2]", "racine non objet"],
		[good.replace("550", "999999"), "montant falsifié sans mettre à jour la somme"],
		[good.left(good.length() / 2), "moitié du fichier"],
	]:
		_write_text(_path("safe"), row[0])
		eco.credit(7.0, "gift")
		var result: Dictionary = _saver.load_world("safe", _sim)
		_code(result, GameConstants.OK, "secours utilisé : " + row[1])
		_check(result.data.get("backup", false), "le secours est signalé : " + row[1])
		_near(eco.get_cash(), 450.0, "valeur du secours restaurée : " + row[1])
	_write_text(_path("safe"), "cassé")
	_saver.save_world("safe", _sim)
	_code(_saver.load_world("safe", _sim), GameConstants.OK, "une nouvelle sauvegarde répare le primaire")
	var backup: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("safe", ".bak")))
	_check(backup != null and backup.get("schema_version") == 2, "le primaire corrompu n'écrase jamais le .bak valide")
	_write_text(_path("safe"), "cassé")
	_write_text(_path("safe", ".bak"), "cassé aussi")
	eco.credit(33.0, "gift")
	var cash: float = eco.get_cash()
	_code(_saver.load_world("safe", _sim), GameConstants.ERR_SAVE_CORRUPTED, "primaire et secours corrompus")
	_near(eco.get_cash(), cash, "monde en mémoire intact")
	_code(_saver.load_world("absent", _sim), GameConstants.ERR_NOT_FOUND, "emplacement absent")
	# Une graine illisible doit être refusée avant de toucher au monde.
	_saver.save_world("rngbad", _sim)
	var state: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("rngbad")))
	state.rng.customers.seed = "abc"
	_write_text(_path("rngbad"), JSON.stringify(state))
	_code(_saver.load_world("rngbad", _sim), GameConstants.ERR_SAVE_CORRUPTED, "graine illisible refusée")


func _test_rotation() -> void:
	var eco: EconomySystem = _sim.get_system("economy")
	for i: int in 5:
		eco.credit(10.0, "gift")
		_check(_saver.save_world("rot", _sim).ok, "sauvegarde %d" % (i + 1))
	_check(not FileAccess.file_exists(_path("rot", ".tmp")), "aucun .tmp laissé")
	var current: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("rot")))
	var backup: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("rot", ".bak")))
	_near(current.systems.economy.cash, 500.0, "version courante")
	_near(backup.systems.economy.cash, 490.0, "le .bak est la version précédente")
	_sim.set_authority_override(0)
	_code(_saver.save_world("rot", _sim), GameConstants.ERR_UNAUTHORIZED, "un client ne sauvegarde pas")
	_code(_saver.load_world("rot", _sim), GameConstants.ERR_UNAUTHORIZED, "un client ne charge pas")


func _test_too_recent() -> void:
	_saver.save_world("future", _sim)
	_saver.save_world("future", _sim)
	var state: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path("future")))
	state.schema_version = 99
	var text: String = JSON.stringify(state)
	_write_text(_path("future"), text)
	_code(_saver.load_world("future", _sim), GameConstants.ERR_SAVE_TOO_RECENT, "schéma 99 refusé")
	_code(_saver.save_world("future", _sim), GameConstants.ERR_SAVE_TOO_RECENT, "une sauvegarde plus récente n'est pas écrasée")
	_check(FileAccess.get_file_as_string(_path("future")) == text, "fichier du futur intact")


func _test_slots() -> void:
	var outside: String = _dir.get_base_dir().path_join("bad.json")
	for slot: String in ["../bad", "..", "a/b", "a\\b", "/tmp/bad", "", "MAJ", "é", "a b", "a.json", "a\n", "x".repeat(33), "user://bad"]:
		_code(_saver.save_world(slot, _sim), GameConstants.ERR_INVALID_PAYLOAD, "écriture refusée : '%s'" % slot.c_escape())
		_code(_saver.load_world(slot, _sim), GameConstants.ERR_INVALID_PAYLOAD, "lecture refusée : '%s'" % slot.c_escape())
		_code(_saver.delete_save(slot), GameConstants.ERR_INVALID_PAYLOAD, "suppression refusée : '%s'" % slot.c_escape())
	_check(not FileAccess.file_exists(outside), "aucun fichier hors du dossier")
	_code(_cmd("save_game", {"slot": "../bad"}), GameConstants.ERR_INVALID_PAYLOAD, "traversée refusée par la commande save_game")
	_check(_saver.save_world("x".repeat(32), _sim).ok and _saver.save_world("slot_1-a", _sim).ok, "noms valides acceptés")
	var command: Dictionary = _cmd("save_game", {"slot": "par_commande"})
	_code(command, GameConstants.OK, "save_game")
	_check(not command.data.has("path"), "le chemin du serveur n'est pas renvoyé")


func _clear_dir() -> void:
	for file: String in DirAccess.get_files_at(_dir):
		DirAccess.remove_absolute(_dir.path_join(file))


func _test_listing() -> void:
	_clear_dir()
	_saver.save_world("un", _sim)
	_sim.get_system("economy").credit(50.0, "gift")
	_saver.save_world("deux", _sim)
	_write_text(_path("casse"), "rien")
	_write_text(_dir.path_join("notes.txt"), "rien")
	var saves: Array[Dictionary] = _saver.list_saves()
	_check(saves.size() == 2, "deux sauvegardes lisibles, le reste ignoré", saves)
	for entry: Dictionary in saves:
		_near(entry.cash, 500.0 if entry.slot == "deux" else 450.0, "caisse affichée " + entry.slot)
		_check(entry.day == 1 and entry.saved_at != "", "jour et date affichés")
	_code(_saver.delete_save("un"), GameConstants.OK, "suppression")
	_check(_saver.list_saves().size() == 1, "une seule reste")
	_code(_saver.delete_save("un"), GameConstants.ERR_NOT_FOUND, "déjà supprimée")


## Une partie à plusieurs rechargée seul : les absents ne doivent rien bloquer.
func _test_ghost_players() -> void:
	var players: SimSystem = _sim.get_system("players")
	_sim.get_system("economy").credit(500.0, "gift")
	players.register_player(1001, "Partenaire", "empreinte_du_partenaire")
	players.set_player_transform(1001, Vector3(0.75, 0, 0.25), 0.0, 0.0)
	_check(_saver.save_world("coop", _sim).ok, "sauvegarde à deux joueurs")
	_new_game()
	_check(_saver.load_world("coop", _sim).ok, "rechargement seul")
	players = _sim.get_system("players")
	_check(1001 not in players.get_active_peer_ids(), "BUG joueur fantôme : un joueur absent n'est pas actif après rechargement", players.get_active_peer_ids())
	var result: Dictionary = _cmd("place_furniture", {"furniture_id": "bistro_chair", "cell_x": 1, "cell_z": 0, "rotation": 0})
	_code(result, GameConstants.OK, "BUG joueur fantôme : un absent ne bloque pas la pose d'un meuble")
