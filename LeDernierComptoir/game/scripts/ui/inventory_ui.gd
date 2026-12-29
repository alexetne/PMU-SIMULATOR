class_name InventoryUI
extends Control
## Gestion des stocks (18 SKUs) : réserve, rayon, péremption, prix de vente et seuils d'alerte.

signal closed

var _title_lbl: Label
var _cap_lbl: Label
var _btn_close: Button
var _list_vbox: VBoxContainer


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
		["locale_changed", _on_refresh_event],
		["stock_changed", _on_stock_changed],
		["price_changed", _on_price_changed],
		["reorder_threshold_changed", _on_threshold_changed],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_refresh_event)
	bus.stock_changed.connect(_on_stock_changed)
	bus.price_changed.connect(_on_price_changed)
	bus.reorder_threshold_changed.connect(_on_threshold_changed)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(960, 600), Vector2(0.08, 0.08))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	win.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)

	_cap_lbl = Label.new()
	UITheme.style_subtitle_label(_cap_lbl, 15)
	header.add_child(_cap_lbl)

	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	root.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_vbox)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "INVENTORY_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")

	var inv: InventorySystem = UIUtils.get_system(self, "inventory") as InventorySystem
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	var products: Array[Dictionary] = DataLoader.get_all_products()

	var used_reserve: int = 0
	var max_reserve: int = inv.get_reserve_capacity() if inv != null else 160
	if inv != null:
		for p: Dictionary in products:
			used_reserve += inv.get_quantity(p.id, GameConstants.LOCATION_RESERVE)
	_cap_lbl.text = UIUtils.tr_key(self, "INVENTORY_CAPACITY", {"used": used_reserve, "max": max_reserve})

	UIUtils.clear_children(_list_vbox)
	for p: Dictionary in products:
		_add_product_row(p, inv, econ)


func _add_product_row(p: Dictionary, inv: InventorySystem, econ: EconomySystem) -> void:
	var pid: String = str(p.id)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style())
	_list_vbox.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	# Nom + catégorie + péremption
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl := Label.new()
	var age_tag: String = " [18+]" if p.get("requires_age_check", false) else ""
	name_lbl.text = "%s%s" % [UIUtils.loc_entry(self, p), age_tag]
	name_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	info.add_child(name_lbl)

	var cat_txt: String = UIUtils.tr_key(self, "CATEGORY_" + str(p.category).to_upper())
	var perish_days: int = int(p.get("perishable_days", 0))
	var perish_txt: String = UIUtils.tr_key(self, "INVENTORY_EXPIRES_IN", {"days": perish_days}) if perish_days > 0 else UIUtils.tr_key(self, "INVENTORY_NOT_PERISHABLE")
	var sub_lbl := Label.new()
	sub_lbl.text = "%s · %s · %s" % [
		cat_txt, perish_txt, UIUtils.tr_key(self, "INVENTORY_SUGGESTED_PRICE", {"price": "%.2f" % float(p.default_retail_price)})
	]
	UITheme.style_subtitle_label(sub_lbl, 13)
	info.add_child(sub_lbl)

	# Stock Réserve / Rayon
	var res_qty: int = inv.get_quantity(pid, GameConstants.LOCATION_RESERVE) if inv != null else 0
	var shelf_qty: int = inv.get_quantity(pid, GameConstants.LOCATION_SHELF) if inv != null else 0
	var shelf_cap: int = inv.get_shelf_capacity(pid) if inv != null else int(p.shelf_capacity)

	var stock_lbl := Label.new()
	stock_lbl.custom_minimum_size = Vector2(180, 0)
	stock_lbl.text = "%s: %d\n%s: %d/%d" % [
		UIUtils.tr_key(self, "INVENTORY_RESERVE"), res_qty,
		UIUtils.tr_key(self, "INVENTORY_SHELF"), shelf_qty, shelf_cap,
	]
	if shelf_qty == 0:
		stock_lbl.add_theme_color_override("font_color", UITheme.COLOR_BORDEAUX)
	row.add_child(stock_lbl)

	# Prix de vente
	var price_box := VBoxContainer.new()
	row.add_child(price_box)
	var price_lbl := Label.new()
	price_lbl.text = UIUtils.tr_key(self, "INVENTORY_RETAIL_PRICE")
	UITheme.style_subtitle_label(price_lbl, 12)
	price_box.add_child(price_lbl)
	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 4)
	price_box.add_child(price_row)
	var price_spin := SpinBox.new()
	price_spin.min_value = 0.5
	price_spin.max_value = 30.0
	price_spin.step = 0.1
	price_spin.suffix = " €"
	price_spin.custom_minimum_size = Vector2(105, 0)
	price_spin.value = econ.get_price(pid) if econ != null else float(p.default_retail_price)
	price_row.add_child(price_spin)
	var btn_price := Button.new()
	btn_price.text = UIUtils.tr_key(self, "COMMON_APPLY")
	UIUtils.wire_button(self, btn_price, func() -> void:
		UIUtils.submit(self, CommandTypes.CMD_SET_PRICE, {"product_id": pid, "price": price_spin.value})
	)
	price_row.add_child(btn_price)

	# Seuil d'alerte
	var thr_box := VBoxContainer.new()
	row.add_child(thr_box)
	var thr_lbl := Label.new()
	thr_lbl.text = UIUtils.tr_key(self, "INVENTORY_THRESHOLD")
	UITheme.style_subtitle_label(thr_lbl, 12)
	thr_box.add_child(thr_lbl)
	var thr_row := HBoxContainer.new()
	thr_row.add_theme_constant_override("separation", 4)
	thr_box.add_child(thr_row)
	var thr_spin := SpinBox.new()
	thr_spin.min_value = 0
	thr_spin.max_value = 200
	thr_spin.step = 1
	thr_spin.custom_minimum_size = Vector2(85, 0)
	thr_spin.value = inv.get_reorder_threshold(pid) if inv != null else 0
	thr_row.add_child(thr_spin)
	var btn_thr := Button.new()
	btn_thr.text = UIUtils.tr_key(self, "COMMON_OK")
	UIUtils.wire_button(self, btn_thr, func() -> void:
		UIUtils.submit(self, CommandTypes.CMD_SET_REORDER_THRESHOLD, {"product_id": pid, "threshold": int(thr_spin.value)})
	)
	thr_row.add_child(btn_thr)


func _on_refresh_event(_arg: Variant = null) -> void:
	if visible:
		refresh()


func _on_stock_changed(_pid: String, _loc: String, _qty: int) -> void:
	if visible:
		refresh()


func _on_price_changed(_pid: String, _old: float, _new: float) -> void:
	if visible:
		refresh()


func _on_threshold_changed(_pid: String, _thr: int) -> void:
	if visible:
		refresh()


func _close() -> void:
	hide()
	closed.emit()
