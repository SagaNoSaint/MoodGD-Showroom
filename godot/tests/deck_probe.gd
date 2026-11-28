extends Node

var _frame: int = 0
var _start: int = 40
var _allow_empty: bool = false
var _ranges: Array = []
var _buttons: Array = []
var _before: Array = []

func _ready() -> void:
	var scene_path := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--probe-scene="):
			scene_path = argument.substr(14)
		elif argument.begins_with("--probe-start="):
			_start = maxi(argument.substr(14).to_int(), 2)
		elif argument == "--allow-empty":
			_allow_empty = true
	if scene_path == "":
		scene_path = ProjectSettings.get_setting("application/run/main_scene")
	add_child((load(scene_path) as PackedScene).instantiate())

func _process(_delta: float) -> void:
	_frame += 1
	if _frame == _start:
		for node: Node in get_tree().root.find_children("*", "Slider", true, false):
			if (node as Control).is_visible_in_tree():
				_ranges.append(node)
		for node: Node in get_tree().root.find_children("*", "BaseButton", true, false):
			if (node as Control).is_visible_in_tree() and (node as BaseButton).toggle_mode:
				_buttons.append(node)
		if not _ranges.is_empty():
			var at: Vector2 = (_ranges[0] as Control).get_global_rect().get_center()
			_mouse_move(at)
			_click(at, MOUSE_BUTTON_LEFT)
	if _frame == _start + 5:
		_before = _values()
		for control: Control in _ranges:
			var at := control.get_global_rect().get_center()
			_mouse_move(at)
			for i: int in 8:
				_click(at, MOUSE_BUTTON_WHEEL_UP)
				_click(at, MOUSE_BUTTON_WHEEL_DOWN)
				_click(at, MOUSE_BUTTON_WHEEL_UP)
		for key: Key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_ENTER, KEY_BACKSPACE, KEY_LEFT, KEY_LEFT]:
			_key(key)
	if _frame == _start + 40:
		var after := _values()
		var focus := get_viewport().gui_get_focus_owner()
		var mode := int(ProjectSettings.get_setting("display/window/size/mode"))
		var project := ConfigFile.new()
		if project.load("res://project.godot") == OK:
			mode = int(project.get_value("display", "window/size/mode", DisplayServer.WINDOW_MODE_WINDOWED))
		var fullscreen := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		var unchanged := after == _before
		var keeps_focus := focus is Range or focus is BaseButton
		var has_controls := _allow_empty or (_ranges.size() + _buttons.size()) > 0
		print("DECKPROBE sliders %d toggles %d" % [_ranges.size(), _buttons.size()])
		print("DECKPROBE visible controls found (pass --panel-open if collapsed): %s" % has_controls)
		print("DECKPROBE wheel/arrows/enter left the panel unchanged: %s" % unchanged)
		print("DECKPROBE no control keeps keyboard focus after a click: %s (focus %s)" % [not keeps_focus, focus])
		print("DECKPROBE project starts fullscreen (taskbar hidden): %s (mode %d)" % [fullscreen, mode])
		if not unchanged:
			print("DECKPROBE before ", _before)
			print("DECKPROBE after  ", after)
		var passed := has_controls and unchanged and not keeps_focus and fullscreen
		print("DECKPROBE %s" % ("PASS" if passed else "FAIL"))
		get_tree().quit(0 if passed else 1)

func _values() -> Array:
	var values := []
	for control: Range in _ranges:
		values.append(control.value)
	for button: BaseButton in _buttons:
		values.append(button.button_pressed)
	return values

func _mouse_move(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	Input.parse_input_event(motion)

func _click(at: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		event.position = at
		event.global_position = at
		Input.parse_input_event(event)

func _key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
