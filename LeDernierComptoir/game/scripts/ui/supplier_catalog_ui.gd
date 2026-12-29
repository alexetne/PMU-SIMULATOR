class_name SupplierCatalogUI
extends Control
## Catalogue fournisseurs : 3 onglets, panier de cartons, livraisons en cours et litiges.

signal closed

var _title_lbl: Label
var _btn_close: Button
var _tabs: TabContainer
var _pending_title: Label
var _pending_vbox: VBoxContainer
var _history_title: Label
var _history_vbox: VBoxContainer

var _carts: Dictionary[String, Dictionary] = {}
var _supplier_summary_labels: Dictionary[String, Label] = {}
var _supplier_order_btns: Dictionary[String, Button] = {}
var _qty_labels: Dictionary[String, Label] = {}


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
		["locale_changed", _on_event_refresh],
		["supplier_order_placed", _on_event_refresh],
		["delivery_arrived", _on_event_refresh_2],
		["discrepancy_reported", _on_event_refresh_2],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_event_refresh)
	bus.supplier_order_placed.connect(_on_event_refresh)
	bus.delivery_arrived.connect(_on_event_refresh_2)
	bus.discrepancy_reported.connect(_on_event_refresh_2)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(980, 620), Vector2(0.07, 0.07))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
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

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_stretch_ratio = 1.65
	body.add_child(_tabs)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 1.0
	right_col.add_theme_constant_override("separation", 8)
	body.add_child(right_col)

	_pending_title = Label.new()
	UITheme.style_title_label(_pending_title, 18)
	right_col.add_child(_pending_title)

	var pending_scroll := ScrollContainer.new()
	pending_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(pending_scroll)
	_pending_vbox = VBoxContainer.new()
	_pending_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending_vbox.add_theme_constant_override("separation", 6)
	pending_scroll.add_child(_pending_vbox)

	right_col.add_child(HSeparator.new())

	_history_title = Label.new()
	UITheme.style_title_label(_history_title, 18)
	right_col.add_child(_history_title)

	var hist_scroll := ScrollContainer.new()
	hist_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(hist_scroll)
	_history_vbox = VBoxContainer.new()
	_history_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history_vbox.add_theme_constant_override("separation", 6)
	hist_scroll.add_child(_history_vbox)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "SUPPLIERS_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")
	_pending_title.text = UIUtils.tr_key(self, "SUPPLIERS_PENDING")
	_history_title.text = UIUtils.tr_key(self, "SUPPLIERS_REPORT")

	var prev_tab: int = maxi(0, _tabs.current_tab)
	UIUtils.clear_children(_tabs)
	_supplier_summary_labels.clear()
	_supplier_order_btns.clear()
	_qty_labels.clear()

	var suppliers: Array[Dictionary] = DataLoader.get_all_suppliers()
	for i: int in suppliers.size():
		_build_supplier_tab(suppliers[i], i)
	if prev_tab < _tabs.get_tab_count():
		_tabs.current_tab = prev_tab

	_refresh_deliveries()


func _build_supplier_tab(sup: Dictionary, tab_idx: int) -> void:
	var sid: String = str(sup.id)
	if not _carts.has(sid):
		_carts[sid] = {}
	var tab := VBoxContainer.new()
	tab.name = sid
	tab.add_theme_constant_override("separation", 8)
	_tabs.add_child(tab)
	_tabs.set_tab_title(tab_idx, UIUtils.loc_entry(self, sup))

	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.text = UIUtils.loc_entry(self, sup, "description")
	UITheme.style_subtitle_label(desc, 13)
	tab.add_child(desc)

	var meta := Label.new()
	meta.text = "%s · %s · %s · %s" % [
		UIUtils.tr_key(self, "SUPPLIERS_CONTACT", {"name": str(sup.contact_name)}),
		UIUtils.tr_key(self, "SUPPLIERS_DELIVERY_FEE", {"fee": "%.2f" % float(sup.delivery_fee)}),
		UIUtils.tr_key(self, "SUPPLIERS_LEAD_TIME", {"seconds": int(sup.lead_time_sec)}),
		UIUtils.tr_key(self, "SUPPLIERS_MIN_ORDER", {"count": int(sup.min_order_qty)}),
	]
	meta.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	meta.add_theme_font_size_override("font_size", 13)
	tab.add_child(meta)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	for pid_v: Variant in sup.product_ids:
		var pid: String = str(pid_v)
		var prod: Dictionary = DataLoader.get_product(pid)
		if prod.is_empty():
			continue
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style())
		list.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var p_info := VBoxContainer.new()
		p_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(p_info)
		var p_name := Label.new()
		p_name.text = UIUtils.loc_entry(self, prod)
		p_info.add_child(p_name)
		var crate_cost: float = GameConstants.round_money(float(prod.wholesale_price) * int(prod.crate_qty))
		var p_sub := Label.new()
		p_sub.text = "%s · %s" % [
			UIUtils.tr_key(self, "SUPPLIERS_CRATE_SIZE", {"quantity": int(prod.crate_qty)}),
			UIUtils.format_money(self, crate_cost),
		]
		UITheme.style_subtitle_label(p_sub, 13)
		p_info.add_child(p_sub)

		var btn_minus := Button.new()
		btn_minus.text = "−"
		btn_minus.custom_minimum_size = Vector2(36, 32)
		UIUtils.wire_button(self, btn_minus, func() -> void: _adjust_cart(sid, pid, -1))
		row.add_child(btn_minus)

		var qty_lbl := Label.new()
		qty_lbl.custom_minimum_size = Vector2(36, 0)
		qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(qty_lbl)
		_qty_labels[sid + ":" + pid] = qty_lbl

		var btn_plus := Button.new()
		btn_plus.text = "+"
		btn_plus.custom_minimum_size = Vector2(36, 32)
		UIUtils.wire_button(self, btn_plus, func() -> void: _adjust_cart(sid, pid, 1))
		row.add_child(btn_plus)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	tab.add_child(footer)

	var sum_lbl := Label.new()
	sum_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(sum_lbl)
	_supplier_summary_labels[sid] = sum_lbl

	var btn_clear := Button.new()
	btn_clear.text = UIUtils.tr_key(self, "COMMON_RESET")
	UIUtils.wire_button(self, btn_clear, func() -> void:
		_carts[sid].clear()
		_update_cart_ui(sid)
	)
	footer.add_child(btn_clear)

	var btn_order := Button.new()
	btn_order.text = UIUtils.tr_key(self, "SUPPLIERS_ORDER")
	UITheme.style_success_button(btn_order)
	UIUtils.wire_button(self, btn_order, func() -> void: _place_order(sid))
	footer.add_child(btn_order)
	_supplier_order_btns[sid] = btn_order

	_update_cart_ui(sid)


func _adjust_cart(sid: String, pid: String, delta: int) -> void:
	var cart: Dictionary = _carts.get(sid, {})
	var next: int = maxi(0, int(cart.get(pid, 0)) + delta)
	if next == 0:
		cart.erase(pid)
	else:
		cart[pid] = next
	_carts[sid] = cart
	_update_cart_ui(sid)


func _update_cart_ui(sid: String) -> void:
	var sup: Dictionary = DataLoader.get_supplier(sid)
	var cart: Dictionary = _carts.get(sid, {})
	var total_crates: int = 0
	var subtotal: float = 0.0
	for pid_v: Variant in sup.get("product_ids", []):
		var pid: String = str(pid_v)
		var q: int = int(cart.get(pid, 0))
		if _qty_labels.has(sid + ":" + pid):
			_qty_labels[sid + ":" + pid].text = str(q)
		if q > 0:
			var prod: Dictionary = DataLoader.get_product(pid)
			total_crates += q
			subtotal += float(prod.wholesale_price) * int(prod.crate_qty) * q
	var upgrades: UpgradeSystem = UIUtils.get_system(self, "upgrades") as UpgradeSystem
	var fee_mult: float = upgrades.get_modifier("delivery_fee_mult", 1.0) if upgrades != null else 1.0
	var fee: float = GameConstants.round_money(float(sup.get("delivery_fee", 0.0)) * fee_mult)
	var grand_total: float = GameConstants.round_money(subtotal + fee) if total_crates > 0 else 0.0
	var min_qty: int = int(sup.get("min_order_qty", 1))

	if _supplier_summary_labels.has(sid):
		if total_crates == 0:
			_supplier_summary_labels[sid].text = UIUtils.tr_key(self, "SUPPLIERS_CART_EMPTY")
		else:
			_supplier_summary_labels[sid].text = "%s: %s (%d/%d)" % [
				UIUtils.tr_key(self, "COMMON_TOTAL"), UIUtils.format_money(self, grand_total), total_crates, min_qty
			]
	if _supplier_order_btns.has(sid):
		_supplier_order_btns[sid].disabled = total_crates < min_qty


func _place_order(sid: String) -> void:
	var cart: Dictionary = _carts.get(sid, {}).duplicate()
	if cart.is_empty():
		return
	UIUtils.submit(self, CommandTypes.CMD_ORDER_SUPPLIER, {"supplier_id": sid, "items": cart})
	_carts[sid].clear()
	_update_cart_ui(sid)


func _refresh_deliveries() -> void:
	UIUtils.clear_children(_pending_vbox)
	UIUtils.clear_children(_history_vbox)
	var ssys: SupplierSystem = UIUtils.get_system(self, "suppliers") as SupplierSystem
	if ssys == null:
		return

	var pending: Array[Dictionary] = ssys.get_pending_orders()
	if pending.is_empty():
		var lbl := Label.new()
		lbl.text = UIUtils.tr_key(self, "SUPPLIERS_NO_PENDING")
		UITheme.style_subtitle_label(lbl, 13)
		_pending_vbox.add_child(lbl)
	else:
		for order: Dictionary in pending:
			var sup: Dictionary = DataLoader.get_supplier(str(order.supplier_id))
			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", UITheme.make_card_style())
			var lbl := Label.new()
			lbl.text = "%s — %s\n%s" % [
				UIUtils.loc_entry(self, sup),
				UIUtils.format_money(self, float(order.total)),
				UIUtils.tr_key(self, "SUPPLIERS_ETA", {"seconds": ceili(float(order.eta_sec))}),
			]
			lbl.add_theme_font_size_override("font_size", 13)
			card.add_child(lbl)
			_pending_vbox.add_child(card)

	var history: Array[Dictionary] = ssys.get_order_history()
	history.reverse()
	for order: Dictionary in history:
		var sup: Dictionary = DataLoader.get_supplier(str(order.supplier_id))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style())
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 4)
		card.add_child(vbox)

		var err_type: String = str(order.get("error_type", ""))
		var head := Label.new()
		head.add_theme_font_size_override("font_size", 13)
		head.text = "%s (%s) · %s" % [
			str(order.order_id), UIUtils.loc_entry(self, sup), UIUtils.format_money(self, float(order.total))
		]
		vbox.add_child(head)

		var can_claim: bool = err_type not in ["", "late"] \
				and not bool(order.get("reported", false)) \
				and not bool(order.get("expired", false))
		if can_claim:
			var err_lbl := Label.new()
			err_lbl.add_theme_font_size_override("font_size", 12)
			err_lbl.add_theme_color_override("font_color", UITheme.COLOR_AMBER)
			err_lbl.text = UIUtils.tr_key(self, "DELIVERY_ERROR_" + err_type.to_upper())
			vbox.add_child(err_lbl)

			var btn_report := Button.new()
			btn_report.text = UIUtils.tr_key(self, "SUPPLIERS_REPORT")
			UITheme.style_primary_button(btn_report)
			var oid: String = str(order.order_id)
			var delivered: Dictionary = order.get("delivered", {}).duplicate()
			UIUtils.wire_button(self, btn_report, func() -> void:
				UIUtils.submit(self, CommandTypes.CMD_REPORT_DISCREPANCY, {"order_id": oid, "counted": delivered})
			)
			vbox.add_child(btn_report)
		elif bool(order.get("reported", false)):
			var done_lbl := Label.new()
			done_lbl.add_theme_font_size_override("font_size", 12)
			done_lbl.add_theme_color_override("font_color", UITheme.COLOR_EMERALD)
			done_lbl.text = UIUtils.tr_key(self, "SUPPLIERS_REFUND", {"amount": "%.2f" % float(order.get("refund", 0.0))})
			vbox.add_child(done_lbl)
		_history_vbox.add_child(card)


func _on_event_refresh(_arg: Variant = null) -> void:
	if visible:
		refresh()


func _on_event_refresh_2(_a: Variant = null, _b: Variant = null) -> void:
	if visible:
		refresh()


func _close() -> void:
	hide()
	closed.emit()
