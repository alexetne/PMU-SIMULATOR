class_name SettingsUI
extends Control
## Paramètres complets : Graphismes, Audio, Commandes (AZERTY/QWERTY + remappage), Jeu & Langue.

signal closed
signal mouse_sensitivity_changed(value: float)

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]
const FPS_CAPS: Array[int] = [30, 60, 120, 144, 0]

var _in_game: bool = false
var _rebinding_action: String = ""
var _title_lbl: Label
var _btn_close: Button
var _tabs: TabContainer

# Graphics
var _lbl_quality: Label
var _opt_quality: OptionButton
var _lbl_res: Label
var _opt_res: OptionButton
var _chk_fullscreen: CheckButton
var _chk_vsync: CheckButton
var _lbl_fps: Label
var _opt_fps: OptionButton
var _btn_apply_gfx: Button

# Audio
var _audio_labels: Dictionary[String, Label] = {}
var _audio_sliders: Dictionary[String, HSlider] = {}
var _audio_vals: Dictionary[String, Label] = {}

# Controls
var _btn_azerty: Button
var _btn_qwerty: Button
var _btn_reset_ctrl: Button
var _lbl_sens: Label
var _slider_sens: HSlider
var _lbl_sens_val: Label
var _rebind_status: Label
var _rebind_buttons: Dictionary[String, Button] = {}
var _rebind_labels: Dictionary[String, Label] = {}

# Gameplay
var _lbl_lang: Label
var _btn_lang_fr: Button
var _btn_lang_en: Button
var _lbl_day_dur: Label
var _slider_day_dur: HSlider
var _lbl_day_dur_val: Label
var _lbl_day_dur_hint: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme()
	_build_ui()
	_refresh_texts()
	_sync_values()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.locale_changed.connect(_on_locale_changed)


func _exit_tree() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.locale_changed.is_connected(_on_locale_changed):
		bus.locale_changed.disconnect(_on_locale_changed)


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(760, 560), Vector2(0.14, 0.08))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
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

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)

	_build_graphics_tab()
	_build_audio_tab()
	_build_controls_tab()
	_build_gameplay_tab()


func _build_graphics_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "GraphicsTab"
	tab.add_theme_constant_override("separation", 12)
	_tabs.add_child(tab)

	var q_row := HBoxContainer.new()
	tab.add_child(q_row)
	_lbl_quality = Label.new()
	_lbl_quality.custom_minimum_size = Vector2(240, 0)
	q_row.add_child(_lbl_quality)
	_opt_quality = OptionButton.new()
	_opt_quality.custom_minimum_size = Vector2(220, 0)
	_opt_quality.item_selected.connect(func(idx: int) -> void:
		UIUtils.play_click(self)
		var gfx: Node = get_node_or_null("/root/GraphicsSettings")
		if gfx != null:
			gfx.call("set_quality", idx)
	)
	q_row.add_child(_opt_quality)

	var r_row := HBoxContainer.new()
	tab.add_child(r_row)
	_lbl_res = Label.new()
	_lbl_res.custom_minimum_size = Vector2(240, 0)
	r_row.add_child(_lbl_res)
	_opt_res = OptionButton.new()
	_opt_res.custom_minimum_size = Vector2(220, 0)
	for res: Vector2i in RESOLUTIONS:
		_opt_res.add_item("%d × %d" % [res.x, res.y])
	r_row.add_child(_opt_res)

	_chk_fullscreen = CheckButton.new()
	tab.add_child(_chk_fullscreen)

	_chk_vsync = CheckButton.new()
	tab.add_child(_chk_vsync)

	var f_row := HBoxContainer.new()
	tab.add_child(f_row)
	_lbl_fps = Label.new()
	_lbl_fps.custom_minimum_size = Vector2(240, 0)
	f_row.add_child(_lbl_fps)
	_opt_fps = OptionButton.new()
	_opt_fps.custom_minimum_size = Vector2(220, 0)
	for cap: int in FPS_CAPS:
		_opt_fps.add_item("%d FPS" % cap if cap > 0 else "∞")
	f_row.add_child(_opt_fps)

	_btn_apply_gfx = Button.new()
	UITheme.style_primary_button(_btn_apply_gfx)
	UIUtils.wire_button(self, _btn_apply_gfx, _apply_graphics)
	tab.add_child(_btn_apply_gfx)


func _build_audio_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "AudioTab"
	tab.add_theme_constant_override("separation", 14)
	_tabs.add_child(tab)

	for bus_name: String in ["Master", "SFX", "Ambience", "UI"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		tab.add_child(row)

		var lbl := Label.new()
		lbl.custom_minimum_size = Vector2(220, 0)
		row.add_child(lbl)
		_audio_labels[bus_name] = lbl

		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.02
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(slider)
		_audio_sliders[bus_name] = slider

		var val_lbl := Label.new()
		val_lbl.custom_minimum_size = Vector2(60, 0)
		row.add_child(val_lbl)
		_audio_vals[bus_name] = val_lbl

		slider.value_changed.connect(func(v: float) -> void:
			val_lbl.text = "%d%%" % roundi(v * 100.0)
			var audio: Node = get_node_or_null("/root/AudioManager")
			if audio != null:
				audio.call("set_bus_volume", bus_name, v)
		)


func _build_controls_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "ControlsTab"
	tab.add_theme_constant_override("separation", 10)
	_tabs.add_child(tab)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 10)
	tab.add_child(preset_row)

	_btn_azerty = Button.new()
	_btn_azerty.text = "AZERTY (ZQSD)"
	UITheme.style_primary_button(_btn_azerty)
	UIUtils.wire_button(self, _btn_azerty, func() -> void:
		UIUtils.apply_keyboard_preset("azerty")
		_refresh_keybind_buttons()
	)
	preset_row.add_child(_btn_azerty)

	_btn_qwerty = Button.new()
	_btn_qwerty.text = "QWERTY (WASD)"
	UIUtils.wire_button(self, _btn_qwerty, func() -> void:
		UIUtils.apply_keyboard_preset("qwerty")
		_refresh_keybind_buttons()
	)
	preset_row.add_child(_btn_qwerty)

	_btn_reset_ctrl = Button.new()
	UIUtils.wire_button(self, _btn_reset_ctrl, func() -> void:
		UIUtils.apply_keyboard_preset("qwerty")
		_refresh_keybind_buttons()
	)
	preset_row.add_child(_btn_reset_ctrl)

	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 10)
	tab.add_child(sens_row)
	_lbl_sens = Label.new()
	_lbl_sens.custom_minimum_size = Vector2(220, 0)
	sens_row.add_child(_lbl_sens)
	_slider_sens = HSlider.new()
	_slider_sens.min_value = 0.0005
	_slider_sens.max_value = 0.008
	_slider_sens.step = 0.0002
	_slider_sens.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_sens.value_changed.connect(func(v: float) -> void:
		_lbl_sens_val.text = "%.1fx" % (v / 0.002)
		UIUtils.save_mouse_sensitivity(v)
		mouse_sensitivity_changed.emit(v)
	)
	sens_row.add_child(_slider_sens)
	_lbl_sens_val = Label.new()
	_lbl_sens_val.custom_minimum_size = Vector2(60, 0)
	sens_row.add_child(_lbl_sens_val)

	_rebind_status = Label.new()
	_rebind_status.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	tab.add_child(_rebind_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	for action: String in UIUtils.REBINDABLE_ACTIONS:
		var row := HBoxContainer.new()
		list.add_child(row)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		_rebind_labels[action] = lbl

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(150, 34)
		UIUtils.wire_button(self, btn, func() -> void: _start_rebind(action))
		row.add_child(btn)
		_rebind_buttons[action] = btn


func _build_gameplay_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "GameplayTab"
	tab.add_theme_constant_override("separation", 14)
	_tabs.add_child(tab)

	var lang_row := HBoxContainer.new()
	lang_row.add_theme_constant_override("separation", 10)
	tab.add_child(lang_row)
	_lbl_lang = Label.new()
	_lbl_lang.custom_minimum_size = Vector2(220, 0)
	lang_row.add_child(_lbl_lang)

	_btn_lang_fr = Button.new()
	UIUtils.wire_button(self, _btn_lang_fr, func() -> void: _set_locale("fr"))
	lang_row.add_child(_btn_lang_fr)

	_btn_lang_en = Button.new()
	UIUtils.wire_button(self, _btn_lang_en, func() -> void: _set_locale("en"))
	lang_row.add_child(_btn_lang_en)

	var dur_row := HBoxContainer.new()
	dur_row.add_theme_constant_override("separation", 10)
	tab.add_child(dur_row)
	_lbl_day_dur = Label.new()
	_lbl_day_dur.custom_minimum_size = Vector2(220, 0)
	dur_row.add_child(_lbl_day_dur)

	_slider_day_dur = HSlider.new()
	_slider_day_dur.min_value = 5.0
	_slider_day_dur.max_value = 30.0
	_slider_day_dur.step = 1.0
	_slider_day_dur.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_day_dur.value_changed.connect(_on_day_duration_changed)
	dur_row.add_child(_slider_day_dur)

	_lbl_day_dur_val = Label.new()
	_lbl_day_dur_val.custom_minimum_size = Vector2(80, 0)
	dur_row.add_child(_lbl_day_dur_val)

	_lbl_day_dur_hint = Label.new()
	UITheme.style_subtitle_label(_lbl_day_dur_hint, 14)
	tab.add_child(_lbl_day_dur_hint)


func open_settings(in_game: bool = false) -> void:
	_in_game = in_game
	_rebinding_action = ""
	_rebind_status.text = ""
	_sync_values()
	_refresh_texts()
	show()


func _sync_values() -> void:
	var gfx: Node = get_node_or_null("/root/GraphicsSettings")
	if gfx != null:
		_opt_quality.select(int(gfx.get("quality")))
		var cur_res: Vector2i = gfx.get("resolution")
		var res_idx: int = RESOLUTIONS.find(cur_res)
		_opt_res.select(res_idx if res_idx >= 0 else 1)
		_chk_fullscreen.button_pressed = bool(gfx.get("fullscreen"))
		_chk_vsync.button_pressed = int(gfx.get("vsync_mode")) != DisplayServer.VSYNC_DISABLED
		var fps_idx: int = FPS_CAPS.find(int(gfx.get("max_fps")))
		_opt_fps.select(fps_idx if fps_idx >= 0 else 1)

	var audio: Node = get_node_or_null("/root/AudioManager")
	for bus_name: String in _audio_sliders:
		var vol: float = float(audio.call("get_bus_volume", bus_name)) if audio != null else 1.0
		_audio_sliders[bus_name].set_value_no_signal(vol)
		_audio_vals[bus_name].text = "%d%%" % roundi(vol * 100.0)

	var sens: float = UIUtils.get_saved_mouse_sensitivity()
	_slider_sens.set_value_no_signal(sens)
	_lbl_sens_val.text = "%.1fx" % (sens / 0.002)
	_refresh_keybind_buttons()

	var dur_sec: float = UIUtils.get_saved_day_duration()
	var cycle: DayCycleSystem = UIUtils.get_system(self, "day_cycle") as DayCycleSystem
	if cycle != null:
		dur_sec = cycle.get_day_duration()
	var mins: int = clampi(roundi(dur_sec / 60.0), 5, 30)
	_slider_day_dur.set_value_no_signal(mins)
	_lbl_day_dur_val.text = UIUtils.tr_key(self, "SETTINGS_DAY_DURATION_VALUE", {"minutes": mins})


func _apply_graphics() -> void:
	var gfx: Node = get_node_or_null("/root/GraphicsSettings")
	if gfx == null:
		return
	gfx.call("set_quality", _opt_quality.selected)
	var res: Vector2i = RESOLUTIONS[clampi(_opt_res.selected, 0, RESOLUTIONS.size() - 1)]
	var vsync: int = DisplayServer.VSYNC_ENABLED if _chk_vsync.button_pressed else DisplayServer.VSYNC_DISABLED
	var fps_cap: int = FPS_CAPS[clampi(_opt_fps.selected, 0, FPS_CAPS.size() - 1)]
	gfx.call("set_display_options", res, _chk_fullscreen.button_pressed, vsync, fps_cap)


func _on_day_duration_changed(minutes: float) -> void:
	var mins: int = roundi(minutes)
	var sec: float = float(mins) * 60.0
	_lbl_day_dur_val.text = UIUtils.tr_key(self, "SETTINGS_DAY_DURATION_VALUE", {"minutes": mins})
	UIUtils.save_day_duration(sec)
	if _in_game and UIUtils.get_sim(self) != null:
		UIUtils.submit(self, CommandTypes.CMD_SET_DAY_DURATION, {"seconds": sec})


func _set_locale(locale: String) -> void:
	var loc: Node = get_node_or_null("/root/LocalizationManager")
	if loc != null and loc.has_method("set_locale"):
		loc.call("set_locale", locale)


func _start_rebind(action: String) -> void:
	_rebinding_action = action
	_rebind_status.text = UIUtils.tr_key(self, "SETTINGS_REBIND")
	if _rebind_buttons.has(action):
		_rebind_buttons[action].text = "…"


func _input(event: InputEvent) -> void:
	if not visible or _rebinding_action.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev: InputEventKey = event as InputEventKey
		var code: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
		if code == KEY_ESCAPE:
			_rebinding_action = ""
			_rebind_status.text = ""
			_refresh_keybind_buttons()
			get_viewport().set_input_as_handled()
			return
		UIUtils.set_action_keys(_rebinding_action, [code])
		UIUtils.save_controls("custom")
		_rebinding_action = ""
		_rebind_status.text = ""
		_refresh_keybind_buttons()
		get_viewport().set_input_as_handled()


func _refresh_keybind_buttons() -> void:
	for action: String in _rebind_buttons:
		_rebind_buttons[action].text = UIUtils.get_action_key_label(action)


func _close() -> void:
	_rebinding_action = ""
	hide()
	closed.emit()


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()


func _refresh_texts() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "SETTINGS_TITLE")
	_btn_close.text = UIUtils.tr_key(self, "COMMON_CLOSE")
	_tabs.set_tab_title(0, UIUtils.tr_key(self, "SETTINGS_TAB_GRAPHICS"))
	_tabs.set_tab_title(1, UIUtils.tr_key(self, "SETTINGS_TAB_AUDIO"))
	_tabs.set_tab_title(2, UIUtils.tr_key(self, "SETTINGS_TAB_CONTROLS"))
	_tabs.set_tab_title(3, UIUtils.tr_key(self, "SETTINGS_TAB_GAMEPLAY"))

	_lbl_quality.text = UIUtils.tr_key(self, "SETTINGS_QUALITY")
	var prev_q: int = maxi(0, _opt_quality.selected)
	_opt_quality.clear()
	_opt_quality.add_item(UIUtils.tr_key(self, "SETTINGS_QUALITY_LOW"))
	_opt_quality.add_item(UIUtils.tr_key(self, "SETTINGS_QUALITY_MEDIUM"))
	_opt_quality.add_item(UIUtils.tr_key(self, "SETTINGS_QUALITY_HIGH"))
	_opt_quality.select(prev_q)

	_lbl_res.text = UIUtils.tr_key(self, "SETTINGS_RESOLUTION")
	_chk_fullscreen.text = UIUtils.tr_key(self, "SETTINGS_FULLSCREEN")
	_chk_vsync.text = UIUtils.tr_key(self, "SETTINGS_VSYNC")
	_lbl_fps.text = UIUtils.tr_key(self, "SETTINGS_MAX_FPS")
	_btn_apply_gfx.text = UIUtils.tr_key(self, "COMMON_APPLY")

	_audio_labels["Master"].text = UIUtils.tr_key(self, "SETTINGS_VOLUME_MASTER")
	_audio_labels["SFX"].text = UIUtils.tr_key(self, "SETTINGS_VOLUME_SFX")
	_audio_labels["Ambience"].text = UIUtils.tr_key(self, "SETTINGS_VOLUME_AMBIENCE")
	_audio_labels["UI"].text = UIUtils.tr_key(self, "SETTINGS_VOLUME_UI")

	_btn_reset_ctrl.text = UIUtils.tr_key(self, "SETTINGS_RESET_CONTROLS")
	_lbl_sens.text = UIUtils.tr_key(self, "SETTINGS_MOUSE_SENSITIVITY")
	for action: String in _rebind_labels:
		_rebind_labels[action].text = UIUtils.tr_key(self, "INPUT_" + action.to_upper())

	_lbl_lang.text = UIUtils.tr_key(self, "SETTINGS_LANGUAGE")
	_btn_lang_fr.text = UIUtils.tr_key(self, "SETTINGS_LANGUAGE_FR")
	_btn_lang_en.text = UIUtils.tr_key(self, "SETTINGS_LANGUAGE_EN")
	_lbl_day_dur.text = UIUtils.tr_key(self, "SETTINGS_DAY_DURATION")
	_lbl_day_dur_val.text = UIUtils.tr_key(self, "SETTINGS_DAY_DURATION_VALUE", {"minutes": roundi(_slider_day_dur.value)})
	_lbl_day_dur_hint.text = UIUtils.tr_key(self, "SETTINGS_DAY_DURATION_HINT")
