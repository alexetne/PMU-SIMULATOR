class_name EmployeeBrain
extends RefCounted
## Autonomous employee task selection and execution via shared peer_id = 0 APIs.

const TIDY_DURATION_SEC: float = 8.0

var mover := NpcMover.new()


func tick(system: EmployeeSystem, employee: Dictionary, grid: FloorNavigationGrid, delta: float) -> void:
	var efficiency: float = float(system.rules.efficiency[employee.role])
	employee.elapsed += delta
	if employee.state == "idle":
		if employee.elapsed < 0.5:
			return
		employee.elapsed = 0.0
		var task: Dictionary = _select(system, employee.role)
		if not task.is_empty():
			employee.task = task
			system.transition(employee, "walking", [["employee_task_started", employee.employee_id, task.duplicate()]])
		return
	var task: Dictionary = employee.task
	if employee.state == "walking":
		var target: Vector3 = _target(grid, task)
		if not target.is_finite() or employee.elapsed > 30.0:
			_finish(system, employee, false)
		elif mover.walk(employee, target, grid, delta, 2.5 * efficiency):
			system.transition(employee, "working")
		return
	if employee.elapsed < float(task.get("duration", 0.6)) / efficiency:
		return
	if task.type == "restock" and not task.collected:
		task.collected = true
		system.transition(employee, "walking")
		return
	_finish(system, employee, _execute(system, task))


func _finish(system: EmployeeSystem, employee: Dictionary, success: bool) -> void:
	var events: Array = []
	if success:
		events.append(["employee_task_completed", employee.employee_id, employee.task.duplicate()])
	employee.task = {}
	system.transition(employee, "idle", events)


func _target(grid: FloorNavigationGrid, task: Dictionary) -> Vector3:
	if task.type == "restock" and not task.collected:
		var source_id: String = str(task.get("source_station_id", "reserve_shelf_1"))
		if grid.required_access_cells.has(source_id):
			return GameConstants.cell_to_world(grid.required_access_cells[source_id])
		return GameConstants.DELIVERY_DROP_POINT
	var id: String = str(task.get("station_id", task.target_id))
	if grid.required_access_cells.has(id):
		return GameConstants.cell_to_world(grid.required_access_cells[id])
	if task.has("cell"):
		var cell: Vector2i = GameConstants.key_to_cell(str(task.cell))
		if cell != Vector2i.MAX:
			return GameConstants.cell_to_world(cell)
	return Vector3.INF


func _find_station_id(system: EmployeeSystem, station_type: String, fallback_id: String) -> String:
	var construction: Node = system.root.get_system("construction") if system.root != null else null
	if construction != null and construction.has_method("get_station_ids"):
		var ids: Array = construction.call("get_station_ids", station_type)
		if not ids.is_empty():
			return str(ids[0])
	return fallback_id


func _select(system: EmployeeSystem, role: String) -> Dictionary:
	if system.root == null:
		return {}
	var maintenance: Node = system.root.get_system("maintenance")
	var inventory: Node = system.root.get_system("inventory")
	match role:
		GameConstants.ROLE_CLEANER:
			if maintenance != null:
				return _cleaner(system, maintenance)
		GameConstants.ROLE_BARISTA:
			var customers: Node = system.root.get_system("customers")
			if maintenance != null and customers != null and inventory != null:
				return _barista(system, customers, maintenance, inventory)
		GameConstants.ROLE_STOCKER:
			if inventory != null:
				return _stocker(system, inventory)
	return {}


func _cleaner(system: EmployeeSystem, maintenance: Node) -> Dictionary:
	for spot: Dictionary in maintenance.get_dirt_spots():
		return {
			"type": "clean",
			"target_id": spot.spot_id,
			"cell": GameConstants.cell_to_key(GameConstants.world_to_cell(spot.position)),
		}
	if maintenance.get_cleanliness() < 99.5:
		var cycle: Node = system.root.get_system("day_cycle")
		var sph: float = cycle.seconds_per_hour() if cycle != null else 64.2857
		var balance: Dictionary = system.get_data_loader().get_economy_balance()
		var gain_per_hour: float = float(balance.cleanliness.cleaner_gain_per_game_hour)
		var efficiency: float = float(system.rules.efficiency[GameConstants.ROLE_CLEANER])
		var work_sec: float = TIDY_DURATION_SEC / efficiency
		var gain: float = clampf(gain_per_hour * (work_sec / maxf(sph, 1.0)), 0.25, gain_per_hour)
		var sink_id: String = _find_station_id(system, GameConstants.STATION_SINK, "sink_1")
		return {
			"type": "tidy",
			"target_id": sink_id,
			"station_id": sink_id,
			"duration": TIDY_DURATION_SEC,
			"gain": gain,
		}
	return {}


func _barista(system: EmployeeSystem, customers: Node, maintenance: Node, inventory: Node) -> Dictionary:
	var stations: Dictionary = maintenance.get_stations_state()
	var claimed_reservations: Array[String] = []
	for station: Dictionary in stations.values():
		if station.job.has("reservation"):
			claimed_reservations.append(str(station.job.reservation))
	var register_id: String = _find_station_id(system, GameConstants.STATION_REGISTER, "register_1")
	var router: Node = system.get_node_or_null("/root/CommandRouter")
	var locks: LockTable = router.get_lock_table() if router != null and router.has_method("get_lock_table") else null
	for c: Dictionary in customers.get_customers():
		if c.age_check_required:
			continue
		if c.state == GameConstants.CUSTOMER_PAYING:
			if locks == null or locks.get_owner("customer:" + c.customer_id) == LockTable.NO_OWNER:
				return {
					"type": "checkout",
					"target_id": c.customer_id,
					"station_id": register_id,
					"duration": customers.balance.service.checkout_base_time_sec / customers.modifier("checkout_speed_mult"),
				}
		if c.state != GameConstants.CUSTOMER_WAITING_ORDER:
			continue
		for line: Dictionary in c.order.lines:
			if line.served:
				continue
			var product: Dictionary = system.get_data_loader().get_product(line.product_id)
			if product.is_empty() or product.station_type not in MaintenanceSystem.DRINK_STATIONS or product.requires_age_check:
				continue
			for item: Dictionary in inventory.get_items():
				if item.kind == "drink" and item.product_id == line.product_id:
					return {
						"type": "serve",
						"target_id": c.customer_id,
						"item_id": item.item_id,
						"station_id": str(item.get("station_id", register_id)),
						"cell": GameConstants.cell_to_key(GameConstants.world_to_cell(item.position)),
					}
			if line.reservation == "" or line.reservation in claimed_reservations:
				continue
			for id: String in stations:
				if stations[id].type == product.station_type and maintenance.is_station_usable(id):
					return {
						"type": "prepare",
						"target_id": id,
						"product_id": line.product_id,
						"customer_id": c.customer_id,
					}
	return {}


func _stocker(system: EmployeeSystem, inventory: Node) -> Dictionary:
	var construction: Node = system.root.get_system("construction")
	var reserve_id: String = _find_station_id(system, GameConstants.STATION_RESERVE_SHELF, "reserve_shelf_1")
	for product: Dictionary in system.get_data_loader().get_all_products():
		var stock: int = inventory.get_quantity(product.id, GameConstants.LOCATION_RESERVE)
		if stock <= 0:
			continue
		var capacity: int = inventory.get_shelf_capacity(product.id)
		var shelf: int = inventory.get_quantity(product.id, GameConstants.LOCATION_SHELF)
		if shelf >= capacity or shelf > maxi(inventory.get_reorder_threshold(product.id), floori(capacity * 0.5)):
			continue
		var station: String = product.station_type + "_1"
		if construction != null and construction.has_method("get_station_ids"):
			var ids: Array = construction.call("get_station_ids", product.station_type)
			if ids.is_empty():
				continue
			station = str(ids[0])
		return {
			"type": "restock",
			"target_id": station,
			"source_station_id": reserve_id,
			"product_id": product.id,
			"collected": false,
			"quantity": mini(stock, capacity - shelf),
		}
	for crate: Dictionary in inventory.get_crates():
		return {
			"type": "unpack_crate",
			"target_id": crate.crate_id,
			"cell": GameConstants.cell_to_key(GameConstants.world_to_cell(crate.position)),
		}
	return {}


func _execute(system: EmployeeSystem, task: Dictionary) -> bool:
	var root: SimulationRoot = system.root
	if root == null:
		return false
	var maintenance: Node = root.get_system("maintenance")
	var customers: Node = root.get_system("customers")
	var inventory: Node = root.get_system("inventory")
	match task.type:
		"clean":
			return maintenance != null and maintenance.clean_spot(task.target_id, 0).ok
		"tidy":
			return maintenance != null and maintenance.apply_cleaner_tidy(float(task.get("gain", 0.5))).ok
		"prepare":
			if maintenance == null or customers == null:
				return false
			var c: Dictionary = customers.get_customer(task.customer_id)
			if c.get("state") != GameConstants.CUSTOMER_WAITING_ORDER:
				return false
			for line: Dictionary in c.order.lines:
				if line.product_id == task.product_id and not line.served and line.reservation != "":
					return maintenance.start_preparation(task.target_id, task.product_id, 0).ok
		"serve":
			return customers != null and customers.serve(task.target_id, task.item_id, 0).ok
		"checkout":
			return customers != null and customers.checkout(task.target_id, 0).ok
		"restock":
			if inventory == null:
				return false
			var reserve_qty: int = inventory.get_quantity(task.product_id, GameConstants.LOCATION_RESERVE)
			var shelf_space: int = inventory.get_shelf_capacity(task.product_id) - inventory.get_quantity(task.product_id, GameConstants.LOCATION_SHELF)
			var qty: int = mini(int(task.quantity), mini(reserve_qty, shelf_space))
			if qty <= 0:
				return false
			return inventory.move_to_shelf(task.target_id, task.product_id, qty).ok
		"unpack_crate":
			return inventory != null and inventory.unpack_crate(task.target_id, 0).ok
	return false
