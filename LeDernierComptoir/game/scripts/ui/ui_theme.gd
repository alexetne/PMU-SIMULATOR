class_name UITheme
extends RefCounted
## Constructeur programmatique du thème « Bistrot Français Moderne ».
## Palette ardoise, noyer chaud, laiton/or, crème, émeraude et bordeaux.

const COLOR_SLATE := Color("#1f2428")
const COLOR_SLATE_DARK := Color("#161a1d")
const COLOR_SLATE_LIGHT := Color("#2a3137")
const COLOR_WALNUT := Color("#3b2a20")
const COLOR_WALNUT_LIGHT := Color("#523b2d")
const COLOR_WALNUT_DARK := Color("#2a1d16")
const COLOR_BRASS := Color("#d9a441")
const COLOR_BRASS_BRIGHT := Color("#ecc068")
const COLOR_BRASS_DARK := Color("#9a6f24")
const COLOR_CREAM := Color("#f3e8d2")
const COLOR_CREAM_MUTED := Color("#bfb299")
const COLOR_EMERALD := Color("#48a868")
const COLOR_EMERALD_DARK := Color("#2e7346")
const COLOR_BORDEAUX := Color("#b84040")
const COLOR_BORDEAUX_DARK := Color("#7d2727")
const COLOR_AMBER := Color("#d98c36")
const COLOR_BACKDROP := Color(0.08, 0.09, 0.10, 0.72)

static var _cached_theme_ref: WeakRef = null


static func get_theme() -> Theme:
	var existing: Theme = _cached_theme_ref.get_ref() as Theme if _cached_theme_ref != null else null
	if existing != null:
		return existing
	var created: Theme = build_theme()
	_cached_theme_ref = weakref(created)
	return created


static func build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 16

	# Couleurs de base
	theme.set_color("font_color", "Label", COLOR_CREAM)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.35))
	theme.set_color("default_color", "RichTextLabel", COLOR_CREAM)

	# Panel & PanelContainer
	var panel_box := _flat(COLOR_SLATE, COLOR_WALNUT_LIGHT, 2, 10, 16, 14)
	panel_box.shadow_color = Color(0, 0, 0, 0.45)
	panel_box.shadow_size = 10
	panel_box.shadow_offset = Vector2(0, 4)
	theme.set_stylebox("panel", "Panel", panel_box)
	theme.set_stylebox("panel", "PanelContainer", panel_box)

	# Button
	var btn_normal := _flat(COLOR_WALNUT, COLOR_BRASS_DARK, 1, 6, 14, 8)
	var btn_hover := _flat(COLOR_WALNUT_LIGHT, COLOR_BRASS, 2, 6, 14, 8)
	var btn_pressed := _flat(COLOR_WALNUT_DARK, COLOR_BRASS_BRIGHT, 2, 6, 14, 8)
	var btn_disabled := _flat(Color("#252a2e"), Color("#3a4046"), 1, 6, 14, 8)
	var btn_focus := _flat(Color(0, 0, 0, 0), COLOR_BRASS_BRIGHT, 2, 6, 14, 8)
	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_color("font_color", "Button", COLOR_CREAM)
	theme.set_color("font_hover_color", "Button", Color("#ffffff"))
	theme.set_color("font_pressed_color", "Button", COLOR_BRASS_BRIGHT)
	theme.set_color("font_focus_color", "Button", COLOR_CREAM)
	theme.set_color("font_disabled_color", "Button", Color("#7d786f"))
	theme.set_font_size("font_size", "Button", 15)

	# OptionButton
	theme.set_stylebox("normal", "OptionButton", btn_normal)
	theme.set_stylebox("hover", "OptionButton", btn_hover)
	theme.set_stylebox("pressed", "OptionButton", btn_pressed)
	theme.set_stylebox("disabled", "OptionButton", btn_disabled)
	theme.set_stylebox("focus", "OptionButton", btn_focus)
	theme.set_color("font_color", "OptionButton", COLOR_CREAM)
	theme.set_color("font_hover_color", "OptionButton", Color("#ffffff"))

	# PopupMenu
	var popup_box := _flat(COLOR_SLATE_DARK, COLOR_BRASS_DARK, 1, 6, 6, 6)
	var popup_hover := _flat(COLOR_WALNUT_LIGHT, COLOR_BRASS, 1, 4, 6, 4)
	theme.set_stylebox("panel", "PopupMenu", popup_box)
	theme.set_stylebox("hover", "PopupMenu", popup_hover)
	theme.set_color("font_color", "PopupMenu", COLOR_CREAM)
	theme.set_color("font_hover_color", "PopupMenu", Color("#ffffff"))

	# LineEdit & TextEdit
	var edit_normal := _flat(COLOR_SLATE_DARK, COLOR_WALNUT_LIGHT, 1, 5, 10, 6)
	var edit_focus := _flat(COLOR_SLATE_DARK, COLOR_BRASS, 2, 5, 10, 6)
	theme.set_stylebox("normal", "LineEdit", edit_normal)
	theme.set_stylebox("focus", "LineEdit", edit_focus)
	theme.set_color("font_color", "LineEdit", COLOR_CREAM)
	theme.set_color("font_placeholder_color", "LineEdit", COLOR_CREAM_MUTED)
	theme.set_color("caret_color", "LineEdit", COLOR_BRASS)
	theme.set_stylebox("normal", "TextEdit", edit_normal)
	theme.set_stylebox("focus", "TextEdit", edit_focus)
	theme.set_color("font_color", "TextEdit", COLOR_CREAM)

	# TabContainer & TabBar
	var tab_panel := _flat(COLOR_SLATE_LIGHT, COLOR_WALNUT_LIGHT, 1, 8, 12, 12)
	var tab_selected := _flat(COLOR_WALNUT, COLOR_BRASS, 2, 6, 14, 8)
	tab_selected.corner_radius_bottom_left = 0
	tab_selected.corner_radius_bottom_right = 0
	var tab_unselected := _flat(COLOR_SLATE_DARK, COLOR_WALNUT_DARK, 1, 6, 14, 8)
	tab_unselected.corner_radius_bottom_left = 0
	tab_unselected.corner_radius_bottom_right = 0
	var tab_hovered := _flat(COLOR_WALNUT_DARK, COLOR_BRASS_DARK, 1, 6, 14, 8)
	tab_hovered.corner_radius_bottom_left = 0
	tab_hovered.corner_radius_bottom_right = 0
	for ctrl: String in ["TabContainer", "TabBar"]:
		theme.set_stylebox("panel", ctrl, tab_panel)
		theme.set_stylebox("tab_selected", ctrl, tab_selected)
		theme.set_stylebox("tab_unselected", ctrl, tab_unselected)
		theme.set_stylebox("tab_hovered", ctrl, tab_hovered)
		theme.set_color("font_selected_color", ctrl, COLOR_BRASS_BRIGHT)
		theme.set_color("font_unselected_color", ctrl, COLOR_CREAM_MUTED)
		theme.set_color("font_hovered_color", ctrl, COLOR_CREAM)

	# ProgressBar
	var prog_bg := _flat(COLOR_SLATE_DARK, COLOR_WALNUT_LIGHT, 1, 5, 2, 2)
	var prog_fill := _flat(COLOR_BRASS, COLOR_BRASS_BRIGHT, 0, 4, 2, 2)
	theme.set_stylebox("background", "ProgressBar", prog_bg)
	theme.set_stylebox("fill", "ProgressBar", prog_fill)
	theme.set_color("font_color", "ProgressBar", COLOR_CREAM)

	# HSlider
	var slider_bg := _flat(COLOR_SLATE_DARK, COLOR_WALNUT_LIGHT, 1, 4, 0, 4)
	var slider_fill := _flat(COLOR_BRASS, COLOR_BRASS, 0, 4, 0, 4)
	theme.set_stylebox("slider", "HSlider", slider_bg)
	theme.set_stylebox("grabber_area", "HSlider", slider_fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", _flat(COLOR_BRASS_BRIGHT, COLOR_BRASS_BRIGHT, 0, 4, 0, 4))

	# CheckBox / CheckButton
	theme.set_color("font_color", "CheckBox", COLOR_CREAM)
	theme.set_color("font_hover_color", "CheckBox", Color("#ffffff"))
	theme.set_color("font_pressed_color", "CheckBox", COLOR_BRASS_BRIGHT)
	theme.set_color("font_color", "CheckButton", COLOR_CREAM)

	# Separators
	var hsep := StyleBoxLine.new()
	hsep.color = Color(COLOR_BRASS_DARK, 0.5)
	hsep.thickness = 1
	theme.set_stylebox("separator", "HSeparator", hsep)
	var vsep := StyleBoxLine.new()
	vsep.color = Color(COLOR_BRASS_DARK, 0.5)
	vsep.thickness = 1
	vsep.vertical = true
	theme.set_stylebox("separator", "VSeparator", vsep)

	# Scrollbars
	var scroll_bg := _flat(COLOR_SLATE_DARK, COLOR_SLATE_DARK, 0, 4, 2, 2)
	var grabber := _flat(COLOR_WALNUT_LIGHT, COLOR_BRASS_DARK, 1, 4, 2, 2)
	var grabber_hi := _flat(COLOR_BRASS_DARK, COLOR_BRASS, 1, 4, 2, 2)
	for sb: String in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", sb, scroll_bg)
		theme.set_stylebox("grabber", sb, grabber)
		theme.set_stylebox("grabber_highlight", sb, grabber_hi)
		theme.set_stylebox("grabber_pressed", sb, grabber_hi)

	return theme


static func _flat(
	bg: Color, border: Color, border_w: int, radius: int, pad_x: int, pad_y: int
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_card_style(border_color: Color = COLOR_WALNUT_LIGHT) -> StyleBoxFlat:
	return _flat(COLOR_SLATE_LIGHT, border_color, 1, 8, 12, 10)


static func make_header_style() -> StyleBoxFlat:
	return _flat(COLOR_WALNUT, COLOR_BRASS_DARK, 1, 8, 16, 10)


static func make_hud_pill_style(bg: Color = Color(0.12, 0.14, 0.16, 0.86)) -> StyleBoxFlat:
	return _flat(bg, Color(COLOR_BRASS_DARK, 0.75), 1, 8, 12, 6)


static func make_badge_style(bg: Color) -> StyleBoxFlat:
	return _flat(bg, bg.lightened(0.2), 1, 5, 8, 3)


static func make_toast_style(severity: String) -> StyleBoxFlat:
	var border := COLOR_BRASS
	var bg := Color(0.15, 0.18, 0.20, 0.94)
	match severity:
		GameConstants.SEVERITY_SUCCESS:
			border = COLOR_EMERALD
			bg = Color(0.12, 0.22, 0.16, 0.94)
		GameConstants.SEVERITY_WARNING:
			border = COLOR_AMBER
			bg = Color(0.25, 0.19, 0.11, 0.94)
		GameConstants.SEVERITY_ERROR:
			border = COLOR_BORDEAUX
			bg = Color(0.27, 0.12, 0.12, 0.94)
	return _flat(bg, border, 2, 8, 14, 10)


static func style_primary_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", _flat(COLOR_BRASS_DARK, COLOR_BRASS, 2, 6, 16, 9))
	btn.add_theme_stylebox_override("hover", _flat(COLOR_BRASS, COLOR_BRASS_BRIGHT, 2, 6, 16, 9))
	btn.add_theme_stylebox_override("pressed", _flat(COLOR_WALNUT, COLOR_BRASS_BRIGHT, 2, 6, 16, 9))
	btn.add_theme_color_override("font_color", Color("#161a1d"))
	btn.add_theme_color_override("font_hover_color", Color("#161a1d"))
	btn.add_theme_color_override("font_pressed_color", COLOR_CREAM)


static func style_success_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", _flat(COLOR_EMERALD_DARK, COLOR_EMERALD, 2, 6, 14, 8))
	btn.add_theme_stylebox_override("hover", _flat(COLOR_EMERALD, Color("#76cf92"), 2, 6, 14, 8))
	btn.add_theme_stylebox_override("pressed", _flat(Color("#215433"), COLOR_EMERALD, 2, 6, 14, 8))


static func style_danger_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", _flat(COLOR_BORDEAUX_DARK, COLOR_BORDEAUX, 2, 6, 14, 8))
	btn.add_theme_stylebox_override("hover", _flat(COLOR_BORDEAUX, Color("#e06868"), 2, 6, 14, 8))
	btn.add_theme_stylebox_override("pressed", _flat(Color("#5c1c1c"), COLOR_BORDEAUX, 2, 6, 14, 8))


static func style_title_label(lbl: Label, size: int = 24) -> void:
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", COLOR_BRASS_BRIGHT)


static func style_subtitle_label(lbl: Label, size: int = 14) -> void:
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", COLOR_CREAM_MUTED)
