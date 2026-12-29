class_name WorldSessionBinder
extends Node
## Synchronise les événements de simulation avec la scène 3D BarWorld :
## stations interactives, avatars distants, PNJ, cartons, taches et mobilier.

const STATION_SCRIPTS: Dictionary = {
	GameConstants.STATION_COFFEE_MACHINE: preload("res://scripts/world/coffee_machine.gd"),
	GameConstants.STATION_TAP_DISPENSER: preload("res://scripts/world/tap_dispenser.gd"),
	GameConstants.STATION_REGISTER: preload("res://scripts/world/cash_register.gd"),
	GameConstants.STATION_SHELF: preload("res://scripts/world/shelf_rack.gd"),
	GameConstants.STATION_NEWSPAPER_STAND: preload("res://scripts/world/newspaper_stand.gd"),
	GameConstants.STATION_TOBACCO_COUNTER: preload("res://scripts/world/tobacco_counter.gd"),
	GameConstants.STATION_TELEVISION: preload("res://scripts/world/race_tv.gd"),
	"delivery_zone": preload("res://scripts/world/delivery_zone.gd"),
}

const CUSTOMER_SCENE_PATH: String = "res://scenes/npc/CustomerNPC.tscn"
const EMPLOYEE_SCENE_PATH: String = "res://scenes/npc/EmployeeNPC.tscn"

var _world: BarWorld = null
var _sim_root: SimulationRoot = null
var _remote_avatars: Dictionary[int, RemotePlayerAvatar] = {}
var _crates: Dictionary[String, DeliveryCrate] = {}
var _spots: Dictionary[String, CleaningSpot] = {}
var _furniture_nodes: Dictionary[String, Node3D] = {}
var _customer_scene: PackedScene = null
var _employee_scene: PackedScene = null
var _bound: bool = false


func bind(world: BarWorld, sim_root: SimulationRoot) -> void:
	_world = world
	_sim_root = sim_root
	if ResourceLoader.exists(CUSTOMER_SCENE_PATH):
		_customer_scene = load(CUSTOMER_SCENE_PATH) as PackedScene
	if ResourceLoader.exists(EMPLOYEE_SCENE_PATH):
		_employee_scene = load(EMPLOYEE_SCENE_PATH) as PackedScene
	_bind_all_stations()
	_ensure_delivery_zone_station()
	_index_existing_furniture()
	if not _bound:
		_connect_signals()
		_bound = true
	sync_from_simulation()


func _exit_tree() -> void:
	_disconnect_signals()


func _connect_signals() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.peer_joined.connect(_on_peer_joined)
	bus.peer_reconnected.connect(_on_peer_joined)
	bus.peer_left.connect(_on_peer_left)
	bus.customer_spawned.connect(_on_customer_spawned)
	bus.customer_state_changed.connect(_on_customer_state_changed)
	bus.customer_left.connect(_on_customer_left)
	bus.employee_hired.connect(_on_employee_hired)
	bus.employee_fired.connect(_on_employee_fired)
	bus.employee_state_changed.connect(_on_employee_state_changed)
	bus.crate_spawned.connect(_on_crate_spawned)
	bus.crate_received.connect(_on_crate_received)
	bus.spot_dirtied.connect(_on_spot_dirtied)
	bus.spot_cleaned.connect(_on_spot_cleaned)
	bus.furniture_placed.connect(_on_furniture_placed)
	bus.furniture_moved.connect(_on_furniture_moved)
	bus.furniture_removed.connect(_on_furniture_removed)
	bus.snapshot_applied.connect(_on_snapshot_applied)
	bus.load_completed.connect(_on_load_completed)


func _disconnect_signals() -> void:
	if not _bound:
		return
	_bound = false
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	var pairs: Array = [
		["peer_joined", _on_peer_joined],
		["peer_reconnected", _on_peer_joined],
		["peer_left", _on_peer_left],
		["customer_spawned", _on_customer_spawned],
		["customer_state_changed", _on_customer_state_changed],
		["customer_left", _on_customer_left],
		["employee_hired", _on_employee_hired],
		["employee_fired", _on_employee_fired],
		["employee_state_changed", _on_employee_state_changed],
		["crate_spawned", _on_crate_spawned],
		["crate_received", _on_crate_received],
		["spot_dirtied", _on_spot_dirtied],
		["spot_cleaned", _on_spot_cleaned],
		["furniture_placed", _on_furniture_placed],
		["furniture_moved", _on_furniture_moved],
		["furniture_removed", _on_furniture_removed],
		["snapshot_applied", _on_snapshot_applied],
		["load_completed", _on_load_completed],
	]
	for pair: Array in pairs:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


# --- Stations -----------------------------------------------------------------

func _bind_all_stations() -> void:
	if _world == null:
		return
	var stations_container: Node3D = _world.get_station_container()
	for child: Node in stations_container.get_children():
		_bind_station_node(child)


func _bind_station_node(body: Node) -> void:
	if not body is StaticBody3D:
		return
	var static_body: StaticBody3D = body as StaticBody3D
	if not static_body.has_meta("station_id") or not static_body.has_meta("station_type"):
		return
	static_body.collision_layer = 5 # couche 1 (décor) | couche 3 (interactif)
	if static_body.has_method("get_interactions") or static_body.has_node("StationActions"):
		return
	var st_id: String = str(static_body.get_meta("station_id"))
	var st_type: String = str(static_body.get_meta("station_type"))
	var script_cls: GDScript = STATION_SCRIPTS.get(st_type, null) as GDScript
	var station: StationNode = script_cls.new() as StationNode if script_cls != null else StationNode.new(st_type)
	station.name = "StationActions"
	station.station_id = st_id
	station.station_type = st_type
	station.collision_layer = 4
	station.collision_mask = 0
	static_body.add_child(station)


func _ensure_delivery_zone_station() -> void:
	if _world == null:
		return
	var stations_container: Node3D = _world.get_station_container()
	if stations_container.has_node("delivery_zone_1"):
		return
	var zone := StaticBody3D.new()
	zone.name = "delivery_zone_1"
	zone.position = GameConstants.DELIVERY_DROP_POINT
	zone.collision_layer = 4
	zone.collision_mask = 0
	zone.set_meta("station_id", "delivery_zone_1")
	zone.set_meta("station_type", "delivery_zone")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.4, 0.25, 1.4)
	col.shape = shape
	col.position.y = 0.125
	zone.add_child(col)
	stations_container.add_child(zone)
	_bind_station_node(zone)


func _index_existing_furniture() -> void:
	_furniture_nodes.clear()
	if _world == null:
		return
	for container: Node in [_world.get_station_container(), _world.get_furniture_container()]:
		for child: Node in container.get_children():
			if child is Node3D and child.name != "Counter" and child.name != "delivery_zone_1":
				_furniture_nodes[str(child.name)] = child as Node3D


# --- Sync from simulation (Load / LateJoinSnapshot) ---------------------------

func sync_from_simulation() -> void:
	if _world == null or _sim_root == null or not _sim_root.is_started():
		return
	_sync_furniture()
	_sync_visuals()
	_sync_npcs()
	_sync_crates_and_spots()
	_sync_remote_peers()


func _sync_furniture() -> void:
	var construction: ConstructionSystem = _sim_root.get_system("construction") as ConstructionSystem
	if construction == null:
		return
	var active_uids: Dictionary = {}
	for entry: Dictionary in construction.get_furniture_list():
		var uid: String = str(entry.uid)
		active_uids[uid] = true
		if _furniture_nodes.has(uid) and is_instance_valid(_furniture_nodes[uid]):
			_apply_furniture_transform(_furniture_nodes[uid], entry.furniture_id, entry.cell, int(entry.rotation))
		else:
			_on_furniture_placed(entry)
	var builtin_ids: Dictionary = {}
	for st: Dictionary in GameConstants.DEFAULT_STATIONS:
		if st.furniture_id == "":
			builtin_ids[st.id] = true
	for uid: String in _furniture_nodes.keys():
		if not active_uids.has(uid) and not builtin_ids.has(uid):
			_on_furniture_removed(uid, 0.0)


func _sync_visuals() -> void:
	var tiers: VisualTierApplier = _world.get_node_or_null("VisualTierApplier") as VisualTierApplier
	if tiers == null:
		return
	var construction: ConstructionSystem = _sim_root.get_system("construction") as ConstructionSystem
	if construction != null:
		var surfaces: Dictionary = construction.get_surfaces()
		for surf_key: Variant in surfaces:
			tiers.apply_surface(str(surf_key), str(surfaces[surf_key]))
		for room_id: String in ["terrace", "backroom"]:
			if construction.is_room_unlocked(room_id):
				tiers.unlock_room(room_id)
	var upgrades: UpgradeSystem = _sim_root.get_system("upgrades") as UpgradeSystem
	if upgrades != null:
		var mods: Dictionary = upgrades.get_all_modifiers()
		for key: Variant in mods:
			var k: String = str(key)
			if k.begins_with("visual_tier_"):
				tiers.apply_tier(k, int(mods[key]))


func _sync_npcs() -> void:
	var npcs_node: Node = _world.get_node_or_null("NPCs")
	if npcs_node == null:
		return
	var valid_ids: Dictionary = {}
	var customers: CustomerSystem = _sim_root.get_system("customers") as CustomerSystem
	if customers != null:
		for c: Dictionary in customers.get_customers():
			valid_ids[str(c.customer_id)] = true
			_spawn_or_update_npc(c, true)
	var employees: EmployeeSystem = _sim_root.get_system("employees") as EmployeeSystem
	if employees != null:
		for e: Dictionary in employees.get_employees():
			valid_ids[str(e.employee_id)] = true
			_spawn_or_update_npc(e, false)
	for child: Node in npcs_node.get_children():
		if not valid_ids.has(str(child.name)):
			child.queue_free()


func _sync_crates_and_spots() -> void:
	for id: String in _crates.keys():
		_on_crate_received(id, 0)
	for id: String in _spots.keys():
		_on_spot_cleaned(id, 0)
	var inv: InventorySystem = _sim_root.get_system("inventory") as InventorySystem
	if inv != null:
		for crate: Dictionary in inv.get_crates():
			_on_crate_spawned(crate)
	var maint: MaintenanceSystem = _sim_root.get_system("maintenance") as MaintenanceSystem
	if maint != null:
		for spot: Dictionary in maint.get_dirt_spots():
			_on_spot_dirtied(spot)


func _sync_remote_peers() -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net == null:
		return
	for p: Dictionary in net.call("get_players"):
		_on_peer_joined(int(p.peer_id), str(p.name))


func _on_snapshot_applied(_revision: int) -> void:
	sync_from_simulation()


func _on_load_completed(_slot: String, _day: int) -> void:
	sync_from_simulation()


# --- Remote Players -----------------------------------------------------------

func _on_peer_joined(peer_id: int, player_name: String) -> void:
	if _world == null:
		return
	var net: Node = get_node_or_null("/root/NetworkManager")
	var local_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if peer_id == local_id or peer_id <= 0:
		return
	# Ne pas dupliquer si PlayerController gère déjà un avatar pour ce pair.
	var players_container: Node = _world.get_node_or_null("Players")
	if players_container == null:
		return
	for existing: Node in players_container.find_children("*", "RemotePlayerAvatar", true, false):
		if existing is RemotePlayerAvatar and (existing as RemotePlayerAvatar).peer_id == peer_id:
			return
	if _remote_avatars.has(peer_id) and is_instance_valid(_remote_avatars[peer_id]):
		_remote_avatars[peer_id].setup(peer_id, player_name)
		return
	var avatar := RemotePlayerAvatar.new()
	avatar.name = "RemotePlayer_%d" % peer_id
	players_container.add_child(avatar)
	var held: Dictionary = {}
	var psys: PlayerSystem = _sim_root.get_system("players") as PlayerSystem if _sim_root != null else null
	if psys != null:
		held = psys.get_held_item(peer_id)
		var pos: Vector3 = psys.get_position(peer_id)
		if pos != Vector3.ZERO:
			avatar.global_position = pos
	avatar.setup(peer_id, player_name, held)
	_remote_avatars[peer_id] = avatar


func _on_peer_left(peer_id: int, _reason: String) -> void:
	if _remote_avatars.has(peer_id):
		if is_instance_valid(_remote_avatars[peer_id]):
			_remote_avatars[peer_id].queue_free()
		_remote_avatars.erase(peer_id)


# --- Customers & Employees ----------------------------------------------------

func _spawn_or_update_npc(actor: Dictionary, is_customer: bool) -> void:
	if _world == null or DisplayServer.get_name() == "headless":
		return
	var container: Node = _world.get_node_or_null("NPCs")
	if container == null:
		return
	var id: String = str(actor.get("customer_id" if is_customer else "employee_id", ""))
	if id.is_empty():
		return
	var body: NpcBody = container.get_node_or_null(id) as NpcBody
	if body == null:
		var packed: PackedScene = _customer_scene if is_customer else _employee_scene
		if packed == null:
			return
		body = packed.instantiate() as NpcBody
		if body == null:
			return
		body.name = id
		container.add_child(body)
	body.configure(actor)


func _remove_npc_body(id: String) -> void:
	if _world == null:
		return
	var container: Node = _world.get_node_or_null("NPCs")
	if container == null:
		return
	var body: Node = container.get_node_or_null(id)
	if body != null:
		container.remove_child(body)
		body.queue_free()


func _on_customer_spawned(customer: Dictionary) -> void:
	_spawn_or_update_npc(customer, true)


func _on_customer_state_changed(customer_id: String, _prev: String, new_state: String) -> void:
	if new_state == GameConstants.CUSTOMER_GONE:
		_remove_npc_body(customer_id)
		return
	var customers: CustomerSystem = _sim_root.get_system("customers") as CustomerSystem if _sim_root != null else null
	if customers != null:
		var c: Dictionary = customers.get_customer(customer_id)
		if not c.is_empty():
			_spawn_or_update_npc(c, true)


func _on_customer_left(customer_id: String, _reason: String, _satisfaction: float) -> void:
	var customers: CustomerSystem = _sim_root.get_system("customers") as CustomerSystem if _sim_root != null else null
	if customers == null or customers.get_customer(customer_id).is_empty():
		_remove_npc_body(customer_id)


func _on_employee_hired(employee: Dictionary) -> void:
	_spawn_or_update_npc(employee, false)


func _on_employee_fired(employee_id: String, _reason: String) -> void:
	_remove_npc_body(employee_id)


func _on_employee_state_changed(employee_id: String, _prev: String, _new_state: String) -> void:
	var staff: EmployeeSystem = _sim_root.get_system("employees") as EmployeeSystem if _sim_root != null else null
	if staff == null:
		return
	for emp: Dictionary in staff.get_employees():
		if str(emp.employee_id) == employee_id:
			_spawn_or_update_npc(emp, false)
			return


# --- Crates & Cleaning Spots --------------------------------------------------

func _on_crate_spawned(crate: Dictionary) -> void:
	if _world == null:
		return
	var id: String = str(crate.get("crate_id", ""))
	if id.is_empty() or _crates.has(id):
		return
	var container: Node = _world.get_node_or_null("Crates")
	if container == null:
		return
	var body := DeliveryCrate.new()
	body.name = id
	body.crate_id = id
	body.station_id = id
	var pos: Vector3 = crate.get("position", GameConstants.DELIVERY_DROP_POINT)
	body.position = pos + Vector3(0.0, 0.12, 0.0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.36, 0.24, 0.30)
	col.shape = shape
	body.add_child(col)
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.34, 0.22, 0.28)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#b5854b")
	box.material = mat
	mesh_inst.mesh = box
	body.add_child(mesh_inst)
	container.add_child(body)
	_crates[id] = body


func _on_crate_received(crate_id: String, _peer_id: int) -> void:
	if _crates.has(crate_id):
		if is_instance_valid(_crates[crate_id]):
			_crates[crate_id].queue_free()
		_crates.erase(crate_id)


func _on_spot_dirtied(spot: Dictionary) -> void:
	if _world == null:
		return
	var id: String = str(spot.get("spot_id", ""))
	if id.is_empty() or _spots.has(id):
		return
	var container: Node = _world.get_node_or_null("DirtSpots")
	if container == null:
		return
	var body := CleaningSpot.new()
	body.name = id
	body.spot_id = id
	body.station_id = id
	body.kind = str(spot.get("kind", "floor"))
	var pos: Vector3 = spot.get("position", Vector3.ZERO)
	body.position = pos + Vector3(0.0, 0.015, 0.0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.50, 0.05, 0.42)
	col.shape = shape
	body.add_child(col)
	var stain := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22
	cyl.bottom_radius = 0.24
	cyl.height = 0.01
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#6a3f28")
	cyl.material = mat
	stain.mesh = cyl
	body.add_child(stain)
	container.add_child(body)
	_spots[id] = body


func _on_spot_cleaned(spot_id: String, _peer_id: int) -> void:
	if _spots.has(spot_id):
		if is_instance_valid(_spots[spot_id]):
			_spots[spot_id].queue_free()
		_spots.erase(spot_id)


# --- Dynamic Furniture --------------------------------------------------------

func _on_furniture_placed(furniture: Dictionary) -> void:
	if _world == null:
		return
	var uid: String = str(furniture.get("uid", ""))
	var furn_id: String = str(furniture.get("furniture_id", ""))
	if uid.is_empty() or furn_id.is_empty():
		return
	if _furniture_nodes.has(uid) and is_instance_valid(_furniture_nodes[uid]):
		_apply_furniture_transform(_furniture_nodes[uid], furn_id, furniture.cell, int(furniture.rotation))
		return
	var def: Dictionary = DataLoader.get_furniture(furn_id)
	if def.is_empty():
		return
	var is_station: bool = str(furniture.get("station_id", "")) != ""
	var body := StaticBody3D.new()
	body.name = uid
	body.collision_layer = 5 if is_station else 1
	body.collision_mask = 0
	if is_station:
		body.set_meta("station_id", str(furniture.station_id))
		body.set_meta("station_type", str(furniture.get("station_type", "")))
	_apply_furniture_transform(body, furn_id, furniture.cell, int(furniture.rotation))

	var model_path: String = str(def.get("model_path", ""))
	var loaded_mesh: bool = false
	if not model_path.is_empty() and ResourceLoader.exists(model_path):
		var scene: PackedScene = load(model_path) as PackedScene
		if scene != null:
			var model: Node3D = scene.instantiate() as Node3D
			if model != null:
				body.add_child(model)
				_apply_furniture_tint(model, str(def.get("tint", "#FFFFFF")))
				loaded_mesh = true
	if not loaded_mesh:
		var box := BoxMesh.new()
		box.size = Vector3(int(def.grid_w) * GameConstants.CELL_SIZE, 0.85, int(def.grid_h) * GameConstants.CELL_SIZE)
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.position.y = box.size.y * 0.5
		body.add_child(mi)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(int(def.grid_w) * GameConstants.CELL_SIZE * 0.9, 0.95, int(def.grid_h) * GameConstants.CELL_SIZE * 0.9)
	col.shape = shape
	col.position.y = shape.size.y * 0.5
	body.add_child(col)

	var container: Node3D = _world.get_station_container() if is_station else _world.get_furniture_container()
	container.add_child(body)
	if is_station:
		_bind_station_node(body)
	_furniture_nodes[uid] = body


func _on_furniture_moved(uid: String, cell: Vector2i, rotation: int) -> void:
	if not _furniture_nodes.has(uid) or not is_instance_valid(_furniture_nodes[uid]):
		return
	var furn_id: String = ""
	var construction: ConstructionSystem = _sim_root.get_system("construction") as ConstructionSystem if _sim_root != null else null
	if construction != null:
		furn_id = str(construction.get_furniture_by_uid(uid).get("furniture_id", ""))
	_apply_furniture_transform(_furniture_nodes[uid], furn_id, cell, rotation)


func _on_furniture_removed(uid: String, _refund: float) -> void:
	if _furniture_nodes.has(uid):
		if is_instance_valid(_furniture_nodes[uid]):
			_furniture_nodes[uid].queue_free()
		_furniture_nodes.erase(uid)


func _apply_furniture_transform(node: Node3D, furn_id: String, cell_val: Variant, rotation: int) -> void:
	var cell: Vector2i = cell_val if cell_val is Vector2i else GameConstants.key_to_cell(str(cell_val))
	if cell == Vector2i.MAX:
		return
	var def: Dictionary = DataLoader.get_furniture(furn_id) if not furn_id.is_empty() else {}
	var size := Vector2i(int(def.get("grid_w", 1)), int(def.get("grid_h", 1)))
	var footprint: Rect2i = GameConstants.get_footprint(cell, size, rotation)
	var center: Vector3 = GameConstants.get_footprint_center(footprint)
	if furn_id == "wall_tv":
		center.y = 2.0
	node.position = center
	node.rotation.y = rotation * PI / 2.0


func _apply_furniture_tint(model: Node3D, tint_hex: String) -> void:
	if tint_hex.is_empty() or tint_hex.to_upper() == "#FFFFFF":
		return
	var tint := Color(tint_hex)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for idx: int in mi.mesh.get_surface_count():
			var base: StandardMaterial3D = mi.mesh.surface_get_material(idx) as StandardMaterial3D
			if base != null:
				var mat: StandardMaterial3D = base.duplicate() as StandardMaterial3D
				mat.albedo_color = mat.albedo_color * tint
				mi.set_surface_override_material(idx, mat)
