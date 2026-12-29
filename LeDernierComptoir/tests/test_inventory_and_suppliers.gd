extends SceneTree
## T4-01 — Stock, réservations, cartons, péremption, fournisseurs et réclamations.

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
	await _setup("inventory")
	await _section("stock de départ", _test_starting_stock)
	await _section("réserve et rayon", _test_reserve_and_shelf)
	await _section("réservations", _test_reservations)
	await _section("cartons", _test_crates)
	await _section("objets du monde", _test_items)
	await _section("péremption FIFO", _test_spoilage)
	await _section("seuils et réapprovisionnement automatique", _test_reorder)
	await _section("trois fournisseurs : commande et livraison", _test_suppliers)
	await _section("commandes refusées", _test_order_validation)
	await _section("accords et vitesse de livraison", _test_supplier_upgrades)
	await _section("erreurs de Luc et réclamations", _test_discrepancies)
	await _section("fréquence des erreurs", _test_error_rates)
	await _section("RNG identique après rechargement", _test_rng_reload)
	await _section("meubles de rangement", _test_storage_furniture)
	await _section("livraison pendant la pause", _test_pause)
	_finish("test_inventory_and_suppliers")


func _inv() -> InventorySystem:
	return _sim.get_system("inventory") as InventorySystem


func _sup() -> SupplierSystem:
	return _sim.get_system("suppliers") as SupplierSystem


func _eco() -> EconomySystem:
	return _sim.get_system("economy") as EconomySystem


func _own(ids: Array) -> void:
	_sim.get_system("upgrades").from_save_dict({"owned": ids})


func _test_starting_stock() -> void:
	var total: int = 0
	var expected: Dictionary = _data.get_economy_balance().starting_inventory
	for product: Dictionary in _data.get_all_products():
		_check(_inv().get_quantity(product.id, "shelf") == expected[product.id], "rayon de départ " + product.id)
		_check(_inv().get_quantity(product.id, "reserve") == 0, "réserve vide pour " + product.id)
		_check(_inv().get_shelf_capacity(product.id) == product.shelf_capacity, "capacité de base " + product.id)
		total += _inv().get_total(product.id)
	_check(total == 268, "268 unités au départ", total)
	_check(_inv().get_reserve_capacity() == 160, "réserve de 160 unités")


func _test_reserve_and_shelf() -> void:
	var id: String = "jus_pomme_coteau"
	_code(_inv().add_to_reserve(id, 30), GameConstants.OK, "ajout en réserve")
	_check(_inv().get_quantity(id, "reserve") == 30 and _inv().get_total(id) == 42, "réserve et total")
	_code(_inv().move_to_shelf("shelf_1", id, 13), GameConstants.ERR_CAPACITY_FULL, "rayon : un article de trop refusé")
	_code(_inv().move_to_shelf("shelf_1", id, 12), GameConstants.OK, "rayon rempli à 24/24")
	_check(_inv().get_quantity(id, "shelf") == 24 and _inv().get_quantity(id, "reserve") == 18, "unités conservées au transfert")
	_code(_inv().move_to_shelf("shelf_1", id, 1), GameConstants.ERR_CAPACITY_FULL, "rayon plein")
	_code(_inv().move_to_shelf("shelf_1", "sucette_fanfare", 1), GameConstants.ERR_INSUFFICIENT_STOCK, "réserve vide")
	for bad: int in [0, -3]:
		_code(_inv().move_to_shelf("shelf_1", id, bad), GameConstants.ERR_INVALID_PAYLOAD, "transfert de %d refusé" % bad)
		_code(_inv().add_to_reserve(id, bad), GameConstants.ERR_INVALID_PAYLOAD, "ajout de %d refusé" % bad)
	_code(_inv().add_to_reserve("sucette_fanfare", 142), GameConstants.OK, "réserve remplie à 160/160")
	_code(_inv().add_to_reserve("sucette_fanfare", 1), GameConstants.ERR_CAPACITY_FULL, "réserve pleine")
	_code(_inv().remove_from_reserve("sucette_fanfare", 143), GameConstants.ERR_INSUFFICIENT_STOCK, "retrait excessif refusé")
	_code(_inv().remove_from_reserve("sucette_fanfare", 142), GameConstants.OK, "retrait exact")
	_own(["log_etageres_reserve", "com_presentoirs_malins"])
	_check(_inv().get_reserve_capacity() == 220, "Étagères de Réserve : +60")
	_check(_inv().get_shelf_capacity(id) == 32, "Présentoirs Malins : +8 par produit")
	# Par la commande réelle, à portée puis hors de portée.
	_goto(Vector3(4.75, 0, -3.25))
	_code(_cmd("stock_shelf", {"station_id": "shelf_1", "product_id": id, "quantity": 5}), GameConstants.OK, "stock_shelf à portée")
	_code(_cmd("stock_shelf", {"station_id": "coffee_machine_1", "product_id": id, "quantity": 1}), GameConstants.ERR_OUT_OF_RANGE, "stock_shelf hors de portée")
	_goto(Vector3(-5.25, 0, -4.25))
	_code(_cmd("stock_shelf", {"station_id": "coffee_machine_1", "product_id": id, "quantity": 1}), GameConstants.ERR_INVALID_PAYLOAD, "jus refusé dans la machine à café")


func _test_reservations() -> void:
	var id: String = "espresso_vallee"
	_code(_inv().reserve(id, 40, "a"), GameConstants.OK, "réservation")
	_check(_inv().get_available_to_reserve(id) == 5 and _inv().get_quantity(id, "shelf") == 45, "disponible réduit, stock intact")
	_code(_inv().reserve(id, 6, "b"), GameConstants.ERR_INSUFFICIENT_STOCK, "surréservation refusée")
	_code(_inv().reserve(id, 5, "a"), GameConstants.ERR_LOCKED, "identifiant déjà utilisé")
	_code(_inv().reserve(id, 5, "b"), GameConstants.OK, "dernières unités réservées")
	_code(_inv().consume_reservation("a"), GameConstants.OK, "consommation")
	_check(_inv().get_quantity(id, "shelf") == 5, "stock débité à la consommation")
	_code(_inv().consume_reservation("a"), GameConstants.ERR_NOT_FOUND, "double consommation refusée")
	_inv().release_reservation("b")
	_check(_inv().get_available_to_reserve(id) == 5, "libération rend l'unité")
	_inv().release_reservation("b")
	_check(_inv().get_available_to_reserve(id) == 5, "double libération sans effet")
	_code(_inv().reserve(id, 0, "c"), GameConstants.ERR_INVALID_PAYLOAD, "quantité nulle refusée")
	_code(_inv().reserve("inconnu", 1, "c"), GameConstants.ERR_INVALID_PAYLOAD, "produit inconnu refusé")
	# La réserve ne peut pas être vendue directement.
	_inv().add_to_reserve("croissant_fournil", 20)
	_code(_inv().reserve("croissant_fournil", 13, "d"), GameConstants.ERR_INSUFFICIENT_STOCK, "la réserve n'est pas vendable")
	# Opérations aléatoires : jamais de stock négatif, jamais d'unité créée.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var consumed: int = 0
	var added: int = 0
	var open: Array[String] = []
	var is_valid: bool = true
	var before: int = _inv().get_total("limonade_petillante")
	for i: int in 3000:
		match rng.randi_range(0, 4):
			0:
				if _inv().reserve("limonade_petillante", rng.randi_range(1, 6), "r%d" % i).ok:
					open.append("r%d" % i)
			1:
				if not open.is_empty():
					consumed += _inv().consume_reservation(open.pop_at(rng.randi_range(0, open.size() - 1))).data.quantity
			2:
				if not open.is_empty():
					_inv().release_reservation(open.pop_at(rng.randi_range(0, open.size() - 1)))
			3:
				var count: int = rng.randi_range(1, 8)
				if _inv().add_to_reserve("limonade_petillante", count).ok:
					added += count
			4:
				_inv().move_to_shelf("tap_dispenser_1", "limonade_petillante", rng.randi_range(1, 10))
		is_valid = is_valid and _inv().get_available_to_reserve("limonade_petillante") >= 0 \
				and _inv().get_quantity("limonade_petillante", "reserve") >= 0 \
				and _inv().get_total("limonade_petillante") == before + added - consumed
	_check(is_valid, "3000 opérations aléatoires : stock jamais négatif et bilan exact")


func _test_crates() -> void:
	var spot: Vector3 = GameConstants.DELIVERY_DROP_POINT
	var id: String = _inv().add_crate("order_x", "limonade_petillante", 20, spot)
	_check(id != "" and _inv().get_quantity("limonade_petillante", "crate") == 20, "carton posé")
	_check(_inv().get_total("limonade_petillante") == 20, "le carton fermé n'est pas du stock vendable")
	_goto(Vector3(4.75, 0, 3.0))
	_code(_cmd("receive_crate", {"crate_id": id}), GameConstants.ERR_OUT_OF_RANGE, "déballage hors de portée refusé")
	_goto(spot)
	_code(_cmd("receive_crate", {"crate_id": id}), GameConstants.OK, "déballage")
	_code(_cmd("receive_crate", {"crate_id": id}), GameConstants.ERR_ALREADY_DONE, "double déballage refusé")
	_check(_inv().get_quantity("limonade_petillante", "reserve") == 20, "20 unités en réserve une seule fois")
	# Porter, reposer puis déballer ne doit rien dupliquer.
	id = _inv().add_crate("order_x", "sucette_fanfare", 24, spot)
	_code(_cmd("pickup_item", {"item_id": id}), GameConstants.OK, "carton porté")
	_check(_inv().get_crates().is_empty(), "le carton quitte le sol")
	var dropped: Dictionary = _cmd("drop_item", {"position": spot})
	_code(dropped, GameConstants.OK, "carton reposé")
	_check(_inv().get_crates().size() == 1 and _inv().get_crates()[0].quantity == 24, "un seul carton, quantité intacte")
	_cmd("pickup_item", {"item_id": dropped.data.item_id})
	_goto(Vector3(4.75, 0, -3.25))
	_code(_cmd("stock_shelf", {"station_id": "shelf_1", "product_id": "sucette_fanfare", "quantity": 10}), GameConstants.OK, "rayon garni depuis le carton porté")
	_check(_sim.get_system("players").get_held_item(1).quantity == 14, "carton entamé : 14 restantes")
	_goto(spot)
	_code(_cmd("receive_crate", {"crate_id": _sim.get_system("players").get_held_item(1).crate_id}), GameConstants.OK, "carton entamé déballé en main")
	_check(_inv().get_total("sucette_fanfare") == 20 + 24, "aucune unité perdue ni créée", _inv().get_total("sucette_fanfare"))
	_check(_sim.get_system("players").get_held_item(1).is_empty(), "mains libres")
	_inv().add_to_reserve("espresso_vallee", 160 - 34)
	id = _inv().add_crate("order_x", "espresso_vallee", 30, spot)
	_code(_cmd("receive_crate", {"crate_id": id}), GameConstants.ERR_CAPACITY_FULL, "réserve pleine : carton conservé")
	_check(not _inv().get_crate(id).is_empty(), "le carton refusé reste au sol")
	_check(_inv().add_crate("o", "inconnu", 3, spot) == "" and _inv().add_crate("o", "espresso_vallee", 0, spot) == "", "cartons invalides refusés")


func _test_items() -> void:
	var id: String = _inv().spawn_item({"kind": "drink", "product_id": "espresso_vallee", "position": Vector3(-1, 0, -3)})
	_check(id != "" and _inv().get_item(id).quantity == 1, "objet créé")
	_check(_inv().spawn_item({"kind": "arme"}) == "", "type inconnu refusé")
	_check(_inv().spawn_item({"kind": "drink", "quantity": 0}) == "", "quantité nulle refusée")
	_goto(Vector3(-1.25, 0, -3.25))
	_code(_cmd("pickup_item", {"item_id": id}), GameConstants.OK, "objet ramassé")
	_code(_cmd("pickup_item", {"item_id": id}), GameConstants.ERR_HANDS_FULL, "mains pleines")
	_check(_inv().get_items().is_empty(), "l'objet quitte le monde")
	_code(_cmd("drop_item", {"position": Vector3(5, 0, 4)}), GameConstants.ERR_OUT_OF_RANGE, "dépôt lointain refusé")
	_code(_cmd("drop_item", {"position": Vector3(-1.25, 0, -3.0)}), GameConstants.OK, "objet reposé")
	_check(_inv().get_items().size() == 1, "un seul exemplaire après dépôt")


func _test_spoilage() -> void:
	# Journée 1 : croissants et journaux (1 jour) jetés, casse-croûte (2 jours) gardés.
	var result: Dictionary = _inv().process_end_of_day_spoilage(1, 1.0)
	_check(result.spoiled == {"croissant_fournil": 12, "echo_de_loirette": 12}, "périmés du jour 1", result.spoiled)
	_near(result.spoiled_value, 12 * 0.65 + 12 * 1.1, "perte au prix de gros")
	_check(_inv().process_end_of_day_spoilage(1, 1.0).spoiled.is_empty(), "péremption idempotente par jour")
	result = _inv().process_end_of_day_spoilage(2, 1.0)
	_check(result.spoiled == {"casse_croute_bourg": 10}, "casse-croûte jetés au jour 2", result.spoiled)
	result = _inv().process_end_of_day_spoilage(3, 1.0)
	_check(result.spoiled == {"tarte_pommes_simone": 8}, "tartes jetées au jour 3", result.spoiled)
	_check(_inv().get_quantity("espresso_vallee", "shelf") == 45, "produit non périssable intact")
	# Frigo pro : la moitié du vieillissement, uniquement pour les produits réfrigérés.
	_new_game()
	_own(["log_etageres_reserve", "log_frigo_pro"])
	var factor: float = _sim.get_system("upgrades").get_modifier("fridge_spoilage_mult")
	_near(factor, 0.5, "Frigo Pro : 0,5")
	var days: Dictionary = {}
	for day: int in range(1, 25):
		for id: String in _inv().process_end_of_day_spoilage(day, factor).spoiled:
			days[id] = day
	_check(days.get("casse_croute_bourg") == 4 and days.get("tarte_pommes_simone") == 6 and days.get("jus_pomme_coteau") == 20,
			"durée doublée au frigo", days)
	_check(days.get("croissant_fournil") == 1 and days.get("grand_creme") == 12, "produits non réfrigérés inchangés", days)
	# FIFO : la plus vieille unité part d'abord, l'âge suit le transfert.
	_new_game()
	_inv().process_end_of_day_spoilage(1, 1.0)
	_inv().add_to_reserve("casse_croute_bourg", 6)
	_inv().move_to_shelf("shelf_1", "casse_croute_bourg", 6)
	_inv().reserve("casse_croute_bourg", 10, "vente")
	_inv().consume_reservation("vente")
	result = _inv().process_end_of_day_spoilage(2, 1.0)
	_check(result.spoiled.is_empty() and _inv().get_quantity("casse_croute_bourg", "shelf") == 6, "FIFO : seuls les frais restent", result.spoiled)
	_inv().reserve("casse_croute_bourg", 6, "ouverte")
	_inv().process_end_of_day_spoilage(3, 1.0)
	_check(_inv().get_quantity("casse_croute_bourg", "shelf") == 0 and _inv().get_available_to_reserve("casse_croute_bourg") == 0, "la réservation d'un lot jeté est libérée")
	_code(_inv().consume_reservation("ouverte"), GameConstants.ERR_NOT_FOUND, "un lot jeté n'est plus consommable")


func _test_reorder() -> void:
	var low: Array = []
	var listener: Callable = func(id: String, total: int, threshold: int) -> void: low.append([id, total, threshold])
	_bus.stock_low.connect(listener)
	_code(_cmd("set_reorder_threshold", {"product_id": "limonade_petillante", "threshold": 18}), GameConstants.OK, "seuil fixé")
	_code(_cmd("set_reorder_threshold", {"product_id": "limonade_petillante", "threshold": -1}), GameConstants.ERR_INVALID_PAYLOAD, "seuil négatif refusé")
	_inv().reserve("limonade_petillante", 1, "a")
	_inv().consume_reservation("a")
	_check(low.is_empty(), "19 > 18 : pas d'alerte", low)
	_inv().reserve("limonade_petillante", 1, "b")
	_inv().consume_reservation("b")
	_check(low.size() == 1 and low[0][1] == 18, "alerte de stock bas à 18", low)
	_bus.stock_low.disconnect(listener)
	_sup().tick(0.1)
	_check(_sup().get_pending_orders().is_empty(), "sans Carnet de Commandes, aucune commande automatique")
	_new_game()
	_own(["log_etageres_reserve", "log_accord_livreurs", "auto_carnet_commandes"])
	_inv().set_reorder_threshold("limonade_petillante", 25)
	_inv().set_reorder_threshold("croissant_fournil", 30)
	_sup().tick(0.1)
	var orders: Array[Dictionary] = _sup().get_pending_orders()
	_check(orders.size() == 2, "Carnet de Commandes : une commande par fournisseur concerné", orders)
	for order: Dictionary in orders:
		if order.supplier_id == "torrefaction_vallee":
			_check(order.items == {"limonade_petillante": 2}, "minimum de deux cartons respecté", order.items)
		else:
			_check(order.items == {"croissant_fournil": 3}, "assez de cartons pour dépasser le seuil", order.items)
	_sup().tick(0.1)
	_check(_sup().get_pending_orders().size() == 2, "pas de doublon le même jour")


func _test_suppliers() -> void:
	_eco().credit(5000.0, "gift")
	var baskets: Dictionary = {
		"torrefaction_vallee": {"espresso_vallee": 1, "limonade_petillante": 1},
		"messageries_loirette": {"echo_de_loirette": 1, "sucette_fanfare": 1},
		"fournil_saint_remy": {"croissant_fournil": 1},
	}
	_check(_data.get_all_suppliers().size() == 3, "trois fournisseurs")
	for supplier: Dictionary in _data.get_all_suppliers():
		var items: Dictionary = baskets[supplier.id]
		var cost: float = supplier.delivery_fee
		for id: String in items:
			cost += items[id] * _data.get_product(id).crate_qty * _data.get_product(id).wholesale_price
		# Graine sans incident : la livraison attendue est exactement la commande.
		var state: Dictionary = {}
		var order: Dictionary
		var cash: float
		for seed_value: int in range(1, 60):
			_new_game()
			_eco().credit(5000.0, "gift")
			_seed(seed_value)
			cash = _eco().get_cash()
			var placed: Dictionary = _cmd("order_supplier", {"supplier_id": supplier.id, "items": items})
			if seed_value == 1:
				_code(placed, GameConstants.OK, supplier.id + " : commande acceptée")
				_near(placed.data.total, cost, supplier.id + " : total = cartons + livraison")
				_near(cash - _eco().get_cash(), cost, supplier.id + " : débit exact")
			state = placed.data
			_sup().tick(state.eta_sec - 0.05)
			_check(_inv().get_crates().is_empty(), supplier.id + " : rien avant l'heure")
			_sup().tick(0.06)
			order = _sup().get_order_history()[0]
			if order.error_type == "":
				break
		_near(state.eta_sec, supplier.lead_time_sec, supplier.id + " : délai annoncé")
		_check(order.delivered == items, supplier.id + " : contenu conforme", order.delivered)
		_check(_inv().get_crates().size() == order.crate_ids.size(), supplier.id + " : un carton physique par carton commandé")
		for crate: Dictionary in _inv().get_crates():
			_check(crate.quantity == _data.get_product(crate.product_id).crate_qty, supplier.id + " : quantité du carton " + crate.product_id)
			_check(GameConstants.get_zone_at(crate.position) == "reserve", supplier.id + " : carton posé dans la réserve", crate.position)
		_code(_cmd("report_discrepancy", {"order_id": order.order_id, "counted": order.delivered}), GameConstants.ERR_WRONG_STATE, supplier.id + " : aucune réclamation possible sans erreur")


func _test_order_validation() -> void:
	var cash: float = _eco().get_cash()
	for row: Array in [
		["torrefaction_vallee", {"espresso_vallee": 1}, GameConstants.ERR_INVALID_PAYLOAD, "un carton sous le minimum de deux"],
		["messageries_loirette", {"echo_de_loirette": 1}, GameConstants.ERR_INVALID_PAYLOAD, "un carton chez Luc"],
		["fournil_saint_remy", {}, GameConstants.ERR_INVALID_PAYLOAD, "commande vide"],
		["fournil_saint_remy", {"croissant_fournil": 0}, GameConstants.ERR_INVALID_PAYLOAD, "zéro carton"],
		["fournil_saint_remy", {"croissant_fournil": -4}, GameConstants.ERR_INVALID_PAYLOAD, "quantité négative"],
		["fournil_saint_remy", {"espresso_vallee": 2}, GameConstants.ERR_INVALID_PAYLOAD, "produit d'un autre fournisseur"],
		["inconnu", {"espresso_vallee": 2}, GameConstants.ERR_NOT_FOUND, "fournisseur inconnu"],
		["messageries_loirette", {"blondines_saint_remy": 50}, GameConstants.ERR_INSUFFICIENT_FUNDS, "commande trop chère"],
	]:
		_code(_cmd("order_supplier", {"supplier_id": row[0], "items": row[1]}), row[2], row[3])
	_near(_eco().get_cash(), cash, "aucun débit après les refus")
	_code(_cmd("report_discrepancy", {"order_id": "order_9", "counted": {}}), GameConstants.ERR_NOT_FOUND, "réclamation inconnue")


func _test_supplier_upgrades() -> void:
	_eco().credit(500.0, "gift")
	_own(["log_accord_livreurs"])
	_seed(5)
	var order: Dictionary = _cmd("order_supplier", {"supplier_id": "torrefaction_vallee", "items": {"menthe_du_lavoir": 2}})
	_near(order.data.total, 24.0 + GameConstants.round_money(9.0 * 0.7), "frais de port x0,7")
	_near(order.data.eta_sec, 75.0 / 1.4, "vitesse x1,4 : le délai est divisé", 0.001)
	_own(["log_accord_livreurs", "auto_livraison_rangee"])
	_sup().tick(200.0)
	_new_game()
	_eco().credit(500.0, "gift")
	_own(["auto_livraison_rangee"])
	_seed(5)
	_cmd("order_supplier", {"supplier_id": "torrefaction_vallee", "items": {"menthe_du_lavoir": 2}})
	_sup().tick(200.0)
	_check(_inv().get_crates().is_empty() and _inv().get_quantity("menthe_du_lavoir", "reserve") == 40, "Livraison Rangée : cartons déballés seuls",
			[_inv().get_crates().size(), _inv().get_quantity("menthe_du_lavoir", "reserve")])


## Cherche une graine produisant l'incident voulu, puis renvoie la commande livrée.
func _order_with_error(kind: String) -> Dictionary:
	for seed_value: int in range(1, 3000):
		_seed(seed_value)
		var state: Dictionary = _sup().get_rng_state()
		_sup().from_save_dict({})
		_sup().restore_rng_state(state)
		_inv().from_save_dict({})
		_eco().from_save_dict({"cash": 1000.0})
		var placed: Dictionary = _sup().place_order("messageries_loirette", {"echo_de_loirette": 2, "sucette_fanfare": 2})
		_sup().tick(placed.data.eta_sec + 0.01)
		var order: Dictionary = _sup().get_order_history()[0]
		if order.error_type == kind:
			return order
	return {}


func _count(items: Dictionary) -> int:
	var total: int = 0
	for quantity: int in items.values():
		total += quantity
	return total


func _test_discrepancies() -> void:
	var order: Dictionary = _order_with_error("late")
	_near(order.delay_sec, 150.0 * 0.6, "retard : +60 % du délai", 0.001)
	_check(_count(order.delivered) == 4, "retard : contenu complet")

	order = _order_with_error("missing_crate")
	_check(_count(order.delivered) == 3 and _inv().get_crates().size() == 3, "carton manquant : trois livrés", order.delivered)
	var product: Dictionary = _data.get_product(order.affected_product)
	var refund: float = GameConstants.round_money(product.wholesale_price * product.crate_qty)
	var cash: float = _eco().get_cash()
	_code(_cmd("report_discrepancy", {"order_id": order.order_id, "counted": {"echo_de_loirette": 2, "sucette_fanfare": 2}}),
			GameConstants.ERR_INVALID_PAYLOAD, "comptage faux refusé")
	_near(_eco().get_cash(), cash, "aucun remboursement sur un faux comptage")
	var result: Dictionary = _cmd("report_discrepancy", {"order_id": order.order_id, "counted": order.delivered})
	_code(result, GameConstants.OK, "carton manquant signalé")
	_near(_eco().get_cash() - cash, refund, "remboursement du carton manquant")
	_code(_cmd("report_discrepancy", {"order_id": order.order_id, "counted": order.delivered}), GameConstants.ERR_ALREADY_DONE, "double réclamation refusée")
	_near(_eco().get_cash() - cash, refund, "remboursé une seule fois")

	order = _order_with_error("wrong_product")
	_check(_count(order.delivered) == 4 and order.delivered != order.items, "mauvais produit : un carton échangé", order.delivered)
	cash = _eco().get_cash()
	_code(_cmd("report_discrepancy", {"order_id": order.order_id, "counted": order.delivered}), GameConstants.OK, "mauvais produit signalé")
	_near(_eco().get_cash() - cash, order.refund, "remboursement du carton échangé")
	_check(order.refund > 0.0, "remboursement non nul")

	order = _order_with_error("surplus_crate")
	_check(_count(order.delivered) == 5, "carton en trop : cinq livrés", order.delivered)
	var reputation: float = _eco().get_reputation()
	_code(_cmd("report_discrepancy", {"order_id": order.order_id, "counted": order.delivered}), GameConstants.OK, "carton en trop rendu")
	_near(_eco().get_reputation() - reputation, 1.0, "honnêteté : +1 de réputation")
	_check(_inv().get_crates().size() == 4, "le carton rendu disparaît")

	order = _order_with_error("surplus_crate")
	reputation = _eco().get_reputation()
	_sup().tick(59.9)
	_near(_eco().get_reputation(), reputation, "rien avant la fin des 60 s")
	_sup().tick(0.2)
	_near(_eco().get_reputation() - reputation, -0.5, "carton gardé : -0,5 de réputation")
	_code(_cmd("report_discrepancy", {"order_id": order.order_id, "counted": order.delivered}), GameConstants.ERR_WRONG_STATE, "réclamation après 60 s refusée")


func _test_error_rates() -> void:
	var expected: Dictionary = {"torrefaction_vallee": 0.05, "messageries_loirette": 0.22, "fournil_saint_remy": 0.03}
	var baskets: Dictionary = {"torrefaction_vallee": "menthe_du_lavoir", "messageries_loirette": "sucette_fanfare", "fournil_saint_remy": "croissant_fournil"}
	for id: String in expected:
		_new_game()
		_eco().from_save_dict({"cash": 1000000.0})
		_seed(909)
		for i: int in 1500:
			_sup().place_order(id, {baskets[id]: 2})
		_sup().tick(1000.0)
		var kinds: Dictionary = {}
		for order: Dictionary in _sup().get_order_history():
			kinds[order.error_type] = kinds.get(order.error_type, 0) + 1
		var rate: float = 1.0 - kinds.get("", 0) / 1500.0
		print("    %s : %.1f %% d'incidents sur 1500 commandes %s" % [id, rate * 100.0, kinds])
		_near(rate, expected[id], id + " : taux d'incident", 0.03)
		if id == "messageries_loirette":
			_near(kinds.get("late", 0) / 330.0, 0.35, "part des retards", 0.08)
			_near(kinds.get("missing_crate", 0) / 330.0, 0.30, "part des cartons manquants", 0.08)
			_near(kinds.get("wrong_product", 0) / 330.0, 0.25, "part des mauvais produits", 0.08)
			_near(kinds.get("surplus_crate", 0) / 330.0, 0.10, "part des cartons en trop", 0.05)
	# Avantage de Luc à 75 de relation.
	_new_game()
	_eco().credit(500.0, "gift")
	_sim.get_system("narrative").change_relationship("luc", 100.0)
	_sup().place_order("messageries_loirette", {"sucette_fanfare": 2})
	_near(_sup().get_pending_orders()[0].error_probability, 0.11, "Luc à 75 de relation : erreurs divisées par deux")


func _test_rng_reload() -> void:
	_eco().credit(100000.0, "gift")
	var saver: Node = root.get_node("SaveManager")
	for i: int in 20:
		_sup().place_order("messageries_loirette", {"echo_de_loirette": 1, "caramels_du_lavoir": 2})
	_sup().tick(100.0)
	_check(saver.save_world("rng", _sim).ok, "sauvegarde avec 20 commandes en cours")
	var expected: Array = _play_orders()
	_check(saver.load_world("rng", _sim).ok, "rechargement")
	_check(_play_orders() == expected, "mêmes incidents et mêmes cartons après rechargement")
	_seed(1)
	_check(_play_orders() != expected, "le contrôle détecte bien un autre tirage")


func _play_orders() -> Array:
	var result: Array = []
	for i: int in 30:
		_sup().place_order("messageries_loirette", {"sucette_fanfare": 2, "echo_de_loirette": 1})
	_sup().tick(400.0)
	for order: Dictionary in _sup().get_order_history():
		result.append([order.order_id, order.error_type, order.delivered, order.refund])
	return result


func _test_storage_furniture() -> void:
	_eco().credit(2000.0, "gift")
	var shelf: int = _inv().get_shelf_capacity("jus_pomme_coteau")
	var reserve: int = _inv().get_reserve_capacity()
	_code(_cmd("place_furniture", {"furniture_id": "reserve_shelf", "cell_x": -9, "cell_z": -20, "rotation": 0}), GameConstants.OK, "étagère de réserve posée")
	_check(_inv().get_reserve_capacity() == reserve + 30, "BUG meubles de rangement : une étagère de réserve (capacity_bonus 30) augmente la réserve",
			"(attendu %d, obtenu %d)" % [reserve + 30, _inv().get_reserve_capacity()])
	_code(_cmd("place_furniture", {"furniture_id": "shelf_unit", "cell_x": 5, "cell_z": -10, "rotation": 0}), GameConstants.OK, "rayonnage posé")
	_check(_inv().get_shelf_capacity("jus_pomme_coteau") > shelf, "BUG meubles de rangement : un rayonnage (capacity_bonus 12) augmente le rayon",
			"(avant %d, après %d)" % [shelf, _inv().get_shelf_capacity("jus_pomme_coteau")])


func _test_pause() -> void:
	_sup().place_order("fournil_saint_remy", {"croissant_fournil": 1})
	_code(_cmd("set_time_paused", {"paused": true}), GameConstants.OK, "pause")
	for i: int in 900:
		_sim.step_fixed(0.1)
	_anomaly(not _inv().get_crates().is_empty(), "une commande est livrée pendant que le jeu est en pause", "(90 s simulées en pause)")
