extends SceneTree
## QA T4-01B : section 18, étapes 1 à 13, de Main.tscn au rechargement. Étapes 14 à 17 : test_multiplayer_4p.sh.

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


## Les écrans sont pilotés par leurs vrais boutons, la machine et le carton par le regard
## et la touche d'interaction. Le temps est avancé pas à pas pour rester reproductible.
const SETTINGS_PATH: String = "user://settings.cfg"
const SLOT: String = "qa_e2e"

var _main: Node
var _step_number: int = 0
var _before: Dictionary = {}


func _initialize() -> void:
	var settings: PackedByteArray = FileAccess.get_file_as_bytes(SETTINGS_PATH)
	await _setup("e2e")
	# Réglages connus : journée de 900 s, tutoriel affiché.
	var utils: Script = load("res://scripts/ui/ui_utils.gd")
	utils.call("save_day_duration", 900.0)
	utils.call("set_tutorial_dismissed", false)
	root.get_node("LocalizationManager").set_locale("fr")
	await _step("Lancer le jeu", _launch)
	await _step("Nouvelle partie", _new)
	await _step("Ouvrir le bar", _open)
	await _step("Préparer un café et servir un client", _serve)
	await _step("Encaisser", _checkout)
	await _step("Servir une matinée de clients", _serve_more)
	await _step("Commander au fournisseur", _order)
	await _step("Recevoir le carton et remplir le rayon", _receive)
	await _step("Finir la journée", _end_day)
	await _step("Acheter une amélioration", _buy)
	await _step("Vérifier son effet", _effect)
	await _step("Sauvegarder", _save)
	await _step("Quitter puis relancer", _restart)
	await _step("Recharger et vérifier la persistance", _reload)
	await _step("Rejouer après le chargement", _play_again)
	if settings.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	else:
		FileAccess.open(SETTINGS_PATH, FileAccess.WRITE).store_buffer(settings)
	_main.leave_to_main_menu()
	_main.queue_free()
	_sim = null
	await process_frame
	_finish("test_e2e_17_steps")


func _step(title: String, body: Callable) -> void:
	_step_number += 1
	var failed: int = _failures.size()
	var count: int = _passed
	await body.call()
	await _frames(2)
	print("%s  étape %02d — %s (%d vérifications)" % ["ok  " if _failures.size() == failed else "FAIL", _step_number, title,
			_passed - count + _failures.size() - failed])


func _sys(id: String) -> SimSystem:
	return _sim.get_system(id)


## Laisse passer des images. Les messages sont retirés à mesure : le 6e gèlerait le HUD
## (bug couvert par test_simulation_and_npc).
func _frames(count: int) -> void:
	for i: int in count:
		await process_frame
		if _main != null and is_instance_valid(_main) and _main.get_hud() != null:
			for toast: Node in _main.get_hud()._toasts_vbox.get_children():
				toast.free()


func _advance(seconds: float) -> void:
	for i: int in ceili(seconds):
		_sim.step_fixed(1.0)
	await _frames(1)


func _until(condition: Callable, seconds: float) -> bool:
	for i: int in ceili(seconds * 5.0):
		if condition.call():
			return true
		_sim.step_fixed(0.2)
		if i % 10 == 0:
			await _frames(1)
	return condition.call()


func _press(button: Button, label: String) -> void:
	if _check(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled, "bouton utilisable : %s" % label):
		button.pressed.emit()
	await _frames(2)


func _button_named(node: Node, text: String) -> Button:
	for child: Node in node.get_children():
		if child is Button and child.text == text and child.is_visible_in_tree():
			return child
		var found: Button = _button_named(child, text)
		if found != null:
			return found
	return null


func _text(key: String, args: Dictionary = {}) -> String:
	return root.get_node("LocalizationManager").translate_key(key, args)


## Place le joueur, le tourne vers la cible et attend que le rayon la touche.
func _look(from: Vector3, target: Vector3) -> Dictionary:
	var player: Node3D = _main.get_player()
	player.global_position = from
	player.velocity = Vector3.ZERO
	await _physics(8)
	var eye: Vector3 = player.camera.global_position
	var flat: Vector2 = Vector2(target.x - eye.x, target.z - eye.z)
	player.rotation.y = atan2(-flat.x, -flat.y)
	player.camera.rotation.x = atan2(target.y - eye.y, flat.length())
	await _physics(4)
	return player.interaction._focus


func _physics(count: int) -> void:
	for i: int in count:
		await physics_frame
	await _frames(1)


func _key(action: String) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventAction = InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
	await _frames(3)


func _stand(position: Vector3) -> void:
	_main.get_player().global_position = Vector3(position.x, 0.0, position.z)
	_goto(position)
	await _frames(1)


func _state(id: String) -> String:
	return _sys("customers").get_customer(id).get("state", "gone")


# --- Étapes ------------------------------------------------------------------------------------

func _launch() -> void:
	_main = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(_main)
	await _frames(3)
	_check(_main._main_menu.visible and not _main.is_in_game(), "le menu principal est affiché")
	_check(root.get_node("DataLoader").get_errors().is_empty(), "les données se chargent sans erreur", root.get_node("DataLoader").get_errors())


func _new() -> void:
	await _press(_main._main_menu._btn_new, "Nouvelle partie")
	_check(_main.is_in_game() and _main.get_hud() != null and _main.get_player() != null, "la partie démarre avec un HUD et un joueur")
	_sim = _main.get_simulation()
	_sim.set_physics_process(false)
	_seed(20260117)
	_check(_sys("day_cycle").get_day() == 1 and _sys("economy").get_cash() == 450.0 and _sys("economy").get_debt() == 3000.0, "jour 1, 450 €, 3 000 € de dette")
	_check(not _main._main_menu.visible, "le menu est masqué")
	if _check(_main._tutorial != null, "le tutoriel s'affiche le premier jour"):
		await _press(_main._tutorial._btn_skip, "passer le tutoriel")
		_check(_main._tutorial == null, "le tutoriel se ferme")
	_check(_sys("players").get_player(1).get("name", "") != "", "le joueur local est enregistré")


func _open() -> void:
	await _press(_main.get_hud()._btn_bar_toggle, "Ouvrir le bar")
	_check(_sys("day_cycle").is_open(), "le bar est ouvert")
	_check(_main.get_hud()._btn_bar_toggle.text == _text("ACTION_CLOSE_BAR"), "le bouton propose maintenant de fermer")
	_sim.step_fixed(0.1)
	_sys("customers")._traffic = -1.0e6
	_sys("customers")._visits.clear()
	_sys("events")._schedule.clear()


var _client: String = ""


func _serve() -> void:
	var customers: SimSystem = _sys("customers")
	for i: int in 40:
		_client = customers.spawn_customer("retraite_matinal")
		await _until(func() -> bool: return _state(_client) in ["waiting_order", "gone"], 40.0)
		var lines: Array = customers.get_customer(_client).get("order", {}).get("lines", [])
		var by_hand: Array = lines.filter(func(line: Dictionary) -> bool: return not line.served)
		if by_hand.size() == 1 and by_hand[0].product_id == "espresso_vallee":
			break
		if customers._active.has(_client):
			customers.depart(customers._active[_client], "closed")
	if not _check(_state(_client) == "waiting_order", "un client attend son café", _state(_client)):
		return
	var focus: Dictionary = await _look(Vector3(-5.25, 0, -4.0), Vector3(-5.25, 1.05, -4.75))
	if not _check(focus.get("id") == "coffee_machine_1" and not focus.interactions.is_empty(), "le regard trouve la machine à café", focus):
		return
	_check(focus.interactions[0].payload.product_id == "espresso_vallee", "la première action prépare un petit noir")
	await _key("interact")
	_check(not _sys("maintenance").get_stations_state().coffee_machine_1.job.is_empty(), "la touche d'interaction lance la préparation")
	await _advance(6.0)
	_check(_sys("inventory").get_items().size() == 1, "la tasse est prête")
	focus = await _look(Vector3(-5.25, 0, -4.0), Vector3(-5.25, 1.05, -4.75))
	_check(not focus.is_empty() and focus.interactions[0].action == "pickup", "la machine propose de prendre la tasse", focus)
	await _key("interact")
	var held: Dictionary = _sys("players").get_held_item(1)
	_check(held.get("product_id") == "espresso_vallee", "le joueur tient le petit noir", held)
	await _stand(customers.get_customer(_client).position + Vector3(0, 0, -1.5))
	_code(await _router.submit_and_wait("serve_customer", {"customer_id": _client, "item_id": held.get("item_id", "")}), GameConstants.OK, "service")
	_check(_sys("players").get_held_item(1).is_empty(), "la tasse est servie")


func _checkout() -> void:
	_check(await _until(func() -> bool: return _state(_client) == "paying", 60.0), "le client vient payer", _state(_client))
	await _stand(_sys("customers").get_customer(_client).position + Vector3(0, 0, -1.0))
	var cash: float = _sys("economy").get_cash()
	_code(await _router.submit_and_wait("checkout_customer", {"customer_id": _client, "phase": "begin"}), GameConstants.OK, "ouverture de la caisse")
	await _frames(2)
	var modal: Control = _main.get_hud().get_panel("checkout")
	_check(modal.visible and modal._customer_id == _client, "la fenêtre d'encaissement s'ouvre pour ce client")
	await _press(modal._btn_cash, "Encaisser en espèces")
	var sales: Array = _sys("economy").get_ledger().filter(func(entry: Dictionary) -> bool: return entry.reason == "sale")
	_check(sales.size() == 1 and _sys("economy").get_cash() > cash, "une vente, une seule, est créditée", sales)
	_check(not modal.visible, "la fenêtre se referme")
	_check(_main.get_hud()._lbl_cash.text.contains("%.2f" % _sys("economy").get_cash()) or _main.get_hud()._lbl_cash.text.contains(("%.2f" % _sys("economy").get_cash()).replace(".", ",")), "le HUD affiche la nouvelle caisse", _main.get_hud()._lbl_cash.text)


func _serve_more() -> void:
	var customers: SimSystem = _sys("customers")
	var served: int = _sys("economy").build_day_report().customers_served
	for i: int in 6:
		var id: String = customers.spawn_customer("parent_presse")
		if not await _until(func() -> bool: return _state(id) in ["paying", "gone"], 60.0) or _state(id) == "gone":
			continue
		await _stand(customers.get_customer(id).position + Vector3(0, 0, -1.0))
		_code(await _router.submit_and_wait("checkout_customer", {"customer_id": id}), GameConstants.OK, "client %d encaissé" % (i + 1))
	_check(_sys("economy").build_day_report().customers_served >= served + 4, "au moins quatre clients de plus", _sys("economy").build_day_report().customers_served)


func _order() -> void:
	var hud: Node = _main.get_hud()
	hud.open_panel("suppliers")
	await _frames(2)
	var panel: Control = hud.get_panel("suppliers")
	var tab: int = 0
	var suppliers: Array = _data.get_all_suppliers()
	for i: int in suppliers.size():
		if suppliers[i].id == "torrefaction_vallee":
			tab = i
	panel._tabs.current_tab = tab
	await _frames(2)
	_check(panel._supplier_order_btns.torrefaction_vallee.disabled, "commander est bloqué tant que le panier est vide")
	await _press(_button_named(panel._tabs.get_child(tab), "+"), "+ (espresso)")
	await _press(_button_named(panel._tabs.get_child(tab), "+"), "+ (espresso)")
	var cash: float = _sys("economy").get_cash()
	await _press(panel._supplier_order_btns.torrefaction_vallee, "Commander")
	_check(_sys("suppliers").get_pending_orders().size() == 1, "une commande est en route")
	_near(_sys("economy").get_cash(), cash - (2 * 30 * 0.4 + 9.0), "deux cartons et la livraison sont payés")
	hud.close_all_panels()
	await _frames(1)


func _receive() -> void:
	var inventory: SimSystem = _sys("inventory")
	_check(await _until(func() -> bool: return not inventory.get_crates().is_empty(), 200.0), "la livraison arrive")
	await _frames(3)
	var crate: Dictionary = inventory.get_crates()[0]
	var stock: int = inventory.get_quantity(crate.product_id, "reserve")
	var bodies: Array = _main.get_world().find_children("*", "StaticBody3D", true, false).filter(
			func(body: Node) -> bool: return "crate_id" in body and body.crate_id == crate.crate_id)
	_anomaly(bodies.size() > 1, "chaque carton est affiché en double (WorldSessionBinder et InteractionController)", bodies.size())
	var focus: Dictionary = await _look(crate.position + Vector3(0, 0, 1.2), crate.position + Vector3(0, 0.12, 0))
	# Le socle de la zone de livraison (0,25 m) dépasse le carton posé dessus (0,22 m).
	_anomaly(focus.get("type") == "delivery_zone", "le regard touche la zone de livraison, jamais le carton : on ne peut pas le prendre en main", focus.get("id"))
	if _check(not focus.is_empty() and focus.interactions[0].cmd_type == "receive_crate" and focus.interactions[0].payload.crate_id == crate.crate_id,
			"la zone de livraison propose de recevoir le carton", focus):
		await _key("interact")
	_check(inventory.get_crate(crate.crate_id).is_empty(), "la touche d'interaction déballe le carton")
	_check(inventory.get_quantity(crate.product_id, "reserve") == stock + crate.quantity, "la réserve reçoit les unités")
	for other: Dictionary in inventory.get_crates():
		await _stand(other.position)
		_code(await _router.submit_and_wait("receive_crate", {"crate_id": other.crate_id}), GameConstants.OK, "carton suivant")
	await _stand(Vector3(-5.25, 0, -4.0))
	var shelf: int = inventory.get_quantity("espresso_vallee", "shelf")
	var count: int = mini(inventory.get_quantity("espresso_vallee", "reserve"), inventory.get_shelf_capacity("espresso_vallee") - shelf)
	_code(await _router.submit_and_wait("stock_shelf", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee", "quantity": count}), GameConstants.OK, "machine remplie")
	_check(inventory.get_quantity("espresso_vallee", "shelf") == shelf + count, "la machine a ses doses")


func _end_day() -> void:
	await _press(_main.get_hud()._btn_bar_toggle, "Fermer le bar")
	_check(await _until(func() -> bool: return _sys("day_cycle").get_phase() == "summary", 120.0), "le bilan arrive")
	await _frames(3)
	var report: Control = _main.get_hud().get_panel("day_summary")
	_check(report.visible, "l'écran de bilan s'ouvre")
	_check(FileAccess.file_exists(root.get_node("SaveManager").get_save_dir().path_join("autosave.json")), "sauvegarde automatique du soir")
	await _press(report._btn_next_day, "Jour suivant")
	_check(_sys("day_cycle").get_day() == 2 and _sys("day_cycle").get_phase() == "preparation", "jour 2, en préparation")
	_check(not report.visible, "le bilan se ferme")


func _buy() -> void:
	var hud: Node = _main.get_hud()
	hud.open_panel("upgrades")
	await _frames(2)
	var cash: float = _sys("economy").get_cash()
	await _press(_button_named(hud.get_panel("upgrades"), _text("UPGRADES_BUY", {"cost": "80"})), "acheter le Moulin Bien Réglé")
	_check(_sys("upgrades").has_upgrade("svc_moulin_regle"), "l'amélioration est acquise")
	_near(_sys("economy").get_cash(), cash - 80.0, "80 € débités")
	hud.close_all_panels()
	await _frames(1)


func _effect() -> void:
	_near(_sys("upgrades").get_modifier("coffee_prep_time_mult", 1.0), 0.85, "multiplicateur 0,85")
	await _press(_main.get_hud()._btn_bar_toggle, "Ouvrir le bar")
	_sim.step_fixed(0.1)
	_sys("customers")._traffic = -1.0e6
	await _stand(Vector3(-5.25, 0, -4.0))
	var result: Dictionary = await _router.submit_and_wait("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"})
	_code(result, GameConstants.OK, "préparation du jour 2")
	_near(result.data.get("duration_sec", 0.0), 4.5 * 0.85, "le café coule en 3,825 s au lieu de 4,5 s")
	await _advance(5.0)
	_check(_sys("inventory").get_items().size() == 1, "la tasse sort plus vite")


func _snapshot() -> Dictionary:
	return JSON.parse_string(JSON.stringify({
		"day": _sys("day_cycle").get_day(), "phase": _sys("day_cycle").get_phase(), "hour": snappedf(_sys("day_cycle").get_game_hour(), 0.0001),
		"cash": _sys("economy").get_cash(), "debt": _sys("economy").get_debt(), "reputation": snappedf(_sys("economy").get_reputation(), 0.0001),
		"ledger": _sys("economy").get_ledger().size(), "reports": _sys("economy").get_reports().size(),
		"upgrades": _sys("upgrades").get_all_modifiers(), "stock": _data.get_all_products().map(func(p: Dictionary) -> Array:
			return [p.id, _sys("inventory").get_quantity(p.id, "shelf"), _sys("inventory").get_quantity(p.id, "reserve")]),
		"items": _sys("inventory").get_items().size(), "furniture": _sys("construction").get_furniture_list().size(),
		"cleanliness": snappedf(_sys("maintenance").get_cleanliness(), 0.0001), "coffee_uses": _sys("maintenance").get_stations_state().coffee_machine_1.uses,
		"quests": _data.get_quests().map(func(q: Dictionary) -> Dictionary: return _sys("quests").get_quest_progress(q.id)),
		"relations": _sys("narrative").get_all_relationships(), "letters": _sys("narrative").get_unlocked_letters()}))


func _save() -> void:
	_before = _snapshot()
	_main.get_hud().save_requested.emit()
	await _frames(2)
	var screen: Control = _main._save_load_ui
	_check(screen.visible, "l'écran de sauvegarde s'ouvre")
	screen._slot_input.text = SLOT
	await _press(screen._btn_save, "Sauvegarder")
	_check(FileAccess.file_exists(root.get_node("SaveManager").get_save_dir().path_join(SLOT + ".json")), "le fichier est écrit")
	await _press(screen._btn_close, "Fermer")


func _restart() -> void:
	_main.leave_to_main_menu()
	_sim = null
	await _frames(3)
	_check(_router.get_simulation() == null, "plus aucun monde n'est actif")
	_main.queue_free()
	_main = null
	await process_frame
	await process_frame
	_router.reset_state()
	_main = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(_main)
	await _frames(3)
	_check(_main._main_menu.visible, "le jeu relancé affiche le menu")


func _reload() -> void:
	await _press(_main._main_menu._btn_load, "Charger une partie")
	var screen: Control = _main._save_load_ui
	_check(screen.visible, "la liste des parties s'ouvre")
	var row: Node = null
	for card: Node in screen._list_vbox.get_children():
		for label: Node in card.find_children("*", "Label", true, false):
			if label.text.contains(SLOT):
				row = card
	if not _check(row != null, "la partie est dans la liste"):
		return
	await _press(_button_named(row, _text("COMMON_LOAD")), "Charger")
	if not _check(_main.is_in_game(), "la partie est rechargée"):
		return
	_sim = _main.get_simulation()
	_sim.set_physics_process(false)
	var after: Dictionary = _snapshot()
	for key: String in _before:
		# L'horloge a pu avancer de quelques images entre le chargement et la mise en pause du test.
		if key in ["hour", "cleanliness"]:
			_near(after[key], _before[key], "%s conservé" % key, 0.01)
		else:
			_check(after[key] == _before[key], "%s conservé" % key, [_before[key], after[key]])


func _play_again() -> void:
	if _sim == null:
		return
	await _stand(Vector3(-5.25, 0, -4.0))
	var result: Dictionary = await _router.submit_and_wait("prepare_drink", {"station_id": "coffee_machine_1", "product_id": "espresso_vallee"})
	_near(result.data.get("duration_sec", 0.0), 4.5 * 0.85, "l'amélioration agit encore après le chargement")
	await _press(_main.get_hud()._btn_bar_toggle, "Fermer le bar")
	_check(await _until(func() -> bool: return _sys("day_cycle").get_phase() == "summary", 120.0), "le jour 2 se termine aussi")
	_check(_sys("economy").get_reports().size() == 2, "deux bilans dans l'historique", _sys("economy").get_reports().size())
