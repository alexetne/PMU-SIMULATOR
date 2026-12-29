class_name UpgradeTreeUI
extends Control
## Arbre d'améliorations : 7 branches, 24 améliorations, prérequis, effets et achat.

signal closed

var _title_lbl: Label
var _cash_lbl: Label
var _btn_close: Button
var _tabs: TabContainer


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
	bus.upgrade_purchased.connect(_on_refresh_2)
	bus.cash_changed.connect(_on_refresh_3)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(960, 620), Vector2(0.07, 0.07))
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

	_cash_lbl = Label.new()
	_cash_lbl.add_theme_color_override("font_color", UITheme.COLOR_EMERALD)
	header.add_child(_cash_lbl)

	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "UPGRADES_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem
	var upgrades: UpgradeSystem = UIUtils.get_system(self, "upgrades") as UpgradeSystem
	var cash: float = econ.get_cash() if econ != null else 0.0
	_cash_lbl.text = "%s: %s" % [UIUtils.tr_key(self, "HUD_CASH"), UIUtils.format_money(self, cash)]

	var prev_tab: int = maxi(0, _tabs.current_tab)
	UIUtils.clear_children(_tabs)

	var all_upgrades: Array[Dictionary] = DataLoader.get_all_upgrades()
	for i: int in GameConstants.UPGRADE_BRANCHES.size():
		var branch: String = GameConstants.UPGRADE_BRANCHES[i]
		var scroll := ScrollContainer.new()
		scroll.name = branch
		_tabs.add_child(scroll)
		_tabs.set_tab_title(i, UIUtils.tr_key(self, "BRANCH_" + branch.to_upper()))

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 10)
		scroll.add_child(vbox)

		var branch_items: Array[Dictionary] = []
		for u: Dictionary in all_upgrades:
			if str(u.branch) == branch:
				branch_items.append(u)
		branch_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.tier) < int(b.tier))

		for u: Dictionary in branch_items:
			_add_upgrade_card(vbox, u, upgrades, econ)

	if prev_tab < _tabs.get_tab_count():
		_tabs.current_tab = prev_tab


func _add_upgrade_card(parent: VBoxContainer, up: Dictionary, upgrades: UpgradeSystem, econ: EconomySystem) -> void:
	var uid: String = str(up.id)
	var owned: bool = upgrades != null and upgrades.has_upgrade(uid)
	var missing_prereqs: PackedStringArray = []
	for req_v: Variant in up.get("prerequisites", []):
		var req_id: String = str(req_v)
		if upgrades == null or not upgrades.has_upgrade(req_id):
			var req_up: Dictionary = DataLoader.get_upgrade(req_id)
			missing_prereqs.append(UIUtils.loc_entry(self, req_up) if not req_up.is_empty() else req_id)
	var locked: bool = not owned and not missing_prereqs.is_empty()
	var affordable: bool = econ == null or econ.can_afford(float(up.cost))

	var border_col: Color = UITheme.COLOR_EMERALD if owned else (UITheme.COLOR_WALNUT_LIGHT if locked else UITheme.COLOR_BRASS)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(border_col))
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	var title := Label.new()
	title.text = "[%s] %s" % [
		UIUtils.tr_key(self, "UPGRADES_TIER", {"tier": int(up.tier)}),
		UIUtils.loc_entry(self, up),
	]
	title.add_theme_color_override("font_color", UITheme.COLOR_EMERALD if owned else UITheme.COLOR_BRASS_BRIGHT)
	info.add_child(title)

	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.text = UIUtils.loc_entry(self, up, "description")
	UITheme.style_subtitle_label(desc, 13)
	info.add_child(desc)

	var eff_lbl := Label.new()
	eff_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	eff_lbl.add_theme_font_size_override("font_size", 13)
	eff_lbl.text = "%s: %s" % [UIUtils.tr_key(self, "UPGRADES_EFFECTS"), _format_effects(up.get("effects", {}))]
	info.add_child(eff_lbl)

	if locked:
		var req_lbl := Label.new()
		req_lbl.add_theme_font_size_override("font_size", 12)
		req_lbl.add_theme_color_override("font_color", UITheme.COLOR_AMBER)
		req_lbl.text = UIUtils.tr_key(self, "UPGRADES_LOCKED", {"names": ", ".join(missing_prereqs)})
		info.add_child(req_lbl)

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(170, 42)
	if owned:
		btn.text = UIUtils.tr_key(self, "UPGRADES_OWNED")
		btn.disabled = true
	elif locked:
		btn.text = UIUtils.tr_key(self, "COMMON_LOCKED")
		btn.disabled = true
	else:
		btn.text = UIUtils.tr_key(self, "UPGRADES_BUY", {"cost": "%.0f" % float(up.cost)})
		btn.disabled = not affordable
		if affordable:
			UITheme.style_primary_button(btn)
	UIUtils.wire_button(self, btn, func() -> void:
		UIUtils.submit(self, CommandTypes.CMD_BUY_UPGRADE, {"upgrade_id": uid})
	)
	row.add_child(btn)


func _format_effects(effects: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key_v: Variant in effects:
		var k: String = str(key_v)
		var v: Variant = effects[key_v]
		var nice_key: String = k.replace("_", " ").capitalize()
		if v is bool:
			parts.append("%s ✓" % nice_key)
		elif k.ends_with("_mult"):
			parts.append("%s ×%.2f" % [nice_key, float(v)])
		elif k.ends_with("_bonus"):
			parts.append("%s +%.2f" % [nice_key, float(v)])
		else:
			parts.append("%s: %s" % [nice_key, str(v)])
	return " · ".join(parts)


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
