class_name LoadingCircle
extends Control

const SHOW_DELAY := 0.15
const FADE_TIME := 0.15
const HOLD_FRAMES := 2
const CARD := Vector2(208, 150)
const CARD_R := 18.0
const RING_R := 22.0
const RING_W := 3.0
const SPIN_SPEED := 4.6
const DIM := Color(0.0, 0.0, 0.0, 0.32)

var _depth: int = 0
var _waited: float = 0.0
var _alpha: float = 0.0
var _angle: float = 0.0
var _time: float = 0.0
var _hold: int = 0
var _phase_lbl: Label
var _name_lbl: Label

func _ready() -> void:
	name = "LoadingCircle"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_phase_lbl = _make_label(13, StudioTheme.TEXT_PRIMARY)
	_phase_lbl.name = "LoadingPhase"
	_name_lbl = _make_label(10, StudioTheme.TEXT_MUTED)
	_name_lbl.name = "LoadingName"
	StudioTheme.apply_mono_font(_name_lbl, 10)

func _make_label(font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	add_child(lbl)
	return lbl

func begin(title: String) -> void:
	if _depth == 0:
		_waited = 0.0
		_hold = 0
		_phase_lbl.text = "Loading"
	_depth += 1
	if title != "":
		_name_lbl.text = title
	mouse_filter = Control.MOUSE_FILTER_STOP

func set_phase(phase: String) -> void:
	if _depth > 0 and phase != "":
		_phase_lbl.text = phase

func end() -> void:
	if _depth <= 0:
		return
	_depth -= 1
	if _depth == 0:
		_hold = HOLD_FRAMES
		mouse_filter = Control.MOUSE_FILTER_IGNORE

func is_active() -> bool:
	return _depth > 0 or _hold > 0

func is_showing() -> bool:
	return visible and _alpha > 0.0

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if _depth > 0:
		_waited += dt
		if _waited >= SHOW_DELAY:
			_alpha = minf(_alpha + dt / FADE_TIME, 1.0)
	elif _hold > 0:
		_hold -= 1
	else:
		_alpha = maxf(_alpha - dt / FADE_TIME, 0.0)
	visible = _alpha > 0.0
	if visible:
		_time += dt
		_angle = fposmod(_angle + dt * SPIN_SPEED, TAU)
		modulate.a = _alpha
		_place_labels()
		queue_redraw()

func _place_labels() -> void:
	var c := size * 0.5
	var top := c.y - CARD.y * 0.5
	_phase_lbl.position = Vector2(c.x - CARD.x * 0.5 + 12.0, top + 86.0)
	_phase_lbl.size = Vector2(CARD.x - 24.0, 20.0)
	_name_lbl.position = Vector2(c.x - CARD.x * 0.5 + 12.0, top + 110.0)
	_name_lbl.size = Vector2(CARD.x - 24.0, 16.0)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), DIM)
	var c := size * 0.5
	var card := Rect2(c - CARD * 0.5, CARD)
	var box := StyleBoxFlat.new()
	box.bg_color = StudioTheme.NOTCH
	box.set_corner_radius_all(int(CARD_R))
	box.corner_detail = 12
	box.border_color = Color(1.0, 1.0, 1.0, 0.07)
	box.set_border_width_all(1)
	box.anti_aliasing = true
	draw_style_box(box, card)
	var ring_c := Vector2(c.x, card.position.y + 48.0)
	draw_arc(ring_c, RING_R, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.10), RING_W, true)
	var span := lerpf(0.9, 3.6, 0.5 + 0.5 * sin(_time * 2.1))
	draw_arc(ring_c, RING_R, _angle, _angle + span, 48, Color(1.0, 1.0, 1.0, 0.88), RING_W, true)
