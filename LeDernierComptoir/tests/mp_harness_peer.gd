extends SceneTree
## QA T4-01B : un joueur du test à quatre. Lancé par test_multiplayer_4p.sh, un processus par joueur.
##
## Le processus charge Main.tscn et rejoint le serveur dédié par ENet, comme un vrai client.
## Les joueurs se synchronisent par de petits fichiers JSON dans --dir : barrières, départs
## de course et relevés. Toutes les actions de jeu passent par CommandRouter.
##
## Options après « -- » : --identity-file=<chemin> --role=1..5 --port=<n> --dir=<dossier>
## --save-dir=<dossier du serveur> --stage=main|rejoin|overflow

const RACE_DELAY_MSEC: int = 700
const COFFEE: String = "coffee_machine_1"
const FURNITURE_CELL: Vector2i = Vector2i(1, 0)

var _role: int = 0
var _port: int = 0
var _dir: String = ""
var _save_dir: String = ""
var _stage: String = "main"
var _passed: int = 0
var _failures: Array[String] = []
var _main: Node
var _bus: Node
var _router: Node
var _net: Node
var _digests: Dictionary = {}
var _events: Array = []
var _roles: Array = [1, 2, 3, 4]


func _initialize() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var value: String = argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--role": _role = value.to_int()
			"--port": _port = value.to_int()
			"--dir": _dir = value
			"--save-dir": _save_dir = value
			"--stage": _stage = value
	await process_frame
	_bus = root.get_node("EventBus")
	_router = root.get_node("CommandRouter")
	_net = root.get_node("NetworkManager")
	for event: String in ["peer_joined", "peer_left", "peer_reconnected"]:
		_bus.connect(event, func(peer_id: int, detail: String) -> void: _events.append([event, peer_id, detail]))
	_bus.connect("delta_applied", func(_system: String, revision: int) -> void: _digests[revision] = _digest())
	_main = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	match _stage:
		"overflow": await _run_overflow()
		"rejoin": await _run_rejoin()
		_: await _run_main()
	print("P%d %s: %d réussies, %d échouées" % [_role, _stage, _passed, _failures.size()])
	for label: String in _failures:
		print("  ÉCHEC P%d %s" % [_role, label])
	print("PEER_DONE %d %s" % [_role, _stage])
	_net.leave_session()
	await _seconds(0.3)
	quit(0 if _failures.is_empty() else 1)


# --- Outils --------------------------------------------------------------------------------------

func _check(condition: bool, label: String, detail: Variant = "") -> bool:
	if condition:
		_passed += 1
	else:
		_failures.append(label)
	print("P%d %s %s %s" % [_role, "ok  " if condition else "FAIL", label, "" if condition else str(detail).left(500)])
	return condition


## Une image. Les messages du HUD sont retirés : le 6e gèlerait le client
## (bug couvert par test_simulation_and_npc).
func _frames(count: int = 1) -> void:
	for i: int in count:
		await process_frame
		if _main.get_hud() != null:
			for toast: Node in _main.get_hud()._toasts_vbox.get_children():
				toast.free()


func _seconds(duration: float) -> void:
	var end: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < end:
		await _frames()


func _until(condition: Callable, timeout: float) -> bool:
	var end: int = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await _frames()
	return condition.call()


func _put(name: String, data: Variant = {}) -> void:
	var path: String = _dir.path_join(name)
	var file: FileAccess = FileAccess.open(path + ".tmp%d" % _role, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	DirAccess.rename_absolute(path + ".tmp%d" % _role, path)


func _take(name: String, timeout: float = 60.0) -> Variant:
	var path: String = _dir.path_join(name)
	if not await _until(func() -> bool: return FileAccess.file_exists(path), timeout):
		_check(false, "attente du fichier %s" % name)
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## Écrit sa part, puis attend et renvoie celle de chacun : {rôle: données}.
func _barrier(name: String, data: Variant = {}, timeout: float = 90.0) -> Dictionary:
	_put("%s.%d" % [name, _role], data)
	var parts: Dictionary = {}
	for role: int in _roles:
		parts[role] = await _take("%s.%d" % [name, role], timeout)
	return parts


func _sys(id: String) -> SimSystem:
	var sim: SimulationRoot = _router.get_simulation()
	return sim.get_system(id) if sim != null else null


func _send(cmd: String, payload: Dictionary = {}) -> Dictionary:
	return await _router.submit_and_wait(cmd, payload)


## Les quatre joueurs envoient la même commande à la même milliseconde. Le meneur (P1)
## fixe la cible et l'heure. Renvoie {rôle: résultat} et vérifie qu'un seul a réussi.
func _race(name: String, cmd: String, payload: Dictionary, winners: int = 1) -> Dictionary:
	await _barrier(name + "_ready")
	if _role == 1:
		_put(name + "_go", {"at": Time.get_unix_time_from_system() * 1000.0 + RACE_DELAY_MSEC, "payload": payload})
	var start: Dictionary = await _take(name + "_go")
	var shared: Dictionary = start.payload
	for key: String in shared:
		if shared[key] is float and key != "amount":
			shared[key] = int(shared[key])
	while Time.get_unix_time_from_system() * 1000.0 < start.at:
		pass
	var result: Dictionary = await _send(cmd, shared)
	var results: Dictionary = await _barrier(name + "_result", {"ok": result.ok, "code": result.code, "data": result.data})
	var codes: Array = _roles.map(func(role: int) -> String: return results[role].code)
	if _role == 1:
		print("P1 INFO course %s : %s" % [name, codes])
	if winners > 0:
		_check(codes.count("OK") == winners, "course %s : %d seul gagnant" % [name, winners], codes)
	return results


func _winner(results: Dictionary) -> int:
	for role: int in _roles:
		if results[role].ok:
			return role
	return 0


func _losers_got(results: Dictionary, allowed: Array) -> bool:
	return _roles.all(func(role: int) -> bool: return results[role].ok or results[role].code in allowed)


## Marche à 4 m/s, sous la limite du serveur, en déplaçant le vrai PlayerController
## le long d'un chemin libre (portes comprises).
func _walk(target: Vector3) -> void:
	var player: Node3D = _main.get_player()
	var points: PackedVector3Array = [target]
	if player.global_position.distance_to(target) > 1.0:
		var path: PackedVector3Array = _sys("construction").get_navigation().find_path(player.global_position, target)
		if not path.is_empty():
			points = path
			points.append(target)
	var deadline: int = Time.get_ticks_msec() + 20000
	var last: int = Time.get_ticks_msec()
	for point: Vector3 in points:
		while Vector2(player.global_position.x - point.x, player.global_position.z - point.z).length() > 0.05:
			await _frames()
			var now: int = Time.get_ticks_msec()
			if now > deadline:
				_check(false, "trajet jusqu'à %s" % target, player.global_position)
				return
			var flat: Vector2 = Vector2(player.global_position.x, player.global_position.z).move_toward(Vector2(point.x, point.z), 4.0 * (now - last) / 1000.0)
			last = now
			player.global_position = Vector3(flat.x, player.global_position.y, flat.y)
			player.velocity = Vector3.ZERO
	await _seconds(0.4)


func _me() -> int:
	return _net.get_local_peer_id()


func _entries(reason: String) -> Array:
	return _sys("economy").get_ledger().filter(func(entry: Dictionary) -> bool: return entry.reason == reason)


func _stock(product: String) -> int:
	return _sys("inventory").get_total(product)


## État commun, relevé après chaque delta : deux clients doivent être d'accord à révision égale.
func _digest() -> String:
	var parts: Array = [_sys("day_cycle").get_day(), _sys("day_cycle").get_phase(), "%.2f" % _sys("economy").get_cash(),
		"%.2f" % _sys("economy").get_debt(), "%.4f" % _sys("economy").get_reputation(), "%.3f" % _sys("maintenance").get_cleanliness(),
		_sys("construction").get_furniture_list().size(), _sys("customers").get_customers().size(), _sys("customers").get_queue().size(),
		_sys("inventory").get_items().size(), _sys("inventory").get_crates().size(), _sys("upgrades").get_all_modifiers().size()]
	for product: Dictionary in root.get_node("DataLoader").get_all_products():
		parts.append("%d/%d" % [_sys("inventory").get_quantity(product.id, "shelf"), _sys("inventory").get_quantity(product.id, "reserve")])
	return " ".join(parts.map(func(part: Variant) -> String: return str(part)))


## Compare les relevés de deux ou quatre clients aux révisions qu'ils ont toutes vues.
func _compare_digests(name: String, minimum: int) -> void:
	var mine: Dictionary = {}
	for revision: int in _digests:
		mine[str(revision)] = _digests[revision]
	var all: Dictionary = await _barrier(name, mine)
	var common: int = 0
	var different: Array = []
	for revision: String in mine:
		var known: bool = _roles.all(func(role: int) -> bool: return all[role].has(revision))
		if known:
			common += 1
			for role: int in _roles:
				if all[role][revision] != mine[revision] and different.size() < 2:
					different.append([revision, role, all[role][revision], mine[revision]])
	_check(common >= minimum, "%s : au moins %d révisions communes" % [name, minimum], common)
	_check(different.is_empty(), "%s : état identique sur les 4 clients à chaque révision commune" % name, different)
	if _role == 1:
		print("P1 INFO %s : %d révisions comparées entre les 4 clients" % [name, common])


func _join() -> bool:
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = _net.join_game("127.0.0.1", _port, "Joueur %d" % _role)
	_check(result.ok, "join_game accepté", result)
	var is_in: bool = await _until(func() -> bool: return _main.is_in_game() and _net.get_connection_state() == "connected", 30.0)
	_check(is_in, "connecté et monde reçu", _net.get_connection_state())
	print("P%d INFO connecté en %d ms, peer_id %d" % [_role, Time.get_ticks_msec() - started, _me()])
	return is_in


# --- Scénario principal ----------------------------------------------------------------------------

func _run_main() -> void:
	if not await _join():
		return
	await _test_roster()
	await _test_transforms()
	await _test_open()
	await _test_pickup_race()
	await _test_prepare_race()
	await _test_checkout_race()
	await _test_furniture_race()
	await _test_stock_race()
	await _test_crate_race()
	await _test_money_race()
	await _compare_digests("etat_avant_coupure", 100)
	await _test_disconnect()
	await _test_day_end()
	await _test_server_restart()


func _test_roster() -> void:
	_check(await _until(func() -> bool: return _net.get_players().size() == 4, 30.0), "les 4 joueurs sont dans la liste", _net.get_players())
	var ids: Dictionary = await _barrier("peer", {"id": _me()})
	var distinct: Dictionary = {}
	for role: int in _roles:
		distinct[int(ids[role].id)] = true
	_check(distinct.size() == 4, "4 identifiants distincts", ids)
	_check(await _until(func() -> bool: return _sys("players").get_active_peer_ids().size() == 4, 10.0), "les 4 joueurs sont dans le monde", _sys("players").get_active_peer_ids())
	_check(_net.get_admin_peer_id() in distinct, "un des joueurs administre la partie", _net.get_admin_peer_id())
	if _role == 1:
		_put("overflow_go")
	var overflow: Dictionary = await _take("overflow_done", 60.0)
	_check(overflow.get("refused", false), "un 5e joueur est refusé", overflow)
	_check(_net.get_players().size() == 4, "la liste reste à 4 après le refus")


func _test_transforms() -> void:
	var target: Vector3 = Vector3(-5.5 + 0.75 * (_role - 1), 0, -4.0)
	await _walk(target)
	await _seconds(0.7)
	var spots: Dictionary = await _barrier("positions", {"id": _me(), "x": _main.get_player().global_position.x, "z": _main.get_player().global_position.z})
	for role: int in _roles:
		if role == _role:
			continue
		var state: Dictionary = _net.get_transform_sync().get_interpolated_player(int(spots[role].id))
		var error: float = INF if state.is_empty() else Vector2(state.position.x - spots[role].x, state.position.z - spots[role].z).length()
		_check(error < 0.3, "la position de P%d arrive (écart %.3f m)" % [role, error], state)
	await _barrier("positions_read")


func _test_open() -> void:
	var results: Dictionary = await _race("open_bar", "open_bar", {})
	_check(_losers_got(results, ["ERR_WRONG_STATE"]), "les perdants reçoivent ERR_WRONG_STATE", results)
	_check(await _until(func() -> bool: return _sys("day_cycle").is_open(), 5.0), "le bar est ouvert chez ce joueur")
	if _me() != _net.get_admin_peer_id():
		var save: Dictionary = await _send("save_game", {"slot": "pirate"})
		_check(save.code == "ERR_UNAUTHORIZED", "un simple joueur ne peut pas sauvegarder", save)
	var far: Dictionary = await _send("stock_shelf", {"station_id": "shelf_1", "product_id": "sucette_fanfare", "quantity": 1})
	_check(far.code == "ERR_OUT_OF_RANGE", "un rayon hors de portée est refusé", far)


func _held(peer_id: int) -> Dictionary:
	return _sys("players").get_held_item(peer_id)


func _holders(item_id: String) -> int:
	var count: int = 0
	for peer_id: int in _sys("players").get_active_peer_ids():
		count += int(_held(peer_id).get("item_id", "") == item_id)
	return count


func _loose_drinks() -> Array:
	return _sys("inventory").get_items().filter(func(item: Dictionary) -> bool: return item.kind == "drink")


## Cinq courses sur la même tasse : le gagnant la repose entre deux.
func _test_pickup_race() -> void:
	if _role == 1:
		var made: Dictionary = await _send("prepare_drink", {"station_id": COFFEE, "product_id": "espresso_vallee"})
		_check(made.ok, "P1 prépare un petit noir", made)
	_check(await _until(func() -> bool: return _loose_drinks().size() == 1, 15.0), "la tasse apparaît chez tous")
	for turn: int in 5:
		var name: String = "pickup_item_%d" % (turn + 1)
		if _loose_drinks().is_empty():
			_check(false, "%s : tasse absente" % name)
			return
		var item: String = _loose_drinks()[0].item_id
		var results: Dictionary = await _race(name, "pickup_item", {"item_id": item})
		_check(_losers_got(results, ["ERR_NOT_FOUND", "ERR_LOCKED", "ERR_ALREADY_DONE"]), "%s : refus propre pour les perdants" % name, results)
		await _seconds(0.4)
		_check(_holders(item) == 1 and _loose_drinks().is_empty(), "%s : une seule tasse, dans une seule main" % name, [_holders(item), _loose_drinks()])
		await _barrier(name + "_seen")
		if _winner(results) == _role:
			var drop: Dictionary = await _send("drop_item", {"position": Vector3(-4.25, 0, -4.0)})
			_check(drop.ok, "%s : tasse reposée" % name, drop)
		await _until(func() -> bool: return _loose_drinks().size() == 1, 5.0)
		await _barrier(name + "_end")


func _test_prepare_race() -> void:
	var results: Dictionary = await _race("prepare_drink", "prepare_drink", {"station_id": COFFEE, "product_id": "espresso_vallee"})
	_check(_losers_got(results, ["ERR_LOCKED", "ERR_STATION_BUSY"]), "machine occupée pour les perdants", results)
	_check(await _until(func() -> bool: return _loose_drinks().size() == 2, 12.0), "une seule tasse de plus", _loose_drinks().size())
	await _barrier("prepare_end")


## Client prêt à payer, avec assez de patience pour que la course ait lieu.
func _paying_customer(excluded: Array) -> String:
	for c: Dictionary in _sys("customers").get_customers():
		if c.state == "paying" and not c.age_check_required and not c.paid and c.customer_id not in excluded:
			return c.customer_id
	return ""


func _next_paying_customer(name: String, excluded: Array) -> String:
	if _role == 1:
		var found: Array = [""]
		await _until(func() -> bool:
			found[0] = _paying_customer(excluded)
			return found[0] != "", 200.0)
		_put(name, {"id": found[0]})
	elif _role == 4:
		await _tend_bar(func() -> bool: return FileAccess.file_exists(_dir.path_join(name)))
		await _walk(Vector3(-1.75 + 0.75 * (_role - 1), 0, -3.75))
	var choice: Dictionary = await _take(name, 220.0)
	await _barrier(name + "_seen")
	_check(choice.id != "", "%s : un client vient payer" % name)
	return choice.id


## Un joueur tient le bar pour que la file avance : contrôle d'âge, boissons, tabac.
func _tend_bar(is_over: Callable) -> void:
	while not is_over.call():
		await _seconds(0.2)
		for c: Dictionary in _sys("customers").get_customers():
			if c.state == "waiting_order" and not is_over.call():
				await _serve_customer(c)
				break


func _serve_customer(c: Dictionary) -> void:
	await _walk(Vector3(-1.75, 0, -3.75))
	if c.age_check_required:
		await _send("age_check", {"customer_id": c.customer_id, "approved": c.age >= 18})
	for line: Dictionary in c.order.lines:
		if line.served:
			continue
		var type: String = root.get_node("DataLoader").get_product(line.product_id).station_type
		if type == "tobacco_counter":
			await _walk(Vector3(-2.25, 0, -4.0))
			await _send("interact_station", {"station_id": "tobacco_counter_1", "action": "take", "product_id": line.product_id, "quantity": 1})
		else:
			await _walk(Vector3(-4.25, 0, -4.0))
			var fresh: Callable = func() -> Array: return _loose_drinks().filter(func(item: Dictionary) -> bool: return item.product_id == line.product_id)
			if fresh.call().is_empty():
				await _send("prepare_drink", {"station_id": type + "_1", "product_id": line.product_id})
				await _until(func() -> bool: return not fresh.call().is_empty(), 15.0)
			if fresh.call().is_empty():
				return
			await _send("pickup_item", {"item_id": fresh.call()[0].item_id})
		await _walk(Vector3(-1.75, 0, -3.75))
		await _send("serve_customer", {"customer_id": c.customer_id})
		if not _held(_me()).is_empty():
			await _send("drop_item", {"position": Vector3(-1.75, 0, -3.75)})


func _test_checkout_race() -> void:
	await _walk(Vector3(-1.75 + 0.75 * (_role - 1), 0, -3.75))
	await _barrier("checkout_places")
	var id: String = await _next_paying_customer("client_1", [])
	var results: Dictionary = await _race("checkout_customer", "checkout_customer", {"customer_id": id})
	_check(_losers_got(results, ["ERR_ALREADY_DONE", "ERR_LOCKED"]), "encaissement refusé aux perdants", results)
	await _seconds(0.5)
	_check_single_sale(id, results)
	# Deuxième client : seul celui qui ouvre la caisse peut conclure.
	var second: String = await _next_paying_customer("client_2", [id])
	var begun: Dictionary = await _race("checkout_begin", "checkout_customer", {"customer_id": second, "phase": "begin"})
	_check(_losers_got(begun, ["ERR_LOCKED"]), "la caisse est verrouillée pour les perdants", begun)
	var winner: int = _winner(begun)
	if _role != winner:
		var stolen: Dictionary = await _send("checkout_customer", {"customer_id": second})
		_check(stolen.code == "ERR_LOCKED", "personne ne vole l'encaissement ouvert", stolen)
	await _barrier("checkout_stolen")
	if _role == winner:
		var done: Dictionary = await _send("checkout_customer", {"customer_id": second})
		_check(done.ok, "le gagnant conclut l'encaissement", done)
	await _barrier("checkout_closed")
	await _seconds(0.5)
	_check_single_sale(second, {})


func _check_single_sale(id: String, results: Dictionary) -> void:
	var sales: Array = _entries("sale").filter(func(entry: Dictionary) -> bool: return entry.context.get("customer_id") == id)
	_check(sales.size() == 1, "%s : une seule vente dans le grand livre" % id, sales)
	if sales.size() == 1 and not results.is_empty() and _winner(results) > 0:
		_check(is_equal_approx(sales[0].amount, results[_winner(results)].data.total), "%s : le montant crédité est celui du ticket" % id, sales)


func _test_furniture_race() -> void:
	await _barrier("furniture_start")
	var count: int = _sys("construction").get_furniture_list().size()
	var spent: int = _entries("furniture").size()
	var results: Dictionary = await _race("place_furniture", "place_furniture",
			{"furniture_id": "bistro_chair", "cell_x": FURNITURE_CELL.x, "cell_z": FURNITURE_CELL.y, "rotation": 0})
	_check(_losers_got(results, ["ERR_CELL_BLOCKED", "ERR_LOCKED"]), "case prise pour les perdants", results)
	await _seconds(0.5)
	_check(_sys("construction").get_furniture_list().size() == count + 1, "un seul meuble de plus", [count, _sys("construction").get_furniture_list().size()])
	_check(_entries("furniture").size() == spent + 1, "une seule chaise payée", _entries("furniture"))
	await _barrier("furniture_end")


## Quatre prélèvements simultanés de 5 paquets sur un stock limité.
func _test_stock_race() -> void:
	await _walk(Vector3(-3.0 + 0.6 * (_role - 1), 0, -4.0))
	await _barrier("stock_start")
	var before: int = _stock("blondines_saint_remy")
	var results: Dictionary = await _race("prise_de_stock", "interact_station",
			{"station_id": "tobacco_counter_1", "action": "take", "product_id": "blondines_saint_remy", "quantity": 5}, 0)
	var winners: int = _roles.filter(func(role: int) -> bool: return results[role].ok).size()
	await _seconds(0.5)
	var after: int = _stock("blondines_saint_remy")
	_check(winners >= 1 and winners <= floori(before / 5.0), "pas plus de prises que de stock (%d pour %d unités)" % [winners, before], results)
	_check(_losers_got(results, ["ERR_INSUFFICIENT_STOCK"]), "stock insuffisant pour les autres", results)
	# Un client peut acheter un paquet pendant la course : le reste ne peut que baisser d'autant.
	_check(after >= 0 and after <= before - 5 * winners and after >= before - 5 * winners - 3, "stock exact et jamais négatif", [before, winners, after])
	await _barrier("stock_seen")
	if results[_role].ok:
		_check((await _send("drop_item", {"position": Vector3(-3.0 + 0.6 * (_role - 1), 0, -4.0)})).ok, "paquets reposés")
	await _barrier("stock_end")


func _test_crate_race() -> void:
	var before: int = 0
	if _role == 1:
		var order: Dictionary = await _send("order_supplier", {"supplier_id": "fournil_saint_remy", "items": {"tarte_pommes_simone": 1}})
		_check(order.ok, "P1 commande un carton", order)
	await _walk([Vector3(-2.75, 0, -7.25), Vector3(-1.75, 0, -6.75), Vector3(-0.75, 0, -7.25), Vector3(-2.75, 0, -8.25)][_role - 1])
	_check(await _until(func() -> bool: return not _sys("inventory").get_crates().is_empty(), 150.0), "le carton arrive chez tous")
	if _sys("inventory").get_crates().is_empty():
		return
	var crate: Dictionary = _sys("inventory").get_crates()[0]
	before = _sys("inventory").get_quantity(crate.product_id, "reserve")
	var results: Dictionary = await _race("pickup_crate", "pickup_item", {"item_id": crate.crate_id})
	_check(_losers_got(results, ["ERR_NOT_FOUND", "ERR_LOCKED", "ERR_ALREADY_DONE"]), "carton déjà pris pour les perdants", results)
	await _seconds(0.5)
	_check(_sys("inventory").get_crates().is_empty(), "le carton n'est plus au sol")
	await _barrier("crate_seen")
	if _winner(results) == _role:
		var unpacked: Dictionary = await _send("receive_crate", {"crate_id": _held(_me()).get("crate_id", crate.crate_id)})
		_check(unpacked.ok, "le porteur déballe son carton", unpacked)
	await _barrier("crate_end")
	await _seconds(0.5)
	_check(_sys("inventory").get_quantity(crate.product_id, "reserve") == before + int(crate.quantity), "la réserve reçoit le carton une seule fois",
			[before, crate.quantity, _sys("inventory").get_quantity(crate.product_id, "reserve")])


## Achats simultanés : une amélioration, puis quatre remboursements que la caisse ne peut pas tous payer.
func _test_money_race() -> void:
	await _barrier("money_start")
	var upgrade: Dictionary = await _race("buy_upgrade", "buy_upgrade", {"upgrade_id": "svc_moulin_regle"})
	_check(_losers_got(upgrade, ["ERR_ALREADY_DONE", "ERR_LOCKED"]), "amélioration déjà acquise pour les perdants", upgrade)
	await _seconds(0.4)
	_check(_entries("upgrade").size() == 1, "une seule amélioration payée", _entries("upgrade"))
	await _barrier("debt_start")
	var results: Dictionary = await _race("pay_debt", "pay_debt", {"amount": 150.0}, 0)
	await _seconds(0.4)
	var paid: int = _roles.filter(func(role: int) -> bool: return results[role].ok).size()
	_check(_losers_got(results, ["ERR_INSUFFICIENT_FUNDS"]), "caisse insuffisante pour les perdants", results)
	_check(_sys("economy").get_cash() >= 0.0, "la caisse n'est jamais négative", _sys("economy").get_cash())
	_check(is_equal_approx(_sys("economy").get_debt(), 3000.0 - 150.0 * paid) and _entries("debt").size() == paid, "la dette baisse exactement de %d × 150 €" % paid, _sys("economy").get_debt())
	await _barrier("money_end")


# --- Coupure de P3 ------------------------------------------------------------------------------------

func _test_disconnect() -> void:
	if _role == 3:
		await _walk(Vector3(-4.0, 0, -4.0))
		# Le barman a pu servir toutes les tasses : P3 prépare la sienne.
		if _loose_drinks().is_empty():
			await _send("prepare_drink", {"station_id": COFFEE, "product_id": "espresso_vallee"})
			await _until(func() -> bool: return not _loose_drinks().is_empty(), 15.0)
		if not _check(not _loose_drinks().is_empty(), "une tasse est disponible"):
			return
		var held_id: String = _loose_drinks()[0].item_id
		var item: Dictionary = await _send("pickup_item", {"item_id": held_id})
		_check(item.ok, "P3 tient une tasse au moment de la coupure", item)
		print("P3 PEER_KILLED %d réussies, %d échouées" % [_passed, _failures.size()])
		_put("p3_ready_to_die", {"id": _me(), "item_id": held_id, "x": _main.get_player().global_position.x,
				"z": _main.get_player().global_position.z, "loose": _loose_drinks().size()})
		await _seconds(120.0)
		return
	var victim: Dictionary = await _take("p3_ready_to_die")
	if victim.is_empty():
		return
	_roles = [1, 2, 4]
	await _take("p3_killed")
	var lost: int = Time.get_ticks_msec()
	_check(await _until(func() -> bool: return _net.get_players().size() == 3, 60.0), "P3 disparaît de la liste", _net.get_players())
	print("P%d INFO départ de P3 vu après %d ms" % [_role, Time.get_ticks_msec() - lost])
	_check(_events.any(func(event: Array) -> bool: return event[0] == "peer_left" and event[1] == int(victim.id)), "peer_left reçu pour P3", _events)
	await _seconds(0.5)
	# Un objet reposé reçoit un nouvel identifiant : on cherche la tasse là où était P3.
	var dropped: Array = _loose_drinks().filter(func(entry: Dictionary) -> bool:
		return entry.product_id == "espresso_vallee" and Vector2(entry.position.x - victim.x, entry.position.z - victim.z).length() < 0.5)
	_check(dropped.size() == 1 and _loose_drinks().size() == int(victim.loose) + 1 and _holders(victim.item_id) == 0
			and _loose_drinks().all(func(entry: Dictionary) -> bool: return entry.item_id != victim.item_id),
			"la tasse que tenait P3 est retombée à ses pieds, ni perdue ni doublée", [victim, _loose_drinks()])
	var revision: int = _router.get_revision()
	_check(await _until(func() -> bool: return _router.get_revision() > revision + 5, 20.0), "le monde continue sans P3")
	var spot: Dictionary = await _send("set_price", {"product_id": "espresso_vallee", "price": 2.5 + 0.1 * _role})
	_check(spot.ok, "les commandes passent toujours", spot)
	await _barrier("p3_gone")
	_roles = [1, 2, 3, 4]
	if _role == 1:
		_put("p3_may_return")
	_check(await _until(func() -> bool: return _net.get_players().size() == 4, 60.0), "P3 est revenu", _net.get_players())
	_check(await _until(func() -> bool: return _events.any(func(event: Array) -> bool: return event[0] == "peer_reconnected"), 5.0), "reconnexion annoncée, pas un nouveau joueur", _events)
	await _barrier("p3_back")
	_digests.clear()
	await _seconds(6.0)
	await _compare_digests("etat_apres_retour_P3", 20)


func _run_rejoin() -> void:
	if not await _join():
		return
	_check(await _until(func() -> bool: return _net.get_players().size() == 4, 20.0), "P3 revient dans une partie à 4")
	_check(_sys("day_cycle").is_open(), "le bar est toujours ouvert dans l'instantané")
	_check(_sys("upgrades").has_upgrade("svc_moulin_regle"), "l'amélioration est dans l'instantané")
	_check(_entries("upgrade").size() == 1 and not _entries("sale").is_empty(), "le grand livre est dans l'instantané")
	var position: Vector3 = _sys("players").get_position(_me())
	_check(Vector2(position.x + 4.0, position.z + 4.0).length() < 0.5, "P3 retrouve sa place", position)
	_check(_sys("players").get_active_peer_ids().size() == 4, "pas de doublon de P3 dans le monde", _sys("players").get_active_peer_ids())
	await _barrier("p3_back")
	_digests.clear()
	await _seconds(6.0)
	await _compare_digests("etat_apres_retour_P3", 20)
	await _test_day_end()
	await _test_server_restart()


# --- Fin de journée, sauvegarde et redémarrage -----------------------------------------------------------

func _test_day_end() -> void:
	await _walk(Vector3(-1.75 + 0.75 * (_role - 1), 0, -3.75))
	await _barrier("closing_start")
	await _race("close_bar", "close_bar", {})
	# P4 sert et P2 encaisse les derniers clients : le bilan attend que la salle soit vide.
	var deadline: int = Time.get_ticks_msec() + 330000
	while _sys("day_cycle").get_phase() != "summary" and Time.get_ticks_msec() < deadline:
		for c: Dictionary in _sys("customers").get_customers():
			if c.state == "waiting_order" and _role == 4:
				await _serve_customer(c)
			elif c.state == "paying" and not c.age_check_required and _role == 2:
				await _send("checkout_customer", {"customer_id": c.customer_id})
		await _seconds(0.5)
	if not _check(_sys("day_cycle").get_phase() == "summary", "le bilan arrive chez tous", _sys("day_cycle").get_phase()):
		return
	var report: Dictionary = _sys("economy").get_reports().back()
	var reports: Dictionary = await _barrier("report", {"profit": report.profit, "cash": report.cash, "charges": report.fixed_charges})
	for role: int in _roles:
		_check(reports[role] == reports[_role], "même bilan que P%d" % role, reports)
	_check(is_equal_approx(report.fixed_charges, 100.8), "charges fixes à 4 joueurs : 63 × 1,6 = 100,80 €", report.fixed_charges)
	var results: Dictionary = await _race("next_day", "next_day", {})
	_check(_losers_got(results, ["ERR_WRONG_STATE"]), "un seul passage au lendemain", results)
	await _seconds(0.7)
	_check(_sys("day_cycle").get_day() == 2, "jour 2 et pas davantage", _sys("day_cycle").get_day())
	await _barrier("day_two")


func _facts() -> Dictionary:
	return {"day": _sys("day_cycle").get_day(), "cash": "%.2f" % _sys("economy").get_cash(), "debt": "%.2f" % _sys("economy").get_debt(),
		"reputation": "%.4f" % _sys("economy").get_reputation(), "upgrade": _sys("upgrades").has_upgrade("svc_moulin_regle"),
		"furniture": _sys("construction").get_furniture_list().size(), "ledger": _sys("economy").get_ledger().size(),
		"stock": root.get_node("DataLoader").get_all_products().map(func(product: Dictionary) -> int: return _stock(product.id))}


func _test_server_restart() -> void:
	if _me() == _net.get_admin_peer_id():
		var saved: Dictionary = await _send("save_game")
		_check(saved.ok, "l'administrateur sauvegarde", saved)
	var expected: Dictionary = await _barrier("before_kill", _facts())
	for role: int in _roles:
		_check(expected[role] == expected[_role], "avant l'arrêt, même état que P%d" % role, [expected[role], expected[_role]])
	if _role == 1:
		var file: Variant = JSON.parse_string(FileAccess.get_file_as_string(_save_dir.path_join("server.json")))
		_check(file is Dictionary and "%.2f" % file.systems.economy.cash == expected[1].cash and int(file.systems.day_cycle.day) == 2,
				"le fichier du serveur contient la caisse et le jour vus par les clients")
		_put("server_may_die")
	await _take("server_killed")
	_check(await _until(func() -> bool: return _net.get_connection_state() != "connected", 60.0), "la perte du serveur est détectée")
	print("P%d INFO état après l'arrêt : %s" % [_role, _net.get_connection_state()])
	await _take("server_back", 60.0)
	var is_back: bool = await _until(func() -> bool: return _net.get_connection_state() == "connected", 40.0)
	_check(is_back, "reconnexion automatique au serveur relancé", _net.get_connection_state())
	if not is_back:
		await _join()
	_check(await _until(func() -> bool: return _net.get_players().size() == 4, 40.0), "les 4 joueurs sont de retour", _net.get_players())
	await _seconds(0.5)
	var now: Dictionary = JSON.parse_string(JSON.stringify(_facts()))
	for key: String in now:
		_check(now[key] == expected[_role][key], "après redémarrage, %s conservé" % key, [expected[_role][key], now[key]])
	_check(_sys("players").get_active_peer_ids().size() == 4, "4 joueurs actifs, aucun fantôme", _sys("players").get_active_peer_ids())
	if _role == 1:
		print("P1 INFO état persisté : jour %d, caisse %s €, dette %s €, %d meubles" % [int(now.day), now.cash, now.debt, int(now.furniture)])
	await _barrier("after_restart")
	await _race("open_day_two", "open_bar", {})
	await _barrier("finished")


# --- Cinquième joueur -----------------------------------------------------------------------------------

func _run_overflow() -> void:
	var codes: Array = []
	_bus.connect("connection_failed", func(code: String) -> void: codes.append(code))
	_net.join_game("127.0.0.1", _port, "Joueur 5")
	await _until(func() -> bool: return not codes.is_empty() or _net.get_connection_state() == "connected", 20.0)
	_check(codes == ["ERR_SERVER_FULL"], "le 5e joueur reçoit ERR_SERVER_FULL", codes)
	_put("overflow_done", {"refused": not codes.is_empty(), "codes": codes})
