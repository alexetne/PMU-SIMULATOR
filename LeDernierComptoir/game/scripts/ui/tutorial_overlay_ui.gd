class_name TutorialOverlayUI
extends Control
## Carte d'aide concise et passable pour le Jour 1.

signal closed

const STEP_KEYS: Array[String] = [
	"TUTORIAL_WELCOME",
	"TUTORIAL_OPEN_BAR",
	"TUTORIAL_COFFEE",
	"TUTORIAL_SERVE",
	"TUTORIAL_CHECKOUT",
	"TUTORIAL_ORDER",
	"TUTORIAL_UPGRADE",
	"TUTORIAL_DONE",
]

var _step_idx: int = 0
var _title_lbl: Label
var _step_lbl: Label
var _body_lbl: Label
var _hints_lbl: Label
var _btn_next: Button
var _btn_skip: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.get_theme()
	_build_ui()
	_refresh_texts()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.locale_changed.connect(_on_locale_changed)


func _exit_tree() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.locale_changed.is_connected(_on_locale_changed):
		bus.locale_changed.disconnect(_on_locale_changed)


func _build_ui() -> void:
	var card := PanelContainer.new()
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.0
	card.offset_left = -280.0
	card.offset_right = 280.0
	card.offset_top = 74.0
	card.offset_bottom = 264.0
	add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 19)
	header.add_child(_title_lbl)

	_step_lbl = Label.new()
	UITheme.style_subtitle_label(_step_lbl, 13)
	header.add_child(_step_lbl)

	_body_lbl = Label.new()
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_body_lbl)

	_hints_lbl = Label.new()
	_hints_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_subtitle_label(_hints_lbl, 13)
	vbox.add_child(_hints_lbl)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 10)
	vbox.add_child(footer)

	_btn_skip = Button.new()
	UIUtils.wire_button(self, _btn_skip, _on_skip)
	footer.add_child(_btn_skip)

	_btn_next = Button.new()
	UITheme.style_primary_button(_btn_next)
	UIUtils.wire_button(self, _btn_next, _on_next)
	footer.add_child(_btn_next)


func _on_next() -> void:
	if _step_idx < STEP_KEYS.size() - 1:
		_step_idx += 1
		_refresh_texts()
	else:
		_dismiss()


func _on_skip() -> void:
	_dismiss()


func _dismiss() -> void:
	UIUtils.set_tutorial_dismissed(true)
	hide()
	closed.emit()


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()


func _refresh_texts() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "TUTORIAL_TITLE")
	_step_lbl.text = "%d / %d" % [_step_idx + 1, STEP_KEYS.size()]
	_body_lbl.text = UIUtils.tr_key(self, STEP_KEYS[_step_idx])
	_hints_lbl.text = "[I/Tab] %s · [B] %s · [C] %s · [U] %s · [K] %s · [J] %s · [H] %s" % [
		UIUtils.tr_key(self, "INVENTORY_TITLE"),
		UIUtils.tr_key(self, "SUPPLIERS_TITLE"),
		UIUtils.tr_key(self, "CONSTRUCTION_TITLE"),
		UIUtils.tr_key(self, "UPGRADES_TITLE"),
		UIUtils.tr_key(self, "DASHBOARD_TITLE"),
		UIUtils.tr_key(self, "QUESTS_TITLE"),
		UIUtils.tr_key(self, "EMPLOYEES_TITLE"),
	]
	_btn_skip.text = UIUtils.tr_key(self, "TUTORIAL_SKIP")
	_btn_next.text = UIUtils.tr_key(self, "COMMON_CLOSE" if _step_idx >= STEP_KEYS.size() - 1 else "TUTORIAL_NEXT")
