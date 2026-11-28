class_name SnapshotOverlay
extends Control

signal shutter_requested()
signal back_requested()
signal ratio_changed(ratio_id: String)

const PRESETS := [
	{"id": "16:9", "label": "16:9", "w": 16.0, "h": 9.0},
	{"id": "16:10", "label": "16:10", "w": 16.0, "h": 10.0},
	{"id": "4:3", "label": "4:3", "w": 4.0, "h": 3.0},
	{"id": "3:2", "label": "3:2", "w": 3.0, "h": 2.0},
	{"id": "5:4", "label": "5:4", "w": 5.0, "h": 4.0},
	{"id": "1:1", "label": "1:1", "w": 1.0, "h": 1.0},
	{"id": "4:5", "label": "4:5", "w": 4.0, "h": 5.0},
	{"id": "9:16", "label": "9:16", "w": 9.0, "h": 16.0},
]

const PAD_TOP := 64.0
const PAD_BOTTOM := 104.0
const PAD_X := 28.0
const FLASH_DURATION := 0.28
const TOAST_HOLD := 1.8
const TOAST_FADE := 0.45

var _selected_idx: int = 0
var _crop_rect: Rect2 = Rect2()
var _viewport_px: Vector2i = Vector2i(1280, 800)

var _viewfinder: _ViewfinderCanvas
var _ratio_bar: PanelContainer
var _ratio_buttons: Array[Button] = []
var _res_label: Label
var _control_bar: PanelContainer
var _back_btn: Button
var _shutter_btn: _ShutterButton
var _transparent_btn: Button
var _saved_pill: PanelContainer
var _saved_label: Label
var _flash_rect: ColorRect

var _flash_t: float = 0.0
var _toast_t: float = 0.0
var _pulse_t: float = 0.0
var _lock_kick: float = 0.0
var _capturing: bool = false

class _ViewfinderCanvas extends Control:
	var owner_overlay: SnapshotOverlay

	func _draw() -> void:
		if owner_overlay == null:
			return
		var full := size
		var r := owner_overlay.get_crop_rect()
		if full.x < 4.0 or full.y < 4.0 or r.size.x < 4.0 or r.size.y < 4.0:
			return

		var dim := Color(0.0, 0.0, 0.0, 0.62)
		if r.position.y > 0.0:
			draw_rect(Rect2(0.0, 0.0, full.x, r.position.y), dim)
		if r.end.y < full.y:
			draw_rect(Rect2(0.0, r.end.y, full.x, full.y - r.end.y), dim)
		if r.position.x > 0.0:
			draw_rect(Rect2(0.0, r.position.y, r.position.x, r.size.y), dim)
		if r.end.x < full.x:
			draw_rect(Rect2(r.end.x, r.position.y, full.x - r.end.x, r.size.y), dim)

		var grid_col := Color(1.0, 1.0, 1.0, 0.12)
		for k: int in [1, 2]:
			var gx := r.position.x + r.size.x * float(k) / 3.0
			var gy := r.position.y + r.size.y * float(k) / 3.0
			draw_line(Vector2(gx, r.position.y), Vector2(gx, r.end.y), grid_col, 1.0, true)
			draw_line(Vector2(r.position.x, gy), Vector2(r.end.x, gy), grid_col, 1.0, true)

		draw_rect(r, Color(1.0, 1.0, 1.0, 0.72), false, 1.5, true)

		var arm := minf(20.0, minf(r.size.x, r.size.y) * 0.14)
		var corner_col := Color(1.0, 1.0, 1.0, 0.96)
		var corners := [
			[r.position, Vector2(1.0, 0.0), Vector2(0.0, 1.0)],
			[Vector2(r.end.x, r.position.y), Vector2(-1.0, 0.0), Vector2(0.0, 1.0)],
			[Vector2(r.position.x, r.end.y), Vector2(1.0, 0.0), Vector2(0.0, -1.0)],
			[r.end, Vector2(-1.0, 0.0), Vector2(0.0, -1.0)],
		]
		for c_info: Array in corners:
			var pt: Vector2 = c_info[0]
			var dx: Vector2 = c_info[1]
			var dy: Vector2 = c_info[2]
			draw_polyline(PackedVector2Array([pt + dx * arm, pt, pt + dy * arm]), corner_col, 2.8, true)

		var center := r.get_center()
		var kick := owner_overlay._lock_kick
		var breath := sin(owner_overlay._pulse_t * 2.2) * 1.2
		var outer_r := 28.0 + breath - kick * 6.0
		var ring_alpha := clampf(0.46 + kick * 0.45, 0.0, 1.0)
		var ring_col := Color(1.0, 1.0, 1.0, ring_alpha)
		draw_arc(center, outer_r, 0.0, TAU, 56, ring_col, 1.6, true)
		draw_arc(center, outer_r + 6.0, deg_to_rad(-28.0), deg_to_rad(28.0), 16, Color(1.0, 1.0, 1.0, ring_alpha * 0.55), 1.4, true)
		draw_arc(center, outer_r + 6.0, deg_to_rad(152.0), deg_to_rad(208.0), 16, Color(1.0, 1.0, 1.0, ring_alpha * 0.55), 1.4, true)
		for dir_v: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(center + dir_v * (outer_r - 5.0), center + dir_v * (outer_r + 3.0), ring_col, 1.5, true)
		draw_arc(center, 6.5 - kick * 1.5, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, ring_alpha * 0.78), 1.2, true)
		draw_circle(center, 1.6, Color(1.0, 1.0, 1.0, ring_alpha))

class _ShutterButton extends Button:
	func _ready() -> void:
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(56, 56)
		var empty := StyleBoxEmpty.new()
		add_theme_stylebox_override("normal", empty)
		add_theme_stylebox_override("hover", empty)
		add_theme_stylebox_override("pressed", empty)
		add_theme_stylebox_override("disabled", empty)
		add_theme_stylebox_override("focus", empty)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var o := size * 0.5
		var ring_r := minf(size.x, size.y) * 0.5 - 3.0
		var ring_col := Color(1.0, 1.0, 1.0, 0.45 if disabled else (1.0 if is_hovered() else 0.88))
		draw_arc(o, ring_r, 0.0, TAU, 48, ring_col, 2.5, true)
		var inner_r := ring_r - (7.5 if button_pressed else (4.6 if is_hovered() else 5.4))
		var fill_col := Color(1.0, 1.0, 1.0, 0.40 if disabled else (1.0 if is_hovered() else 0.94))
		draw_circle(o, maxf(inner_r, 4.0), fill_col)

func _ready() -> void:
	name = "SnapshotOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build_ui()
	resized.connect(_relayout)
	call_deferred("_relayout")

func _build_ui() -> void:
	_viewfinder = _ViewfinderCanvas.new()
	_viewfinder.name = "SnapshotViewfinder"
	_viewfinder.owner_overlay = self
	_viewfinder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewfinder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_viewfinder)

	_ratio_bar = StudioTheme.make_glass_panel(14, 5, 10, 0.10, 0.55)
	_ratio_bar.name = "SnapshotRatioBar"
	_ratio_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var ratio_row := HBoxContainer.new()
	ratio_row.add_theme_constant_override("separation", 4)
	_ratio_bar.add_child(ratio_row)

	for i: int in PRESETS.size():
		var p: Dictionary = PRESETS[i]
		var lbl := str(p["label"])
		var btn := StudioTheme.make_deck_toggle(lbl, i == _selected_idx, "Frame aspect ratio %s" % lbl, true)
		btn.name = "SnapshotRatio_" + lbl.replace(":", "_")
		btn.custom_minimum_size = Vector2(46, 26)
		var idx := i
		btn.pressed.connect(func() -> void: select_ratio_index(idx))
		ratio_row.add_child(btn)
		_ratio_buttons.append(btn)

	var r_div := ColorRect.new()
	r_div.color = Color(1.0, 1.0, 1.0, 0.16)
	r_div.custom_minimum_size = Vector2(1, 18)
	r_div.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratio_row.add_child(r_div)

	_res_label = Label.new()
	_res_label.name = "SnapshotResolutionLabel"
	_res_label.text = "-- x --"
	_res_label.custom_minimum_size = Vector2(84, 0)
	_res_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	StudioTheme.apply_mono_font(_res_label, 11)
	_res_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.74))
	ratio_row.add_child(_res_label)
	add_child(_ratio_bar)

	_saved_pill = StudioTheme.make_glass_panel(12, 4, 12, 0.10, 0.35)
	_saved_pill.name = "SnapshotSavedPill"
	_saved_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_saved_pill.visible = false
	_saved_label = Label.new()
	_saved_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	StudioTheme.apply_mono_font(_saved_label, 11)
	_saved_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.90))
	_saved_pill.add_child(_saved_label)
	add_child(_saved_pill)

	_control_bar = StudioTheme.make_glass_panel(28, 8, 16, 0.10, 0.55)
	_control_bar.name = "SnapshotControlBar"
	_control_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 18)
	ctrl_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_control_bar.add_child(ctrl_row)

	_back_btn = StudioTheme.make_deck_button("Back", "Leave Snapshot Mode")
	_back_btn.name = "SnapshotBackButton"
	_back_btn.custom_minimum_size = Vector2(174, 34)
	_back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_back_btn.pressed.connect(func() -> void: back_requested.emit())
	ctrl_row.add_child(_back_btn)

	_shutter_btn = _ShutterButton.new()
	_shutter_btn.name = "SnapshotShutterButton"
	_shutter_btn.tooltip_text = "Take snapshot (saves PNG to Snapshots/)"
	_shutter_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_shutter_btn.pressed.connect(func() -> void:
		if not _capturing:
			shutter_requested.emit()
	)
	ctrl_row.add_child(_shutter_btn)

	_transparent_btn = StudioTheme.make_deck_toggle(
		"Transparent Background",
		false,
		"Save snapshot PNG with transparent background (hides floor, grid, and room)",
		false
	)
	_transparent_btn.name = "TransparentBgToggle"
	_transparent_btn.custom_minimum_size = Vector2(174, 34)
	_transparent_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ctrl_row.add_child(_transparent_btn)
	add_child(_control_bar)

	_flash_rect = ColorRect.new()
	_flash_rect.name = "SnapshotFlash"
	_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(1.0, 1.0, 1.0, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.visible = false
	add_child(_flash_rect)

func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_t += delta
	if _lock_kick > 0.0:
		_lock_kick = maxf(_lock_kick - delta * 4.5, 0.0)
	_viewfinder.queue_redraw()
	if _flash_t > 0.0:
		_flash_t = maxf(_flash_t - delta / FLASH_DURATION, 0.0)
		var alpha := 0.90 * _flash_t * _flash_t
		_flash_rect.color = Color(1.0, 1.0, 1.0, alpha)
		_flash_rect.visible = alpha > 0.004
	if _toast_t > 0.0:
		_toast_t = maxf(_toast_t - delta, 0.0)
		var ta := clampf(_toast_t / TOAST_FADE, 0.0, 1.0)
		_saved_pill.modulate = Color(1.0, 1.0, 1.0, ta)
		if _toast_t <= 0.0:
			_saved_pill.visible = false

func set_viewport_pixel_size(vp_size: Vector2i) -> void:
	if vp_size.x > 0 and vp_size.y > 0:
		_viewport_px = vp_size
		_update_resolution_label()

func select_ratio_index(idx: int) -> void:
	if idx < 0 or idx >= PRESETS.size():
		return
	_selected_idx = idx
	for i: int in _ratio_buttons.size():
		_ratio_buttons[i].set_pressed_no_signal(i == _selected_idx)
	_relayout()
	ratio_changed.emit(get_selected_ratio_id())

func select_ratio_id(ratio_id: String) -> bool:
	for i: int in PRESETS.size():
		if str(PRESETS[i]["id"]) == ratio_id:
			select_ratio_index(i)
			return true
	return false

func get_selected_ratio_id() -> String:
	return str(PRESETS[_selected_idx]["id"])

func get_selected_aspect() -> float:
	var p: Dictionary = PRESETS[_selected_idx]
	return float(p["w"]) / maxf(float(p["h"]), 0.001)

func get_crop_rect() -> Rect2:
	return _crop_rect

func get_crop_rect_norm() -> Rect2:
	if size.x <= 1.0 or size.y <= 1.0 or _crop_rect.size.x <= 1.0 or _crop_rect.size.y <= 1.0:
		return Rect2()
	return Rect2(
		_crop_rect.position.x / size.x,
		_crop_rect.position.y / size.y,
		_crop_rect.size.x / size.x,
		_crop_rect.size.y / size.y
	)

func get_output_pixel_size() -> Vector2i:
	var norm := get_crop_rect_norm()
	if norm.size.x <= 0.0 or norm.size.y <= 0.0:
		return _viewport_px
	return Vector2i(
		maxi(int(roundf(norm.size.x * float(_viewport_px.x))), 1),
		maxi(int(roundf(norm.size.y * float(_viewport_px.y))), 1)
	)

func is_transparent_enabled() -> bool:
	return _transparent_btn != null and _transparent_btn.button_pressed

func set_transparent_enabled(on: bool) -> void:
	if _transparent_btn != null:
		_transparent_btn.button_pressed = on

func set_capturing(busy: bool) -> void:
	_capturing = busy
	if _shutter_btn != null:
		_shutter_btn.disabled = busy
		_shutter_btn.queue_redraw()

func trigger_flash() -> void:
	_flash_t = 1.0
	_lock_kick = 1.0
	_flash_rect.color = Color(1.0, 1.0, 1.0, 0.90)
	_flash_rect.visible = true
	_viewfinder.queue_redraw()

func get_flash_alpha() -> float:
	return _flash_rect.color.a if _flash_rect != null and _flash_rect.visible else 0.0

func show_saved_notice(filename: String) -> void:
	_saved_label.text = "Saved  Snapshots/%s" % filename
	_saved_pill.visible = true
	_saved_pill.modulate = Color.WHITE
	_toast_t = TOAST_HOLD + TOAST_FADE
	_layout_saved_pill()

func clear_effects() -> void:
	_flash_t = 0.0
	_toast_t = 0.0
	_lock_kick = 0.0
	if _flash_rect != null:
		_flash_rect.color = Color(1.0, 1.0, 1.0, 0.0)
		_flash_rect.visible = false
	if _saved_pill != null:
		_saved_pill.visible = false

func _relayout() -> void:
	if size.x < 10.0 or size.y < 10.0:
		return
	var avail_w := maxf(size.x - 2.0 * PAD_X, 64.0)
	var avail_h := maxf(size.y - PAD_TOP - PAD_BOTTOM, 64.0)
	var aspect := get_selected_aspect()
	var cw := avail_w
	var ch := cw / aspect
	if ch > avail_h:
		ch = avail_h
		cw = ch * aspect
	cw = roundf(cw)
	ch = roundf(ch)
	var cx := roundf((size.x - cw) * 0.5)
	var cy := roundf(PAD_TOP + (avail_h - ch) * 0.5)
	_crop_rect = Rect2(cx, cy, cw, ch)

	if _ratio_bar != null:
		var rs := _ratio_bar.get_combined_minimum_size()
		_ratio_bar.size = rs
		_ratio_bar.position = Vector2(roundf((size.x - rs.x) * 0.5), 14.0)

	if _control_bar != null:
		var cs := _control_bar.get_combined_minimum_size()
		_control_bar.size = cs
		_control_bar.position = Vector2(roundf((size.x - cs.x) * 0.5), roundf(size.y - cs.y - 16.0))

	_layout_saved_pill()
	_update_resolution_label()
	if _viewfinder != null:
		_viewfinder.queue_redraw()

func _layout_saved_pill() -> void:
	if _saved_pill == null or _control_bar == null:
		return
	var ps := _saved_pill.get_combined_minimum_size()
	_saved_pill.size = ps
	_saved_pill.position = Vector2(roundf((size.x - ps.x) * 0.5), roundf(_control_bar.position.y - ps.y - 10.0))

func _update_resolution_label() -> void:
	if _res_label == null:
		return
	var out_sz := get_output_pixel_size()
	_res_label.text = "%d x %d" % [out_sz.x, out_sz.y]
