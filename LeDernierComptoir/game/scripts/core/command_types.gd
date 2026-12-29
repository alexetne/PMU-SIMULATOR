class_name CommandTypes
extends RefCounted
## Canonical names and payload schemas of every game mutation.
##
## Clients never change shared state directly: they send one of these commands
## to CommandRouter, which validates it here before calling the owning system.
## Schemas are documented in NETWORKING.md; keep both in sync.

# Preloaded rather than used by class name: the global class cache only exists
# after an --import, and core scripts must load in a fresh checkout.
const Constants := preload("res://scripts/core/game_constants.gd")

const CMD_INTERACT_STATION: String = "interact_station"
const CMD_PREPARE_DRINK: String = "prepare_drink"
const CMD_SERVE_CUSTOMER: String = "serve_customer"
const CMD_CHECKOUT_CUSTOMER: String = "checkout_customer"
const CMD_AGE_CHECK: String = "age_check"
const CMD_STOCK_SHELF: String = "stock_shelf"
const CMD_SET_PRICE: String = "set_price"
const CMD_ORDER_SUPPLIER: String = "order_supplier"
const CMD_RECEIVE_CRATE: String = "receive_crate"
const CMD_REPORT_DISCREPANCY: String = "report_discrepancy"
const CMD_BUY_UPGRADE: String = "buy_upgrade"
const CMD_PLACE_FURNITURE: String = "place_furniture"
const CMD_MOVE_FURNITURE: String = "move_furniture"
const CMD_REMOVE_FURNITURE: String = "remove_furniture"
const CMD_RENOVATE_SURFACE: String = "renovate_surface"
const CMD_HIRE_EMPLOYEE: String = "hire_employee"
const CMD_FIRE_EMPLOYEE: String = "fire_employee"
const CMD_CLEAN_SPOT: String = "clean_spot"
const CMD_REPAIR_STATION: String = "repair_station"
const CMD_OPEN_BAR: String = "open_bar"
const CMD_CLOSE_BAR: String = "close_bar"
const CMD_NEXT_DAY: String = "next_day"
const CMD_START_DIALOGUE: String = "start_dialogue"
const CMD_DIALOGUE_CHOICE: String = "dialogue_choice"
const CMD_ACCEPT_QUEST: String = "accept_quest"
const CMD_PICKUP_ITEM: String = "pickup_item"
const CMD_DROP_ITEM: String = "drop_item"
const CMD_SAVE_GAME: String = "save_game"
const CMD_PAY_DEBT: String = "pay_debt"
const CMD_SET_REORDER_THRESHOLD: String = "set_reorder_threshold"
const CMD_RESOLVE_EVENT: String = "resolve_event"
const CMD_READ_LETTER: String = "read_letter"
const CMD_SET_DAY_DURATION: String = "set_day_duration"
const CMD_SET_TIME_PAUSED: String = "set_time_paused"
const CMD_PLACE_VIRTUAL_RACE_TICKET: String = "place_virtual_race_ticket"

## Values of the optional "phase" field of CMD_CHECKOUT_CUSTOMER.
const CHECKOUT_BEGIN: String = "begin"
const CHECKOUT_CONFIRM: String = "confirm"
const CHECKOUT_CANCEL: String = "cancel"

const MAX_STRING_LENGTH: int = 128
const MAX_COLLECTION_SIZE: int = 64

## Field name -> Variant.Type. An int is accepted where a float is expected.
const SCHEMAS: Dictionary[String, Dictionary] = {
	CMD_INTERACT_STATION: {
		"required": {"station_id": TYPE_STRING, "action": TYPE_STRING},
		"optional": {"product_id": TYPE_STRING, "quantity": TYPE_INT},
	},
	CMD_PREPARE_DRINK: {
		"required": {"station_id": TYPE_STRING, "product_id": TYPE_STRING},
		"optional": {},
	},
	CMD_SERVE_CUSTOMER: {
		"required": {"customer_id": TYPE_STRING},
		"optional": {"item_id": TYPE_STRING},
	},
	CMD_CHECKOUT_CUSTOMER: {
		"required": {"customer_id": TYPE_STRING},
		"optional": {"phase": TYPE_STRING, "change_given": TYPE_FLOAT},
	},
	CMD_AGE_CHECK: {
		"required": {"customer_id": TYPE_STRING, "approved": TYPE_BOOL},
		"optional": {},
	},
	CMD_STOCK_SHELF: {
		"required": {"station_id": TYPE_STRING, "product_id": TYPE_STRING, "quantity": TYPE_INT},
		"optional": {},
	},
	CMD_SET_PRICE: {
		"required": {"product_id": TYPE_STRING, "price": TYPE_FLOAT},
		"optional": {},
	},
	CMD_ORDER_SUPPLIER: {
		"required": {"supplier_id": TYPE_STRING, "items": TYPE_DICTIONARY},
		"optional": {},
	},
	CMD_RECEIVE_CRATE: {
		"required": {"crate_id": TYPE_STRING},
		"optional": {},
	},
	CMD_REPORT_DISCREPANCY: {
		"required": {"order_id": TYPE_STRING, "counted": TYPE_DICTIONARY},
		"optional": {},
	},
	CMD_BUY_UPGRADE: {
		"required": {"upgrade_id": TYPE_STRING},
		"optional": {},
	},
	CMD_PLACE_FURNITURE: {
		"required": {"furniture_id": TYPE_STRING, "cell_x": TYPE_INT, "cell_z": TYPE_INT, "rotation": TYPE_INT},
		"optional": {},
	},
	CMD_MOVE_FURNITURE: {
		"required": {"furniture_uid": TYPE_STRING, "cell_x": TYPE_INT, "cell_z": TYPE_INT, "rotation": TYPE_INT},
		"optional": {},
	},
	CMD_REMOVE_FURNITURE: {
		"required": {"furniture_uid": TYPE_STRING},
		"optional": {},
	},
	CMD_RENOVATE_SURFACE: {
		"required": {"surface_id": TYPE_STRING, "style_id": TYPE_STRING},
		"optional": {},
	},
	CMD_HIRE_EMPLOYEE: {
		"required": {"role": TYPE_STRING},
		"optional": {},
	},
	CMD_FIRE_EMPLOYEE: {
		"required": {"employee_id": TYPE_STRING},
		"optional": {},
	},
	CMD_CLEAN_SPOT: {
		"required": {"spot_id": TYPE_STRING},
		"optional": {},
	},
	CMD_REPAIR_STATION: {
		"required": {"station_id": TYPE_STRING},
		"optional": {},
	},
	CMD_OPEN_BAR: {"required": {}, "optional": {}},
	CMD_CLOSE_BAR: {"required": {}, "optional": {}},
	CMD_NEXT_DAY: {"required": {}, "optional": {}},
	CMD_START_DIALOGUE: {
		"required": {"villager_id": TYPE_STRING},
		"optional": {"dialogue_id": TYPE_STRING},
	},
	CMD_DIALOGUE_CHOICE: {
		"required": {"dialogue_id": TYPE_STRING, "node_id": TYPE_STRING, "choice_id": TYPE_STRING},
		"optional": {},
	},
	CMD_ACCEPT_QUEST: {
		"required": {"quest_id": TYPE_STRING},
		"optional": {},
	},
	CMD_PICKUP_ITEM: {
		"required": {"item_id": TYPE_STRING},
		"optional": {},
	},
	CMD_DROP_ITEM: {
		"required": {"position": TYPE_VECTOR3},
		"optional": {"item_id": TYPE_STRING, "target_id": TYPE_STRING},
	},
	CMD_SAVE_GAME: {
		"required": {},
		"optional": {"slot": TYPE_STRING},
	},
	CMD_PAY_DEBT: {
		"required": {"amount": TYPE_FLOAT},
		"optional": {},
	},
	CMD_SET_REORDER_THRESHOLD: {
		"required": {"product_id": TYPE_STRING, "threshold": TYPE_INT},
		"optional": {},
	},
	CMD_RESOLVE_EVENT: {
		"required": {"event_id": TYPE_STRING, "choice_id": TYPE_STRING},
		"optional": {},
	},
	CMD_READ_LETTER: {
		"required": {"letter_id": TYPE_STRING},
		"optional": {},
	},
	CMD_SET_DAY_DURATION: {
		"required": {"seconds": TYPE_FLOAT},
		"optional": {},
	},
	CMD_SET_TIME_PAUSED: {
		"required": {"paused": TYPE_BOOL},
		"optional": {},
	},
	CMD_PLACE_VIRTUAL_RACE_TICKET: {
		"required": {"race_id": TYPE_STRING, "horse_id": TYPE_STRING},
		"optional": {"customer_id": TYPE_STRING},
	},
}

## Commands reserved to the session administrator (see NETWORKING.md).
const ADMIN_COMMANDS: Array[String] = [
	CMD_SAVE_GAME, CMD_SET_DAY_DURATION, CMD_SET_TIME_PAUSED,
]


static func is_valid(cmd_type: String) -> bool:
	return SCHEMAS.has(cmd_type)


static func is_admin_only(cmd_type: String) -> bool:
	return ADMIN_COMMANDS.has(cmd_type)


static func get_all() -> Array[String]:
	return SCHEMAS.keys()


## Names of the mandatory payload fields. Empty for an unknown command.
static func get_required_fields(cmd_type: String) -> Array[String]:
	return _get_field_names(cmd_type, "required")


static func get_optional_fields(cmd_type: String) -> Array[String]:
	return _get_field_names(cmd_type, "optional")


## Checks shape and types only; game rules stay in the owning system.
## Returns a standard result: OK, ERR_INVALID_CMD or ERR_INVALID_PAYLOAD.
static func validate_payload(cmd_type: String, payload: Dictionary) -> Dictionary:
	if not is_valid(cmd_type):
		return make_result(false, Constants.ERR_INVALID_CMD, {"cmd_type": cmd_type.left(MAX_STRING_LENGTH)})
	var required: Dictionary = SCHEMAS[cmd_type]["required"]
	var optional: Dictionary = SCHEMAS[cmd_type]["optional"]
	for field: String in required:
		if not payload.has(field):
			return _payload_error(field, "missing")
	for key: Variant in payload:
		if typeof(key) != TYPE_STRING:
			return _payload_error("", "non_string_key")
		var field: String = key
		var expected: int = TYPE_NIL
		if required.has(field):
			expected = required[field]
		elif optional.has(field):
			expected = optional[field]
		else:
			return _payload_error(field.left(MAX_STRING_LENGTH), "unknown")
		if not _is_value_valid(payload[field], expected):
			return _payload_error(field, "invalid")
	return make_result(true, Constants.OK)


## Builds the only response format allowed for commands.
static func make_result(ok: bool, code: String, data: Dictionary = {}, revision: int = -1) -> Dictionary:
	return {"ok": ok, "code": code, "data": data, "revision": revision}


static func _get_field_names(cmd_type: String, section: String) -> Array[String]:
	var names: Array[String] = []
	if is_valid(cmd_type):
		var fields: Dictionary = SCHEMAS[cmd_type][section]
		names.assign(fields.keys())
	return names


static func _payload_error(field: String, reason: String) -> Dictionary:
	return make_result(false, Constants.ERR_INVALID_PAYLOAD, {"field": field, "reason": reason})


## Payloads come from the network: reject NaN, infinities and oversized values.
static func _is_value_valid(value: Variant, expected: int) -> bool:
	match expected:
		TYPE_STRING:
			if typeof(value) != TYPE_STRING:
				return false
			var text: String = value
			return text.length() <= MAX_STRING_LENGTH
		TYPE_FLOAT:
			if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
				return false
			var number: float = value
			return is_finite(number)
		TYPE_VECTOR3:
			if typeof(value) != TYPE_VECTOR3:
				return false
			var vector: Vector3 = value
			return vector.is_finite()
		TYPE_DICTIONARY:
			return _is_quantity_map(value)
	return typeof(value) == expected


## Dictionary fields are always {product_id: quantity} with quantity >= 0.
static func _is_quantity_map(value: Variant) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	var map: Dictionary = value
	if map.size() > MAX_COLLECTION_SIZE:
		return false
	for key: Variant in map:
		if typeof(key) != TYPE_STRING or typeof(map[key]) != TYPE_INT:
			return false
		var product_id: String = key
		var quantity: int = map[key]
		if product_id.length() > MAX_STRING_LENGTH or quantity < 0:
			return false
	return true
