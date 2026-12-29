class_name EventModalUI
extends Control
## Événement aléatoire comique : description, choix du joueur et résultat immédiat.

signal closed

var _event_id: String = ""
var _resolved_result_text: String = ""
var _header_lbl: Label
var _title_lbl: Label
var _desc_lbl: RichTextLabel
var _choices_vbox: VBoxContainer
var _btn_close: Button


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
	if bus.game_event_resolved.is_connected(_on_event_resolved):
		bus.game_event_resolved.disconnect(_on_event_resolved)


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_locale_changed)
	bus.game_event_resolved.connect(_on_event_resolved)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(620, 420), Vector2(0.20, 0.20))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	_header_lbl = Label.new()
	_header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_subtitle_label(_header_lbl, 14)
	root.add_child(_header_lbl)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_title_label(_title_lbl, 24)
	root.add_child(_title_lbl)

	root.add_child(HSeparator.new())

	_desc_lbl = RichTextLabel.new()
	_desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_desc_lbl.custom_minimum_size = Vector2(0, 110)
	root.add_child(_desc_lbl)

	_choices_vbox = VBoxContainer.new()
	_choices_vbox.add_theme_constant_override("separation", 8)
	root.add_child(_choices_vbox)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(footer)
	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	footer.add_child(_btn_close)


func open_event(event: Dictionary) -> void:
	_event_id = str(event.get("event_id", event.get("id", "")))
	_resolved_result_text = ""
	refresh()


func refresh() -> void:
	_header_lbl.text = UIUtils.tr_key(self, "EVENT_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CONTINUE" if not _resolved_result_text.is_empty() else "COMMON_CLOSE")
	UIUtils.clear_children(_choices_vbox)

	var entry: Dictionary = DataLoader.get_event(_event_id)
	if entry.is_empty():
		_title_lbl.text = UIUtils.tr_key(self, "EVENT_TITLE")
		_desc_lbl.text = ""
		return

	_title_lbl.text = UIUtils.loc_entry(self, entry)
	if not _resolved_result_text.is_empty():
		_desc_lbl.text = _resolved_result_text
		return

	_desc_lbl.text = UIUtils.loc_entry(self, entry, "description")
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem

	for choice: Dictionary in entry.get("choices", []):
		var cid: String = str(choice.id)
		var label_txt: String = UIUtils.loc_entry(self, choice, "label")
		var cash_delta: float = float(choice.get("effects", {}).get("cash", 0.0))
		var affordable: bool = cash_delta >= 0.0 or econ == null or econ.can_afford(-cash_delta)
		if cash_delta != 0.0:
			label_txt += " (%+.2f €)" % cash_delta
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = label_txt
		btn.disabled = not affordable
		if affordable:
			UITheme.style_primary_button(btn)
		UIUtils.wire_button(self, btn, func() -> void:
			UIUtils.submit(self, CommandTypes.CMD_RESOLVE_EVENT, {
				"event_id": _event_id,
				"choice_id": cid,
			})
		)
		_choices_vbox.add_child(btn)


func _on_event_resolved(event_id: String, choice_id: String, _outcome: Dictionary) -> void:
	if event_id != _event_id or not visible:
		return
	if choice_id.is_empty():
		_resolved_result_text = UIUtils.tr_key(self, "EVENT_EXPIRED")
	else:
		var entry: Dictionary = DataLoader.get_event(event_id)
		for c: Dictionary in entry.get("choices", []):
			if str(c.id) == choice_id:
				_resolved_result_text = UIUtils.loc_entry(self, c, "result")
				break
	if _resolved_result_text.is_empty():
		_close()
	else:
		refresh()


func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()


func _close() -> void:
	_event_id = ""
	_resolved_result_text = ""
	hide()
	closed.emit()
