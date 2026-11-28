class_name AssetPicker
extends HBoxContainer

signal popover_toggled(open: bool)

const CHIP_SIZE := Vector2(280, 40)

var chip: Button
var _library: LibraryPanel
var _backend: StudioBackend
var _name_lbl: Label
var _count_lbl: Label
var _chevron: GlyphIcon

func setup(library: LibraryPanel) -> void:
	_library = library
	name = "AssetPicker"
	add_theme_constant_override("separation", 8)
	alignment = BoxContainer.ALIGNMENT_BEGIN

	chip = Button.new()
	chip.name = "AssetPickerChip"
	chip.toggle_mode = true
	chip.focus_mode = Control.FOCUS_NONE
	chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	chip.tooltip_text = "Library: pick an asset"
	chip.custom_minimum_size = CHIP_SIZE
	chip.add_theme_stylebox_override("normal", StudioTheme.make_box(Color(0, 0, 0, 0.22), StudioTheme.BORDER, 1, 9, 0, 0))
	chip.add_theme_stylebox_override("hover", StudioTheme.make_box(Color(1, 1, 1, 0.07), StudioTheme.BORDER_BRIGHT, 1, 9, 0, 0))
	chip.add_theme_stylebox_override("pressed", StudioTheme.make_box(Color(1, 1, 1, 0.12), StudioTheme.BORDER_BRIGHT, 1, 9, 0, 0))
	chip.add_theme_stylebox_override("hover_pressed", StudioTheme.make_box(Color(1, 1, 1, 0.15), StudioTheme.BORDER_BRIGHT, 1, 9, 0, 0))
	chip.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	chip.toggled.connect(func(on: bool) -> void: popover_toggled.emit(on))
	add_child(chip)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for m: String in ["margin_top", "margin_bottom"]:
		pad.add_theme_constant_override(m, 4)
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 8)
	chip.add_child(pad)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	pad.add_child(row)

	_name_lbl = Label.new()
	_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_lbl.clip_text = true
	_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_name_lbl)

	_count_lbl = Label.new()
	_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_lbl.add_theme_font_size_override("font_size", 10)
	_count_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	row.add_child(_count_lbl)

	_chevron = GlyphIcon.new()
	_chevron.auto_fill = false
	_chevron.kind = "chevron_up"
	_chevron.custom_minimum_size = Vector2(14, 0)
	_chevron.color = Color(1, 1, 1, 0.6)
	row.add_child(_chevron)

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_backend.library_changed.connect(refresh)
	_backend.asset_loaded.connect(func(_aid: String, _info: Dictionary) -> void: refresh())
	_backend.asset_unloaded.connect(refresh)
	_backend.asset_updated.connect(func(_aid: String) -> void: refresh())
	refresh()

func set_open(open: bool) -> void:
	chip.set_pressed_no_signal(open)
	_chevron.kind = "chevron_down" if open else "chevron_up"
	_chevron.queue_redraw()

func refresh() -> void:
	if _backend == null:
		return
	var count := _backend.list_assets({}).size()
	_count_lbl.text = "%d" % count
	var aid := _backend.active_asset_id
	if aid.is_empty():
		_name_lbl.text = "Library" if count > 0 else "Library is empty"
		_name_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
		chip.tooltip_text = "Library: pick an asset"
		return
	var entry := _backend.get_asset_entry(aid)
	var meta: Dictionary = entry.get("metadata", {})
	_name_lbl.text = str(meta.get("name", aid))
	_name_lbl.remove_theme_color_override("font_color")
	chip.tooltip_text = LibraryPanel.display_path(entry) if not entry.is_empty() else "Library: pick an asset"
