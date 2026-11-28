class_name GlyphIcon
extends Control

var kind: String = "import"
var color := Color(1.0, 1.0, 1.0, 0.78)
var hover_color := Color(1.0, 1.0, 1.0, 1.0)
var active_color := Color(1.0, 1.0, 1.0, 1.0)
var disabled_color := Color(1.0, 1.0, 1.0, 0.22)
var width := 1.5
var auto_fill := true

func _owner_button() -> BaseButton:
	var cur := get_parent()
	while cur != null:
		if cur is BaseButton:
			return cur as BaseButton
		cur = cur.get_parent()
	return null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if auto_fill:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var btn := _owner_button()
	if btn != null:
		btn.draw.connect(queue_redraw)

func _current_color() -> Color:
	var btn := _owner_button()
	if btn == null:
		return color
	if btn.disabled:
		return disabled_color
	if btn.toggle_mode and btn.button_pressed:
		return active_color
	if btn.is_hovered():
		return hover_color
	return color

func _line(a: Vector2, b: Vector2, c: Color) -> void:
	draw_line(a, b, c, width, true)

func _poly(pts: PackedVector2Array, c: Color) -> void:
	draw_polyline(pts, c, width, true)

func _rrect(r: Rect2, c: Color) -> void:
	var k := 1.6
	_poly(PackedVector2Array([
		Vector2(r.position.x + k, r.position.y), Vector2(r.end.x - k, r.position.y), Vector2(r.end.x, r.position.y + k),
		Vector2(r.end.x, r.end.y - k), Vector2(r.end.x - k, r.end.y), Vector2(r.position.x + k, r.end.y),
		Vector2(r.position.x, r.end.y - k), Vector2(r.position.x, r.position.y + k), Vector2(r.position.x + k, r.position.y),
	]), c)

func _draw() -> void:
	var c := _current_color()
	var o := size * 0.5
	match kind:
		"import", "export":
			_poly(PackedVector2Array([o + Vector2(-6, 1), o + Vector2(-6, 6), o + Vector2(6, 6), o + Vector2(6, 1)]), c)
			_line(o + Vector2(0, -7), o + Vector2(0, 3), c)
			if kind == "import":
				_poly(PackedVector2Array([o + Vector2(-3.5, -0.5), o + Vector2(0, 3), o + Vector2(3.5, -0.5)]), c)
			else:
				_poly(PackedVector2Array([o + Vector2(-3.5, -3.5), o + Vector2(0, -7), o + Vector2(3.5, -3.5)]), c)
		"folder":
			_poly(PackedVector2Array([o + Vector2(-7, -5), o + Vector2(-2, -5), o + Vector2(0, -3), o + Vector2(7, -3), o + Vector2(7, 5.5), o + Vector2(-7, 5.5), o + Vector2(-7, -5)]), c)
		"reload":
			draw_arc(o, 6.0, deg_to_rad(-60.0), deg_to_rad(250.0), 24, c, width, true)
			var tip := o + Vector2(cos(deg_to_rad(-60.0)), sin(deg_to_rad(-60.0))) * 6.0
			_poly(PackedVector2Array([tip + Vector2(-4.2, -0.6), tip, tip + Vector2(0.4, 4.2)]), c)
		"validate":
			draw_arc(o, 7.0, 0.0, TAU, 32, c * Color(1, 1, 1, 0.55), width, true)
			_poly(PackedVector2Array([o + Vector2(-3.5, 0.2), o + Vector2(-1.0, 2.8), o + Vector2(3.8, -2.6)]), c)
		"isowin":
			_rrect(Rect2(o + Vector2(-7, -3), Vector2(10, 8)), c)
			_poly(PackedVector2Array([o + Vector2(-3, -3), o + Vector2(-3, -6), o + Vector2(7, -6), o + Vector2(7, 2), o + Vector2(3, 2)]), c)
		"panel_left", "panel_right", "panel_bottom":
			var r := Rect2(o + Vector2(-7.5, -6), Vector2(15, 12))
			_rrect(r, c)
			var fill := Rect2()
			if kind == "panel_left":
				fill = Rect2(r.position + Vector2(2, 2), Vector2(3.5, r.size.y - 4))
			elif kind == "panel_right":
				fill = Rect2(Vector2(r.end.x - 5.5, r.position.y + 2), Vector2(3.5, r.size.y - 4))
			else:
				fill = Rect2(Vector2(r.position.x + 2, r.end.y - 5), Vector2(r.size.x - 4, 3))
			draw_rect(fill, c)
		"full":
			for sx: float in [-1.0, 1.0]:
				for sy: float in [-1.0, 1.0]:
					var corner := o + Vector2(7.0 * sx, 6.0 * sy)
					_poly(PackedVector2Array([corner - Vector2(3.5 * sx, 0), corner, corner - Vector2(0, 3.5 * sy)]), c)
		"chevron_left", "chevron_right", "chevron_up", "chevron_down":
			var d := Vector2.LEFT
			if kind == "chevron_right":
				d = Vector2.RIGHT
			elif kind == "chevron_up":
				d = Vector2.UP
			elif kind == "chevron_down":
				d = Vector2.DOWN
			var side := Vector2(-d.y, d.x)
			_poly(PackedVector2Array([o - d * 2.0 + side * 4.0, o + d * 2.0, o - d * 2.0 - side * 4.0]), c)
		"minimize":
			_line(o + Vector2(-4.5, 0.5), o + Vector2(4.5, 0.5), c)
		"maximize":
			_rrect(Rect2(o + Vector2(-4.5, -4.0), Vector2(9.0, 8.0)), c)
		"restore":
			_rrect(Rect2(o + Vector2(-4.5, -2.0), Vector2(7.0, 6.5)), c)
			_poly(PackedVector2Array([o + Vector2(-2.0, -2.0), o + Vector2(-2.0, -4.5), o + Vector2(4.5, -4.5), o + Vector2(4.5, 2.0), o + Vector2(2.5, 2.0)]), c)
		"close":
			_line(o + Vector2(-4.0, -4.0), o + Vector2(4.0, 4.0), c)
			_line(o + Vector2(4.0, -4.0), o + Vector2(-4.0, 4.0), c)
		"cam_standard":
			var front := Rect2(o + Vector2(-7.0, -3.5), Vector2(9.0, 9.0))
			var back := Rect2(o + Vector2(-2.0, -7.0), Vector2(7.0, 7.0))
			_poly(PackedVector2Array([back.position, Vector2(back.end.x, back.position.y), back.end]), c * Color(1, 1, 1, 0.6))
			_rrect(front, c)
			_line(front.position, back.position, c)
			_line(Vector2(front.end.x, front.position.y), Vector2(back.end.x, back.position.y), c)
			_line(front.end, back.end, c)
		"cam_iso":
			var top := o + Vector2(0.0, -7.0)
			var mid := o + Vector2(0.0, -1.0)
			var bot := o + Vector2(0.0, 6.0)
			var l_hi := o + Vector2(-8.0, -4.0)
			var r_hi := o + Vector2(8.0, -4.0)
			var l_lo := o + Vector2(-8.0, 3.0)
			var r_lo := o + Vector2(8.0, 3.0)
			_poly(PackedVector2Array([top, r_hi, r_lo, bot, l_lo, l_hi, top]), c)
			_poly(PackedVector2Array([l_hi, mid, r_hi]), c)
			_line(mid, bot, c)
		"ortho":
			_rrect(Rect2(o + Vector2(-7.5, -4.0), Vector2(5.0, 8.0)), c)
			for dy: float in [-4.0, 0.0, 4.0]:
				_line(o + Vector2(-0.5, dy), o + Vector2(7.5, dy), c * Color(1, 1, 1, 0.75))
		"move":
			_line(o + Vector2(-7.5, 0), o + Vector2(7.5, 0), c)
			_line(o + Vector2(0, -7.5), o + Vector2(0, 7.5), c)
			for arrow_dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				var arrow_tip := o + arrow_dir * 7.5
				var perp := Vector2(-arrow_dir.y, arrow_dir.x)
				_poly(PackedVector2Array([arrow_tip - arrow_dir * 2.6 + perp * 2.4, arrow_tip, arrow_tip - arrow_dir * 2.6 - perp * 2.4]), c)
		"rotate":
			draw_arc(o, 6.5, deg_to_rad(200.0), deg_to_rad(470.0), 28, c, width, true)
			var tip_r := o + Vector2(cos(deg_to_rad(470.0)), sin(deg_to_rad(470.0))) * 6.5
			_poly(PackedVector2Array([tip_r + Vector2(-3.6, -2.2), tip_r, tip_r + Vector2(-3.4, 2.6)]), c)
			draw_circle(o, 1.3, c)
		"grid":
			_rrect(Rect2(o + Vector2(-7, -7), Vector2(14, 14)), c)
			for k: float in [-2.33, 2.33]:
				_line(o + Vector2(k, -7), o + Vector2(k, 7), c * Color(1, 1, 1, 0.7))
				_line(o + Vector2(-7, k), o + Vector2(7, k), c * Color(1, 1, 1, 0.7))
		"floor":
			_poly(PackedVector2Array([o + Vector2(-4, -3), o + Vector2(8, -3), o + Vector2(4, 5), o + Vector2(-8, 5), o + Vector2(-4, -3)]), c)
			_line(o + Vector2(-1, -6.5), o + Vector2(-1, 1.5), c * Color(1, 1, 1, 0.6))
		"bbox":
			var bb := Rect2(o + Vector2(-7, -7), Vector2(14, 14))
			for bc: Vector2 in [bb.position, Vector2(bb.end.x, bb.position.y), bb.end, Vector2(bb.position.x, bb.end.y)]:
				var bsx := 1.0 if bc.x < o.x else -1.0
				var bsy := 1.0 if bc.y < o.y else -1.0
				_poly(PackedVector2Array([bc + Vector2(4.0 * bsx, 0), bc, bc + Vector2(0, 4.0 * bsy)]), c)
		"wire":
			var a := o + Vector2(0, -7.5)
			var bl := o + Vector2(-7.5, 6)
			var br := o + Vector2(7.5, 6)
			_poly(PackedVector2Array([a, br, bl, a]), c)
			var ml := (a + bl) * 0.5
			var mr := (a + br) * 0.5
			var mb := (bl + br) * 0.5
			_poly(PackedVector2Array([ml, mr, mb, ml]), c * Color(1, 1, 1, 0.75))
		"collision":
			draw_arc(o + Vector2(0, -3.5), 4.0, PI, TAU, 14, c, width, true)
			draw_arc(o + Vector2(0, 3.5), 4.0, 0.0, PI, 14, c, width, true)
			_line(o + Vector2(-4, -3.5), o + Vector2(-4, 3.5), c)
			_line(o + Vector2(4, -3.5), o + Vector2(4, 3.5), c)
		"scene_ui":
			_rrect(Rect2(o + Vector2(-7.5, -6), Vector2(15, 12)), c)
			_line(o + Vector2(-4.5, -2), o + Vector2(1.5, -2), c)
			_line(o + Vector2(-4.5, 1.5), o + Vector2(4.5, 1.5), c * Color(1, 1, 1, 0.6))
			draw_circle(o + Vector2(0.5, 1.5), 1.6, c)
		"light":
			draw_arc(o, 3.4, 0.0, TAU, 20, c, width, true)
			for i: int in 8:
				var ray := Vector2(cos(TAU * float(i) / 8.0), sin(TAU * float(i) / 8.0))
				_line(o + ray * 5.6, o + ray * 7.6, c)
		"lens":
			draw_arc(o + Vector2(-1.5, -1.5), 5.5, 0.0, TAU, 28, c, width, true)
			draw_arc(o + Vector2(-1.5, -1.5), 3.0, deg_to_rad(200.0), deg_to_rad(260.0), 8, c * Color(1, 1, 1, 0.7), width, true)
			_line(o + Vector2(2.6, 2.6), o + Vector2(7.0, 7.0), c)
			_line(o + Vector2(3.6, 2.0), o + Vector2(7.6, 6.0), c)
		"compare":
			var frame := Rect2(o + Vector2(-8.0, -6.5), Vector2(16.0, 13.0))
			draw_rect(Rect2(frame.position + Vector2(1.0, 1.0), Vector2(7.0, frame.size.y - 2.0)), c * Color(1, 1, 1, 0.35))
			_rrect(frame, c)
			_line(o + Vector2(0.0, -8.5), o + Vector2(0.0, 8.5), c)
			draw_circle(o, 2.2, c)
		"turntable":
			var plate := PackedVector2Array()
			for k: int in 25:
				var a := TAU * float(k) / 24.0
				plate.append(o + Vector2(cos(a) * 8.0, 5.6 + sin(a) * 2.0))
			_poly(plate, c * Color(1, 1, 1, 0.85))
			var ctop := o + Vector2(0.0, -8.0)
			var cmid := o + Vector2(0.0, -5.4)
			var cbot := o + Vector2(0.0, 0.6)
			var cl_hi := o + Vector2(-3.6, -6.6)
			var cr_hi := o + Vector2(3.6, -6.6)
			var cl_lo := o + Vector2(-3.6, -0.8)
			var cr_lo := o + Vector2(3.6, -0.8)
			_poly(PackedVector2Array([ctop, cr_hi, cr_lo, cbot, cl_lo, cl_hi, ctop]), c)
			_poly(PackedVector2Array([cl_hi, cmid, cr_hi]), c)
			_line(cmid, cbot, c)
			var tip := o + Vector2(8.0, 5.6)
			_poly(PackedVector2Array([tip + Vector2(-2.2, -2.6), tip + Vector2(0.4, -0.4), tip + Vector2(2.4, -2.4)]), c)
		"shot":
			_rrect(Rect2(o + Vector2(-7.5, -4), Vector2(15, 10.5)), c)
			_poly(PackedVector2Array([o + Vector2(-3, -4), o + Vector2(-1.8, -6.5), o + Vector2(1.8, -6.5), o + Vector2(3, -4)]), c)
			draw_arc(o + Vector2(0, 1.2), 3.0, 0.0, TAU, 18, c, width, true)

static func make_icon_button(glyph_kind: String, tooltip: String, toggle: bool = false, pressed: bool = false) -> Button:
	var btn := Button.new()
	btn.tooltip_text = tooltip
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(28, 26)
	btn.toggle_mode = toggle
	if toggle:
		btn.button_pressed = pressed
	var clear := StudioTheme.make_clear_box(0, 0)
	btn.add_theme_stylebox_override("normal", clear)
	btn.add_theme_stylebox_override("disabled", clear)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", StudioTheme.make_box(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.0), 0, 7, 0, 0))
	btn.add_theme_stylebox_override("pressed", StudioTheme.make_box(Color(1, 1, 1, 0.13), Color(1, 1, 1, 0.22), 1, 7, 0, 0))
	btn.add_theme_stylebox_override("hover_pressed", StudioTheme.make_box(Color(1, 1, 1, 0.17), Color(1, 1, 1, 0.30), 1, 7, 0, 0))
	var g := GlyphIcon.new()
	g.kind = glyph_kind
	btn.add_child(g)
	return btn
