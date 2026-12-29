extends SceneTree
## QA T4-01B : 10 jours accélérés joués par un joueur simulé, comparés aux cibles de GAME_DESIGN §6.3.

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


## Cible de GAME_DESIGN §6.3, solo « rembourser d'abord » :
## clients, ventes, résultat, caisse le soir, dette, réputation, améliorations.
const TARGETS: Array[Array] = [
	[32, 292, 152, 232, 3000, 38, 5], [36, 341, 178, 278, 3000, 41, 6], [38, 351, 182, 399, 3000, 45, 7],
	[39, 363, 189, 597, 3000, 48, 7], [43, 396, 207, 793, 2962, 51, 7], [44, 404, 214, 396, 2362, 54, 7],
	[40, 372, 195, 358, 2250, 58, 7], [42, 380, 199, 564, 2250, 60, 7], [42, 385, 200, 725, 2206, 63, 7],
	[44, 398, 212, 562, 1831, 66, 7]]
const SEEDS: Array[int] = [11, 23, 37]
const WALK_SPEED: float = 3.2
const CASH_BUFFER: float = 150.0
## Ordre d'achat d'un joueur prudent : d'abord ce qui fait gagner du temps ou des clients.
const WISHLIST: Array[String] = ["svc_moulin_regle", "mkt_ardoise_du_jour", "com_presentoirs_malins", "log_etageres_reserve",
	"com_caisse_rapide", "reno_comptoir_cire", "svc_machine_deux_groupes"]
## Stock visé le matin, en unités.
const STOCK_GOALS: Dictionary = {
	"espresso_vallee": 30, "grand_creme": 18, "chocolat_mamie_jeanne": 10, "limonade_petillante": 12, "menthe_du_lavoir": 8,
	"jus_pomme_coteau": 9, "croissant_fournil": 10, "casse_croute_bourg": 9, "tarte_pommes_simone": 6, "echo_de_loirette": 10,
	"moissons_et_moteurs": 4, "mots_croises_tata_odile": 6, "pastilles_du_clocher": 4, "caramels_du_lavoir": 4,
	"sucette_fanfare": 6, "blondines_saint_remy": 8, "aperitif_vieux_marcel": 6, "loterie_du_clocher": 8}

var _refused: Dictionary = {}
var _spawned: int = 0
var _angry: int = 0
var _breakdowns: int = 0
var _spoiled: float = 0.0


func _initialize() -> void:
	await _setup("soak")
	_bus.customer_spawned.connect(func(_c: Dictionary) -> void: _spawned += 1)
	_bus.customer_left.connect(func(_id: String, reason: String, _satisfaction: float) -> void: _angry += int(reason == "angry"))
	_bus.station_broken_down.connect(func(_id: String) -> void: _breakdowns += 1)
	var runs: Array = []
	for value: int in SEEDS:
		await _section("10 jours joués, graine %d" % value, func() -> void: runs.append(_play_ten_days(value)))
	await _section("Rythme des jours 1 à 10 comparé à GAME_DESIGN §6.3", func() -> void: _compare(runs))
	await _section("10 jours sans jouer : le filet de sécurité tient", _test_idle_bar)
	await _section("10 jours avec les trois employés et une grosse caisse", _test_staffed_bar)
	_finish("test_economy_soak_10days")


func _sys(id: String) -> SimSystem:
	return _sim.get_system(id)


# --- Joueur simulé : toutes ses actions passent par CommandRouter ----------------------------

func _step(seconds: float) -> void:
	var count: int = maxi(1, roundi(seconds * 10.0))
	while count > 0:
		_sim.step_fixed(0.1 * mini(10, count))
		count -= 10


## Marche jusqu'à portée de main : le temps du trajet est simulé.
func _walk(target: Vector3) -> void:
	var from: Vector3 = _sys("players").get_position(1)
	var distance: float = from.distance_to(target)
	if distance > 2.0:
		_step(distance * 1.2 / WALK_SPEED)
	_goto(Vector3(target.x, 0, target.z))


func _act(cmd: String, payload: Dictionary) -> Dictionary:
	var result: Dictionary = _cmd(cmd, payload)
	if not result.ok:
		_refused[result.code] = _refused.get(result.code, 0) + 1
	return result


func _station_position(id: String) -> Vector3:
	return _sys("players")._find_station(id).position


## Fait une seule action utile. Renvoie false s'il n'y a rien à faire.
func _work() -> bool:
	for event: Dictionary in _sys("events").get_active_events():
		if not event.is_resolved:
			for choice: Dictionary in event.choices:
				if _cmd("resolve_event", {"event_id": event.event_id, "choice_id": choice.id}).ok:
					return true
	var customers: SimSystem = _sys("customers")
	var people: Array = customers.get_customers()
	for c: Dictionary in people:
		if c.state == "paying" and not c.age_check_required:
			_walk(c.position)
			if _act("checkout_customer", {"customer_id": c.customer_id, "phase": "begin"}).ok:
				_step(4.5 / _sys("upgrades").get_modifier("checkout_speed_mult", 1.0))
				_act("checkout_customer", {"customer_id": c.customer_id})
			return true
	for c: Dictionary in people:
		if c.state == "waiting_order" and c.age_check_required:
			_walk(c.position)
			_step(3.0)
			_act("age_check", {"customer_id": c.customer_id, "approved": c.age >= 18})
			return true
	for c: Dictionary in people:
		if c.state != "waiting_order":
			continue
		for line: Dictionary in c.order.lines:
			if not line.served and _serve(c.customer_id, line):
				return true
	for id: String in _sys("maintenance").get_stations_state():
		var station: Dictionary = _sys("maintenance").get_stations_state()[id]
		if station.broken and station.job.is_empty():
			_walk(_station_position(id))
			_act("repair_station", {"station_id": id})
			return true
	for spot: Dictionary in _sys("maintenance").get_dirt_spots():
		_walk(spot.position)
		_step(3.0)
		_act("clean_spot", {"spot_id": spot.spot_id})
		return true
	for crate: Dictionary in _sys("inventory").get_crates():
		_walk(crate.position)
		_step(1.0)
		if _act("receive_crate", {"crate_id": crate.crate_id}).ok:
			return true
	return _restock()


func _serve(customer_id: String, line: Dictionary) -> bool:
	var type: String = _data.get_product(line.product_id).station_type
	var station: String = type + "_1"
	var ready: Array = _sys("inventory").get_items().filter(func(item: Dictionary) -> bool: return item.product_id == line.product_id and item.kind == "drink")
	if type == GameConstants.STATION_TOBACCO_COUNTER:
		_walk(_station_position(station))
		if not _act("interact_station", {"station_id": station, "action": "take", "product_id": line.product_id, "quantity": 1}).ok:
			return false
	elif not ready.is_empty():
		_walk(ready[0].position)
		if not _act("pickup_item", {"item_id": ready[0].item_id}).ok:
			return false
	elif _sys("maintenance").is_station_usable(station):
		_walk(_station_position(station))
		return _act("prepare_drink", {"station_id": station, "product_id": line.product_id}).ok
	else:
		return false
	var c: Dictionary = _sys("customers").get_customer(customer_id)
	if c.is_empty() or c.state != "waiting_order" or not _hand_over(c):
		if type == GameConstants.STATION_TOBACCO_COUNTER:
			_sys("players").take_held_item(1)
		else:
			_act("drop_item", {"position": _sys("players").get_position(1)})
	return true


func _hand_over(c: Dictionary) -> bool:
	_walk(c.position)
	return _act("serve_customer", {"customer_id": c.customer_id}).ok


func _restock() -> bool:
	var inventory: SimSystem = _sys("inventory")
	for product: Dictionary in _data.get_all_products():
		var shelf: int = inventory.get_quantity(product.id, "shelf")
		var count: int = mini(inventory.get_quantity(product.id, "reserve"), inventory.get_shelf_capacity(product.id) - shelf)
		if count > 0 and shelf < STOCK_GOALS[product.id]:
			_walk(_station_position("reserve_shelf_1"))
			_walk(_station_position(product.station_type + "_1"))
			return _act("stock_shelf", {"station_id": product.station_type + "_1", "product_id": product.id, "quantity": count}).ok
	return false


func _order_stock() -> void:
	var inventory: SimSystem = _sys("inventory")
	for supplier: Dictionary in _data.get_all_suppliers():
		var items: Dictionary = {}
		var count: int = 0
		for id: String in supplier.product_ids:
			var missing: int = STOCK_GOALS[id] - inventory.get_total(id) - inventory.get_quantity(id, "crate")
			if missing > 0:
				items[id] = ceili(missing / float(_data.get_product(id).crate_qty))
				count += items[id]
		if count > 0:
			items[items.keys()[0]] += maxi(0, supplier.min_order_qty - count)
			_act("order_supplier", {"supplier_id": supplier.id, "items": items})


## Le soir : une amélioration de la liste si la caisse le permet, sinon la dette.
func _spend() -> void:
	var economy: SimSystem = _sys("economy")
	for id: String in WISHLIST:
		var cost: float = _data.get_upgrade(id).cost
		if not _sys("upgrades").has_upgrade(id) and economy.get_cash() - cost >= CASH_BUFFER:
			_act("buy_upgrade", {"upgrade_id": id})
	var left: bool = WISHLIST.any(func(id: String) -> bool: return not _sys("upgrades").has_upgrade(id))
	if not left and economy.get_cash() >= 750.0 + CASH_BUFFER and economy.get_debt() > 0.0:
		_act("pay_debt", {"amount": minf(750.0, economy.get_debt())})


func _play_day(is_working: bool) -> Dictionary:
	var cycle: SimSystem = _sys("day_cycle")
	var day: int = cycle.get_day()
	_spawned = 0
	_angry = 0
	if is_working:
		_order_stock()
	var start: float = _sys("economy").get_cash()
	_code(_cmd("open_bar"), GameConstants.OK, "jour %d : ouverture" % day)
	var guard: int = 0
	while cycle.get_phase() != "summary" and guard < 40000:
		guard += 1
		if not is_working or not _work():
			_step(0.3)
	_check(cycle.get_phase() == "summary", "jour %d : la journée se termine" % day, cycle.get_phase())
	var report: Dictionary = _sys("economy").get_reports().back()
	report["spawned"] = _spawned
	report["angry"] = _angry
	_spoiled += report.spoiled_value
	_check_state(day, report, start)
	return report


func _check_state(day: int, report: Dictionary, _start: float) -> void:
	for key: String in report:
		if report[key] is float or report[key] is int:
			_check(is_finite(float(report[key])), "jour %d : %s est un nombre fini" % [day, key], report[key])
	_check(report.reputation >= 0.0 and report.reputation <= 100.0, "jour %d : réputation entre 0 et 100" % day, report.reputation)
	_check(report.cleanliness >= 0.0 and report.cleanliness <= 100.0, "jour %d : propreté entre 0 et 100" % day, report.cleanliness)
	for product: Dictionary in _data.get_all_products():
		if _sys("inventory").get_total(product.id) < 0 or _sys("inventory").get_available_to_reserve(product.id) < 0:
			_check(false, "jour %d : stock négatif" % day, product.id)
	_check(_sys("customers").get_customers().is_empty(), "jour %d : la salle est vide le soir" % day)
	_check(_sys("inventory")._reservations.is_empty(), "jour %d : aucune réservation oubliée" % day, _sys("inventory")._reservations)
	# La caisse se recalcule ligne à ligne depuis le grand livre.
	var ledger: Array = _sys("economy").get_ledger()
	var last: Dictionary = ledger.back()
	_near(_sys("economy").get_cash(), last.balance, "jour %d : la caisse suit le grand livre" % day, 0.001)
	_near(report.profit, report.revenue - report.cost_of_goods - report.fixed_charges - report.wages - report.other_expenses - report.spoiled_value,
			"jour %d : le résultat est la somme de ses lignes" % day, 0.011)


# --- Scénarios --------------------------------------------------------------------------------

func _play_ten_days(value: int) -> Array:
	_seed(value)
	_sys("events").restore_rng_state({"seed": value, "state": value * 7919})
	_refused = {}
	_breakdowns = 0
	_spoiled = 0.0
	var rows: Array = []
	for day: int in 10:
		var report: Dictionary = _play_day(true)
		_spend()
		report["evening_cash"] = _sys("economy").get_cash()
		report["evening_debt"] = _sys("economy").get_debt()
		report["upgrades"] = WISHLIST.filter(func(id: String) -> bool: return _sys("upgrades").has_upgrade(id)).size()
		rows.append(report)
		_code(_cmd("next_day"), GameConstants.OK, "jour %d : passage au lendemain" % (day + 1))
	_check(_sys("day_cycle").get_day() == 11, "on arrive au jour 11")
	_check(_sys("maintenance").get_violations() == 0, "aucune infraction d'âge pour un joueur honnête")
	_print_table(rows)
	print("    pannes : %d, pertes périmées : %.2f €, commandes refusées : %s" % [_breakdowns, _spoiled, _refused])
	return rows


func _print_table(rows: Array) -> void:
	print("    Jour | Entrés | Servis | Perdus | Ventes | Résultat | Caisse soir | Dette | Réput. | Propreté | Amél.")
	for i: int in rows.size():
		var row: Dictionary = rows[i]
		print("    %4d | %6d | %6d | %6d | %6.0f | %8.0f | %11.0f | %5.0f | %6.1f | %8.1f | %5d" % [i + 1, roundi(row.spawned), roundi(row.customers_served),
				roundi(row.angry), row.revenue, row.profit, row.evening_cash, row.evening_debt, row.reputation, row.cleanliness, roundi(row.upgrades)])


func _compare(runs: Array) -> void:
	var mean: Array = []
	for day: int in 10:
		var row: Dictionary = {}
		for key: String in ["spawned", "customers_served", "angry", "revenue", "profit", "evening_cash", "evening_debt", "reputation", "cleanliness", "upgrades"]:
			row[key] = 0.0
			for run: Array in runs:
				row[key] += float(run[day][key]) / runs.size()
		mean.append(row)
	print("    Moyenne de %d parties :" % runs.size())
	_print_table(mean)
	print("    Écart avec GAME_DESIGN §6.3 (mesuré / cible) :")
	var served: float = 0.0
	var sales: float = 0.0
	var profit: float = 0.0
	for day: int in 10:
		var row: Dictionary = mean[day]
		var target: Array = TARGETS[day]
		served += row.customers_served / target[0] / 10.0
		sales += row.revenue / target[1] / 10.0
		profit += row.profit / target[2] / 10.0
		print("    Jour %2d : servis %3.0f/%d, ventes %3.0f/%d €, résultat %4.0f/%d €, réputation %2.0f/%d" % [day + 1, row.customers_served, target[0],
				row.revenue, target[1], row.profit, target[2], row.reputation, target[5]])
		_check(row.profit > 0.0, "jour %d : un joueur appliqué est bénéficiaire" % (day + 1), row.profit)
		_check(row.profit <= 370.0, "jour %d : pas d'emballement (plafond de 370 € en solo)" % (day + 1), row.profit)
	_anomaly(mean.all(func(row: Dictionary) -> bool: return row.cleanliness > 95.0),
			"la propreté reste à 100 tous les soirs (GAME_DESIGN §6.5 suppose 68) : une table sale rend 6 points alors qu'un client n'en coûte que 0,45")
	print("    Rapport moyen sur 10 jours : servis %.2f, ventes %.2f, résultat %.2f" % [served, sales, profit])
	_check(served > 0.7 and served < 1.3, "clients servis à moins de 30 %% de la cible (%.2f)" % served)
	_check(sales > 0.7 and sales < 1.3, "ventes à moins de 30 %% de la cible (%.2f)" % sales)
	_check(profit > 0.7 and profit < 1.3, "résultat à moins de 30 %% de la cible (%.2f)" % profit)
	_check(absf(mean[9].reputation - 66.0) <= 15.0, "réputation du jour 10 à moins de 15 points de la cible", mean[9].reputation)


func _test_idle_bar() -> void:
	_seed(5)
	var lowest: float = INF
	for day: int in 10:
		var report: Dictionary = _play_day(false)
		lowest = minf(lowest, report.cash)
		_cmd("next_day")
	_check(_sys("day_cycle").get_day() == 11, "la partie continue sans joueur")
	_check(_sys("economy")._aid_uses <= 3, "René aide trois fois au plus", _sys("economy")._aid_uses)
	print("    caisse la plus basse : %.2f €, aides de René : %d, réputation finale : %.1f" % [lowest, _sys("economy")._aid_uses, _sys("economy").get_reputation()])
	_check(is_finite(_sys("economy").get_establishment_value()), "la valeur du bar reste un nombre")


func _test_staffed_bar() -> void:
	_seed(71)
	# Caisse posée directement : un crédit serait compté dans le résultat du jour 1.
	_sys("economy")._cash = 6450.0
	for id: String in ["svc_moulin_regle", "log_etageres_reserve", "staff_petite_annonce_menage", "staff_petite_annonce_barista", "staff_petite_annonce_reserve", "mkt_ardoise_du_jour"]:
		_code(_cmd("buy_upgrade", {"upgrade_id": id}), GameConstants.OK, "achat de %s" % id)
	for role: String in GameConstants.EMPLOYEE_ROLES:
		_code(_cmd("hire_employee", {"role": role}), GameConstants.OK, "embauche : %s" % role)
	var profits: Array = []
	var served: Array = []
	for day: int in 10:
		var report: Dictionary = _play_day(true)
		_near(report.wages, 140.0, "jour %d : trois salaires, 140 €" % (day + 1))
		_check(report.profit < 600.0, "jour %d : pas d'emballement avec le personnel" % (day + 1), report.profit)
		profits.append(roundi(report.profit))
		served.append(int(report.customers_served))
		_cmd("next_day")
	print("    avec trois employés : résultats %s, servis %s, réputation finale %.1f" % [profits, served, _sys("economy").get_reputation()])
