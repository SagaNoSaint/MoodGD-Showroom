class_name WindowGrips
extends Control

const DRAG_BAND_H := 40.0
const EDGE_W := 6.0
const CORNER := 16.0

var _edges: Dictionary = {}

func _ready() -> void:
	name = "WindowGrips"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add_edge("top", DisplayServer.WINDOW_EDGE_TOP, Control.CURSOR_VSIZE)
	_add_edge("bottom", DisplayServer.WINDOW_EDGE_BOTTOM, Control.CURSOR_VSIZE)
	_add_edge("left", DisplayServer.WINDOW_EDGE_LEFT, Control.CURSOR_HSIZE)
	_add_edge("right", DisplayServer.WINDOW_EDGE_RIGHT, Control.CURSOR_HSIZE)
	_add_edge("top_left", DisplayServer.WINDOW_EDGE_TOP_LEFT, Control.CURSOR_FDIAGSIZE)
	_add_edge("bottom_right", DisplayServer.WINDOW_EDGE_BOTTOM_RIGHT, Control.CURSOR_FDIAGSIZE)
	_add_edge("top_right", DisplayServer.WINDOW_EDGE_TOP_RIGHT, Control.CURSOR_BDIAGSIZE)
	_add_edge("bottom_left", DisplayServer.WINDOW_EDGE_BOTTOM_LEFT, Control.CURSOR_BDIAGSIZE)
	resized.connect(_layout)
	_layout()

func _add_edge(key: String, edge: DisplayServer.WindowResizeEdge, cursor: Control.CursorShape) -> void:
	var grip := Control.new()
	grip.name = "ResizeGrip_" + key
	grip.mouse_filter = Control.MOUSE_FILTER_STOP
	grip.mouse_default_cursor_shape = cursor
	grip.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			DisplayServer.window_start_resize(edge, get_window().get_window_id())
			accept_event()
	)
	add_child(grip)
	_edges[key] = grip

func _layout() -> void:
	var w := size.x
	var h := size.y
	var rects := {
		"top": Rect2(CORNER, 0, w - CORNER * 2.0, EDGE_W),
		"bottom": Rect2(CORNER, h - EDGE_W, w - CORNER * 2.0, EDGE_W),
		"left": Rect2(0, CORNER, EDGE_W, h - CORNER * 2.0),
		"right": Rect2(w - EDGE_W, CORNER, EDGE_W, h - CORNER * 2.0),
		"top_left": Rect2(0, 0, CORNER, CORNER),
		"top_right": Rect2(w - CORNER, 0, CORNER, CORNER),
		"bottom_left": Rect2(0, h - CORNER, CORNER, CORNER),
		"bottom_right": Rect2(w - CORNER, h - CORNER, CORNER, CORNER),
	}
	for key: String in rects:
		var r: Rect2 = rects[key]
		(_edges[key] as Control).position = r.position
		(_edges[key] as Control).size = r.size

func sync_to_window_mode(is_fullscreen: bool) -> void:
	visible = not is_fullscreen
