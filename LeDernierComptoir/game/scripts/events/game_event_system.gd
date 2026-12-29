class_name GameEventSystem
extends SimSystem
## Événements comiques du jour : tirage, durée, choix et conséquences.
##
## Chaque journée est tirée au matin, puis chaque événement attend son heure,
## bar ouvert, un seul choix en attente à la fois. Sans réponse avant la fin,
## l'événement se referme sans autre effet (choice_id vide).
## Les autres systèmes lisent les effets d'ambiance par get_modifier() et
## has_effect() : customer_spawn_mult, patience_mult, seats_blocked…

## L'affluence survit à la réponse ; le reste cesse dès qu'on a choisi.
const LASTING_EFFECTS: Array[String] = ["customer_spawn_mult", "cleanliness_decay_mult"]
## Réponses qui remettent la station en état. Offrir des menthes ne répare rien.
const REPAIRING_CHOICES: Dictionary[String, Array] = {
	"coffee_breakdown": ["call_patrick", "hit_it"],
}
const DEFAULT_MAX_PER_DAY: int = 2

## event_id -> {event_id, day, remaining, choice_id, is_resolved}
var _active: Dictionary[String, Dictionary] = {}
## {event_id, day, choice_id}, du plus ancien au plus récent.
var _history: Array[Dictionary] = []

# Serveur seulement.
var _schedule: Array[Dictionary] = []
var _scheduled_day: int = 0
var _last_day: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func get_system_id() -> String:
	return "events"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_RESOLVE_EVENT]


func _ready() -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	bus.day_started.connect(func(day: int) -> void: _last_day = day)
	bus.day_ended.connect(func(_day: int, _report: Dictionary) -> void: _close_all())


func setup() -> void:
	_active.clear()
	_history.clear()
	_schedule.clear()
	_scheduled_day = 0
	_last_day = 1
	_rng.randomize()


func tick(delta: float) -> void:
	var cycle: SimSystem = _get_system("day_cycle")
	# Pause et vitesse de l'horloge s'appliquent aussi aux événements.
	if cycle != null and cycle.has_method("simulation_delta"):
		delta = cycle.call("simulation_delta", delta)
	if delta <= 0.0:
		return
	for event_id: String in _active.keys():
		_active[event_id].remaining -= delta
		if _active[event_id].remaining <= 0.0:
			_close(event_id)
	if cycle == null:
		return
	if cycle.call("get_day") != _scheduled_day:
		schedule_day(cycle.call("get_day"))
	if cycle.call("is_open"):
		_trigger_due(cycle.call("get_game_hour"))


# --- Lecture -------------------------------------------------------------------

## {event_id, day, remaining, choice_id, is_resolved, choices}. Un événement
## résolu reste listé tant que son affluence dure.
func get_active_events() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event_id: String in _active:
		result.append(_active[event_id].merged({"choices": _get_choices(event_id)}))
	return result


func is_event_active(event_id: String) -> bool:
	return _active.has(event_id)


func get_history() -> Array[Dictionary]:
	return _history.duplicate(true)


## Programme du jour, {event_id, hour}. Vide chez un client.
func get_schedule() -> Array[Dictionary]:
	return _schedule.duplicate(true)


## Produit des effets en cours, même usage que UpgradeSystem.get_modifier().
func get_modifier(key: String, default_value: float = 1.0) -> float:
	var value: float = default_value
	for effects: Dictionary in _get_running_effects():
		if effects.has(key):
			value *= float(effects[key])
	return value


## Valeur d'un effet qui ne se multiplie pas (seats_blocked, blocks_delivery_zone).
func get_effect(key: String, default_value: Variant = null) -> Variant:
	for effects: Dictionary in _get_running_effects():
		if effects.has(key):
			return effects[key]
	return default_value


func has_effect(key: String) -> bool:
	return get_effect(key) != null


func _get_running_effects() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event_id: String in _active:
		var effects: Dictionary = get_data_loader().get_event(event_id).effects.duplicate()
		if _active[event_id].is_resolved:
			for key: String in effects.keys():
				if key not in LASTING_EFFECTS:
					effects.erase(key)
		result.append(effects)
	return result


func _get_choices(event_id: String) -> Array:
	return get_data_loader().get_event(event_id).get("choices", []).duplicate(true)


# --- Tirage ----------------------------------------------------------------------

## Tire les événements d'une journée. Public pour les tests.
func schedule_day(day: int) -> void:
	_scheduled_day = day
	_schedule.clear()
	var pool: Array[Dictionary] = get_data_loader().get_events()
	# L'ordre du fichier ne doit pas favoriser les premiers événements.
	for index: int in range(pool.size() - 1, 0, -1):
		var other: int = _rng.randi_range(0, index)
		var swapped: Dictionary = pool[index]
		pool[index] = pool[other]
		pool[other] = swapped
	var limit: int = _get_max_per_day()
	for event: Dictionary in pool:
		if _schedule.size() >= limit:
			break
		if day >= event.min_day and _rng.randf() < event.probability_per_day:
			_schedule.append({
				"event_id": event.id,
				"hour": _rng.randf_range(event.get("hour_min", 9.0), event.get("hour_max", 18.0)),
			})
	_schedule.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.hour < b.hour)


func _get_max_per_day() -> int:
	# DataLoader n'a pas d'accès public à la racine de events.json.
	var data: Dictionary = get_data_loader().call("_get_root", "events")
	return int(data.get("max_events_per_day", DEFAULT_MAX_PER_DAY))


func _trigger_due(hour: float) -> void:
	if _schedule.is_empty() or _schedule[0].hour > hour:
		return
	if _active.values().any(func(entry: Dictionary) -> bool: return not entry.is_resolved):
		return
	trigger_event(_schedule.pop_front().event_id)


## Déclenche un événement tout de suite, sans condition de jour ni d'heure.
func trigger_event(event_id: String) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var event: Dictionary = get_data_loader().get_event(event_id)
	if event.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	if _active.has(event_id) and not _active[event_id].is_resolved:
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	var revision: int = _commit({"started": {
		"event_id": event_id, "day": _get_day(), "remaining": event.duration_sec,
		"choice_id": "", "is_resolved": false,
	}})
	var maintenance: SimSystem = _get_system("maintenance")
	if maintenance != null and event.effects.has("forces_breakdown"):
		maintenance.call("break_down", _find_station(event.effects.forces_breakdown))
	# MaintenanceSystem tient le registre des infractions et encaisse l'amende.
	if event.effects.get("triggers_inspection", false) and maintenance != null \
			and maintenance.has_method("run_compliance_inspection"):
		maintenance.call("run_compliance_inspection")
	return CommandTypes.make_result(true, GameConstants.OK, {"event_id": event_id}, revision)


# --- Résolution --------------------------------------------------------------------

func handle_command(_peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not _is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	if cmd_type != CommandTypes.CMD_RESOLVE_EVENT:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)
	return _resolve(payload.event_id, payload.choice_id)


func _resolve(event_id: String, choice_id: String) -> Dictionary:
	var event: Dictionary = get_data_loader().get_event(event_id)
	if event.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	if not _active.has(event_id) or _active[event_id].is_resolved:
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	var choice: Dictionary = {}
	for option: Dictionary in event.choices:
		if option.id == choice_id:
			choice = option
	if choice.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	if not NarrativeSystem.can_afford_effects(root, choice.effects):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_FUNDS)
	var outcome: Dictionary = NarrativeSystem.apply_effects(
		root, choice.effects, "event", {"event_id": event_id, "choice_id": choice_id})
	if choice_id in REPAIRING_CHOICES.get(event_id, []):
		_repair_station(event.effects.get("forces_breakdown", ""))
	var delta: Dictionary = {"resolved": {
		"event_id": event_id, "day": _active[event_id].day, "choice_id": choice_id, "outcome": outcome,
	}}
	if not LASTING_EFFECTS.any(func(key: String) -> bool: return event.effects.has(key)):
		delta.ended = event_id
	var revision: int = _commit(delta)
	return CommandTypes.make_result(true, GameConstants.OK, {"outcome": outcome}, revision)


## Fin de la durée : un événement sans réponse se referme sans conséquence.
func _close(event_id: String) -> void:
	var delta: Dictionary = {"ended": event_id}
	if not _active[event_id].is_resolved:
		delta.resolved = {
			"event_id": event_id, "day": _active[event_id].day, "choice_id": "",
			"outcome": NarrativeSystem.apply_effects(null, {}, "event", {}),
		}
	_commit(delta)


func _close_all() -> void:
	if _is_authority():
		for event_id: String in _active.keys():
			_close(event_id)


# --- Stations --------------------------------------------------------------------------

func _find_station(station_type: String) -> String:
	var construction: SimSystem = _get_system("construction")
	if construction != null and construction.has_method("get_station_ids"):
		var ids: Array = construction.call("get_station_ids", station_type)
		if not ids.is_empty():
			return ids[0]
	for station: Dictionary in GameConstants.DEFAULT_STATIONS:
		if station.type == station_type:
			return station.id
	return ""


## Lance la réparation sans mobiliser de joueur (peer_id 0, comme un employé).
## Elle est gratuite ici : l'effet "cash" du choix l'a déjà payée.
func _repair_station(station_type: String) -> void:
	var maintenance: SimSystem = _get_system("maintenance")
	if maintenance != null and maintenance.has_method("repair_station"):
		maintenance.call("repair_station", _find_station(station_type), 0)


# --- État partagé ----------------------------------------------------------------------

func _commit(delta: Dictionary) -> int:
	var revision: int = publish_delta(delta)
	apply_delta(delta)
	return revision


func apply_delta(delta: Dictionary) -> void:
	if delta.has("started"):
		_active[delta.started.event_id] = delta.started.duplicate()
	var resolved: Dictionary = delta.get("resolved", {})
	if not resolved.is_empty():
		_history.append({"event_id": resolved.event_id, "day": resolved.day, "choice_id": resolved.choice_id})
		if _active.has(resolved.event_id):
			_active[resolved.event_id].is_resolved = true
			_active[resolved.event_id].choice_id = resolved.choice_id
	if delta.has("ended"):
		_active.erase(delta.ended)
	_notify(delta)


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	if delta.has("started"):
		var event_id: String = delta.started.event_id
		bus.game_event_triggered.emit({"event_id": event_id, "choices": _get_choices(event_id)})
	if delta.has("resolved"):
		bus.game_event_resolved.emit(delta.resolved.event_id, delta.resolved.choice_id, delta.resolved.outcome)


func to_save_dict() -> Dictionary:
	return {
		"active": _active.values(), "history": _history,
		"schedule": _schedule, "scheduled_day": _scheduled_day,
	}.duplicate(true)


func from_save_dict(data: Dictionary) -> void:
	setup()
	_scheduled_day = int(data.get("scheduled_day", 0))
	for entry: Dictionary in data.get("active", []):
		if not get_data_loader().get_event(entry.event_id).is_empty():
			entry.day = int(entry.day)
			_active[entry.event_id] = entry
	for entry: Dictionary in data.get("history", []):
		entry.day = int(entry.day)
		_history.append(entry)
	for entry: Dictionary in data.get("schedule", []):
		if not get_data_loader().get_event(entry.event_id).is_empty():
			_schedule.append(entry)


func get_rng_state() -> Dictionary:
	return {"seed": _rng.seed, "state": _rng.state}


func restore_rng_state(state: Dictionary) -> void:
	# Changer la graine réinitialise l'état : l'ordre compte.
	if state.has("seed") and state.has("state"):
		_rng.seed = int(state.seed)
		_rng.state = int(state.state)


# --- Outils ------------------------------------------------------------------------------

func _get_day() -> int:
	var cycle: SimSystem = _get_system("day_cycle")
	return cycle.call("get_day") if cycle != null else _last_day


func _is_authority() -> bool:
	return root == null or root.is_authority()


func _get_system(system_id: String) -> SimSystem:
	return root.get_system(system_id) if root != null else null
