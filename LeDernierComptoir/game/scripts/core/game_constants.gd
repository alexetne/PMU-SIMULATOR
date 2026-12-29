class_name GameConstants
extends RefCounted
## Shared constants and pure helpers. No state, no autoload access.
##
## Tunable gameplay values belong in res://data/*.json, not here. This file only
## holds identifiers, technical limits and the spatial convention that the 3D
## world, the simulation and the navigation grid must agree on.
##
## Several result codes (OK, ERR_LOCKED, ERR_UNAUTHORIZED...) share their name
## with Godot's global Error enum but are Strings: always write
## GameConstants.ERR_LOCKED, never the bare identifier.

# --- Versions and technical limits -------------------------------------------

const SAVE_SCHEMA_VERSION: int = 2
const MIN_SAVE_SCHEMA_VERSION: int = 1
const PROTOCOL_VERSION: int = 1
const DATA_SCHEMA_VERSION: int = 1

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 4
const SERVER_PEER_ID: int = 1
const PLAYER_SYNC_HZ: float = 20.0
const NPC_SYNC_HZ: float = 10.0
const SIM_TICK_HZ: float = 10.0
const LOCK_TTL_SEC: float = 15.0
const RECONNECT_GRACE_SEC: float = 120.0
const NO_REVISION: int = -1

# --- Day cycle ---------------------------------------------------------------

# Opening hours and duration limits live in economy_balance.json ("day_cycle").

const DEFAULT_DAY_DURATION: float = 900.0

const PHASE_PREPARATION: String = "preparation"
const PHASE_OPEN: String = "open"
const PHASE_CLOSING: String = "closing"
const PHASE_SUMMARY: String = "summary"
const DAY_PHASES: Array[String] = [
	PHASE_PREPARATION, PHASE_OPEN, PHASE_CLOSING, PHASE_SUMMARY,
]

# --- World layout (metres, Y up, floor at Y = 0) -----------------------------
# Rect2 values are on the XZ plane: Rect2(min_x, min_z, size_x, size_z).

const CELL_SIZE: float = 0.5
const WALL_HEIGHT: float = 3.0
const WALL_THICKNESS: float = 0.2

const ZONE_NONE: String = ""
const ZONE_BAR: String = "bar"
const ZONE_RESERVE: String = "reserve"
const ZONE_RESTROOM: String = "restroom"
const ZONE_TERRACE: String = "terrace"
const ZONE_STREET: String = "street"

const ZONE_BOUNDS: Dictionary[String, Rect2] = {
	ZONE_BAR: Rect2(-6.0, -5.0, 12.0, 10.0),
	ZONE_RESERVE: Rect2(-6.0, -10.0, 6.0, 5.0),
	ZONE_RESTROOM: Rect2(0.0, -8.0, 3.0, 3.0),
	ZONE_TERRACE: Rect2(-6.0, 5.0, 12.0, 4.0),
	ZONE_STREET: Rect2(-14.0, 9.0, 28.0, 6.0),
}

## Bounding box of every zone: X [-14, 14], Z [-10, 15].
const WORLD_BOUNDS: Rect2 = Rect2(-14.0, -10.0, 28.0, 25.0)
## Same box in cells, ready to use as AStarGrid2D.region (56 x 50 cells).
const GRID_REGION: Rect2i = Rect2i(-28, -20, 56, 50)

## One-cell-wide strips holding the walls. A wall lying exactly on a cell edge
## would not stop AStarGrid2D, so each wall takes the first row of cells
## outside the bar room (or the first restroom column next to the reserve).
const WALL_BANDS: Array[Rect2] = [
	Rect2(-6.0, -5.5, 9.0, 0.5),
	Rect2(0.0, -8.0, 0.5, 3.0),
	Rect2(-6.0, 5.0, 12.0, 0.5),
]

const DOOR_MAIN: String = "door_main"
const DOOR_RESERVE: String = "door_reserve"
const DOOR_RESTROOM: String = "door_restroom"

## Openings cut through WALL_BANDS.
const DOORS: Dictionary[String, Rect2] = {
	DOOR_MAIN: Rect2(-1.0, 5.0, 2.0, 0.5),
	DOOR_RESERVE: Rect2(-4.0, -5.5, 1.0, 0.5),
	DOOR_RESTROOM: Rect2(1.0, -5.5, 1.0, 0.5),
}

const PLAYER_SPAWNS: Array[Vector3] = [
	Vector3(-1.25, 0.0, -3.75),
	Vector3(-2.25, 0.0, -3.75),
	Vector3(-3.25, 0.0, -3.75),
	Vector3(-4.25, 0.0, -3.75),
]
const STREET_SPAWNS: Array[Vector3] = [
	Vector3(-13.25, 0.0, 10.25),
	Vector3(13.25, 0.0, 10.25),
]
const DELIVERY_DROP_POINT: Vector3 = Vector3(-1.75, 0.0, -8.25)
## First queue slot, in front of the register. Next slots go towards +Z.
const QUEUE_HEAD: Vector3 = Vector3(-1.25, 0.0, -1.25)
const QUEUE_SPACING: float = 0.75
const QUEUE_MAX_SLOTS: int = 8
const INTERACTION_RANGE: float = 2.5
## Extra distance the server tolerates to absorb latency.
const INTERACTION_RANGE_TOLERANCE: float = 1.0

# --- Stations ----------------------------------------------------------------

const STATION_COFFEE_MACHINE: String = "coffee_machine"
const STATION_TAP_DISPENSER: String = "tap_dispenser"
const STATION_SHELF: String = "shelf"
const STATION_NEWSPAPER_STAND: String = "newspaper_stand"
const STATION_TOBACCO_COUNTER: String = "tobacco_counter"
const STATION_REGISTER: String = "register"
const STATION_FRIDGE: String = "fridge"
const STATION_SINK: String = "sink"
const STATION_TABLE: String = "table"
const STATION_TELEVISION: String = "television"
const STATION_RESERVE_SHELF: String = "reserve_shelf"
const STATION_TRASH_BIN: String = "trash_bin"
const STATION_TYPES: Array[String] = [
	STATION_COFFEE_MACHINE, STATION_TAP_DISPENSER, STATION_SHELF,
	STATION_NEWSPAPER_STAND, STATION_TOBACCO_COUNTER, STATION_REGISTER,
	STATION_FRIDGE, STATION_SINK, STATION_TABLE, STATION_TELEVISION,
	STATION_RESERVE_SHELF, STATION_TRASH_BIN,
]

## Cells covered by the counter at the start of a new game (6 m x 0.5 m).
const DEFAULT_COUNTER_CELLS: Rect2i = Rect2i(-12, -5, 12, 1)

## Starting layout of a new game, in cells. It must hold the same furniture as
## "starting_furniture" in economy_balance.json.
##   cell       corner of the footprint with the smallest X and Z
##   size       footprint before rotation, see get_footprint()
##   rotation   quarter turns: usable side facing 0 = +Z, 1 = +X, 2 = -Z, 3 = -X
##   use_cell   where a player or an NPC stands to use the station
##   elevation  height of the model base above the floor, in metres
##   solid      whether the footprint blocks navigation
##   furniture_id  entry of furniture.json, "" for built-in equipment
const DEFAULT_STATIONS: Array[Dictionary] = [
	{"id": "register_1", "type": STATION_REGISTER, "furniture_id": "", "cell": Vector2i(-3, -5), "size": Vector2i(1, 1), "rotation": 2, "use_cell": Vector2i(-3, -6), "elevation": 1.05, "solid": true},
	{"id": "tap_dispenser_1", "type": STATION_TAP_DISPENSER, "furniture_id": "", "cell": Vector2i(-9, -5), "size": Vector2i(1, 1), "rotation": 2, "use_cell": Vector2i(-9, -6), "elevation": 1.05, "solid": true},
	{"id": "coffee_machine_1", "type": STATION_COFFEE_MACHINE, "furniture_id": "", "cell": Vector2i(-11, -10), "size": Vector2i(1, 1), "rotation": 0, "use_cell": Vector2i(-11, -9), "elevation": 0.9, "solid": true},
	{"id": "sink_1", "type": STATION_SINK, "furniture_id": "", "cell": Vector2i(-5, -10), "size": Vector2i(1, 1), "rotation": 0, "use_cell": Vector2i(-5, -9), "elevation": 0.0, "solid": true},
	{"id": "fridge_1", "type": STATION_FRIDGE, "furniture_id": "fridge_basic", "cell": Vector2i(-4, -10), "size": Vector2i(1, 1), "rotation": 0, "use_cell": Vector2i(-4, -9), "elevation": 0.0, "solid": true},
	{"id": "tobacco_counter_1", "type": STATION_TOBACCO_COUNTER, "furniture_id": "tobacco_cabinet", "cell": Vector2i(-3, -10), "size": Vector2i(2, 1), "rotation": 0, "use_cell": Vector2i(-3, -9), "elevation": 0.0, "solid": true},
	{"id": "television_1", "type": STATION_TELEVISION, "furniture_id": "wall_tv", "cell": Vector2i(8, -10), "size": Vector2i(2, 1), "rotation": 0, "use_cell": Vector2i(8, -7), "elevation": 2.0, "solid": false},
	{"id": "shelf_1", "type": STATION_SHELF, "furniture_id": "shelf_unit", "cell": Vector2i(11, -7), "size": Vector2i(2, 1), "rotation": 3, "use_cell": Vector2i(10, -7), "elevation": 0.0, "solid": true},
	{"id": "newspaper_stand_1", "type": STATION_NEWSPAPER_STAND, "furniture_id": "newspaper_stand", "cell": Vector2i(11, 0), "size": Vector2i(1, 1), "rotation": 3, "use_cell": Vector2i(10, 0), "elevation": 0.0, "solid": true},
	{"id": "table_1", "type": STATION_TABLE, "furniture_id": "bistro_table", "cell": Vector2i(6, 2), "size": Vector2i(2, 2), "rotation": 0, "use_cell": Vector2i(7, 4), "elevation": 0.0, "solid": true},
	{"id": "table_2", "type": STATION_TABLE, "furniture_id": "bistro_table", "cell": Vector2i(6, 7), "size": Vector2i(2, 2), "rotation": 0, "use_cell": Vector2i(7, 6), "elevation": 0.0, "solid": true},
	{"id": "table_3", "type": STATION_TABLE, "furniture_id": "bistro_table", "cell": Vector2i(-9, 3), "size": Vector2i(2, 2), "rotation": 0, "use_cell": Vector2i(-8, 5), "elevation": 0.0, "solid": true},
	{"id": "reserve_shelf_1", "type": STATION_RESERVE_SHELF, "furniture_id": "", "cell": Vector2i(-12, -15), "size": Vector2i(2, 1), "rotation": 1, "use_cell": Vector2i(-11, -15), "elevation": 0.0, "solid": true},
	{"id": "trash_bin_1", "type": STATION_TRASH_BIN, "furniture_id": "trash_bin", "cell": Vector2i(-1, -12), "size": Vector2i(1, 1), "rotation": 2, "use_cell": Vector2i(-1, -13), "elevation": 0.0, "solid": true},
]

## Starting "bistro_chair" items. The seat faces the direction of "rotation".
const DEFAULT_CHAIRS: Array[Dictionary] = [
	{"id": "chair_1", "table_id": "table_1", "cell": Vector2i(5, 2), "rotation": 1},
	{"id": "chair_2", "table_id": "table_1", "cell": Vector2i(8, 2), "rotation": 3},
	{"id": "chair_3", "table_id": "table_1", "cell": Vector2i(6, 4), "rotation": 2},
	{"id": "chair_4", "table_id": "table_2", "cell": Vector2i(5, 7), "rotation": 1},
	{"id": "chair_5", "table_id": "table_2", "cell": Vector2i(8, 7), "rotation": 3},
	{"id": "chair_6", "table_id": "table_2", "cell": Vector2i(6, 6), "rotation": 0},
	{"id": "chair_7", "table_id": "table_3", "cell": Vector2i(-10, 3), "rotation": 1},
	{"id": "chair_8", "table_id": "table_3", "cell": Vector2i(-7, 3), "rotation": 3},
]

# --- Data vocabularies -------------------------------------------------------

const CATEGORY_HOT_DRINK: String = "hot_drink"
const CATEGORY_COLD_DRINK: String = "cold_drink"
const CATEGORY_SNACK: String = "snack"
const CATEGORY_PRESS: String = "press"
const CATEGORY_CONFECTIONERY: String = "confectionery"
const CATEGORY_REGULATED: String = "regulated"
const PRODUCT_CATEGORIES: Array[String] = [
	CATEGORY_HOT_DRINK, CATEGORY_COLD_DRINK, CATEGORY_SNACK,
	CATEGORY_PRESS, CATEGORY_CONFECTIONERY, CATEGORY_REGULATED,
]

const BRANCH_SERVICE: String = "service"
const BRANCH_LOGISTICS: String = "logistics"
const BRANCH_COMMERCE: String = "commerce"
const BRANCH_STAFF: String = "staff"
const BRANCH_RENOVATION: String = "renovation"
const BRANCH_MARKETING: String = "marketing"
const BRANCH_AUTOMATION: String = "automation"
const UPGRADE_BRANCHES: Array[String] = [
	BRANCH_SERVICE, BRANCH_LOGISTICS, BRANCH_COMMERCE, BRANCH_STAFF,
	BRANCH_RENOVATION, BRANCH_MARKETING, BRANCH_AUTOMATION,
]

const ROLE_BARISTA: String = "barista"
const ROLE_CLEANER: String = "cleaner"
const ROLE_STOCKER: String = "stocker"
const EMPLOYEE_ROLES: Array[String] = [ROLE_BARISTA, ROLE_CLEANER, ROLE_STOCKER]

const PLACEMENT_INDOOR: String = "indoor"
const PLACEMENT_TERRACE: String = "terrace"
const PLACEMENT_RESERVE: String = "reserve"
const PLACEMENT_ANY: String = "any"
const PLACEMENT_ZONES: Array[String] = [
	PLACEMENT_INDOOR, PLACEMENT_TERRACE, PLACEMENT_RESERVE, PLACEMENT_ANY,
]

const LOCATION_RESERVE: String = "reserve"
const LOCATION_SHELF: String = "shelf"
const LOCATION_CRATE: String = "crate"
const LOCATION_HELD: String = "held"
const STOCK_LOCATIONS: Array[String] = [
	LOCATION_RESERVE, LOCATION_SHELF, LOCATION_CRATE, LOCATION_HELD,
]

# --- Customer FSM ------------------------------------------------------------

const CUSTOMER_ENTERING: String = "entering"
const CUSTOMER_BROWSING: String = "browsing"
const CUSTOMER_QUEUEING: String = "queueing"
const CUSTOMER_ORDERING: String = "ordering"
const CUSTOMER_WAITING_ORDER: String = "waiting_order"
const CUSTOMER_GOING_TO_SEAT: String = "going_to_seat"
const CUSTOMER_CONSUMING: String = "consuming"
const CUSTOMER_PAYING: String = "paying"
const CUSTOMER_CHATTING: String = "chatting"
const CUSTOMER_LEAVING: String = "leaving"
const CUSTOMER_LEAVING_ANGRY: String = "leaving_angry"
const CUSTOMER_GONE: String = "gone"
const CUSTOMER_STATES: Array[String] = [
	CUSTOMER_ENTERING, CUSTOMER_BROWSING, CUSTOMER_QUEUEING,
	CUSTOMER_ORDERING, CUSTOMER_WAITING_ORDER, CUSTOMER_GOING_TO_SEAT,
	CUSTOMER_CONSUMING, CUSTOMER_PAYING, CUSTOMER_CHATTING,
	CUSTOMER_LEAVING, CUSTOMER_LEAVING_ANGRY, CUSTOMER_GONE,
]

# --- UI panels ---------------------------------------------------------------

const PANEL_INVENTORY: String = "inventory"
const PANEL_SUPPLIERS: String = "suppliers"
const PANEL_CONSTRUCTION: String = "construction"
const PANEL_UPGRADES: String = "upgrades"
const PANEL_DASHBOARD: String = "dashboard"
const PANEL_QUESTS: String = "quests"
const PANEL_EMPLOYEES: String = "employees"
const PANEL_CHECKOUT: String = "checkout"
const PANEL_DIALOGUE: String = "dialogue"
const PANEL_DAY_SUMMARY: String = "day_summary"
const PANEL_PAUSE: String = "pause"

const SEVERITY_INFO: String = "info"
const SEVERITY_SUCCESS: String = "success"
const SEVERITY_WARNING: String = "warning"
const SEVERITY_ERROR: String = "error"

# --- Result codes ------------------------------------------------------------

const OK: String = "OK"
const ERR_INVALID_CMD: String = "ERR_INVALID_CMD"
const ERR_INVALID_PAYLOAD: String = "ERR_INVALID_PAYLOAD"
const ERR_NOT_FOUND: String = "ERR_NOT_FOUND"
const ERR_LOCKED: String = "ERR_LOCKED"
const ERR_ALREADY_DONE: String = "ERR_ALREADY_DONE"
const ERR_WRONG_STATE: String = "ERR_WRONG_STATE"
const ERR_OUT_OF_RANGE: String = "ERR_OUT_OF_RANGE"
const ERR_INSUFFICIENT_FUNDS: String = "ERR_INSUFFICIENT_FUNDS"
const ERR_INSUFFICIENT_STOCK: String = "ERR_INSUFFICIENT_STOCK"
const ERR_CAPACITY_FULL: String = "ERR_CAPACITY_FULL"
const ERR_HANDS_FULL: String = "ERR_HANDS_FULL"
const ERR_HANDS_EMPTY: String = "ERR_HANDS_EMPTY"
const ERR_PREREQ_MISSING: String = "ERR_PREREQ_MISSING"
const ERR_CELL_BLOCKED: String = "ERR_CELL_BLOCKED"
const ERR_NAV_BLOCKED: String = "ERR_NAV_BLOCKED"
const ERR_ZONE_FORBIDDEN: String = "ERR_ZONE_FORBIDDEN"
const ERR_AGE_CHECK_REQUIRED: String = "ERR_AGE_CHECK_REQUIRED"
const ERR_AGE_REFUSED: String = "ERR_AGE_REFUSED"
const ERR_STATION_BROKEN: String = "ERR_STATION_BROKEN"
const ERR_STATION_BUSY: String = "ERR_STATION_BUSY"
const ERR_UNAUTHORIZED: String = "ERR_UNAUTHORIZED"
const ERR_RATE_LIMITED: String = "ERR_RATE_LIMITED"
const ERR_NOT_CONNECTED: String = "ERR_NOT_CONNECTED"
const ERR_TIMEOUT: String = "ERR_TIMEOUT"
const ERR_SERVER_FULL: String = "ERR_SERVER_FULL"
const ERR_VERSION_MISMATCH: String = "ERR_VERSION_MISMATCH"
const ERR_SAVE_CORRUPTED: String = "ERR_SAVE_CORRUPTED"
const ERR_SAVE_TOO_RECENT: String = "ERR_SAVE_TOO_RECENT"
const ERR_IO: String = "ERR_IO"
const ERR_INTERNAL: String = "ERR_INTERNAL"

# --- Pure helpers ------------------------------------------------------------

## Cell containing a world position. Vector2i.x is X, Vector2i.y is Z.
static func world_to_cell(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / CELL_SIZE), floori(position.z / CELL_SIZE))


## Centre of a cell, on the floor.
static func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL_SIZE, 0.0, (cell.y + 0.5) * CELL_SIZE)


## "x,z" key for saves and deltas: JSON only supports String keys.
static func cell_to_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


## Inverse of cell_to_key(). Returns fallback when the key is malformed.
static func key_to_cell(key: String, fallback: Vector2i = Vector2i.MAX) -> Vector2i:
	var parts: PackedStringArray = key.split(",")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return fallback
	return Vector2i(parts[0].to_int(), parts[1].to_int())


## Cells covered by an object. Odd quarter turns swap width and depth; "cell"
## stays the corner with the smallest X and Z whatever the rotation.
static func get_footprint(cell: Vector2i, size: Vector2i, rotation: int) -> Rect2i:
	var turned: bool = posmod(rotation, 2) == 1
	return Rect2i(cell, Vector2i(size.y, size.x) if turned else size)


## Centre of a footprint on the floor: where to put the origin of the model.
static func get_footprint_center(footprint: Rect2i) -> Vector3:
	return Vector3(
		(footprint.position.x + footprint.size.x * 0.5) * CELL_SIZE,
		0.0,
		(footprint.position.y + footprint.size.y * 0.5) * CELL_SIZE
	)


static func is_cell_in_bounds(cell: Vector2i) -> bool:
	return GRID_REGION.has_point(cell)


## Zone id at a world position, or ZONE_NONE outside the playable area.
static func get_zone_at(position: Vector3) -> String:
	var point: Vector2 = Vector2(position.x, position.z)
	for zone_id: String in ZONE_BOUNDS:
		if ZONE_BOUNDS[zone_id].has_point(point):
			return zone_id
	return ZONE_NONE


## True when the building itself blocks the cell (outside every zone, or wall).
## Doors are open here; furniture and locked rooms are added by the game.
static func is_structural_cell(cell: Vector2i) -> bool:
	var center: Vector3 = cell_to_world(cell)
	if get_zone_at(center) == ZONE_NONE:
		return true
	var point: Vector2 = Vector2(center.x, center.z)
	for door_id: String in DOORS:
		if DOORS[door_id].has_point(point):
			return false
	for band: Rect2 in WALL_BANDS:
		if band.has_point(point):
			return true
	return false


## True when furniture with this "zone" value may stand in this world zone.
static func is_placement_allowed(placement: String, zone_id: String) -> bool:
	match placement:
		PLACEMENT_INDOOR:
			return zone_id == ZONE_BAR
		PLACEMENT_TERRACE:
			return zone_id == ZONE_TERRACE
		PLACEMENT_RESERVE:
			return zone_id == ZONE_RESERVE
		PLACEMENT_ANY:
			return zone_id == ZONE_BAR or zone_id == ZONE_TERRACE or zone_id == ZONE_RESERVE
	return false


## Rounds to the cent. Every balance change must go through this.
static func round_money(amount: float) -> float:
	return snappedf(amount, 0.01)
