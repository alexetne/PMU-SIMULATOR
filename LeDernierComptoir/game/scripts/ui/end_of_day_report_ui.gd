class_name EndOfDayReportUI
extends Control
## Bilan de fin de journée : compte de résultat complet, métriques, sauvegarde et journée suivante.

signal save_requested
signal closed

var _report: Dictionary = {}
var _title_lbl: Label
var _comment_lbl: Label
var _grid: GridContainer
var _btn_save: Button
var _btn_next_day: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme()
	_build_ui()
	_connect_events()
	refresh()


func _exit_tree() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.locale_changed.is_connected(_on_locale_changed):
		bus.locale_changed.disconnect(_on_locale_changed)


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.locale_changed.connect(_on_locale_changed)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(680, 560), Vector2(0.18, 0.10))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_title_label(_title_lbl, 26)
	root.add_child(_title_lbl)

	_comment_lbl = Label.new()
	_comment_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_comment_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_subtitle_label(_comment_lbl, 15)
	root.add_child(_comment_lbl)

	root.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 20)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)

	root.add_child(HSeparator.new())

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 12)
	root.add_child(footer)

	_btn_save = Button.new()
	UIUtils.wire_button(self, _btn_save, func() -> void: save_requested.emit())
	footer.add_child(_btn_save)

	_btn_next_day = Button.new()
	UITheme.style_success_button(_btn_next_day)
	UIUtils.wire_button(self, _btn_next_day, _on_next_day_pressed)
	footer.add_child(_btn_next_day)


func show_report(report: Dictionary) -> void:
	_report = report.duplicate(true)
	refresh()


func refresh() -> void:
	var r: Dictionary = _report
	if r.is_empty():
		var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
		if econ != null:
			r = econ.build_day_report()
	var day: int = int(r.get("day", 1))
	var profit: float = float(r.get("profit", 0.0))

	_title_lbl.text = UIUtils.tr_key(self, "SUMMARY_TITLE", {"day": day})
	var comment_key: String = "SUMMARY_COMMENT_GOOD" if profit >= 80.0 else ("SUMMARY_COMMENT_OK" if profit >= 0.0 else "SUMMARY_COMMENT_BAD")
	_comment_lbl.text = UIUtils.tr_key(self, comment_key)
	_btn_save.text = UIUtils.tr_key(self, "PAUSE_SAVE")
	_btn_next_day.text = UIUtils.tr_key(self, "SUMMARY_NEXT_DAY")

	UIUtils.clear_children(_grid)
	_add_row(UIUtils.tr_key(self, "SUMMARY_REVENUE"), UIUtils.format_money(self, float(r.get("revenue", 0.0))), UITheme.COLOR_EMERALD)
	_add_row(UIUtils.tr_key(self, "SUMMARY_COST_OF_GOODS"), "-" + UIUtils.format_money(self, float(r.get("cost_of_goods", 0.0))), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_FIXED_CHARGES"), "-" + UIUtils.format_money(self, float(r.get("fixed_charges", 0.0))), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_WAGES"), "-" + UIUtils.format_money(self, float(r.get("wages", 0.0))), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_OTHER_EXPENSES"), "-" + UIUtils.format_money(self, float(r.get("other_expenses", 0.0))), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_SPOILED"), "-" + UIUtils.format_money(self, float(r.get("spoiled_value", 0.0))), UITheme.COLOR_AMBER)
	_add_row(
		UIUtils.tr_key(self, "SUMMARY_PROFIT" if profit >= 0.0 else "SUMMARY_LOSS"),
		UIUtils.format_money(self, profit),
		UITheme.COLOR_EMERALD if profit >= 0.0 else UITheme.COLOR_BORDEAUX
	)
	_add_row(UIUtils.tr_key(self, "SUMMARY_CUSTOMERS_SERVED"), str(int(r.get("customers_served", 0))), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_CUSTOMERS_LOST"), str(int(r.get("customers_lost", 0))), UITheme.COLOR_BORDEAUX if int(r.get("customers_lost", 0)) > 0 else UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_SATISFACTION"), "%.0f%%" % float(r.get("average_satisfaction", 0.0)), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_REPUTATION"), "%.1f / 100" % float(r.get("reputation", 35.0)), UITheme.COLOR_BRASS_BRIGHT)
	_add_row(UIUtils.tr_key(self, "SUMMARY_CLEANLINESS"), "%d%%" % roundi(float(r.get("cleanliness", 72.0))), UITheme.COLOR_CREAM)
	_add_row(UIUtils.tr_key(self, "SUMMARY_CASH"), UIUtils.format_money(self, float(r.get("cash", 0.0))), UITheme.COLOR_EMERALD)
	_add_row(UIUtils.tr_key(self, "SUMMARY_DEBT"), UIUtils.format_money(self, float(r.get("debt", 0.0))), UITheme.COLOR_BRASS)


func _add_row(key_txt: String, val_txt: String, val_color: Color) -> void:
	var k := Label.new()
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.text = key_txt
	_grid.add_child(k)

	var v := Label.new()
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.text = val_txt
	v.add_theme_color_override("font_color", val_color)
	_grid.add_child(v)


func _on_next_day_pressed() -> void:
	UIUtils.submit(self, CommandTypes.CMD_NEXT_DAY)
	hide()
	closed.emit()


func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()
