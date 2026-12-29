class_name NpcBody
extends Node3D
## Vue uniquement. La simulation et le serveur ne chargent aucun modèle 3D.

const TINTS: Dictionary = {"cream": "shirt", "green": "shirt", "denim": "pants", "skin": "skin", "hair": "hair"}
const ICONS: Dictionary = {"coffee_machine": "☕", "tap_dispenser": "◒", "tobacco_counter": "18+",
	"shelf": "▣", "newspaper_stand": "▤"}

var customer_id: String = ""
var _id: String
var _actor: Dictionary
var _sync: Node


static func update_view(root: SimulationRoot, actor: Dictionary) -> void:
	if root == null or DisplayServer.get_name() == "headless":
		return
	var container: Node = root.get_node_or_null("../NPCs")
	if container == null:
		return
	var id: String = actor.get("customer_id", actor.get("employee_id", ""))
	var body: NpcBody = container.get_node_or_null(id) as NpcBody
	if body == null:
		var scene: String = "CustomerNPC" if actor.has("customer_id") else "EmployeeNPC"
		body = (load("res://scenes/npc/%s.tscn" % scene) as PackedScene).instantiate()
		body.name = id
		container.add_child(body)
	body.configure(actor)


func _ready() -> void:
	_sync = get_node_or_null("/root/NetworkManager/TransformSync")
	if not _actor.is_empty():
		configure(_actor)


func configure(actor: Dictionary) -> void:
	_actor = actor.duplicate(true)
	if not is_node_ready():
		return
	customer_id = actor.get("customer_id", "")
	var id: String = actor.get("employee_id", customer_id)
	var loader: Node = get_node_or_null("/root/DataLoader")
	var profile: Dictionary = loader.get_customer_profile(actor.get("profile_id", "")) if loader != null else {}
	if id != _id:
		_id = id
		position = actor.get("position", Vector3.ZERO)
		rotation.y = actor.get("yaw", 0.0)
		_apply_tints(profile if not profile.is_empty() else actor)
	var title: String = actor.get("name", profile.get("display_name_fr", ""))
	var icons: PackedStringArray = []
	for line: Dictionary in actor.get("order", {}).get("lines", []):
		if not line.get("served", false):
			var product: Dictionary = loader.get_product(line.product_id) if loader != null else {}
			icons.append(ICONS.get(product.get("station_type", ""), "•"))
	var state_text: String = str(actor.get("state", "idle"))
	var state_key: String = ("EMPLOYEE_" if customer_id.is_empty() else "CUSTOMER_") + state_text.to_upper()
	var label: String = tr(state_key)
	if label == state_key:
		label = state_text.capitalize()
	$Label3D.text = "%s  %s\n%s" % [title, " ".join(icons), label]


func _apply_tints(profile: Dictionary) -> void:
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for index: int in mesh.mesh.get_surface_count():
			var source: StandardMaterial3D = mesh.mesh.surface_get_material(index) as StandardMaterial3D
			if source == null or not TINTS.has(source.resource_name):
				continue
			var key: String = TINTS[source.resource_name] + "_color"
			if profile.has(key):
				var material: StandardMaterial3D = source.duplicate()
				material.albedo_color = Color(profile[key])
				mesh.set_surface_override_material(index, material)


func _process(_delta: float) -> void:
	if _sync == null or _id.is_empty():
		return
	var transform_data: Dictionary = _sync.get_interpolated_npc(_id)
	if not transform_data.is_empty():
		position = transform_data.position
		rotation.y = transform_data.yaw


func get_interactions(held: Dictionary) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if customer_id.is_empty():
		return actions
	if _actor.get("age_check_required", false):
		for decision: bool in [true, false]:
			var action: String = "approve" if decision else "refuse"
			actions.append({"action": action, "label_key": "ACTION_" + action.to_upper(), "cmd_type": "age_check",
				"payload": {"customer_id": customer_id, "approved": decision}})
	elif _actor.state == "waiting_order" and not held.is_empty():
		actions.append({"action": "serve", "label_key": "ACTION_SERVE", "cmd_type": "serve_customer",
			"payload": {"customer_id": customer_id, "item_id": held.item_id}})
	elif _actor.state == "paying":
		actions.append({"action": "pay", "label_key": "ACTION_PAY", "cmd_type": "checkout_customer",
			"payload": {"customer_id": customer_id}})
	return actions
