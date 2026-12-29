class_name CustomerSystem
extends SimSystem

var balance: Dictionary
var rng := RandomNumberGenerator.new()
var _profiles: Array[Dictionary] = []
var _villagers: Array[Dictionary] = []
var _active: Dictionary = {}
var _brains: Dictionary = {}
var _queue: Array[String] = []
var _next_id: int
var _spawn_day: int
var _spawned: int
var _traffic: float
var _visits: Dictionary = {}
var _fallback := FloorNavigationGrid.new()


func get_system_id() -> String:
	return "customers"


func get_handled_commands() -> Array[String]:
	return ["serve_customer", "checkout_customer", "age_check"]


func setup() -> void:
	for id: String in _active:
		NpcMover.remove(root, id, NpcMover.navigation(root, _fallback))
	_fallback.setup()
	balance = get_data_loader().get_economy_balance()
	_profiles = get_data_loader().get_customer_archetypes()
	_villagers = get_data_loader().get_villagers()
	_active.clear()
	_brains.clear()
	_queue.clear()
	_visits.clear()
	_spawn_day = 0
	_spawned = 0
	_traffic = 0.0
	_next_id = 1
	var bus: Node = get_event_bus()
	if not bus.stock_reservation_released.is_connected(_on_release):
		bus.stock_reservation_released.connect(_on_release)


func get_customer(customer_id: String) -> Dictionary:
	return _active.get(customer_id, {}).duplicate(true)


func get_customers() -> Array[Dictionary]:
	var customers: Array[Dictionary] = []
	customers.assign(_active.values().duplicate(true))
	return customers


func get_queue() -> Array[String]:
	return _queue.duplicate()


func modifier(key: String, fallback: float = 1.0) -> float:
	var upgrades: Node = root.get_system("upgrades")
	return upgrades.get_modifier(key, fallback) if upgrades != null else fallback


func tick(delta: float) -> void:
	var cycle: Node = root.get_system("day_cycle")
	if cycle != null:
		delta = cycle.simulation_delta(delta)
		if delta > 0.0 and cycle.is_open():
			_arrivals(cycle, delta)
	if delta <= 0.0:
		return
	var grid: FloorNavigationGrid = NpcMover.navigation(root, _fallback)
	for id: String in _active.keys():
		var c: Dictionary = _active[id]
		_brains[id].tick(self, c, grid, delta)
		if _active.has(id):
			NpcMover.sync(root, id, c, grid)


func _arrivals(cycle: Node, delta: float) -> void:
	var rules: Dictionary = balance.traffic
	if _spawn_day != cycle.get_day():
		_spawn_day = cycle.get_day()
		_spawned = 0
		_traffic = 0.0
		_visits.clear()
		for profile: Dictionary in _villagers:
			if rng.randf() < rules.villager_visit_chance_per_day:
				_visits[profile.id] = rng.randf_range(profile.arrival_hour_min, profile.arrival_hour_max)
	var network: Node = get_node_or_null("/root/NetworkManager")
	var index: int = clampi(network.get_players().size() - 1, 0, 3) if network != null else 0
	var coop: Dictionary = balance.coop_scaling
	if _spawned >= coop.max_customers_per_day_by_player_count[index]:
		return
	var economy: Node = root.get_system("economy")
	var maintenance: Node = root.get_system("maintenance")
	var reputation: float = economy.get_reputation() if economy != null else balance.initial_reputation
	var cleanliness: float = maintenance.get_cleanliness() if maintenance != null else balance.initial_cleanliness
	var rate: float = rules.base_customers_per_day * (rules.reputation_spawn_base + reputation * rules.reputation_spawn_per_point)
	rate *= modifier("customer_spawn_mult") * rules.weekday_spawn_mult[(_spawn_day - 1) % 7]
	rate *= coop.spawn_mult_by_player_count[index] * clampf(cleanliness / balance.initial_cleanliness, 0.4, 1.0)
	var opening: float = balance.day_cycle.doors_close_hour - balance.day_cycle.doors_open_hour
	var hours: float = balance.day_cycle.clock_end_hour - balance.day_cycle.clock_start_hour
	_traffic += rate * delta * hours / (opening * balance.day_cycle.day_duration_sec)
	var hour: float = cycle.get_game_hour()
	for id: String in _visits.keys():
		if hour >= _visits[id]:
			_visits.erase(id)
			if hour <= get_data_loader().get_villager(id).arrival_hour_max:
				spawn_customer(id)
				_traffic -= 1.0
				return
	if _traffic >= 1.0:
		_traffic -= 1.0
		spawn_customer()


func spawn_customer(profile_id: String = "") -> String:
	if not root.is_authority():
		return ""
	var cycle: Node = root.get_system("day_cycle")
	var hour: float = cycle.get_game_hour() if cycle != null else balance.day_cycle.doors_open_hour
	if profile_id.is_empty():
		var candidates: Array[String] = []
		var weights := PackedFloat32Array()
		for p: Dictionary in _profiles:
			if hour >= p.arrival_hour_min and hour <= p.arrival_hour_max:
				candidates.append(p.id)
				weights.append(p.spawn_weight)
		if candidates.is_empty():
			return ""
		profile_id = candidates[rng.rand_weighted(weights)]
	var profile: Dictionary = get_data_loader().get_customer_profile(profile_id)
	if profile.is_empty():
		return ""
	var id: String = "cust_%d" % _next_id
	_next_id += 1
	_spawned += 1
	var age: int = rng.randi_range(profile.age_min, profile.age_max)
	var exit: int = rng.randi_range(0, GameConstants.STREET_SPAWNS.size() - 1)
	var day: int = cycle.get_day() if cycle != null else 1
	var c: Dictionary = {"customer_id": id, "profile_id": profile_id, "age": age, "birth_date": AgeCheckLogic.birth_date(age, day, rng),
		"state": "entering", "position": GameConstants.STREET_SPAWNS[exit], "exit": exit, "yaw": 0.0,
		"queue_slot": -1, "satisfaction": 75.0, "adjustment": 0.0, "wait": 0.0, "elapsed": 0.0,
		"patience": profile.patience_sec, "age_check_required": false, "order": {"lines": [], "is_takeaway": false},
		"seat": {}, "paid": false, "reason": ""}
	_active[id] = c
	_brains[id] = CustomerBrain.new()
	NpcMover.sync(root, id, c, NpcMover.navigation(root, _fallback))
	_commit(c, [["customer_spawned", c.duplicate(true)]])
	return id


func enqueue(c: Dictionary) -> void:
	if _queue.size() < GameConstants.QUEUE_MAX_SLOTS:
		c.queue_slot = _queue.size()
		_queue.append(c.customer_id)
		transition(c, "queueing", [["customer_queued", c.customer_id, c.queue_slot]])
	elif c.elapsed >= c.patience:
		depart(c, "angry")


func dequeue(c: Dictionary) -> void:
	_queue.erase(c.customer_id)
	c.queue_slot = -1
	for slot: int in _queue.size():
		_active[_queue[slot]].queue_slot = slot


func transition(c: Dictionary, state: String, events: Array = []) -> int:
	events.push_front(["customer_state_changed", c.customer_id, c.state, state])
	c.state = state
	c.elapsed = 0.0
	if state == "gone":
		_remove(c.customer_id)
	return _commit(c, events)


func _remove(id: String) -> void:
	_active.erase(id)
	_brains.erase(id)
	NpcMover.remove(root, id, NpcMover.navigation(root, _fallback))


func depart(c: Dictionary, reason: String, events: Array = []) -> int:
	dequeue(c)
	c.reason = reason
	c.seat = {}
	var inventory: Node = root.get_system("inventory")
	for line: Dictionary in c.order.lines:
		if inventory != null and not line.reservation.is_empty():
			inventory.release_reservation(line.reservation)
	var economy: Node = root.get_system("economy")
	if reason == "angry" and economy != null:
		economy.record_customer_lost()
	var locks: LockTable = get_node("/root/CommandRouter").get_lock_table()
	var key: String = "customer:" + c.customer_id
	if locks.get_owner(key) != 0 and not c.paid:
		locks.release(key, locks.get_owner(key))
		events.append(["checkout_cancelled", c.customer_id])
	events.append(["customer_left", c.customer_id, reason, c.satisfaction])
	return transition(c, "leaving_angry" if reason == "angry" else "leaving", events)


func send_everyone_home() -> void:
	if root.is_authority():
		for c: Dictionary in _active.values():
			if c.state not in ["leaving", "leaving_angry"]:
				depart(c, "done" if c.paid else "closed")


func change_satisfaction(delta: float) -> void:
	if root.is_authority() and is_finite(delta):
		for c: Dictionary in _active.values():
			c.adjustment += delta
			c.satisfaction = clampf(c.satisfaction + delta, 0.0, 100.0)
			_commit(c, [["customer_satisfaction_changed", c.customer_id, c.satisfaction]])


func pending_reservation(product_id: String, claimed: Array[String]) -> String:
	for c: Dictionary in _active.values():
		if c.state in ["ordering", "waiting_order"]:
			for line: Dictionary in c.order.lines:
				if line.product_id == product_id and not line.served and line.reservation != "" and line.reservation not in claimed:
					return line.reservation
	return ""


func _on_release(reservation_id: String) -> void:
	if not root.is_authority():
		return
	for c: Dictionary in _active.values():
		for line: Dictionary in c.order.lines:
			if line.reservation == reservation_id:
				line.reservation = ""
				_commit(c, [])
				return


func handle_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		"serve_customer":
			return serve(payload.customer_id, payload.get("item_id", ""), peer_id)
		"checkout_customer":
			return checkout(payload.customer_id, peer_id, payload.get("change_given", -1.0), payload.get("phase", "confirm"))
		"age_check":
			return _age_check(payload.customer_id, payload.approved)
	return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)


func _age_check(id: String, approved: bool) -> Dictionary:
	var c: Dictionary = _active.get(id, {})
	if c.is_empty() or not c.age_check_required or c.state not in ["ordering", "waiting_order"]:
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var result: Dictionary = AgeCheckLogic.evaluate(c.age, approved, balance.age_check)
	c.age_check_required = false
	var economy: Node = root.get_system("economy")
	if economy != null and result.reputation != 0.0:
		economy.change_reputation(result.reputation, "age_check")
	var events: Array = [["age_check_resolved", id, approved, result.was_correct]]
	var revision: int
	if approved:
		# Le comptoir prélève lui-même l'unité avec l'action « take » du joueur.
		for line: Dictionary in c.order.lines:
			if get_data_loader().get_product(line.product_id).station_type == "tobacco_counter":
				root.get_system("inventory").release_reservation(line.reservation)
		revision = _commit(c, events)
	else:
		c.satisfaction = clampf(c.satisfaction + result.satisfaction, 0.0, 100.0)
		events.append(["customer_satisfaction_changed", id, c.satisfaction])
		revision = depart(c, "refused", events)
	return CommandTypes.make_result(true, GameConstants.OK, result, revision)


func serve(customer_id: String, item_id: String, peer_id: int) -> Dictionary:
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var c: Dictionary = _active.get(customer_id, {})
	if c.get("state") != "waiting_order":
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var inventory: Node = root.get_system("inventory")
	var players: Node = root.get_system("players")
	var item: Dictionary = {}
	if peer_id == 0:
		item = inventory.get_item(item_id)
	elif players != null:
		item = players.get_held_item(peer_id)
	if item.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_HANDS_EMPTY)
	if item_id != "" and item.item_id != item_id:
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	for line: Dictionary in c.order.lines:
		if line.served or line.product_id != item.product_id or item.quantity != line.quantity:
			continue
		var product: Dictionary = get_data_loader().get_product(item.product_id)
		if c.age_check_required and product.requires_age_check:
			return CommandTypes.make_result(false, GameConstants.ERR_AGE_CHECK_REQUIRED)
		if item.kind != ("product" if product.station_type == "tobacco_counter" else "drink"):
			continue
		if peer_id == 0:
			if not inventory.remove_item(item_id):
				return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
		else:
			var taken: Dictionary = players.take_held_item(peer_id, item_id)
			if not taken.ok:
				return taken
		line.served = true
		if line.reservation != "":
			inventory.release_reservation(line.reservation)
		var revision: int = _commit(c, [["customer_served", customer_id, item.product_id, peer_id]])
		return CommandTypes.make_result(true, GameConstants.OK, {"product_id": item.product_id,
			"order_complete": CustomerBrain.is_complete(c)}, revision)
	return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)


func checkout(customer_id: String, peer_id: int, change_given: float = -1.0, phase: String = "confirm") -> Dictionary:
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var c: Dictionary = _active.get(customer_id, {})
	if c.is_empty() or c.paid:
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	if c.age_check_required:
		return CommandTypes.make_result(false, GameConstants.ERR_AGE_CHECK_REQUIRED)
	if c.state != "paying":
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	if phase not in ["begin", "confirm", "cancel"] or not is_finite(change_given) or (change_given < 0 and change_given != -1):
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
	var key: String = "customer:" + customer_id
	var locks: LockTable = get_node("/root/CommandRouter").get_lock_table()
	if locks.is_locked_by_other(key, peer_id):
		return CommandTypes.make_result(false, GameConstants.ERR_LOCKED)
	var data: Dictionary = CustomerBrain.bill(self, c)
	var revision: int
	if phase == "cancel":
		locks.release(key, peer_id)
		revision = _commit(c, [["checkout_cancelled", customer_id]])
	elif phase == "begin":
		locks.try_acquire(key, peer_id)
		revision = _commit(c, [["checkout_started", customer_id, peer_id]])
	else:
		var economy: Node = root.get_system("economy")
		if economy == null:
			return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
		if change_given >= 0 and GameConstants.round_money(change_given) != data.change_due:
			return CommandTypes.make_result(false, GameConstants.ERR_INVALID_PAYLOAD)
		var sale: Dictionary = economy.credit(data.total, "sale", {"tx_id": "sale_" + customer_id, "customer_id": customer_id})
		if not sale.ok:
			return sale
		c.paid = true
		c.satisfaction = data.satisfaction
		if data.tip > 0.0:
			economy.credit(data.tip, "tip", {"customer_id": customer_id})
		economy.record_cost_of_goods(data.cost)
		economy.record_customer_served(c.satisfaction)
		locks.release(key, peer_id)
		var events: Array = [["customer_satisfaction_changed", customer_id, c.satisfaction],
			["checkout_completed", customer_id, data.total, data.tip, peer_id]]
		revision = transition(c, "chatting", events)
	return CommandTypes.make_result(true, GameConstants.OK, data, revision)


func _commit(c: Dictionary, events: Array) -> int:
	var delta: Dictionary = {"customer": c.duplicate(true), "queue": get_queue(), "events": events, "next_id": _next_id}
	var revision: int = publish_delta(delta)
	_notify(delta)
	return revision


func _notify(delta: Dictionary) -> void:
	if delta.customer.state != "gone":
		NpcBody.update_view(root, delta.customer)
	for event: Array in delta.events:
		get_event_bus().callv("emit_signal", event)


func apply_delta(delta: Dictionary) -> void:
	var c: Dictionary = delta.customer.duplicate(true)
	if c.state == "gone":
		_remove(c.customer_id)
	else:
		_active[c.customer_id] = c
	_queue.assign(delta.queue)
	for i: int in _queue.size():
		_active[_queue[i]].queue_slot = i
	_next_id = delta.next_id
	_notify(delta)


func get_rng_state() -> Dictionary:
	return {"seed": str(rng.seed), "state": str(rng.state)}


func restore_rng_state(state: Dictionary) -> void:
	if state.has("seed"):
		rng.seed = str(state.seed).to_int()
	if state.has("state"):
		rng.state = str(state.state).to_int()


func to_save_dict() -> Dictionary:
	var records: Array[Dictionary] = []
	for c: Dictionary in _active.values():
		records.append(NpcMover.serialize(c))
	return {"active": records, "queue": get_queue(), "next_id": _next_id, "visits": _visits.duplicate(),
		"spawn_day": _spawn_day, "spawned": _spawned, "traffic": _traffic, "rng": get_rng_state()}


func from_save_dict(data: Dictionary) -> void:
	setup()
	_next_id = int(data.get("next_id", 1))
	_queue.assign(data.get("queue", []))
	_spawn_day = int(data.get("spawn_day", 0))
	_spawned = int(data.get("spawned", 0))
	_traffic = data.get("traffic", 0.0)
	_visits = data.get("visits", {}).duplicate()
	restore_rng_state(data.get("rng", {}))
	for record: Dictionary in data.get("active", []):
		var c: Dictionary = NpcMover.deserialize(record)
		for field: String in ["queue_slot", "age", "exit"]:
			c[field] = int(c[field])
		for line: Dictionary in c.order.lines:
			line.quantity = int(line.quantity)
		_active[c.customer_id] = c
		_brains[c.customer_id] = CustomerBrain.new()
		NpcMover.sync(root, c.customer_id, c, NpcMover.navigation(root, _fallback))
		NpcBody.update_view(root, c)
