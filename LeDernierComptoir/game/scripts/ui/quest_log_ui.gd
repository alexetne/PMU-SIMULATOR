class_name QuestLogUI
extends Control
## Journal des missions, lettres de l'oncle Marcel et relations avec les 7 habitants.

signal closed

var _title_lbl: Label
var _chapter_lbl: Label
var _btn_close: Button
var _tabs: TabContainer
var _quests_vbox: VBoxContainer
var _letters_list: VBoxContainer
var _letter_title: Label
var _letter_body: RichTextLabel
var _villagers_vbox: VBoxContainer
var _selected_letter_id: String = ""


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
		["quest_accepted", _on_refresh],
		["quest_completed", _on_refresh_2],
		["quest_progressed", _on_refresh_4],
		["letter_unlocked", _on_refresh],
		["letter_read", _on_refresh_2],
		["relationship_changed", _on_refresh_3],
		["chapter_started", _on_refresh],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_refresh)
	bus.quest_accepted.connect(_on_refresh)
	bus.quest_completed.connect(_on_refresh_2)
	bus.quest_progressed.connect(_on_refresh_4)
	bus.letter_unlocked.connect(_on_refresh)
	bus.letter_read.connect(_on_refresh_2)
	bus.relationship_changed.connect(_on_refresh_3)
	bus.chapter_started.connect(_on_refresh)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(960, 620), Vector2(0.08, 0.07))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	win.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)

	_chapter_lbl = Label.new()
	_chapter_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	header.add_child(_chapter_lbl)

	_btn_close = Button.new()
	UIUtils.wire_button(self, _btn_close, _close)
	header.add_child(_btn_close)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)

	# Onglet 1 : Missions
	var q_scroll := ScrollContainer.new()
	q_scroll.name = "QuestsTab"
	_tabs.add_child(q_scroll)
	_quests_vbox = VBoxContainer.new()
	_quests_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quests_vbox.add_theme_constant_override("separation", 8)
	q_scroll.add_child(_quests_vbox)

	# Onglet 2 : Lettres de Marcel
	var l_split := HBoxContainer.new()
	l_split.name = "LettersTab"
	l_split.add_theme_constant_override("separation", 12)
	_tabs.add_child(l_split)

	var l_scroll := ScrollContainer.new()
	l_scroll.custom_minimum_size = Vector2(280, 0)
	l_split.add_child(l_scroll)
	_letters_list = VBoxContainer.new()
	_letters_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_letters_list.add_theme_constant_override("separation", 8)
	l_scroll.add_child(_letters_list)

	var viewer := PanelContainer.new()
	viewer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewer.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.COLOR_BRASS_DARK))
	l_split.add_child(viewer)
	var v_box := VBoxContainer.new()
	v_box.add_theme_constant_override("separation", 10)
	viewer.add_child(v_box)
	_letter_title = Label.new()
	UITheme.style_title_label(_letter_title, 20)
	v_box.add_child(_letter_title)
	_letter_body = RichTextLabel.new()
	_letter_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_letter_body.fit_content = false
	v_box.add_child(_letter_body)

	# Onglet 3 : Relations habitants
	var r_scroll := ScrollContainer.new()
	r_scroll.name = "RelationsTab"
	_tabs.add_child(r_scroll)
	_villagers_vbox = VBoxContainer.new()
	_villagers_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_villagers_vbox.add_theme_constant_override("separation", 8)
	r_scroll.add_child(_villagers_vbox)


func refresh() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "QUESTS_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")
	_tabs.set_tab_title(0, UIUtils.tr_key(self, "QUESTS_TITLE"))
	_tabs.set_tab_title(1, UIUtils.tr_key(self, "LETTERS_TITLE"))
	_tabs.set_tab_title(2, UIUtils.tr_key(self, "DASHBOARD_RELATIONSHIPS"))

	var narrative: NarrativeSystem = UIUtils.get_system(self, "narrative") as NarrativeSystem
	var chapter_id: String = narrative.get_chapter_id() if narrative != null else "chapter_1"
	_chapter_lbl.text = chapter_id.replace("_", " ").capitalize()

	_populate_quests()
	_populate_letters(narrative)
	_populate_villagers(narrative)


func _populate_quests() -> void:
	UIUtils.clear_children(_quests_vbox)
	var qsys: QuestSystem = UIUtils.get_system(self, "quests") as QuestSystem
	var active: Array[Dictionary] = []
	var available: Array[Dictionary] = []
	var completed: Array[Dictionary] = []
	if qsys != null:
		active = qsys.get_active_quests()
		available = qsys.get_available_quests()
		completed = qsys.get_completed_quests()

	_add_quest_section(UIUtils.tr_key(self, "QUESTS_ACTIVE"), active, false, false)
	_add_quest_section(UIUtils.tr_key(self, "QUESTS_AVAILABLE"), available, true, false)
	_add_quest_section(UIUtils.tr_key(self, "QUESTS_COMPLETED"), completed, false, true)


func _add_quest_section(heading: String, quests: Array[Dictionary], can_accept: bool, is_done: bool) -> void:
	var h := Label.new()
	h.text = "%s (%d)" % [heading, quests.size()]
	UITheme.style_title_label(h, 18)
	_quests_vbox.add_child(h)
	if quests.is_empty():
		var empty := Label.new()
		empty.text = UIUtils.tr_key(self, "QUESTS_NONE")
		UITheme.style_subtitle_label(empty, 13)
		_quests_vbox.add_child(empty)
		return
	for q: Dictionary in quests:
		var qid: String = str(q.id)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.COLOR_EMERALD if is_done else UITheme.COLOR_WALNUT_LIGHT))
		_quests_vbox.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 4)
		row.add_child(info)

		var title := Label.new()
		title.text = UIUtils.loc_entry(self, q)
		title.add_theme_color_override("font_color", UITheme.COLOR_EMERALD if is_done else UITheme.COLOR_BRASS_BRIGHT)
		info.add_child(title)

		var desc := Label.new()
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.text = UIUtils.loc_entry(self, q, "description")
		UITheme.style_subtitle_label(desc, 13)
		info.add_child(desc)

		for obj: Dictionary in q.get("objectives", []):
			var olbl := Label.new()
			olbl.add_theme_font_size_override("font_size", 13)
			var obj_text: String = UIUtils.tr_key(self, str(obj.get("label_key", obj.get("id", ""))))
			var cur: int = int(obj.get("current", 0))
			var target: int = int(obj.get("target", obj.get("count", 1)))
			olbl.text = "• %s — %s" % [obj_text, UIUtils.tr_key(self, "QUESTS_PROGRESS", {"current": cur, "target": target})]
			info.add_child(olbl)

		var rew: Dictionary = q.get("rewards", {})
		var rew_parts: PackedStringArray = []
		if float(rew.get("cash", 0.0)) > 0.0:
			rew_parts.append(UIUtils.tr_key(self, "QUESTS_REWARD_CASH", {"amount": "%.0f" % float(rew.cash)}))
		if float(rew.get("reputation", 0.0)) > 0.0:
			rew_parts.append(UIUtils.tr_key(self, "QUESTS_REWARD_REPUTATION", {"amount": "%.1f" % float(rew.reputation)}))
		if not rew_parts.is_empty():
			var rlbl := Label.new()
			rlbl.add_theme_font_size_override("font_size", 12)
			rlbl.add_theme_color_override("font_color", UITheme.COLOR_EMERALD)
			rlbl.text = "%s: %s" % [UIUtils.tr_key(self, "QUESTS_REWARD"), " · ".join(rew_parts)]
			info.add_child(rlbl)

		if can_accept:
			var btn := Button.new()
			btn.text = UIUtils.tr_key(self, "QUESTS_ACCEPT")
			UITheme.style_primary_button(btn)
			UIUtils.wire_button(self, btn, func() -> void:
				UIUtils.submit(self, CommandTypes.CMD_ACCEPT_QUEST, {"quest_id": qid})
			)
			row.add_child(btn)


func _populate_letters(narrative: NarrativeSystem) -> void:
	UIUtils.clear_children(_letters_list)
	var unlocked: Array[String] = []
	var read_ids: Array[String] = []
	if narrative != null:
		unlocked = narrative.get_unlocked_letters()
		read_ids = narrative.get_read_letters()
	var letters: Array[Dictionary] = DataLoader.get_letters()

	for letter: Dictionary in letters:
		var lid: String = str(letter.id)
		var is_unlocked: bool = lid in unlocked
		var is_read: bool = lid in read_ids
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if is_unlocked:
			var prefix: String = "✓ " if is_read else "✉ "
			btn.text = prefix + UIUtils.loc_entry(self, letter)
			UIUtils.wire_button(self, btn, func() -> void: _select_letter(lid))
		else:
			btn.text = "🔒 " + UIUtils.tr_key(self, "COMMON_LOCKED")
			btn.disabled = true
			UIUtils.wire_button(self, btn, func() -> void: pass)
		_letters_list.add_child(btn)

	if _selected_letter_id.is_empty() and not unlocked.is_empty():
		_display_letter(unlocked[0])
	elif not _selected_letter_id.is_empty():
		_display_letter(_selected_letter_id)
	else:
		_letter_title.text = UIUtils.tr_key(self, "LETTERS_TITLE")
		_letter_body.text = UIUtils.tr_key(self, "LETTERS_NONE")


func _select_letter(letter_id: String) -> void:
	_selected_letter_id = letter_id
	UIUtils.submit(self, CommandTypes.CMD_READ_LETTER, {"letter_id": letter_id})
	_display_letter(letter_id)


func _display_letter(letter_id: String) -> void:
	var letter: Dictionary = DataLoader.get_letter(letter_id)
	if letter.is_empty():
		return
	_letter_title.text = UIUtils.loc_entry(self, letter)
	_letter_body.text = UIUtils.loc_entry(self, letter, "body")


func _populate_villagers(narrative: NarrativeSystem) -> void:
	UIUtils.clear_children(_villagers_vbox)
	for v: Dictionary in DataLoader.get_villagers():
		var vid: String = str(v.id)
		var rel: float = narrative.get_relationship(vid) if narrative != null else 30.0
		var tier_key: String = "RELATIONSHIP_LOW"
		if rel >= 80.0:
			tier_key = "RELATIONSHIP_BEST"
		elif rel >= 60.0:
			tier_key = "RELATIONSHIP_GOOD"
		elif rel >= 35.0:
			tier_key = "RELATIONSHIP_NEUTRAL"

		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style())
		_villagers_vbox.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = "%s — %s" % [UIUtils.loc_entry(self, v), UIUtils.tr_key(self, tier_key)]
		name_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
		info.add_child(name_lbl)

		var role_lbl := Label.new()
		role_lbl.text = UIUtils.loc_entry(self, v, "role")
		UITheme.style_subtitle_label(role_lbl, 13)
		info.add_child(role_lbl)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.value = rel
		bar.custom_minimum_size = Vector2(200, 18)
		info.add_child(bar)

		var btn_talk := Button.new()
		btn_talk.text = UIUtils.tr_key(self, "ACTION_TALK")
		UITheme.style_primary_button(btn_talk)
		UIUtils.wire_button(self, btn_talk, func() -> void:
			_close()
			UIUtils.submit(self, CommandTypes.CMD_START_DIALOGUE, {"villager_id": vid})
		)
		row.add_child(btn_talk)


func _on_refresh(_a: Variant = null) -> void:
	if visible:
		refresh()


func _on_refresh_2(_a: Variant = null, _b: Variant = null) -> void:
	if visible:
		refresh()


func _on_refresh_3(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if visible:
		refresh()


func _on_refresh_4(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	if visible:
		refresh()


func _close() -> void:
	hide()
	closed.emit()
