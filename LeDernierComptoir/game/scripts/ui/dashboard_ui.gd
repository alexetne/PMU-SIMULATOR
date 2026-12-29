class_name DashboardUI
extends Control
## Tableau de bord financier : caisse, dette + remboursement rapide, P&L du jour, valeur et livre de comptes.

signal closed

var _title_lbl: Label
var _val_lbl: Label
var _btn_close: Button
var _kpi_grid: GridContainer
var _debt_lbl: Label
var _debt_bar: ProgressBar
var _btn_pay_100: Button
var _btn_pay_500: Button
var _btn_pay_all: Button
var _pnl_lbl: Label
var _ledger_title: Label
var _ledger_vbox: VBoxContainer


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
		["cash_changed", _on_refresh_3],
		["debt_changed", _on_refresh_2],
		["reputation_changed", _on_refresh_3],
		["cleanliness_changed", _on_refresh_2],
		["transaction_recorded", _on_refresh],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_refresh)
	bus.cash_changed.connect(_on_refresh_3)
	bus.debt_changed.connect(_on_refresh_2)
	bus.reputation_changed.connect(_on_refresh_3)
	bus.cleanliness_changed.connect(_on_refresh_2)
	bus.transaction_recorded.connect(_on_refresh)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(960, 620), Vector2(0.08, 0.07))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)

	_val_lbl = Label.new()
	_val_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	header.add_child(_val_lbl)

	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	root.add_child(HSeparator.new())

	# Ligne KPIs
	_kpi_grid = GridContainer.new()
	_kpi_grid.columns = 4
	_kpi_grid.add_theme_constant_override("h_separation", 10)
	_kpi_grid.add_theme_constant_override("v_separation", 10)
	root.add_child(_kpi_grid)

	# Carte dette + remboursement rapide
	var debt_card := PanelContainer.new()
	debt_card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.COLOR_BRASS_DARK))
	root.add_child(debt_card)
	var debt_row := HBoxContainer.new()
	debt_row.add_theme_constant_override("separation", 10)
	debt_card.add_child(debt_row)

	var debt_info := VBoxContainer.new()
	debt_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	debt_row.add_child(debt_info)
	_debt_lbl = Label.new()
	debt_info.add_child(_debt_lbl)
	_debt_bar = ProgressBar.new()
	_debt_bar.custom_minimum_size = Vector2(200, 18)
	debt_info.add_child(_debt_bar)

	_btn_pay_100 = Button.new()
	UIUtils.wire_button(self, _btn_pay_100, func() -> void: _pay_debt(100.0))
	debt_row.add_child(_btn_pay_100)

	_btn_pay_500 = Button.new()
	UIUtils.wire_button(self, _btn_pay_500, func() -> void: _pay_debt(500.0))
	debt_row.add_child(_btn_pay_500)

	_btn_pay_all = Button.new()
	UITheme.style_primary_button(_btn_pay_all)
	UIUtils.wire_button(self, _btn_pay_all, func() -> void: _pay_all_debt())
	debt_row.add_child(_btn_pay_all)

	# Corps : P&L à gauche, Livre de comptes à droite
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)

	var pnl_card := PanelContainer.new()
	pnl_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pnl_card.size_flags_stretch_ratio = 0.85
	pnl_card.add_theme_stylebox_override("panel", UITheme.make_card_style())
	body.add_child(pnl_card)
	_pnl_lbl = Label.new()
	_pnl_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pnl_card.add_child(_pnl_lbl)

	var ledger_col := VBoxContainer.new()
	ledger_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ledger_col.size_flags_stretch_ratio = 1.25
	body.add_child(ledger_col)

	_ledger_title = Label.new()
	UITheme.style_title_label(_ledger_title, 18)
	ledger_col.add_child(_ledger_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ledger_col.add_child(scroll)
	_ledger_vbox = VBoxContainer.new()
	_ledger_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ledger_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(_ledger_vbox)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "DASHBOARD_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")
	_ledger_title.text = UIUtils.tr_key(self, "DASHBOARD_LEDGER")

	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	var maint: MaintenanceSystem = UIUtils.get_system(self, "maintenance") as MaintenanceSystem
	var starting_debt: float = float(DataLoader.get_economy_balance().get("starting_debt", 3000.0))

	var cash: float = econ.get_cash() if econ != null else 0.0
	var debt: float = econ.get_debt() if econ != null else starting_debt
	var rep: float = econ.get_reputation() if econ != null else 35.0
	var clean: float = maint.get_cleanliness() if maint != null else 72.0
	var report: Dictionary = econ.build_day_report() if econ != null else {}
	var value: float = econ.get_establishment_value() if econ != null else 4000.0

	_val_lbl.text = "%s: %s" % [UIUtils.tr_key(self, "DASHBOARD_VALUE"), UIUtils.format_money(self, value)]

	UIUtils.clear_children(_kpi_grid)
	_add_kpi(UIUtils.tr_key(self, "HUD_CASH"), UIUtils.format_money(self, cash), UITheme.COLOR_EMERALD)
	_add_kpi(UIUtils.tr_key(self, "HUD_REPUTATION"), "%.1f / 100" % rep, UITheme.COLOR_BRASS_BRIGHT)
	_add_kpi(UIUtils.tr_key(self, "HUD_CLEANLINESS"), "%d%%" % roundi(clean), UITheme.COLOR_CREAM)
	_add_kpi(UIUtils.tr_key(self, "HUD_SATISFACTION"), "%.0f%%" % float(report.get("average_satisfaction", 0.0)), UITheme.COLOR_CREAM)

	if debt <= 0.0:
		_debt_lbl.text = UIUtils.tr_key(self, "DASHBOARD_DEBT_FREE")
		_debt_bar.value = 100.0
	else:
		_debt_lbl.text = UIUtils.tr_key(self, "DASHBOARD_DEBT_REMAINING", {"amount": "%.2f" % debt})
		_debt_bar.value = clampf((starting_debt - debt) / maxf(1.0, starting_debt) * 100.0, 0.0, 100.0)

	_btn_pay_100.text = UIUtils.tr_key(self, "DASHBOARD_PAY_DEBT_AMOUNT", {"amount": "100"})
	_btn_pay_500.text = UIUtils.tr_key(self, "DASHBOARD_PAY_DEBT_AMOUNT", {"amount": "500"})
	_btn_pay_all.text = "%s (%s)" % [UIUtils.tr_key(self, "DASHBOARD_PAY_DEBT"), UIUtils.tr_key(self, "COMMON_ALL")]
	_btn_pay_100.disabled = debt <= 0.0 or cash < minf(debt, 100.0)
	_btn_pay_500.disabled = debt <= 0.0 or cash < minf(debt, 500.0)
	_btn_pay_all.disabled = debt <= 0.0 or cash <= 0.0

	var lines: PackedStringArray = [
		"%s (%s)" % [UIUtils.tr_key(self, "DASHBOARD_FINANCES"), UIUtils.tr_key(self, "COMMON_DAY", {"day": int(report.get("day", 1))})],
		"────────────────────",
		"%s : %s" % [UIUtils.tr_key(self, "SUMMARY_REVENUE"), UIUtils.format_money(self, float(report.get("revenue", 0.0)))],
		"%s : -%s" % [UIUtils.tr_key(self, "SUMMARY_COST_OF_GOODS"), UIUtils.format_money(self, float(report.get("cost_of_goods", 0.0)))],
		"%s : -%s" % [UIUtils.tr_key(self, "SUMMARY_WAGES"), UIUtils.format_money(self, float(report.get("wages", 0.0)))],
		"%s : -%s" % [UIUtils.tr_key(self, "SUMMARY_FIXED_CHARGES"), UIUtils.format_money(self, float(report.get("fixed_charges", 0.0)))],
		"%s : -%s" % [UIUtils.tr_key(self, "SUMMARY_OTHER_EXPENSES"), UIUtils.format_money(self, float(report.get("other_expenses", 0.0)))],
		"────────────────────",
		"%s : %s" % [UIUtils.tr_key(self, "SUMMARY_PROFIT"), UIUtils.format_money(self, float(report.get("profit", 0.0)))],
	]
	_pnl_lbl.text = "\n".join(lines)

	UIUtils.clear_children(_ledger_vbox)
	var ledger: Array[Dictionary] = []
	if econ != null:
		ledger = econ.get_ledger()
	var start: int = maxi(0, ledger.size() - 30)
	for i: int in range(ledger.size() - 1, start - 1, -1):
		var tx: Dictionary = ledger[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var time_lbl := Label.new()
		time_lbl.custom_minimum_size = Vector2(90, 0)
		time_lbl.add_theme_font_size_override("font_size", 13)
		time_lbl.text = "J%d %s" % [int(tx.day), UIUtils.format_hour(float(tx.game_hour))]
		UITheme.style_subtitle_label(time_lbl, 13)
		row.add_child(time_lbl)

		var reason_lbl := Label.new()
		reason_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reason_lbl.add_theme_font_size_override("font_size", 13)
		reason_lbl.text = UIUtils.tr_key(self, "REASON_" + str(tx.reason).to_upper())
		row.add_child(reason_lbl)

		var amt: float = float(tx.amount)
		var amt_lbl := Label.new()
		amt_lbl.add_theme_font_size_override("font_size", 13)
		amt_lbl.text = ("%+.2f €" % amt)
		amt_lbl.add_theme_color_override("font_color", UITheme.COLOR_EMERALD if amt >= 0.0 else UITheme.COLOR_BORDEAUX)
		row.add_child(amt_lbl)
		_ledger_vbox.add_child(row)


func _add_kpi(label_txt: String, value_txt: String, color: Color) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.make_card_style())
	var vbox := VBoxContainer.new()
	card.add_child(vbox)
	var l := Label.new()
	l.text = label_txt
	UITheme.style_subtitle_label(l, 12)
	vbox.add_child(l)
	var v := Label.new()
	v.text = value_txt
	v.add_theme_font_size_override("font_size", 20)
	v.add_theme_color_override("font_color", color)
	vbox.add_child(v)
	_kpi_grid.add_child(card)


func _pay_debt(amount: float) -> void:
	UIUtils.submit(self, CommandTypes.CMD_PAY_DEBT, {"amount": amount})


func _pay_all_debt() -> void:
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	if econ == null:
		return
	var payable: float = GameConstants.round_money(minf(econ.get_debt(), econ.get_cash()))
	if payable > 0.0:
		_pay_debt(payable)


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
