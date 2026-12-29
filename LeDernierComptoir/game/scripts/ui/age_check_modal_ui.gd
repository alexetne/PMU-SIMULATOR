class_name AgeCheckModalUI
extends Control
## Contrôle d'âge : carte d'identité fictive comparée à la date du jour, Accepter ou Refuser.

signal closed

var _customer_id: String = ""
var _product_id: String = ""
var _title_lbl: Label
var _card_header: Label
var _name_lbl: Label
var _birth_lbl: Label
var _today_lbl: Label
var _product_lbl: Label
var _btn_approve: Button
var _btn_refuse: Button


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
	if bus.locale_changed.is_connected(_on_locale_changed):
		bus.locale_changed.disconnect(_on_locale_changed)
	if bus.age_check_resolved.is_connected(_on_resolved):
		bus.age_check_resolved.disconnect(_on_resolved)


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_locale_changed)
	bus.age_check_resolved.connect(_on_resolved)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(480, 380), Vector2(0.28, 0.20))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_title_label(_title_lbl, 24)
	root.add_child(_title_lbl)

	# Carte d'identité fictive
	var id_card := PanelContainer.new()
	id_card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.COLOR_BRASS))
	root.add_child(id_card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 8)
	id_card.add_child(cv)

	_card_header = Label.new()
	_card_header.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	cv.add_child(_card_header)

	_name_lbl = Label.new()
	_name_lbl.add_theme_font_size_override("font_size", 18)
	cv.add_child(_name_lbl)

	_birth_lbl = Label.new()
	_birth_lbl.add_theme_font_size_override("font_size", 18)
	_birth_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	cv.add_child(_birth_lbl)

	_today_lbl = Label.new()
	UITheme.style_subtitle_label(_today_lbl, 14)
	cv.add_child(_today_lbl)

	_product_lbl = Label.new()
	_product_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_subtitle_label(_product_lbl, 14)
	root.add_child(_product_lbl)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 16)
	root.add_child(actions)

	_btn_refuse = Button.new()
	_btn_refuse.custom_minimum_size = Vector2(180, 44)
	UITheme.style_danger_button(_btn_refuse)
	UIUtils.wire_button(self, _btn_refuse, func() -> void: _submit_decision(false))
	actions.add_child(_btn_refuse)

	_btn_approve = Button.new()
	_btn_approve.custom_minimum_size = Vector2(180, 44)
	UITheme.style_success_button(_btn_approve)
	UIUtils.wire_button(self, _btn_approve, func() -> void: _submit_decision(true))
	actions.add_child(_btn_approve)


func open_for_customer(customer_id: String, product_id: String = "") -> void:
	_customer_id = customer_id
	_product_id = product_id
	refresh()


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "AGE_CHECK_TITLE")
	_card_header.text = UIUtils.tr_key(self, "AGE_CHECK_CARD")
	_btn_approve.text = UIUtils.tr_key(self, "AGE_CHECK_APPROVE")
	_btn_refuse.text = UIUtils.tr_key(self, "AGE_CHECK_REFUSE")

	var csys: CustomerSystem = UIUtils.get_system(self, "customers") as CustomerSystem
	var cycle: DayCycleSystem = UIUtils.get_system(self, "day_cycle") as DayCycleSystem
	var day: int = cycle.get_day() if cycle != null else 1
	var c: Dictionary = csys.get_customer(_customer_id) if csys != null and not _customer_id.is_empty() else {}
	var profile: Dictionary = DataLoader.get_customer_profile(str(c.get("profile_id", "")))
	var cname: String = UIUtils.loc_entry(self, profile) if not profile.is_empty() else "Client"
	var bdate: String = str(c.get("birth_date", "2000-01-01"))

	_name_lbl.text = UIUtils.tr_key(self, "AGE_CHECK_NAME", {"name": cname})
	_birth_lbl.text = UIUtils.tr_key(self, "AGE_CHECK_BIRTH_DATE", {"date": bdate})
	_today_lbl.text = UIUtils.tr_key(self, "AGE_CHECK_TODAY", {"date": UIUtils.format_game_date(day, AgeCheckLogic.FIRST_YEAR)})

	var prod: Dictionary = DataLoader.get_product(_product_id)
	_product_lbl.text = UIUtils.loc_entry(self, prod) if not prod.is_empty() else UIUtils.tr_key(self, "INVENTORY_AGE_RESTRICTED")


func _submit_decision(approved: bool) -> void:
	if _customer_id.is_empty():
		_close()
		return
	UIUtils.submit(self, CommandTypes.CMD_AGE_CHECK, {
		"customer_id": _customer_id,
		"approved": approved,
	})
	_close()


func _on_resolved(cid: String, _approved: bool, _correct: bool) -> void:
	if cid == _customer_id and visible:
		_close()


func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()


func _close() -> void:
	_customer_id = ""
	hide()
	closed.emit()
