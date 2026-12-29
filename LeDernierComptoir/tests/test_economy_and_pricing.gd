extends SceneTree
## T4-01 — Économie : transactions, arrondis, anti double débit, dette, élasticité, bilans.

const TMP_SAVES: String = "/tmp/ldc_qa_economy"

var _passed: int = 0
var _failures: Array[String] = []
var _sim: SimulationRoot
var _eco: EconomySystem
var _bus: Node


func _initialize() -> void:
	await process_frame
	root.get_node("SaveManager").set_save_dir(TMP_SAVES)
	_bus = root.get_node("EventBus")
	_section("transactions et arrondis", _test_transactions)
	_section("anti double débit (tx_id)", _test_transaction_ids)
	_section("fonds insuffisants", _test_insufficient_funds)
	_section("dette et paliers", _test_debt)
	_section("prix et élasticité", _test_pricing)
	_section("refus client au-delà du prix juste", _test_overpriced_customers)
	_section("réputation", _test_reputation)
	_section("bilan quotidien et grand livre", _test_daily_report)
	_section("aide de trésorerie", _test_soft_fail)
	_section("sauvegarde des montants", _test_round_trip)
	_section("autorité", _test_authority)
	_finish("test_economy_and_pricing")


func _new_game() -> void:
	if _sim != null:
		_sim.free()
	_sim = SimulationRoot.new()
	root.add_child(_sim)
	_sim.set_physics_process(false)
	_sim.attach_all_systems()
	_sim.start_new_game()
	(_sim.get_system("customers") as CustomerSystem).rng.seed = 20260117
	_sim.get_system("suppliers").restore_rng_state({"seed": "11", "state": "22"})
	_eco = _sim.get_system("economy") as EconomySystem


func _section(title: String, body: Callable) -> void:
	_new_game()
	var before: int = _failures.size()
	var count: int = _passed
	body.call()
	print("%s  %s (%d vérifications)" % ["ok  " if _failures.size() == before else "FAIL", title,
			_passed - count + _failures.size() - before])


func _check(condition: bool, label: String, detail: Variant = "") -> void:
	if condition:
		_passed += 1
	else:
		_failures.append(label)
		print("    FAIL: %s %s" % [label, detail])


func _near(actual: float, expected: float, label: String, tolerance: float = 0.0001) -> void:
	_check(is_finite(actual) and absf(actual - expected) <= tolerance, label, "(attendu %s, obtenu %s)" % [expected, actual])


func _code(result: Dictionary, expected: String, label: String) -> void:
	_check(result.get("code") == expected and result.get("ok") == (expected == GameConstants.OK), label, result)


func _finish(name: String) -> void:
	if _sim != null:
		_sim.free()
	print("%s: %d réussies, %d échouées" % [name, _passed, _failures.size()])
	if _failures.is_empty():
		print("TEST_OK " + name)
	quit(0 if _failures.is_empty() else 1)


func _ledger_total() -> float:
	var total: float = 0.0
	for entry: Dictionary in _eco.get_ledger():
		total += entry.amount
	return total


func _test_transactions() -> void:
	_near(_eco.get_cash(), 450.0, "caisse de départ 450 €")
	_near(_eco.get_debt(), 3000.0, "dette de départ 3000 €")
	_near(_eco.get_reputation(), 35.0, "réputation de départ 35")
	var seen: Array = []
	var listener: Callable = func(balance: float, amount: float, reason: String) -> void: seen.append([balance, amount, reason])
	_bus.cash_changed.connect(listener)
	_code(_eco.credit(12.345, "sale"), GameConstants.OK, "crédit accepté")
	_near(_eco.get_cash(), 450.0 + GameConstants.round_money(12.345), "crédit arrondi au centime", 0.000001)
	_check(seen.size() == 1 and seen[0][2] == "sale", "cash_changed émis une seule fois", seen)
	_code(_eco.debit(2.35, "supplier"), GameConstants.OK, "débit accepté")
	_bus.cash_changed.disconnect(listener)
	_new_game()
	for i: int in 1000:
		_eco.credit(0.1, "sale")
	_near(_eco.get_cash(), 550.0, "1000 crédits de 0,10 € = 100,00 € exactement", 0.0000001)
	for i: int in 1000:
		_eco.debit(0.07, "supplier")
	_near(_eco.get_cash(), 480.0, "1000 débits de 0,07 € = 70,00 € exactement", 0.0000001)
	_check(_eco.get_ledger().size() == 2000, "une écriture par mouvement")
	var balance: float = 450.0
	var coherent: bool = true
	for entry: Dictionary in _eco.get_ledger():
		balance = GameConstants.round_money(balance + entry.amount)
		coherent = coherent and is_equal_approx(balance, entry.balance)
	_check(coherent, "solde courant du grand livre exact à chaque ligne")
	var cash: float = _eco.get_cash()
	for bad: float in [0.0, -5.0, 0.004, NAN, INF, -INF]:
		_code(_eco.credit(bad, "sale"), GameConstants.ERR_INVALID_PAYLOAD, "crédit %s refusé" % bad)
		_code(_eco.debit(bad, "sale"), GameConstants.ERR_INVALID_PAYLOAD, "débit %s refusé" % bad)
		_code(_eco.pay_debt(bad), GameConstants.ERR_INVALID_PAYLOAD, "remboursement %s refusé" % bad)
	_code(_eco.credit(5.0, ""), GameConstants.ERR_INVALID_PAYLOAD, "motif vide refusé")
	_near(_eco.get_cash(), cash, "aucun refus ne modifie la caisse")
	var copy: Array[Dictionary] = _eco.get_ledger()
	copy[0].amount = 99999.0
	_check(_eco.get_ledger()[0].amount != 99999.0, "le grand livre exposé est une copie")


func _test_transaction_ids() -> void:
	_code(_eco.debit(30.0, "supplier", {"tx_id": "pay_1"}), GameConstants.OK, "premier débit")
	_code(_eco.debit(30.0, "supplier", {"tx_id": "pay_1"}), GameConstants.ERR_LOCKED, "second débit au même tx_id refusé")
	_near(_eco.get_cash(), 420.0, "débité une seule fois")
	_code(_eco.credit(30.0, "sale", {"tx_id": "pay_1"}), GameConstants.ERR_LOCKED, "crédit au même tx_id refusé")
	_check(_eco.has_transaction_id("pay_1"), "tx_id mémorisé")
	_code(_eco.credit(1.0, "sale", {"tx_id": ""}), GameConstants.ERR_INVALID_PAYLOAD, "tx_id vide refusé")
	_code(_eco.credit(1.0, "sale", {"tx_id": 12}), GameConstants.ERR_INVALID_PAYLOAD, "tx_id non texte refusé")
	# Un identifiant fourni ne doit pas entrer en collision avec un identifiant automatique.
	_code(_eco.credit(1.0, "sale", {"tx_id": "tx_3"}), GameConstants.OK, "tx_id de forme automatique accepté")
	_code(_eco.credit(1.0, "sale"), GameConstants.OK, "crédit automatique après collision")
	var ids: Dictionary = {}
	for entry: Dictionary in _eco.get_ledger():
		ids[entry.id] = true
	_check(ids.size() == _eco.get_ledger().size(), "identifiants du grand livre uniques", ids.keys())
	var saved: Dictionary = JSON.parse_string(JSON.stringify(_eco.to_save_dict()))
	_eco.from_save_dict(saved)
	_code(_eco.debit(30.0, "supplier", {"tx_id": "pay_1"}), GameConstants.ERR_LOCKED, "anti double débit conservé après rechargement")


func _test_insufficient_funds() -> void:
	_code(_eco.debit(450.01, "supplier"), GameConstants.ERR_INSUFFICIENT_FUNDS, "débit d'un centime de trop refusé")
	_check(_eco.get_ledger().is_empty(), "aucune écriture après un refus")
	_check(_eco.can_afford(450.0) and not _eco.can_afford(450.01) and not _eco.can_afford(-1.0), "can_afford exact")
	_code(_eco.debit(450.0, "supplier"), GameConstants.OK, "débit du solde exact")
	_near(_eco.get_cash(), 0.0, "caisse à zéro")
	_code(_eco.debit(0.01, "supplier"), GameConstants.ERR_INSUFFICIENT_FUNDS, "caisse vide")
	var router: Node = root.get_node("CommandRouter")
	_code(router.execute(1, "buy_upgrade", {"upgrade_id": "svc_moulin_regle"}), GameConstants.ERR_INSUFFICIENT_FUNDS, "amélioration sans argent refusée")
	_check(_sim.get_system("upgrades").get_owned_upgrades().is_empty(), "amélioration non acquise")
	_code(router.execute(1, "order_supplier", {"supplier_id": "fournil_saint_remy", "items": {"croissant_fournil": 1}}),
			GameConstants.ERR_INSUFFICIENT_FUNDS, "commande sans argent refusée")
	_check(_sim.get_system("suppliers").get_pending_orders().is_empty(), "aucune commande créée")
	_code(router.execute(1, "place_furniture", {"furniture_id": "bistro_chair", "cell_x": 2, "cell_z": -1, "rotation": 0}),
			GameConstants.ERR_INSUFFICIENT_FUNDS, "meuble sans argent refusé")
	_near(_eco.get_cash(), 0.0, "caisse toujours à zéro")


func _test_debt() -> void:
	_eco.credit(3000.0, "gift")
	var milestones: Array = []
	var listener: Callable = func(value: float) -> void: milestones.append(value)
	_bus.debt_milestone_reached.connect(listener)
	_code(_eco.pay_debt(749.99), GameConstants.OK, "remboursement partiel")
	_check(milestones.is_empty(), "palier 750 non atteint à 749,99 €")
	_near(_eco.get_reputation(), 35.0, "aucune réputation avant le palier")
	_code(_eco.pay_debt(0.01), GameConstants.OK, "le centime manquant")
	_check(milestones == [750.0], "palier 750 atteint exactement", milestones)
	_near(_eco.get_reputation(), 37.0, "+2 de réputation")
	_eco.pay_debt(1500.0)
	_check(milestones == [750.0, 1500.0, 2250.0], "deux paliers franchis en un versement", milestones)
	_near(_eco.get_reputation(), 41.0, "+2 par palier")
	var cash: float = _eco.get_cash()
	var last: Dictionary = _eco.pay_debt(5000.0)
	_code(last, GameConstants.OK, "versement supérieur au reste accepté")
	_near(last.data.paid, 750.0, "montant limité au reste dû")
	_near(cash - _eco.get_cash(), 750.0, "débit limité au reste dû")
	_near(_eco.get_debt(), 0.0, "dette soldée")
	_check(milestones.size() == 4, "quatre paliers émis au total", milestones)
	_code(_eco.pay_debt(10.0), GameConstants.ERR_ALREADY_DONE, "dette déjà soldée")
	_bus.debt_milestone_reached.disconnect(listener)
	_new_game()
	_code(_eco.pay_debt(450.01), GameConstants.ERR_INSUFFICIENT_FUNDS, "remboursement au-delà de la caisse refusé")
	_near(_eco.get_debt(), 3000.0, "dette inchangée après un refus")


func _test_pricing() -> void:
	var data: Node = root.get_node("DataLoader")
	for product: Dictionary in data.get_all_products():
		_near(_eco.get_price(product.id), product.default_retail_price, "prix par défaut de " + product.id)
		_near(_eco.get_price_buy_chance(product.id), 1.0, "demande 1,0 au prix conseillé de " + product.id)
		_eco.set_price(product.id, product.max_fair_price)
		var fair: float = _eco.get_price_buy_chance(product.id)
		_eco.set_price(product.id, product.max_fair_price + 0.01)
		_near(_eco.get_price_buy_chance(product.id), 0.2, "80 %% de refus au-delà du prix juste de " + product.id)
		_check(fair >= 0.2, "demande au prix juste >= demande au-delà pour " + product.id, fair)
		_eco.set_price(product.id, 0.01)
		_near(_eco.get_price_buy_chance(product.id), 1.25, "demande plafonnée à 1,25 pour " + product.id)
	_eco.set_price("espresso_vallee", 3.0)
	_near(_eco.get_price_buy_chance("espresso_vallee"), 1.0 - 1.4 * 0.2, "pente 1,4 : +20 % de prix = -28 % de demande")
	var previous: float = 2.0
	for step: int in range(20, 40):
		_eco.set_price("espresso_vallee", step / 10.0)
		var chance: float = _eco.get_price_buy_chance("espresso_vallee")
		_check(chance <= previous + 0.0001, "demande décroissante à %.1f €" % (step / 10.0))
		previous = chance
	_near(_eco.get_price_buy_chance("inconnu"), 0.0, "produit inconnu : aucune demande")
	var router: Node = root.get_node("CommandRouter")
	_code(router.execute(1, "set_price", {"product_id": "espresso_vallee", "price": 0.0}), GameConstants.ERR_INVALID_PAYLOAD, "prix nul refusé")
	_code(router.execute(1, "set_price", {"product_id": "espresso_vallee", "price": -1.0}), GameConstants.ERR_INVALID_PAYLOAD, "prix négatif refusé")
	_code(router.execute(1, "set_price", {"product_id": "espresso_vallee", "price": NAN}), GameConstants.ERR_INVALID_PAYLOAD, "prix NaN refusé")
	_code(router.execute(1, "set_price", {"product_id": "inconnu", "price": 1.0}), GameConstants.ERR_INVALID_PAYLOAD, "produit inconnu refusé")
	_code(router.execute(1, "set_price", {"product_id": "espresso_vallee", "price": 2.755}), GameConstants.OK, "prix valide accepté")
	_near(_eco.get_price("espresso_vallee"), GameConstants.round_money(2.755), "prix arrondi au centime", 0.000001)


## Passe de vrais clients par la prise de commande avec un café juste au-dessus du prix juste.
func _order_espresso(price: float, count: int) -> Dictionary:
	_new_game()
	var customers: CustomerSystem = _sim.get_system("customers") as CustomerSystem
	var inventory: InventorySystem = _sim.get_system("inventory") as InventorySystem
	_eco.set_price("espresso_vallee", price)
	var profile_id: String = ""
	for profile: Dictionary in root.get_node("DataLoader").get_customer_archetypes():
		if "espresso_vallee" in profile.preferred_product_ids and profile.age_min >= 18 and profile.budget_min > 4.0:
			profile_id = profile.id
			break
	_check(profile_id != "", "un archétype adulte aime l'espresso")
	var penalties: Array = [0.0, 0]
	var listener: Callable = func(_value: float, delta: float, reason: String) -> void:
		if reason == "price":
			penalties[0] += delta
			penalties[1] += 1
	_bus.reputation_changed.connect(listener)
	var bought: int = 0
	var seen: int = 0
	for i: int in count:
		_eco.change_reputation(50.0 - _eco.get_reputation(), "test")
		var id: String = customers.spawn_customer(profile_id)
		var before: int = penalties[1]
		CustomerBrain.new()._order(customers, customers._active[id])
		var ordered: bool = false
		for line: Dictionary in customers.get_customer(id).order.lines:
			ordered = ordered or line.product_id == "espresso_vallee"
		if ordered:
			bought += 1
		if ordered or penalties[1] > before:
			seen += 1
		if not customers.get_customer(id).order.lines.is_empty():
			customers.depart(customers._active[id], "closed")
	_bus.reputation_changed.disconnect(listener)
	_check(inventory.get_available_to_reserve("espresso_vallee") == inventory.get_quantity("espresso_vallee", "shelf"),
			"toutes les réservations libérées au départ")
	return {"bought": bought, "seen": seen, "penalty": penalties[0], "refusals": penalties[1]}


func _test_overpriced_customers() -> void:
	var over: Dictionary = _order_espresso(3.61, 600)
	var rate: float = float(over.refusals) / maxi(1, over.seen)
	print("    3,61 € : %d clients ont regardé l'espresso, %d refus (%.0f %%), réputation %.1f" % [over.seen, over.refusals, rate * 100.0, over.penalty])
	_check(over.seen > 100, "échantillon suffisant", over)
	_near(rate, 0.8, "environ 80 % de refus au-delà du prix juste", 0.08)
	_near(over.penalty, -0.4 * over.refusals, "chaque refus coûte 0,4 de réputation", 0.001)
	var fair: Dictionary = _order_espresso(2.5, 600)
	_check(fair.refusals == 0, "aucune pénalité au prix conseillé", fair)
	_check(fair.bought > over.bought * 2, "ventes nettement supérieures au prix conseillé", [fair.bought, over.bought])


func _test_reputation() -> void:
	_eco.record_customer_served(100.0)
	_near(_eco.get_reputation(), 35.0 + 0.24 * (1.0 - 35.0 / 108.0), "gain amorti par le plafond 108")
	_new_game()
	_eco.record_customer_served(0.0)
	_near(_eco.get_reputation(), 34.68, "client à 0 %% : -0,32")
	_new_game()
	_eco.record_customer_lost()
	_near(_eco.get_reputation(), 34.75, "client perdu : -0,25")
	_eco.record_customer_served(50.0)
	_near(_eco.get_reputation(), 34.75, "satisfaction neutre : aucun effet")
	_eco.change_reputation(500.0, "test")
	_near(_eco.get_reputation(), 100.0, "plafond 100")
	_eco.change_reputation(-500.0, "test")
	_near(_eco.get_reputation(), 0.0, "plancher 0")
	_eco.change_reputation(NAN, "test")
	_near(_eco.get_reputation(), 0.0, "NaN ignoré")


func _test_daily_report() -> void:
	_eco.credit(200.0, "sale")
	_eco.credit(12.5, "tip")
	_eco.record_cost_of_goods(40.0)
	_eco.debit(60.0, "supplier", {"delivery_fee": 9.0})
	_eco.debit(45.0, "repair")
	_eco.debit(95.0, "upgrade")
	_eco.debit(55.0, "wages")
	_eco.record_wages(55.0)
	_eco.record_spoilage_loss(3.2)
	_eco.record_customer_served(80.0)
	_eco.record_customer_served(60.0)
	_eco.record_customer_lost()
	var cash: float = _eco.get_cash()
	var report: Dictionary = _eco.finalize_day(1, 71.0)
	_near(report.revenue, 212.5, "chiffre d'affaires = ventes + pourboires")
	_near(report.cost_of_goods, 40.0, "coût des ventes")
	_near(report.other_expenses, 54.0, "autres charges = réparation + livraison")
	_near(report.fixed_charges, 63.0, "charges fixes 35 + 14 + 6 + 8 = 63 €")
	_near(report.wages, 55.0, "salaires")
	_near(report.spoiled_value, 3.2, "pertes")
	_near(report.profit, 212.5 - 40.0 - 54.0 - 63.0 - 55.0 - 3.2, "résultat = produits - charges, hors investissement")
	_near(report.average_satisfaction, 70.0, "satisfaction moyenne")
	_check(report.customers_served == 2 and report.customers_lost == 1, "clients servis et perdus")
	_near(report.cash, cash - 63.0, "charges prélevées sur la caisse")
	_near(450.0 + _ledger_total(), _eco.get_cash(), "départ + somme du grand livre = caisse", 0.001)
	var again: Dictionary = _eco.finalize_day(1, 71.0)
	_near(_eco.get_cash(), cash - 63.0, "clôture idempotente : charges prélevées une seule fois")
	_near(again.profit, report.profit, "même bilan renvoyé")
	_check(_eco.get_reports().size() == 1, "un seul bilan pour le jour 1")
	var fresh: Dictionary = _eco.build_day_report()
	_check(fresh.revenue == 0.0 and fresh.customers_served == 0, "compteurs du jour remis à zéro", fresh)
	_check(is_finite(_eco.get_establishment_value()), "valeur de l'établissement finie")


func _test_soft_fail() -> void:
	for round_index: int in 4:
		if _eco.get_cash() > 0.0:
			_eco.debit(_eco.get_cash(), "supplier")
		var before: float = _eco.get_cash()
		var reputation: float = _eco.get_reputation()
		var report: Dictionary = _eco.finalize_day(round_index + 1, 72.0)
		var aided: bool = round_index < 3
		_near(_eco.get_cash(), before - 63.0 + (150.0 if aided else 0.0), "nuit %d : aide %s" % [round_index + 1, aided])
		_near(_eco.get_reputation(), maxf(0.0, reputation - (5.0 if aided else 0.0)), "nuit %d : réputation" % (round_index + 1))
		_near(report.revenue, 0.0, "l'aide n'est pas comptée comme une vente")
	_check(_eco.get_cash() < 0.0, "découvert possible après trois aides", _eco.get_cash())
	_code(_eco.debit(1.0, "supplier"), GameConstants.ERR_INSUFFICIENT_FUNDS, "aucun achat à découvert")


func _test_round_trip() -> void:
	_eco.credit(123.45, "sale", {"tx_id": "a", "cell": Vector2i(1, 2), "pos": Vector3(1, 2, 3)})
	_eco.set_price("grand_creme", 4.9)
	_eco.pay_debt(100.1)
	_eco.finalize_day(1, 60.0)
	var first: Dictionary = _eco.to_save_dict()
	var text: String = JSON.stringify(first, "", true, true)
	_eco.from_save_dict(JSON.parse_string(text))
	_check(JSON.stringify(_eco.to_save_dict(), "", true, true) == JSON.stringify(first, "", true, true), "aller-retour JSON identique")
	_near(_eco.get_cash(), first.cash, "caisse conservée", 0.0)
	_near(_eco.get_debt(), 2899.9, "dette conservée")
	_near(_eco.get_price("grand_creme"), 4.9, "prix conservé")
	_check(_eco.get_reports().size() == 1 and _eco.get_ledger().size() == first.ledger.size(), "bilans et grand livre conservés")


func _test_authority() -> void:
	_sim.set_authority_override(0)
	_code(_eco.credit(10.0, "sale"), GameConstants.ERR_UNAUTHORIZED, "crédit refusé sur un client")
	_code(_eco.debit(10.0, "sale"), GameConstants.ERR_UNAUTHORIZED, "débit refusé sur un client")
	_code(_eco.pay_debt(10.0), GameConstants.ERR_UNAUTHORIZED, "remboursement refusé sur un client")
	_code(_eco.set_price("espresso_vallee", 1.0), GameConstants.ERR_UNAUTHORIZED, "prix refusé sur un client")
	_check(_eco.finalize_day(1, 50.0).is_empty(), "clôture refusée sur un client")
	_near(_eco.get_cash(), 450.0, "caisse inchangée sur un client")
