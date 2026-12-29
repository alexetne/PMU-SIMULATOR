class_name EmployeeUI
extends Control
## Gestion du personnel : recrutement des 3 rôles (Barista, Entretien, Réserve) et licenciement.

signal closed

const ROLE_UPGRADES: Dictionary[String, String] = {
	GameConstants.ROLE_BARISTA: "staff_petite_annonce_barista",
	GameConstants.ROLE_CLEANER: "staff_petite_annonce_menage",
	GameConstants.ROLE_STOCKER: "staff_petite_annonce_reserve",
}

var _title_lbl: Label
var _btn_close: Button
var _roles_hbox: HBoxContainer
var _hired_title: Label
var _hired_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme()
	_build_ui()
	_connect_events()
	refresh()


func _exit_tree() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	for pair: Array in [
		["locale_changed", _on_refresh],
		["employee_hired", _on_refresh],
		["employee_fired", _on_refresh_2],
		["employee_state_changed", _on_refresh_3],
		["upgrade_purchased", _on_refresh_2],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_refresh)
	bus.employee_hired.connect(_on_refresh)
	bus.employee_fired.connect(_on_refresh_2)
	bus.employee_state_changed.connect(_on_refresh_3)
	bus.upgrade_purchased.connect(_on_refresh_2)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(860, 540), Vector2(0.11, 0.10))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)
	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	root.add_child(HSeparator.new())

	_roles_hbox = HBoxContainer.new()
	_roles_hbox.add_theme_constant_override("separation", 12)
	root.add_child(_roles_hbox)

	root.add_child(HSeparator.new())

	_hired_title = Label.new()
	UITheme.style_title_label(_hired_title, 19)
	root.add_child(_hired_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_hired_vbox = VBoxContainer.new()
	_hired_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hired_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(_hired_vbox)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "EMPLOYEES_TITLE")
	_hired_title.text = UIUtils.tr_key(self, "EMPLOYEES_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")

	var rules: Dictionary = DataLoader.get_economy_balance().get("employees", {})
	var upgrades: UpgradeSystem = UIUtils.get_system(self, "upgrades") as UpgradeSystem
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	var staff: EmployeeSystem = UIUtils.get_system(self, "employees") as EmployeeSystem
	var hired_list: Array[Dictionary] = []
	if staff != null:
		hired_list = staff.get_employees()

	UIUtils.clear_children(_roles_hbox)
	for role: String in GameConstants.EMPLOYEE_ROLES:
		var fee: float = float(rules.get("hire_fees", {}).get(role, 100.0))
		var wage: float = float(rules.get("daily_wages", {}).get(role, 40.0))
		var eff: float = float(rules.get("efficiency", {}).get(role, 0.75))
		var max_per_role: int = int(rules.get("max_per_role", 1))
		var current_count: int = 0
		for e: Dictionary in hired_list:
			if str(e.role) == role:
				current_count += 1

		var unlocked: bool = upgrades != null and upgrades.has_flag("unlock_employee_" + role)
		var affordable: bool = econ == null or econ.can_afford(fee)
		var already_full: bool = current_count >= max_per_role

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UITheme.make_card_style())
		_roles_hbox.add_child(card)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 6)
		card.add_child(vbox)

		var name_lbl := Label.new()
		name_lbl.text = UIUtils.tr_key(self, "ROLE_" + role.to_upper())
		UITheme.style_title_label(name_lbl, 19)
		vbox.add_child(name_lbl)

		var desc_lbl := Label.new()
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.text = UIUtils.tr_key(self, "ROLE_" + role.to_upper() + "_DESC")
		UITheme.style_subtitle_label(desc_lbl, 13)
		vbox.add_child(desc_lbl)

		var stats_lbl := Label.new()
		stats_lbl.add_theme_font_size_override("font_size", 14)
		stats_lbl.text = "%s\n%s" % [
			UIUtils.tr_key(self, "EMPLOYEES_WAGE", {"wage": "%.0f" % wage}),
			UIUtils.tr_key(self, "EMPLOYEES_EFFICIENCY", {"percent": roundi(eff * 100.0)}),
		]
		vbox.add_child(stats_lbl)

		if not unlocked:
			var up_entry: Dictionary = DataLoader.get_upgrade(ROLE_UPGRADES.get(role, ""))
			var req_lbl := Label.new()
			req_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			req_lbl.add_theme_color_override("font_color", UITheme.COLOR_AMBER)
			req_lbl.add_theme_font_size_override("font_size", 13)
			req_lbl.text = UIUtils.tr_key(self, "COMMON_REQUIRES", {"name": UIUtils.loc_entry(self, up_entry)})
			vbox.add_child(req_lbl)

		var btn_hire := Button.new()
		if already_full:
			btn_hire.text = UIUtils.tr_key(self, "COMMON_OWNED")
			btn_hire.disabled = true
		else:
			btn_hire.text = UIUtils.tr_key(self, "EMPLOYEES_HIRE", {"fee": "%.0f" % fee})
			btn_hire.disabled = not unlocked or not affordable
			if unlocked and affordable:
				UITheme.style_success_button(btn_hire)
		UIUtils.wire_button(self, btn_hire, func() -> void:
			UIUtils.submit(self, CommandTypes.CMD_HIRE_EMPLOYEE, {"role": role})
		)
		vbox.add_child(btn_hire)

	UIUtils.clear_children(_hired_vbox)
	if hired_list.is_empty():
		var none_lbl := Label.new()
		none_lbl.text = UIUtils.tr_key(self, "EMPLOYEES_NONE")
		UITheme.style_subtitle_label(none_lbl, 15)
		_hired_vbox.add_child(none_lbl)
		return

	for emp: Dictionary in hired_list:
		var eid: String = str(emp.employee_id)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style())
		_hired_vbox.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var state_key: String = "EMPLOYEES_STATE_" + str(emp.state).to_upper()
		lbl.text = "%s — %s  (%s)" % [
			str(emp.name),
			UIUtils.tr_key(self, "ROLE_" + str(emp.role).to_upper()),
			UIUtils.tr_key(self, state_key),
		]
		row.add_child(lbl)

		var btn_fire := Button.new()
		btn_fire.text = UIUtils.tr_key(self, "EMPLOYEES_FIRE")
		UITheme.style_danger_button(btn_fire)
		UIUtils.wire_button(self, btn_fire, func() -> void:
			UIUtils.submit(self, CommandTypes.CMD_FIRE_EMPLOYEE, {"employee_id": eid})
		)
		row.add_child(btn_fire)


func _on_refresh(_a: Variant = null) -> void:
	if visible:
		refresh()


func _on_refresh_2(_a: Variant = null, _b: Variant = null) -> void:
	if visible:
		refresh()


func _on_refresh_3(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if visible:
		refresh()


func _close() -> void:
	hide()
	closed.emit()
