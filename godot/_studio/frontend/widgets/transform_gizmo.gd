extends Control

const COLORS := [Color("#ff716a"), Color("#8dde75"), Color("#68adff")]
const RADIUS := 70.0
const SEGMENTS := 64

var backend: StudioBackend
var mode := ""
var _paths: Array[PackedVector2Array] = []
var _frame := PackedVector2Array()
var _center := Vector2.ZERO
var _hover := -1
var _axis := -1
var _ring_start := Vector2.ZERO
var _drag_origin := Vector2.ZERO
var _tangent := Vector2.ZERO
var _rotation := Vector3.ZERO

func set_tool(value: String) -> void:
	end_drag()
	mode = value
	visible = mode != ""
	set_process(visible)
	_refresh()

func end_drag() -> void:
	_axis = -1

func _process(_delta: float) -> void:
	if visible:
		_refresh()

func _refresh() -> void:
	_paths.clear()
	queue_redraw()
	if not visible or backend == null:
		return
	_frame = backend.gizmo_projection()
	if _frame.is_empty():
		end_drag()
		return
	var factor := size / Vector2(backend.get_preview_viewport().size)
	for i in _frame.size():
		_frame[i] *= factor
	_center = _frame[0]
	var longest := maxf(_frame[1].length(), maxf(_frame[2].length(), _frame[3].length()))
	if longest < 0.0001:
		return
	var scale_factor := RADIUS / longest
	var flat := _frame[3] == Vector2.ZERO and backend.stage.is_2d_mode()
	for i in 3:
		var points := PackedVector2Array()
		if mode == "Move":
			var tip := _frame[i + 1] * scale_factor
			if tip.length() > 9.0:
				points = [_center + tip.normalized() * 6.0, _center + tip]
		elif not flat or i == 2:
			var a := _frame[1 + (i + 1) % 3] * scale_factor
			var b := _frame[1 + (i + 2) % 3] * scale_factor
			for j in SEGMENTS + 1:
				var angle := TAU * j / SEGMENTS
				points.append(_center + a * cos(angle) + b * sin(angle))
		_paths.append(points)
	_hover = _pick(get_local_mouse_position())

func _pick(at: Vector2) -> int:
	var best := 9.0
	var axis := -1
	for i in _paths.size():
		var points := _paths[i]
		for j in range(1, points.size()):
			if points[j - 1].distance_squared_to(points[j]) < 0.00001:
				continue
			var closest := Geometry2D.get_closest_point_to_segment(at, points[j - 1], points[j])
			var distance := at.distance_to(closest)
			if distance < best:
				axis = i
				best = distance
	return axis

func _has_point(point: Vector2) -> bool:
	return visible and (_axis >= 0 or _pick(point) >= 0)

func _draw() -> void:
	for i in _paths.size():
		var path := _paths[i]
		if path.is_empty():
			continue
		var color: Color = Color.WHITE if i == _axis or (_axis < 0 and i == _hover) else COLORS[i]
		draw_polyline(path, Color(0.04, 0.04, 0.05, 0.85), 5.0, true)
		draw_polyline(path, color, 2.5, true)
		if mode == "Move":
			var dir := (path[1] - path[0]).normalized()
			var base := path[1] - dir * 12.0
			draw_colored_polygon(PackedVector2Array([path[1] + dir * 2.0, base + dir.orthogonal() * 5.0, base - dir.orthogonal() * 5.0]), color)

func _ring_coords(offset: Vector2) -> Vector2:
	var points := _paths[_axis]
	var a := points[0] - _center
	var b := points[SEGMENTS / 4] - _center
	var det := a.cross(b)
	if absf(det) < RADIUS * RADIUS * 0.08:
		return Vector2.ZERO
	return Vector2(offset.cross(b), a.cross(offset)) / det

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_axis = _pick(event.position)
			if _axis >= 0 and mode == "Rotate":
				_drag_origin = event.position
				_rotation = StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3)
				_ring_start = _ring_coords(_drag_origin - _center)
				var ring := _paths[_axis]
				var nearest := 0
				for i in SEGMENTS:
					if ring[i].distance_squared_to(_drag_origin) < ring[nearest].distance_squared_to(_drag_origin):
						nearest = i
				_tangent = (ring[(nearest + 1) % SEGMENTS] - ring[posmod(nearest - 1, SEGMENTS)]).normalized()
		else:
			end_drag()
		accept_event()
	elif event is InputEventMouseMotion and _axis >= 0 and _paths.size() > _axis:
		if mode == "Move":
			var direction := _frame[_axis + 1]
			var pos: Vector3 = StudioContracts.json_to_variant(backend.get_asset_transform()["position"], TYPE_VECTOR3)
			pos[_axis] += event.relative.dot(direction) / maxf(direction.length_squared(), 0.000001)
			backend.set_asset_transform({"position": pos})
		else:
			var angle: float = (event.position - _drag_origin).dot(_tangent) / RADIUS
			if _ring_start != Vector2.ZERO:
				angle = _ring_start.angle_to(_ring_coords(event.position - _center))
			var axis := Vector3.ZERO
			axis[_axis] = 1.0
			var basis := Basis(axis, angle) * Basis.from_euler(_rotation * PI / 180.0)
			var degrees := basis.get_euler() * 180.0 / PI
			if backend.stage.is_2d_mode():
				degrees = _rotation + axis * rad_to_deg(angle)
			backend.set_asset_transform({"rotation_degrees": degrees})
		accept_event()
