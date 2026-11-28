class_name GlassDock
extends Control

signal handle_pressed(side: String)

const STRIP := 18.0
const SLIDE_TIME := 0.34
const FLARE := 22.0
const CORNER_R := 18.0
const RIM_COLOR := Color(1.0, 1.0, 1.0, 0.07)

var side: String = "left"
var collapse_up: bool = false
var title: String = ""
var is_open: bool = true
var open_amount: float = 1.0
var target_rect := Rect2()

var _panel: PanelContainer
var _content_holder: MarginContainer
var _handle: Button
var _chevron: GlyphIcon
var _tween: Tween
var _outline := PackedVector2Array()

func setup(dock_side: String, dock_title: String, content: Control, roll_up: bool = false) -> void:
	side = dock_side
	title = dock_title
	collapse_up = roll_up and side != "bottom"
	name = "GlassDock_%s" % side
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.name = "NotchPanel"
	_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var horizontal_strip := side == "bottom" or collapse_up
	var box: BoxContainer = VBoxContainer.new() if horizontal_strip else HBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	_panel.add_child(box)

	_content_holder = MarginContainer.new()
	_content_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for m: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_content_holder.add_theme_constant_override(m, 6)
	if side == "bottom":
		_content_holder.add_theme_constant_override("margin_top", 0)
	elif collapse_up:
		_content_holder.add_theme_constant_override("margin_bottom", 0)
	elif side == "left":
		_content_holder.add_theme_constant_override("margin_right", 0)
	else:
		_content_holder.add_theme_constant_override("margin_left", 0)
	_content_holder.clip_contents = true
	_content_holder.add_child(content)

	_handle = Button.new()
	_handle.name = "DockHandle_%s" % side
	_handle.focus_mode = Control.FOCUS_NONE
	_handle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var clear := StudioTheme.make_clear_box(0, 0)
	_handle.add_theme_stylebox_override("normal", clear)
	_handle.add_theme_stylebox_override("pressed", clear)
	_handle.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_handle.add_theme_stylebox_override("hover", StudioTheme.make_box(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.0), 0, 8, 0, 0))
	if horizontal_strip:
		_handle.custom_minimum_size = Vector2(0, STRIP)
		_handle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		_handle.custom_minimum_size = Vector2(STRIP, 0)
		_handle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_handle.pressed.connect(func() -> void: handle_pressed.emit(side))
	_chevron = GlyphIcon.new()
	_chevron.color = Color(1, 1, 1, 0.55)
	_chevron.auto_fill = false
	_handle.add_child(_chevron)
	if horizontal_strip:
		_chevron.anchor_left = 0.5
		_chevron.anchor_right = 0.5
		_chevron.anchor_top = 0.0
		_chevron.anchor_bottom = 1.0
		_chevron.offset_left = -14
		_chevron.offset_right = 14
		_chevron.offset_top = 0
		_chevron.offset_bottom = 0
	else:
		_chevron.anchor_left = 0.0
		_chevron.anchor_right = 1.0
		_chevron.anchor_top = 0.0
		_chevron.anchor_bottom = 0.0
		_chevron.offset_top = 10
		_chevron.offset_bottom = 34
		_chevron.offset_left = 0
		_chevron.offset_right = 0

	if collapse_up:
		box.add_child(_content_holder)
		box.add_child(_handle)
	elif side == "right":
		box.add_child(_handle)
		box.add_child(_content_holder)
	else:
		if side == "bottom":
			box.add_child(_handle)
		box.add_child(_content_holder)
		if side == "left":
			box.add_child(_handle)
	_sync_handle()

func content_min_size() -> Vector2:
	return _content_holder.get_combined_minimum_size()

func set_open(v: bool, animate: bool = true) -> void:
	is_open = v
	_sync_handle()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var goal := 1.0 if v else 0.0
	if not animate or not is_inside_tree():
		open_amount = goal
		_apply_amount()
		return
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_QUART)
	_tween.set_ease(Tween.EASE_OUT if v else Tween.EASE_IN_OUT)
	_tween.tween_method(func(a: float) -> void:
		open_amount = a
		_apply_amount()
	, open_amount, goal, SLIDE_TIME)

func is_animating() -> bool:
	return _tween != null and _tween.is_valid() and _tween.is_running()

func visible_rect() -> Rect2:
	return Rect2(position, size)

func place(rect: Rect2) -> void:
	target_rect = rect
	_apply_amount()

func _apply_amount() -> void:
	var r := target_rect
	var hide := 1.0 - open_amount
	if collapse_up:
		r.size.y = lerpf(STRIP, r.size.y, open_amount)
	else:
		_slide(r, hide)
		return
	_set_rect(r)

func _slide(r: Rect2, hide: float) -> void:
	match side:
		"left":
			r.position.x -= (r.size.x - STRIP + r.position.x) * hide
		"right":
			var right_gap := get_parent_area_width() - r.end.x
			r.position.x += (r.size.x - STRIP + right_gap) * hide
		"bottom":
			var bottom_gap := get_parent_area_height() - r.end.y
			r.position.y += (r.size.y - STRIP + bottom_gap) * hide
	_set_rect(r)

func _set_rect(r: Rect2) -> void:
	position = r.position.round()
	size = r.size.round()
	if _panel != null:
		_panel.position = Vector2.ZERO
		_panel.size = size
	if _content_holder != null:
		_content_holder.modulate.a = smoothstep(0.25, 0.9, open_amount)
		_content_holder.process_mode = Node.PROCESS_MODE_INHERIT if open_amount > 0.02 else Node.PROCESS_MODE_DISABLED
		if collapse_up:
			_content_holder.visible = open_amount > 0.02
	_rebuild_outline()
	queue_redraw()

func get_parent_area_width() -> float:
	var p := get_parent() as Control
	return p.size.x if p != null else size.x

func get_parent_area_height() -> float:
	var p := get_parent() as Control
	return p.size.y if p != null else size.y

func outline() -> PackedVector2Array:
	return _outline

func _rebuild_outline() -> void:
	var along := size.x if side == "bottom" else size.y
	var depth := 0.0
	match side:
		"left":
			depth = position.x + size.x
		"right":
			depth = get_parent_area_width() - position.x
		"bottom":
			depth = get_parent_area_height() - position.y
	if along < 1.0 or depth < 1.0:
		_outline = PackedVector2Array()
		return
	var shape := edge_shape(along, depth)
	var pts := PackedVector2Array()
	pts.resize(shape.size())
	for i: int in shape.size():
		var uv := shape[i]
		match side:
			"left":
				pts[i] = Vector2(-position.x + uv.y, uv.x)
			"right":
				pts[i] = Vector2(get_parent_area_width() - position.x - uv.y, uv.x)
			_:
				pts[i] = Vector2(uv.x, get_parent_area_height() - position.y - uv.y)
	_outline = pts

static func edge_shape(along: float, depth: float) -> PackedVector2Array:
	var r := minf(CORNER_R, minf(depth * 0.5, along * 0.5))
	var reach := depth - r
	var half := PackedVector2Array()
	half.append(Vector2(-FLARE - 2.0, -2.0))
	var steps := 14
	for i: int in steps + 1:
		var t := float(i) / float(steps)
		var p0 := Vector2(-FLARE, 0.0)
		var p1 := Vector2(-FLARE * 0.45, 0.0)
		var p2 := Vector2(0.0, reach * 0.35)
		var p3 := Vector2(0.0, reach)
		var u := 1.0 - t
		half.append(p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t)
	for i: int in range(1, 9):
		var a := PI - (PI * 0.5) * float(i) / 8.0
		half.append(Vector2(r, reach) + Vector2(cos(a), sin(a)) * r)
	var pts := half.duplicate()
	for i: int in range(half.size() - 1, -1, -1):
		var q := half[i]
		pts.append(Vector2(along - q.x, q.y))
	return pts

func _draw() -> void:
	if _outline.size() < 3:
		return
	draw_colored_polygon(_outline, StudioTheme.NOTCH)
	var rim := PackedVector2Array()
	for i: int in range(1, _outline.size() - 1):
		rim.append(_outline[i])
	draw_polyline(rim, StudioTheme.NOTCH, 1.2, true)
	draw_polyline(rim, RIM_COLOR, 1.0, true)

func _sync_handle() -> void:
	if _chevron == null:
		return
	if collapse_up:
		_chevron.kind = "chevron_up" if is_open else "chevron_down"
		_handle.tooltip_text = ("Hide " if is_open else "Show ") + title
		_chevron.queue_redraw()
		return
	match side:
		"left":
			_chevron.kind = "chevron_left" if is_open else "chevron_right"
		"right":
			_chevron.kind = "chevron_right" if is_open else "chevron_left"
		"bottom":
			_chevron.kind = "chevron_down" if is_open else "chevron_up"
	_handle.tooltip_text = ("Hide " if is_open else "Show ") + title
	_chevron.queue_redraw()
