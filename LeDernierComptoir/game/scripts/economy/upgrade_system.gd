class_name UpgradeSystem
extends SimSystem

var _catalog: Node
var _owned: Array[String] = []
var _modifiers: Dictionary = {}


func _data() -> Node:
	if _catalog == null:
		_catalog = get_data_loader()
	return _catalog


func get_system_id() -> String:
	return "upgrades"


func get_handled_commands() -> Array[String]:
	return [CommandTypes.CMD_BUY_UPGRADE]


func setup() -> void:
	_catalog = get_data_loader()
	_owned.clear()
	_merge_effects()


func has_upgrade(upgrade_id: String) -> bool:
	return upgrade_id in _owned


func get_owned_upgrades() -> Array[String]:
	return _owned.duplicate()


func get_modifier(key: String, default_value: float = 1.0) -> float:
	return float(_modifiers.get(key, default_value))


func has_flag(key: String) -> bool:
	return _modifiers.get(key) is bool and _modifiers[key]


func get_all_modifiers() -> Dictionary:
	return _modifiers.duplicate()


func _merge_effects() -> void:
	_modifiers = {}
	var catalog: Node = _data()
	# Repartir des effets bruts, jamais d'un résultat déjà plafonné.
	for upgrade: Dictionary in catalog.get_all_upgrades():
		var owned: bool = has_upgrade(upgrade.id)
		for key: String in upgrade.effects:
			var value: Variant = upgrade.effects[key]
			if key.ends_with("_mult"):
				_modifiers[key] = get_modifier(key) * (float(value) if owned else 1.0)
			elif key.ends_with("_bonus"):
				_modifiers[key] = get_modifier(key, 0.0) + (float(value) if owned else 0.0)
			elif key.begins_with("unlock_") or key.begins_with("auto_"):
				_modifiers[key] = has_flag(key) or (owned and bool(value))
			elif key.begins_with("visual_tier_") or key == "tray_capacity":
				_modifiers[key] = maxi(int(get_modifier(key)), int(value) if owned else 1)
	var caps: Dictionary = catalog.get_economy_balance().modifier_caps
	for key: String in _modifiers:
		if key.ends_with("_mult"):
			_modifiers[key] = clampf(_modifiers[key], caps.get(key + "_min", -INF), caps.get(key + "_max", INF))


func can_buy_upgrade(upgrade_id: String) -> Dictionary:
	var upgrade: Dictionary = _data().get_upgrade(upgrade_id)
	if upgrade.is_empty():
		return CommandTypes.make_result(false, GameConstants.ERR_NOT_FOUND)
	if has_upgrade(upgrade_id):
		return CommandTypes.make_result(false, GameConstants.ERR_ALREADY_DONE)
	for required: String in upgrade.prerequisites:
		if not has_upgrade(required):
			return CommandTypes.make_result(false, GameConstants.ERR_PREREQ_MISSING, {"upgrade_id": required})
	var economy: EconomySystem = root.get_system("economy") as EconomySystem
	if economy == null:
		return CommandTypes.make_result(false, GameConstants.ERR_WRONG_STATE)
	if not economy.can_afford(upgrade.cost):
		return CommandTypes.make_result(false, GameConstants.ERR_INSUFFICIENT_FUNDS)
	return CommandTypes.make_result(true, GameConstants.OK, {"upgrade_id": upgrade_id, "effects": upgrade.effects.duplicate(true)})


func handle_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary:
	if cmd_type != CommandTypes.CMD_BUY_UPGRADE:
		return CommandTypes.make_result(false, GameConstants.ERR_INVALID_CMD)
	if not root.is_authority():
		return CommandTypes.make_result(false, GameConstants.ERR_UNAUTHORIZED)
	var check: Dictionary = CommandTypes.validate_payload(cmd_type, payload)
	if not check.ok:
		return check
	check = can_buy_upgrade(payload.upgrade_id)
	if not check.ok:
		return check
	var economy: EconomySystem = root.get_system("economy") as EconomySystem
	var payment: Dictionary = economy.debit(_data().get_upgrade(payload.upgrade_id).cost, "upgrade", payload)
	if not payment.ok:
		return payment
	var previous: Dictionary = _modifiers
	_owned.append(payload.upgrade_id)
	_merge_effects()
	var delta: Dictionary = {"owned": get_owned_upgrades(), "upgrade_id": payload.upgrade_id, "peer_id": peer_id}
	check.revision = publish_delta(delta)
	_notify(delta, previous)
	return check


func _notify(delta: Dictionary, previous: Dictionary) -> void:
	var bus: Node = get_event_bus()
	if bus == null:
		return
	bus.upgrade_purchased.emit(delta.upgrade_id, delta.peer_id)
	bus.modifiers_changed.emit(get_all_modifiers())
	for key: String in _modifiers:
		if key.begins_with("visual_tier_") and previous.get(key, 1) != _modifiers[key]:
			bus.visual_tier_changed.emit(key.trim_prefix("visual_tier_"), _modifiers[key])
		elif key in ["unlock_terrace", "unlock_backroom"] and has_flag(key) and not previous.get(key, false):
			bus.room_unlocked.emit(key.trim_prefix("unlock_"))


func to_save_dict() -> Dictionary:
	return {"owned": get_owned_upgrades()}


func from_save_dict(data: Dictionary) -> void:
	_owned.clear()
	for id: String in data.get("owned", []):
		if not has_upgrade(id) and not _data().get_upgrade(id).is_empty():
			_owned.append(id)
	_merge_effects()


func apply_delta(delta: Dictionary) -> void:
	var previous: Dictionary = _modifiers
	from_save_dict(delta)
	_notify(delta, previous)
