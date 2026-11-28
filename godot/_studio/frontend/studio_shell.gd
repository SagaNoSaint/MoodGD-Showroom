class_name StudioShell
extends Control

const SCREEN_FRAME_SHADER := preload("res://_studio/frontend/theme/viewport_frame.gdshader")
const EDGE := 12.0
const DOCK_TOP := 48.0
const DOCK_GAP := 10.0
const SIDE_W := 192.0
const RAIL_W := 66.0
const BOTTOM_PAD := 10.0
const BOTTOM_MIN_W := 240.0
const POPOVER_MAX := Vector2(720.0, 430.0)
const POPOVER_MIN_W := 360.0
const SCREEN_RADIUS := 44.0
const REVEAL_SECONDS := 2.0

const SPIN_SPEEDS := [["slow", "Slow", "15 deg/s"], ["normal", "Normal", "36 deg/s"], ["fast", "Fast", "90 deg/s"]]

var _backend: StudioBackend
var _top_bar: TopBar
var _library_panel: LibraryPanel
var _viewport_panel: ViewportPanel
var _inspector_panel: InspectorPanel
var _dialogs: ModalDialogs
var _loading: LoadingCircle
var _pending_imports := PackedStringArray()
var _importing := false
var _dock_left: GlassDock
var _dock_right: GlassDock
var _dock_bottom: GlassDock
var _asset_picker: AssetPicker
var _spin_option: OptionButton
var _projection_option: OptionButton
var _snapshot_mode_btn: Button
var _snapshot_overlay: SnapshotOverlay
var _snapshot_mode: bool = false
var _saved_gizmo_vis: bool = false
var _library_popover: PanelContainer
var _light_flyout: PanelContainer
var _turntable_flyout: TurntableFlyout
var _lens_flyout: LensFlyout
var _pending_turntable: Dictionary = {}
var _window_controls: HBoxContainer
var _window_grips: WindowGrips
var _last_window_full: int = -1
var _screen_frame: ColorRect
var _screen_frame_mat: ShaderMaterial
var _fps_layer: CanvasLayer
var _fps_pill: PanelContainer
var _fps_label: Label
var _fps_accum: float = 0.0
var _show_panels_layer: CanvasLayer
var _show_panels_pill: PanelContainer
var _show_panels_btn: Button
var _clean_view: bool = false
var _reveal_timer: float = 0.0
var _fullscreen_viewport: bool = false
var _saved_vis: Dictionary = {"left": true, "right": true, "bottom": true}
var _chrome_visible: bool = true

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = StudioTheme.build_theme()
	_build_layout()
	_build_fps_counter()
	get_window().files_dropped.connect(_on_files_dropped)
	resized.connect(_layout_chrome)
	call_deferred("_layout_chrome")

func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = StudioTheme.BG_BASE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_viewport_panel = ViewportPanel.new()
	_viewport_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_viewport_panel)

	var rail_scroll := ScrollContainer.new()
	rail_scroll.name = "ToolRailScroll"
	rail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	rail_scroll.focus_mode = Control.FOCUS_NONE
	rail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rail := _viewport_panel.get_tool_rail()
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail_scroll.add_child(rail)
	_dock_left = GlassDock.new()
	_dock_left.setup("left", "Tools", rail_scroll, true)
	_dock_left.handle_pressed.connect(_on_dock_handle)
	add_child(_dock_left)
	_viewport_panel.light_flyout_toggled.connect(func(_open: bool) -> void: _layout_chrome())

	_library_panel = LibraryPanel.new()
	_library_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_library_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_library_panel.asset_selected.connect(_on_asset_selected)
	_library_panel.export_asset_requested.connect(_on_export_asset_requested)
	_library_panel.edit_tags_requested.connect(_on_edit_tags_requested)
	_library_popover = StudioTheme.make_glass_panel(16, 10, 10)
	_library_popover.name = "LibraryPopover"
	_library_popover.visible = false
	_library_popover.mouse_filter = Control.MOUSE_FILTER_STOP
	_library_popover.add_child(_library_panel)

	_inspector_panel = InspectorPanel.new()
	_inspector_panel.custom_minimum_size = Vector2(158, 0)
	_inspector_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_panel.load_showroom_requested.connect(_on_load_showroom_requested)
	_dock_right = GlassDock.new()
	_dock_right.setup("right", "Inspector", _inspector_panel)
	_dock_right.handle_pressed.connect(_on_dock_handle)
	add_child(_dock_right)

	_asset_picker = AssetPicker.new()
	_asset_picker.setup(_library_panel)
	_asset_picker.popover_toggled.connect(_set_library_open)
	var bottom_row := _build_bottom_bar()
	_dock_bottom = GlassDock.new()
	_dock_bottom.setup("bottom", "Library", bottom_row)
	_dock_bottom.handle_pressed.connect(_on_dock_handle)
	add_child(_dock_bottom)

	_light_flyout = _viewport_panel.get_light_flyout()
	add_child(_light_flyout)
	_turntable_flyout = TurntableFlyout.new()
	_turntable_flyout.record_requested.connect(_on_turntable_record)
	_turntable_flyout.show_file_requested.connect(func(p: String) -> void: OS.shell_show_in_file_manager(p))
	add_child(_turntable_flyout)
	_lens_flyout = LensFlyout.new()
	add_child(_lens_flyout)
	add_child(_library_popover)

	_window_grips = WindowGrips.new()
	add_child(_window_grips)
	_viewport_panel.window_mode_toggle_requested.connect(_on_window_toggle_mode)

	_top_bar = TopBar.new()
	_top_bar.import_file_requested.connect(_on_import_file_requested)
	_top_bar.import_folder_requested.connect(_on_import_folder_requested)
	_top_bar.export_requested.connect(func() -> void:
		if _backend != null and _backend.active_asset_id != "":
			_on_export_asset_requested(_backend.active_asset_id)
	)
	_top_bar.toggle_panel_requested.connect(_on_toggle_panel)
	_top_bar.toggle_fullscreen_viewport_requested.connect(_toggle_fullscreen_viewport)
	_top_bar.window_minimize_requested.connect(_on_window_minimize)
	_top_bar.window_toggle_mode_requested.connect(_on_window_toggle_mode)
	_top_bar.window_close_requested.connect(_on_window_close)
	add_child(_top_bar)

	_loading = LoadingCircle.new()
	add_child(_loading)

	_window_controls = _top_bar.make_window_controls()
	add_child(_window_controls)

	_screen_frame = ColorRect.new()
	_screen_frame.name = "ScreenCorners"
	_screen_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_frame_mat = ShaderMaterial.new()
	_screen_frame_mat.shader = SCREEN_FRAME_SHADER
	_screen_frame_mat.set_shader_parameter("corner_radius", SCREEN_RADIUS)
	_screen_frame_mat.set_shader_parameter("border_width", 0.0)
	_screen_frame_mat.set_shader_parameter("outer_color", StudioTheme.NOTCH)
	_screen_frame_mat.set_shader_parameter("border_color", StudioTheme.NOTCH)
	_screen_frame.material = _screen_frame_mat
	add_child(_screen_frame)

	_snapshot_overlay = SnapshotOverlay.new()
	_snapshot_overlay.shutter_requested.connect(func() -> void: _on_snapshot_shutter())
	_snapshot_overlay.back_requested.connect(func() -> void: set_snapshot_mode(false))
	add_child(_snapshot_overlay)

	_dialogs = ModalDialogs.new()
	_dialogs.file_import_chosen.connect(_import_and_open)
	_dialogs.folder_import_chosen.connect(_import_and_open)
	_dialogs.export_path_chosen.connect(func(aid: String, dest: String) -> void:
		if _backend != null:
			_backend.export_asset(aid, dest)
	)
	_dialogs.turntable_path_chosen.connect(_start_turntable)
	_dialogs.screenshot_path_chosen.connect(_on_screenshot_path_chosen)
	_dialogs.showroom_file_chosen.connect(func(path: String) -> void:
		if _backend != null:
			_backend.set_showroom(path)
	)
	_dialogs.user_tags_saved.connect(func(aid: String, tags: Array) -> void:
		if _backend != null:
			_backend.set_user_tags(aid, tags)
	)
	add_child(_dialogs)

func _build_fps_counter() -> void:
	_fps_layer = CanvasLayer.new()
	_fps_layer.layer = 100
	add_child(_fps_layer)

	_fps_pill = StudioTheme.make_glass_panel(10, 3, 9, 0.08, 0.16)
	_fps_pill.name = "FpsPill"
	_fps_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_pill.position = Vector2(EDGE + 14.0, 14.0)
	_fps_layer.add_child(_fps_pill)

	_fps_label = Label.new()
	_fps_label.text = "-- FPS"
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	StudioTheme.apply_mono_font(_fps_label, 10)
	_fps_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.58))
	_fps_pill.add_child(_fps_label)

	_show_panels_layer = CanvasLayer.new()
	_show_panels_layer.layer = 101
	_show_panels_layer.visible = false
	add_child(_show_panels_layer)

	_show_panels_pill = StudioTheme.make_glass_panel(12, 4, 10, 0.10, 0.22)
	_show_panels_pill.name = "ShowPanelsPill"
	_show_panels_pill.position = Vector2(16.0, 16.0)
	_show_panels_pill.visible = false
	_show_panels_layer.add_child(_show_panels_pill)

	_show_panels_btn = StudioTheme.make_deck_button("Show panels", "Bring the panels back (Esc or F11)")
	_show_panels_btn.name = "ShowPanelsButton"
	_show_panels_btn.pressed.connect(func() -> void: set_clean_view(false))
	_show_panels_pill.add_child(_show_panels_btn)

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_top_bar.bind_backend(_backend)
	_library_panel.bind_backend(_backend)
	_asset_picker.bind_backend(_backend)
	_turntable_flyout.bind_backend(_backend)
	_lens_flyout.bind_backend(_backend)
	_viewport_panel.bind_backend(_backend)
	_inspector_panel.bind_backend(_backend)
	_backend.asset_loading_started.connect(func(aid: String) -> void:
		var meta: Dictionary = _backend.get_asset_entry(aid).get("metadata", {})
		_loading.begin(str(meta.get("name", aid)))
	)
	_backend.asset_loading_phase.connect(func(_aid: String, phase: String) -> void: _loading.set_phase(phase))
	_backend.asset_loaded.connect(func(_aid: String, _info: Dictionary) -> void: _loading.end())
	_backend.asset_loading_cancelled.connect(func(_aid: String) -> void: _loading.end())
	_backend.asset_load_failed.connect(func(_aid: String, _err: String) -> void: _loading.end())
	_backend.asset_unloaded.connect(func() -> void: _loading.end())
	_backend.turntable_spin_changed.connect(_sync_bottom_spin_ui)
	_backend.camera_changed.connect(_sync_projection_ui)
	_sync_projection_ui(_backend.stage.get_camera_state())
	_backend.asset_loaded.connect(func(_aid: String, _info: Dictionary) -> void: _sync_bottom_controls_enabled())
	_backend.asset_unloaded.connect(_sync_bottom_controls_enabled)
	_backend.turntable_progress.connect(func(_d: int, _t: int) -> void: _sync_bottom_controls_enabled())
	_backend.turntable_finished.connect(func(_r: Dictionary) -> void: _sync_bottom_controls_enabled())
	var sub_vp := _backend.get_preview_viewport()
	if sub_vp != null:
		sub_vp.size_changed.connect(func() -> void:
			if _snapshot_overlay != null:
				_snapshot_overlay.set_viewport_pixel_size(sub_vp.size)
		)
		_snapshot_overlay.set_viewport_pixel_size(sub_vp.size)
	_sync_bottom_spin_ui(_backend.get_turntable_spin())
	_sync_bottom_controls_enabled()
	_apply_saved_panel_visibility()
	_sync_window_mode_glyph()
	_layout_chrome()

func set_ui_chrome_visible(vis: bool) -> void:
	_chrome_visible = vis
	_top_bar.visible = vis
	_window_controls.visible = vis
	_dock_left.visible = vis
	_dock_right.visible = vis
	_dock_bottom.visible = vis
	if not vis:
		_set_library_open(false)
	_layout_chrome()

func _process(delta: float) -> void:
	_fps_accum += delta
	if _fps_accum >= 0.35:
		_fps_accum = 0.0
		_fps_label.text = "%d FPS" % int(roundf(Engine.get_frames_per_second()))
		_sync_window_mode_glyph()
	if _clean_view and _reveal_timer > 0.0:
		if _show_panels_btn != null and _show_panels_btn.is_hovered():
			_reveal_timer = REVEAL_SECONDS
		else:
			_reveal_timer -= delta
			if _reveal_timer <= 0.0:
				_show_panels_pill.visible = false
	if _dock_left.is_animating() or _dock_right.is_animating() or _dock_bottom.is_animating():
		_layout_chrome()
	else:
		var want := _bottom_dock_size()
		if absf(want.y - _dock_bottom.target_rect.size.y) > 0.5 or absf(want.x - _dock_bottom.target_rect.size.x) > 0.5:
			_layout_chrome()

func _bottom_dock_size() -> Vector2:
	var content := _dock_bottom.content_min_size()
	var bh := clampf(content.y + GlassDock.STRIP + 4.0, GlassDock.STRIP + 40.0, maxf(size.y * 0.5, 120.0))
	var span := _bottom_span()
	return Vector2(clampf(content.x + 2.0 * BOTTOM_PAD, minf(BOTTOM_MIN_W, span.y - span.x), maxf(span.y - span.x, 120.0)), bh)

func _bottom_span() -> Vector2:
	var w := size.x
	var x0 := lerpf(0.0, RAIL_W + DOCK_GAP, _dock_left.open_amount) if _dock_left.visible else 0.0
	var x1 := (_dock_right.position.x - DOCK_GAP) if _dock_right.visible else w
	return Vector2(x0 + GlassDock.FLARE, x1 - GlassDock.FLARE)

func _layout_chrome() -> void:
	if _dock_left == null or size.x < 10.0:
		return
	var w := size.x
	var h := size.y
	if _screen_frame_mat != null:
		_screen_frame_mat.set_shader_parameter("rect_size", size)
	var side_inset := SCREEN_RADIUS + GlassDock.FLARE
	var side_h := h - 2.0 * side_inset
	_dock_left.place(Rect2(0.0, side_inset, RAIL_W, side_h))
	_dock_right.place(Rect2(w - SIDE_W, side_inset, SIDE_W, side_h))
	var span := _bottom_span()
	var bs := _bottom_dock_size()
	var bx := clampf(roundf((w - bs.x) * 0.5), span.x, maxf(span.y - bs.x, span.x))
	_dock_bottom.place(Rect2(bx, h - bs.y, bs.x, bs.y))
	_layout_overlays()
	_top_bar.layout_notch(w)
	var wc_size := _window_controls.get_combined_minimum_size()
	_window_controls.size = wc_size
	_window_controls.position = Vector2(roundf(w - EDGE - 14.0 - wc_size.x), 12.0)

func _build_bottom_bar() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "BottomBarRow"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_child(_asset_picker)

	row.add_child(_bottom_bar_divider())

	var spin_items: Array[String] = ["Spin: OFF"]
	for sp: Array in SPIN_SPEEDS:
		spin_items.append("Spin: " + str(sp[1]))
	_spin_option = StudioTheme.make_deck_option(spin_items, 0)
	_spin_option.name = "TurntableSpinOption"
	_spin_option.tooltip_text = "Spin the asset live in the viewport"
	_spin_option.custom_minimum_size = Vector2(118, 30)
	_spin_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_spin_option.item_selected.connect(func(idx: int) -> void:
		if _backend == null:
			return
		if idx <= 0:
			_backend.set_turntable_spin({"enabled": false})
		else:
			_backend.set_turntable_spin({"enabled": true, "speed": str(SPIN_SPEEDS[idx - 1][0])})
	)
	row.add_child(_spin_option)

	_projection_option = StudioTheme.make_deck_option(["Perspective", "Orthographic"], 0)
	_projection_option.name = "ProjectionOption"
	_projection_option.tooltip_text = "Camera projection"
	_projection_option.custom_minimum_size = Vector2(118, 30)
	_projection_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_projection_option.item_selected.connect(func(idx: int) -> void:
		if _backend != null:
			_backend.set_camera({"orthographic": idx == 1})
	)
	row.add_child(_projection_option)

	row.add_child(_bottom_bar_divider())

	_snapshot_mode_btn = _build_snapshot_mode_button()
	row.add_child(_snapshot_mode_btn)
	return row

func _build_snapshot_mode_button() -> Button:
	var btn := StudioTheme.make_deck_button("", "Enter Snapshot Mode (crop frame, aspect ratio, transparent BG, save to Snapshots/)", false, true)
	btn.name = "SnapshotModeButton"
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var inner := HBoxContainer.new()
	inner.name = "SnapshotModeRow"
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 7)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(inner)

	var lbl := Label.new()
	lbl.name = "SnapshotModeLabel"
	lbl.text = "Snapshot Mode"
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_color_override("font_color", StudioTheme.TEXT_PRIMARY)
	inner.add_child(lbl)

	var vline := ColorRect.new()
	vline.name = "SnapshotModeLine"
	vline.color = Color(1.0, 1.0, 1.0, 0.32)
	vline.custom_minimum_size = Vector2(1.5, 16.0)
	vline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(vline)

	var icon := GlyphIcon.new()
	icon.name = "SnapshotModeIcon"
	icon.kind = "shot"
	icon.auto_fill = false
	icon.width = 1.5
	icon.custom_minimum_size = Vector2(18, 18)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(icon)

	var min_w := ceilf(inner.get_combined_minimum_size().x) + 20.0
	btn.custom_minimum_size = Vector2(maxf(min_w, 142.0), 30.0)
	btn.pressed.connect(func() -> void: set_snapshot_mode(true))
	return btn

static func _bottom_bar_divider() -> Control:
	var line := ColorRect.new()
	line.color = Color(1.0, 1.0, 1.0, 0.12)
	line.custom_minimum_size = Vector2(1, 22)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line

func _sync_bottom_spin_ui(st: Dictionary) -> void:
	if _spin_option == null:
		return
	var idx := 0
	if bool(st.get("enabled", false)):
		var spd := str(st.get("speed", "normal"))
		for i: int in SPIN_SPEEDS.size():
			if str(SPIN_SPEEDS[i][0]) == spd:
				idx = i + 1
	_spin_option.select(idx)

func _sync_projection_ui(st: Dictionary) -> void:
	if _projection_option != null:
		_projection_option.select(1 if bool(st.get("orthographic", false)) else 0)

func _sync_bottom_controls_enabled() -> void:
	if _spin_option == null:
		return
	var has_3d := _backend != null and _backend.active_asset_id != "" and not _backend.stage.is_2d_mode()
	var busy := _backend != null and _backend.is_turntable_running()
	_spin_option.disabled = not has_3d or busy

func is_transparent_screenshot() -> bool:
	return _snapshot_overlay != null and _snapshot_overlay.is_transparent_enabled()

func is_snapshot_mode() -> bool:
	return _snapshot_mode

func set_snapshot_mode(on: bool) -> void:
	if on == _snapshot_mode:
		return
	if on:
		if _clean_view:
			_clean_view = false
			_fullscreen_viewport = false
			_reveal_timer = 0.0
			_show_panels_pill.visible = false
			_show_panels_layer.visible = false
		else:
			_saved_vis = {"left": _dock_left.is_open, "right": _dock_right.is_open, "bottom": _dock_bottom.is_open}
		_snapshot_mode = true
		_saved_gizmo_vis = _viewport_panel._gizmo.visible
		_viewport_panel._gizmo.visible = false
		if _viewport_panel.get_wipe().visible:
			_viewport_panel._end_compare()
		_set_library_open(false)
		_viewport_panel.close_all_flyouts()
		_top_bar.visible = false
		_window_controls.visible = false
		_dock_left.visible = false
		_dock_right.visible = false
		_dock_bottom.visible = false
		_fps_layer.visible = false
		_screen_frame.visible = false
		_show_panels_layer.visible = false
		if _backend != null and _backend.get_preview_viewport() != null:
			_snapshot_overlay.set_viewport_pixel_size(_backend.get_preview_viewport().size)
		_snapshot_overlay.clear_effects()
		_snapshot_overlay.visible = true
		_snapshot_overlay._relayout()
	else:
		_snapshot_mode = false
		_snapshot_overlay.clear_effects()
		_snapshot_overlay.visible = false
		_top_bar.visible = _chrome_visible
		_window_controls.visible = _chrome_visible
		_dock_left.visible = _chrome_visible
		_dock_right.visible = _chrome_visible
		_dock_bottom.visible = _chrome_visible
		_fps_layer.visible = true
		_screen_frame.visible = true
		_viewport_panel._gizmo.visible = _saved_gizmo_vis
		_dock_left.set_open(bool(_saved_vis.get("left", true)), false)
		_dock_right.set_open(bool(_saved_vis.get("right", true)), false)
		_dock_bottom.set_open(bool(_saved_vis.get("bottom", true)), false)
		_top_bar.sync_panel_toggles(_dock_left.is_open, _dock_right.is_open, _dock_bottom.is_open, false)
	_layout_chrome()

func _on_snapshot_shutter(target_dir: String = "") -> Dictionary:
	if _backend == null or _snapshot_overlay == null:
		return {"ok": false, "error": "Backend unavailable"}
	_snapshot_overlay.set_capturing(true)
	var crop_norm := _snapshot_overlay.get_crop_rect_norm()
	var transparent := _snapshot_overlay.is_transparent_enabled()
	var res := await _backend.capture_snapshot(transparent, crop_norm, target_dir)
	_snapshot_overlay.set_capturing(false)
	_snapshot_overlay.trigger_flash()
	if bool(res.get("ok", false)):
		_snapshot_overlay.show_saved_notice(str(res.get("path", "")).get_file())
	elif DisplayServer.get_name() != "headless":
		_viewport_panel._show_error(str(res.get("error", "Snapshot failed")))
	return res

func _layout_overlays() -> void:
	var left_ready := _chrome_visible and not _clean_view and not _snapshot_mode and _dock_left.is_open and _dock_left.open_amount > 0.98
	_place_rail_flyout(_light_flyout, _viewport_panel.get_light_button(), left_ready)
	_place_rail_flyout(_turntable_flyout, _viewport_panel.get_turntable_button(), left_ready)
	_place_rail_flyout(_lens_flyout, _viewport_panel.get_lens_button(), left_ready)
	if _library_popover.visible:
		if not (_chrome_visible and not _clean_view and not _snapshot_mode and _dock_bottom.is_open and _dock_bottom.open_amount > 0.98):
			_set_library_open(false)
			return
		var bottom := _dock_bottom.target_rect
		var span := _bottom_span()
		var free_w := span.y - span.x
		var pw := clampf(free_w, minf(POPOVER_MIN_W, free_w), POPOVER_MAX.x)
		var ph := minf(POPOVER_MAX.y, bottom.position.y - DOCK_GAP - DOCK_TOP)
		var px := clampf(bottom.get_center().x - pw * 0.5, span.x, maxf(span.y - pw, span.x))
		_library_popover.position = Vector2(px, bottom.position.y - DOCK_GAP - ph).round()
		_library_popover.size = Vector2(pw, ph).round()

func _place_rail_flyout(flyout: Control, btn: Button, left_ready: bool) -> void:
	flyout.visible = left_ready and btn.button_pressed
	if not flyout.visible:
		return
	var fs := flyout.get_combined_minimum_size()
	var floor_y := (_dock_bottom.position.y - DOCK_GAP) if _dock_bottom.visible else size.y - EDGE
	var fy := clampf(btn.global_position.y - 10.0, DOCK_TOP, maxf(floor_y - fs.y, DOCK_TOP))
	flyout.position = Vector2(_dock_left.position.x + _dock_left.size.x + DOCK_GAP, fy).round()
	flyout.size = fs

func _on_turntable_record(format: String, frames: int, spin: bool, keep_motion: bool) -> void:
	if _backend == null:
		return
	_pending_turntable = {"format": format, "frames": frames, "spin": spin, "keep_motion": keep_motion}
	_dialogs.open_turntable(_backend.settings.data_dir.path_join("captures"), _backend.active_asset_id, "png" if format == "sheet" else format)

func _start_turntable(path: String) -> void:
	if _backend == null or _pending_turntable.is_empty():
		return
	_turntable_flyout.set_running(true)
	_backend.capture_turntable(path, _pending_turntable)

func _set_library_open(open: bool) -> void:
	_library_popover.visible = open
	_asset_picker.set_open(open)
	if open:
		_library_panel.refresh_list()
		_layout_overlays()

func is_library_open() -> bool:
	return _library_popover.visible

func _input(ev: InputEvent) -> void:
	if _backend != null and _backend.is_turntable_running() and ev is InputEventKey and (ev as InputEventKey).pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
		_backend.cancel_turntable()
		get_viewport().set_input_as_handled()
		return
	if _viewport_panel.get_wipe().visible and not _library_popover.visible and ev is InputEventKey and (ev as InputEventKey).pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
		_viewport_panel._end_compare()
		get_viewport().set_input_as_handled()
		return
	if _snapshot_mode:
		return
	if _clean_view:
		if ev is InputEventMouseMotion:
			reveal_show_panels()
		elif ev is InputEventKey and (ev as InputEventKey).pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
			set_clean_view(false)
			get_viewport().set_input_as_handled()
			return
	if not _library_popover.visible:
		return
	if ev is InputEventKey and (ev as InputEventKey).pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
		_set_library_open(false)
		get_viewport().set_input_as_handled()
	elif ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
		var at := (ev as InputEventMouseButton).position
		var in_menu := _library_panel._ctx_menu.visible
		if not in_menu and not _library_popover.get_global_rect().has_point(at) and not _asset_picker.chip.get_global_rect().has_point(at):
			_set_library_open(false)

func _unhandled_key_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey):
		return
	var k := ev as InputEventKey
	if not k.pressed or k.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		if k.keycode == KEY_ESCAPE:
			get_viewport().gui_get_focus_owner().release_focus()
		return
	match k.keycode:
		KEY_F:
			if _backend != null:
				_backend.frame_camera(".")
		KEY_R:
			if _backend != null:
				_backend.return_to_reference_view()
		KEY_SPACE:
			if _backend != null:
				var st := _backend.stage.get_simulation_state()
				_backend.set_simulation_paused(not bool(st.get("paused", false)))
		KEY_F5:
			if _backend != null and _backend.active_asset_id != "":
				_backend.reload_asset(_backend.active_asset_id)
		KEY_F11:
			if not _snapshot_mode:
				_toggle_fullscreen_viewport()

func _dock_for(panel_name: String) -> GlassDock:
	match panel_name:
		"left":
			return _dock_left
		"right":
			return _dock_right
	return _dock_bottom

func _apply_saved_panel_visibility() -> void:
	if _backend == null:
		return
	var lv := bool(_backend.settings.get_value("panel_left_visible", true))
	var rv := bool(_backend.settings.get_value("panel_right_visible", true))
	var bv := bool(_backend.settings.get_value("panel_bottom_visible", true))
	_dock_left.set_open(lv, false)
	_dock_right.set_open(rv, false)
	_dock_bottom.set_open(bv, false)
	_top_bar.sync_panel_toggles(lv, rv, bv, false)
	_layout_chrome()

func set_open_panels(open_names: PackedStringArray, animate: bool = false) -> void:
	for pn: String in ["left", "right", "bottom"]:
		_dock_for(pn).set_open(open_names.has(pn), animate)
	_top_bar.sync_panel_toggles(_dock_left.is_open, _dock_right.is_open, _dock_bottom.is_open, false)
	_layout_chrome()

func _on_dock_handle(panel_name: String) -> void:
	_on_toggle_panel(panel_name, not _dock_for(panel_name).is_open)

func _on_toggle_panel(panel_name: String, vis: bool) -> void:
	if _snapshot_mode:
		return
	if _clean_view:
		set_clean_view(false)
	_fullscreen_viewport = false
	_dock_for(panel_name).set_open(vis)
	if _backend != null:
		_backend.settings.set_value("panel_%s_visible" % panel_name, vis)
	_top_bar.sync_panel_toggles(_dock_left.is_open, _dock_right.is_open, _dock_bottom.is_open, false)

func is_clean_view() -> bool:
	return _clean_view

func reveal_show_panels() -> void:
	if not _clean_view:
		return
	_reveal_timer = REVEAL_SECONDS
	_show_panels_pill.visible = true

func set_clean_view(on: bool) -> void:
	if on == _clean_view:
		return
	_clean_view = on
	_fullscreen_viewport = on
	_reveal_timer = 0.0
	if on:
		_saved_vis = {"left": _dock_left.is_open, "right": _dock_right.is_open, "bottom": _dock_bottom.is_open}
		_set_library_open(false)
		_viewport_panel.close_all_flyouts()
		_top_bar.visible = false
		_window_controls.visible = false
		_dock_left.visible = false
		_dock_right.visible = false
		_dock_bottom.visible = false
		_fps_layer.visible = false
		_screen_frame.visible = false
		_show_panels_layer.visible = true
		_show_panels_pill.visible = false
	else:
		_show_panels_pill.visible = false
		_show_panels_layer.visible = false
		_top_bar.visible = _chrome_visible
		_window_controls.visible = _chrome_visible
		_dock_left.visible = _chrome_visible
		_dock_right.visible = _chrome_visible
		_dock_bottom.visible = _chrome_visible
		_fps_layer.visible = true
		_screen_frame.visible = true
		_dock_left.set_open(bool(_saved_vis.get("left", true)), false)
		_dock_right.set_open(bool(_saved_vis.get("right", true)), false)
		_dock_bottom.set_open(bool(_saved_vis.get("bottom", true)), false)
	_top_bar.sync_panel_toggles(_dock_left.is_open, _dock_right.is_open, _dock_bottom.is_open, _clean_view)
	_layout_chrome()

func _toggle_fullscreen_viewport() -> void:
	set_clean_view(not _clean_view)

func _on_asset_selected(asset_id: String) -> void:
	_set_library_open(false)
	if _backend == null:
		return
	_backend.load_asset(asset_id)

func _on_window_minimize() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)

func _on_window_toggle_mode() -> void:
	var cur := DisplayServer.window_get_mode()
	var is_full := cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if is_full:
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		var target_sz := Vector2i(
			clampi(int(roundf(usable.size.x * 0.90)), 960, usable.size.x - 24),
			clampi(int(roundf(usable.size.y * 0.88)), 640, usable.size.y - 40)
		)
		DisplayServer.window_set_size(target_sz)
		var deco := DisplayServer.window_get_size_with_decorations()
		var pos := usable.position + (usable.size - deco) / 2
		DisplayServer.window_set_position(Vector2i(maxi(pos.x, usable.position.x), maxi(pos.y, usable.position.y + 24)))
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_sync_window_mode_glyph()

func _sync_window_mode_glyph() -> void:
	var cur := DisplayServer.window_get_mode()
	var is_full := cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if int(is_full) == _last_window_full:
		return
	_last_window_full = int(is_full)
	_top_bar.sync_window_mode(is_full)
	_window_grips.sync_to_window_mode(is_full)
	_viewport_panel.window_drag_band = 0.0 if is_full else WindowGrips.DRAG_BAND_H

func _on_window_close() -> void:
	if _backend != null:
		_backend.shutdown()
	get_tree().quit(0)

func _on_files_dropped(files: PackedStringArray) -> void:
	if _backend == null or files.is_empty():
		return
	_pending_imports.append_array(files)
	if _importing:
		return
	_importing = true
	_loading.begin(files[0].get_file())
	var errors := PackedStringArray()
	while not _pending_imports.is_empty():
		var batch := _pending_imports
		_pending_imports = PackedStringArray()
		var last_id := ""
		for path: String in batch:
			var filename := path.get_file()
			_loading.begin(filename)
			var res := await _backend.import_asset_async(path)
			_loading.end()
			if bool(res.get("ok", false)):
				last_id = str(res["asset_id"])
			else:
				errors.append("Could not import %s: %s" % [filename, res.get("error", "Import failed")])
		if last_id != "":
			await _backend.load_asset(last_id)
	_loading.end()
	_importing = false
	if not errors.is_empty():
		_viewport_panel._show_error("\n".join(errors))

func _import_and_open(path: String) -> void:
	_on_files_dropped(PackedStringArray([path]))

func _on_import_file_requested() -> void:
	_dialogs.open_import_file()

func _on_import_folder_requested() -> void:
	_dialogs.open_import_folder()

func _on_export_asset_requested(asset_id: String) -> void:
	if _backend == null:
		return
	var entry := _backend.get_asset_entry(asset_id)
	if not entry.is_empty():
		_dialogs.open_export(asset_id, entry, _backend.settings.data_dir.path_join("exports"))

func _on_screenshot_requested() -> void:
	if _backend == null:
		return
	_dialogs.open_screenshot(_backend.settings.data_dir.path_join("captures"), _backend.active_asset_id)

func _on_screenshot_path_chosen(dest: String) -> void:
	if _backend == null:
		return
	await _backend.capture_screenshot(dest, is_transparent_screenshot())

func _on_load_showroom_requested() -> void:
	_dialogs.open_load_showroom()

func _on_edit_tags_requested(asset_id: String) -> void:
	if _backend == null:
		return
	var entry := _backend.get_asset_entry(asset_id)
	if not entry.is_empty():
		_dialogs.open_edit_tags(asset_id, entry.get("user_tags", []))
