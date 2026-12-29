class_name QuestSystem
extends SimSystem
## Missions : suivi automatique des objectifs, récompenses, missions suivantes.
##
## Une mission sans prérequis est active dès le départ. Une mission débloquée
## devient "disponible" ; elle s'accepte par la commande accept_quest, ou toute
## seule dès que le joueur la fait avancer. Ce qui est déjà acquis (lettre lue,
## amélioration achetée, dette remboursée…) compte à l'acceptation : aucune
## mission ne peut devenir impossible.

const TYPE_SERVE: String = "serve_customer"
const TYPE_CHECKOUT: String = "checkout_customer"
const TYPE_ORDER: String = "supplier_order"
const TYPE_RESTOCK: String = "restock_shelf"            # compte des unités
const TYPE_CLEAN: String = "clean_spot"
const TYPE_AGE_CHECK: String = "age_check_correct"
const TYPE_UPGRADE: String = "buy_upgrade"
const TYPE_TALK: String = "talk_villager"
const TYPE_LETTER: String = "read_letter"
const TYPE_HIRE: String = "hire_employee"
const TYPE_REPUTATION: String = "reputation_reach"
const TYPE_DEBT: String = "debt_paid"                   # euros remboursés au total
const TYPE_DAY: String = "day_completed"
const TYPE_EARN: String = "earn_cash"                   # euros de recettes
const OBJECTIVE_TYPES: Array[String] = [
	TYPE_SERVE, TYPE_CHECKOUT, TYPE_ORDER, TYPE_RESTOCK, TYPE_CLEAN, TYPE_AGE_CHECK,
	TYPE_UPGRADE, TYPE_TALK, TYPE_LETTER, TYPE_HIRE, TYPE_REPUTATION, TYPE_DEBT,
	TYPE_DAY, TYPE_EARN,
]
## Progression retrouvable dans l'état d'un autre système.
const DERIVED_TYPES: Array[String] = [
	TYPE_UPGRADE, TYPE_TALK, TYPE_LETTER, TYPE_HIRE, TYPE_REPUTATION, TYPE_DEBT,
]
const REVENUE_REASONS: Array[String] = ["sale", "tip", "race_commission"]

const STATE_LOCKED: String = "locked"
const STATE_AVAILABLE: String = "available"
const STATE_ACTIVE: String = "active"
const STATE_COMPLETED: String = "completed"

## quest_id -> {objective_id: {"current": float, "ids": Array}}
var _active: Dictionary[String, Dictionary] = {}
var _completed: Array[String] = []

# Serveur seulement.
var _must_announce: bool = false
var _is_in_economy_signal: bool = false


func get_system_id() -> String:
	return "quests"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_ACCEPT_QUEST]


func _ready() -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	bus.customer_served.connect(func(customer_id: String, product_id: String, _peer: int) -> void:
		_advance(TYPE_SERVE, product_id, 1.0, customer_id))
	bus.checkout_completed.connect(func(_id: String, _total: float, _tip: float, _peer: int) -> void:
		_advance(TYPE_CHECKOUT, ""))
	bus.supplier_order_placed.connect(func(order: Dictionary) -> void:
		_advance(TYPE_ORDER, order.get("supplier_id", "")))
	bus.shelf_restocked.connect(func(_station: String, product_id: String, quantity: int) -> void:
		_advance(TYPE_RESTOCK, product_id, quantity))
	bus.spot_cleaned.connect(func(_id: String, _peer: int) -> void: _advance(TYPE_CLEAN, ""))
	bus.age_check_resolved.connect(func(_id: String, _approved: bool, was_correct: bool) -> void:
		if was_correct:
			_advance(TYPE_AGE_CHECK, ""))
	bus.upgrade_purchased.connect(func(id: String, _peer: int) -> void: _advance(TYPE_UPGRADE, id))
	bus.dialogue_started.connect(func(_id: String, speaker_id: String, _peer: int) -> void:
		_advance(TYPE_TALK, speaker_id, 1.0, speaker_id))
	bus.letter_read.connect(func(id: String, _peer: int) -> void: _advance(TYPE_LETTER, id, 1.0, id))
	bus.employee_hired.connect(func(employee: Dictionary) -> void:
		_advance(TYPE_HIRE, employee.get("role", "")))
	bus.day_ended.connect(func(_day: int, _report: Dictionary) -> void: _advance(TYPE_DAY, ""))
	bus.cash_changed.connect(_on_cash_changed)
	bus.debt_changed.connect(_on_debt_changed)
	bus.reputation_changed.connect(_on_reputation_changed)


func setup() -> void:
	_active.clear()
	_completed.clear()
	_is_in_economy_signal = false
	for quest: Dictionary in get_data_loader().get_quests():
		if quest.prerequisites.is_empty():
			_active[quest.id] = _make_records(quest, false)
	# setup() sert aussi au chargement : rien n'est annoncé avant le premier tick.
	_must_announce = true


func tick(_delta: float) -> void:
	if _must_announce:
		_must_announce = false
		_commit({"accepted": _active.keys()})


# --- Lecture -------------------------------------------------------------------

func get_active_quests() -> Array[Dictionary]:
	return _describe_all(STATE_ACTIVE)


func get_completed_quests() -> Array[Dictionary]:
	return _describe_all(STATE_COMPLETED)


func get_available_quests() -> Array[Dictionary]:
	return _describe_all(STATE_AVAILABLE)


func is_completed(quest_id: String) -> bool:
	return _completed.has(quest_id)


func get_quest_state(quest_id: String) -> String:
	if _completed.has(quest_id):
		return STATE_COMPLETED
	if _active.has(quest_id):
		return STATE_ACTIVE
	return STATE_AVAILABLE if _is_open(get_data_loader().get_quest(quest_id)) else STATE_LOCKED


## {quest_id, state, ratio, objectives: {objective_id: {current, target}}}
func get_quest_progress(quest_id: String) -> Dictionary:
	var quest: Dictionary = get_data_loader().get_quest(quest_id)
	if quest.is_empty():
		return {}
	var state: String = get_quest_state(quest_id)
	var objectives: Dictionary = {}
	var ratio: float = 0.0
	for objective: Dictionary in quest.objectives:
		var target: int = int(objective.count)
		var current: int = 0
		if state == STATE_COMPLETED:
			current = target
		elif state == STATE_ACTIVE:
			current = int(_active[quest_id][objective.id].current)
		objectives[objective.id] = {"current": current, "target": target}
		ratio += float(current) / target / quest.objectives.size()
	return {"quest_id": quest_id, "state": state, "ratio": ratio, "objectives": objectives}


func _describe_all(state: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for quest: Dictionary in get_data_loader().get_quests():
		if get_quest_state(quest.id) != state:
			continue
		var entry: Dictionary = quest.duplicate(true)
		var progress: Dictionary = get_quest_progress(quest.id)
		entry.state = state
		entry.ratio = progress.ratio
		for objective: Dictionary in entry.objectives:
			objective.merge(progress.objectives[objective.id])
			objective.label_key = "%s_OBJ_%s" % [quest.name_key, objective.id.to_upper()]
		result.append(entry)
	return result


# --- Commande --------------------------------------------------------------------

func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	if cmd_type != CommandTypes.CMD_ACCEPT_QUEST:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)
	if get_data_loader().get_quest(payload.quest_id).is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	match get_quest_state(payload.quest_id):
		STATE_ACTIVE, STATE_COMPLETED:
			return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
		STATE_LOCKED:
			return CommandTypes.make_result(false, GameConstants.ERR_PREREQ_MISSING)
	var revision: int = _accept(payload.quest_id)
	return CommandTypes.make_result(true, GameConstants.OK, {"quest_id": payload.quest_id}, revision)


# --- Progression (serveur) ---------------------------------------------------------

## Une récompense versée pendant un signal d'EconomySystem ferait arriver les
## nouvelles valeurs avant les anciennes : _complete() la diffère dans ce cas.
func _on_cash_changed(_balance: float, delta: float, reason: String) -> void:
	if delta > 0.0 and reason in REVENUE_REASONS:
		_is_in_economy_signal = true
		_advance(TYPE_EARN, "", delta)
		_is_in_economy_signal = false


func _on_debt_changed(remaining: float, _paid: float) -> void:
	var starting: float = get_data_loader().get_economy_balance().get("starting_debt", 0.0)
	_is_in_economy_signal = true
	_reach(TYPE_DEBT, starting - remaining)
	_is_in_economy_signal = false


func _on_reputation_changed(value: float, _delta: float, _reason: String) -> void:
	_is_in_economy_signal = true
	_reach(TYPE_REPUTATION, value)
	_is_in_economy_signal = false


## Ajoute "amount" aux objectifs de ce type. Avec "unique_id", le même client ou
## le même habitant ne compte qu'une fois.
func _advance(type: String, target_id: String, amount: float = 1.0, unique_id: String = "") -> void:
	if not _is_authority():
		return
	for quest: Dictionary in _get_open_quests():
		for objective: Dictionary in quest.objectives:
			if objective.type != type or objective.get("target_id", "") not in ["", target_id]:
				continue
			var was_active: bool = _active.has(quest.id)
			if not was_active and not _completed.has(quest.id):
				_accept(quest.id)
			if not _active.has(quest.id):
				break
			var record: Dictionary = _active[quest.id][objective.id].duplicate(true)
			var is_counted: bool = not was_active and type in DERIVED_TYPES and record.current > 0.0
			if is_counted or record.current >= objective.count or (unique_id != "" and record.ids.has(unique_id)):
				continue
			if unique_id != "":
				record.ids.append(unique_id)
			record.current = minf(record.current + amount, objective.count)
			_set_record(quest.id, objective.id, record)


## Porte les objectifs de ce type à "value", sans jamais reculer.
func _reach(type: String, value: float) -> void:
	if not _is_authority():
		return
	for quest: Dictionary in _get_open_quests():
		for objective: Dictionary in quest.objectives:
			if objective.type != type:
				continue
			# La réputation bouge à chaque client : elle ne suffit pas à accepter.
			if not _active.has(quest.id) and not _completed.has(quest.id) and type != TYPE_REPUTATION and value > 0.0:
				_accept(quest.id)
			if not _active.has(quest.id):
				break
			var record: Dictionary = _active[quest.id][objective.id].duplicate(true)
			var reached: float = minf(value, objective.count)
			if reached > record.current:
				record.current = reached
				_set_record(quest.id, objective.id, record)


func _set_record(quest_id: String, objective_id: String, record: Dictionary) -> void:
	_commit({"progress": {quest_id: {objective_id: record}}})
	_complete_if_done(quest_id)


func _accept(quest_id: String) -> int:
	var records: Dictionary = _make_records(get_data_loader().get_quest(quest_id), true)
	var revision: int = _commit({"accepted": [quest_id], "progress": {quest_id: records}})
	_complete_if_done(quest_id)
	return revision


func _complete_if_done(quest_id: String) -> void:
	if not _active.has(quest_id):
		return
	var quest: Dictionary = get_data_loader().get_quest(quest_id)
	for objective: Dictionary in quest.objectives:
		if _active[quest_id][objective.id].current < objective.count:
			return
	_commit({"completed": [quest_id]})
	if _is_in_economy_signal:
		_grant_rewards.call_deferred(quest_id)
	else:
		_grant_rewards(quest_id)
	for follow_up: Dictionary in get_data_loader().get_quests():
		if follow_up.prerequisites.has(quest_id) and get_quest_state(follow_up.id) == STATE_AVAILABLE:
			_commit({"available": [follow_up.id]})
			if _is_already_started(follow_up):
				_accept(follow_up.id)


func _grant_rewards(quest_id: String) -> void:
	var economy: SimSystem = _get_system("economy")
	if economy == null:
		return
	var rewards: Dictionary = get_data_loader().get_quest(quest_id).rewards
	if rewards.get("cash", 0.0) > 0.0:
		economy.call("credit", rewards.cash, "quest", {"quest_id": quest_id, "tx_id": "quest_" + quest_id})
	if rewards.get("reputation", 0.0) != 0.0:
		economy.call("change_reputation", rewards.reputation, "quest")


func _is_already_started(quest: Dictionary) -> bool:
	return quest.objectives.any(func(objective: Dictionary) -> bool:
		return objective.type != TYPE_REPUTATION and _get_known_record(objective).current > 0.0)


## Missions actives ou disponibles.
func _get_open_quests() -> Array[Dictionary]:
	return get_data_loader().get_quests().filter(_is_open)


func _is_open(quest: Dictionary) -> bool:
	return not quest.is_empty() and not _completed.has(quest.id) \
		and (_active.has(quest.id) or quest.prerequisites.all(is_completed))


func _make_records(quest: Dictionary, with_known: bool) -> Dictionary:
	var records: Dictionary = {}
	for objective: Dictionary in quest.objectives:
		records[objective.id] = _get_known_record(objective) if with_known else {"current": 0.0, "ids": []}
	return records


## Ce que l'état du monde prouve déjà pour cet objectif.
func _get_known_record(objective: Dictionary) -> Dictionary:
	var target_id: String = objective.get("target_id", "")
	var ids: Array = []
	var value: float = 0.0
	match objective.type:
		TYPE_UPGRADE:
			var upgrades: SimSystem = _get_system("upgrades")
			if upgrades != null:
				for upgrade: Dictionary in get_data_loader().get_all_upgrades():
					if target_id in ["", upgrade.id] and upgrades.call("has_upgrade", upgrade.id):
						value += 1.0
		TYPE_HIRE:
			var employees: SimSystem = _get_system("employees")
			if employees != null:
				for employee: Dictionary in employees.call("get_employees"):
					if target_id in ["", employee.get("role", "")]:
						value += 1.0
		TYPE_TALK, TYPE_LETTER:
			var narrative: SimSystem = _get_system("narrative")
			if narrative != null:
				ids = narrative.call("get_met_villagers" if objective.type == TYPE_TALK else "get_read_letters")
				ids = Array(ids, TYPE_NIL, "", null).filter(func(id: String) -> bool: return target_id in ["", id])
				value = ids.size()
		TYPE_REPUTATION, TYPE_DEBT:
			var economy: SimSystem = _get_system("economy")
			if economy != null and objective.type == TYPE_REPUTATION:
				value = economy.call("get_reputation")
			elif economy != null:
				value = get_data_loader().get_economy_balance().starting_debt - economy.call("get_debt")
	return {"current": minf(value, objective.count), "ids": ids}


# --- État partagé --------------------------------------------------------------------

func _commit(delta: Dictionary) -> int:
	var revision: int = publish_delta(delta)
	apply_delta(delta)
	return revision


func apply_delta(delta: Dictionary) -> void:
	for quest_id: String in delta.get("accepted", []):
		if not _active.has(quest_id):
			_active[quest_id] = _make_records(get_data_loader().get_quest(quest_id), false)
	for quest_id: String in delta.get("progress", {}):
		_active[quest_id].merge(delta.progress[quest_id].duplicate(true), true)
	for quest_id: String in delta.get("completed", []):
		_active.erase(quest_id)
		if not _completed.has(quest_id):
			_completed.append(quest_id)
	_notify(delta)


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	for quest_id: String in delta.get("available", []):
		bus.quest_available.emit(quest_id)
	for quest_id: String in delta.get("accepted", []):
		bus.quest_accepted.emit(quest_id)
	for quest_id: String in delta.get("progress", {}):
		for objective: Dictionary in get_data_loader().get_quest(quest_id).objectives:
			var record: Dictionary = delta.progress[quest_id].get(objective.id, {})
			if record.get("current", 0.0) > 0.0:
				bus.quest_progressed.emit(quest_id, objective.id, int(record.current), int(objective.count))
	for quest_id: String in delta.get("completed", []):
		bus.quest_completed.emit(quest_id, get_data_loader().get_quest(quest_id).rewards.duplicate())


func to_save_dict() -> Dictionary:
	return {"active": _active, "completed": _completed}.duplicate(true)


func from_save_dict(data: Dictionary) -> void:
	setup()
	_must_announce = false
	for quest_id: String in data.get("completed", []):
		_active.erase(quest_id)
		_completed.append(quest_id)
	for quest_id: String in data.get("active", {}):
		var quest: Dictionary = get_data_loader().get_quest(quest_id)
		if quest.is_empty() or _completed.has(quest_id):
			continue
		_active[quest_id] = _make_records(quest, false)
		for objective: Dictionary in quest.objectives:
			var saved: Dictionary = data.active[quest_id].get(objective.id, {})
			_active[quest_id][objective.id] = {
				"current": clampf(saved.get("current", 0.0), 0.0, objective.count),
				"ids": saved.get("ids", []).duplicate(),
			}


# --- Outils ----------------------------------------------------------------------------

func _is_authority() -> bool:
	return root == null or root.is_authority()


func _get_system(system_id: String) -> SimSystem:
	return root.get_system(system_id) if root != null else null
