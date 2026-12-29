class_name NarrativeSystem
extends SimSystem
## Relations, dialogues, lettres de Marcel et chapitres.
##
## Le serveur publie chaque delta puis l'applique avec le même code que les
## clients (_commit). Les dialogues en cours ne sont pas sauvegardés.
##
## Clés acceptées dans "conditions" (dialogues) et "unlock" (lettres), toutes
## cumulatives : once, min_day, max_day, min_relationship et max_relationship
## (avec le personnage qui parle), relationship {id: minimum}, min_reputation,
## max_reputation, min_cash, max_cash, debt_paid, upgrade, flags, not_flags,
## letters_read, any [conditions] (une seule suffit).
## Chaque réponse choisie pose le drapeau "<dialogue_id>.<choice_id>".

const FLAG_VASSEUR_DEFEATED: String = "vasseur_defeated"
const DEFAULT_RELATIONSHIP: float = 30.0
const MAX_RELATIONSHIP: float = 100.0
## Gain d'une visite parfaite, perte d'une visite ratée.
const VISIT_RELATIONSHIP: float = 2.0
## Un habitant abandonné en pleine phrase redevient disponible pour les autres.
const IDLE_RELEASE_SEC: float = 60.0
const STORY_CHECK_SEC: float = 1.0
## Rembourser fait aussi avancer l'histoire : rang, dans "debt_milestones", de
## la tranche qui ouvre le deuxième chapitre, puis le troisième.
const CHAPTER_MILESTONES: Array[int] = [0, 2]

var _relationships: Dictionary[String, float] = {}
var _unlocked: Array[String] = []
var _read: Array[String] = []
var _chapter_id: String = ""
var _flags: Dictionary[String, bool] = {}
## dialogue_id -> dernier jour où une réponse a été donnée.
var _seen: Dictionary[String, int] = {}
## peer_id -> {step, peer_id, dialogue_id, speaker_id, node_id, is_rewarded}
var _active: Dictionary[int, Dictionary] = {}

# Serveur seulement.
var _touched: Dictionary[int, float] = {}
var _visitors: Dictionary[String, String] = {}
var _clock: float = 0.0
var _next_check: float = 0.0
var _last_day: int = 1
var _must_announce: bool = false


func get_system_id() -> String:
	return "narrative"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_START_DIALOGUE, CommandTypes.CMD_DIALOGUE_CHOICE,
		CommandTypes.CMD_READ_LETTER]


func _ready() -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	bus.day_started.connect(_on_day_started)
	bus.debt_changed.connect(func(_remaining: float, _paid: float) -> void: _refresh_story())
	bus.quest_completed.connect(func(_id: String, _rewards: Dictionary) -> void: _refresh_story())
	bus.upgrade_purchased.connect(func(_id: String, _peer: int) -> void: _refresh_story())
	bus.customer_spawned.connect(_on_customer_spawned)
	bus.customer_left.connect(_on_customer_left)
	bus.peer_left.connect(func(peer_id: int, _reason: String) -> void:
		if _is_authority():
			_end_dialogue(peer_id))


func setup() -> void:
	_relationships.clear()
	_unlocked.clear()
	_read.clear()
	_flags.clear()
	_seen.clear()
	_active.clear()
	_touched.clear()
	_visitors.clear()
	_clock = 0.0
	_next_check = 0.0
	_last_day = 1
	for villager: Dictionary in get_data_loader().get_villagers():
		_relationships[villager.id] = float(villager.get("relationship_start", DEFAULT_RELATIONSHIP))
	for letter: Dictionary in get_data_loader().get_letters():
		var unlock: Dictionary = letter.get("unlock", {})
		if unlock.is_empty() or (unlock.size() == 1 and unlock.get("min_day", INF) <= 1.0):
			_unlocked.append(letter.id)
	var chapters: Array[String] = _get_chapters()
	_chapter_id = chapters[0] if not chapters.is_empty() else ""
	# setup() sert aussi au chargement : rien n'est annoncé avant le premier tick.
	_must_announce = true


func tick(delta: float) -> void:
	_clock += delta
	if _clock >= _next_check:
		_next_check = _clock + STORY_CHECK_SEC
		_refresh_story()


# --- Lecture -------------------------------------------------------------------

func get_relationship(villager_id: String) -> float:
	return _relationships.get(villager_id, DEFAULT_RELATIONSHIP)


func get_all_relationships() -> Dictionary:
	return _relationships.duplicate()


## Identifiants, dans l'ordre d'arrivée.
func get_unlocked_letters() -> Array[String]:
	return _unlocked.duplicate()


func get_read_letters() -> Array[String]:
	return _read.duplicate()


func get_chapter_id() -> String:
	return _chapter_id


func has_flag(flag: String) -> bool:
	return _flags.get(flag, false)


## Habitants à qui l'équipe a déjà répondu au moins une fois.
func get_met_villagers() -> Array[String]:
	var met: Array[String] = []
	for dialogue_id: String in _seen:
		var speaker: String = get_data_loader().get_dialogue(dialogue_id).get("speaker_id", "")
		if speaker != "" and not met.has(speaker):
			met.append(speaker)
	return met


## {dialogue_id, speaker_id, node_id, node}, ou {} si ce joueur ne parle à personne.
func get_active_dialogue(peer_id: int) -> Dictionary:
	if not _active.has(peer_id):
		return {}
	var current: Dictionary = _active[peer_id]
	var dialogue: Dictionary = get_data_loader().get_dialogue(current.dialogue_id)
	return {
		"dialogue_id": current.dialogue_id, "speaker_id": current.speaker_id,
		"node_id": current.node_id, "node": _find(dialogue.get("nodes", []), current.node_id),
	}


## Dialogue que l'habitant proposerait maintenant, {} s'il n'a rien à dire.
## Les scènes uniques passent d'abord, dans l'ordre du fichier ; ensuite, la
## conversation courante entendue il y a le plus longtemps.
func get_available_dialogue_for(villager_id: String) -> Dictionary:
	var routine: Dictionary = {}
	for dialogue: Dictionary in get_data_loader().get_dialogues():
		if dialogue.speaker_id != villager_id or not _is_eligible(dialogue):
			continue
		if dialogue.get("conditions", {}).get("once", false):
			return dialogue
		if routine.is_empty() or _seen.get(dialogue.id, 0) < _seen.get(routine.id, 0):
			routine = dialogue
	return routine


# --- Effets partagés avec GameEventSystem --------------------------------------

static func can_afford_effects(sim: SimulationRoot, effects: Dictionary) -> bool:
	var cost: float = -float(effects.get("cash", 0.0))
	var economy: SimSystem = sim.get_system("economy") if sim != null else null
	return cost <= 0.0 or economy == null or economy.call("can_afford", cost)


## Applique cash, reputation, satisfaction et relationship. Renvoie le bilan
## complet, au format de game_event_resolved. À n'appeler que sur le serveur.
static func apply_effects(
	sim: SimulationRoot, effects: Dictionary, reason: String, context: Dictionary
) -> Dictionary:
	var outcome: Dictionary = {
		"cash": GameConstants.round_money(effects.get("cash", 0.0)),
		"reputation": float(effects.get("reputation", 0.0)),
		"satisfaction": float(effects.get("satisfaction", 0.0)),
		"relationship": effects.get("relationship", {}).duplicate(),
	}
	if sim == null:
		return outcome
	var economy: SimSystem = sim.get_system("economy")
	if economy != null:
		if outcome.cash > 0.0:
			economy.call("credit", outcome.cash, "event", context)
		elif outcome.cash < 0.0:
			economy.call("debit", -outcome.cash, "event", context)
		if outcome.reputation != 0.0:
			economy.call("change_reputation", outcome.reputation, reason)
	var customers: SimSystem = sim.get_system("customers")
	if outcome.satisfaction != 0.0 and customers != null and customers.has_method("change_satisfaction"):
		customers.call("change_satisfaction", outcome.satisfaction)
	var narrative: SimSystem = sim.get_system("narrative")
	if narrative != null:
		for villager_id: String in outcome.relationship:
			narrative.call("change_relationship", villager_id, float(outcome.relationship[villager_id]))
	return outcome


# --- Commandes -----------------------------------------------------------------

func handle_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if not _is_authority():
		return _fail(GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	match cmd_type:
		CommandTypes.CMD_START_DIALOGUE:
			return _start_dialogue(peer_id, payload.villager_id, payload.get("dialogue_id", ""))
		CommandTypes.CMD_DIALOGUE_CHOICE:
			return _choose(peer_id, payload.dialogue_id, payload.node_id, payload.choice_id)
		CommandTypes.CMD_READ_LETTER:
			return _read_letter(peer_id, payload.letter_id)
	return _fail(GameConstants.ERR_INVALID_CMD)


func _start_dialogue(peer_id: int, villager_id: String, dialogue_id: String) -> Dictionary:
	if not _relationships.has(villager_id):
		return _fail(GameConstants.ERR_NOT_FOUND)
	var current: Dictionary = _active.get(peer_id, {})
	if current.get("speaker_id", "") == villager_id and dialogue_id in ["", current.get("dialogue_id")]:
		# Fenêtre fermée par mégarde : reprendre à la même réplique.
		return _open_dialogue(current.merged({"step": "start"}, true))
	var dialogue: Dictionary = {}
	if dialogue_id != "":
		dialogue = get_data_loader().get_dialogue(dialogue_id)
		if dialogue.get("speaker_id", "") != villager_id:
			return _fail(GameConstants.ERR_NOT_FOUND)
		if not _is_eligible(dialogue):
			return _fail(GameConstants.ERR_WRONG_STATE)
	else:
		dialogue = get_available_dialogue_for(villager_id)
		if dialogue.is_empty():
			return _fail(GameConstants.ERR_WRONG_STATE)
	var idle_peer: int = 0
	for other: int in _active:
		if other != peer_id and _active[other].speaker_id == villager_id:
			if _clock - _touched.get(other, 0.0) < IDLE_RELEASE_SEC:
				return _fail(GameConstants.ERR_LOCKED)
			idle_peer = other
	_end_dialogue(idle_peer)
	_end_dialogue(peer_id)
	return _open_dialogue({
		"step": "start", "peer_id": peer_id, "dialogue_id": dialogue.id,
		"speaker_id": villager_id, "node_id": dialogue.nodes[0].id,
		# Une conversation courante ne rapporte qu'une fois par jour.
		"is_rewarded": _seen.get(dialogue.id, 0) != _get_day(),
	})


func _open_dialogue(state: Dictionary) -> Dictionary:
	_touched[state.peer_id] = _clock
	var revision: int = _commit({"dialogue": state})
	return CommandTypes.make_result(true, GameConstants.OK,
		{"dialogue_id": state.dialogue_id, "node_id": state.node_id}, revision)


func _choose(peer_id: int, dialogue_id: String, node_id: String, choice_id: String) -> Dictionary:
	var current: Dictionary = _active.get(peer_id, {})
	if current.get("dialogue_id") != dialogue_id or current.get("node_id") != node_id:
		return _fail(GameConstants.ERR_WRONG_STATE)
	var dialogue: Dictionary = get_data_loader().get_dialogue(dialogue_id)
	var node: Dictionary = _find(dialogue.get("nodes", []), node_id)
	var choice: Dictionary = _find(node.get("choices", []), choice_id)
	if choice.is_empty():
		return _fail(GameConstants.ERR_NOT_FOUND)
	var effects: Dictionary = choice.get("effects", {}) if current.is_rewarded else {}
	if not can_afford_effects(root, effects):
		return _fail(GameConstants.ERR_INSUFFICIENT_FUNDS)
	_touched[peer_id] = _clock
	apply_effects(root, effects, "dialogue", {"dialogue_id": dialogue_id, "choice_id": choice_id})
	var next: String = choice.get("next", "")
	var state: Dictionary = current.duplicate()
	state.step = "end" if next == "" else "node"
	if next != "":
		state.node_id = next
	var revision: int = _commit({
		"dialogue": state,
		"seen": {dialogue_id: _get_day()},
		"flags": {"%s.%s" % [dialogue_id, choice_id]: true},
	})
	_refresh_story()
	return CommandTypes.make_result(true, GameConstants.OK, {"next": next}, revision)


func _end_dialogue(peer_id: int) -> void:
	if _active.has(peer_id):
		_commit({"dialogue": _active[peer_id].merged({"step": "end"}, true)})
		_touched.erase(peer_id)


func _read_letter(peer_id: int, letter_id: String) -> Dictionary:
	if get_data_loader().get_letter(letter_id).is_empty():
		return _fail(GameConstants.ERR_NOT_FOUND)
	if not _unlocked.has(letter_id):
		return _fail(GameConstants.ERR_PREREQ_MISSING)
	if _read.has(letter_id):
		return CommandTypes.make_result(true, GameConstants.OK, {"letter_id": letter_id})
	var revision: int = _commit({"read": [letter_id], "peer_id": peer_id})
	_refresh_story()
	return CommandTypes.make_result(true, GameConstants.OK, {"letter_id": letter_id}, revision)


func change_relationship(villager_id: String, delta: float) -> void:
	if not _is_authority() or not is_finite(delta) or not _relationships.has(villager_id):
		return
	var previous: float = _relationships[villager_id]
	var value: float = clampf(previous + delta, 0.0, MAX_RELATIONSHIP)
	if value != previous:
		_commit({"relationships": {villager_id: value}, "change": value - previous})
		_refresh_story()


# --- Réactions du serveur --------------------------------------------------------

func _on_day_started(day: int) -> void:
	if _is_authority():
		_last_day = day
		_refresh_story()


func _on_customer_spawned(customer: Dictionary) -> void:
	if _is_authority() and _relationships.has(customer.get("profile_id", "")):
		_visitors[customer.customer_id] = customer.profile_id


## Un habitué bien servi s'attache au bar, un habitué oublié s'en souvient.
func _on_customer_left(customer_id: String, reason: String, satisfaction: float) -> void:
	if not _is_authority() or not _visitors.has(customer_id):
		return
	var villager_id: String = _visitors[customer_id]
	_visitors.erase(customer_id)
	if reason == "done":
		var score: float = clampf((satisfaction - 50.0) / 50.0, -1.0, 1.0)
		change_relationship(villager_id, snappedf(score * VISIT_RELATIONSHIP, 0.1))
	elif reason == "angry":
		change_relationship(villager_id, -VISIT_RELATIONSHIP)


## Ouvre les lettres et les chapitres dont les conditions sont remplies.
func _refresh_story() -> void:
	if not _is_authority() or _relationships.is_empty():
		return
	if _must_announce:
		_must_announce = false
		_commit({"chapter_id": _chapter_id, "unlocked": _unlocked.duplicate()})
	var delta: Dictionary = {}
	var economy: SimSystem = _get_system("economy")
	if economy != null and economy.call("get_debt") <= 0.0 and not has_flag(FLAG_VASSEUR_DEFEATED):
		delta.flags = {FLAG_VASSEUR_DEFEATED: true}
	var letters: Array[String] = []
	for letter: Dictionary in get_data_loader().get_letters():
		if not _unlocked.has(letter.id) and _matches(letter.get("unlock", {}), ""):
			letters.append(letter.id)
	if not letters.is_empty():
		delta.unlocked = letters
	var chapter: String = _get_due_chapter()
	if chapter != _chapter_id:
		delta.chapter_id = chapter
	if not delta.is_empty():
		_commit(delta)


## Un chapitre s'ouvre quand les missions du précédent sont finies, ou quand la
## dette recule assez : on peut ignorer les missions sans bloquer l'histoire.
func _get_due_chapter() -> String:
	var chapters: Array[String] = _get_chapters()
	if chapters.is_empty():
		return _chapter_id
	var unfinished: Dictionary[String, bool] = {}
	var quests: SimSystem = _get_system("quests")
	for quest: Dictionary in get_data_loader().get_quests():
		if quests == null or not quests.call("is_completed", quest.id):
			unfinished[quest.get("chapter_id", "")] = true
	var due: int = maxi(0, chapters.find(_chapter_id))
	while due < chapters.size() - 1 and not unfinished.has(chapters[due]):
		due += 1
	var milestones: Array = get_data_loader().get_economy_balance().get("debt_milestones", [])
	for index: int in CHAPTER_MILESTONES.size():
		var rank: int = CHAPTER_MILESTONES[index]
		if rank < milestones.size() and _get_debt_paid() >= milestones[rank]:
			due = maxi(due, mini(index + 1, chapters.size() - 1))
	return chapters[due]


func _get_chapters() -> Array[String]:
	var chapters: Array[String] = []
	for quest: Dictionary in get_data_loader().get_quests():
		var chapter: String = quest.get("chapter_id", "")
		if chapter != "" and not chapters.has(chapter):
			chapters.append(chapter)
	return chapters


# --- Conditions ------------------------------------------------------------------

func _is_eligible(dialogue: Dictionary) -> bool:
	var conditions: Dictionary = dialogue.get("conditions", {})
	if conditions.get("once", false) and _seen.has(dialogue.id):
		return false
	return _matches(conditions, dialogue.speaker_id)


func _matches(conditions: Dictionary, speaker_id: String) -> bool:
	for key: String in conditions:
		if not _is_met(key, conditions[key], speaker_id):
			return false
	return true


func _is_met(key: String, expected: Variant, speaker_id: String) -> bool:
	match key:
		"once":
			return true
		"min_day":
			return _get_day() >= expected
		"max_day":
			return _get_day() <= expected
		"min_relationship":
			return get_relationship(speaker_id) >= expected
		"max_relationship":
			return get_relationship(speaker_id) <= expected
		"relationship":
			return expected.keys().all(func(id: String) -> bool: return get_relationship(id) >= expected[id])
		"min_reputation":
			return _ask_economy("get_reputation") >= expected
		"max_reputation":
			return _ask_economy("get_reputation") <= expected
		"min_cash":
			return _ask_economy("get_cash") >= expected
		"max_cash":
			return _ask_economy("get_cash") <= expected
		"debt_paid":
			return _get_debt_paid() >= expected
		"upgrade":
			var upgrades: SimSystem = _get_system("upgrades")
			return upgrades != null and upgrades.call("has_upgrade", expected)
		"flags":
			return expected.all(has_flag)
		"not_flags":
			return not expected.any(has_flag)
		"letters_read":
			return expected.all(func(id: String) -> bool: return _read.has(id))
		"any":
			return expected.any(func(option: Dictionary) -> bool: return _matches(option, speaker_id))
	get_logger().error("narrative", "Unknown condition", {"key": key})
	return false


func _ask_economy(getter: String) -> float:
	var economy: SimSystem = _get_system("economy")
	return economy.call(getter) if economy != null else 0.0


func _get_debt_paid() -> float:
	if _get_system("economy") == null:
		return 0.0
	return get_data_loader().get_economy_balance().get("starting_debt", 0.0) - _ask_economy("get_debt")


func _get_day() -> int:
	var cycle: SimSystem = _get_system("day_cycle")
	return maxi(_last_day, cycle.call("get_day")) if cycle != null else _last_day


# --- État partagé ------------------------------------------------------------------

func _commit(delta: Dictionary) -> int:
	var revision: int = publish_delta(delta)
	apply_delta(delta)
	return revision


func apply_delta(delta: Dictionary) -> void:
	_relationships.merge(delta.get("relationships", {}), true)
	_flags.merge(delta.get("flags", {}), true)
	_seen.merge(delta.get("seen", {}), true)
	_chapter_id = delta.get("chapter_id", _chapter_id)
	for id: String in delta.get("unlocked", []):
		if not _unlocked.has(id):
			_unlocked.append(id)
	for id: String in delta.get("read", []):
		if not _read.has(id):
			_read.append(id)
	var dialogue: Dictionary = delta.get("dialogue", {})
	if not dialogue.is_empty():
		if dialogue.step == "end":
			_active.erase(dialogue.peer_id)
		else:
			_active[dialogue.peer_id] = dialogue.duplicate()
	_notify(delta)


func _notify(delta: Dictionary) -> void:
	var bus: Node = get_event_bus()
	if delta.has("chapter_id"):
		bus.chapter_started.emit(delta.chapter_id)
	for id: String in delta.get("relationships", {}):
		bus.relationship_changed.emit(id, delta.relationships[id], delta.change)
	for id: String in delta.get("unlocked", []):
		bus.letter_unlocked.emit(id)
	for id: String in delta.get("read", []):
		bus.letter_read.emit(id, delta.peer_id)
	var dialogue: Dictionary = delta.get("dialogue", {})
	match dialogue.get("step", ""):
		"start":
			bus.dialogue_started.emit(dialogue.dialogue_id, dialogue.speaker_id, dialogue.peer_id)
			bus.dialogue_node_changed.emit(dialogue.dialogue_id, dialogue.node_id, dialogue.peer_id)
		"node":
			bus.dialogue_node_changed.emit(dialogue.dialogue_id, dialogue.node_id, dialogue.peer_id)
		"end":
			bus.dialogue_ended.emit(dialogue.dialogue_id, dialogue.peer_id)


func to_save_dict() -> Dictionary:
	return {
		"relationships": _relationships, "letters": {"unlocked": _unlocked, "read": _read},
		"chapter_id": _chapter_id, "flags": _flags, "seen": _seen,
	}.duplicate(true)


func from_save_dict(data: Dictionary) -> void:
	setup()
	_must_announce = false
	for id: String in data.get("relationships", {}):
		if _relationships.has(id):
			_relationships[id] = clampf(data.relationships[id], 0.0, MAX_RELATIONSHIP)
	var letters: Dictionary = data.get("letters", {})
	for id: String in letters.get("unlocked", []):
		if not _unlocked.has(id):
			_unlocked.append(id)
	_read.assign(letters.get("read", []))
	if data.get("chapter_id", "") != "":
		_chapter_id = data.chapter_id
	for flag: String in data.get("flags", {}):
		_flags[flag] = bool(data.flags[flag])
	for id: String in data.get("seen", {}):
		_seen[id] = int(data.seen[id])


# --- Outils --------------------------------------------------------------------------

func _is_authority() -> bool:
	return root == null or root.is_authority()


func _get_system(system_id: String) -> SimSystem:
	return root.get_system(system_id) if root != null else null


func _find(entries: Array, id: String) -> Dictionary:
	for entry: Dictionary in entries:
		if entry.id == id:
			return entry
	return {}


func _fail(code: String) -> Dictionary:
	return CommandTypes.make_result(false, code)
