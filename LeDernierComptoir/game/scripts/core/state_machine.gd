class_name StateMachine
extends Node
## Lightweight FSM with String states. No visual dependency: works headless.
##
## The owner calls tick(delta) itself, so the simulation stays on its own fixed
## step. Each state accepts three optional Callables:
##   enter(ctx: Dictionary) -> void
##   exit(next_state: String) -> void
##   tick(delta: float) -> void
##
## This is a Node: add it to the tree or free it explicitly.

## Emitted after the new state is current and before its enter callback.
signal state_changed(previous_state: String, new_state: String, ctx: Dictionary)

const CALLBACK_NAMES: Array[String] = ["enter", "exit", "tick"]
const MAX_CHAINED_TRANSITIONS: int = 32

## Current state id, "" until the first change_state().
var current_state: String:
	get:
		return _current_state

## Seconds ticked in the current state.
var time_in_state: float:
	get:
		return _time_in_state

var _current_state: String = ""
var _time_in_state: float = 0.0
var _states: Dictionary[String, Dictionary] = {}
var _allowed: Dictionary[String, Array] = {}
var _pending: Array[Dictionary] = []
var _is_transitioning: bool = false


## Registers a state. callbacks may hold "enter", "exit" and "tick" Callables.
func add_state(state: String, callbacks: Dictionary = {}) -> void:
	assert(state != "", "A state needs a name")
	for key: String in callbacks:
		assert(CALLBACK_NAMES.has(key), "Unknown state callback: " + key)
	_states[state] = callbacks


## Registers several states at once: {state: {enter, exit, tick}}.
func add_states(definitions: Dictionary) -> void:
	for state: String in definitions:
		var callbacks: Dictionary = definitions[state]
		add_state(state, callbacks)


## Restricts where a state can go. States without a rule can go anywhere.
func set_allowed_transitions(from_state: String, to_states: Array[String]) -> void:
	_allowed[from_state] = to_states.duplicate()


func has_state(state: String) -> bool:
	return _states.has(state)


func can_change_to(next_state: String) -> bool:
	return _can_go(_current_state, next_state)


## Moves to next_state. Returns false when the state is unknown or forbidden.
## Called from a callback, the change is checked now and applied right after
## the running transition. Entering the current state again restarts it.
func change_state(next_state: String, ctx: Dictionary = {}) -> bool:
	var origin: String = _current_state
	if not _pending.is_empty():
		origin = _pending.back()["state"]
	if not _can_go(origin, next_state):
		return false
	_pending.append({"state": next_state, "ctx": ctx})
	if _is_transitioning:
		return true
	_is_transitioning = true
	var applied: int = 0
	while not _pending.is_empty():
		applied += 1
		if applied > MAX_CHAINED_TRANSITIONS:
			push_error("StateMachine: transition loop detected around '%s'" % _current_state)
			_pending.clear()
			break
		var request: Dictionary = _pending[0]
		var target: String = request["state"]
		var target_ctx: Dictionary = request["ctx"]
		_apply_transition(target, target_ctx)
	_is_transitioning = false
	return true


## Advances the current state. Call it from the simulation tick.
func tick(delta: float) -> void:
	if _current_state == "":
		return
	_time_in_state += delta
	_call_callback(_current_state, "tick", [delta])


## Restores a saved state without running enter/exit nor emitting a signal.
func restore_state(state: String, elapsed: float = 0.0) -> bool:
	if not _states.has(state):
		return false
	_current_state = state
	_time_in_state = elapsed
	return true


func _can_go(from_state: String, to_state: String) -> bool:
	if not _states.has(to_state):
		return false
	return not _allowed.has(from_state) or _allowed[from_state].has(to_state)


func _apply_transition(next_state: String, ctx: Dictionary) -> void:
	var previous_state: String = _current_state
	if previous_state != "":
		_call_callback(previous_state, "exit", [next_state])
	_current_state = next_state
	_time_in_state = 0.0
	# Dropped only now, so a change requested by the exit callback above was
	# checked against the state being entered, not the one being left.
	_pending.remove_at(0)
	state_changed.emit(previous_state, next_state, ctx)
	_call_callback(next_state, "enter", [ctx])


func _call_callback(state: String, callback_name: String, args: Array) -> void:
	var callbacks: Dictionary = _states[state]
	if not callbacks.has(callback_name):
		return
	var callback: Callable = callbacks[callback_name]
	if callback.is_valid():
		callback.callv(args)
