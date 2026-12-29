extends Node
## Autoload "DataLoader": loads, normalises and validates res://data/*.json.
##
## Entries returned by the getters are shared and read-only: call
## duplicate(true) before changing one. JSON turns every number into a float,
## so fields declared TYPE_INT and QUANTITY_MAPS are converted back to int.
## Other nested numbers stay floats: wrap them in int() when needed.
## A missing or broken file never crashes: getters return empty values. Use
## get_errors() and get_warnings() to know what is wrong.

# Preloaded rather than used by class name: the global class cache only exists
# after an --import, and core scripts must load in a fresh checkout.
const Constants := preload("res://scripts/core/game_constants.gd")

signal data_loaded(is_valid: bool)

const DEFAULT_DATA_DIR: String = "res://data/"
const LOG_MODULE: String = "data"

## File key -> is the file mandatory? Files are named <key>.json.
## The narrative files are delivered later than the others (ticket T5-01).
const FILES: Dictionary[String, bool] = {
	"products": true,
	"suppliers": true,
	"upgrades": true,
	"furniture": true,
	"customer_profiles": true,
	"economy_balance": true,
	"horse_races": true,
	"events": true,
	"dialogues": false,
	"quests": false,
}

const _PROFILE_FIELDS: Dictionary[String, int] = {
	"id": TYPE_STRING, "name_key": TYPE_STRING, "display_name_fr": TYPE_STRING,
	"age_min": TYPE_INT, "age_max": TYPE_INT, "patience_sec": TYPE_FLOAT,
	"budget_min": TYPE_FLOAT, "budget_max": TYPE_FLOAT,
	"preferred_categories": TYPE_ARRAY, "preferred_product_ids": TYPE_ARRAY,
	"arrival_hour_min": TYPE_FLOAT, "arrival_hour_max": TYPE_FLOAT,
	"spawn_weight": TYPE_FLOAT, "tip_multiplier": TYPE_FLOAT,
	"is_villager": TYPE_BOOL,
}

## File key -> collection -> mandatory fields of every entry.
const COLLECTIONS: Dictionary[String, Dictionary] = {
	"products": {
		"products": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "display_name_fr": TYPE_STRING,
			"category": TYPE_STRING, "wholesale_price": TYPE_FLOAT,
			"default_retail_price": TYPE_FLOAT, "max_fair_price": TYPE_FLOAT,
			"supplier_id": TYPE_STRING, "perishable_days": TYPE_INT,
			"requires_age_check": TYPE_BOOL, "prep_time_sec": TYPE_FLOAT,
			"station_type": TYPE_STRING, "shelf_capacity": TYPE_INT,
			"crate_qty": TYPE_INT, "reputation_weight": TYPE_FLOAT,
			"model_hint": TYPE_STRING,
		},
	},
	"suppliers": {
		"suppliers": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "display_name_fr": TYPE_STRING,
			"delivery_fee": TYPE_FLOAT, "lead_time_sec": TYPE_FLOAT,
			"error_probability": TYPE_FLOAT, "min_order_qty": TYPE_INT,
			"product_ids": TYPE_ARRAY, "contact_name": TYPE_STRING,
		},
	},
	"upgrades": {
		"upgrades": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "display_name_fr": TYPE_STRING,
			"branch": TYPE_STRING, "tier": TYPE_INT, "cost": TYPE_FLOAT,
			"prerequisites": TYPE_ARRAY, "effects": TYPE_DICTIONARY,
		},
	},
	"furniture": {
		"furniture": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "display_name_fr": TYPE_STRING,
			"category": TYPE_STRING, "cost": TYPE_FLOAT, "sell_refund_ratio": TYPE_FLOAT,
			"grid_w": TYPE_INT, "grid_h": TYPE_INT, "rotatable": TYPE_BOOL,
			"capacity_bonus": TYPE_INT, "appeal_bonus": TYPE_FLOAT,
			"cleanliness_decay_mult": TYPE_FLOAT, "model_path": TYPE_STRING,
			"zone": TYPE_STRING, "requires_upgrade": TYPE_STRING,
		},
		"renovations": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "display_name_fr": TYPE_STRING,
			"type": TYPE_STRING, "cost": TYPE_FLOAT, "requires_upgrade": TYPE_STRING,
		},
	},
	"customer_profiles": {
		"archetypes": _PROFILE_FIELDS,
		"villagers": _PROFILE_FIELDS,
	},
	"economy_balance": {},
	"horse_races": {
		"horses": {
			"id": TYPE_STRING, "name": TYPE_STRING, "odds_weight": TYPE_FLOAT,
			"speed_base": TYPE_FLOAT, "variance": TYPE_FLOAT, "silk_color": TYPE_STRING,
		},
		"tracks": {"id": TYPE_STRING},
	},
	"events": {
		"events": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "title_fr": TYPE_STRING,
			"description_fr": TYPE_STRING, "probability_per_day": TYPE_FLOAT,
			"min_day": TYPE_INT, "duration_sec": TYPE_FLOAT,
			"effects": TYPE_DICTIONARY, "choices": TYPE_ARRAY,
		},
	},
	"dialogues": {
		"dialogues": {"id": TYPE_STRING, "speaker_id": TYPE_STRING, "nodes": TYPE_ARRAY},
		"letters": {"id": TYPE_STRING, "title_fr": TYPE_STRING, "body_fr": TYPE_STRING},
	},
	"quests": {
		"quests": {
			"id": TYPE_STRING, "name_key": TYPE_STRING, "title_fr": TYPE_STRING,
			"description_fr": TYPE_STRING, "prerequisites": TYPE_ARRAY,
			"objectives": TYPE_ARRAY, "rewards": TYPE_DICTIONARY,
		},
	},
}

## Root objects of the form {id: quantity}, converted to int quantities.
const QUANTITY_MAPS: Array[String] = ["starting_inventory", "starting_furniture"]

## Mandatory keys at the root of single-object files.
const ROOT_FIELDS: Dictionary[String, Dictionary] = {
	"economy_balance": {
		"starting_cash": TYPE_FLOAT, "starting_debt": TYPE_FLOAT,
		"debt_milestones": TYPE_ARRAY, "daily_fixed_charges": TYPE_DICTIONARY,
		"initial_reputation": TYPE_FLOAT, "initial_cleanliness": TYPE_FLOAT,
		"starting_inventory": TYPE_DICTIONARY,
	},
	"horse_races": {
		"schedule_hours": TYPE_ARRAY, "race_duration_sec": TYPE_FLOAT,
		"virtual_ticket_price": TYPE_FLOAT, "commission_rate": TYPE_FLOAT,
	},
}

var _roots: Dictionary[String, Dictionary] = {}
## Collection name -> entries, in file order. Collection names are unique.
var _lists: Dictionary[String, Array] = {}
## Collection name -> {id: entry}.
var _indexes: Dictionary[String, Dictionary] = {}
var _load_errors: Array[String] = []
var _load_warnings: Array[String] = []
var _errors: Array[String] = []
var _data_dir: String = DEFAULT_DATA_DIR


func _init() -> void:
	_reset()


func _ready() -> void:
	reload_all()


## Reloads every file. Returns true when no error was found.
## Tests may point data_dir at a fixture folder.
func reload_all(data_dir: String = DEFAULT_DATA_DIR) -> bool:
	_data_dir = data_dir if data_dir.ends_with("/") else data_dir + "/"
	_reset()
	for file_key: String in FILES:
		_load_file(file_key)
	_errors = validate_schemas()
	for file_key: String in _roots:
		_freeze(_roots[file_key])
	for message: String in _load_warnings:
		_log("warn", message)
	for message: String in _errors:
		_log("error", message)
	_log("info", "Data loaded", {
		"files": _roots.size(), "errors": _errors.size(), "warnings": _load_warnings.size(),
	})
	data_loaded.emit(_errors.is_empty())
	return _errors.is_empty()


## Checks loaded data: file errors, value ranges and cross references.
## Returns the list of problems, empty when everything is valid.
func validate_schemas() -> Array[String]:
	var errors: Array[String] = _load_errors.duplicate()
	_check_values(errors)
	_check_references(errors)
	_check_upgrade_cycles(errors)
	return errors


func is_valid() -> bool:
	return _errors.is_empty()


func has_file(file_key: String) -> bool:
	return _roots.has(file_key)


func get_errors() -> Array[String]:
	return _errors.duplicate()


func get_warnings() -> Array[String]:
	return _load_warnings.duplicate()


# --- Getters: a missing id returns an empty Dictionary -----------------------

func get_product(id: String) -> Dictionary:
	return _get_entry("products", id)


func get_all_products() -> Array[Dictionary]:
	return _get_list("products")


func get_products_by_category(category: String) -> Array[Dictionary]:
	return get_all_products().filter(
		func(product: Dictionary) -> bool: return product["category"] == category
	)


func get_supplier(id: String) -> Dictionary:
	return _get_entry("suppliers", id)


func get_all_suppliers() -> Array[Dictionary]:
	return _get_list("suppliers")


func get_upgrade(id: String) -> Dictionary:
	return _get_entry("upgrades", id)


func get_all_upgrades() -> Array[Dictionary]:
	return _get_list("upgrades")


func get_furniture(id: String) -> Dictionary:
	return _get_entry("furniture", id)


func get_all_furniture() -> Array[Dictionary]:
	return _get_list("furniture")


func get_renovation(id: String) -> Dictionary:
	return _get_entry("renovations", id)


func get_all_renovations() -> Array[Dictionary]:
	return _get_list("renovations")


## Looks up archetypes first, then named villagers.
func get_customer_profile(id: String) -> Dictionary:
	var archetype: Dictionary = _get_entry("archetypes", id)
	return archetype if not archetype.is_empty() else get_villager(id)


func get_customer_archetypes() -> Array[Dictionary]:
	return _get_list("archetypes")


func get_villager(id: String) -> Dictionary:
	return _get_entry("villagers", id)


func get_villagers() -> Array[Dictionary]:
	return _get_list("villagers")


func get_economy_balance() -> Dictionary:
	return _get_root("economy_balance")


## Whole horse_races.json: horses, tracks, schedule_hours...
func get_horse_races() -> Dictionary:
	return _get_root("horse_races")


func get_horse(id: String) -> Dictionary:
	return _get_entry("horses", id)


func get_events() -> Array[Dictionary]:
	return _get_list("events")


func get_event(id: String) -> Dictionary:
	return _get_entry("events", id)


func get_dialogues() -> Array[Dictionary]:
	return _get_list("dialogues")


func get_dialogue(id: String) -> Dictionary:
	return _get_entry("dialogues", id)


func get_letters() -> Array[Dictionary]:
	return _get_list("letters")


func get_letter(id: String) -> Dictionary:
	return _get_entry("letters", id)


func get_quests() -> Array[Dictionary]:
	return _get_list("quests")


func get_quest(id: String) -> Dictionary:
	return _get_entry("quests", id)


# --- Loading -----------------------------------------------------------------

func _reset() -> void:
	_roots.clear()
	_lists.clear()
	_indexes.clear()
	_load_errors.clear()
	_load_warnings.clear()
	_errors.clear()
	for file_key: String in COLLECTIONS:
		for collection: String in COLLECTIONS[file_key]:
			var entries: Array[Dictionary] = []
			_lists[collection] = entries
			_indexes[collection] = {}


func _load_file(file_key: String) -> void:
	var path: String = _data_dir + file_key + ".json"
	if not FileAccess.file_exists(path):
		if FILES[file_key]:
			_load_errors.append("%s: file not found" % path)
		else:
			_load_warnings.append("%s: optional file not found" % path)
		return
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		# get_error_line() counts from 0.
		_load_errors.append("%s:%d: %s" % [path, json.get_error_line() + 1, json.get_error_message()])
		return
	if typeof(json.data) != TYPE_DICTIONARY:
		_load_errors.append("%s: the root must be an object" % path)
		return
	var root: Dictionary = json.data
	var version: Variant = root.get("schema_version")
	if version != Constants.DATA_SCHEMA_VERSION:
		_load_errors.append("%s: schema_version must be %d" % [path, Constants.DATA_SCHEMA_VERSION])
	_roots[file_key] = root
	if ROOT_FIELDS.has(file_key):
		_normalize_fields(root, ROOT_FIELDS[file_key], file_key)
	for field: String in QUANTITY_MAPS:
		_normalize_quantities(root, field, file_key)
	for collection: String in COLLECTIONS[file_key]:
		_load_collection(file_key, root, collection)


func _load_collection(file_key: String, root: Dictionary, collection: String) -> void:
	if typeof(root.get(collection)) != TYPE_ARRAY:
		_load_errors.append("%s: array '%s' is missing" % [file_key, collection])
		return
	var fields: Dictionary = COLLECTIONS[file_key][collection]
	var raw_entries: Array = root[collection]
	var index: Dictionary = _indexes[collection]
	for position: int in raw_entries.size():
		var label: String = "%s.%s[%d]" % [file_key, collection, position]
		if typeof(raw_entries[position]) != TYPE_DICTIONARY:
			_load_errors.append("%s: must be an object" % label)
			continue
		var entry: Dictionary = raw_entries[position]
		if typeof(entry.get("id")) != TYPE_STRING or entry["id"] == "":
			_load_errors.append("%s: 'id' is missing" % label)
			continue
		var id: String = entry["id"]
		if index.has(id):
			_load_errors.append("%s: duplicate id '%s'" % [label, id])
			continue
		# An entry with a missing field would crash its readers: skip it.
		if _normalize_fields(entry, fields, "%s.%s" % [collection, id]):
			index[id] = entry
			_lists[collection].append(entry)


## Checks types and converts whole floats to int. Returns false on any error.
func _normalize_fields(entry: Dictionary, fields: Dictionary, label: String) -> bool:
	var is_complete: bool = true
	for field: String in fields:
		var expected: int = fields[field]
		if not entry.has(field):
			_load_errors.append("%s: field '%s' is missing" % [label, field])
			is_complete = false
			continue
		var value: Variant = entry[field]
		if expected == TYPE_INT and typeof(value) == TYPE_FLOAT:
			var number: float = value
			if number == floorf(number):
				entry[field] = int(number)
				continue
		if typeof(value) != expected:
			_load_errors.append("%s: field '%s' must be %s" % [label, field, type_string(expected)])
			is_complete = false
	return is_complete


func _normalize_quantities(root: Dictionary, field: String, label: String) -> void:
	if typeof(root.get(field)) != TYPE_DICTIONARY:
		return
	var quantities: Dictionary = root[field]
	for id: String in quantities:
		if typeof(quantities[id]) != TYPE_FLOAT or quantities[id] < 0.0:
			_load_errors.append("%s.%s: invalid quantity for '%s'" % [label, field, id])
			quantities[id] = 0
			continue
		var quantity: float = quantities[id]
		quantities[id] = int(quantity)


## Recursive make_read_only(): the built-in one is shallow.
func _freeze(value: Variant) -> void:
	if value is Dictionary:
		var dictionary: Dictionary = value
		for key: Variant in dictionary:
			_freeze(dictionary[key])
		dictionary.make_read_only()
	elif value is Array:
		var array: Array = value
		for item: Variant in array:
			_freeze(item)
		array.make_read_only()


# --- Validation --------------------------------------------------------------

func _check_values(errors: Array[String]) -> void:
	for product: Dictionary in _lists["products"]:
		var label: String = "products.%s" % product["id"]
		_check_vocabulary(errors, label, product["category"], Constants.PRODUCT_CATEGORIES)
		_check_vocabulary(errors, label, product["station_type"], Constants.STATION_TYPES)
		var wholesale: float = product["wholesale_price"]
		var retail: float = product["default_retail_price"]
		var max_fair: float = product["max_fair_price"]
		if wholesale <= 0.0 or retail < wholesale or max_fair < retail:
			errors.append("%s: prices must satisfy 0 < wholesale <= retail <= max_fair" % label)
		if product["shelf_capacity"] <= 0 or product["crate_qty"] <= 0:
			errors.append("%s: capacities must be positive" % label)
	for supplier: Dictionary in _lists["suppliers"]:
		var probability: float = supplier["error_probability"]
		if probability < 0.0 or probability > 1.0:
			errors.append("suppliers.%s: error_probability must be within 0..1" % supplier["id"])
	for upgrade: Dictionary in _lists["upgrades"]:
		var label: String = "upgrades.%s" % upgrade["id"]
		_check_vocabulary(errors, label, upgrade["branch"], Constants.UPGRADE_BRANCHES)
		if upgrade["cost"] < 0.0:
			errors.append("%s: cost must not be negative" % label)
	for item: Dictionary in _lists["furniture"]:
		var label: String = "furniture.%s" % item["id"]
		_check_vocabulary(errors, label, item["zone"], Constants.PLACEMENT_ZONES)
		if item["grid_w"] <= 0 or item["grid_h"] <= 0:
			errors.append("%s: grid_w and grid_h must be positive" % label)


func _check_references(errors: Array[String]) -> void:
	for product: Dictionary in _lists["products"]:
		_check_id(errors, "products.%s" % product["id"], "suppliers", product["supplier_id"])
	for supplier: Dictionary in _lists["suppliers"]:
		_check_ids(errors, "suppliers.%s" % supplier["id"], "products", supplier["product_ids"])
	for upgrade: Dictionary in _lists["upgrades"]:
		_check_ids(errors, "upgrades.%s" % upgrade["id"], "upgrades", upgrade["prerequisites"])
	for collection: String in ["furniture", "renovations"]:
		for item: Dictionary in _lists[collection]:
			if item["requires_upgrade"] != "":
				_check_id(errors, "%s.%s" % [collection, item["id"]], "upgrades", item["requires_upgrade"])
	for collection: String in ["archetypes", "villagers"]:
		for profile: Dictionary in _lists[collection]:
			var label: String = "%s.%s" % [collection, profile["id"]]
			_check_ids(errors, label, "products", profile["preferred_product_ids"])
			var categories: Array = profile["preferred_categories"]
			for category: Variant in categories:
				_check_vocabulary(errors, label, category, Constants.PRODUCT_CATEGORIES)
	for quest: Dictionary in _lists["quests"]:
		_check_ids(errors, "quests.%s" % quest["id"], "quests", quest["prerequisites"])
	var balance: Dictionary = _get_root("economy_balance")
	var targets: Dictionary[String, String] = {
		"starting_inventory": "products", "starting_furniture": "furniture",
	}
	for field: String in QUANTITY_MAPS:
		var collection: String = targets[field]
		if typeof(balance.get(field)) == TYPE_DICTIONARY:
			var quantities: Dictionary = balance[field]
			_check_ids(errors, "economy_balance.%s" % field, collection, quantities.keys())


## Depth-first search: an upgrade depending on itself could never be bought.
func _check_upgrade_cycles(errors: Array[String]) -> void:
	var done: Dictionary[String, bool] = {}
	for upgrade_id: String in _indexes["upgrades"]:
		var path: Array[String] = []
		if _has_cycle(upgrade_id, path, done):
			errors.append("upgrades.%s: circular prerequisites (%s)" % [upgrade_id, " > ".join(path)])
			return


func _has_cycle(upgrade_id: String, path: Array[String], done: Dictionary[String, bool]) -> bool:
	if done.has(upgrade_id):
		return false
	if path.has(upgrade_id):
		path.append(upgrade_id)
		return true
	path.append(upgrade_id)
	var prerequisites: Array = _get_entry("upgrades", upgrade_id).get("prerequisites", [])
	for prerequisite: Variant in prerequisites:
		if _has_cycle(str(prerequisite), path, done):
			return true
	path.pop_back()
	done[upgrade_id] = true
	return false


func _check_vocabulary(errors: Array[String], label: String, value: Variant, allowed: Array[String]) -> void:
	if not allowed.has(value):
		errors.append("%s: unknown value '%s'" % [label, value])


func _check_id(errors: Array[String], label: String, collection: String, id: Variant) -> void:
	if not _indexes[collection].has(id):
		errors.append("%s: unknown reference '%s' in %s" % [label, id, collection])


func _check_ids(errors: Array[String], label: String, collection: String, ids: Array) -> void:
	for id: Variant in ids:
		_check_id(errors, label, collection, id)


# --- Internal access ---------------------------------------------------------

func _get_entry(collection: String, id: String) -> Dictionary:
	return _indexes[collection].get(id, {})


func _get_list(collection: String) -> Array[Dictionary]:
	return _lists[collection].duplicate()


func _get_root(file_key: String) -> Dictionary:
	return _roots.get(file_key, {})


## Looks AppLogger up by path so that this script also loads without autoloads.
func _log(level: String, message: String, context: Dictionary = {}) -> void:
	var logger: Node = get_node_or_null("/root/AppLogger") if is_inside_tree() else null
	if logger != null:
		logger.call(level, LOG_MODULE, message, context)
	elif level != "info":
		push_warning("[%s] %s" % [LOG_MODULE, message])
