class_name ConstructionUI
extends Control
## Catalogue d'aménagement (meubles + mode construction 3D) et rénovations de surfaces/pièces.

signal closed

var _title_lbl: Label
var _help_lbl: Label
var _btn_move_mode: Button
var _btn_close: Button
var _tabs: TabContainer
var _furn_vbox: VBoxContainer
var _reno_vbox: VBoxContainer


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
		["surface_renovated", _on_refresh_2],
		["upgrade_purchased", _on_refresh_2],
		["cash_changed", _on_refresh_3],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_refresh)
	bus.surface_renovated.connect(_on_refresh_2)
	bus.upgrade_purchased.connect(_on_refresh_2)
	bus.cash_changed.connect(_on_refresh_3)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(920, 600), Vector2(0.09, 0.08))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	win.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)

	_btn_move_mode = Button.new()
	UIUtils.wire_button(self, _btn_move_mode, func() -> void: _enter_build_mode(""))
	header.add_child(_btn_move_mode)

	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	_help_lbl = Label.new()
	UITheme.style_subtitle_label(_help_lbl, 13)
	root.add_child(_help_lbl)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)

	var f_scroll := ScrollContainer.new()
	f_scroll.name = "FurnitureTab"
	_tabs.add_child(f_scroll)
	_furn_vbox = VBoxContainer.new()
	_furn_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_furn_vbox.add_theme_constant_override("separation", 8)
	f_scroll.add_child(_furn_vbox)

	var r_scroll := ScrollContainer.new()
	r_scroll.name = "RenovationsTab"
	_tabs.add_child(r_scroll)
	_reno_vbox = VBoxContainer.new()
	_reno_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reno_vbox.add_theme_constant_override("separation", 8)
	r_scroll.add_child(_reno_vbox)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "CONSTRUCTION_TITLE")
	_btn_move_mode.text = UIUtils.tr_key(self, "CONSTRUCTION_MOVE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")
	_help_lbl.text = "%s ([%s/%s] %s · [Esc] %s)" % [
		UIUtils.tr_key(self, "CONSTRUCTION_HELP"),
		UIUtils.get_action_key_label("rotate_left"),
		UIUtils.get_action_key_label("rotate_right"),
		UIUtils.tr_key(self, "ACTION_ROTATE"),
		UIUtils.tr_key(self, "COMMON_CANCEL"),
	]
	_tabs.set_tab_title(0, UIUtils.tr_key(self, "CONSTRUCTION_FURNITURE"))
	_tabs.set_tab_title(1, UIUtils.tr_key(self, "CONSTRUCTION_RENOVATIONS"))

	var upgrades: UpgradeSystem = UIUtils.get_system(self, "upgrades") as UpgradeSystem
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	var cons: ConstructionSystem = UIUtils.get_system(self, "construction") as ConstructionSystem

	_populate_furniture(upgrades, econ)
	_populate_renovations(upgrades, econ, cons)


func _populate_furniture(upgrades: UpgradeSystem, econ: EconomySystem) -> void:
	UIUtils.clear_children(_furn_vbox)
	var by_cat: Dictionary[String, Array] = {}
	for item: Dictionary in DataLoader.get_all_furniture():
		var cat: String = str(item.get("category", "other"))
		by_cat.get_or_add(cat, []).append(item)

	for cat: String in by_cat:
		var cat_lbl := Label.new()
		cat_lbl.text = cat.capitalize()
		UITheme.style_title_label(cat_lbl, 18)
		_furn_vbox.add_child(cat_lbl)

		for item: Dictionary in by_cat[cat]:
			var fid: String = str(item.id)
			var req: String = str(item.get("requires_upgrade", ""))
			var unlocked: bool = req.is_empty() or (upgrades != null and upgrades.has_upgrade(req))
			var affordable: bool = econ == null or econ.can_afford(float(item.cost))

			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", UITheme.make_card_style())
			_furn_vbox.add_child(card)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			card.add_child(row)

			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(info)
			var title := Label.new()
			title.text = UIUtils.loc_entry(self, item)
			title.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
			info.add_child(title)

			var zone_txt: String = UIUtils.tr_key(self, "CONSTRUCTION_ZONE_" + str(item.zone).to_upper())
			var meta_parts: PackedStringArray = [
				zone_txt,
				UIUtils.tr_key(self, "CONSTRUCTION_APPEAL", {"value": "%.1f" % float(item.appeal_bonus)}),
			]
			if str(item.get("capacity_type", "")) == "seats" and int(item.get("capacity_bonus", 0)) > 0:
				meta_parts.append(UIUtils.tr_key(self, "CONSTRUCTION_SEATS", {"count": int(item.capacity_bonus)}))
			if not unlocked:
				var req_up: Dictionary = DataLoader.get_upgrade(req)
				meta_parts.append(UIUtils.tr_key(self, "COMMON_REQUIRES", {"name": UIUtils.loc_entry(self, req_up)}))
			var sub := Label.new()
			sub.text = " · ".join(meta_parts)
			UITheme.style_subtitle_label(sub, 13)
			info.add_child(sub)

			var btn := Button.new()
			btn.text = "%s (%s)" % [UIUtils.tr_key(self, "CONSTRUCTION_PLACE"), UIUtils.format_money(self, float(item.cost))]
			btn.disabled = not unlocked or not affordable
			if unlocked and affordable:
				UITheme.style_primary_button(btn)
			UIUtils.wire_button(self, btn, func() -> void: _enter_build_mode(fid))
			row.add_child(btn)


func _populate_renovations(upgrades: UpgradeSystem, econ: EconomySystem, cons: ConstructionSystem) -> void:
	UIUtils.clear_children(_reno_vbox)
	var surfaces: Dictionary = cons.get_surfaces() if cons != null else {}
	var order: Array[String] = ["wall", "floor", "facade", "lighting", "room"]

	for stype: String in order:
		var head := Label.new()
		head.text = UIUtils.tr_key(self, "CONSTRUCTION_" + stype.to_upper())
		UITheme.style_title_label(head, 18)
		_reno_vbox.add_child(head)

		for style: Dictionary in DataLoader.get_all_renovations():
			if str(style.type) != stype:
				continue
			var sid: String = str(style.id)
			var surface_key: String = str(style.room_id) if stype == "room" and str(style.get("room_id", "")) != "" else stype
			var is_current: bool = str(surfaces.get(surface_key, "")) == sid
			var req: String = str(style.get("requires_upgrade", ""))
			var unlocked: bool = req.is_empty() or (upgrades != null and upgrades.has_upgrade(req))
			var affordable: bool = econ == null or econ.can_afford(float(style.cost))

			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.COLOR_EMERALD if is_current else UITheme.COLOR_WALNUT_LIGHT))
			_reno_vbox.add_child(card)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			card.add_child(row)

			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(info)
			var title := Label.new()
			title.text = UIUtils.loc_entry(self, style)
			info.add_child(title)

			var sub := Label.new()
			var parts: PackedStringArray = [
				UIUtils.tr_key(self, "CONSTRUCTION_APPEAL", {"value": "%.1f" % float(style.appeal_bonus)})
			]
			if not unlocked:
				var req_up: Dictionary = DataLoader.get_upgrade(req)
				parts.append(UIUtils.tr_key(self, "COMMON_REQUIRES", {"name": UIUtils.loc_entry(self, req_up)}))
			sub.text = " · ".join(parts)
			UITheme.style_subtitle_label(sub, 13)
			info.add_child(sub)

			var btn := Button.new()
			if is_current:
				btn.text = UIUtils.tr_key(self, "CONSTRUCTION_CURRENT_STYLE")
				btn.disabled = true
			else:
				var cost_txt: String = UIUtils.tr_key(self, "COMMON_FREE") if float(style.cost) <= 0.0 else UIUtils.format_money(self, float(style.cost))
				btn.text = "%s (%s)" % [UIUtils.tr_key(self, "COMMON_APPLY"), cost_txt]
				btn.disabled = not unlocked or not affordable
				if unlocked and affordable:
					UITheme.style_primary_button(btn)
			UIUtils.wire_button(self, btn, func() -> void:
				UIUtils.submit(self, CommandTypes.CMD_RENOVATE_SURFACE, {"surface_id": surface_key, "style_id": sid})
			)
			row.add_child(btn)


func _enter_build_mode(furniture_id: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.build_mode_changed.emit(true, furniture_id)
	_close()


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
