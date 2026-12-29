class_name CashRegister
extends StationNode

@export var customer_id: String = ""
var _waiting: Array[String] = []


func _init() -> void:
	super(GameConstants.STATION_REGISTER)


func _ready() -> void:
	super()
	EventBus.customer_state_changed.connect(_on_state)
	EventBus.customer_left.connect(_on_left)
	EventBus.checkout_completed.connect(_on_paid)


func _on_state(id: String, _previous: String, state: String) -> void:
	if state == GameConstants.CUSTOMER_PAYING:
		if not _waiting.has(id):
			_waiting.append(id)
		if customer_id == "":
			customer_id = id
	else:
		_remove_customer(id)


func _on_left(id: String, _reason: String, _satisfaction: float) -> void:
	_remove_customer(id)


func _on_paid(id: String, _total: float, _tip: float, _peer: int) -> void:
	_remove_customer(id)


func _remove_customer(id: String) -> void:
	_waiting.erase(id)
	if customer_id == id:
		customer_id = "" if _waiting.is_empty() else _waiting[0]


func _actions(_held: Dictionary) -> Array[Dictionary]:
	if customer_id.is_empty():
		return [_inspect(GameConstants.PANEL_CHECKOUT)]
	return [_command("checkout", CommandTypes.CMD_CHECKOUT_CUSTOMER,
		{"customer_id": customer_id, "phase": CommandTypes.CHECKOUT_BEGIN}),
		_command("pay", CommandTypes.CMD_CHECKOUT_CUSTOMER, {"customer_id": customer_id})]
