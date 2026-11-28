class_name ViewportPanel
extends PanelContainer

signal light_flyout_toggled(open: bool)
signal window_mode_toggle_requested()

var window_drag_band: float = 0.0

const RAIL_BUTTON := Vector2(38, 34)

var _backend: StudioBackend
var _gizmo := preload("res://_studio/frontend/widgets/transform_gizmo.gd").new()
var _vp_container: SubViewportContainer
var _rail: VBoxContainer
var _grid_btn: Button
var _ground_btn: Button
var _bbox_btn: Button
var _wire_btn: Button
var _coll_btn: Button
var _scene_ui_btn: Button
var _light_btn: Button
var _turntable_btn: Button
var _lens_btn: Button
var _compare_btn: Button
var _wipe: WipeOverlay
var _light_flyout: PanelContainer
var _fov_slider: HSlider
var _exp_slider: HSlider
var _sun_slider: HSlider
var _amb_slider: HSlider
var _shadows_btn: Button
var _single_light_btn: Button
var _bloom_btn: Button
var _bg_picker: ColorPickerButton

var _error_banner: PanelContainer
var _error_label: Label

var _dragging_mode: String = ""
var _scene_ui_active: bool = false

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", StudioTheme.make_clear_box(0, 0))
	_build_ui()

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	_build_rail()
	_light_flyout = StudioTheme.make_glass_panel(14, 10, 12)
	_light_flyout.name = "LightFlyout"
	_light_flyout.visible = false
	_light_flyout.mouse_filter = Control.MOUSE_FILTER_STOP
	_build_light_flyout()

	var stage_well := PanelContainer.new()
	stage_well.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_well.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_well.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_BASE, StudioTheme.BG_BASE, 0, 0, 0, 0))
	root.add_child(stage_well)

	var stage_stack := Control.new()
	stage_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_stack.clip_contents = true
	stage_well.add_child(stage_stack)

	_vp_container = SubViewportContainer.new()
	_vp_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp_container.stretch = true
	_vp_container.focus_mode = Control.FOCUS_NONE
	_vp_container.gui_input.connect(_on_viewport_gui_input)
	stage_stack.add_child(_vp_container)
	stage_stack.add_child(_gizmo)
	_gizmo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gizmo.hide()
	_wipe = WipeOverlay.new()
	stage_stack.add_child(_wipe)
	_wipe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wipe.repin_requested.connect(_start_compare)
	_wipe.close_requested.connect(_end_compare)

	_error_banner = PanelContainer.new()
	_error_banner.visible = false
	_error_banner.anchor_left = 0.0
	_error_banner.anchor_right = 1.0
	_error_banner.anchor_top = 0.0
	_error_banner.offset_left = 10
	_error_banner.offset_right = -10
	_error_banner.offset_top = 52
	_error_banner.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.DANGER.darkened(0.75), StudioTheme.DANGER, 1, 5, 6, 10))
	var eb_hb := HBoxContainer.new()
	eb_hb.add_theme_constant_override("separation", 8)
	_error_banner.add_child(eb_hb)
	_error_label = Label.new()
	_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	eb_hb.add_child(_error_label)
	var dismiss := StudioTheme.make_deck_button("Dismiss")
	dismiss.pressed.connect(func() -> void: _error_banner.visible = false)
	eb_hb.add_child(dismiss)
	stage_stack.add_child(_error_banner)

func _rail_button(glyph: String, tip: String, node_name: String, toggle: bool = false, pressed: bool = false) -> Button:
	var btn := GlyphIcon.make_icon_button(glyph, tip, toggle, pressed)
	btn.name = node_name
	btn.custom_minimum_size = RAIL_BUTTON
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	(btn.get_child(0) as GlyphIcon).width = 1.6
	_rail.add_child(btn)
	return btn

func _rail_divider() -> void:
	var line := ColorRect.new()
	line.color = Color(1.0, 1.0, 1.0, 0.10)
	line.custom_minimum_size = Vector2(22, 1)
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_top", 5)
	pad.add_theme_constant_override("margin_bottom", 5)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(line)
	_rail.add_child(pad)

func _env_toggle(glyph: String, tip: String, node_name: String, key: String, pressed: bool) -> Button:
	var btn := _rail_button(glyph, tip, node_name, true, pressed)
	btn.toggled.connect(func(v: bool) -> void:
		if _backend != null:
			_backend.set_environment({key: v})
	)
	return btn

func _build_rail() -> void:
	_rail = VBoxContainer.new()
	_rail.name = "ToolRail"
	_rail.add_theme_constant_override("separation", 2)

	var tools := ButtonGroup.new()
	tools.allow_unpress = true
	for mode: String in ["Move", "Rotate"]:
		var toggle := _rail_button(mode.to_lower(), "%s the asset (gizmo)" % mode, mode + "Tool", true)
		toggle.button_group = tools
		toggle.toggled.connect(func(on: bool) -> void:
			if on or _gizmo.mode == mode:
				_gizmo.set_tool(mode if on else "")
		)

	_rail_divider()
	_grid_btn = _env_toggle("grid", "Grid", "GridToggleButton", "show_grid", true)
	_ground_btn = _env_toggle("floor", "Ground plane", "GroundToggleButton", "show_ground", true)
	_bbox_btn = _env_toggle("bbox", "Bounding box", "BoundsToggleButton", "show_bbox", false)
	_wire_btn = _env_toggle("wire", "Wireframe", "WireToggleButton", "show_wireframe", false)
	_coll_btn = _env_toggle("collision", "Collision shapes", "CollisionToggleButton", "show_collision", false)
	_scene_ui_btn = _env_toggle("scene_ui", "The scene's own UI panels", "SceneUIToggleButton", "show_scene_ui", true)

	_rail_divider()
	_light_btn = _rail_button("light", "Light, exposure and field of view", "LightFlyoutButton", true)
	_light_btn.toggled.connect(func(on: bool) -> void:
		_light_flyout.visible = on
		_close_other_flyouts(_light_btn, on)
	)
	_lens_btn = _rail_button("lens", "Style lenses: ink outline, palette, 15-bit, dither, CRT", "LensFlyoutButton", true)
	_lens_btn.toggled.connect(func(on: bool) -> void: _close_other_flyouts(_lens_btn, on))
	_turntable_btn = _rail_button("turntable", "Turntable: record a spin or animated loop as GIF, MP4, or sprite sheet", "TurntableFlyoutButton", true)
	_turntable_btn.toggled.connect(func(on: bool) -> void: _close_other_flyouts(_turntable_btn, on))
	_compare_btn = _rail_button("compare", "A/B wipe: pin this view, then change things and drag the line to compare", "CompareButton", true)
	_compare_btn.toggled.connect(func(on: bool) -> void:
		if on:
			_start_compare()
		else:
			_end_compare()
	)

func _flyout_slider_row(box: VBoxContainer, label: String, slider: HSlider) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := _small_lbl(label)
	lbl.custom_minimum_size = Vector2(30, 0)
	row.add_child(lbl)
	slider.custom_minimum_size = Vector2(128, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	box.add_child(row)

func _build_light_flyout() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_light_flyout.add_child(box)
	box.add_child(StudioTheme.make_section_label("Light"))

	_fov_slider = StudioTheme.make_deck_slider(20.0, 95.0, 1.0, 45.0)
	_fov_slider.value_changed.connect(func(v: float) -> void:
		if _backend != null:
			_backend.set_camera({"fov": v})
	)
	_flyout_slider_row(box, "FOV", _fov_slider)

	_exp_slider = StudioTheme.make_deck_slider(0.2, 2.5, 0.05, 1.0)
	_exp_slider.value_changed.connect(func(v: float) -> void:
		if _backend != null:
			_backend.set_environment({"exposure": v})
	)
	_flyout_slider_row(box, "Exp", _exp_slider)

	_sun_slider = StudioTheme.make_deck_slider(0.0, 4.0, 0.05, 1.35)
	_sun_slider.value_changed.connect(func(v: float) -> void:
		if _backend != null:
			_backend.set_environment({"sun_energy": v})
	)
	_flyout_slider_row(box, "Sun", _sun_slider)

	_amb_slider = StudioTheme.make_deck_slider(0.0, 2.5, 0.05, 0.58)
	_amb_slider.value_changed.connect(func(v: float) -> void:
		if _backend != null:
			_backend.set_environment({"ambient_energy": v})
	)
	_flyout_slider_row(box, "Amb", _amb_slider)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	box.add_child(hb)
	var hb2 := HBoxContainer.new()
	hb2.add_theme_constant_override("separation", 6)
	box.add_child(hb2)

	_shadows_btn = StudioTheme.make_deck_toggle("Shad", true, "Toggle directional shadows")
	_shadows_btn.toggled.connect(func(v: bool) -> void:
		if _backend != null:
			_backend.set_environment({"shadows": v})
	)
	hb.add_child(_shadows_btn)

	_single_light_btn = StudioTheme.make_deck_toggle("1-Lit", false, "Single key light only (turns off Studio fill and rim lights)")
	_single_light_btn.name = "SingleKeyLightButton"
	_single_light_btn.toggled.connect(func(v: bool) -> void:
		if _backend != null:
			_backend.set_environment({"single_key_light": v})
	)
	hb.add_child(_single_light_btn)

	_bloom_btn = StudioTheme.make_deck_toggle("Bloom", true, "Toggle Studio environment bloom/glow")
	_bloom_btn.name = "StudioBloomButton"
	_bloom_btn.toggled.connect(func(v: bool) -> void:
		if _backend != null:
			_backend.set_environment({"bloom": v})
	)
	hb.add_child(_bloom_btn)

	_bg_picker = ColorPickerButton.new()
	_bg_picker.focus_mode = Control.FOCUS_NONE
	_bg_picker.custom_minimum_size = Vector2(28, 22)
	_bg_picker.tooltip_text = "Background color"
	_bg_picker.color = Color(0.095, 0.105, 0.13, 1.0)
	_bg_picker.color_changed.connect(func(c: Color) -> void:
		if _backend != null:
			_backend.set_environment({"bg_color": StudioContracts.variant_to_json(c)})
	)
	hb2.add_child(_bg_picker)

	var save_preset := StudioTheme.make_deck_button("Save Preset", "Save camera + environment preset for this asset")
	save_preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_preset.pressed.connect(func() -> void:
		if _backend != null:
			_backend.save_current_preview_preset()
	)
	hb2.add_child(save_preset)

func get_tool_rail() -> VBoxContainer:
	return _rail

func get_light_flyout() -> PanelContainer:
	return _light_flyout

func get_light_button() -> Button:
	return _light_btn

func get_turntable_button() -> Button:
	return _turntable_btn

func get_lens_button() -> Button:
	return _lens_btn

func close_all_flyouts() -> void:
	for b: Button in [_light_btn, _lens_btn, _turntable_btn]:
		if b != null and b.button_pressed:
			b.button_pressed = false

func _close_other_flyouts(opened: Button, on: bool) -> void:
	if on:
		for b: Button in [_light_btn, _lens_btn, _turntable_btn]:
			if b != opened and b != null and b.button_pressed:
				b.button_pressed = false
	light_flyout_toggled.emit(on)

func get_compare_button() -> Button:
	return _compare_btn

func get_wipe() -> WipeOverlay:
	return _wipe

func _start_compare() -> void:
	if _backend == null:
		_compare_btn.set_pressed_no_signal(false)
		return
	var img: Image = await _backend.compare_pin()
	if img == null or img.is_empty():
		_compare_btn.set_pressed_no_signal(false)
		_compare_btn.queue_redraw()
		return
	_wipe.show_pinned(ImageTexture.create_from_image(img))
	_compare_btn.set_pressed_no_signal(true)
	_compare_btn.queue_redraw()

func _end_compare() -> void:
	if _backend != null:
		_backend.compare_clear()
	_wipe.hide_wipe()
	_compare_btn.set_pressed_no_signal(false)
	_compare_btn.queue_redraw()

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_gizmo.backend = backend
	var sub_vp := _backend.get_preview_viewport()
	if sub_vp != null:
		if sub_vp.get_parent() != null:
			sub_vp.get_parent().remove_child(sub_vp)
		_vp_container.add_child(sub_vp)

	_backend.asset_loaded.connect(_on_asset_loaded)
	_backend.asset_unloaded.connect(_on_asset_unloaded)
	_backend.asset_load_failed.connect(_on_load_failed)
	_backend.worker_crashed.connect(func(aid: String, reason: String) -> void: _show_error("Process isolation alert (%s): %s" % [aid, reason]))
	_backend.camera_changed.connect(_sync_camera_ui)
	_backend.environment_changed.connect(_sync_env_ui)
	_sync_env_ui(_backend.stage.get_environment_state())
	_sync_camera_ui(_backend.stage.get_camera_state())

func _on_asset_loaded(_asset_id: String, _info: Dictionary) -> void:
	_error_banner.visible = false

func _on_asset_unloaded() -> void:
	_gizmo.end_drag()
	_error_banner.visible = false

func _on_load_failed(asset_id: String, err: String) -> void:
	_show_error("Failed to load '%s': %s" % [asset_id, err])

func _show_error(msg: String) -> void:
	_error_label.text = msg
	_error_banner.visible = true

func _sync_camera_ui(st: Dictionary) -> void:
	_fov_slider.set_value_no_signal(float(st.get("fov", 45.0)))

func _sync_env_ui(st: Dictionary) -> void:
	_grid_btn.set_pressed_no_signal(bool(st.get("show_grid", true)))
	_ground_btn.set_pressed_no_signal(bool(st.get("show_ground", true)))
	_bbox_btn.set_pressed_no_signal(bool(st.get("show_bbox", false)))
	_wire_btn.set_pressed_no_signal(bool(st.get("show_wireframe", false)))
	_coll_btn.set_pressed_no_signal(bool(st.get("show_collision", false)))
	_scene_ui_btn.set_pressed_no_signal(bool(st.get("show_scene_ui", true)))
	for b: Button in [_grid_btn, _ground_btn, _bbox_btn, _wire_btn, _coll_btn, _scene_ui_btn]:
		b.queue_redraw()
	_exp_slider.set_value_no_signal(float(st.get("exposure", 1.0)))
	_sun_slider.set_value_no_signal(float(st.get("sun_energy", 1.35)))
	_amb_slider.set_value_no_signal(float(st.get("ambient_energy", 0.58)))
	_shadows_btn.set_pressed_no_signal(bool(st.get("shadows", true)))
	if _single_light_btn != null:
		_single_light_btn.set_pressed_no_signal(bool(st.get("single_key_light", false)))
	if _bloom_btn != null:
		_bloom_btn.set_pressed_no_signal(bool(st.get("bloom", true)))
	if st.has("bg_color"):
		_bg_picker.color = StudioContracts.json_to_variant(st["bg_color"], TYPE_COLOR)

func _is_over_scene_ui(local_pos: Vector2) -> bool:
	if _backend == null or _backend.stage == null:
		return false
	var sub_vp := _backend.get_preview_viewport()
	if sub_vp == null:
		return false
	var hov := sub_vp.gui_get_hovered_control()
	if hov != null and is_instance_valid(hov) and hov.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		return true
	var inst := _backend.stage.get_active_instance()
	if inst == null or not is_instance_valid(inst) or _backend.stage.is_2d_mode():
		return false
	var vp_pos := local_pos
	if _vp_container != null and _vp_container.size.x > 1.0 and _vp_container.size.y > 1.0:
		var scale_xy := Vector2(sub_vp.size) / _vp_container.size
		vp_pos = local_pos * scale_xy
	return _subtree_has_control_at(inst, vp_pos)

func _subtree_has_control_at(root_node: Node, vp_pos: Vector2) -> bool:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is CanvasLayer and not (n as CanvasLayer).visible:
			continue
		if n is Control:
			var ctrl := n as Control
			if not ctrl.visible:
				continue
			if ctrl.mouse_filter != Control.MOUSE_FILTER_IGNORE and ctrl.get_global_rect().has_point(vp_pos):
				return true
		for ch: Node in n.get_children(true):
			stack.append(ch)
	return false

func _on_viewport_gui_input(ev: InputEvent) -> void:
	if _backend == null or _backend.is_turntable_running():
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			var foc := get_viewport().gui_get_focus_owner()
			if foc != null:
				foc.release_focus()
		if not mb.pressed and _scene_ui_active:
			_scene_ui_active = false
			_dragging_mode = ""
			return
		if mb.pressed and _is_over_scene_ui(mb.position):
			if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
				_scene_ui_active = true
				_dragging_mode = ""
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and mb.position.y < window_drag_band:
			_dragging_mode = ""
			if mb.double_click:
				window_mode_toggle_requested.emit()
			else:
				DisplayServer.window_start_drag(get_window().get_window_id())
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_backend.stage.zoom_step(1.12)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_backend.stage.zoom_step(0.89)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and mb.double_click:
				_backend.frame_camera()
				_dragging_mode = ""
			elif mb.pressed:
				_dragging_mode = "pan" if mb.shift_pressed else "orbit"
			else:
				_dragging_mode = ""
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_mode = "pan" if mb.pressed else ""
	elif ev is InputEventMouseMotion:
		if _scene_ui_active:
			return
		if _dragging_mode != "":
			var mm := ev as InputEventMouseMotion
			if _dragging_mode == "orbit":
				_backend.stage.orbit_delta(mm.relative.x, mm.relative.y)
			elif _dragging_mode == "pan":
				_backend.stage.pan_delta(mm.relative.x, mm.relative.y)
			accept_event()

static func _small_lbl(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	return l
