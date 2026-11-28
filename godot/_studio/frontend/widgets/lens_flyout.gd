class_name LensFlyout
extends PanelContainer

const COLOR_MODES := [["off", "Off", "No colour lens"], ["palette", "Palette", "Snap every pixel to the nearest palette colour (OKLab)"], ["15bit", "15-bit", "5 bits per channel, like PS1-era colour depth"]]

var _backend: StudioBackend
var _outline_btn: Button
var _color_btns: Dictionary = {}
var _palette_row: HBoxContainer
var _palette_btns: Dictionary = {}
var _dither_btn: Button
var _crt_btn: Button

func _init() -> void:
	name = "LensFlyout"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", StudioTheme.make_glass_box(14, 10, 12))
	var mat := StudioTheme.make_glass_material(14.0)
	material = mat
	resized.connect(func() -> void: mat.set_shader_parameter("panel_size", size))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	add_child(box)
	box.add_child(StudioTheme.make_section_label("Lenses"))

	_outline_btn = StudioTheme.make_deck_toggle("Ink outline", false, "1 px ink line where depth jumps; follows the pixel size", true)
	_outline_btn.name = "LensOutline"
	_outline_btn.toggled.connect(func(on: bool) -> void: _apply_env({"lens_outline": on}))
	box.add_child(_outline_btn)

	box.add_child(_small_label("Colour"))
	var color_row := HBoxContainer.new()
	color_row.add_theme_constant_override("separation", 4)
	box.add_child(color_row)
	var group := ButtonGroup.new()
	for m: Array in COLOR_MODES:
		var b := StudioTheme.make_deck_toggle(str(m[1]), m[0] == "off", str(m[2]), true)
		b.name = "LensColor_" + str(m[0])
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var mode := str(m[0])
		b.pressed.connect(func() -> void: _apply_env({"lens_color": mode}))
		color_row.add_child(b)
		_color_btns[mode] = b

	_palette_row = HBoxContainer.new()
	_palette_row.add_theme_constant_override("separation", 4)
	box.add_child(_palette_row)

	var fx_row := HBoxContainer.new()
	fx_row.add_theme_constant_override("separation", 4)
	box.add_child(fx_row)
	_dither_btn = StudioTheme.make_deck_toggle("Dither", false, "Ordered 4x4 dither, aligned to the pixel size", true)
	_dither_btn.name = "LensDither"
	_dither_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dither_btn.toggled.connect(func(on: bool) -> void: _apply_env({"lens_dither": on}))
	fx_row.add_child(_dither_btn)
	_crt_btn = StudioTheme.make_deck_toggle("CRT", false, "Scanlines, RGB mask, slight curve and vignette", true)
	_crt_btn.name = "LensCrt"
	_crt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crt_btn.toggled.connect(func(on: bool) -> void: _apply_env({"lens_crt": on}))
	fx_row.add_child(_crt_btn)

	var clear := StudioTheme.make_deck_button("All off", "Turn every lens off")
	clear.name = "LensAllOff"
	clear.pressed.connect(func() -> void: _apply_env({"lens_outline": false, "lens_color": "off", "lens_dither": false, "lens_crt": false}))
	box.add_child(clear)

func _small_label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	return l

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	var group := ButtonGroup.new()
	for pal: Dictionary in _backend.stage.lens_palettes():
		var pid := str(pal["id"])
		var b := StudioTheme.make_deck_toggle(str(pal["name"]), false, "%s (%d colours)" % [str(pal["name"]), int(pal["colors"])], true)
		b.name = "LensPalette_" + pid
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.pressed.connect(func() -> void: _apply_env({"lens_palette": pid}))
		_palette_row.add_child(b)
		_palette_btns[pid] = b
	_backend.environment_changed.connect(_sync)
	_sync(_backend.stage.get_environment_state())

func _apply_env(params: Dictionary) -> void:
	if _backend != null:
		_backend.set_environment(params)

func _sync(st: Dictionary) -> void:
	_outline_btn.set_pressed_no_signal(bool(st.get("lens_outline", false)))
	var mode := str(st.get("lens_color", "off"))
	for m: String in _color_btns:
		(_color_btns[m] as Button).set_pressed_no_signal(m == mode)
	_palette_row.visible = mode == "palette"
	var pid := str(st.get("lens_palette", ""))
	for p: String in _palette_btns:
		(_palette_btns[p] as Button).set_pressed_no_signal(p == pid)
	_dither_btn.set_pressed_no_signal(bool(st.get("lens_dither", false)))
	_dither_btn.disabled = mode == "off"
	_crt_btn.set_pressed_no_signal(bool(st.get("lens_crt", false)))
