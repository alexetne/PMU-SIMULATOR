class_name EmployeeBrain
extends RefCounted

var mover := NpcMover.new()


func tick(system: EmployeeSystem, employee: Dictionary, grid: FloorNavigationGrid, delta: float) -> void:
	var efficiency: float = system.rules.efficiency[employee.role]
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
	if employee.elapsed < task.get("duration", 0.6) / efficiency:
		return
	if task.type == "restock" and not task.collected:
		task.collected = true
		system.transition(employee, "walking")
		return
	_finish(system, employee, _execute(system.root, task))


func _finish(system: EmployeeSystem, employee: Dictionary, success: bool) -> void:
	var events: Array = []
	if success:
		events.append(["employee_task_completed", employee.employee_id, employee.task.duplicate()])
	employee.task = {}
	system.transition(employee, "idle", events)


func _target(grid: FloorNavigationGrid, task: Dictionary) -> Vector3:
	if task.has("cell"):
		return GameConstants.cell_to_world(GameConstants.key_to_cell(task.cell))
	var id: String = task.get("station_id", task.target_id)
	if task.type == "restock" and not task.collected:
		id = "reserve_shelf_1"
	if not grid.required_access_cells.has(id):
		return Vector3.INF
	return GameConstants.cell_to_world(grid.required_access_cells[id])


func _select(system: EmployeeSystem, role: String) -> Dictionary:
	var maintenance: Node = system.root.get_system("maintenance")
	var inventory: Node = system.root.get_system("inventory")
	match role:
		"cleaner":
			if maintenance != null:
				for spot: Dictionary in maintenance.get_dirt_spots():
					return {"type": "clean", "target_id": spot.spot_id,
						"cell": GameConstants.cell_to_key(GameConstants.world_to_cell(spot.position))}
				var stations: Dictionary = maintenance.get_stations_state()
				for id: String in stations:
					if stations[id].broken and stations[id].job.is_empty():
						return {"type": "repair", "target_id": id}
		"barista":
			var customers: Node = system.root.get_system("customers")
			if maintenance != null and customers != null and inventory != null:
				return _barista(system, customers, maintenance, inventory)
		"stocker":
			if inventory != null:
				return _restock(system, inventory)
	return {}


func _barista(system: EmployeeSystem, customers: Node, maintenance: Node, inventory: Node) -> Dictionary:
	var stations: Dictionary = maintenance.get_stations_state()
	for c: Dictionary in customers.get_customers():
		if c.age_check_required:
			continue
		if c.state == "paying":
			var locks: LockTable = system.get_node("/root/CommandRouter").get_lock_table()
			if locks.get_owner("customer:" + c.customer_id) == 0:
				return {"type": "checkout", "target_id": c.customer_id, "station_id": "register_1",
					"duration": customers.balance.service.checkout_base_time_sec / customers.modifier("checkout_speed_mult")}
		if c.state != "waiting_order":
			continue
		for line: Dictionary in c.order.lines:
			if line.served:
				continue
			var product: Dictionary = system.get_data_loader().get_product(line.product_id)
			if product.station_type not in MaintenanceSystem.DRINK_STATIONS or product.requires_age_check:
				continue
			for item: Dictionary in inventory.get_items():
				if item.kind == "drink" and item.product_id == line.product_id:
					return {"type": "serve", "target_id": c.customer_id, "item_id": item.item_id,
						"station_id": item.get("station_id", "register_1")}
			if line.reservation == "":
				continue
			for id: String in stations:
				if stations[id].type == product.station_type and maintenance.is_station_usable(id):
					return {"type": "prepare", "target_id": id, "product_id": line.product_id, "customer_id": c.customer_id}
	return {}


func _restock(system: EmployeeSystem, inventory: Node) -> Dictionary:
	var construction: Node = system.root.get_system("construction")
	for product: Dictionary in system.get_data_loader().get_all_products():
		if product.station_type not in ["shelf", "newspaper_stand"]:
			continue
		var stock: int = inventory.get_quantity(product.id, "reserve")
		if stock <= 0:
			continue
		var capacity: int = inventory.get_shelf_capacity(product.id)
		var shelf: int = inventory.get_quantity(product.id, "shelf")
		if shelf >= capacity or shelf > maxi(inventory.get_reorder_threshold(product.id), floori(capacity * 0.5)):
			continue
		var station: String = product.station_type + "_1"
		if construction != null:
			var ids: Array = construction.get_station_ids(product.station_type)
			if ids.is_empty():
				continue
			station = ids[0]
		return {"type": "restock", "target_id": station, "product_id": product.id, "collected": false,
			"quantity": mini(stock, capacity - shelf)}
	return {}


func _execute(root: SimulationRoot, task: Dictionary) -> bool:
	var maintenance: Node = root.get_system("maintenance")
	var customers: Node = root.get_system("customers")
	match task.type:
		"clean":
			return maintenance != null and maintenance.clean_spot(task.target_id, 0).ok
		"repair":
			return maintenance != null and maintenance.repair_station(task.target_id, 0).ok
		"prepare":
			if maintenance == null or customers == null:
				return false
			var c: Dictionary = customers.get_customer(task.customer_id)
			if c.get("state") != "waiting_order":
				return false
			for line: Dictionary in c.order.lines:
				if line.product_id == task.product_id and not line.served and line.reservation != "":
					return maintenance.start_preparation(task.target_id, task.product_id, 0).ok
		"serve":
			return customers != null and customers.serve(task.target_id, task.item_id, 0).ok
		"checkout":
			return customers != null and customers.checkout(task.target_id, 0).ok
		"restock":
			var inventory: Node = root.get_system("inventory")
			return inventory != null and inventory.move_to_shelf(task.target_id, task.product_id, task.quantity).ok
	return false
