class_name MainMenuUI
extends Control
## Écran d'accueil principal de « Le Dernier Comptoir ».

signal new_game_requested
signal load_game_requested
signal host_game_requested
signal join_game_requested
signal settings_requested
signal quit_requested

var _title_lbl: Label
var _subtitle_lbl: Label
var _version_lbl: Label
var _btn_new: Button
var _btn_load: Button
var _btn_host: Button
var _btn_join: Button
var _btn_settings: Button
var _btn_quit: Button
var _btn_fr: Button
var _btn_en: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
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
	var bg := ColorRect.new()
	bg.color = Color("#181c20")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# Bande décorative supérieure façon enseigne de comptoir
	var top_strip := PanelContainer.new()
	top_strip.anchor_left = 0.0
	top_strip.anchor_right = 1.0
	top_strip.anchor_top = 0.0
	top_strip.offset_bottom = 64.0
	top_strip.add_theme_stylebox_override("panel", UITheme.make_header_style())
	add_child(top_strip)

	var top_row := HBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_END
	top_strip.add_child(top_row)

	var lang_box := HBoxContainer.new()
	lang_box.add_theme_constant_override("separation", 8)
	top_row.add_child(lang_box)

	_btn_fr = Button.new()
	_btn_fr.text = "FR"
	_btn_fr.custom_minimum_size = Vector2(54, 34)
	UIUtils.wire_button(self, _btn_fr, func() -> void: _set_locale("fr"))
	lang_box.add_child(_btn_fr)

	_btn_en = Button.new()
	_btn_en.text = "EN"
	_btn_en.custom_minimum_size = Vector2(54, 34)
	UIUtils.wire_button(self, _btn_en, func() -> void: _set_locale("en"))
	lang_box.add_child(_btn_en)

	# Carte centrale
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 64.0
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(480, 520)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_title_label(_title_lbl, 34)
	vbox.add_child(_title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_subtitle_label(_subtitle_lbl, 16)
	vbox.add_child(_subtitle_lbl)

	vbox.add_child(HSeparator.new())

	_btn_new = _make_menu_button(vbox, func() -> void: new_game_requested.emit())
	UITheme.style_primary_button(_btn_new)
	_btn_load = _make_menu_button(vbox, func() -> void: load_game_requested.emit())
	_btn_host = _make_menu_button(vbox, func() -> void: host_game_requested.emit())
	_btn_join = _make_menu_button(vbox, func() -> void: join_game_requested.emit())
	_btn_settings = _make_menu_button(vbox, func() -> void: settings_requested.emit())
	vbox.add_child(HSeparator.new())
	_btn_quit = _make_menu_button(vbox, func() -> void: quit_requested.emit())
	UITheme.style_danger_button(_btn_quit)

	_version_lbl = Label.new()
	_version_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_subtitle_label(_version_lbl, 13)
	vbox.add_child(_version_lbl)


func _make_menu_button(parent: VBoxContainer, callback: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(360, 46)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIUtils.wire_button(self, btn, callback)
	parent.add_child(btn)
	return btn


func _set_locale(locale: String) -> void:
	var loc: Node = get_node_or_null("/root/LocalizationManager")
	if loc != null and loc.has_method("set_locale"):
		loc.call("set_locale", locale)


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()


func _refresh_texts() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "GAME_TITLE")
	_subtitle_lbl.text = UIUtils.tr_key(self, "GAME_SUBTITLE")
	_btn_new.text = UIUtils.tr_key(self, "MENU_NEW_GAME")
	_btn_load.text = UIUtils.tr_key(self, "MENU_LOAD_GAME")
	_btn_host.text = UIUtils.tr_key(self, "MENU_HOST_GAME")
	_btn_join.text = UIUtils.tr_key(self, "MENU_JOIN_GAME")
	_btn_settings.text = UIUtils.tr_key(self, "MENU_SETTINGS")
	_btn_quit.text = UIUtils.tr_key(self, "MENU_QUIT")
	var ver: String = str(ProjectSettings.get_setting("application/config/version", "0.1.0"))
	_version_lbl.text = UIUtils.tr_key(self, "MENU_VERSION", {"version": ver})
