class_name HUDController
extends Control
## HUD principal en jeu, barre de raccourcis, toasts, menu pause et orchestrateur des 12 panneaux.

signal save_requested
signal load_requested
signal settings_requested
signal main_menu_requested
signal quit_requested

const PANEL_SCENES: Dictionary[String, String] = {
	GameConstants.PANEL_INVENTORY: "res://scenes/ui/InventoryUI.tscn",
	GameConstants.PANEL_SUPPLIERS: "res://scenes/ui/SupplierCatalogUI.tscn",
	GameConstants.PANEL_CONSTRUCTION: "res://scenes/ui/ConstructionUI.tscn",
	GameConstants.PANEL_EMPLOYEES: "res://scenes/ui/EmployeeUI.tscn",
	GameConstants.PANEL_UPGRADES: "res://scenes/ui/UpgradeTreeUI.tscn",
	GameConstants.PANEL_DASHBOARD: "res://scenes/ui/DashboardUI.tscn",
	GameConstants.PANEL_QUESTS: "res://scenes/ui/QuestLogUI.tscn",
	GameConstants.PANEL_DAY_SUMMARY: "res://scenes/ui/EndOfDayReportUI.tscn",
	GameConstants.PANEL_CHECKOUT: "res://scenes/ui/CheckoutModalUI.tscn",
	"age_check": "res://scenes/ui/AgeCheckModalUI.tscn",
	GameConstants.PANEL_DIALOGUE: "res://scenes/ui/DialogueUI.tscn",
	"event": "res://scenes/ui/EventModalUI.tscn",
}

const MANAGEMENT_PANELS: Array[String] = [
	GameConstants.PANEL_INVENTORY,
	GameConstants.PANEL_SUPPLIERS,
	GameConstants.PANEL_CONSTRUCTION,
	GameConstants.PANEL_EMPLOYEES,
	GameConstants.PANEL_UPGRADES,
	GameConstants.PANEL_DASHBOARD,
	GameConstants.PANEL_QUESTS,
]

const SHORTCUT_DEFS: Array[Array] = [
	[GameConstants.PANEL_INVENTORY, "I/Tab", "INVENTORY_TITLE"],
	[GameConstants.PANEL_SUPPLIERS, "B", "SUPPLIERS_TITLE"],
	[GameConstants.PANEL_CONSTRUCTION, "C", "CONSTRUCTION_TITLE"],
	[GameConstants.PANEL_UPGRADES, "U", "UPGRADES_TITLE"],
	[GameConstants.PANEL_DASHBOARD, "K", "DASHBOARD_TITLE"],
	[GameConstants.PANEL_QUESTS, "J", "QUESTS_TITLE"],
	[GameConstants.PANEL_EMPLOYEES, "H", "EMPLOYEES_TITLE"],
	[GameConstants.PANEL_PAUSE, "Esc", "PAUSE_TITLE"],
]

var _lbl_day_time: Label
var _lbl_phase: Label
var _btn_bar_toggle: Button
var _lbl_cash: Label
var _lbl_rep: Label
var _lbl_clean: Label
var _lbl_held: Label
var _prompt_panel: PanelContainer
var _lbl_prompt: Label
var _orders_vbox: VBoxContainer
var _peers_panel: PanelContainer
var _peers_vbox: VBoxContainer
var _lbl_race: Label
var _toasts_vbox: VBoxContainer
var _shortcut_buttons: Dictionary[String, Button] = {}
var _crosshair: Control

var _panels_container: Control
var _panels: Dictionary[String, Control] = {}
var _open_panels: Dictionary[String, bool] = {}

var _pause_panel: Control
var _pause_title: Label
var _pause_coop_hint: Label
var _btn_resume: Button
var _btn_pause_save: Button
var _btn_pause_load: Button
var _btn_pause_settings: Button
var _btn_pause_menu: Button
var _btn_pause_quit: Button

var _current_phase: String = GameConstants.PHASE_PREPARATION
var _current_day: int = 1
var _current_hour: float = 6.5


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.get_theme()
	_build_hud()
	_build_pause_menu()
	_instantiate_panels()
	_connect_events()
	_refresh_from_simulation()
	_refresh_texts()


func _exit_tree() -> void:
	_disconnect_events()


func _build_hud() -> void:
	# Réticule central
	_crosshair = Control.new()
	_crosshair.name = "Crosshair"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)
	var dot := ColorRect.new()
	dot.color = UITheme.COLOR_CREAM
	dot.size = Vector2(6, 6)
	dot.position = Vector2(-3, -3)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(dot)

	# Barre supérieure
	var top_bar := PanelContainer.new()
	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.anchor_top = 0.0
	top_bar.offset_left = 12.0
	top_bar.offset_right = -12.0
	top_bar.offset_top = 10.0
	top_bar.offset_bottom = 62.0
	top_bar.add_theme_stylebox_override("panel", UITheme.make_hud_pill_style())
	add_child(top_bar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 18)
	top_bar.add_child(top_row)

	_lbl_day_time = Label.new()
	_lbl_day_time.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	top_row.add_child(_lbl_day_time)

	_lbl_phase = Label.new()
	top_row.add_child(_lbl_phase)

	_btn_bar_toggle = Button.new()
	UITheme.style_success_button(_btn_bar_toggle)
	UIUtils.wire_button(self, _btn_bar_toggle, _on_bar_toggle_pressed)
	top_row.add_child(_btn_bar_toggle)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(spacer)

	_lbl_cash = Label.new()
	_lbl_cash.add_theme_color_override("font_color", UITheme.COLOR_EMERALD)
	top_row.add_child(_lbl_cash)

	_lbl_rep = Label.new()
	_lbl_rep.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	top_row.add_child(_lbl_rep)

	_lbl_clean = Label.new()
	top_row.add_child(_lbl_clean)

	# Colonne gauche : commandes actives + joueurs coop
	var left_col := VBoxContainer.new()
	left_col.anchor_left = 0.0
	left_col.anchor_top = 0.0
	left_col.offset_left = 12.0
	left_col.offset_top = 74.0
	left_col.offset_right = 300.0
	left_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_col.add_theme_constant_override("separation", 8)
	add_child(left_col)

	var orders_panel := PanelContainer.new()
	orders_panel.add_theme_stylebox_override("panel", UITheme.make_hud_pill_style())
	orders_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_col.add_child(orders_panel)
	_orders_vbox = VBoxContainer.new()
	_orders_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_orders_vbox.add_theme_constant_override("separation", 4)
	orders_panel.add_child(_orders_vbox)

	_peers_panel = PanelContainer.new()
	_peers_panel.add_theme_stylebox_override("panel", UITheme.make_hud_pill_style())
	_peers_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_peers_panel.hide()
	left_col.add_child(_peers_panel)
	_peers_vbox = VBoxContainer.new()
	_peers_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_peers_vbox.add_theme_constant_override("separation", 2)
	_peers_panel.add_child(_peers_vbox)

	# Colonne droite : courses hippiques TV + notifications toast
	var right_col := VBoxContainer.new()
	right_col.anchor_left = 1.0
	right_col.anchor_right = 1.0
	right_col.anchor_top = 0.0
	right_col.offset_left = -330.0
	right_col.offset_right = -12.0
	right_col.offset_top = 74.0
	right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_col.add_theme_constant_override("separation", 8)
	add_child(right_col)

	var race_panel := PanelContainer.new()
	race_panel.add_theme_stylebox_override("panel", UITheme.make_hud_pill_style())
	race_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_col.add_child(race_panel)
	_lbl_race = Label.new()
	_lbl_race.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_race.add_theme_font_size_override("font_size", 14)
	race_panel.add_child(_lbl_race)

	_toasts_vbox = VBoxContainer.new()
	_toasts_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts_vbox.add_theme_constant_override("separation", 6)
	right_col.add_child(_toasts_vbox)

	# Invite d'interaction contextuelle
	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 0.5
	_prompt_panel.anchor_bottom = 0.5
	_prompt_panel.offset_left = -180.0
	_prompt_panel.offset_right = 180.0
	_prompt_panel.offset_top = 26.0
	_prompt_panel.offset_bottom = 96.0
	_prompt_panel.add_theme_stylebox_override("panel", UITheme.make_hud_pill_style())
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.hide()
	add_child(_prompt_panel)

	_lbl_prompt = Label.new()
	_lbl_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_panel.add_child(_lbl_prompt)

	# Bas d'écran : objet tenu + barre de raccourcis
	var bottom_col := VBoxContainer.new()
	bottom_col.anchor_left = 0.0
	bottom_col.anchor_right = 1.0
	bottom_col.anchor_top = 1.0
	bottom_col.anchor_bottom = 1.0
	bottom_col.offset_left = 12.0
	bottom_col.offset_right = -12.0
	bottom_col.offset_top = -94.0
	bottom_col.offset_bottom = -10.0
	bottom_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_col.add_theme_constant_override("separation", 6)
	add_child(bottom_col)

	var held_center := HBoxContainer.new()
	held_center.alignment = BoxContainer.ALIGNMENT_CENTER
	held_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_col.add_child(held_center)

	var held_pill := PanelContainer.new()
	held_pill.add_theme_stylebox_override("panel", UITheme.make_hud_pill_style())
	held_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	held_center.add_child(held_pill)
	_lbl_held = Label.new()
	_lbl_held.add_theme_font_size_override("font_size", 14)
	held_pill.add_child(_lbl_held)

	var bar_row := HBoxContainer.new()
	bar_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bar_row.add_theme_constant_override("separation", 8)
	bottom_col.add_child(bar_row)

	for spec: Array in SHORTCUT_DEFS:
		var panel_id: String = str(spec[0])
		var btn := Button.new()
		btn.add_theme_font_size_override("font_size", 13)
		UIUtils.wire_button(self, btn, func() -> void: toggle_panel(panel_id))
		bar_row.add_child(btn)
		_shortcut_buttons[panel_id] = btn

	_panels_container = Control.new()
	_panels_container.name = "PanelsContainer"
	_panels_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panels_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panels_container)


func _build_pause_menu() -> void:
	_pause_panel = Control.new()
	_pause_panel.name = "PauseMenu"
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.hide()
	add_child(_pause_panel)

	UIUtils.make_backdrop(_pause_panel)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(380, 420)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_pause_title = Label.new()
	_pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_title_label(_pause_title, 26)
	vbox.add_child(_pause_title)

	_pause_coop_hint = Label.new()
	_pause_coop_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_subtitle_label(_pause_coop_hint, 13)
	_pause_coop_hint.hide()
	vbox.add_child(_pause_coop_hint)

	vbox.add_child(HSeparator.new())

	_btn_resume = _make_pause_btn(vbox, func() -> void: close_panel(GameConstants.PANEL_PAUSE))
	UITheme.style_primary_button(_btn_resume)
	_btn_pause_save = _make_pause_btn(vbox, func() -> void: save_requested.emit())
	_btn_pause_load = _make_pause_btn(vbox, func() -> void: load_requested.emit())
	_btn_pause_settings = _make_pause_btn(vbox, func() -> void: settings_requested.emit())
	_btn_pause_menu = _make_pause_btn(vbox, func() -> void: main_menu_requested.emit())
	vbox.add_child(HSeparator.new())
	_btn_pause_quit = _make_pause_btn(vbox, func() -> void: quit_requested.emit())
	UITheme.style_danger_button(_btn_pause_quit)

	_panels[GameConstants.PANEL_PAUSE] = _pause_panel


func _make_pause_btn(parent: VBoxContainer, callback: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(300, 42)
	UIUtils.wire_button(self, btn, callback)
	parent.add_child(btn)
	return btn


func _instantiate_panels() -> void:
	for panel_id: String in PANEL_SCENES:
		var path: String = PANEL_SCENES[panel_id]
		if not ResourceLoader.exists(path):
			continue
		var packed: PackedScene = load(path) as PackedScene
		if packed == null:
			continue
		var panel: Control = packed.instantiate() as Control
		panel.theme = theme
		panel.hide()
		_panels_container.add_child(panel)
		_panels[panel_id] = panel
		if panel.has_signal("closed"):
			panel.connect("closed", func() -> void: close_panel(panel_id))
		if panel.has_signal("save_requested"):
			panel.connect("save_requested", func() -> void: save_requested.emit())


# --- EventBus Wiring ----------------------------------------------------------

func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_locale_changed)
	bus.clock_ticked.connect(_on_clock_ticked)
	bus.day_started.connect(_on_day_started)
	bus.day_phase_changed.connect(_on_phase_changed)
	bus.bar_opened.connect(_on_bar_opened)
	bus.bar_closed.connect(_on_bar_closed)
	bus.day_ended.connect(_on_day_ended)
	bus.cash_changed.connect(_on_cash_changed)
	bus.reputation_changed.connect(_on_reputation_changed)
	bus.cleanliness_changed.connect(_on_cleanliness_changed)
	bus.held_item_changed.connect(_on_held_item_changed)
	bus.interaction_focus_changed.connect(_on_focus_changed)
	bus.ui_panel_toggle_requested.connect(toggle_panel)
	bus.toast_requested.connect(show_toast)
	bus.command_rejected.connect(_on_command_rejected)
	bus.customer_spawned.connect(_on_customers_changed)
	bus.customer_ordered.connect(_on_customers_changed_2)
	bus.customer_served.connect(_on_customers_changed_3)
	bus.customer_state_changed.connect(_on_customers_changed_3)
	bus.customer_left.connect(_on_customers_changed_3)
	bus.peer_joined.connect(_on_peers_changed)
	bus.peer_left.connect(_on_peers_changed)
	bus.race_scheduled.connect(_on_race_scheduled)
	bus.race_started.connect(_on_race_started)
	bus.race_progressed.connect(_on_race_progressed)
	bus.race_finished.connect(_on_race_finished)
	bus.checkout_started.connect(_on_checkout_started)
	bus.age_check_requested.connect(_on_age_check_requested)
	bus.dialogue_started.connect(_on_dialogue_started)
	bus.game_event_triggered.connect(_on_event_triggered)
	bus.station_broken_down.connect(_on_station_broken)
	bus.quest_completed.connect(_on_quest_completed)
	bus.save_completed.connect(_on_save_completed)


func _disconnect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	for pair: Array in [
		["locale_changed", _on_locale_changed],
		["clock_ticked", _on_clock_ticked],
		["day_started", _on_day_started],
		["day_phase_changed", _on_phase_changed],
		["bar_opened", _on_bar_opened],
		["bar_closed", _on_bar_closed],
		["day_ended", _on_day_ended],
		["cash_changed", _on_cash_changed],
		["reputation_changed", _on_reputation_changed],
		["cleanliness_changed", _on_cleanliness_changed],
		["held_item_changed", _on_held_item_changed],
		["interaction_focus_changed", _on_focus_changed],
		["ui_panel_toggle_requested", toggle_panel],
		["toast_requested", show_toast],
		["command_rejected", _on_command_rejected],
		["customer_spawned", _on_customers_changed],
		["customer_ordered", _on_customers_changed_2],
		["customer_served", _on_customers_changed_3],
		["customer_state_changed", _on_customers_changed_3],
		["customer_left", _on_customers_changed_3],
		["peer_joined", _on_peers_changed],
		["peer_left", _on_peers_changed],
		["race_scheduled", _on_race_scheduled],
		["race_started", _on_race_started],
		["race_progressed", _on_race_progressed],
		["race_finished", _on_race_finished],
		["checkout_started", _on_checkout_started],
		["age_check_requested", _on_age_check_requested],
		["dialogue_started", _on_dialogue_started],
		["game_event_triggered", _on_event_triggered],
		["station_broken_down", _on_station_broken],
		["quest_completed", _on_quest_completed],
		["save_completed", _on_save_completed],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


# --- Input Shortcuts & Panel Lifecycle ----------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var map: Dictionary[String, String] = {
		"toggle_inventory": GameConstants.PANEL_INVENTORY,
		"toggle_suppliers": GameConstants.PANEL_SUPPLIERS,
		"toggle_construction": GameConstants.PANEL_CONSTRUCTION,
		"toggle_upgrades": GameConstants.PANEL_UPGRADES,
		"toggle_dashboard": GameConstants.PANEL_DASHBOARD,
		"toggle_quests": GameConstants.PANEL_QUESTS,
		"toggle_employees": GameConstants.PANEL_EMPLOYEES,
	}
	for action: String in map:
		if event.is_action_pressed(action):
			toggle_panel(map[action])
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("pause_menu"):
		if _has_any_panel_open():
			close_all_panels()
		else:
			open_panel(GameConstants.PANEL_PAUSE)
		get_viewport().set_input_as_handled()


func toggle_panel(panel_id: String) -> void:
	if _open_panels.get(panel_id, false):
		close_panel(panel_id)
	else:
		open_panel(panel_id)


func open_panel(panel_id: String) -> void:
	if not _panels.has(panel_id):
		return
	if panel_id in MANAGEMENT_PANELS:
		for other: String in MANAGEMENT_PANELS:
			if other != panel_id and _open_panels.get(other, false):
				close_panel(other)
	if panel_id == GameConstants.PANEL_PAUSE:
		var net: Node = get_node_or_null("/root/NetworkManager")
		var is_solo: bool = net == null or str(net.call("get_mode")) == "solo"
		_pause_coop_hint.visible = not is_solo
		if is_solo:
			UIUtils.submit(self, CommandTypes.CMD_SET_TIME_PAUSED, {"paused": true})
	var panel: Control = _panels[panel_id]
	if panel.has_method("refresh"):
		panel.call("refresh")
	panel.show()
	_open_panels[panel_id] = true
	_crosshair.visible = not _has_any_panel_open()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.ui_panel_visibility_changed.emit(panel_id, true)


func close_panel(panel_id: String) -> void:
	if not _panels.has(panel_id):
		return
	if not _open_panels.get(panel_id, false):
		return
	_panels[panel_id].hide()
	_open_panels.erase(panel_id)
	if panel_id == GameConstants.PANEL_PAUSE:
		var net: Node = get_node_or_null("/root/NetworkManager")
		if net == null or str(net.call("get_mode")) == "solo":
			UIUtils.submit(self, CommandTypes.CMD_SET_TIME_PAUSED, {"paused": false})
	_crosshair.visible = not _has_any_panel_open()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.ui_panel_visibility_changed.emit(panel_id, false)


func close_all_panels() -> void:
	for panel_id: String in _open_panels.keys():
		close_panel(panel_id)


func _has_any_panel_open() -> bool:
	return not _open_panels.is_empty()


func get_panel(panel_id: String) -> Control:
	return _panels.get(panel_id, null)


func get_pause_panel() -> Control:
	return _pause_panel


# --- HUD Updates --------------------------------------------------------------

func _refresh_from_simulation() -> void:
	var cycle: DayCycleSystem = UIUtils.get_system(self, "day_cycle") as DayCycleSystem
	if cycle != null:
		_current_day = cycle.get_day()
		_current_hour = cycle.get_game_hour()
		_current_phase = cycle.get_phase()
	_update_clock_display()

	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	if econ != null:
		_lbl_cash.text = "%s: %s" % [UIUtils.tr_key(self, "HUD_CASH"), UIUtils.format_money(self, econ.get_cash())]
		_lbl_rep.text = "%s: %.1f" % [UIUtils.tr_key(self, "HUD_REPUTATION"), econ.get_reputation()]
	var maint: MaintenanceSystem = UIUtils.get_system(self, "maintenance") as MaintenanceSystem
	if maint != null:
		_lbl_clean.text = "%s: %d%%" % [UIUtils.tr_key(self, "HUD_CLEANLINESS"), roundi(maint.get_cleanliness())]

	_lbl_held.text = UIUtils.tr_key(self, "HUD_HANDS_EMPTY")
	_lbl_race.text = UIUtils.tr_key(self, "RACE_SCHEDULE")
	_refresh_orders()
	_refresh_peers()


func _update_clock_display() -> void:
	_lbl_day_time.text = UIUtils.tr_key(self, "HUD_DAY_TIME", {
		"day": _current_day, "time": UIUtils.format_hour(_current_hour),
	})
	_lbl_phase.text = UIUtils.tr_key(self, "PHASE_" + _current_phase.to_upper())
	if _current_phase == GameConstants.PHASE_PREPARATION:
		_btn_bar_toggle.text = UIUtils.tr_key(self, "ACTION_OPEN_BAR")
		_btn_bar_toggle.disabled = false
	elif _current_phase == GameConstants.PHASE_OPEN:
		_btn_bar_toggle.text = UIUtils.tr_key(self, "ACTION_CLOSE_BAR")
		_btn_bar_toggle.disabled = false
	else:
		_btn_bar_toggle.text = UIUtils.tr_key(self, "PHASE_" + _current_phase.to_upper())
		_btn_bar_toggle.disabled = true


func _on_bar_toggle_pressed() -> void:
	if _current_phase == GameConstants.PHASE_PREPARATION:
		UIUtils.submit(self, CommandTypes.CMD_OPEN_BAR)
	elif _current_phase == GameConstants.PHASE_OPEN:
		UIUtils.submit(self, CommandTypes.CMD_CLOSE_BAR)


func _on_clock_ticked(day: int, game_hour: float, _progress: float) -> void:
	_current_day = day
	_current_hour = game_hour
	_update_clock_display()


func _on_day_started(day: int) -> void:
	_current_day = day
	_update_clock_display()


func _on_phase_changed(_prev: String, new_phase: String) -> void:
	_current_phase = new_phase
	_update_clock_display()


func _on_bar_opened(_day: int) -> void:
	show_toast("TOAST_BAR_OPENED", {}, GameConstants.SEVERITY_SUCCESS)


func _on_bar_closed(_day: int) -> void:
	show_toast("TOAST_BAR_CLOSED", {}, GameConstants.SEVERITY_INFO)


func _on_day_ended(_day: int, report: Dictionary) -> void:
	var panel: Control = _panels.get(GameConstants.PANEL_DAY_SUMMARY, null)
	if panel != null and panel.has_method("show_report"):
		panel.call("show_report", report)
		open_panel(GameConstants.PANEL_DAY_SUMMARY)


func _on_cash_changed(balance: float, _delta: float, _reason: String) -> void:
	_lbl_cash.text = "%s: %s" % [UIUtils.tr_key(self, "HUD_CASH"), UIUtils.format_money(self, balance)]


func _on_reputation_changed(value: float, _delta: float, _reason: String) -> void:
	_lbl_rep.text = "%s: %.1f" % [UIUtils.tr_key(self, "HUD_REPUTATION"), value]


func _on_cleanliness_changed(value: float, _delta: float) -> void:
	_lbl_clean.text = "%s: %d%%" % [UIUtils.tr_key(self, "HUD_CLEANLINESS"), roundi(value)]


func _on_held_item_changed(peer_id: int, item: Dictionary) -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	var local_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if peer_id != local_id:
		return
	if item.is_empty():
		_lbl_held.text = UIUtils.tr_key(self, "HUD_HANDS_EMPTY")
	else:
		var prod: Dictionary = DataLoader.get_product(str(item.get("product_id", "")))
		var label: String = UIUtils.loc_entry(self, prod) if not prod.is_empty() else str(item.get("kind", ""))
		_lbl_held.text = UIUtils.tr_key(self, "HUD_HELD_ITEM", {"item": label})


func _on_focus_changed(target: Dictionary) -> void:
	if target.is_empty():
		_prompt_panel.hide()
		return
	var actions: Array = target.get("interactions", [])
	if actions.is_empty():
		_prompt_panel.hide()
		return
	var lines: PackedStringArray = []
	var keys: Array[String] = [
		UIUtils.get_action_key_label("interact"),
		UIUtils.get_action_key_label("secondary_interact"),
	]
	for i: int in mini(2, actions.size()):
		var act: Dictionary = actions[i]
		lines.append(UIUtils.tr_key(self, "HUD_PRESS_KEY", {
			"key": keys[i],
			"action": UIUtils.tr_key(self, str(act.get("label_key", "ACTION_USE"))),
		}))
	if actions.size() > 2:
		lines.append("↕ (%d)" % actions.size())
	_lbl_prompt.text = "\n".join(lines)
	_prompt_panel.show()


func _on_customers_changed(_a: Variant = null) -> void:
	_refresh_orders()


func _on_customers_changed_2(_a: Variant = null, _b: Variant = null) -> void:
	_refresh_orders()


func _on_customers_changed_3(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	_refresh_orders()


func _refresh_orders() -> void:
	UIUtils.clear_children(_orders_vbox)
	var header := Label.new()
	var csys: CustomerSystem = UIUtils.get_system(self, "customers") as CustomerSystem
	var list: Array = csys.get_customers() if csys != null else []
	header.text = "%s (%d)" % [UIUtils.tr_key(self, "HUD_CUSTOMERS"), list.size()]
	header.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	header.add_theme_font_size_override("font_size", 14)
	_orders_vbox.add_child(header)

	var shown: int = 0
	for c: Dictionary in list:
		if shown >= 5:
			break
		var state: String = str(c.get("state", ""))
		if state not in [GameConstants.CUSTOMER_ORDERING, GameConstants.CUSTOMER_WAITING_ORDER, GameConstants.CUSTOMER_PAYING]:
			continue
		var profile: Dictionary = DataLoader.get_customer_profile(str(c.get("profile_id", "")))
		var cname: String = UIUtils.loc_entry(self, profile) if not profile.is_empty() else str(c.customer_id)
		var items_txt: PackedStringArray = []
		for line: Dictionary in c.get("order", {}).get("lines", []):
			if not line.get("served", false):
				var prod: Dictionary = DataLoader.get_product(str(line.product_id))
				items_txt.append(UIUtils.loc_entry(self, prod) if not prod.is_empty() else str(line.product_id))
		var lbl := Label.new()
		lbl.add_theme_font_size_override("font_size", 13)
		var suffix: String = ", ".join(items_txt) if not items_txt.is_empty() else UIUtils.tr_key(self, "ACTION_PAY")
		lbl.text = "• %s: %s" % [cname, suffix]
		_orders_vbox.add_child(lbl)
		shown += 1


func _on_peers_changed(_peer_id: int, _detail: String) -> void:
	_refresh_peers()


func _refresh_peers() -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	var players: Array = net.call("get_players") if net != null else []
	_peers_panel.visible = players.size() > 1
	if not _peers_panel.visible:
		return
	UIUtils.clear_children(_peers_vbox)
	for p: Dictionary in players:
		var lbl := Label.new()
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.text = "• %s (%d ms)" % [str(p.name), int(p.latency_ms)]
		_peers_vbox.add_child(lbl)


func _on_race_scheduled(race: Dictionary) -> void:
	_lbl_race.text = "%s · %s" % [
		UIUtils.tr_key(self, "RACE_SCHEDULE"), UIUtils.format_hour(float(race.get("start_hour", 12.0)))
	]


func _on_race_started(_race_id: String, horses: Array[String]) -> void:
	_lbl_race.text = "%s (%d)" % [UIUtils.tr_key(self, "RACE_LIVE"), horses.size()]


func _on_race_progressed(_race_id: String, progress: Dictionary) -> void:
	var leader_id: String = ""
	var best: float = -1.0
	for hid: Variant in progress:
		if float(progress[hid]) > best:
			best = float(progress[hid])
			leader_id = str(hid)
	if not leader_id.is_empty():
		var hname: String = str(DataLoader.get_horse(leader_id).get("name", leader_id))
		_lbl_race.text = "%s: %s (%d%%)" % [UIUtils.tr_key(self, "RACE_LIVE"), hname, roundi(best * 100.0)]


func _on_race_finished(_race_id: String, ranking: Array[String]) -> void:
	if not ranking.is_empty():
		var hname: String = str(DataLoader.get_horse(ranking[0]).get("name", ranking[0]))
		_lbl_race.text = UIUtils.tr_key(self, "RACE_WINNER", {"horse": hname})


# --- Modal Triggers -----------------------------------------------------------

func _on_checkout_started(customer_id: String, peer_id: int) -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	var local_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if peer_id != local_id:
		return
	var panel: Control = _panels.get(GameConstants.PANEL_CHECKOUT, null)
	if panel != null and panel.has_method("open_for_customer"):
		panel.call("open_for_customer", customer_id)
		open_panel(GameConstants.PANEL_CHECKOUT)


func _on_age_check_requested(customer_id: String, product_id: String) -> void:
	var panel: Control = _panels.get("age_check", null)
	if panel != null and panel.has_method("open_for_customer"):
		panel.call("open_for_customer", customer_id, product_id)
		open_panel("age_check")


func _on_dialogue_started(dialogue_id: String, speaker_id: String, peer_id: int) -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	var local_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if peer_id != local_id:
		return
	var panel: Control = _panels.get(GameConstants.PANEL_DIALOGUE, null)
	if panel != null and panel.has_method("open_dialogue"):
		panel.call("open_dialogue", dialogue_id, speaker_id)
		open_panel(GameConstants.PANEL_DIALOGUE)


func _on_event_triggered(event: Dictionary) -> void:
	var panel: Control = _panels.get("event", null)
	if panel != null and panel.has_method("open_event"):
		panel.call("open_event", event)
		open_panel("event")


# --- Toasts -------------------------------------------------------------------

func show_toast(message_key: String, args: Dictionary = {}, severity: String = GameConstants.SEVERITY_INFO) -> void:
	var toast := PanelContainer.new()
	toast.add_theme_stylebox_override("panel", UITheme.make_toast_style(severity))
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.text = UIUtils.tr_key(self, message_key, args)
	toast.add_child(lbl)
	_toasts_vbox.add_child(toast)
	while _toasts_vbox.get_child_count() > 5:
		_toasts_vbox.get_child(0).queue_free()
	var timer := get_tree().create_timer(4.0)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(toast):
			toast.queue_free()
	)


func _on_command_rejected(_request_id: int, _cmd_type: String, code: String) -> void:
	show_toast("RESULT_" + code, {}, GameConstants.SEVERITY_ERROR)


func _on_station_broken(station_id: String) -> void:
	show_toast("TOAST_BREAKDOWN", {"station": station_id}, GameConstants.SEVERITY_WARNING)


func _on_quest_completed(quest_id: String, _rewards: Dictionary) -> void:
	var q: Dictionary = DataLoader.get_quest(quest_id)
	var name_txt: String = UIUtils.loc_entry(self, q) if not q.is_empty() else quest_id
	show_toast("QUESTS_DONE", {"name": name_txt}, GameConstants.SEVERITY_SUCCESS)


func _on_save_completed(_slot: String, _path: String) -> void:
	show_toast("TOAST_SAVED", {}, GameConstants.SEVERITY_SUCCESS)


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()
	_refresh_from_simulation()


func _refresh_texts() -> void:
	for spec: Array in SHORTCUT_DEFS:
		var panel_id: String = str(spec[0])
		if _shortcut_buttons.has(panel_id):
			_shortcut_buttons[panel_id].text = "[%s] %s" % [str(spec[1]), UIUtils.tr_key(self, str(spec[2]))]
	_pause_title.text = UIUtils.tr_key(self, "PAUSE_TITLE")
	_pause_coop_hint.text = UIUtils.tr_key(self, "PAUSE_COOP_HINT")
	_btn_resume.text = UIUtils.tr_key(self, "PAUSE_RESUME")
	_btn_pause_save.text = UIUtils.tr_key(self, "PAUSE_SAVE")
	_btn_pause_load.text = UIUtils.tr_key(self, "PAUSE_LOAD")
	_btn_pause_settings.text = UIUtils.tr_key(self, "PAUSE_SETTINGS")
	_btn_pause_menu.text = UIUtils.tr_key(self, "PAUSE_MAIN_MENU")
	_btn_pause_quit.text = UIUtils.tr_key(self, "MENU_QUIT")
	_update_clock_display()
