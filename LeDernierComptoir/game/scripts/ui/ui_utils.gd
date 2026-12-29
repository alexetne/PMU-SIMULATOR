class_name UIUtils
extends RefCounted
## Fonctions partagées pour les écrans UI : traductions, accès aux systèmes,
## persistance des commandes et formatage.

const SETTINGS_PATH: String = "user://settings.cfg"

const REBINDABLE_ACTIONS: Array[String] = [
	"move_forward", "move_back", "move_left", "move_right",
	"sprint", "crouch", "interact", "secondary_interact", "drop_item",
	"toggle_inventory", "toggle_suppliers", "toggle_construction",
	"toggle_upgrades", "toggle_dashboard", "toggle_quests",
	"toggle_employees", "rotate_left", "rotate_right", "pause_menu",
]

const PRESET_QWERTY: Dictionary[String, Array] = {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"crouch": [KEY_CTRL],
	"interact": [KEY_E],
	"secondary_interact": [KEY_F],
	"drop_item": [KEY_G],
	"toggle_inventory": [KEY_TAB, KEY_I],
	"toggle_suppliers": [KEY_B],
	"toggle_construction": [KEY_C],
	"toggle_upgrades": [KEY_U],
	"toggle_dashboard": [KEY_K],
	"toggle_quests": [KEY_J],
	"toggle_employees": [KEY_H],
	"rotate_left": [KEY_Q],
	"rotate_right": [KEY_R],
	"pause_menu": [KEY_ESCAPE],
}

const PRESET_AZERTY: Dictionary[String, Array] = {
	"move_forward": [KEY_Z, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_Q, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"crouch": [KEY_CTRL],
	"interact": [KEY_E],
	"secondary_interact": [KEY_F],
	"drop_item": [KEY_G],
	"toggle_inventory": [KEY_TAB, KEY_I],
	"toggle_suppliers": [KEY_B],
	"toggle_construction": [KEY_C],
	"toggle_upgrades": [KEY_U],
	"toggle_dashboard": [KEY_K],
	"toggle_quests": [KEY_J],
	"toggle_employees": [KEY_H],
	"rotate_left": [KEY_A],
	"rotate_right": [KEY_R],
	"pause_menu": [KEY_ESCAPE],
}


static func get_sim(node: Node) -> SimulationRoot:
	if node == null or not node.is_inside_tree():
		return null
	var router: Node = node.get_node_or_null("/root/CommandRouter")
	if router != null and router.has_method("get_simulation"):
		return router.call("get_simulation") as SimulationRoot
	return null


static func get_system(node: Node, system_id: String) -> SimSystem:
	var sim: SimulationRoot = get_sim(node)
	return sim.get_system(system_id) if sim != null else null


static func tr_key(node: Node, key: String, args: Dictionary = {}) -> String:
	if node != null and node.is_inside_tree():
		var loc: Node = node.get_node_or_null("/root/LocalizationManager")
		if loc != null and loc.has_method("translate_key"):
			return str(loc.call("translate_key", key, args))
	var text: String = str(TranslationServer.translate(key))
	return text.format(args) if not args.is_empty() else text


static func loc_entry(node: Node, entry: Dictionary, field: String = "display_name") -> String:
	if node != null and node.is_inside_tree():
		var loc: Node = node.get_node_or_null("/root/LocalizationManager")
		if loc != null and loc.has_method("localize_entry"):
			return str(loc.call("localize_entry", entry, field))
	return str(entry.get(field + "_fr", entry.get("display_name_fr", entry.get("title_fr", entry.get("id", "")))))


static func play_click(node: Node) -> void:
	if node != null and node.is_inside_tree():
		var audio: Node = node.get_node_or_null("/root/AudioManager")
		if audio != null and audio.has_method("play_ui"):
			audio.call("play_ui", "ui_click")


static func wire_button(owner: Node, btn: Button, callback: Callable) -> void:
	btn.pressed.connect(func() -> void:
		play_click(owner)
		callback.call()
	)


static func format_money(node: Node, amount: float) -> String:
	var formatted: String = "%.2f" % GameConstants.round_money(amount)
	return tr_key(node, "COMMON_AMOUNT", {"amount": formatted})


static func format_hour(game_hour: float) -> String:
	var total_minutes: int = maxi(0, roundi(game_hour * 60.0))
	return "%02d:%02d" % [total_minutes / 60, total_minutes % 60]


static func format_game_date(day: int, start_year: int = 2026) -> String:
	var epoch: int = Time.get_unix_time_from_datetime_dict({"year": start_year, "month": 1, "day": 1})
	var d: Dictionary = Time.get_date_dict_from_unix_time(epoch + maxi(0, day - 1) * 86400)
	return "%04d-%02d-%02d" % [int(d.year), int(d.month), int(d.day)]


static func submit(node: Node, cmd_type: String, payload: Dictionary = {}) -> int:
	if node == null or not node.is_inside_tree():
		return 0
	var router: Node = node.get_node_or_null("/root/CommandRouter")
	if router != null and router.has_method("submit"):
		return int(router.call("submit", cmd_type, payload))
	return 0


static func make_backdrop(parent: Control) -> ColorRect:
	var bg := ColorRect.new()
	bg.name = "Backdrop"
	bg.color = UITheme.COLOR_BACKDROP
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(bg)
	return bg


static func make_centered_panel(parent: Control, min_size: Vector2, anchor_margin: Vector2 = Vector2(0.08, 0.08)) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "Window"
	panel.anchor_left = anchor_margin.x
	panel.anchor_right = 1.0 - anchor_margin.x
	panel.anchor_top = anchor_margin.y
	panel.anchor_bottom = 1.0 - anchor_margin.y
	panel.custom_minimum_size = min_size
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	parent.add_child(panel)
	return panel


static func clear_children(container: Node) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()


# --- Controls & Gameplay Settings Persistence ---------------------------------

static func get_action_key_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "?"
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return "-"
	var ev: InputEvent = events[0]
	if ev is InputEventKey:
		var kev: InputEventKey = ev as InputEventKey
		var code: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
		return OS.get_keycode_string(code)
	return ev.as_text()


static func set_action_keys(action: String, keycodes: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	for code: Variant in keycodes:
		var ev := InputEventKey.new()
		ev.keycode = int(code) as Key
		ev.physical_keycode = int(code) as Key
		InputMap.action_add_event(action, ev)


static func apply_keyboard_preset(preset: String) -> void:
	var table: Dictionary[String, Array] = PRESET_AZERTY if preset.to_lower() == "azerty" else PRESET_QWERTY
	for action: String in table:
		set_action_keys(action, table[action])
	save_controls(preset.to_lower())


static func save_controls(preset_name: String = "custom") -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "preset", preset_name)
	for action: String in REBINDABLE_ACTIONS:
		var codes: Array[int] = []
		if InputMap.has_action(action):
			for ev: InputEvent in InputMap.action_get_events(action):
				if ev is InputEventKey:
					var kev: InputEventKey = ev as InputEventKey
					var code: int = int(kev.keycode) if kev.keycode != KEY_NONE else int(kev.physical_keycode)
					if code > 0:
						codes.append(code)
		cfg.set_value("controls", action, codes)
	cfg.save(SETTINGS_PATH)


static func load_controls() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return "qwerty"
	for action: String in REBINDABLE_ACTIONS:
		if cfg.has_section_key("controls", action):
			var raw: Variant = cfg.get_value("controls", action, [])
			if raw is Array and not raw.is_empty():
				set_action_keys(action, raw)
	return str(cfg.get_value("controls", "preset", "qwerty"))


static func get_saved_day_duration() -> float:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var val: Variant = cfg.get_value("gameplay", "day_duration_sec", GameConstants.DEFAULT_DAY_DURATION)
		if val is float or val is int:
			return clampf(float(val), 300.0, 1800.0)
	return GameConstants.DEFAULT_DAY_DURATION


static func save_day_duration(seconds: float) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("gameplay", "day_duration_sec", clampf(seconds, 300.0, 1800.0))
	cfg.save(SETTINGS_PATH)


static func get_saved_mouse_sensitivity() -> float:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var val: Variant = cfg.get_value("controls", "mouse_sensitivity", 0.002)
		if val is float or val is int:
			return clampf(float(val), 0.0005, 0.01)
	return 0.002


static func save_mouse_sensitivity(val: float) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "mouse_sensitivity", clampf(val, 0.0005, 0.01))
	cfg.save(SETTINGS_PATH)


static func is_tutorial_dismissed() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		return bool(cfg.get_value("gameplay", "tutorial_dismissed", false))
	return false


static func set_tutorial_dismissed(dismissed: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("gameplay", "tutorial_dismissed", dismissed)
	cfg.save(SETTINGS_PATH)
