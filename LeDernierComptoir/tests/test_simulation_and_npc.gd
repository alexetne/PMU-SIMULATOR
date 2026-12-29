extends SceneTree
## QA T4-01B : journée, clients, employés, missions, événements, histoire et interface.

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


const UI_DIR: String = "res://scenes/ui/"
const SETTINGS_PATH: String = "user://settings.cfg"
## Listes appliquées par un bouton « Appliquer » : elles n'ont pas de signal propre.
const DEFERRED_CONTROLS: Array[String] = ["_opt_res", "_opt_fps", "_chk_fullscreen", "_chk_vsync"]

var _seen_events: Array = []


func _initialize() -> void:
	if "--toast-child" in OS.get_cmdline_user_args():
		await _toast_child()
		return
	await _setup("sim")
	await _section("Cycle : préparation, ouverture, fermeture, bilan, jour suivant", _test_day_cycle)
	await _section("Charges, salaires et péremption au bilan", _test_day_costs)
	await _section("Charges au prorata de la durée du jour", _test_prorata)
	await _section("Les 12 archétypes et 7 habitués", _test_profiles)
	await _section("Client servi au bar : café, service, caisse, table sale, départ", _test_customer_bar)
	await _section("Client en libre-service", _test_customer_self_service)
	await _section("Patience épuisée", _test_customer_angry)
	await _section("Contrôle d'âge : refus et vente interdite", _test_age_check)
	await _section("Inspection du Maire", _test_inspection)
	await _section("Panne et réparation", _test_breakdown)
	await _section("Courses fictives", _test_races)
	await _section("Employé : barista", _test_barista)
	await _section("Employé : entretien", _test_cleaner)
	await _section("Employé : réserve", _test_stocker)
	await _section("Embauche : prérequis et maximum", _test_hiring_rules)
	await _section("Les 7 missions", _test_quests)
	await _section("Les 8 événements, chaque réponse", _test_events)
	await _section("Effets des événements sur le bar", _test_event_effects)
	await _section("Les 42 dialogues, chaque réponse", _test_dialogues)
	await _section("Les 5 lettres de Marcel", _test_letters)
	await _section("Avantages des habitués à 75 de relation", _test_perks)
	await _section("Effets de données sans consommateur", _test_dead_effects)
	var settings: PackedByteArray = FileAccess.get_file_as_bytes(SETTINGS_PATH)
	await _section("Français / anglais", _test_locale)
	await _section("Les 18 écrans : chargement et boutons reliés", _test_ui_scenes)
	await _section("Main.tscn : démarrage et panneaux", _test_main_scene)
	await _section("Six messages du HUD à la suite", _test_toast_flood)
	if settings.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	else:
		FileAccess.open(SETTINGS_PATH, FileAccess.WRITE).store_buffer(settings)
	_finish("test_simulation_and_npc")


# --- Outils ------------------------------------------------------------------------------

func _sys(id: String) -> SimSystem:
	return _sim.get_system(id)


func _run(seconds: float) -> void:
	for i: int in ceili(seconds):
		_sim.step_fixed(1.0)


func _until(condition: Callable, seconds: float) -> bool:
	for i: int in ceili(seconds * 10.0):
		if condition.call():
			return true
		_sim.step_fixed(0.1)
	return condition.call()


## Bar ouvert sans arrivée, panne ni événement au hasard : seul le test agit.
func _open_quiet() -> void:
	_code(_cmd("open_bar"), GameConstants.OK, "ouverture du bar")
	_sim.step_fixed(0.1)
	_sys("customers")._traffic = -1.0e6
	_sys("customers")._visits.clear()
	_sys("maintenance")._next_check = 24.0
	_sys("events")._schedule.clear()


func _at(station_id: String) -> void:
	_goto(_sys("players")._find_station(station_id).position)


## Se place au comptoir, face au client.
func _near_customer(id: String) -> void:
	_goto(_sys("customers").get_customer(id).position)


func _state(id: String) -> String:
	return _sys("customers").get_customer(id).get("state", "gone")


## Fait venir des clients d'un profil jusqu'à ce que l'un d'eux passe la commande voulue.
func _spawn_until(profile: String, wanted: Callable, tries: int = 60) -> String:
	var customers: SimSystem = _sys("customers")
	for i: int in tries:
		var id: String = customers.spawn_customer(profile)
		_until(func() -> bool: return _state(id) in ["waiting_order", "gone", "leaving", "leaving_angry"], 40.0)
		if _state(id) == "waiting_order" and wanted.call(customers.get_customer(id)):
			return id
		if _state(id) == "waiting_order":
			customers.depart(customers._active[id], "closed")
	return ""


## Sert avec de vraies commandes joueur toutes les lignes qui demandent un geste.
func _serve_by_hand(id: String) -> void:
	for line: Dictionary in _sys("customers").get_customer(id).order.lines:
		if line.served:
			continue
		var type: String = _data.get_product(line.product_id).station_type
		if type == GameConstants.STATION_TOBACCO_COUNTER:
			_at("tobacco_counter_1")
			_code(_cmd("interact_station", {"station_id": "tobacco_counter_1", "action": "take",
					"product_id": line.product_id, "quantity": 1}), GameConstants.OK, "prise de %s" % line.product_id)
		else:
			var station: String = type + "_1"
			_at(station)
			_code(_cmd("prepare_drink", {"station_id": station, "product_id": line.product_id}), GameConstants.OK, "préparation de %s" % line.product_id)
			_check(_until(func() -> bool: return _drinks(line.product_id).size() > 0, 20.0), "%s sort de la machine" % line.product_id)
			var drinks: Array = _drinks(line.product_id)
			if drinks.is_empty():
				return
			_goto(drinks[0].position)
			_code(_cmd("pickup_item", {"item_id": drinks[0].item_id}), GameConstants.OK, "prise en main de %s" % line.product_id)
		_near_customer(id)
		_code(_cmd("serve_customer", {"customer_id": id}), GameConstants.OK, "service de %s" % line.product_id)


func _drinks(product: String) -> Array:
	return _sys("inventory").get_items().filter(func(item: Dictionary) -> bool: return item.product_id == product and item.kind == "drink")


func _listen(event: String) -> Array:
	var calls: Array = []
	var arity: int = 0
	for info: Dictionary in _bus.get_signal_list():
		if info.name == event:
			arity = info.args.size()
	var record: Callable = func(a: Variant = null, b: Variant = null, c: Variant = null, d: Variant = null, e: Variant = null) -> void:
		calls.append([a, b, c, d, e].slice(0, arity))
	_bus.connect(event, record)
	_seen_events.append([event, record])
	return calls


func _unlisten() -> void:
	for entry: Array in _seen_events:
		_bus.disconnect(entry[0], entry[1])
	_seen_events.clear()


# --- Journée -------------------------------------------------------------------------------

func _test_day_cycle() -> void:
	var cycle: SimSystem = _sys("day_cycle")
	var phases: Array = _listen("day_phase_changed")
	_check(cycle.get_day() == 1 and cycle.get_phase() == "preparation" and is_equal_approx(cycle.get_game_hour(), 6.5), "la partie commence le jour 1 à 6 h 30, en préparation")
	_run(30.0)
	_near(cycle.get_game_hour(), 6.5, "l'horloge attend l'ouverture")
	_code(_cmd("close_bar"), GameConstants.ERR_WRONG_STATE, "on ne ferme pas un bar fermé")
	_code(_cmd("next_day"), GameConstants.ERR_WRONG_STATE, "on ne saute pas la journée")
	_open_quiet()
	_check(cycle.is_open(), "le bar est ouvert")
	_code(_cmd("open_bar"), GameConstants.ERR_WRONG_STATE, "on n'ouvre pas deux fois")
	_code(_cmd("next_day"), GameConstants.ERR_WRONG_STATE, "pas de jour suivant bar ouvert")
	var hour: float = cycle.get_game_hour()
	_run(900.0 / 14.0)
	_near(cycle.get_game_hour() - hour, 1.0, "une heure de jeu dure 900 / 14 secondes", 0.02)
	_code(_cmd("set_time_paused", {"paused": true}), GameConstants.OK, "pause")
	hour = cycle.get_game_hour()
	_run(20.0)
	_near(cycle.get_game_hour(), hour, "la pause arrête l'horloge")
	_code(_cmd("set_time_paused", {"paused": false}), GameConstants.OK, "reprise")
	_check(_until(func() -> bool: return cycle.get_phase() != "open", 900.0), "le bar ferme tout seul")
	_near(cycle.get_game_hour(), 20.0, "fermeture à 20 h", 0.05)
	_check(_until(func() -> bool: return cycle.get_phase() == "summary", 60.0), "le bilan s'ouvre")
	_check(FileAccess.file_exists(root.get_node("SaveManager").get_save_dir().path_join("autosave.json")), "la journée est sauvegardée automatiquement")
	hour = cycle.get_game_hour()
	_run(20.0)
	_near(cycle.get_game_hour(), hour, "l'horloge est arrêtée pendant le bilan")
	_code(_cmd("next_day"), GameConstants.OK, "jour suivant")
	_check(cycle.get_day() == 2 and cycle.get_phase() == "preparation" and is_equal_approx(cycle.get_game_hour(), 6.5), "jour 2 à 6 h 30, en préparation")
	_check(phases.map(func(call: Array) -> String: return call[1]) == ["open", "closing", "summary", "preparation"], "ordre des phases", phases)
	_unlisten()


func _end_day() -> void:
	if _sys("day_cycle").is_open():
		_cmd("close_bar")
	_check(_until(func() -> bool: return _sys("day_cycle").get_phase() == "summary", 120.0), "la journée se termine")


func _test_day_costs() -> void:
	var economy: SimSystem = _sys("economy")
	economy.credit(2000.0, "event")
	var inventory: SimSystem = _sys("inventory")
	var fresh: int = inventory.get_total("croissant_fournil")
	_check(fresh > 0, "il y a des croissants au départ")
	_open_quiet()
	var before: float = economy.get_cash()
	_end_day()
	var report: Dictionary = economy.get_reports().back()
	_near(report.fixed_charges, 63.0, "charges fixes du jour en solo")
	_near(economy.get_cash(), before - 63.0, "seules les charges sortent de la caisse un jour vide")
	_check(int(report.day) == 1, "le bilan porte le bon jour")
	_cmd("next_day")
	_open_quiet()
	_end_day()
	_check(inventory.get_total("croissant_fournil") < fresh, "les croissants périment (1 jour)", inventory.get_total("croissant_fournil"))
	var spoiled: float = economy.get_reports()[0].spoiled_value + economy.get_reports()[1].spoiled_value
	_check(spoiled > 0.0, "la perte est écrite au bilan", spoiled)
	_check(inventory.get_total("espresso_vallee") > 0 and inventory.get_total("pastilles_du_clocher") > 0, "les produits stables restent")


func _test_prorata() -> void:
	_code(_cmd("set_day_duration", {"seconds": 450.0}), GameConstants.OK, "journée de 450 s")
	_open_quiet()
	_end_day()
	_near(_sys("economy").get_reports().back().fixed_charges, 31.5, "BUG charges fixes non proratisées : 450 s doivent coûter 63 × 450 / 900 (GAME_DESIGN §3)")


# --- Clients ------------------------------------------------------------------------------

func _test_profiles() -> void:
	var customers: SimSystem = _sys("customers")
	var archetypes: Array = _data.get_customer_archetypes()
	var villagers: Array = _data.get_villagers()
	_check(archetypes.size() == 12, "12 archétypes")
	_check(villagers.size() == 7, "7 habitués")
	_open_quiet()
	for profile: Dictionary in archetypes + villagers:
		var id: String = customers.spawn_customer(profile.id)
		var c: Dictionary = customers.get_customer(id)
		if not _check(c.get("profile_id") == profile.id and c.state == "entering", "%s entre" % profile.id):
			continue
		_check(c.age >= profile.age_min and c.age <= profile.age_max, "%s a l'âge de son profil" % profile.id, c.age)
		_check(_until(func() -> bool: return _state(id) not in ["entering", "browsing"], 40.0), "%s atteint le comptoir" % profile.id, _state(id))
		if customers._active.has(id):
			customers.depart(customers._active[id], "closed")
		_check(_until(func() -> bool: return _state(id) == "gone", 40.0), "%s ressort" % profile.id, _state(id))
	_check(customers.get_customers().is_empty() and customers.get_queue().is_empty(), "personne ne reste dans la salle ni dans la file")
	# Arrivées naturelles : chaque archétype doit sortir du tirage à une heure où il vient.
	var seen: Dictionary = {}
	for hour: float in [7.5, 9.5, 10.5, 12.0, 16.5, 17.0, 18.5]:
		_sys("day_cycle")._hour = hour
		for i: int in 80:
			var id: String = customers.spawn_customer()
			var c: Dictionary = customers.get_customer(id)
			var profile: Dictionary = _data.get_customer_profile(c.profile_id)
			seen[c.profile_id] = true
			if hour < profile.arrival_hour_min or hour > profile.arrival_hour_max:
				_check(false, "%s vient hors de ses heures (%s h)" % [c.profile_id, hour])
			customers._remove(id)
	_check(seen.size() == 12, "les 12 archétypes sortent du tirage", seen.keys())


func _test_customer_bar() -> void:
	_open_quiet()
	var transitions: Array = _listen("customer_state_changed")
	var id: String = _spawn_until("retraite_matinal", func(c: Dictionary) -> bool:
		return not c.order.is_takeaway and c.order.lines.any(func(line: Dictionary) -> bool: return line.product_id == "espresso_vallee"))
	if not _check(id != "", "un retraité commande un café sur place"):
		return
	_goto(Vector3(5.0, 0, 5.0))
	_code(_cmd("serve_customer", {"customer_id": id}), GameConstants.ERR_OUT_OF_RANGE, "pas de service depuis l'autre bout de la salle")
	_near_customer(id)
	_code(_cmd("checkout_customer", {"customer_id": id}), GameConstants.ERR_WRONG_STATE, "pas d'encaissement avant le service")
	_code(_cmd("serve_customer", {"customer_id": id}), GameConstants.ERR_HANDS_EMPTY, "pas de service les mains vides")
	_goto(GameConstants.PLAYER_SPAWNS[0] + Vector3(0, 0, 8))
	_code(_cmd("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"}), GameConstants.ERR_OUT_OF_RANGE, "la machine est hors de portée depuis la salle")
	_serve_by_hand(id)
	_check(_sys("players").get_held_item(1).is_empty(), "le café n'est plus en main")
	var spots: int = _sys("maintenance").get_dirt_spots().size()
	_check(_until(func() -> bool: return _state(id) == "consuming", 40.0), "le client s'assoit", _state(id))
	_check(_until(func() -> bool: return _state(id) == "paying", 20.0), "le client vient payer", _state(id))
	var dirty: Array = _sys("maintenance").get_dirt_spots()
	_check(dirty.size() == spots + 1 and dirty.back().kind == "dirty_table", "il laisse une table sale", dirty)
	var economy: SimSystem = _sys("economy")
	var cash: float = economy.get_cash()
	_near_customer(id)
	var begin: Dictionary = _cmd("checkout_customer", {"customer_id": id, "phase": "begin"})
	_code(begin, GameConstants.OK, "ouverture de la caisse")
	_code(_cmd("checkout_customer", {"customer_id": id, "change_given": begin.data.change_due + 1.0}), GameConstants.ERR_INVALID_PAYLOAD, "la mauvaise monnaie est refusée")
	_near(economy.get_cash(), cash, "aucun crédit pour une caisse refusée")
	var paid: Dictionary = _cmd("checkout_customer", {"customer_id": id, "change_given": begin.data.change_due})
	_code(paid, GameConstants.OK, "encaissement")
	_near(economy.get_cash(), cash + paid.data.total + paid.data.tip, "la caisse reçoit le total et le pourboire")
	_code(_cmd("checkout_customer", {"customer_id": id}), GameConstants.ERR_ALREADY_DONE, "pas de double encaissement")
	_near(economy.get_cash(), cash + paid.data.total + paid.data.tip, "la caisse ne bouge plus")
	_check(_until(func() -> bool: return _state(id) == "gone", 60.0), "le client sort", _state(id))
	var path: Array = []
	for call: Array in transitions:
		if call[0] == id:
			path.append(call[2])
	_check(path == ["browsing", "queueing", "ordering", "waiting_order", "going_to_seat", "consuming", "paying", "chatting", "leaving", "gone"], "parcours complet", path)
	_goto(dirty.back().position)
	var clean: float = _sys("maintenance").get_cleanliness()
	_code(_cmd("clean_spot", {"spot_id": dirty.back().spot_id}), GameConstants.OK, "nettoyage")
	_near(_sys("maintenance").get_cleanliness(), minf(100.0, clean + 6.0), "un coup de serpillière rend 6")
	_unlisten()


func _test_customer_self_service() -> void:
	_open_quiet()
	var customers: SimSystem = _sys("customers")
	var inventory: SimSystem = _sys("inventory")
	var stock: int = inventory.get_total("croissant_fournil") + inventory.get_total("jus_pomme_coteau") + inventory.get_total("sucette_fanfare")
	var id: String = customers.spawn_customer("parent_presse")
	_check(_until(func() -> bool: return _state(id) == "paying", 60.0), "le parent pressé passe en caisse sans service", _state(id))
	var c: Dictionary = customers.get_customer(id)
	if not _check(not c.is_empty() and c.order.lines.all(func(line: Dictionary) -> bool: return line.served), "tout est pris en rayon"):
		return
	_check(inventory.get_total("croissant_fournil") + inventory.get_total("jus_pomme_coteau") + inventory.get_total("sucette_fanfare") == stock - c.order.lines.size(), "le stock baisse d'autant")
	_near_customer(id)
	var expected: float = 0.0
	for line: Dictionary in c.order.lines:
		expected += _data.get_product(line.product_id).default_retail_price
	var paid: Dictionary = _cmd("checkout_customer", {"customer_id": id})
	_code(paid, GameConstants.OK, "encaissement")
	_near(paid.data.total, expected, "total au prix conseillé", 0.001)
	_check(_until(func() -> bool: return _state(id) == "gone", 60.0), "le client sort")


func _test_customer_angry() -> void:
	_open_quiet()
	var customers: SimSystem = _sys("customers")
	var economy: SimSystem = _sys("economy")
	var id: String = _spawn_until("ouvrier_chantier", func(c: Dictionary) -> bool:
		return c.order.lines.any(func(line: Dictionary) -> bool: return not line.served))
	var available: Dictionary = {}
	var lines: Array = customers.get_customer(id).order.lines.filter(func(line: Dictionary) -> bool: return line.reservation != "")
	for line: Dictionary in lines:
		available[line.product_id] = _sys("inventory").get_available_to_reserve(line.product_id)
	var reputation: float = economy.get_reputation()
	var left: Array = _listen("customer_left")
	_check(_until(func() -> bool: return _state(id) in ["leaving_angry", "gone"], 70.0), "l'ouvrier part après 55 s d'attente")
	_check(left.size() == 1 and left[0][1] == "angry", "départ fâché", left)
	_near(economy.get_reputation(), reputation - 0.25, "un client perdu coûte 0,25 de réputation")
	for line: Dictionary in lines:
		_check(_sys("inventory").get_available_to_reserve(line.product_id) == available[line.product_id] + 1, "l'unité réservée de %s est rendue" % line.product_id)
	_check(customers.get_queue().is_empty(), "la file avance")
	_unlisten()


func _minor_with_regulated() -> String:
	return _spawn_until("lyceen", func(c: Dictionary) -> bool: return c.age_check_required)


func _test_age_check() -> void:
	_open_quiet()
	_sys("day_cycle")._hour = 16.5
	var economy: SimSystem = _sys("economy")
	var maintenance: SimSystem = _sys("maintenance")
	var id: String = _minor_with_regulated()
	if not _check(id != "", "un lycéen tente un achat interdit"):
		return
	var line: Dictionary = {}
	for entry: Dictionary in _sys("customers").get_customer(id).order.lines:
		if _data.get_product(entry.product_id).requires_age_check:
			line = entry
	_at("tobacco_counter_1")
	_code(_cmd("interact_station", {"station_id": "tobacco_counter_1", "action": "take", "product_id": line.product_id, "quantity": 1}), GameConstants.OK, "prise du produit")
	_near_customer(id)
	_code(_cmd("serve_customer", {"customer_id": id}), GameConstants.ERR_AGE_CHECK_REQUIRED, "le service est bloqué avant le contrôle")
	_code(_cmd("checkout_customer", {"customer_id": id}), GameConstants.ERR_AGE_CHECK_REQUIRED, "l'encaissement est bloqué avant le contrôle")
	_sys("players").take_held_item(1)
	var reputation: float = economy.get_reputation()
	var refused: Dictionary = _cmd("age_check", {"customer_id": id, "approved": false})
	_code(refused, GameConstants.OK, "refus")
	_check(refused.data.was_correct, "refuser un mineur est correct")
	_near(economy.get_reputation(), reputation + 0.8, "le refus correct rapporte 0,8")
	_check(maintenance.get_violations() == 0 and _state(id) in ["leaving", "gone"], "aucune infraction, le mineur part")
	_code(_cmd("age_check", {"customer_id": id, "approved": true}), GameConstants.ERR_WRONG_STATE, "le contrôle ne se rejoue pas")
	id = _minor_with_regulated()
	_near_customer(id)
	reputation = economy.get_reputation()
	var approved: Dictionary = _cmd("age_check", {"customer_id": id, "approved": true})
	_check(approved.ok and not approved.data.was_correct, "approuver un mineur est une faute", approved)
	_near(economy.get_reputation(), reputation - 8.0, "la vente interdite coûte 8 de réputation")
	_check(maintenance.get_violations() == 1, "une infraction est notée")
	_serve_by_hand(id)
	_check(_until(func() -> bool: return _state(id) == "paying", 20.0), "le mineur approuvé peut payer", _state(id))
	_near_customer(id)
	_code(_cmd("checkout_customer", {"customer_id": id}), GameConstants.OK, "encaissement après approbation")
	# Un adulte refusé à tort part mécontent.
	id = _spawn_until("jeune_adulte", func(c: Dictionary) -> bool: return c.age_check_required)
	_near_customer(id)
	var wrong: Dictionary = _cmd("age_check", {"customer_id": id, "approved": false})
	_check(wrong.ok and not wrong.data.was_correct, "refuser un adulte est une erreur", wrong)
	_check(maintenance.get_violations() == 1, "refuser un adulte n'est pas une infraction")


func _test_inspection() -> void:
	var maintenance: SimSystem = _sys("maintenance")
	var economy: SimSystem = _sys("economy")
	var cash: float = economy.get_cash()
	var clean: Dictionary = maintenance.run_compliance_inspection()
	_check(clean.is_compliant and clean.fine == 0.0, "bar en règle", clean)
	_near(economy.get_cash(), cash, "pas d'amende sans infraction")
	_bus.age_check_resolved.emit("x", true, false)
	_bus.age_check_resolved.emit("y", true, false)
	var bad: Dictionary = maintenance.run_compliance_inspection()
	_check(not bad.is_compliant and is_equal_approx(bad.fine, 240.0), "deux infractions : 240 €", bad)
	_near(economy.get_cash(), cash - 240.0, "l'amende est débitée")
	_check(maintenance.get_violations() == 0, "l'inspection solde les infractions")
	maintenance._cleanliness = 30.0
	_check(not maintenance.run_compliance_inspection().is_compliant, "un bar sale (30) n'est pas conforme")
	for i: int in 5:
		_bus.age_check_resolved.emit("z", true, false)
	maintenance.run_compliance_inspection()
	_check(economy.get_cash() >= 0.0, "l'amende ne rend pas la caisse négative", economy.get_cash())


func _test_breakdown() -> void:
	_open_quiet()
	var maintenance: SimSystem = _sys("maintenance")
	_at("coffee_machine_1")
	_code(_cmd("repair_station", {"station_id": "coffee_machine_1"}), GameConstants.ERR_WRONG_STATE, "on ne répare pas une machine saine")
	var free: int = _sys("inventory").get_available_to_reserve("espresso_vallee")
	_code(_cmd("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"}), GameConstants.OK, "préparation libre")
	_code(_cmd("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"}), GameConstants.ERR_STATION_BUSY, "machine occupée")
	maintenance.break_down("coffee_machine_1")
	_check(not maintenance.is_station_usable("coffee_machine_1"), "machine en panne")
	_check(_sys("inventory").get_available_to_reserve("espresso_vallee") == free, "la panne rend la dose en cours")
	_code(_cmd("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"}), GameConstants.ERR_STATION_BROKEN, "pas de café en panne")
	var cash: float = _sys("economy").get_cash()
	var repair: Dictionary = _cmd("repair_station", {"station_id": "coffee_machine_1"})
	_code(repair, GameConstants.OK, "réparation manuelle")
	_near(repair.data.duration_sec, 25.0, "la réparation manuelle dure 25 s")
	_run(24.0)
	_check(not maintenance.is_station_usable("coffee_machine_1"), "encore en réparation à 24 s")
	_run(2.0)
	_check(maintenance.is_station_usable("coffee_machine_1"), "réparée à 26 s")
	_near(_sys("economy").get_cash(), cash, "la réparation manuelle est gratuite")
	# Tirage quotidien : 10 % de base, jamais le jour 1, une par jour au plus.
	var broken: Array = _listen("station_broken_down")
	var cycle: SimSystem = _sys("day_cycle")
	for station: Dictionary in maintenance._stations.values():
		station.uses = 0
	for day: int in 1500:
		cycle._day = day + 1
		cycle._hour = 19.9
		maintenance._last_day = 0
		maintenance._tick_open(cycle, 0.1)
		if day == 0:
			_check(broken.is_empty(), "aucune panne le jour 1")
		maintenance._tick_open(cycle, 0.1)
		for station: Dictionary in maintenance._stations.values():
			station.broken = false
			station.condition = 100.0
	var rate: float = broken.size() / 1500.0
	_check(rate > 0.07 and rate < 0.13, "environ 10 %% de pannes par jour (mesuré %.1f %%)" % (rate * 100.0))
	_unlisten()


func _test_races() -> void:
	var races: SimSystem = _sys("horse_races")
	var customers: SimSystem = _sys("customers")
	var economy: SimSystem = _sys("economy")
	_open_quiet()
	var schedule: Array = races.get_schedule()
	_check(schedule.size() == 5 and schedule.all(func(race: Dictionary) -> bool: return race.state == "scheduled" and race.horse_ids.size() == 6), "5 courses de 6 chevaux prévues")
	var race: Dictionary = schedule[0]
	var ids: Array = race.horse_ids.duplicate()
	ids.sort()
	for i: int in ids.size() - 1:
		_check(ids[i] != ids[i + 1], "pas de cheval en double au départ")
	var ticket: Dictionary = {"race_id": race.race_id, "horse_id": race.horse_ids[0]}
	_code(_cmd("place_virtual_race_ticket", ticket), GameConstants.ERR_UNAUTHORIZED, "le joueur ne peut pas parier")
	var id: String = customers.spawn_customer("passionne_courses")
	var cash: float = economy.get_cash()
	ticket["customer_id"] = id
	_code(_cmd("place_virtual_race_ticket", ticket), GameConstants.OK, "ticket virtuel d'un client")
	_near(economy.get_cash(), cash + 0.6, "commission de 12 % sur 5 €")
	_code(_cmd("place_virtual_race_ticket", ticket), GameConstants.ERR_ALREADY_DONE, "un seul ticket par course et par client")
	var minor: String = customers.spawn_customer("lyceen")
	ticket["customer_id"] = minor
	_code(_cmd("place_virtual_race_ticket", ticket), GameConstants.ERR_AGE_CHECK_REQUIRED, "pas de ticket pour un mineur")
	_near(economy.get_cash(), cash + 0.6, "les tickets refusés ne rapportent rien")
	var started: Array = _listen("race_started")
	var finished: Array = _listen("race_finished")
	_sys("day_cycle")._hour = 9.49
	var late: String = customers.spawn_customer("passionne_courses")
	_code(_cmd("place_virtual_race_ticket", ticket.merged({"customer_id": late}, true)), GameConstants.ERR_WRONG_STATE, "ventes fermées 10 s avant le départ")
	_check(_until(func() -> bool: return races.get_schedule()[0].state == "running", 5.0), "la course part à 9 h 30")
	_run(20.0)
	_check(races.get_schedule()[0].progress.values().all(func(value: float) -> bool: return value > 0.0 and value < 1.0), "tous les chevaux avancent", races.get_schedule()[0].progress)
	_check(_until(func() -> bool: return races.get_schedule()[0].state == "finished", 20.0), "arrivée après 35 s")
	var ranking: Array = races.get_schedule()[0].ranking
	var sorted: Array = ranking.duplicate()
	sorted.sort()
	_check(sorted == ids, "le classement contient chaque partant une fois", ranking)
	_check(started.size() == 1 and finished.size() == 1, "un départ et une arrivée annoncés", [started.size(), finished.size()])
	_check(races.get_schedule()[1].state == "scheduled", "la course suivante attend son heure")
	_unlisten()


# --- Employés -----------------------------------------------------------------------------

func _hire(role: String) -> String:
	_sys("economy").credit(3000.0, "event")
	for upgrade: Dictionary in _data.get_all_upgrades():
		if upgrade.effects.has("unlock_employee_" + role):
			_buy_with_prerequisites(upgrade.id)
	var cash: float = _sys("economy").get_cash()
	var result: Dictionary = _cmd("hire_employee", {"role": role})
	_code(result, GameConstants.OK, "embauche : %s" % role)
	_near(cash - _sys("economy").get_cash(), {"barista": 150.0, "cleaner": 100.0, "stocker": 120.0}[role], "prix de l'embauche : %s" % role)
	return result.data.get("employee_id", "")


func _buy_with_prerequisites(id: String) -> void:
	if _sys("upgrades").has_upgrade(id):
		return
	for previous: String in _data.get_upgrade(id).get("prerequisites", []):
		_buy_with_prerequisites(previous)
	_code(_cmd("buy_upgrade", {"upgrade_id": id}), GameConstants.OK, "achat de %s" % id)


func _test_barista() -> void:
	_hire("barista")
	_open_quiet()
	var prepared: Array = _listen("preparation_started")
	var served: Array = _listen("customer_served")
	var checkouts: Array = _listen("checkout_completed")
	_goto(Vector3(0, 0, 5))
	var id: String = _spawn_until("retraite_matinal", func(c: Dictionary) -> bool:
		return c.order.lines.any(func(line: Dictionary) -> bool: return line.product_id == "espresso_vallee"))
	_check(_until(func() -> bool: return _state(id) in ["chatting", "leaving", "leaving_angry", "gone"], 120.0), "le client du barista finit sa visite", _state(id))
	_check(prepared.any(func(call: Array) -> bool: return call[1] == "espresso_vallee" and call[3] == 0), "le barista prépare avec peer_id 0", prepared)
	_check(served.any(func(call: Array) -> bool: return call[0] == id and call[2] == 0), "le barista sert", served)
	_check(checkouts.any(func(call: Array) -> bool: return call[0] == id and call[3] == 0), "le barista encaisse", checkouts)
	_sys("day_cycle")._hour = 16.5
	var minor: String = _minor_with_regulated()
	_run(30.0)
	_check(_sys("customers").get_customer(minor).get("age_check_required", false), "le barista ne contrôle jamais l'âge à la place du joueur")
	_end_day()
	_near(_sys("economy").get_reports().back().wages, 55.0, "salaire du barista au bilan")
	_unlisten()


func _test_cleaner() -> void:
	var id: String = _hire("cleaner")
	_open_quiet()
	var maintenance: SimSystem = _sys("maintenance")
	var cleaned: Array = _listen("spot_cleaned")
	maintenance.add_dirt_spot("floor", Vector3(1.25, 0, 1.25))
	maintenance.add_dirt_spot("trash", Vector3(-0.25, 0, -3.75))
	_check(_until(func() -> bool: return maintenance.get_dirt_spots().is_empty(), 60.0), "les deux taches disparaissent", maintenance.get_dirt_spots())
	_check(cleaned.size() == 2 and cleaned.all(func(call: Array) -> bool: return call[1] == 0), "nettoyées par peer_id 0", cleaned)
	var tidy: Array = _listen("employee_task_completed")
	_run(40.0)
	_check(tidy.any(func(call: Array) -> bool: return call[0] == id and call[1].type == "tidy"), "l'employé range ensuite la salle")
	# Une heure de jeu entière d'entretien rend au plus 4 points (GAME_DESIGN §4.10).
	maintenance._cleanliness = 50.0
	_run(900.0 / 14.0)
	var gain: float = maintenance.get_cleanliness() - 50.0 + 0.5
	_check(gain > 0.0 and gain <= 4.0, "entretien : au plus 4 points par heure de jeu", gain)
	_unlisten()


func _test_stocker() -> void:
	_hire("stocker")
	_open_quiet()
	var inventory: SimSystem = _sys("inventory")
	var done: Array = _listen("employee_task_completed")
	var shelf: int = inventory.get_quantity("pastilles_du_clocher", "shelf")
	inventory.reserve("pastilles_du_clocher", shelf, "qa")
	inventory.consume_reservation("qa")
	if inventory.get_quantity("pastilles_du_clocher", "reserve") == 0:
		_code(inventory.add_to_reserve("pastilles_du_clocher", 10), GameConstants.OK, "réserve de pastilles")
	var total: int = inventory.get_total("pastilles_du_clocher")
	_check(inventory.get_quantity("pastilles_du_clocher", "shelf") == 0, "le rayon est vide")
	_check(_until(func() -> bool: return inventory.get_quantity("pastilles_du_clocher", "shelf") > 0, 120.0), "l'employé regarnit le rayon")
	_check(inventory.get_total("pastilles_du_clocher") == total, "regarnir ne crée ni ne perd rien", [total, inventory.get_total("pastilles_du_clocher")])
	var crate: String = inventory.add_crate("qa_order", "espresso_vallee", 5, GameConstants.DELIVERY_DROP_POINT)
	var coffee: int = inventory.get_total("espresso_vallee")
	_check(_until(func() -> bool: return inventory.get_crate(crate).is_empty(), 200.0), "l'employé déballe le carton")
	_check(inventory.get_total("espresso_vallee") in [coffee, coffee + 5], "le contenu du carton est rangé", [coffee, inventory.get_total("espresso_vallee")])
	_check(done.any(func(call: Array) -> bool: return call[1].type == "restock"), "tâche « restock » terminée")
	_check(done.any(func(call: Array) -> bool: return call[1].type == "unpack_crate"), "tâche « unpack_crate » terminée")
	_unlisten()


func _test_hiring_rules() -> void:
	_sys("economy").credit(3000.0, "event")
	for role: String in GameConstants.EMPLOYEE_ROLES:
		_code(_cmd("hire_employee", {"role": role}), GameConstants.ERR_PREREQ_MISSING, "pas d'embauche sans petite annonce : %s" % role)
	_code(_cmd("hire_employee", {"role": "videur"}), GameConstants.ERR_INVALID_PAYLOAD, "rôle inconnu")
	var id: String = _hire("cleaner")
	_check(not _cmd("hire_employee", {"role": "cleaner"}).ok, "un seul employé par rôle")
	_code(_cmd("fire_employee", {"employee_id": id}), GameConstants.OK, "départ")
	_code(_cmd("fire_employee", {"employee_id": id}), GameConstants.ERR_NOT_FOUND, "déjà parti")
	_hire("cleaner")
	_sys("economy").debit(_sys("economy").get_cash(), "purchase")
	_open_quiet()
	_end_day()
	_check(_sys("employees").get_employees()[0].state == "suspended", "sans salaire, l'employé est suspendu", _sys("employees").get_employees()[0].state)
	_check(is_finite(_sys("economy").get_cash()), "la caisse reste un nombre", _sys("economy").get_cash())


# --- Missions -------------------------------------------------------------------------------

func _test_quests() -> void:
	var quests: SimSystem = _sys("quests")
	var economy: SimSystem = _sys("economy")
	_check(_data.get_quests().size() == 7, "7 missions")
	_sim.step_fixed(0.1)
	_check(quests.get_quest_state("quest_first_service") == "active" and quests.get_quest_state("quest_defeat_vasseur") != "active", "seule la première mission est ouverte")
	var rewards: Array = _listen("quest_completed")
	for i: int in 5:
		_bus.customer_served.emit("same", "espresso_vallee", 1)
	await process_frame
	_check(not quests.is_completed("quest_first_service"), "servir cinq fois le même client ne suffit pas")
	var cash: float = economy.get_cash()
	_open_quiet()
	for i: int in 5:
		_bus.customer_served.emit("qa_%d" % i, "espresso_vallee", 1)
	await process_frame
	_check(quests.is_completed("quest_first_service"), "« Premier service » terminée")
	_near(economy.get_cash() - cash, 30.0, "récompense de 30 €")
	_accept_open_quests()
	# Commande et rayon, avec de vraies commandes.
	var supplier: Dictionary = _data.get_all_suppliers()[0]
	for entry: Dictionary in _data.get_all_suppliers():
		if "pastilles_du_clocher" in entry.product_ids:
			supplier = entry
	economy.credit(1000.0, "event")
	_code(_cmd("order_supplier", {"supplier_id": supplier.id, "items": {"pastilles_du_clocher": 4}}), GameConstants.OK, "commande au fournisseur")
	var inventory: SimSystem = _sys("inventory")
	inventory.reserve("pastilles_du_clocher", inventory.get_quantity("pastilles_du_clocher", "shelf"), "qa")
	inventory.consume_reservation("qa")
	inventory.add_to_reserve("pastilles_du_clocher", 8)
	_at("shelf_1")
	_code(_cmd("stock_shelf", {"station_id": "shelf_1", "product_id": "pastilles_du_clocher", "quantity": 6}), GameConstants.OK, "6 articles en rayon")
	await process_frame
	_check(quests.is_completed("quest_restock_order"), "« Réassort » terminée", quests.get_quest_progress("quest_restock_order"))
	_accept_open_quests()
	for i: int in 3:
		var spot: String = _sys("maintenance").add_dirt_spot("floor", Vector3.ZERO)
		_goto(Vector3.ZERO)
		_code(_cmd("clean_spot", {"spot_id": spot}), GameConstants.OK, "tache nettoyée")
	_sys("day_cycle")._hour = 16.5
	for i: int in 2:
		var minor: String = _minor_with_regulated()
		_near_customer(minor)
		_code(_cmd("age_check", {"customer_id": minor, "approved": false}), GameConstants.OK, "contrôle d'âge correct")
	await process_frame
	_check(quests.is_completed("quest_clean_compliance"), "« Propre et en règle » terminée", quests.get_quest_progress("quest_clean_compliance"))
	for villager: String in ["gerard", "monique", "rene"]:
		_code(_cmd("start_dialogue", {"villager_id": villager}), GameConstants.OK, "parler à %s" % villager)
		_answer_until_end()
	_code(_cmd("read_letter", {"letter_id": "letter_1"}), GameConstants.OK, "première lettre")
	await process_frame
	_check(quests.is_completed("quest_village_buzz"), "« Radio village » terminée", quests.get_quest_progress("quest_village_buzz"))
	economy.credit(400.0, "sale")
	_code(_cmd("buy_upgrade", {"upgrade_id": _cheapest_upgrade()}), GameConstants.OK, "première amélioration")
	await process_frame
	_check(quests.is_completed("quest_espresso_upgrade"), "« Espresso » terminée", quests.get_quest_progress("quest_espresso_upgrade"))
	_accept_open_quests()
	_hire("cleaner")
	economy.change_reputation(60.0, "event")
	await process_frame
	_check(quests.is_completed("quest_terrace_and_staff"), "« Terrasse et équipe » terminée", quests.get_quest_progress("quest_terrace_and_staff"))
	economy.credit(4000.0, "event")
	for amount: float in [750.0, 750.0, 1500.0]:
		_code(_cmd("pay_debt", {"amount": amount}), GameConstants.OK, "remboursement de %d €" % amount)
	await process_frame
	_sim.step_fixed(0.1)
	_check(quests.is_completed("quest_defeat_vasseur"), "« Vasseur » terminée", quests.get_quest_progress("quest_defeat_vasseur"))
	_check(economy.get_debt() == 0.0, "la dette est soldée")
	_check(rewards.size() == 7, "chaque mission n'est annoncée qu'une fois", rewards.map(func(call: Array) -> String: return call[0]))
	_unlisten()


func _accept_open_quests() -> void:
	for quest: Dictionary in _sys("quests").get_available_quests():
		_code(_cmd("accept_quest", {"quest_id": quest.get("quest_id", quest.get("id", ""))}), GameConstants.OK, "mission acceptée")


func _cheapest_upgrade() -> String:
	var best: Dictionary = {}
	for upgrade: Dictionary in _data.get_all_upgrades():
		if upgrade.get("prerequisites", []).is_empty() and (best.is_empty() or upgrade.cost < best.cost):
			best = upgrade
	return best.id


func _answer_until_end() -> void:
	for i: int in 12:
		var active: Dictionary = _sys("narrative").get_active_dialogue(1)
		if active.is_empty():
			return
		var result: Dictionary = {}
		for choice: Dictionary in active.node.choices:
			result = _cmd("dialogue_choice", {"dialogue_id": active.dialogue_id, "node_id": active.node_id, "choice_id": choice.id})
			if result.ok:
				break
		if not _check(result.get("ok", false), "une réponse est possible dans %s" % active.dialogue_id, result):
			return
	_check(false, "un dialogue ne se termine jamais")


# --- Événements ------------------------------------------------------------------------------

func _test_events() -> void:
	var events: SimSystem = _sys("events")
	var economy: SimSystem = _sys("economy")
	_check(_data.get_events().size() == 8, "8 événements")
	for event: Dictionary in _data.get_events():
		var free_choice: bool = false
		for choice: Dictionary in event.choices:
			_new_game()
			events = _sys("events")
			economy = _sys("economy")
			_open_quiet()
			var label: String = "%s / %s" % [event.id, choice.id]
			free_choice = free_choice or float(choice.effects.get("cash", 0.0)) >= 0.0
			_code(events.trigger_event(event.id), GameConstants.OK, "%s : déclenché" % label)
			_check(events.is_event_active(event.id), "%s : actif" % label)
			_code(_cmd("resolve_event", {"event_id": event.id, "choice_id": "inconnu"}), GameConstants.ERR_NOT_FOUND, "%s : réponse inconnue refusée" % label)
			var cash: float = economy.get_cash()
			var reputation: float = economy.get_reputation()
			var relations: Dictionary = _sys("narrative").get_all_relationships()
			_code(_cmd("resolve_event", {"event_id": event.id, "choice_id": choice.id}), GameConstants.OK, "%s : résolu" % label)
			_near(economy.get_cash() - cash, float(choice.effects.get("cash", 0.0)), "%s : effet sur la caisse" % label)
			_near(economy.get_reputation() - reputation, float(choice.effects.get("reputation", 0.0)), "%s : effet sur la réputation" % label)
			for villager: String in choice.effects.get("relationship", {}):
				_near(_sys("narrative").get_relationship(villager), clampf(relations[villager] + choice.effects.relationship[villager], 0.0, 100.0), "%s : relation avec %s" % [label, villager])
			_code(_cmd("resolve_event", {"event_id": event.id, "choice_id": choice.id}), GameConstants.ERR_ALREADY_DONE, "%s : une seule réponse" % label)
			_run(event.duration_sec + 1.0)
			_check(not events.is_event_active(event.id), "%s : terminé après sa durée" % label)
		_check(free_choice, "%s : au moins une réponse gratuite" % event.id)
		# Sans réponse, l'événement se ferme sans conséquence.
		_new_game()
		_open_quiet()
		_sys("events").trigger_event(event.id)
		var before: float = _sys("economy").get_cash()
		_run(event.duration_sec + 1.0)
		_check(not _sys("events").is_event_active(event.id) and _sys("events").get_history().back().choice_id == "", "%s : se ferme sans réponse" % event.id)
		_near(_sys("economy").get_cash(), before, "%s : sans réponse, caisse inchangée" % event.id)
	# Un choix trop cher est refusé sans effet.
	_new_game()
	_open_quiet()
	_sys("economy").debit(_sys("economy").get_cash(), "purchase")
	_sys("events").trigger_event("village_festival")
	_code(_cmd("resolve_event", {"event_id": "village_festival", "choice_id": "free_round"}), GameConstants.ERR_INSUFFICIENT_FUNDS, "une tournée sans argent est refusée")
	# Tirage du jour : au plus deux, jamais avant le jour minimal.
	var counts: Dictionary = {}
	for i: int in 1000:
		var day: int = i % 5 + 1
		_sys("events").schedule_day(day)
		var schedule: Array = _sys("events").get_schedule()
		if schedule.size() > 2:
			_check(false, "plus de deux événements dans la journée", schedule)
		for entry: Dictionary in schedule:
			counts[entry.event_id] = counts.get(entry.event_id, 0) + 1
			if day < _data.get_event(entry.event_id).min_day:
				_check(false, "%s tiré trop tôt" % entry.event_id, day)
	_check(counts.size() == 8, "les 8 événements sortent du tirage", counts)


func _test_event_effects() -> void:
	var events: SimSystem = _sys("events")
	var maintenance: SimSystem = _sys("maintenance")
	var customers: SimSystem = _sys("customers")
	_open_quiet()
	var normal: float = _data.get_customer_profile("ouvrier_chantier").patience_sec
	events.trigger_event("race_debate")
	var id: String = customers.spawn_customer("ouvrier_chantier")
	_near(customers.get_customer(id).patience, normal * 0.9, "débat : patience × 0,9")
	customers._remove(id)
	_cmd("resolve_event", {"event_id": "race_debate", "choice_id": "side_rene"})
	id = customers.spawn_customer("ouvrier_chantier")
	_near(customers.get_customer(id).patience, normal, "débat résolu : patience normale")
	customers._remove(id)
	_near(maintenance._modifier("cleanliness_decay_mult"), 1.0, "salissure normale")
	events.trigger_event("village_festival")
	_near(maintenance._modifier("cleanliness_decay_mult"), 1.3, "fanfare : salissure × 1,3")
	var clean: float = maintenance.get_cleanliness()
	id = customers.spawn_customer("ouvrier_chantier")
	_near(clean - maintenance.get_cleanliness(), 0.45 * 1.3, "fanfare : un client salit 0,585")
	customers._remove(id)
	customers._traffic = 0.0
	var festive: float = _traffic_gain()
	_cmd("resolve_event", {"event_id": "village_festival", "choice_id": "festival_menu"})
	_check(events.is_event_active("village_festival"), "l'affluence survit à la réponse")
	_near(_traffic_gain(), festive, "affluence maintenue après la réponse", 0.001)
	_run(181.0)
	customers._traffic = -1.0e6
	maintenance._cleanliness = 72.0
	_near(festive / _traffic_gain(), 1.4, "fanfare : arrivées × 1,4", 0.02)
	events.trigger_event("coffee_breakdown")
	_check(not maintenance.is_station_usable("coffee_machine_1"), "« La machine fait grève » casse la machine")
	_cmd("resolve_event", {"event_id": "coffee_breakdown", "choice_id": "call_patrick"})
	_run(33.0)
	_check(maintenance.is_station_usable("coffee_machine_1"), "Patrick remet la machine en marche")
	# Squatteur : deux des chaises restantes ne servent plus.
	var chairs: int = 0
	for item: Dictionary in _sys("construction").get_furniture_list():
		if item.furniture_id == "bistro_chair":
			chairs += 1
	var brain: CustomerBrain = CustomerBrain.new()
	var guest: Dictionary = customers.get_customer(customers.spawn_customer("ouvrier_chantier"))
	var grid: FloorNavigationGrid = _sys("construction").get_navigation()
	events.trigger_event("table_hog")
	var seated: int = 0
	for i: int in chairs + 1:
		var seat: Dictionary = brain._seat(customers, grid, guest)
		if seat.is_empty():
			break
		seated += 1
		var other: String = customers.spawn_customer("ouvrier_chantier")
		customers._active[other].seat = seat
	_check(seated == chairs - 2, "squatteur : 2 places sur %d sont perdues" % chairs, seated)
	_bus.age_check_resolved.emit("x", true, false)
	var cash: float = _sys("economy").get_cash()
	events.trigger_event("mayor_inspection")
	_near(_sys("economy").get_cash(), cash - 120.0, "l'inspection du Maire encaisse l'amende")


func _traffic_gain() -> float:
	var customers: SimSystem = _sys("customers")
	_sys("maintenance")._cleanliness = 72.0
	_sys("economy").change_reputation(35.0 - _sys("economy").get_reputation(), "event")
	customers._traffic = -100.0
	customers._arrivals(_sys("day_cycle"), 10.0)
	return customers._traffic + 100.0


# --- Histoire ------------------------------------------------------------------------------

func _test_dialogues() -> void:
	var dialogues: Array = _data.get_dialogues()
	_check(dialogues.size() == 42, "42 dialogues")
	var locale: Node = root.get_node("LocalizationManager")
	var english: Translation = TranslationServer.get_translation_object("en")
	var leaves: int = 0
	var ids: Dictionary = {}
	for dialogue: Dictionary in dialogues:
		_check(not ids.has(dialogue.id), "%s : identifiant unique" % dialogue.id)
		ids[dialogue.id] = true
		var nodes: Dictionary = {}
		for node: Dictionary in dialogue.nodes:
			nodes[node.id] = node
			_check(str(node.text_fr).strip_edges() != "" and str(english.get_message(node.text_key)) not in ["", node.text_key], "%s.%s : texte FR et EN" % [dialogue.id, node.id])
			for choice: Dictionary in node.choices:
				_check(str(choice.label_fr) != "" and str(english.get_message(choice.label_key)) not in ["", choice.label_key], "%s.%s.%s : réponse FR et EN" % [dialogue.id, node.id, choice.id])
		var reached: Dictionary = {}
		var paths: Array = [[]]
		while not paths.is_empty():
			var path: Array = paths.pop_back()
			var active: Dictionary = _replay(dialogue, path)
			if active.is_empty():
				leaves += 1
				continue
			if not _check(active.get("dialogue_id") == dialogue.id and not active.node.is_empty(), "%s : nœud valide après %s" % [dialogue.id, path], active):
				continue
			reached[active.node_id] = true
			if not _check(path.size() < 12, "%s : pas de boucle" % dialogue.id):
				continue
			for choice: Dictionary in active.node.choices:
				paths.append(path + [choice.id])
		_check(reached.size() == nodes.size(), "%s : tous les nœuds sont atteignables" % dialogue.id, [reached.keys(), nodes.keys()])
	_check(leaves >= 42, "chaque dialogue a une fin", leaves)
	print("    %d fins de dialogue jouées" % leaves)
	_check(locale != null, "gestionnaire de langue présent")
	# Présence du personnage : personne n'est dans le bar à 6 h 30.
	_new_game()
	_goto(GameConstants.PLAYER_SPAWNS[0])
	_anomaly(_cmd("start_dialogue", {"villager_id": "gerard"}).ok and _sys("customers").get_customers().is_empty(),
			"on peut parler à Gérard à 6 h 30, bar fermé, alors qu'il n'est pas là")


## Rejoue un dialogue depuis le début avec des conditions forcées.
func _replay(dialogue: Dictionary, path: Array) -> Dictionary:
	var narrative: SimSystem = _sys("narrative")
	var economy: SimSystem = _sys("economy")
	var conditions: Dictionary = dialogue.get("conditions", {})
	narrative._active.clear()
	narrative._seen.clear()
	narrative._flags.clear()
	narrative._read.clear()
	for flag: String in conditions.get("flags", []):
		narrative._flags[flag] = true
	for letter: String in conditions.get("letters_read", []):
		narrative._read.append(letter)
	narrative._last_day = int(conditions.get("min_day", 1))
	narrative._relationships[dialogue.speaker_id] = float(conditions.get("min_relationship", minf(50.0, conditions.get("max_relationship", 100.0))))
	economy.change_reputation(clampf(50.0, conditions.get("min_reputation", 0.0), conditions.get("max_reputation", 100.0)) - economy.get_reputation(), "event")
	if economy.get_cash() < 500.0:
		economy.credit(1000.0, "event")
	if conditions.has("upgrade"):
		_buy_with_prerequisites(conditions.upgrade)
	var started: Dictionary = narrative.handle_command(1, "start_dialogue", {"villager_id": dialogue.speaker_id, "dialogue_id": dialogue.id})
	if not _check(started.ok, "%s : s'ouvre quand ses conditions sont remplies" % dialogue.id, started):
		return {}
	for choice: String in path:
		var active: Dictionary = narrative.get_active_dialogue(1)
		var result: Dictionary = narrative.handle_command(1, "dialogue_choice", {"dialogue_id": dialogue.id, "node_id": active.node_id, "choice_id": choice})
		if not _check(result.ok, "%s : réponse %s acceptée" % [dialogue.id, choice], result):
			return {}
	return narrative.get_active_dialogue(1)


func _test_letters() -> void:
	var narrative: SimSystem = _sys("narrative")
	var economy: SimSystem = _sys("economy")
	var letters: Array = _data.get_letters()
	_check(letters.size() == 5, "5 lettres")
	for letter: Dictionary in letters:
		_check(str(letter.get("body_fr", letter.get("text_fr", ""))).length() > 40, "%s a un texte" % letter.id, letter.keys())
	_check(narrative.get_unlocked_letters() == ["letter_1"], "seule la première lettre est là au départ", narrative.get_unlocked_letters())
	_code(_cmd("read_letter", {"letter_id": "letter_5"}), GameConstants.ERR_PREREQ_MISSING, "la dernière lettre est fermée")
	_code(_cmd("read_letter", {"letter_id": "letter_1"}), GameConstants.OK, "lecture de la première")
	economy.credit(4000.0, "event")
	_cmd("pay_debt", {"amount": 750.0})
	_check("letter_2" in narrative.get_unlocked_letters(), "750 € remboursés ouvrent la deuxième")
	_check("letter_3" not in narrative.get_unlocked_letters(), "la troisième attend")
	narrative._relationships["rene"] = 75.0
	narrative._last_day = 4
	narrative._refresh_story()
	_check("letter_3" in narrative.get_unlocked_letters(), "jour 4 et René à 75 ouvrent la troisième")
	_cmd("pay_debt", {"amount": 1500.0})
	_check("letter_4" in narrative.get_unlocked_letters() and "letter_5" not in narrative.get_unlocked_letters(), "2 250 € remboursés ouvrent la quatrième")
	_cmd("pay_debt", {"amount": 750.0})
	_check("letter_5" in narrative.get_unlocked_letters(), "la dette soldée ouvre la cinquième")
	for letter: Dictionary in letters:
		_code(_cmd("read_letter", {"letter_id": letter.id}), GameConstants.OK, "lecture de %s" % letter.id)
	_check(narrative.get_read_letters().size() == 5, "les 5 lettres sont lues")


## GAME_DESIGN §2 promet un avantage à 75 de relation pour chaque habitué.
func _test_perks() -> void:
	var narrative: SimSystem = _sys("narrative")
	var economy: SimSystem = _sys("economy")
	var customers: SimSystem = _sys("customers")
	for villager: String in narrative._relationships.keys():
		narrative._relationships[villager] = 100.0
	_open_quiet()
	var gerard: String = customers.spawn_customer("gerard")
	_until(func() -> bool: return _state(gerard) == "waiting_order", 40.0)
	var id: String = customers.spawn_customer("ouvrier_chantier")
	_near(customers.get_customer(id).patience, 55.0 * 1.1, "BUG avantage de Gérard absent : patience +10 % quand il est au comptoir")
	customers.send_everyone_home()
	economy.credit(5000.0, "event")
	var articles: Array = []
	var record: Callable = func(_value: float, delta: float, _reason: String) -> void: articles.append(delta)
	_bus.reputation_changed.connect(record)
	for day: int in 7:
		if not _sys("day_cycle").is_open():
			_open_quiet()
		_end_day()
		_cmd("next_day")
	_bus.reputation_changed.disconnect(record)
	_check(articles.any(func(delta: float) -> bool: return is_equal_approx(delta, 3.0)), "BUG avantage de Camille absent : un article favorable (+3) par semaine", articles)
	# Patrick : la réparation à 45 € doit être accessible par une commande de joueur.
	_sys("maintenance").break_down("tap_dispenser_1")
	_at("tap_dispenser_1")
	var before: float = economy.get_cash()
	var offered: bool = false
	for action: String in ["repair_patrick", "call_patrick", "repair_with_patrick", "repair_paid"]:
		offered = offered or _cmd("interact_station", {"station_id": "tap_dispenser_1", "action": action}).ok
	_check(offered and economy.get_cash() < before, "BUG réparation par Patrick inaccessible : repair_with_patrick n'est appelé par aucune commande")


func _source_uses(needle: String, excluded: Array[String]) -> Array[String]:
	var found: Array[String] = []
	var folders: Array[String] = ["res://scripts"]
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for child: String in DirAccess.get_directories_at(folder):
			folders.append(folder.path_join(child))
		for file: String in DirAccess.get_files_at(folder):
			if file.ends_with(".gd") and file not in excluded:
				for line: String in FileAccess.get_file_as_string(folder.path_join(file)).split("\n"):
					if line.contains(needle) and not line.strip_edges().begins_with("#"):
						found.append(file)
	return found


## Clés écrites dans les données mais jamais lues par le code du jeu.
func _test_dead_effects() -> void:
	_check(not _source_uses("blocks_delivery_zone", []).is_empty(), "BUG « blocks_delivery_zone » sans effet : la livraison d'un autre village ne bloque rien")
	_check(not _source_uses("reputation_weight", ["data_loader.gd"]).is_empty(), "BUG « reputation_weight » sans effet : GAME_DESIGN §4.1 pondère la réputation par produit")
	_check(not _source_uses("tray_capacity", ["data_loader.gd", "upgrade_system.gd"]).is_empty(), "BUG « tray_capacity » sans effet : les plateaux ne portent rien de plus")


# --- Langue et interface --------------------------------------------------------------------

func _test_locale() -> void:
	var locale: Node = root.get_node("LocalizationManager")
	var rows: Array = []
	var file: FileAccess = FileAccess.open("res://translations/strings.csv", FileAccess.READ)
	var header: PackedStringArray = file.get_csv_line()
	_check(Array(header) == ["keys", "fr", "en"], "en-tête du CSV", header)
	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row.size() >= 3 and row[0] != "":
			rows.append(row)
	_check(rows.size() > 1000, "plus de 1 000 textes", rows.size())
	for language: Array in [["fr", 1], ["en", 2]]:
		locale.set_locale(language[0])
		_check(TranslationServer.get_locale().begins_with(language[0]), "langue active : %s" % language[0])
		var bad: Array = []
		for row: PackedStringArray in rows:
			if str(locale.translate_key(row[0])) in ["", row[0]]:
				bad.append(row[0])
		_check(bad.is_empty(), "%s : aucune clé vide ou brute" % language[0], bad)
	var codes: Array = []
	var constants: Dictionary = (GameConstants as Script).get_script_constant_map()
	for name: String in constants:
		if name.begins_with("ERR_") or name == "OK":
			codes.append(constants[name])
	_check(codes.size() >= 15, "codes de résultat trouvés", codes.size())
	for language: String in ["fr", "en"]:
		locale.set_locale(language)
		for code: String in codes:
			_check(str(locale.translate_key("RESULT_" + code)) not in ["", "RESULT_" + code], "%s : RESULT_%s traduit" % [language, code])
	# Mêmes variables entre accolades dans les deux langues.
	var regex: RegEx = RegEx.create_from_string("\\{[a-z_0-9]+\\}")
	for row: PackedStringArray in rows:
		var sets: Array = []
		for column: int in [1, 2]:
			var names: Array = regex.search_all(row[column]).map(func(found: RegExMatch) -> String: return found.get_string())
			names.sort()
			sets.append(names)
		if sets[0] != sets[1]:
			_check(false, "%s : variables différentes en FR et EN" % row[0], sets)
	locale.set_locale("en")
	var espresso: String = locale.localize_entry(_data.get_product("espresso_vallee"))
	locale.set_locale("fr")
	_check(espresso != "" and locale.localize_entry(_data.get_product("espresso_vallee")) != "", "noms de produits localisés")


func _buttons(node: Node) -> Array:
	var found: Array = []
	for child: Node in node.get_children():
		if child is BaseButton:
			found.append(child)
		found.append_array(_buttons(child))
	return found


func _is_wired(button: BaseButton) -> bool:
	for event: String in ["pressed", "toggled", "item_selected", "button_down", "button_up"]:
		if button.has_signal(event) and not button.get_signal_connection_list(event).is_empty():
			return true
	return false


func _dead_buttons(screen: Control) -> Array:
	var deferred: Array = DEFERRED_CONTROLS.map(func(name: String) -> Variant: return screen.get(name) if name in screen else null)
	return _buttons(screen).filter(func(button: BaseButton) -> bool: return not button in deferred and not _is_wired(button)).map(
			func(button: BaseButton) -> String: return "%s « %s »" % [screen.get_path_to(button), button.get("text")])


func _test_ui_scenes() -> void:
	_open_quiet()
	_sys("economy").credit(2000.0, "event")
	_sys("customers").spawn_customer("retraite_matinal")
	var scenes: Array = Array(DirAccess.get_files_at(UI_DIR)).map(func(file: String) -> String: return file.trim_suffix(".remap")).filter(func(file: String) -> bool: return file.ends_with(".tscn"))
	_check(scenes.size() == 18, "18 écrans", scenes)
	for language: String in ["fr", "en"]:
		root.get_node("LocalizationManager").set_locale(language)
		for file: String in scenes:
			var packed: PackedScene = load(UI_DIR + file)
			if not _check(packed != null and packed.can_instantiate(), "%s se charge" % file):
				continue
			var screen: Control = packed.instantiate()
			root.add_child(screen)
			screen.show()
			if screen.has_method("refresh"):
				screen.call("refresh")
			await process_frame
			await process_frame
			_check(screen.get_child_count() > 0, "%s n'est pas vide" % file)
			var buttons: Array = _buttons(screen)
			_check(buttons.size() > 0 or file == "HUDController.tscn", "%s a des boutons" % file, buttons.size())
			var dead: Array = _dead_buttons(screen)
			_check(dead.is_empty(), "%s (%s) : aucun bouton mort" % [file, language], dead)
			var raw: Array = _raw_keys(screen)
			_check(raw.is_empty(), "%s (%s) : aucune clé de traduction affichée" % [file, language], raw)
			screen.queue_free()
			await process_frame
	root.get_node("LocalizationManager").set_locale("fr")


## Textes affichés qui ressemblent à une clé non traduite (EN_MAJUSCULES_AVEC_SOULIGNÉS).
func _raw_keys(node: Node) -> Array:
	var regex: RegEx = RegEx.create_from_string("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$")
	var found: Array = []
	for child: Node in node.get_children():
		if (child is Label or child is Button) and regex.search(child.text) != null:
			found.append(child.text)
		found.append_array(_raw_keys(child))
	return found


func _test_main_scene() -> void:
	_sim.free()
	_sim = null
	_router.reset_state()
	var main: Node = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(not main.is_in_game() and main._main_menu.visible, "Main.tscn s'ouvre sur le menu principal")
	main._main_menu.new_game_requested.emit()
	await process_frame
	await process_frame
	_check(main.is_in_game() and main.get_hud() != null and main.get_player() != null, "« Nouvelle partie » lance le jeu")
	_sim = main.get_simulation()
	var hud: Node = main.get_hud()
	for panel: String in ["inventory", "suppliers", "construction", "employees", "upgrades", "dashboard", "quests", "pause"]:
		if not _check(hud.get_panel(panel) != null, "le HUD possède le panneau %s" % panel):
			continue
		hud.open_panel(panel)
		await process_frame
		_check(hud.get_panel(panel).visible, "%s s'ouvre" % panel)
		var dead: Array = _dead_buttons(hud.get_panel(panel))
		_check(dead.is_empty(), "%s : aucun bouton mort en jeu" % panel, dead)
		if panel != "pause":
			await _press_everything(hud, panel)
		hud.close_panel(panel)
		_check(not hud.get_panel(panel).visible, "%s se ferme" % panel)
	hud.open_panel("pause")
	_check(_sys("day_cycle").is_paused(), "le menu Pause arrête le temps en solo")
	hud.close_panel("pause")
	_check(not _sys("day_cycle").is_paused(), "fermer la pause relance le temps")
	main.leave_to_main_menu()
	_sim = null
	await process_frame
	await process_frame
	_check(not main.is_in_game() and main._main_menu.visible, "retour au menu")
	main.queue_free()
	await process_frame


## Appuie sur chaque bouton actif. Une erreur de script fait échouer test_runner.sh.
func _press_everything(hud: Node, panel: String) -> void:
	_sys("economy").credit(9000.0, "event")
	var pressed: int = 0
	# Un appui peut reconstruire la liste : on la relit à chaque tour.
	for index: int in 80:
		if not hud.get_panel(panel).visible:
			hud.open_panel(panel)
			await process_frame
		var buttons: Array = _buttons(hud.get_panel(panel))
		if index >= buttons.size():
			break
		if buttons[index].disabled or not buttons[index].is_visible_in_tree():
			continue
		if buttons[index] is OptionButton:
			buttons[index].item_selected.emit(buttons[index].item_count - 1)
		elif buttons[index].toggle_mode:
			buttons[index].button_pressed = not buttons[index].button_pressed
		else:
			buttons[index].pressed.emit()
		pressed += 1
		await process_frame
		# Le 6e message affiché gèle le HUD (testé à part) : la liste reste vide ici.
		for toast: Node in hud._toasts_vbox.get_children():
			toast.free()
		_router._command_times.clear()
	_check(pressed > 0, "%s : au moins un bouton actif" % panel)
	print("    %s : %d boutons pressés sans erreur" % [panel, pressed])


## Une boucle sans fin tuerait la suite : le HUD tourne dans un second processus, surveillé.
func _test_toast_flood() -> void:
	var script: String = ProjectSettings.globalize_path((get_script() as Script).resource_path)
	var pid: int = OS.create_process(OS.get_executable_path(), ["--headless", "--path",
			ProjectSettings.globalize_path("res://"), "-s", script, "--", "--toast-child"])
	if not _check(pid > 0, "le second processus démarre"):
		return
	var deadline: int = Time.get_ticks_msec() + 15000
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		OS.delay_msec(100)
	var is_frozen: bool = OS.is_process_running(pid)
	if is_frozen:
		OS.kill(pid)
	_check(not is_frozen, "BUG CRITIQUE le jeu gèle au 6e message en moins de 4 s : boucle sans fin dans hud_controller.gd, show_toast()")


## Six actions refusées de suite, comme un joueur qui insiste loin du comptoir.
func _toast_child() -> void:
	await process_frame
	root.get_node("SaveManager").set_save_dir("/tmp/ldc_qa_sim_%d" % OS.get_process_id())
	var main: Node = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.start_new_solo_game()
	await process_frame
	for i: int in 6:
		root.get_node("CommandRouter").submit("close_bar")
		await process_frame
	quit(0)
