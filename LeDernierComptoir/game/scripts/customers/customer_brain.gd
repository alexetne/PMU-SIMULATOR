class_name CustomerBrain
extends RefCounted
## Un cerveau par client. Seul CustomerSystem publie les transitions et gère la file.

var mover := NpcMover.new()


func tick(system: CustomerSystem, c: Dictionary, grid: FloorNavigationGrid, delta: float) -> void:
	c.elapsed += delta
	if c.state in ["queueing", "ordering", "waiting_order", "paying"]:
		c.wait += delta
		if c.wait >= c.patience:
			system.depart(c, "angry")
			return
	match c.state:
		"entering":
			if mover.walk(c, Vector3(0.25, 0, 3.75), grid, delta):
				system.transition(c, "browsing")
		"browsing":
			if c.elapsed > 0.8:
				system.enqueue(c)
		"queueing":
			var target: Vector3 = GameConstants.QUEUE_HEAD + Vector3.BACK * GameConstants.QUEUE_SPACING * c.queue_slot
			if mover.walk(c, target, grid, delta) and c.queue_slot == 0:
				_order(system, c)
		"ordering":
			if c.elapsed >= 0.5:
				system.transition(c, "waiting_order")
		"waiting_order":
			if is_complete(c):
				system.dequeue(c)
				if not c.order.is_takeaway:
					c.seat = _seat(system, grid, c)
				system.transition(c, "paying" if c.seat.is_empty() else "going_to_seat")
		"going_to_seat":
			var seat: Vector3 = GameConstants.cell_to_world(GameConstants.key_to_cell(c.seat.cell))
			if mover.walk(c, seat, grid, delta):
				system.transition(c, "consuming")
			elif c.elapsed > 15.0:
				c.seat = {}
				system.transition(c, "paying")
		"consuming":
			if c.elapsed >= 6.0:
				var maintenance: Node = system.root.get_system("maintenance")
				if maintenance != null:
					maintenance.add_dirt_spot("dirty_table", c.position, c.seat.table_id)
				c.seat = {}
				system.transition(c, "paying")
		"paying":
			mover.walk(c, GameConstants.QUEUE_HEAD + Vector3.RIGHT, grid, delta)
		"chatting":
			if c.elapsed >= 2.0:
				system.depart(c, "done")
		"leaving", "leaving_angry":
			if mover.walk(c, GameConstants.STREET_SPAWNS[c.exit], grid, delta) or c.elapsed > 25.0:
				system.transition(c, "gone")


func _seat(system: CustomerSystem, grid: FloorNavigationGrid, c: Dictionary) -> Dictionary:
	var occupied: Array[String] = []
	for other: Dictionary in system.get_customers():
		if not other.seat.is_empty():
			occupied.append(other.seat.id)
	var events_sys: Node = system.root.get_system("events")
	var blocked_raw: Variant = events_sys.call("get_effect", "seats_blocked", 0) if events_sys != null and events_sys.has_method("get_effect") else 0
	var blocked_count: int = maxi(0, int(blocked_raw)) if blocked_raw != null else 0
	if blocked_count > 0:
		var total_chairs: int = grid.chair_footprints.size()
		var construction_check: Node = system.root.get_system("construction")
		if construction_check != null and construction_check.has_method("get_furniture_list"):
			var counted: int = 0
			for item: Dictionary in construction_check.call("get_furniture_list"):
				if str(item.get("furniture_id", "")) == "bistro_chair" or str(item.get("furniture_id", "")).contains("chair"):
					counted += 1
			if counted > total_chairs:
				total_chairs = counted
		if occupied.size() + blocked_count >= total_chairs:
			return {}
	var construction: Node = system.root.get_system("construction")
	if construction != null:
		var seat: Dictionary = construction.get_free_seat()
		if seat.is_empty():
			return {}
		var id: String = seat.get("uid", seat.get("id", seat.get("chair_id", "")))
		var cell: Variant = seat.get("cell", seat.get("access_cell"))
		if cell is String:
			cell = GameConstants.key_to_cell(cell)
		if cell is Vector2i and cell != Vector2i.MAX and id not in occupied:
			return {"id": id, "cell": GameConstants.cell_to_key(cell), "table_id": seat.get("table_id", "")}
	for id: String in grid.chair_footprints:
		if id in occupied:
			continue
		var cell: Vector2i = grid.get_access_cell(grid.chair_footprints[id], c.position)
		if cell != Vector2i.MAX:
			var table: String = ""
			for chair: Dictionary in GameConstants.DEFAULT_CHAIRS:
				if chair.id == id:
					table = chair.table_id
			return {"id": id, "cell": GameConstants.cell_to_key(cell), "table_id": table}
	return {}


static func is_complete(c: Dictionary) -> bool:
	for line: Dictionary in c.order.lines:
		if not line.served:
			return false
	return not c.order.lines.is_empty()


func _order(system: CustomerSystem, c: Dictionary) -> void:
	var profile: Dictionary = system.get_data_loader().get_customer_profile(c.profile_id)
	var inventory: Node = system.root.get_system("inventory")
	var economy: Node = system.root.get_system("economy")
	if inventory == null or economy == null:
		system.depart(c, "angry")
		return
	var preferred: Array = profile.preferred_product_ids.duplicate()
	var traffic: Dictionary = system.balance.traffic
	var count: int = 1 + system.rng.rand_weighted(PackedFloat32Array(traffic.basket_size_weights))
	var budget: float = system.rng.randf_range(profile.budget_min, profile.budget_max)
	var minor: bool = AgeCheckLogic.is_minor(c.age)
	var attempt: bool = minor and system.rng.randf() < profile.minor_regulated_attempt_chance
	var regulated: String = ""
	var candidates: Array[String] = []
	while not preferred.is_empty():
		var id: String = preferred.pop_at(system.rng.randi_range(0, preferred.size() - 1))
		if minor and system.get_data_loader().get_product(id).requires_age_check:
			if attempt:
				candidates.push_front(id)
		else:
			candidates.append(id)
	for id: String in candidates:
		var product: Dictionary = system.get_data_loader().get_product(id)
		var price: float = economy.get_price(id)
		if price > budget and not (attempt and product.requires_age_check):
			continue
		if system.rng.randf() > economy.get_price_buy_chance(id):
			if price > product.max_fair_price:
				economy.change_reputation(-system.balance.pricing.above_max_fair_reputation_penalty, "price")
			continue
		var reservation: String = c.customer_id + "_" + id
		if not inventory.reserve(id, 1, reservation).ok:
			continue
		var served: bool = product.station_type in system.balance.service.self_service_stations
		if served:
			inventory.consume_reservation(reservation)
			reservation = ""
		if product.requires_age_check:
			regulated = id
		c.order.lines.append({"product_id": id, "quantity": 1, "served": served, "reservation": reservation, "price": price})
		budget -= price
		if c.order.lines.size() >= count:
			break
	if c.order.lines.is_empty():
		system.depart(c, "angry")
		return
	c.age_check_required = not regulated.is_empty()
	c.order.is_takeaway = (minor and c.age_check_required) or system.rng.randf() < 0.35
	var events: Array = [["customer_ordered", c.customer_id, c.order.duplicate(true)]]
	if c.age_check_required:
		events.append(["age_check_requested", c.customer_id, regulated])
	system.transition(c, "ordering", events)


static func bill(system: CustomerSystem, c: Dictionary) -> Dictionary:
	var total: float = 0.0
	var cost: float = 0.0
	var score: float = 0.0
	for line: Dictionary in c.order.lines:
		var product: Dictionary = system.get_data_loader().get_product(line.product_id)
		total += line.price * line.quantity
		cost += product.wholesale_price * line.quantity
		var margin: float = product.max_fair_price - product.default_retail_price
		score += clampf(75.0 - 75.0 * (line.price - product.default_retail_price) / margin, 0.0, 100.0)
	var weights: Dictionary = system.balance.satisfaction_weights
	var maintenance: Node = system.root.get_system("maintenance")
	var cleanliness: float = maintenance.get_cleanliness() if maintenance != null else system.balance.initial_cleanliness
	var satisfaction: float = weights.wait * 100.0 * clampf(1.0 - c.wait / (1.3 * c.patience), 0.0, 1.0)
	satisfaction += weights.price * score / c.order.lines.size() + weights.cleanliness * cleanliness
	var ambiance: Dictionary = system.balance.ambiance
	var appeal: float = system.modifier("appeal_bonus", 0.0)
	var construction: Node = system.root.get_system("construction") if system.root != null else null
	if construction != null and construction.has_method("get_appeal"):
		appeal += float(construction.call("get_appeal"))
	satisfaction += weights.order_accuracy * 100.0 + weights.ambiance * minf(100.0, ambiance.base_score + ambiance.appeal_to_score * minf(appeal, ambiance.appeal_cap))
	satisfaction = clampf(satisfaction + c.adjustment, 0, 100)
	var tip: float = 0.0
	var profile: Dictionary = system.get_data_loader().get_customer_profile(c.profile_id)
	if satisfaction >= system.balance.tips.min_satisfaction:
		tip = total * system.balance.tips.base_tip_rate * profile.tip_multiplier * satisfaction / 100.0 * system.modifier("tip_bonus_mult")
	return {"total": GameConstants.round_money(total), "tip": GameConstants.round_money(tip),
		"cost": GameConstants.round_money(cost), "satisfaction": satisfaction,
		"change_due": GameConstants.round_money(ceilf(total / 5.0) * 5.0 - total),
		"duration_sec": system.balance.service.checkout_base_time_sec / system.modifier("checkout_speed_mult")}
