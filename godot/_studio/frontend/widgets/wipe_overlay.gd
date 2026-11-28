class_name WipeOverlay
extends Control

signal repin_requested()
signal close_requested()

const LINE_COLOR := Color(1.0, 1.0, 1.0, 0.92)
const SHADOW := Color(0.0, 0.0, 0.0, 0.45)
const HANDLE_R := 15.0
const PILL_TOP := 62.0

var split: float = 0.5
var pinned: Texture2D
var _dragging: bool = false
var _pill: PanelContainer

func _ready() -> void:
	name = "WipeOverlay"
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_HSPLIT
	visible = false
	_pill = StudioTheme.make_glass_panel(12, 4, 8)
	_pill.name = "WipePill"
	_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_pill)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_pill.add_child(row)
	var lbl := Label.new()
	lbl.text = "A pinned  |  B live"
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	var repin := StudioTheme.make_deck_button("Pin again", "Pin the current view as A", false, true)
	repin.name = "WipeRepinButton"
	repin.pressed.connect(func() -> void: repin_requested.emit())
	row.add_child(repin)
	var close := StudioTheme.make_deck_button("Close", "End the comparison", false, true)
	close.name = "WipeCloseButton"
	close.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(close)
	resized.connect(_place_pill)

func show_pinned(tex: Texture2D) -> void:
	pinned = tex
	split = 0.5
	visible = true
	_place_pill()
	queue_redraw()

func hide_wipe() -> void:
	visible = false
	pinned = null
	_dragging = false

func _place_pill() -> void:
	if _pill == null:
		return
	var ps := _pill.get_combined_minimum_size()
	_pill.size = ps
	_pill.position = Vector2(roundf((size.x - ps.x) * 0.5), PILL_TOP)

func _draw() -> void:
	if pinned == null:
		return
	var x := roundf(size.x * split)
	var tex_size := pinned.get_size()
	var src_w := tex_size.x * split
	draw_texture_rect_region(pinned, Rect2(0.0, 0.0, x, size.y), Rect2(0.0, 0.0, src_w, tex_size.y))
	draw_line(Vector2(x + 1.0, 0.0), Vector2(x + 1.0, size.y), SHADOW, 2.0)
	draw_line(Vector2(x, 0.0), Vector2(x, size.y), LINE_COLOR, 2.0)
	var c := Vector2(x, size.y * 0.5)
	draw_circle(c + Vector2(1.0, 1.5), HANDLE_R, SHADOW)
	draw_circle(c, HANDLE_R, Color(0.06, 0.06, 0.07, 0.92))
	draw_arc(c, HANDLE_R, 0.0, TAU, 32, LINE_COLOR, 1.5, true)
	for s: float in [-1.0, 1.0]:
		draw_polyline(PackedVector2Array([c + Vector2(4.0 * s, -4.0), c + Vector2(8.0 * s, 0.0), c + Vector2(4.0 * s, 4.0)]), LINE_COLOR, 1.6, true)
	var font := get_theme_default_font()
	var fs := 12
	draw_string(font, Vector2(x - 22.0, size.y * 0.5 + HANDLE_R + 22.0), "A", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, LINE_COLOR)
	draw_string(font, Vector2(x + 13.0, size.y * 0.5 + HANDLE_R + 22.0), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, LINE_COLOR)

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_dragging = (ev as InputEventMouseButton).pressed
		if _dragging:
			_set_split((ev as InputEventMouseButton).position.x)
		accept_event()
	elif ev is InputEventMouseMotion and _dragging:
		_set_split((ev as InputEventMouseMotion).position.x)
		accept_event()
	elif ev is InputEventMouseButton:
		accept_event()

func _set_split(px: float) -> void:
	split = clampf(px / maxf(size.x, 1.0), 0.0, 1.0)
	queue_redraw()
