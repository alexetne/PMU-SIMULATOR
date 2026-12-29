class_name SaveLoadUI
extends Control
## Gestion des sauvegardes : liste des emplacements, chargement, suppression et sauvegarde.

signal load_slot_requested(slot: String)
signal closed

var _allow_save: bool = false
var _title_lbl: Label
var _status_lbl: Label
var _save_bar: HBoxContainer
var _slot_input: LineEdit
var _btn_save: Button
var _btn_refresh: Button
var _btn_close: Button
var _list_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme()
	_build_ui()
	_refresh_texts()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.locale_changed.connect(_on_locale_changed)
		bus.save_completed.connect(_on_save_completed)
		bus.save_failed.connect(_on_save_failed)


func _exit_tree() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if bus.locale_changed.is_connected(_on_locale_changed):
		bus.locale_changed.disconnect(_on_locale_changed)
	if bus.save_completed.is_connected(_on_save_completed):
		bus.save_completed.disconnect(_on_save_completed)
	if bus.save_failed.is_connected(_on_save_failed):
		bus.save_failed.disconnect(_on_save_failed)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(680, 480), Vector2(0.18, 0.12))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)

	_btn_refresh = Button.new()
	UIUtils.wire_button(self, _btn_refresh, refresh_slots)
	header.add_child(_btn_refresh)

	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	root.add_child(HSeparator.new())

	# Barre de nouvelle sauvegarde (visible en jeu)
	_save_bar = HBoxContainer.new()
	_save_bar.add_theme_constant_override("separation", 10)
	root.add_child(_save_bar)

	_slot_input = LineEdit.new()
	_slot_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_input.text = "slot_1"
	_slot_input.max_length = 32
	_save_bar.add_child(_slot_input)

	_btn_save = Button.new()
	UITheme.style_success_button(_btn_save)
	UIUtils.wire_button(self, _btn_save, _on_save_pressed)
	_save_bar.add_child(_btn_save)

	_status_lbl = Label.new()
	UITheme.style_subtitle_label(_status_lbl, 14)
	root.add_child(_status_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_vbox)


func open_panel(allow_save: bool) -> void:
	_allow_save = allow_save
	_save_bar.visible = allow_save
	_status_lbl.text = ""
	_refresh_texts()
	refresh_slots()
	show()


func refresh_slots() -> void:
	UIUtils.clear_children(_list_vbox)
	var saver: Node = get_node_or_null("/root/SaveManager")
	var saves: Array = saver.call("list_saves") if saver != null and saver.has_method("list_saves") else []
	if saves.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.text = UIUtils.tr_key(self, "MENU_NO_SAVE")
		UITheme.style_subtitle_label(empty_lbl, 16)
		_list_vbox.add_child(empty_lbl)
		return
	saves.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("saved_at", "")) > str(b.get("saved_at", ""))
	)
	for entry: Dictionary in saves:
		_add_slot_row(entry)


func _add_slot_row(entry: Dictionary) -> void:
	var slot: String = str(entry.get("slot", ""))
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style())
	_list_vbox.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var title := Label.new()
	title.text = UIUtils.tr_key(self, "MENU_SAVE_SLOT", {"slot": slot})
	title.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	info.add_child(title)

	var sub := Label.new()
	var day: int = int(entry.get("day", 1))
	var cash: String = "%.2f" % float(entry.get("cash", 0.0))
	var schema: int = int(entry.get("schema_version", 2))
	var ts: String = str(entry.get("saved_at", ""))
	sub.text = "%s  ·  v%d  ·  %s" % [
		UIUtils.tr_key(self, "MENU_SAVE_INFO", {"day": day, "cash": cash}), schema, ts
	]
	UITheme.style_subtitle_label(sub, 13)
	info.add_child(sub)

	if _allow_save:
		var btn_overwrite := Button.new()
		btn_overwrite.text = UIUtils.tr_key(self, "COMMON_SAVE")
		UIUtils.wire_button(self, btn_overwrite, func() -> void: _save_to_slot(slot))
		row.add_child(btn_overwrite)

	var btn_load := Button.new()
	btn_load.text = UIUtils.tr_key(self, "COMMON_LOAD")
	UITheme.style_primary_button(btn_load)
	UIUtils.wire_button(self, btn_load, func() -> void:
		hide()
		load_slot_requested.emit(slot)
	)
	row.add_child(btn_load)

	var btn_del := Button.new()
	btn_del.text = UIUtils.tr_key(self, "COMMON_DELETE")
	UITheme.style_danger_button(btn_del)
	UIUtils.wire_button(self, btn_del, func() -> void: _delete_slot(slot))
	row.add_child(btn_del)


func _on_save_pressed() -> void:
	var raw: String = _slot_input.text.strip_edges().to_lower()
	var clean: String = ""
	for ch: String in raw:
		if ch in "abcdefghijklmnopqrstuvwxyz0123456789_-":
			clean += ch
		elif ch == " ":
			clean += "_"
	clean = clean.left(32)
	if clean.is_empty():
		clean = "slot_1"
	_slot_input.text = clean
	_save_to_slot(clean)


func _save_to_slot(slot: String) -> void:
	UIUtils.submit(self, CommandTypes.CMD_SAVE_GAME, {"slot": slot})


func _delete_slot(slot: String) -> void:
	var saver: Node = get_node_or_null("/root/SaveManager")
	if saver != null and saver.has_method("delete_save"):
		saver.call("delete_save", slot)
	refresh_slots()


func _on_save_completed(slot: String, _path: String) -> void:
	if visible:
		_status_lbl.text = "%s (%s)" % [UIUtils.tr_key(self, "TOAST_SAVED"), slot]
		refresh_slots()


func _on_save_failed(_slot: String, code: String) -> void:
	if visible:
		_status_lbl.text = UIUtils.tr_key(self, "RESULT_" + code)


func _close() -> void:
	hide()
	closed.emit()


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()
	if visible:
		refresh_slots()


func _refresh_texts() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "PAUSE_SAVE" if _allow_save else "MENU_LOAD_GAME")
	_btn_save.text = UIUtils.tr_key(self, "COMMON_SAVE")
	_btn_refresh.text = "↻"
	_btn_close.text = UIUtils.tr_key(self, "COMMON_BACK")
	_slot_input.placeholder_text = "slot_1"
