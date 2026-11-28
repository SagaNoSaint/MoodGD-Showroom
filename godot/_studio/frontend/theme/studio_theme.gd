class_name StudioTheme
extends RefCounted

const BG_BASE := Color(0.0, 0.0, 0.0, 1.0)
const BG_PANEL := Color(0.047, 0.047, 0.047, 1.0)
const BG_CARD := Color(0.0, 0.0, 0.0, 0.30)
const BG_INPUT := Color(0.0, 0.0, 0.0, 0.40)
const BG_HOVER := Color(1.0, 1.0, 1.0, 0.10)
const BG_ACTIVE := Color(1.0, 1.0, 1.0, 0.14)
const BG_DIM := Color(0.0, 0.0, 0.0, 0.16)
const BORDER := Color(1.0, 1.0, 1.0, 0.10)
const BORDER_BRIGHT := Color(1.0, 1.0, 1.0, 0.26)
const NOTCH := Color(0.022, 0.022, 0.026, 1.0)

const ACCENT := Color(1.0, 1.0, 1.0, 1.0)
const ACCENT_SOFT := Color(1.0, 1.0, 1.0, 0.16)
const GLASS_SHADER := preload("res://_studio/frontend/theme/glass.gdshader")
const PRIMARY_FILL := Color(0.949, 0.949, 0.949, 1.0)
const ON_PRIMARY := Color(0.0, 0.0, 0.0, 1.0)

const SUCCESS := Color(0.561, 0.831, 0.420, 1.0)
const WARNING := Color(0.880, 0.720, 0.360, 1.0)
const DANGER := Color(0.940, 0.420, 0.480, 1.0)

const TEXT_PRIMARY := Color(0.949, 0.949, 0.949, 1.0)
const TEXT_MUTED := Color(0.604, 0.604, 0.604, 1.0)
const TEXT_DIM := Color(0.361, 0.361, 0.361, 1.0)

static var _ui_font: Font = null
static var _mono_font: Font = null
static var _grabber_tex: ImageTexture = null
static var _grabber_hi_tex: ImageTexture = null

static func ui_font() -> Font:
	if _ui_font == null and ResourceLoader.exists("res://_studio/frontend/fonts/Inter.ttf"):
		_ui_font = load("res://_studio/frontend/fonts/Inter.ttf")
	return _ui_font

static func mono_font() -> Font:
	if _mono_font == null and ResourceLoader.exists("res://_studio/frontend/fonts/JetBrainsMono.ttf"):
		_mono_font = load("res://_studio/frontend/fonts/JetBrainsMono.ttf")
	return _mono_font

static func _slider_grabber(color: Color) -> ImageTexture:
	var img := Image.create(8, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y: int in 16:
		for x: int in 8:
			var corner := (x == 0 or x == 7) and (y == 0 or y == 15)
			if not corner:
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)

static func build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 12
	var uf := ui_font()
	if uf != null:
		theme.default_font = uf

	theme.set_color("font_color", "Label", TEXT_PRIMARY)
	theme.set_color("font_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_color("font_color", "LineEdit", TEXT_PRIMARY)
	theme.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	theme.set_color("caret_color", "LineEdit", ACCENT)
	theme.set_color("font_color", "OptionButton", TEXT_PRIMARY)
	theme.set_color("font_hover_color", "OptionButton", Color.WHITE)
	theme.set_color("font_pressed_color", "OptionButton", Color.WHITE)
	theme.set_color("font_color", "CheckButton", TEXT_PRIMARY)
	theme.set_color("font_color", "CheckBox", TEXT_PRIMARY)
	theme.set_color("font_color", "Tree", TEXT_PRIMARY)
	theme.set_color("title_button_color", "Tree", TEXT_MUTED)
	theme.set_color("font_color", "PopupMenu", TEXT_PRIMARY)
	theme.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	theme.set_color("default_color", "RichTextLabel", TEXT_PRIMARY)

	theme.set_stylebox("panel", "Panel", make_box(BG_PANEL, BORDER, 1, 0, 0, 0))
	theme.set_stylebox("panel", "PanelContainer", make_box(BG_PANEL, BORDER, 1, 0, 4, 6))

	theme.set_stylebox("normal", "Button", make_box(BG_CARD, BORDER, 1, 4, 5, 10))
	theme.set_stylebox("hover", "Button", make_box(BG_HOVER, BORDER_BRIGHT, 1, 4, 5, 10))
	theme.set_stylebox("pressed", "Button", make_box(ACCENT_SOFT, ACCENT, 1, 4, 5, 10))
	theme.set_stylebox("hover_pressed", "Button", make_box(BG_HOVER, ACCENT, 1, 4, 5, 10))
	theme.set_stylebox("disabled", "Button", make_box(BG_DIM, BORDER, 1, 4, 5, 10))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())

	theme.set_stylebox("normal", "OptionButton", make_box(BG_CARD, BORDER, 1, 4, 4, 8))
	theme.set_stylebox("hover", "OptionButton", make_box(BG_HOVER, BORDER_BRIGHT, 1, 4, 4, 8))
	theme.set_stylebox("pressed", "OptionButton", make_box(ACCENT_SOFT, ACCENT, 1, 4, 4, 8))
	theme.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())

	theme.set_stylebox("normal", "LineEdit", make_box(BG_INPUT, BORDER, 1, 4, 4, 8))
	theme.set_stylebox("focus", "LineEdit", make_box(BG_INPUT, ACCENT, 1, 4, 4, 8))
	theme.set_stylebox("read_only", "LineEdit", make_box(BG_DIM, BORDER, 1, 4, 4, 8))

	theme.set_stylebox("panel", "Tree", make_box(BG_INPUT, BORDER, 1, 4, 4, 4))
	theme.set_stylebox("selected", "Tree", make_box(ACCENT_SOFT, ACCENT, 1, 3, 2, 4))
	theme.set_stylebox("selected_focus", "Tree", make_box(ACCENT_SOFT, ACCENT, 1, 3, 2, 4))

	theme.set_stylebox("panel", "PopupMenu", make_box(BG_PANEL, BORDER_BRIGHT, 1, 6, 4, 4))
	theme.set_stylebox("hover", "PopupMenu", make_box(BG_HOVER, BORDER_BRIGHT, 1, 4, 4, 8))

	theme.set_stylebox("separator", "VSeparator", make_box(BORDER, Color.TRANSPARENT, 0, 0, 2, 0))
	theme.set_constant("separation", "VSeparator", 4)

	var slider_bg := make_box(BG_INPUT, BORDER, 1, 2, 2, 0)
	slider_bg.content_margin_top = 2
	slider_bg.content_margin_bottom = 2
	var slider_fill := make_box(BORDER_BRIGHT, BORDER_BRIGHT, 0, 2, 2, 0)
	slider_fill.content_margin_top = 2
	slider_fill.content_margin_bottom = 2
	theme.set_stylebox("slider", "HSlider", slider_bg)
	theme.set_stylebox("grabber_area", "HSlider", slider_fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)
	if _grabber_tex == null:
		_grabber_tex = _slider_grabber(PRIMARY_FILL)
	if _grabber_hi_tex == null:
		_grabber_hi_tex = _slider_grabber(Color.WHITE)
	theme.set_icon("grabber", "HSlider", _grabber_tex)
	theme.set_icon("grabber_highlight", "HSlider", _grabber_hi_tex)
	theme.set_icon("grabber_disabled", "HSlider", _grabber_tex)

	var sb_track := make_box(BG_BASE, Color.TRANSPARENT, 0, 2, 2, 2)
	var sb_grab := make_box(BORDER, Color.TRANSPARENT, 0, 2, 2, 2)
	var sb_grab_hi := make_box(BORDER_BRIGHT, Color.TRANSPARENT, 0, 2, 2, 2)
	theme.set_stylebox("scroll", "VScrollBar", sb_track)
	theme.set_stylebox("grabber", "VScrollBar", sb_grab)
	theme.set_stylebox("grabber_highlight", "VScrollBar", sb_grab_hi)
	theme.set_stylebox("grabber_pressed", "VScrollBar", sb_grab_hi)
	theme.set_stylebox("scroll", "HScrollBar", sb_track)
	theme.set_stylebox("grabber", "HScrollBar", sb_grab)
	theme.set_stylebox("grabber_highlight", "HScrollBar", sb_grab_hi)

	theme.set_constant("separation", "HSplitContainer", 2)
	theme.set_constant("separation", "VSplitContainer", 2)
	theme.set_stylebox("split_bar_background", "HSplitContainer", make_box(BORDER, Color.TRANSPARENT, 0, 0, 0, 0))
	theme.set_stylebox("split_bar_background", "VSplitContainer", make_box(BORDER, Color.TRANSPARENT, 0, 0, 0, 0))

	return theme

static func make_box(bg: Color, border: Color = BORDER, border_w: int = 1, radius: int = 4, pad_v: int = 4, pad_h: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	return sb

static func make_clear_box(pad_v: int = 6, pad_h: int = 8) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	return sb

static func make_glass_material(radius: float = 16.0, milk_alpha: float = 0.09, rim_strength: float = 0.85) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = GLASS_SHADER
	mat.set_shader_parameter("milk", Color(0.86, 0.89, 0.95, milk_alpha))
	mat.set_shader_parameter("rim_strength", rim_strength)
	mat.set_shader_parameter("radius", radius)
	return mat

static func make_glass_box(radius: int, pad_v: int, pad_h: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	sb.anti_aliasing = true
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	return sb

static func make_glass_panel(radius: int = 16, pad_v: int = 8, pad_h: int = 8, milk_alpha: float = 0.09, rim_strength: float = 0.85) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", make_glass_box(radius, pad_v, pad_h))
	var mat := make_glass_material(float(radius), milk_alpha, rim_strength)
	pc.material = mat
	pc.resized.connect(func() -> void: mat.set_shader_parameter("panel_size", pc.size))
	return pc

static func make_deck_button(text: String, tooltip: String = "", accent: bool = false, compact: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.tooltip_text = tooltip
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var ph := 6 if compact else 9
	var pv := 3 if compact else 4
	if accent:
		btn.add_theme_stylebox_override("normal", make_box(PRIMARY_FILL, PRIMARY_FILL, 1, 4, pv, ph))
		btn.add_theme_stylebox_override("hover", make_box(Color.WHITE, Color.WHITE, 1, 4, pv, ph))
		btn.add_theme_stylebox_override("pressed", make_box(Color(0.82, 0.82, 0.82, 1.0), Color.WHITE, 1, 4, pv, ph))
		btn.add_theme_color_override("font_color", ON_PRIMARY)
		btn.add_theme_color_override("font_hover_color", ON_PRIMARY)
		btn.add_theme_color_override("font_pressed_color", ON_PRIMARY)
	elif compact:
		btn.add_theme_stylebox_override("normal", make_box(BG_CARD, BORDER, 1, 4, pv, ph))
		btn.add_theme_stylebox_override("hover", make_box(BG_HOVER, BORDER_BRIGHT, 1, 4, pv, ph))
		btn.add_theme_stylebox_override("pressed", make_box(ACCENT_SOFT, ACCENT, 1, 4, pv, ph))
		btn.add_theme_stylebox_override("hover_pressed", make_box(BG_HOVER, ACCENT, 1, 4, pv, ph))
	return btn

static func make_deck_toggle(text: String, pressed: bool = false, tooltip: String = "", compact: bool = false) -> Button:
	var btn := make_deck_button(text, tooltip, false, compact)
	btn.toggle_mode = true
	btn.button_pressed = pressed
	return btn

static func make_deck_slider(min_val: float, max_val: float, step_val: float, value: float) -> HSlider:
	var sl := HSlider.new()
	sl.min_value = min_val
	sl.max_value = max_val
	sl.step = step_val
	sl.value = value
	sl.focus_mode = Control.FOCUS_NONE
	sl.scrollable = false
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return sl

static func make_deck_option(items: Array[String], selected_idx: int = 0) -> OptionButton:
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	for item: String in items:
		opt.add_item(item)
	if selected_idx >= 0 and selected_idx < items.size():
		opt.selected = selected_idx
	return opt

static func make_badge(text: String, color: Color) -> PanelContainer:
	var pc := PanelContainer.new()
	var is_mono := color.is_equal_approx(ACCENT)
	var bg := BG_CARD if is_mono else color.darkened(0.82)
	var brd := BORDER_BRIGHT if is_mono else color.darkened(0.35)
	var txt := TEXT_PRIMARY if is_mono else color.lightened(0.25)
	pc.add_theme_stylebox_override("panel", make_box(bg, brd, 1, 3, 1, 5))
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", txt)
	var mf := mono_font()
	if mf != null:
		lbl.add_theme_font_override("font", mf)
	pc.add_child(lbl)
	return pc

static func make_section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", TEXT_MUTED)
	return lbl

static func make_card_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", make_box(BG_CARD, BORDER, 1, 4, 6, 8))
	return pc

static func apply_mono_font(ctrl: Control, font_size: int = 11) -> void:
	var mf := mono_font()
	if mf != null:
		ctrl.add_theme_font_override("font", mf)
	ctrl.add_theme_font_size_override("font_size", font_size)
