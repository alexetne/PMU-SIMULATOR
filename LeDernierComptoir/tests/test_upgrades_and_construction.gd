extends SceneTree
## T4-01 — Améliorations, modificateurs, navigation, meubles et rénovations.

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


func _initialize() -> void:
	await _setup("construction")
	await _section("24 améliorations, 7 branches", _test_catalogue)
	await _section("achat et prérequis", _test_purchases)
	await _section("calcul des modificateurs", _test_modifiers)
	await _section("effets réels des améliorations", _test_real_effects)
	await _section("plateaux (tray_capacity)", _test_tray)
	await _section("navigation de départ", _test_navigation)
	await _section("placer, déplacer, revendre", _test_furniture)
	await _section("placements refusés", _test_forbidden)
	await _section("blocage par morceaux", _test_no_wall_in)
	await _section("terrasse et arrière-salle", _test_rooms)
	await _section("rénovations", _test_renovations)
	await _section("attrait et ambiance", _test_appeal)
	await _section("hygiène des meubles et rénovations", _test_hygiene)
	await _section("chaise occupée", _test_occupied_chair)
	_finish("test_upgrades_and_construction")


func _upg() -> UpgradeSystem:
	return _sim.get_system("upgrades") as UpgradeSystem


func _con() -> ConstructionSystem:
	return _sim.get_system("construction") as ConstructionSystem


func _eco() -> EconomySystem:
	return _sim.get_system("economy") as EconomySystem


func _own(ids: Array) -> void:
	_upg().from_save_dict({"owned": ids})


func _place(id: String, x: int, z: int, turns: int = 0) -> Dictionary:
	return _cmd("place_furniture", {"furniture_id": id, "cell_x": x, "cell_z": z, "rotation": turns})


func _test_catalogue() -> void:
	var branches: Dictionary = {}
	var total: float = 0.0
	for upgrade: Dictionary in _data.get_all_upgrades():
		branches[upgrade.branch] = branches.get(upgrade.branch, 0) + 1
		total += upgrade.cost
		for required: String in upgrade.prerequisites:
			_check(not _data.get_upgrade(required).is_empty(), "prérequis existant : %s -> %s" % [upgrade.id, required])
	_check(_data.get_all_upgrades().size() == 24, "24 améliorations")
	_check(branches.size() == 7, "7 branches", branches)
	_near(total, 8850.0, "coût total 8 850 €")


func _test_purchases() -> void:
	_eco().credit(20000.0, "gift")
	var bought: Dictionary = {}
	var pending: Array[Dictionary] = _data.get_all_upgrades()
	# Chaque amélioration est d'abord refusée tant qu'il lui manque un prérequis.
	for upgrade: Dictionary in pending:
		if not upgrade.prerequisites.is_empty():
			_code(_cmd("buy_upgrade", {"upgrade_id": upgrade.id}), GameConstants.ERR_PREREQ_MISSING, "prérequis exigé : " + upgrade.id)
	while not pending.is_empty():
		var progress: bool = false
		for upgrade: Dictionary in pending.duplicate():
			if not upgrade.prerequisites.all(func(id: String) -> bool: return bought.has(id)):
				# Avec une partie seulement des prérequis, l'achat reste bloqué.
				_code(_upg().can_buy_upgrade(upgrade.id), GameConstants.ERR_PREREQ_MISSING, "prérequis partiels : " + upgrade.id)
				continue
			var cash: float = _eco().get_cash()
			_code(_cmd("buy_upgrade", {"upgrade_id": upgrade.id}), GameConstants.OK, "achat " + upgrade.id)
			_near(cash - _eco().get_cash(), upgrade.cost, "prix débité " + upgrade.id)
			_code(_cmd("buy_upgrade", {"upgrade_id": upgrade.id}), GameConstants.ERR_ALREADY_DONE, "second achat refusé " + upgrade.id)
			_near(cash - _eco().get_cash(), upgrade.cost, "débité une seule fois " + upgrade.id)
			bought[upgrade.id] = true
			pending.erase(upgrade)
			progress = true
		if not _check(progress, "l'arbre est entièrement achetable", pending):
			return
	_check(_upg().get_owned_upgrades().size() == 24, "24 améliorations acquises")
	_near(20450.0 - _eco().get_cash(), 8850.0, "8 850 € dépensés")
	_code(_cmd("buy_upgrade", {"upgrade_id": "inconnue"}), GameConstants.ERR_NOT_FOUND, "amélioration inconnue")


func _test_modifiers() -> void:
	for upgrade: Dictionary in _data.get_all_upgrades():
		_own([upgrade.id])
		for key: String in upgrade.effects:
			var value: Variant = upgrade.effects[key]
			if value is bool:
				_check(_upg().has_flag(key), "%s active %s" % [upgrade.id, key])
			else:
				_near(_upg().get_modifier(key, 0.0), value, "%s seul : %s" % [upgrade.id, key])
	_own([])
	_near(_upg().get_modifier("coffee_prep_time_mult"), 1.0, "sans amélioration : multiplicateur neutre")
	_near(_upg().get_modifier("shelf_capacity_bonus", 0.0), 0.0, "sans amélioration : bonus nul")
	_check(not _upg().has_flag("unlock_terrace"), "sans amélioration : drapeau faux")
	_own(["svc_moulin_regle", "svc_machine_deux_groupes"])
	_near(_upg().get_modifier("coffee_prep_time_mult"), 0.85 * 0.75, "produit des multiplicateurs")
	_near(_upg().get_modifier("visual_tier_coffee"), 2.0, "palier visuel : maximum")
	_own(["log_etageres_reserve", "reno_arriere_salle"])
	_near(_upg().get_modifier("reserve_capacity_bonus", 0.0), 100.0, "somme des bonus")
	_own(["svc_tireuse_grand_service", "svc_plateau_zinc"])
	_near(_upg().get_modifier("tray_capacity"), 4.0, "plateau : maximum, pas somme")
	var all: Array = []
	for upgrade: Dictionary in _data.get_all_upgrades():
		all.append(upgrade.id)
	_own(all)
	var raw: Dictionary = {}
	for upgrade: Dictionary in _data.get_all_upgrades():
		for key: String in upgrade.effects:
			if key.ends_with("_mult"):
				raw[key] = raw.get(key, 1.0) * float(upgrade.effects[key])
	var caps: Dictionary = _data.get_economy_balance().modifier_caps
	for key: String in raw:
		_near(_upg().get_modifier(key), clampf(raw[key], caps.get(key + "_min", 0.0), caps.get(key + "_max", INF)), "tout acheté, plafond de " + key)
	print("    coffee brut %.3f -> %.3f ; spawn brut %.3f -> %.3f" % [raw.coffee_prep_time_mult, _upg().get_modifier("coffee_prep_time_mult"),
			raw.customer_spawn_mult, _upg().get_modifier("customer_spawn_mult")])


func _test_real_effects() -> void:
	var maintenance: MaintenanceSystem = _sim.get_system("maintenance") as MaintenanceSystem
	var espresso: float = _data.get_product("espresso_vallee").prep_time_sec
	_goto(Vector3(-5.25, 0, -4.25))
	_near(_cmd("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"}).data.duration_sec, espresso, "café : durée de base")
	_new_game()
	maintenance = _sim.get_system("maintenance") as MaintenanceSystem
	_own(["svc_moulin_regle", "svc_machine_deux_groupes"])
	_near(maintenance.start_preparation("coffee_machine_1", "espresso_vallee", 1).data.duration_sec, espresso * 0.6375, "café : x0,85 x0,75", 0.001)
	_own(["svc_tireuse_grand_service"])
	var lemonade: float = _data.get_product("limonade_petillante").prep_time_sec
	_near(maintenance.start_preparation("tap_dispenser_1", "limonade_petillante", 1).data.duration_sec, lemonade * 0.65, "tireuse : x0,65", 0.001)
	_own(["com_caisse_rapide", "com_caisse_tactile"])
	var customers: CustomerSystem = _sim.get_system("customers") as CustomerSystem
	var id: String = customers.spawn_customer(_data.get_customer_archetypes()[0].id)
	customers._active[id].order.lines = [{"product_id": "espresso_vallee", "quantity": 1, "served": true, "reservation": "", "price": 2.5}]
	_near(CustomerBrain.bill(customers, customers._active[id]).duration_sec, 4.5 / 1.75, "encaissement : la durée est divisée par la vitesse", 0.001)
	customers._active[id].adjustment = 100.0
	_own([])
	var tip: float = CustomerBrain.bill(customers, customers._active[id]).tip
	_own(["reno_comptoir_cire", "mkt_carte_fidelite"])
	var better: float = CustomerBrain.bill(customers, customers._active[id]).tip
	_near(better, tip * 1.1 * 1.15, "pourboires x1,1 x1,15", 0.011)


## GDD §3 : « 1 article à la fois au départ, 2 puis 4 avec les plateaux ».
func _test_tray() -> void:
	var inventory: InventorySystem = _sim.get_system("inventory") as InventorySystem
	_goto(Vector3(-1.25, 0, -4.25))
	var taken: Dictionary = _cmd("interact_station", {"station_id": "tobacco_counter_1", "action": "take", "product_id": "blondines_saint_remy", "quantity": 10})
	_check(not taken.ok, "BUG plateau : sans plateau, prendre 10 articles d'un coup est refusé", taken)
	_new_game()
	inventory = _sim.get_system("inventory") as InventorySystem
	_own(["svc_plateau_zinc"])
	var here: Vector3 = _sim.get_system("players").get_position(1)
	var first: String = inventory.spawn_item({"kind": "drink", "product_id": "espresso_vallee", "position": here})
	var second: String = inventory.spawn_item({"kind": "drink", "product_id": "limonade_petillante", "position": here})
	_code(_cmd("pickup_item", {"item_id": first}), GameConstants.OK, "première boisson portée")
	_code(_cmd("pickup_item", {"item_id": second}), GameConstants.OK, "BUG plateau : avec le Plateau en Zinc (95 €), une seconde boisson tient sur le plateau")


func _test_navigation() -> void:
	var grid: FloorNavigationGrid = _con().get_navigation()
	for street: Vector3 in GameConstants.STREET_SPAWNS:
		for station: Dictionary in GameConstants.DEFAULT_STATIONS:
			var target: Vector3 = GameConstants.cell_to_world(station.use_cell)
			var path: PackedVector3Array = grid.find_path(street, target)
			_check(not path.is_empty(), "chemin rue -> " + station.id)
			_check(Array(path).all(func(point: Vector3) -> bool: return grid.is_walkable(GameConstants.world_to_cell(point))), "chemin praticable vers " + station.id)
		for chair: Dictionary in GameConstants.DEFAULT_CHAIRS:
			_check(grid.get_access_cell(Rect2i(chair.cell, Vector2i.ONE), street) != Vector2i.MAX, "chaise accessible " + chair.id)
		_check(not grid.find_path(street, GameConstants.QUEUE_HEAD).is_empty(), "chemin rue -> caisse")
		_check(not grid.find_path(street, GameConstants.DELIVERY_DROP_POINT).is_empty(), "chemin rue -> livraison")
	for spawn: Vector3 in GameConstants.PLAYER_SPAWNS:
		_check(grid.is_walkable(GameConstants.world_to_cell(spawn)), "départ joueur praticable %s" % spawn)
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station.solid:
			_check(not grid.is_walkable(station.cell), "poste solide " + station.id)
	# Le chemin de la rue passe bien par la porte.
	var through_door: bool = false
	for point: Vector3 in grid.find_path(GameConstants.STREET_SPAWNS[0], GameConstants.QUEUE_HEAD):
		through_door = through_door or GameConstants.DOORS[GameConstants.DOOR_MAIN].has_point(Vector2(point.x, point.z))
	_check(through_door, "l'entrée passe par door_main")


func _test_furniture() -> void:
	_eco().credit(2000.0, "gift")
	var grid: FloorNavigationGrid = _con().get_navigation()
	var cash: float = _eco().get_cash()
	var placed: Dictionary = _place("shelf_unit", 1, 0, 1)
	_code(placed, GameConstants.OK, "meuble placé")
	var uid: String = placed.data.uid
	_near(cash - _eco().get_cash(), 70.0, "prix débité")
	_check(not grid.is_walkable(Vector2i(1, 0)) and not grid.is_walkable(Vector2i(1, 1)) and grid.is_walkable(Vector2i(2, 0)), "emprise tournée d'un quart de tour")
	_check(uid in _con().get_station_ids("shelf"), "le rayonnage devient un poste")
	_code(_cmd("move_furniture", {"furniture_uid": uid, "cell_x": 1, "cell_z": 1, "rotation": 1}), GameConstants.OK, "déplacement chevauchant l'ancienne emprise")
	_check(grid.is_walkable(Vector2i(1, 0)) and not grid.is_walkable(Vector2i(1, 2)), "anciennes cases libérées")
	_near(cash - _eco().get_cash(), 70.0, "déplacement gratuit")
	_code(_cmd("move_furniture", {"furniture_uid": uid, "cell_x": 6, "cell_z": 2, "rotation": 0}), GameConstants.ERR_CELL_BLOCKED, "déplacement sur une table refusé")
	_check(_con().get_furniture_by_uid(uid).cell == Vector2i(1, 1), "position conservée après un refus")
	var refund: Dictionary = _cmd("remove_furniture", {"furniture_uid": uid})
	_code(refund, GameConstants.OK, "revente")
	_near(refund.data.refund, 35.0, "revente à 50 %")
	_near(cash - _eco().get_cash(), 35.0, "caisse après revente")
	_code(_cmd("remove_furniture", {"furniture_uid": uid}), GameConstants.ERR_NOT_FOUND, "double revente refusée")
	_check(grid.is_walkable(Vector2i(1, 1)) and grid.is_walkable(Vector2i(1, 2)), "cases libérées après revente")
	_code(_cmd("remove_furniture", {"furniture_uid": "register_1"}), GameConstants.ERR_WRONG_STATE, "la caisse ne se vend pas")
	_code(_cmd("remove_furniture", {"furniture_uid": "shelf_1"}), GameConstants.ERR_WRONG_STATE, "rayonnage encore garni non vendable")
	# Les 18 meubles se posent et se revendent au moins une fois, améliorations acquises.
	_own(["reno_comptoir_cire", "reno_terrasse", "log_etageres_reserve", "log_frigo_pro", "com_presentoirs_malins"])
	var cells: Dictionary = {"indoor": Vector2i(1, 0), "any": Vector2i(1, 0), "terrace": Vector2i(6, 13), "reserve": Vector2i(-9, -20)}
	for item: Dictionary in _data.get_all_furniture():
		var cell: Vector2i = cells[item.zone] if item.id != "wall_tv" else Vector2i(2, -10)
		cash = _eco().get_cash()
		placed = _place(item.id, cell.x, cell.y)
		if _code(placed, GameConstants.OK, "pose de " + item.id):
			_code(_cmd("remove_furniture", {"furniture_uid": placed.data.uid}), GameConstants.OK, "revente de " + item.id)
			_near(cash - _eco().get_cash(), item.cost * 0.5, "coût net de " + item.id, 0.006)


func _test_forbidden() -> void:
	_eco().credit(2000.0, "gift")
	var cash: float = _eco().get_cash()
	for row: Array in [
		["trash_bin", -1, 10, 0, GameConstants.ERR_NAV_BLOCKED, "dans l'embrasure de door_main"],
		["trash_bin", 1, 10, 0, GameConstants.ERR_NAV_BLOCKED, "autre case de door_main"],
		["trash_bin", -7, -11, 0, GameConstants.ERR_NAV_BLOCKED, "porte de la réserve"],
		["bistro_chair", 5, 2, 0, GameConstants.ERR_CELL_BLOCKED, "sur une chaise"],
		["bistro_chair", -8, -5, 0, GameConstants.ERR_CELL_BLOCKED, "sur le comptoir"],
		["bistro_chair", 0, 20, 0, GameConstants.ERR_ZONE_FORBIDDEN, "dans la rue"],
		["bistro_chair", -9, -16, 0, GameConstants.ERR_ZONE_FORBIDDEN, "chaise dans la réserve"],
		["bistro_chair", 1000, 1000, 0, GameConstants.ERR_ZONE_FORBIDDEN, "hors du monde"],
		["trash_bin", 6, 13, 0, GameConstants.ERR_ZONE_FORBIDDEN, "terrasse non débloquée"],
		["terrace_chair", 6, 13, 0, GameConstants.ERR_PREREQ_MISSING, "meuble de terrasse sans amélioration"],
		["bistro_table_marble", 1, 0, 0, GameConstants.ERR_PREREQ_MISSING, "table en marbre sans amélioration"],
		["bistro_table", 1, 0, 1, GameConstants.ERR_INVALID_PAYLOAD, "rotation d'un meuble fixe"],
		["bistro_chair", 1, 0, 4, GameConstants.ERR_INVALID_PAYLOAD, "rotation hors bornes"],
		["bistro_chair", 1, 0, -1, GameConstants.ERR_INVALID_PAYLOAD, "rotation négative"],
		["inconnu", 1, 0, 0, GameConstants.ERR_NOT_FOUND, "meuble inconnu"],
	]:
		_code(_place(row[0], row[1], row[2], row[3]), row[4], row[5])
	_goto(Vector3(0.75, 0, 0.25))
	_code(_place("bistro_chair", 1, 0), GameConstants.ERR_NAV_BLOCKED, "sous les pieds d'un joueur")
	_near(_eco().get_cash(), cash, "aucun débit après les refus")
	_check(_con().get_furniture_list().size() == 17, "aucun meuble ajouté aux 17 de départ", _con().get_furniture_list().size())


## Tente de murer la salle case par case : le jeu doit toujours laisser un passage.
func _test_no_wall_in() -> void:
	_eco().credit(20000.0, "gift")
	var refused: int = 0
	var placed: int = 0
	for x: int in range(-12, 12):
		var result: Dictionary = _place("trash_bin", x, 8)
		if result.ok:
			placed += 1
		elif result.code == GameConstants.ERR_NAV_BLOCKED:
			refused += 1
	_check(placed > 5 and refused > 0, "la rangée complète est refusée", [placed, refused])
	var grid: FloorNavigationGrid = _con().get_navigation()
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		_check(not grid.find_path(GameConstants.STREET_SPAWNS[0], GameConstants.cell_to_world(station.use_cell)).is_empty(), "toujours accessible : " + station.id)
	_check(not grid.find_path(GameConstants.STREET_SPAWNS[1], GameConstants.QUEUE_HEAD).is_empty(), "la file reste accessible")


func _test_rooms() -> void:
	_eco().credit(5000.0, "gift")
	_check(not _con().is_room_unlocked("terrace") and not _con().is_room_unlocked("backroom"), "pièces fermées au départ")
	_code(_cmd("renovate_surface", {"surface_id": "terrace", "style_id": "room_terrace_guinguette"}), GameConstants.ERR_PREREQ_MISSING, "aménagement de terrasse refusé")
	var unlocked: Array = []
	var listener: Callable = func(room: String) -> void: unlocked.append(room)
	_bus.room_unlocked.connect(listener)
	for id: String in ["reno_comptoir_cire", "reno_terrasse", "reno_arriere_salle"]:
		_code(_cmd("buy_upgrade", {"upgrade_id": id}), GameConstants.OK, "achat " + id)
	_bus.room_unlocked.disconnect(listener)
	_check(unlocked == ["terrace", "backroom"], "room_unlocked émis pour chaque pièce", unlocked)
	_check(_con().is_room_unlocked("terrace") and _con().is_room_unlocked("backroom"), "pièces ouvertes")
	_code(_place("terrace_table", 6, 13), GameConstants.OK, "table de terrasse posée")
	_code(_place("terrace_chair", 5, 13, 1), GameConstants.OK, "chaise de terrasse posée")
	_code(_cmd("renovate_surface", {"surface_id": "terrace", "style_id": "room_terrace_guinguette"}), GameConstants.OK, "terrasse aménagée")
	_code(_cmd("renovate_surface", {"surface_id": "backroom", "style_id": "room_backroom_games"}), GameConstants.OK, "arrière-salle aménagée")
	_check(_con().get_surfaces().get("terrace") == "room_terrace_guinguette" and _con().get_surfaces().get("backroom") == "room_backroom_games", "styles enregistrés par pièce", _con().get_surfaces())


func _test_renovations() -> void:
	_eco().credit(5000.0, "gift")
	var all: Array = []
	for upgrade: Dictionary in _data.get_all_upgrades():
		all.append(upgrade.id)
	_code(_cmd("renovate_surface", {"surface_id": "wall", "style_id": "wall_bottle_green"}), GameConstants.ERR_PREREQ_MISSING, "style verrouillé")
	_code(_cmd("renovate_surface", {"surface_id": "floor", "style_id": "wall_cream_paint"}), GameConstants.ERR_INVALID_PAYLOAD, "peinture sur le sol refusée")
	_code(_cmd("renovate_surface", {"surface_id": "wall", "style_id": "inconnu"}), GameConstants.ERR_NOT_FOUND, "style inconnu")
	_code(_cmd("renovate_surface", {"surface_id": "wall", "style_id": "wall_marcel_yellowed"}), GameConstants.ERR_ALREADY_DONE, "style déjà en place")
	_own(all)
	for style: Dictionary in _data.get_all_renovations():
		if style.is_default:
			continue
		var surface: String = style.room_id if style.type == "room" else style.type
		var cash: float = _eco().get_cash()
		_code(_cmd("renovate_surface", {"surface_id": surface, "style_id": style.id}), GameConstants.OK, "rénovation " + style.id)
		_near(cash - _eco().get_cash(), style.cost, "prix de " + style.id)
		_check(_con().get_surfaces().get(surface) == style.id, "surface à jour " + style.id)
	_check(_data.get_all_renovations().size() == 15, "15 styles")


func _satisfaction() -> float:
	var customers: CustomerSystem = _sim.get_system("customers") as CustomerSystem
	var id: String = customers.spawn_customer("")
	customers._active[id].order.lines = [{"product_id": "espresso_vallee", "quantity": 1, "served": true, "reservation": "", "price": 2.5}]
	var result: float = CustomerBrain.bill(customers, customers._active[id]).satisfaction
	customers.depart(customers._active[id], "closed")
	return result


## GDD §4.1 : ambiance = min(100, 40 + 1,5 x min(attrait, 40)), poids 0,10.
func _test_appeal() -> void:
	_sim.get_system("day_cycle").from_save_dict({"day": 1, "game_hour": 10.0, "phase": "preparation"})
	_eco().credit(5000.0, "gift")
	var maintenance: MaintenanceSystem = _sim.get_system("maintenance") as MaintenanceSystem
	maintenance._cleanliness = 100.0
	var appeal: float = _con().get_total_appeal_bonus()
	var before: float = _satisfaction()
	_own(["reno_comptoir_cire", "mkt_carte_fidelite"])
	_cmd("renovate_surface", {"surface_id": "wall", "style_id": "wall_village_fresco"})
	_cmd("renovate_surface", {"surface_id": "floor", "style_id": "floor_oak"})
	_cmd("renovate_surface", {"surface_id": "lighting", "style_id": "lighting_opaline"})
	_place("chalkboard_sign", 1, 0)
	var gained: float = _con().get_total_appeal_bonus() - appeal
	_near(gained, 5.0 + 4.0 + 2.5 + 1.2, "attrait total de la construction")
	maintenance._cleanliness = 100.0
	var after: float = _satisfaction()
	_near(after - before, 0.10 * 1.5 * gained, "BUG attrait : %.0f € de décoration (+%.1f d'attrait) améliorent la satisfaction" % [790.0, gained], 0.05)


func _test_hygiene() -> void:
	_eco().credit(5000.0, "gift")
	var maintenance: MaintenanceSystem = _sim.get_system("maintenance") as MaintenanceSystem
	var before: float = maintenance._modifier("cleanliness_decay_mult")
	_cmd("renovate_surface", {"surface_id": "floor", "style_id": "floor_checkered"})
	_place("trash_bin", 1, 0)
	var after: float = maintenance._modifier("cleanliness_decay_mult")
	_near(after, before * 0.96 * 0.92, "BUG hygiène : le damier (x0,96) et une poubelle (x0,92) ralentissent la saleté", 0.001)


func _test_occupied_chair() -> void:
	var customers: CustomerSystem = _sim.get_system("customers") as CustomerSystem
	_sim.get_system("day_cycle").from_save_dict({"day": 1, "game_hour": 10.0, "phase": "open"})
	var id: String = customers.spawn_customer("")
	var c: Dictionary = customers._active[id]
	var chair: Dictionary = GameConstants.DEFAULT_CHAIRS[0]
	c.position = GameConstants.cell_to_world(Vector2i(4, 1))
	c.seat = {"id": chair.id, "cell": GameConstants.cell_to_key(chair.cell), "table_id": chair.table_id}
	c.order = {"lines": [{"product_id": "espresso_vallee", "quantity": 1, "served": true, "reservation": "", "price": 2.5}], "is_takeaway": false}
	customers.transition(c, "going_to_seat")
	for i: int in 30:
		customers.tick(0.1)
	_check(c.state == "consuming", "le client est assis et consomme", c.state)
	var result: Dictionary = _cmd("remove_furniture", {"furniture_uid": chair.id})
	_check(not result.ok, "BUG chaise occupée : vendre la chaise d'un client assis est refusé", result)
