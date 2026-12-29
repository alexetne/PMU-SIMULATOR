class_name InteractionController
extends RayCast3D
## E/F activent les deux premiers choix. La molette fait défiler les autres.

const STATIONS: Dictionary = {
	GameConstants.STATION_COFFEE_MACHINE: preload("res://scripts/world/coffee_machine.gd"),
	GameConstants.STATION_TAP_DISPENSER: preload("res://scripts/world/tap_dispenser.gd"),
	GameConstants.STATION_REGISTER: preload("res://scripts/world/cash_register.gd"),
	GameConstants.STATION_SHELF: preload("res://scripts/world/shelf_rack.gd"),
	GameConstants.STATION_NEWSPAPER_STAND: preload("res://scripts/world/newspaper_stand.gd"),
	GameConstants.STATION_TOBACCO_COUNTER: preload("res://scripts/world/tobacco_counter.gd"),
	GameConstants.STATION_TELEVISION: preload("res://scripts/world/race_tv.gd"),
	"delivery_zone": preload("res://scripts/world/delivery_zone.gd"),
	"delivery_crate": preload("res://scripts/world/delivery_crate.gd"),
	"cleaning_spot": preload("res://scripts/world/cleaning_spot.gd"),
}

class LooseItem extends StaticBody3D:
	var item_id: String


var held_item: Dictionary = {}
var _props: Dictionary[String, Node3D] = {}
var _focus: Dictionary = {}
var _offset: int = 0
var _target: Node


func _ready() -> void:
	target_position = Vector3.FORWARD * (GameConstants.INTERACTION_RANGE + 0.5)
	collision_mask = 4 | 8
	collide_with_areas = true
	EventBus.crate_spawned.connect(_show_crate)
	EventBus.crate_received.connect(_remove_prop)
	EventBus.world_item_spawned.connect(_show_item)
	EventBus.world_item_removed.connect(_remove_prop)
	EventBus.spot_dirtied.connect(_show_spot)
	EventBus.spot_cleaned.connect(_remove_prop)
	EventBus.snapshot_applied.connect(_restore_props)
	_bind_stations.call_deferred()
	_restore_props.call_deferred(0)


# Les corps générés par BarWorld conservent leurs formes et leur couche décor.
func _bind_stations() -> void:
	var world: Node = get_parent()
	while world != null and not world.has_method("get_station_container"):
		world = world.get_parent()
	if world == null:
		return
	var container: Node = world.call("get_station_container")
	for body: Node in container.get_children():
		_bind_station(body)
	container.child_entered_tree.connect(_bind_station, CONNECT_DEFERRED)


func _bind_station(body: Node) -> void:
	if not body is StaticBody3D or body.has_method("get_interactions") or body.has_node("StationActions"):
		return
	if not body.has_meta("station_id") or not body.has_meta("station_type"):
		return
	var type: String = body.get_meta("station_type")
	var station: StationNode = STATIONS.get(type, StationNode).new()
	station.station_id = body.get_meta("station_id")
	station.station_type = type
	station.name = "StationActions"
	body.add_child(station)


func _restore_props(_revision: int) -> void:
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router == null or not router.has_method("get_simulation"):
		return
	var simulation: SimulationRoot = router.call("get_simulation")
	if simulation == null:
		return
	for id: String in _props.keys():
		_remove_prop(id)
	var inventory: SimSystem = simulation.get_system("inventory")
	if inventory != null and inventory.has_method("get_crates"):
		for crate: Dictionary in inventory.call("get_crates"):
			_show_crate(crate)
	if inventory != null and inventory.has_method("get_items"):
		for item: Dictionary in inventory.call("get_items"):
			_show_item(item)
	var maintenance: SimSystem = simulation.get_system("maintenance")
	if maintenance != null and maintenance.has_method("get_spots"):
		for spot: Dictionary in maintenance.call("get_spots"):
			_show_spot(spot)


func _remove_prop(id: String, _peer: int = 0) -> void:
	if _props.has(id):
		_props[id].queue_free()
		_props.erase(id)


func _place_prop(body: StaticBody3D, id: String, pos: Vector3, size: Vector3) -> void:
	_remove_prop(id)
	_props[id] = body
	body.top_level = true
	body.position = pos + Vector3.UP * size.y * 0.5
	var collider: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	add_child(body)


func _show_crate(crate: Dictionary) -> void:
	var body: DeliveryCrate = DeliveryCrate.new()
	body.crate_id = crate.crate_id
	body.station_id = crate.crate_id
	_place_prop(body, crate.crate_id, crate.position, Vector3(0.33, 0.22, 0.28))
	var view: HeldItemView = HeldItemView.new()
	body.add_child(view)
	view.set_item({"kind": "crate"})


func _show_item(item: Dictionary) -> void:
	var body: LooseItem = LooseItem.new()
	body.item_id = item.item_id
	body.collision_layer = 8
	body.collision_mask = 0
	_place_prop(body, item.item_id, item.position, Vector3(0.19, 0.14, 0.19))
	var view: HeldItemView = HeldItemView.new()
	body.add_child(view)
	view.set_item(item)


func _show_spot(spot: Dictionary) -> void:
	var body: CleaningSpot = CleaningSpot.new()
	body.spot_id = spot.spot_id
	body.kind = spot.kind
	_place_prop(body, spot.spot_id, spot.position, Vector3(0.48, 0.025, 0.38))
	var stain: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.22
	mesh.bottom_radius = 0.22
	mesh.height = 0.008
	mesh.radial_segments = 9
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color("#79432c")
	mesh.material = material
	stain.mesh = mesh
	stain.scale.z = 0.73
	body.add_child(stain)


func set_active(active: bool) -> void:
	enabled = active
	set_physics_process(active)
	set_process_unhandled_input(active)
	if not active:
		_focus_on(null)


func _physics_process(_delta: float) -> void:
	var target: Node = get_collider() as Node
	if target != null and target.has_node("StationActions"):
		target = target.get_node("StationActions")
	while target != null and not (target.has_method("get_interactions") or "customer_id" in target or "item_id" in target):
		target = target.get_parent()
	_focus_on(target)


func _focus_on(target: Node) -> void:
	if target != _target:
		_target = target
		_offset = 0
	var focus: Dictionary = {}
	if target != null:
		var id: String = str(target.name)
		var type: String = "npc"
		var actions: Array[Dictionary] = []
		if target is StationNode:
			id = target.station_id
			type = target.station_type
			if target is DeliveryCrate and target.crate_id != "":
				id = target.crate_id
			elif target is CleaningSpot and target.spot_id != "":
				id = target.spot_id
		elif "customer_id" in target:
			id = target.customer_id
		elif "item_id" in target:
			id = target.item_id
			type = "item"
		if target.has_method("get_interactions"):
			actions.assign(target.call("get_interactions", held_item))
		elif type == "item" and held_item.is_empty():
			actions.append({"action": "pickup", "label_key": "ACTION_PICKUP",
				"cmd_type": CommandTypes.CMD_PICKUP_ITEM, "payload": {"item_id": id}})
		elif type == "npc":
			var payload: Dictionary = {"customer_id": id}
			if not held_item.is_empty():
				payload["item_id"] = held_item.item_id
			actions.append({"action": "serve", "label_key": "ACTION_SERVE",
				"cmd_type": CommandTypes.CMD_SERVE_CUSTOMER, "payload": payload})
		if actions.size() > 2:
			_offset = posmod(_offset, actions.size())
			for i: int in _offset:
				actions.append(actions.pop_front())
		else:
			_offset = 0
		focus = {"id": id, "type": type, "interactions": actions}
	if focus != _focus:
		_focus = focus
		EventBus.interaction_focus_changed.emit(focus)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event.is_action_pressed("drop_item") and not held_item.is_empty():
		var body: Node3D = get_parent().get_parent() as Node3D
		var point: Vector3 = body.global_position - body.global_basis.z * 0.85
		var payload: Dictionary = {"position": point, "item_id": held_item.item_id}
		if _focus.get("type") == GameConstants.STATION_TRASH_BIN:
			payload["target_id"] = _focus.id
		_submit(CommandTypes.CMD_DROP_ITEM, payload)
		return
	if _focus.is_empty() or not is_instance_valid(_target):
		return
	if event is InputEventMouseButton and event.pressed and _focus.interactions.size() > 2:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_offset += 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			_focus_on(_target)
			return
	var index: int = -1
	if event.is_action_pressed("interact"):
		index = 0
	elif event.is_action_pressed("secondary_interact"):
		index = 1
	if index < 0 or index >= _focus.interactions.size():
		return
	var option: Dictionary = _focus.interactions[index]
	if option.get("age_check", false):
		EventBus.toast_requested.emit("AGE_CHECK_REMINDER", {}, GameConstants.SEVERITY_WARNING)
	if option.cmd_type == "" and option.payload.has("panel_id"):
		EventBus.ui_panel_toggle_requested.emit(option.payload.panel_id)
	else:
		_submit(option.cmd_type, option.payload)


func _submit(cmd: String, payload: Dictionary) -> void:
	var router: Node = get_node_or_null("/root/CommandRouter")
	if router != null and router.has_method("submit"):
		router.call("submit", cmd, payload)
	else:
		EventBus.toast_requested.emit("RESULT_ERR_NOT_CONNECTED", {}, GameConstants.SEVERITY_WARNING)
