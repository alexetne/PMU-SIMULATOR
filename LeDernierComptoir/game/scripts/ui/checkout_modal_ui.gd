class_name CheckoutModalUI
extends Control
## Caisse enregistreuse : récapitulatif de commande, paiement rapide carte ou rendu de monnaie espèces.

signal closed

var _customer_id: String = ""
var _change_due: float = 0.0
var _title_lbl: Label
var _customer_lbl: Label
var _lines_vbox: VBoxContainer
var _total_lbl: Label
var _cash_lbl: Label
var _change_due_lbl: Label
var _change_spin: SpinBox
var _btn_exact: Button
var _btn_card: Button
var _btn_cash: Button
var _btn_cancel: Button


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
		["locale_changed", _on_locale_changed],
		["checkout_completed", _on_checkout_completed],
		["checkout_cancelled", _on_checkout_cancelled],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_locale_changed)
	bus.checkout_completed.connect(_on_checkout_completed)
	bus.checkout_cancelled.connect(_on_checkout_cancelled)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(540, 480), Vector2(0.24, 0.14))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	win.add_child(root)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_title_label(_title_lbl, 24)
	root.add_child(_title_lbl)

	_customer_lbl = Label.new()
	_customer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_subtitle_label(_customer_lbl, 15)
	root.add_child(_customer_lbl)

	root.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_lines_vbox = VBoxContainer.new()
	_lines_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lines_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_lines_vbox)

	root.add_child(HSeparator.new())

	_total_lbl = Label.new()
	_total_lbl.add_theme_font_size_override("font_size", 20)
	_total_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	root.add_child(_total_lbl)

	_cash_lbl = Label.new()
	root.add_child(_cash_lbl)

	_change_due_lbl = Label.new()
	_change_due_lbl.add_theme_color_override("font_color", UITheme.COLOR_EMERALD)
	root.add_child(_change_due_lbl)

	var change_row := HBoxContainer.new()
	change_row.add_theme_constant_override("separation", 8)
	root.add_child(change_row)

	_change_spin = SpinBox.new()
	_change_spin.min_value = 0.0
	_change_spin.max_value = 100.0
	_change_spin.step = 0.1
	_change_spin.suffix = " €"
	_change_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	change_row.add_child(_change_spin)

	for coin: float in [0.1, 0.5, 1.0, 2.0]:
		var btn_coin := Button.new()
		btn_coin.text = "+%.2f" % coin
		UIUtils.wire_button(self, btn_coin, func() -> void:
			_change_spin.value = GameConstants.round_money(_change_spin.value + coin)
		)
		change_row.add_child(btn_coin)

	_btn_exact = Button.new()
	_btn_exact.text = "="
	UIUtils.wire_button(self, _btn_exact, func() -> void:
		_change_spin.value = _change_due
	)
	change_row.add_child(_btn_exact)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	root.add_child(actions)

	_btn_cancel = Button.new()
	UITheme.style_danger_button(_btn_cancel)
	UIUtils.wire_button(self, _btn_cancel, _on_cancel_pressed)
	actions.add_child(_btn_cancel)

	_btn_card = Button.new()
	UITheme.style_primary_button(_btn_card)
	UIUtils.wire_button(self, _btn_card, _on_card_pressed)
	actions.add_child(_btn_card)

	_btn_cash = Button.new()
	UITheme.style_success_button(_btn_cash)
	UIUtils.wire_button(self, _btn_cash, _on_cash_pressed)
	actions.add_child(_btn_cash)


func open_for_customer(customer_id: String) -> void:
	_customer_id = customer_id
	refresh()


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "CHECKOUT_TITLE")
	_btn_cancel.text = UIUtils.tr_key(self, "CHECKOUT_CANCEL")
	_btn_card.text = "%s (CB)" % UIUtils.tr_key(self, "CHECKOUT_CONFIRM")
	_btn_cash.text = "%s (€)" % UIUtils.tr_key(self, "CHECKOUT_CONFIRM")

	UIUtils.clear_children(_lines_vbox)
	var csys: CustomerSystem = UIUtils.get_system(self, "customers") as CustomerSystem
	var customer: Dictionary = {}
	if csys != null:
		if not _customer_id.is_empty():
			customer = csys.get_customer(_customer_id)
		if customer.is_empty():
			for c: Dictionary in csys.get_customers():
				if str(c.state) == GameConstants.CUSTOMER_PAYING:
					customer = c
					_customer_id = str(c.customer_id)
					break

	if customer.is_empty():
		_customer_lbl.text = UIUtils.tr_key(self, "COMMON_NONE")
		_total_lbl.text = UIUtils.tr_key(self, "CHECKOUT_TOTAL", {"amount": "0.00"})
		_cash_lbl.text = ""
		_change_due_lbl.text = ""
		_btn_card.disabled = true
		_btn_cash.disabled = true
		return

	var profile: Dictionary = DataLoader.get_customer_profile(str(customer.profile_id))
	var cname: String = UIUtils.loc_entry(self, profile) if not profile.is_empty() else _customer_id
	var takeaway: String = " (%s)" % UIUtils.tr_key(self, "CHECKOUT_TAKEAWAY") if customer.order.get("is_takeaway", false) else ""
	_customer_lbl.text = cname + takeaway

	for line: Dictionary in customer.order.get("lines", []):
		var prod: Dictionary = DataLoader.get_product(str(line.product_id))
		var row := HBoxContainer.new()
		var n := Label.new()
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.text = "%d × %s" % [int(line.quantity), UIUtils.loc_entry(self, prod)]
		row.add_child(n)
		var p := Label.new()
		p.text = UIUtils.format_money(self, float(line.price) * int(line.quantity))
		row.add_child(p)
		_lines_vbox.add_child(row)

	var bill: Dictionary = CustomerBrain.bill(csys, customer)
	var total: float = float(bill.total)
	_change_due = float(bill.change_due)
	var tendered: float = GameConstants.round_money(total + _change_due)

	_total_lbl.text = UIUtils.tr_key(self, "CHECKOUT_TOTAL", {"amount": "%.2f" % total})
	_cash_lbl.text = UIUtils.tr_key(self, "CHECKOUT_CASH_GIVEN", {"amount": "%.2f" % tendered})
	_change_due_lbl.text = UIUtils.tr_key(self, "CHECKOUT_CHANGE_DUE", {"amount": "%.2f" % _change_due})
	_change_spin.value = _change_due
	_btn_card.disabled = false
	_btn_cash.disabled = false


func _on_card_pressed() -> void:
	if _customer_id.is_empty():
		return
	UIUtils.submit(self, CommandTypes.CMD_CHECKOUT_CUSTOMER, {
		"customer_id": _customer_id,
		"phase": CommandTypes.CHECKOUT_CONFIRM,
	})


func _on_cash_pressed() -> void:
	if _customer_id.is_empty():
		return
	UIUtils.submit(self, CommandTypes.CMD_CHECKOUT_CUSTOMER, {
		"customer_id": _customer_id,
		"phase": CommandTypes.CHECKOUT_CONFIRM,
		"change_given": GameConstants.round_money(_change_spin.value),
	})


func _on_cancel_pressed() -> void:
	if not _customer_id.is_empty():
		UIUtils.submit(self, CommandTypes.CMD_CHECKOUT_CUSTOMER, {
			"customer_id": _customer_id,
			"phase": CommandTypes.CHECKOUT_CANCEL,
		})
	_close()


func _on_checkout_completed(cid: String, _total: float, _tip: float, _peer: int) -> void:
	if cid == _customer_id and visible:
		_close()


func _on_checkout_cancelled(cid: String) -> void:
	if cid == _customer_id and visible:
		_close()


func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()


func _close() -> void:
	_customer_id = ""
	hide()
	closed.emit()
