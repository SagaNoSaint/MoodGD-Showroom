class_name TurntableFlyout
extends PanelContainer

signal record_requested(format: String, frames: int, spin: bool, keep_motion: bool)
signal show_file_requested(path: String)

const VIDEO_LENGTHS := [["2 s", 48], ["3 s", 72], ["5 s", 120]]
const SHEET_DIRECTIONS := [["8 dir", 8], ["16 dir", 16], ["32 dir", 32]]
const FORMAT_LABELS := {"gif": "GIF", "mp4": "MP4", "sheet": "Sheet"}
const FORMAT_TIPS := {
	"gif": "Looping GIF, 24 fps, up to 800 px wide (built-in, no ffmpeg needed)",
	"mp4": "MP4 video (H.264), 24 fps, full preview size",
	"sheet": "Sprite sheet PNG, one cell per direction, 8 per row",
}

var _backend: StudioBackend
var _format := "gif"
var _length_idx := 1
var _format_btns: Dictionary = {}
var _length_btns: Array[Button] = []
var _motion_row: HBoxContainer
var _capture_spin_btn: Button
var _capture_animate_btn: Button
var _record_btn: Button
var _status: Label
var _show_btn: Button
var _last_path := ""

func _init() -> void:
	name = "TurntableFlyout"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", StudioTheme.make_glass_box(14, 10, 12))
	var mat := StudioTheme.make_glass_material(14.0)
	material = mat
	resized.connect(func() -> void: mat.set_shader_parameter("panel_size", size))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	add_child(box)
	box.add_child(StudioTheme.make_section_label("Turntable"))

	var fmt_row := HBoxContainer.new()
	fmt_row.add_theme_constant_override("separation", 4)
	box.add_child(fmt_row)
	var fmt_group := ButtonGroup.new()
	for f: String in FORMAT_LABELS:
		var b := StudioTheme.make_deck_toggle(str(FORMAT_LABELS[f]), f == _format, str(FORMAT_TIPS[f]), true)
		b.name = "TurntableFormat_" + f
		b.button_group = fmt_group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _set_format(f))
		fmt_row.add_child(b)
		_format_btns[f] = b

	var len_row := HBoxContainer.new()
	len_row.add_theme_constant_override("separation", 4)
	box.add_child(len_row)
	var len_group := ButtonGroup.new()
	for i: int in 3:
		var lb := StudioTheme.make_deck_toggle("", i == _length_idx, "", true)
		lb.name = "TurntableLength_%d" % i
		lb.button_group = len_group
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.pressed.connect(func() -> void: _length_idx = i)
		len_row.add_child(lb)
		_length_btns.append(lb)

	_motion_row = HBoxContainer.new()
	_motion_row.add_theme_constant_override("separation", 4)
	box.add_child(_motion_row)
	_capture_spin_btn = StudioTheme.make_deck_toggle(
		"Turn 360°",
		true,
		"Spin 360 degrees during capture (turn off for a stationary animated loop)",
		true
	)
	_capture_spin_btn.name = "TurntableCaptureSpinToggle"
	_capture_spin_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_capture_spin_btn.toggled.connect(func(on: bool) -> void:
		if not on:
			_capture_animate_btn.set_pressed_no_signal(true)
		_sync_enabled()
	)
	_motion_row.add_child(_capture_spin_btn)

	_capture_animate_btn = StudioTheme.make_deck_toggle(
		"Animate",
		false,
		"Keep scene animations, particles, and shaders running in real time during capture",
		true
	)
	_capture_animate_btn.name = "TurntableCaptureAnimateToggle"
	_capture_animate_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_capture_animate_btn.toggled.connect(func(on: bool) -> void:
		if not on and not _capture_spin_btn.button_pressed:
			_capture_spin_btn.set_pressed_no_signal(true)
		_sync_enabled()
	)
	_motion_row.add_child(_capture_animate_btn)

	_record_btn = StudioTheme.make_deck_button("Record", "Record a turntable spin or animated loop", true)
	_record_btn.name = "TurntableRecordButton"
	_record_btn.pressed.connect(func() -> void:
		record_requested.emit(_format, selected_frames(), capture_spin(), capture_keep_motion())
	)
	box.add_child(_record_btn)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 6)
	box.add_child(status_row)
	_status = Label.new()
	_status.name = "TurntableStatus"
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.custom_minimum_size = Vector2(150, 0)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 10)
	_status.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	status_row.add_child(_status)
	_show_btn = StudioTheme.make_deck_button("Show", "Show the file in Explorer", false, true)
	_show_btn.visible = false
	_show_btn.pressed.connect(func() -> void: show_file_requested.emit(_last_path))
	status_row.add_child(_show_btn)
	_set_format(_format)

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_backend.turntable_progress.connect(func(done: int, total: int) -> void:
		if done >= total and _format == "gif":
			_status.text = "Encoding GIF..."
		else:
			_status.text = "Recording %d / %d  (Esc cancels)" % [done, total]
		_show_btn.visible = false
	)
	_backend.turntable_finished.connect(_on_finished)
	_backend.asset_loaded.connect(func(_aid: String, _info: Dictionary) -> void: _sync_enabled())
	_backend.asset_unloaded.connect(_sync_enabled)
	_sync_enabled()

func selected_frames() -> int:
	var table: Array = SHEET_DIRECTIONS if _format == "sheet" else VIDEO_LENGTHS
	return int(table[_length_idx][1])

func selected_format() -> String:
	return _format

func capture_spin() -> bool:
	return true if _format == "sheet" else _capture_spin_btn.button_pressed

func capture_keep_motion() -> bool:
	return false if _format == "sheet" else (_capture_animate_btn.button_pressed or not _capture_spin_btn.button_pressed)

func _set_format(f: String) -> void:
	_format = f
	var table: Array = SHEET_DIRECTIONS if f == "sheet" else VIDEO_LENGTHS
	for i: int in _length_btns.size():
		_length_btns[i].text = str(table[i][0])
		_length_btns[i].tooltip_text = ("%d directions" if f == "sheet" else "%d frames") % int(table[i][1])
	_motion_row.visible = f != "sheet"
	_sync_enabled()

func _sync_enabled() -> void:
	var formats: Dictionary = _backend.turntable_formats() if _backend != null else {}
	for f: String in _format_btns:
		var ok := bool(formats.get(f, f == "sheet" or f == "gif"))
		(_format_btns[f] as Button).disabled = not ok
		if not ok:
			(_format_btns[f] as Button).tooltip_text = "Needs ffmpeg, which was not found on this PC"
	var has_asset := _backend != null and _backend.active_asset_id != ""
	var has_3d := has_asset and not _backend.stage.is_2d_mode()
	var needs_3d := capture_spin()
	var can_record := has_3d if needs_3d else has_asset
	var running := _backend != null and _backend.is_turntable_running()
	_record_btn.disabled = not can_record or running or not bool(formats.get(_format, true))
	if not has_asset and not running:
		_status.text = "Load an asset to record."
		_show_btn.visible = false
	elif needs_3d and not has_3d and not running:
		_status.text = "Turn 360° needs a 3D asset (turn it off for a 2D loop)."
		_show_btn.visible = false
	elif can_record and (_status.text.begins_with("Load ") or _status.text.begins_with("Turn 360")):
		_status.text = ""

func _on_finished(res: Dictionary) -> void:
	if bool(res.get("ok", false)):
		_last_path = str(res.get("path", ""))
		_status.text = "Saved %s" % _last_path.get_file()
		_show_btn.visible = true
	else:
		_status.text = str(res.get("error", "Recording failed."))
		_show_btn.visible = false
	_sync_enabled()

func set_running(running: bool) -> void:
	_record_btn.disabled = running
	if running:
		_status.text = "Starting..."
