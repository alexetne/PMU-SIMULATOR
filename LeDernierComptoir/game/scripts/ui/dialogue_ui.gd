class_name DialogueUI
extends Control
## Dialogue interactif avec un habitant du village : répliques et choix multiples.

signal closed

var _dialogue_id: String = ""
var _speaker_id: String = ""
var _node_id: String = ""
var _speaker_lbl: Label
var _rel_lbl: Label
var _body_lbl: RichTextLabel
var _choices_vbox: VBoxContainer
var _btn_leave: Button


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
		["dialogue_node_changed", _on_node_changed],
		["dialogue_ended", _on_dialogue_ended],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_locale_changed)
	bus.dialogue_node_changed.connect(_on_node_changed)
	bus.dialogue_ended.connect(_on_dialogue_ended)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(680, 420), Vector2(0.18, 0.22))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_speaker_lbl = Label.new()
	_speaker_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_speaker_lbl, 24)
	header.add_child(_speaker_lbl)

	_rel_lbl = Label.new()
	UITheme.style_subtitle_label(_rel_lbl, 15)
	header.add_child(_rel_lbl)

	root.add_child(HSeparator.new())

	_body_lbl = RichTextLabel.new()
	_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_lbl.custom_minimum_size = Vector2(0, 120)
	root.add_child(_body_lbl)

	_choices_vbox = VBoxContainer.new()
	_choices_vbox.add_theme_constant_override("separation", 8)
	root.add_child(_choices_vbox)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(footer)
	_btn_leave = Button.new()
	UIUtils.wire_button(self, _btn_leave, _close)
	footer.add_child(_btn_leave)


func open_dialogue(dialogue_id: String, speaker_id: String) -> void:
	_dialogue_id = dialogue_id
	_speaker_id = speaker_id
	var narrative: NarrativeSystem = UIUtils.get_system(self, "narrative") as NarrativeSystem
	var net: Node = get_node_or_null("/root/NetworkManager")
	var peer_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if narrative != null:
		var active: Dictionary = narrative.get_active_dialogue(peer_id)
		if not active.is_empty():
			_node_id = str(active.get("node_id", ""))
	if _node_id.is_empty():
		var dlg: Dictionary = DataLoader.get_dialogue(dialogue_id)
		var nodes: Array = dlg.get("nodes", [])
		if not nodes.is_empty():
			_node_id = str(nodes[0].id)
	refresh()


func refresh() -> void:
	_btn_leave.text = UIUtils.tr_key(self, "DIALOGUE_LEAVE")
	var villager: Dictionary = DataLoader.get_villager(_speaker_id)
	_speaker_lbl.text = UIUtils.loc_entry(self, villager) if not villager.is_empty() else _speaker_id

	var narrative: NarrativeSystem = UIUtils.get_system(self, "narrative") as NarrativeSystem
	var rel: float = narrative.get_relationship(_speaker_id) if narrative != null and not _speaker_id.is_empty() else 30.0
	_rel_lbl.text = UIUtils.tr_key(self, "DIALOGUE_RELATIONSHIP", {"value": "%.0f/100" % rel})

	UIUtils.clear_children(_choices_vbox)
	var dlg: Dictionary = DataLoader.get_dialogue(_dialogue_id)
	var node: Dictionary = {}
	for n: Dictionary in dlg.get("nodes", []):
		if str(n.id) == _node_id:
			node = n
			break
	if node.is_empty():
		_body_lbl.text = ""
		return

	_body_lbl.text = UIUtils.loc_entry(self, node, "text")
	var econ: EconomySystem = UIUtils.get_system(self, "economy") as EconomySystem

	for choice: Dictionary in node.get("choices", []):
		var cid: String = str(choice.id)
		var label_txt: String = UIUtils.loc_entry(self, choice, "label")
		var cash_delta: float = float(choice.get("effects", {}).get("cash", 0.0))
		var affordable: bool = cash_delta >= 0.0 or econ == null or econ.can_afford(-cash_delta)
		if cash_delta < 0.0:
			label_txt += " (%s)" % UIUtils.format_money(self, cash_delta)
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = label_txt
		btn.disabled = not affordable
		if affordable:
			UITheme.style_primary_button(btn)
		UIUtils.wire_button(self, btn, func() -> void:
			UIUtils.submit(self, CommandTypes.CMD_DIALOGUE_CHOICE, {
				"dialogue_id": _dialogue_id,
				"node_id": _node_id,
				"choice_id": cid,
			})
		)
		_choices_vbox.add_child(btn)


func _on_node_changed(dialogue_id: String, node_id: String, peer_id: int) -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	var local_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if peer_id != local_id or dialogue_id != _dialogue_id:
		return
	_node_id = node_id
	refresh()


func _on_dialogue_ended(dialogue_id: String, peer_id: int) -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	var local_id: int = int(net.call("get_local_peer_id")) if net != null else GameConstants.SERVER_PEER_ID
	if peer_id == local_id and dialogue_id == _dialogue_id and visible:
		_close()


func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()


func _close() -> void:
	_dialogue_id = ""
	_node_id = ""
	hide()
	closed.emit()
