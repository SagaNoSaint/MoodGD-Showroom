extends Node

const RAW_DECK := 6

var _main: Node
var _failures: Array[String] = []

func _ready() -> void:
	_main = (load("res://_studio/main.tscn") as PackedScene).instantiate()
	add_child(_main)
	_run.call_deferred()

func _run() -> void:
	await _frames(25)
	var backend: StudioBackend = _main.get("_backend")
	var vp_containers := get_tree().root.find_children("*", "SubViewportContainer", true, false)
	var vp_rect := (vp_containers[0] as Control).get_global_rect() if not vp_containers.is_empty() else Rect2(300, 120, 500, 400)
	var center := vp_rect.position + Vector2(vp_rect.size.x * 0.25, vp_rect.size.y * 0.25)

	var visible_sliders: Array[HSlider] = []
	for n: Node in get_tree().root.find_children("*", "HSlider", true, false):
		var hs := n as HSlider
		if hs.is_visible_in_tree() and hs.editable:
			visible_sliders.append(hs)
	_check(not visible_sliders.is_empty(), "visible editable slider found for R2 click check")

	var cam0 := backend.stage.get_camera_state()
	var yaw0 := float(cam0["yaw"])
	_axis(RAW_DECK, JOY_AXIS_RIGHT_X, 0.85)
	_axis(RAW_DECK, JOY_AXIS_RIGHT_Y, 0.35)
	await _frames(25)
	var yaw1 := float(backend.stage.get_camera_state()["yaw"])
	_check(is_equal_approx(yaw0, yaw1), "raw Deck right stick does not orbit camera (%.4f vs %.4f)" % [yaw0, yaw1])
	_axis(RAW_DECK, JOY_AXIS_RIGHT_X, 0.0)
	_axis(RAW_DECK, JOY_AXIS_RIGHT_Y, 0.0)

	if not visible_sliders.is_empty():
		var sl := visible_sliders[0]
		var before := sl.value
		var click_pt := sl.get_global_rect().position + Vector2(sl.size.x * 0.85, sl.size.y * 0.5)
		_motion(click_pt, Vector2(4, 0))
		await _frames(2)
		_click(click_pt, true)
		await _frames(2)
		_click(click_pt, false)
		await _frames(2)
		_check(not is_equal_approx(sl.value, before), "R2 click on slider changes value (%.2f -> %.2f)" % [before, sl.value])

	_motion(center, Vector2(2, 0))
	await _frames(2)
	_click(center, true)
	await _frames(1)
	var yaw_drag0 := float(backend.stage.get_camera_state()["yaw"])
	for _i: int in 5:
		_motion(center, Vector2(20, 0))
		await _frames(1)
	_click(center, false)
	await _frames(2)
	var yaw_drag1 := float(backend.stage.get_camera_state()["yaw"])
	_check(absf(yaw_drag1 - yaw_drag0) > 0.3, "R2 drag orbits viewport camera cleanly (delta=%.3f rad)" % absf(yaw_drag1 - yaw_drag0))

	var dist0 := float(backend.stage.get_camera_state()["distance"])
	_axis(RAW_DECK, JOY_AXIS_LEFT_Y, -0.9)
	for _j: int in 4:
		_wheel(center, MOUSE_BUTTON_WHEEL_UP)
		await _frames(1)
	var dist1 := float(backend.stage.get_camera_state()["distance"])
	_check(dist1 < dist0 - 0.1, "wheel zooms camera in (%.2f -> %.2f)" % [dist0, dist1])
	await _frames(20)
	var dist2 := float(backend.stage.get_camera_state()["distance"])
	_check(is_equal_approx(dist1, dist2), "raw left stick itself does not zoom camera after wheel")
	_axis(RAW_DECK, JOY_AXIS_LEFT_Y, 0.0)

	for f: String in _failures:
		print("SDTPROBE FAIL ", f)
	print("SDTPROBE %s (%d failures)" % ["PASS" if _failures.is_empty() else "FAIL", _failures.size()])
	backend.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)

func _check(ok: bool, label: String) -> void:
	print("SDTPROBE %s %s" % ["ok  " if ok else "FAIL", label])
	if not ok:
		_failures.append(label)

func _frames(n: int) -> void:
	for _i: int in n:
		await get_tree().process_frame

func _axis(device: int, axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)

func _motion(at: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.relative = rel
	get_viewport().push_input(e, true)

func _click(at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	get_viewport().push_input(e, true)

func _wheel(at: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at
		e.global_position = at
		e.button_index = button
		e.pressed = pressed
		get_viewport().push_input(e, true)
