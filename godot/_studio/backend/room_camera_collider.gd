class_name RoomCameraCollider
extends RefCounted

const WALL_CLEARANCE := 0.38
const MIN_SLIDE_DIST := 0.35
const MIN_VALID_HIT := 0.18
const CHUNK_TRIS := 64
const CONE_RIGHT := 0.30
const CONE_UP := 0.22

var _chunks: Array[Dictionary] = []
var _bounds: AABB = AABB()
var _has_bounds: bool = false

func clear() -> void:
	_chunks.clear()
	_bounds = AABB()
	_has_bounds = false

func is_empty() -> bool:
	return _chunks.is_empty()

func chunk_count() -> int:
	return _chunks.size()

func rebuild(room_root: Node) -> void:
	clear()
	if room_root == null or not is_instance_valid(room_root) or not room_root.is_inside_tree():
		return
	var stack: Array[Node] = [room_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport or n is GPUParticles3D or n is CPUParticles3D:
			continue
		if n is Node3D and not (n as Node3D).visible:
			continue
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.is_inside_tree() and mi.is_visible_in_tree() and mi.mesh != null and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				if not _should_skip_mesh(mi):
					_ingest_mesh(mi)
		for ch: Node in n.get_children():
			stack.append(ch)

func _should_skip_mesh(mi: MeshInstance3D) -> bool:
	var nlow := mi.name.to_lower()
	if nlow == "stageground" or nlow == "studiogroundplane" or nlow == "studiogrid":
		return true
	var mat := _primary_material(mi)
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		if bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA or bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			return true
		if bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and bm.no_depth_test:
			return true
	elif mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader != null:
			var code := sm.shader.code
			if code.contains("depth_draw_never") and code.contains("blend_mix"):
				return true
			if code.contains("skip_vertex_transform"):
				return true
	return false

static func _primary_material(mi: MeshInstance3D) -> Material:
	if mi.material_override != null:
		return mi.material_override
	if mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var surf_ov := mi.get_surface_override_material(0)
		if surf_ov != null:
			return surf_ov
		return mi.mesh.surface_get_material(0)
	return null

func _ingest_mesh(mi: MeshInstance3D) -> void:
	var faces := mi.mesh.get_faces()
	var vcount := faces.size()
	if vcount < 3:
		return
	var xf := mi.global_transform
	var world_tris := PackedVector3Array()
	world_tris.resize(vcount)
	for i: int in vcount:
		world_tris[i] = xf * faces[i]

	var tri_total := vcount / 3
	if tri_total <= CHUNK_TRIS:
		_push_chunk(world_tris)
		return

	var step := CHUNK_TRIS * 3
	var start := 0
	while start < vcount:
		var end_i := mini(start + step, vcount)
		end_i -= (end_i - start) % 3
		if end_i > start:
			_push_chunk(world_tris.slice(start, end_i))
		start += step

func _push_chunk(tris: PackedVector3Array) -> void:
	if tris.size() < 3:
		return
	var mn := tris[0]
	var mx := tris[0]
	for i: int in range(1, tris.size()):
		var p := tris[i]
		mn = Vector3(minf(mn.x, p.x), minf(mn.y, p.y), minf(mn.z, p.z))
		mx = Vector3(maxf(mx.x, p.x), maxf(mx.y, p.y), maxf(mx.z, p.z))
	var pad := Vector3(0.02, 0.02, 0.02)
	var box := AABB(mn - pad, (mx - mn) + pad * 2.0)
	_chunks.append({"box": box, "tris": tris})
	_bounds = _bounds.merge(box) if _has_bounds else box
	_has_bounds = true

func sweep_orbit_distance(
	target: Vector3,
	desired_pos: Vector3,
	cam_right: Vector3,
	cam_up: Vector3,
	bend: Dictionary = {}
) -> float:
	var delta := desired_pos - target
	var full_dist := delta.length()
	if _chunks.is_empty() or full_dist <= MIN_SLIDE_DIST:
		return full_dist

	var use_bend := bool(bend.get("enabled", false)) and float(bend.get("amount", 0.0)) > 0.0005
	var bend_origin: Vector3 = bend.get("origin", Vector3.ZERO)
	var bend_fwd: Vector3 = bend.get("forward", Vector3.FORWARD)
	var bend_amount := float(bend.get("amount", 0.0))
	var log_radius := maxf(float(bend.get("log_radius", 11.5)), 1.0)
	var flat_radius := maxf(float(bend.get("flat_radius", 3.0)), 0.0)

	var offsets: Array[Vector3] = [
		Vector3.ZERO,
		cam_right * CONE_RIGHT,
		-cam_right * CONE_RIGHT,
		cam_up * CONE_UP,
		-cam_up * CONE_UP,
	]

	var best_t := 1.0
	for off: Vector3 in offsets:
		var t_hit := _cast_ray_bundle(
			target,
			desired_pos + off,
			full_dist,
			best_t,
			use_bend,
			bend_origin,
			bend_fwd,
			bend_amount,
			log_radius,
			flat_radius
		)
		if t_hit < best_t:
			best_t = t_hit

	if best_t >= 0.9999:
		return full_dist
	var hit_dist := full_dist * best_t
	return clampf(hit_dist - WALL_CLEARANCE, minf(MIN_SLIDE_DIST, full_dist), full_dist)

func _cast_ray_bundle(
	a: Vector3,
	b: Vector3,
	full_dist: float,
	max_t: float,
	use_bend: bool,
	bend_origin: Vector3,
	bend_fwd: Vector3,
	bend_amount: float,
	log_radius: float,
	flat_radius: float
) -> float:
	var min_t := clampf(MIN_VALID_HIT / maxf(full_dist, 0.001), 0.0, max_t)
	if not use_bend:
		var seg_end := a.lerp(b, max_t)
		var u := _intersect_segment(a, seg_end, min_t / maxf(max_t, 0.0001))
		return u * max_t if u < 1.0 else max_t

	var segs := clampi(int(ceil(full_dist * max_t / 3.2)), 2, 10)
	var prev_t := 0.0
	var prev_u := _unbend_point(a, bend_origin, bend_fwd, bend_amount, log_radius, flat_radius)
	for i: int in range(1, segs + 1):
		var cur_t := max_t * (float(i) / float(segs))
		var cur_u := _unbend_point(a.lerp(b, cur_t), bend_origin, bend_fwd, bend_amount, log_radius, flat_radius)
		var local_min := 0.0
		if cur_t <= min_t:
			prev_t = cur_t
			prev_u = cur_u
			continue
		if prev_t < min_t:
			local_min = (min_t - prev_t) / maxf(cur_t - prev_t, 0.0001)
		var hit_u := _intersect_segment(prev_u, cur_u, local_min)
		if hit_u < 1.0:
			return lerpf(prev_t, cur_t, hit_u)
		prev_t = cur_t
		prev_u = cur_u
	return max_t

static func _unbend_point(
	p: Vector3,
	origin: Vector3,
	fwd3: Vector3,
	amount: float,
	log_radius: float,
	flat_radius: float
) -> Vector3:
	var fwd := Vector2(fwd3.x, fwd3.z)
	var flen := fwd.length()
	fwd = fwd / flen if flen > 0.0001 else Vector2(0.0, -1.0)
	var right := Vector2(-fwd.y, fwd.x)
	var rel := Vector2(p.x - origin.x, p.z - origin.z)
	var depth := rel.dot(fwd)
	var dist := absf(depth)
	if dist <= flat_radius + 0.0001:
		return p
	var side := rel.dot(right)
	var dir := fwd if depth > 0.0 else -fwd
	var radius := log_radius / maxf(amount, 0.0005)
	var dx := dist - flat_radius
	var dy := (p.y - origin.y) + radius
	var r_eff := sqrt(dx * dx + dy * dy)
	var theta := clampf(atan2(dx, dy), 0.0, 3.0)
	var dist_unbent := flat_radius + theta * radius
	var xz := Vector2(origin.x, origin.z) + right * side + dir * dist_unbent
	return Vector3(xz.x, origin.y + (r_eff - radius), xz.y)

func _intersect_segment(p0: Vector3, p1: Vector3, min_u: float) -> float:
	var seg := p1 - p0
	var seg_len_sq := seg.length_squared()
	if seg_len_sq < 1e-10:
		return 1.0
	var seg_box := AABB(
		Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z)),
		Vector3(absf(seg.x), absf(seg.y), absf(seg.z))
	)
	if not _has_bounds or not _bounds.intersects(seg_box):
		return 1.0

	var best_u := 1.0
	for ch: Dictionary in _chunks:
		var box: AABB = ch["box"]
		if not box.intersects(seg_box):
			continue
		if not _segment_hits_aabb(p0, seg, box, best_u):
			continue
		var tris: PackedVector3Array = ch["tris"]
		var n := tris.size()
		var i := 0
		while i + 2 < n:
			var hit_u := _ray_triangle(p0, seg, tris[i], tris[i + 1], tris[i + 2], min_u, best_u)
			if hit_u < best_u:
				best_u = hit_u
			i += 3
	return best_u

static func _segment_hits_aabb(p0: Vector3, seg: Vector3, box: AABB, max_u: float) -> bool:
	var tmin := 0.0
	var tmax := max_u
	for axis: int in 3:
		var o := p0[axis]
		var d := seg[axis]
		var bmin := box.position[axis]
		var bmax := box.end[axis]
		if absf(d) < 1e-8:
			if o < bmin or o > bmax:
				return false
		else:
			var inv_d := 1.0 / d
			var t1 := (bmin - o) * inv_d
			var t2 := (bmax - o) * inv_d
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return false
	return tmax >= 0.0 and tmin <= max_u

static func _ray_triangle(
	orig: Vector3,
	dir: Vector3,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	min_u: float,
	max_u: float
) -> float:
	var e1 := v1 - v0
	var e2 := v2 - v0
	var pvec := dir.cross(e2)
	var det := e1.dot(pvec)
	if absf(det) < 1e-7:
		return max_u
	var inv_det := 1.0 / det
	var tvec := orig - v0
	var u := tvec.dot(pvec) * inv_det
	if u < 0.0 or u > 1.0:
		return max_u
	var qvec := tvec.cross(e1)
	var v := dir.dot(qvec) * inv_det
	if v < 0.0 or u + v > 1.0:
		return max_u
	var t := e2.dot(qvec) * inv_det
	if t >= min_u and t < max_u:
		return t
	return max_u
