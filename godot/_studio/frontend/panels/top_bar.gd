class_name TopBar
extends Control

signal import_file_requested()
signal import_folder_requested()
signal export_requested()
signal toggle_panel_requested(panel_name: String, visible: bool)
signal toggle_fullscreen_viewport_requested()
signal window_minimize_requested()
signal window_toggle_mode_requested()
signal window_close_requested()

const NOTCH_H := 54.0
const SLANT := 30.0
const BOTTOM_R := 18.0
const PAD := 10.0
const ICON_SIZE := Vector2(34, 34)

var _backend: StudioBackend
var _row: HBoxContainer
var _asset_badge_box: HBoxContainer
var _scene_selector: OptionButton
var _btn_reload: Button
var _btn_validate: Button
var _btn_export: Button
var _btn_detached: Button
var _btn_left: Button
var _btn_right: Button
var _btn_bottom: Button
var _btn_full: Button
var _btn_win_min: Button
var _btn_win_mode: Button
var _btn_win_close: Button
var _win_mode_glyph: GlyphIcon
var _scene_paths: Array[String] = []
var _outline := PackedVector2Array()
var _parent_width: float = 0.0

func _ready() -> void:
	name = "Notch"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()

func _build_ui() -> void:
	_row = HBoxContainer.new()
	_row.name = "NotchRow"
	_row.add_theme_constant_override("separation", 2)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.minimum_size_changed.connect(func() -> void:
		if _parent_width > 0.0:
			layout_notch(_parent_width)
	)
	add_child(_row)

	var btn_imp_file := GlyphIcon.make_icon_button("import", "Import .tscn, .glb, .gltf or .zip")
	btn_imp_file.name = "NotchImport"
	btn_imp_file.pressed.connect(func() -> void: import_file_requested.emit())
	_row.add_child(btn_imp_file)

	var btn_imp_dir := GlyphIcon.make_icon_button("folder", "Import a multi-file asset folder")
	btn_imp_dir.name = "NotchFolder"
	btn_imp_dir.pressed.connect(func() -> void: import_folder_requested.emit())
	_row.add_child(btn_imp_dir)

	_row.add_child(_make_gap())

	_asset_badge_box = HBoxContainer.new()
	_asset_badge_box.add_theme_constant_override("separation", 3)
	_row.add_child(_asset_badge_box)

	_scene_selector = OptionButton.new()
	_scene_selector.focus_mode = Control.FOCUS_NONE
	_scene_selector.visible = false
	_scene_selector.custom_minimum_size = Vector2(110, 0)
	_scene_selector.tooltip_text = "Switch between primary and demo scenes"
	_scene_selector.item_selected.connect(_on_scene_selected)
	_row.add_child(_scene_selector)

	_row.add_child(_make_gap())

	_btn_reload = GlyphIcon.make_icon_button("reload", "Reload from source (F5)")
	_btn_reload.disabled = true
	_btn_reload.pressed.connect(func() -> void:
		if _backend != null and _backend.active_asset_id != "":
			_backend.reload_asset(_backend.active_asset_id)
	)
	_row.add_child(_btn_reload)

	_btn_validate = GlyphIcon.make_icon_button("validate", "Validate asset")
	_btn_validate.disabled = true
	_btn_validate.pressed.connect(func() -> void:
		if _backend != null and _backend.active_asset_id != "":
			_backend.validate_asset(_backend.active_asset_id)
	)
	_row.add_child(_btn_validate)

	_btn_export = GlyphIcon.make_icon_button("export", "Export in its native format")
	_btn_export.disabled = true
	_btn_export.pressed.connect(func() -> void: export_requested.emit())
	_row.add_child(_btn_export)

	_btn_detached = GlyphIcon.make_icon_button("isowin", "Open in a separate isolated window")
	_btn_detached.disabled = true
	_btn_detached.pressed.connect(_on_detached_pressed)
	_row.add_child(_btn_detached)

	_row.add_child(_make_gap())

	_btn_left = GlyphIcon.make_icon_button("panel_left", "Tools", true, true)
	_btn_left.name = "NotchToggleLeft"
	_btn_left.toggled.connect(func(v: bool) -> void: toggle_panel_requested.emit("left", v))
	_row.add_child(_btn_left)

	_btn_bottom = GlyphIcon.make_icon_button("panel_bottom", "Library", true, true)
	_btn_bottom.name = "NotchToggleBottom"
	_btn_bottom.toggled.connect(func(v: bool) -> void: toggle_panel_requested.emit("bottom", v))
	_row.add_child(_btn_bottom)

	_btn_right = GlyphIcon.make_icon_button("panel_right", "Inspector", true, true)
	_btn_right.name = "NotchToggleRight"
	_btn_right.toggled.connect(func(v: bool) -> void: toggle_panel_requested.emit("right", v))
	_row.add_child(_btn_right)

	_btn_full = GlyphIcon.make_icon_button("full", "Hide everything for clean screen recording (F11)", true, false)
	_btn_full.name = "NotchFullView"
	_btn_full.pressed.connect(func() -> void: toggle_fullscreen_viewport_requested.emit())
	_row.add_child(_btn_full)

	for ch: Node in _row.get_children():
		if ch is Button and (ch as Button).get_child_count() > 0 and (ch as Button).get_child(0) is GlyphIcon:
			(ch as Button).custom_minimum_size = ICON_SIZE
			((ch as Button).get_child(0) as GlyphIcon).width = 1.7

func _make_gap() -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(10, 1)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap

func make_window_controls() -> HBoxContainer:
	var box := HBoxContainer.new()
	box.name = "WindowControls"
	box.add_theme_constant_override("separation", 6)
	_btn_win_min = _make_window_btn("minimize", "Minimize", false)
	_btn_win_min.name = "WindowMinimizeButton"
	_btn_win_min.pressed.connect(func() -> void: window_minimize_requested.emit())
	box.add_child(_btn_win_min)
	_btn_win_mode = _make_window_btn("restore", "Windowed / Fullscreen", false)
	_btn_win_mode.name = "WindowModeButton"
	_win_mode_glyph = _btn_win_mode.get_child(0) as GlyphIcon
	_btn_win_mode.pressed.connect(func() -> void: window_toggle_mode_requested.emit())
	box.add_child(_btn_win_mode)
	_btn_win_close = _make_window_btn("close", "Exit MoodGD Showroom", true)
	_btn_win_close.name = "WindowCloseButton"
	_btn_win_close.pressed.connect(func() -> void: window_close_requested.emit())
	box.add_child(_btn_win_close)
	return box

func _make_window_btn(glyph_kind: String, tip: String, is_close: bool) -> Button:
	var btn := Button.new()
	btn.tooltip_text = tip
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(26, 26)
	var clear := StyleBoxEmpty.new()
	for st: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		btn.add_theme_stylebox_override(st, clear)
	var g := GlyphIcon.new()
	g.kind = glyph_kind
	g.width = 1.4
	g.color = Color(1.0, 1.0, 1.0, 0.46)
	g.hover_color = Color(1.0, 0.62, 0.62, 0.95) if is_close else Color(1.0, 1.0, 1.0, 0.92)
	btn.add_child(g)
	return btn

func layout_notch(parent_width: float) -> void:
	if _row == null:
		return
	_parent_width = parent_width
	var row_min := _row.get_combined_minimum_size()
	var w := row_min.x + 2.0 * (SLANT + PAD)
	var new_size := Vector2(roundf(w), NOTCH_H)
	var new_pos := Vector2(roundf((parent_width - new_size.x) * 0.5), 0.0)
	if new_size != size or new_pos != position:
		position = new_pos
		size = new_size
		_row.position = Vector2(SLANT + PAD, roundf((NOTCH_H - row_min.y) * 0.5) - 1.0)
		_row.size = row_min
		_rebuild_outline()
		queue_redraw()

func _rebuild_outline() -> void:
	var w := size.x
	var h := NOTCH_H
	var pts := PackedVector2Array()
	pts.append(Vector2(-2.0, -2.0))
	var steps := 14
	for i: int in steps + 1:
		var t := float(i) / float(steps)
		var p0 := Vector2(-2.0, 0.0)
		var p1 := Vector2(SLANT * 0.55, 0.0)
		var p2 := Vector2(SLANT, (h - BOTTOM_R) * 0.35)
		var p3 := Vector2(SLANT, h - BOTTOM_R)
		var u := 1.0 - t
		pts.append(p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t)
	for i: int in range(1, 9):
		var a := PI - (PI * 0.5) * float(i) / 8.0
		pts.append(Vector2(SLANT + BOTTOM_R, h - BOTTOM_R) + Vector2(cos(a), sin(a)) * BOTTOM_R)
	var left_half := pts.duplicate()
	var right := PackedVector2Array()
	for i: int in range(left_half.size() - 1, -1, -1):
		var q := left_half[i]
		right.append(Vector2(w - q.x, q.y))
	pts.append_array(right)
	_outline = pts

func _draw() -> void:
	if _outline.size() < 3:
		return
	draw_colored_polygon(_outline, StudioTheme.NOTCH)
	var rim := PackedVector2Array()
	for i: int in range(1, _outline.size() - 1):
		rim.append(_outline[i])
	draw_polyline(rim, StudioTheme.NOTCH, 1.2, true)
	draw_polyline(rim, Color(1.0, 1.0, 1.0, 0.07), 1.0, true)

func _has_point(point: Vector2) -> bool:
	return _outline.size() >= 3 and Geometry2D.is_point_in_polygon(point, _outline)

func sync_window_mode(is_fullscreen: bool) -> void:
	if _win_mode_glyph != null:
		_win_mode_glyph.kind = "restore" if is_fullscreen else "maximize"
		_win_mode_glyph.queue_redraw()
	if _btn_win_mode != null:
		_btn_win_mode.tooltip_text = "Windowed" if is_fullscreen else "Fullscreen"

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_backend.asset_loaded.connect(_on_asset_loaded)
	_backend.asset_unloaded.connect(_on_asset_unloaded)
	_backend.validation_completed.connect(func(_rep: Dictionary) -> void: _refresh_active_header())

func sync_panel_toggles(left_v: bool, right_v: bool, bottom_v: bool, full_v: bool) -> void:
	_btn_left.set_pressed_no_signal(left_v)
	_btn_right.set_pressed_no_signal(right_v)
	_btn_bottom.set_pressed_no_signal(bottom_v)
	_btn_full.set_pressed_no_signal(full_v)
	for b: Button in [_btn_left, _btn_right, _btn_bottom, _btn_full]:
		b.queue_redraw()

func _on_asset_loaded(_asset_id: String, _info: Dictionary) -> void:
	_refresh_active_header()

func _on_asset_unloaded() -> void:
	_clear_badges()
	_scene_selector.visible = false
	_btn_reload.disabled = true
	_btn_validate.disabled = true
	_btn_export.disabled = true
	_btn_detached.disabled = true

func _refresh_active_header() -> void:
	if _backend == null or _backend.active_asset_id.is_empty():
		_on_asset_unloaded()
		return
	var entry := _backend.get_asset_entry(_backend.active_asset_id)
	var meta: Dictionary = entry.get("metadata", {})

	_clear_badges()
	var kind := str(entry.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var kind_label := "TSCN" if kind == StudioContracts.KIND_SINGLE_TSCN else ("ZIP" if kind == StudioContracts.KIND_PACKAGE_ZIP else "PKG")
	_asset_badge_box.add_child(StudioTheme.make_badge(kind_label, StudioTheme.ACCENT))
	var dim := str(meta.get("type", "3D"))
	_asset_badge_box.add_child(StudioTheme.make_badge(dim, StudioTheme.SUCCESS if dim == "3D" else StudioTheme.WARNING))
	var val_status := str(entry.get("validation_status", "not_run"))
	if val_status != "not_run":
		var vc := StudioTheme.SUCCESS if val_status == "pass" else (StudioTheme.WARNING if val_status == "warn" else StudioTheme.DANGER)
		_asset_badge_box.add_child(StudioTheme.make_badge(val_status.to_upper(), vc))

	_scene_selector.clear()
	_scene_paths.clear()
	var primary_scene := str(entry.get("entry_scene_path", ""))
	var demos: Array = entry.get("demo_scenes", [])
	if not demos.is_empty():
		_scene_paths.append(primary_scene)
		_scene_selector.add_item("Primary: " + primary_scene.get_file())
		var sel := 0
		for d_var: Variant in demos:
			var dp := str(d_var)
			_scene_paths.append(dp)
			_scene_selector.add_item("Demo: " + dp.get_file())
			if dp == _backend.active_scene_path:
				sel = _scene_paths.size() - 1
		_scene_selector.selected = sel
		_scene_selector.visible = true
	else:
		_scene_selector.visible = false

	_btn_reload.disabled = false
	_btn_validate.disabled = false
	_btn_export.disabled = false
	_btn_detached.disabled = false

func _on_scene_selected(idx: int) -> void:
	if _backend == null or _backend.active_asset_id.is_empty():
		return
	if idx >= 0 and idx < _scene_paths.size():
		_backend.load_asset(_backend.active_asset_id, _scene_paths[idx])

func _on_detached_pressed() -> void:
	if _backend == null or _backend.active_asset_id.is_empty():
		return
	var st := _backend.process_mgr.get_detached_status()
	if bool(st.get("running", false)):
		_backend.stop_detached_preview()
		_btn_detached.tooltip_text = "Open in a separate isolated window"
	else:
		var res := _backend.launch_detached_preview(_backend.active_asset_id)
		if bool(res.get("ok", false)):
			_btn_detached.tooltip_text = "Stop the isolated window"

func _clear_badges() -> void:
	for ch: Node in _asset_badge_box.get_children():
		_asset_badge_box.remove_child(ch)
		ch.queue_free()
