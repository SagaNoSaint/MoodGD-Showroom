class_name PreviewStage
extends Node

signal camera_changed(state: Dictionary)
signal environment_changed(state: Dictionary)
signal showroom_changed(state: Dictionary)
signal simulation_changed(state: Dictionary)
signal asset_transform_changed(state: Dictionary)
signal turntable_spin_changed(state: Dictionary)

var viewport: SubViewport
var _world_root_3d: Node3D
var _showroom_mount: Node3D
var _asset_mount_3d: Node3D
var _asset_transform_3d: Node3D
var _overlay_root_3d: Node3D
var _studio_env_node: WorldEnvironment
var _studio_env: Environment
var _studio_sky: Sky
var _studio_sky_mat: ProceduralSkyMaterial
var _key_light: DirectionalLight3D
var _fill_light: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _ground_mesh: MeshInstance3D
var _ground_mat: StandardMaterial3D
var _grid_mesh: MeshInstance3D
var _bbox_mesh: MeshInstance3D
var _collision_overlay_root: Node3D
var _camera_3d: Camera3D
var _pixel_effect: CompositorEffect
var _frame_waits_for_size := false
var _frame_wait_path := "."
var _pixel_compositor: Compositor
var _outline_effect: CompositorEffect
var _lens_layer: CanvasLayer
var _lens_rect: ColorRect
var _lens_mat: ShaderMaterial
var _lens_palette_tex: Dictionary = {}
var _ca_layer: CanvasLayer
var _ca_rect: ColorRect
var _ca_mat: ShaderMaterial

var _world_root_2d: Node2D
var _backdrop_2d: Polygon2D
var _asset_mount_2d: Node2D
var _asset_transform_2d: Node2D
var _control_holder: Control
var _camera_2d: Camera2D

var _active_instance: Node = null
var _is_2d_mode: bool = false
var _asset_has_own_env: bool = false
var _asset_world_envs: Array[WorldEnvironment] = []
var _asset_dir_lights: Array[DirectionalLight3D] = []
var _measured_aabb: AABB = AABB(Vector3(-0.75, 0.0, -0.75), Vector3(1.5, 1.5, 1.5))
var _framing_aabb: AABB = AABB(Vector3(-0.75, 0.0, -0.75), Vector3(1.5, 1.5, 1.5))
var _room_aabb: AABB = AABB(Vector3(-0.75, 0.0, -0.75), Vector3(1.5, 1.5, 1.5))
var _room_framing_aabb: AABB = AABB(Vector3(-0.75, 0.0, -0.75), Vector3(1.5, 1.5, 1.5))
var _bounds_estimated: bool = true
var _bounds_source: String = "geometry"
var _ignored_shader_boxes: int = 0
var _asset_cam_hint: Dictionary = {}
var _hint_eye_dir_mount: Vector3 = Vector3.ZERO
var _mount_serial: int = 0
var _settle_reframe_ok: bool = false
static var _rx_vertex_write: RegEx = null

var _orbit_yaw: float = 0.62
var _orbit_pitch: float = 0.36
var _orbit_distance: float = 4.2
var _effective_distance: float = 4.2
var _wall_safe_distance: float = 4.2
var _camera_noclip: bool = false
var _orbit_target: Vector3 = Vector3(0.0, 0.6, 0.0)
var _cam_ortho: bool = false
var _cam_fov: float = 45.0
var _cam2d_offset: Vector2 = Vector2.ZERO
var _cam2d_zoom: float = 1.0
var _iso_lock: bool = false
var _iso_yaw_goal: float = 0.0
var _iso_drag: float = 0.0
var _room_collider: RoomCameraCollider = RoomCameraCollider.new()

const ISO_YAW := PI * 0.25
const ISO_PITCH := PI / 6.0
const ISO_MARGIN := 1.5
const ISO_STEP_DRAG_PX := 70.0
const ISO_TURN_SPEED := PI * 3.2
const ORTHO_SIZE_PER_DISTANCE := 0.72

var _env_preset: String = "studio"
var _ambient_energy: float = 0.55
var _sun_energy: float = 1.35
var _sun_pitch_deg: float = -42.0
var _sun_yaw_deg: float = 38.0
var _exposure: float = 1.0
var _shadows_enabled: bool = true
var _single_key_light: bool = false
var _bloom_enabled: bool = true
var _bg_color: Color = Color(0.078, 0.078, 0.078, 1.0)
var _show_grid: bool = true
var _show_ground: bool = true
var _show_bbox: bool = false
var _show_wireframe: bool = false
var _show_collision: bool = false
var _show_scene_ui: bool = true
var _pixel_size: int = 1
var _chromatic_aberration: float = 0.0
var _lens_outline: bool = false
var _lens_color: String = "off"
var _lens_palette: String = "pixel_clean"
var _lens_dither: bool = false
var _lens_crt: bool = false

const LENS_COLOR_MODES: Array[String] = ["off", "palette", "15bit"]

var _showroom_id: String = "none"
var _showroom_name: String = "Studio Grid"
var _showroom_path: String = ""
var _showroom_instance: Node = null
var _showroom_asset_slot: Node3D = null
var _showroom_has_env: bool = false
var _showroom_still_mode: bool = false
var _showroom_still_time: float = 0.0
var _room_fade_adapter: WorldBendAdapter = null

var _sim_paused: bool = false
var _sim_speed: float = 1.0
var _rigid_body_initial_freeze: Dictionary = {}

const TURNTABLE_SPEEDS := {"slow": 15.0, "normal": 36.0, "fast": 90.0}
var _turntable_spin_enabled: bool = false
var _turntable_spin_speed: String = "normal"
var _turntable_spin_capture_hold: bool = false
var _turntable_spin_base_pos: Vector3 = Vector3.ZERO
var _turntable_spin_base_rot: Vector3 = Vector3.ZERO
var _turntable_spin_pivot: Vector3 = Vector3.ZERO
var _turntable_spin_angle: float = 0.0

func _ready() -> void:
	_build_stage()

func _process(delta: float) -> void:
	if _iso_lock and not is_equal_approx(_orbit_yaw, _iso_yaw_goal):
		_orbit_yaw = move_toward(_orbit_yaw, _iso_yaw_goal, ISO_TURN_SPEED * delta)
		_apply_camera_transform()
	elif not _is_2d_mode and absf(_effective_distance - _wall_safe_distance) > 0.001:
		var t := 1.0 - exp(-14.0 * minf(delta, 0.05))
		_effective_distance = lerpf(_effective_distance, _wall_safe_distance, t)
		if absf(_effective_distance - _wall_safe_distance) < 0.004:
			_effective_distance = _wall_safe_distance
		_update_camera_node_pose()
	if _turntable_spin_enabled and not _turntable_spin_capture_hold and not _showroom_still_mode and _active_instance != null and is_instance_valid(_active_instance) and not _is_2d_mode:
		var deg_s := float(TURNTABLE_SPEEDS.get(_turntable_spin_speed, 36.0))
		_turntable_spin_angle = fposmod(_turntable_spin_angle + deg_s * minf(delta, 0.05), 360.0)
		_asset_transform_3d.rotation_degrees = Vector3(_turntable_spin_base_rot.x, wrapf(_turntable_spin_base_rot.y + _turntable_spin_angle, -180.0, 180.0), _turntable_spin_base_rot.z)
		_asset_transform_3d.position = TurntableService.spin_position(_turntable_spin_base_pos, _turntable_spin_pivot, _turntable_spin_angle)
	_sync_asset_mount_transform()
	if _showroom_instance != null and is_instance_valid(_showroom_instance):
		if _showroom_instance.has_method("set_viewport_size"):
			_showroom_instance.call("set_viewport_size", viewport.size)
		if _showroom_instance.has_method("advance_showroom"):
			_showroom_instance.call("advance_showroom", delta, _showroom_still_mode, _showroom_still_time)
		if _showroom_instance.has_method("update_from_camera") and not _is_2d_mode:
			_showroom_instance.call("update_from_camera", _camera_3d, _orbit_target, _effective_distance)
		if not _is_2d_mode and not (_showroom_instance is Miniature25DRig) and _room_fade_adapter != null:
			_room_fade_adapter.sync_wrapped_uniforms()
			_push_room_camera_fade()

func _build_stage() -> void:
	_room_fade_adapter = WorldBendAdapter.new()
	_room_fade_adapter.camera_fade_enabled = true
	_room_fade_adapter.cull_margin = 0.0
	viewport = SubViewport.new()
	viewport.name = "PreviewSubViewport"
	viewport.own_world_3d = true
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.size_changed.connect(_on_viewport_size_changed)
	viewport.size = Vector2i(760, 560)
	add_child(viewport)

	_world_root_3d = Node3D.new()
	_world_root_3d.name = "WorldRoot3D"
	viewport.add_child(_world_root_3d)

	_studio_sky_mat = ProceduralSkyMaterial.new()
	_studio_sky = Sky.new()
	_studio_sky.sky_material = _studio_sky_mat
	_studio_sky.radiance_size = Sky.RADIANCE_SIZE_256
	_studio_env = Environment.new()
	_studio_env.sky = _studio_sky
	_studio_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_studio_env.ssao_enabled = false
	_studio_env.glow_enabled = true
	_studio_env.glow_intensity = 0.35
	_studio_env.glow_bloom = 0.08
	_studio_env_node = WorldEnvironment.new()
	_studio_env_node.name = "StudioWorldEnvironment"
	_studio_env_node.environment = _studio_env
	_world_root_3d.add_child(_studio_env_node)

	_key_light = DirectionalLight3D.new()
	_key_light.name = "StudioKeyLight"
	_key_light.shadow_enabled = true
	_key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_key_light.directional_shadow_max_distance = 60.0
	_world_root_3d.add_child(_key_light)

	_fill_light = DirectionalLight3D.new()
	_fill_light.name = "StudioFillLight"
	_fill_light.shadow_enabled = false
	_fill_light.light_specular = 0.0
	_fill_light.rotation_degrees = Vector3(-24.0, -130.0, 0.0)
	_world_root_3d.add_child(_fill_light)

	_rim_light = DirectionalLight3D.new()
	_rim_light.name = "StudioRimLight"
	_rim_light.shadow_enabled = false
	_rim_light.light_specular = 0.0
	_rim_light.rotation_degrees = Vector3(-18.0, 145.0, 0.0)
	_world_root_3d.add_child(_rim_light)

	var ground_plane := PlaneMesh.new()
	ground_plane.size = Vector2(60.0, 60.0)
	_ground_mat = StandardMaterial3D.new()
	_ground_mat.albedo_color = Color(0.11, 0.12, 0.145, 1.0)
	_ground_mat.roughness = 0.92
	_ground_mat.metallic = 0.02
	_ground_mesh = MeshInstance3D.new()
	_ground_mesh.name = "StudioGroundPlane"
	_ground_mesh.mesh = ground_plane
	_ground_mesh.material_override = _ground_mat
	_ground_mesh.position = Vector3(0.0, -0.004, 0.0)
	_ground_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root_3d.add_child(_ground_mesh)

	var grid_plane := PlaneMesh.new()
	grid_plane.size = Vector2(60.0, 60.0)
	var grid_shader: Shader = load("res://_studio/backend/shaders/studio_grid.gdshader")
	var grid_mat := ShaderMaterial.new()
	grid_mat.shader = grid_shader
	_grid_mesh = MeshInstance3D.new()
	_grid_mesh.name = "StudioGrid"
	_grid_mesh.mesh = grid_plane
	_grid_mesh.material_override = grid_mat
	_grid_mesh.position = Vector3(0.0, 0.001, 0.0)
	_grid_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root_3d.add_child(_grid_mesh)

	_showroom_mount = Node3D.new()
	_showroom_mount.name = "ShowroomMount"
	_world_root_3d.add_child(_showroom_mount)

	_asset_mount_3d = Node3D.new()
	_asset_mount_3d.name = "AssetMount3D"
	_world_root_3d.add_child(_asset_mount_3d)

	_asset_transform_3d = Node3D.new()
	_asset_transform_3d.name = "AssetTransform3D"
	_asset_mount_3d.add_child(_asset_transform_3d)

	_overlay_root_3d = Node3D.new()
	_overlay_root_3d.name = "OverlayRoot3D"
	_world_root_3d.add_child(_overlay_root_3d)

	_bbox_mesh = MeshInstance3D.new()
	_bbox_mesh.name = "BoundsWireframe"
	_bbox_mesh.visible = false
	_bbox_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay_root_3d.add_child(_bbox_mesh)

	_collision_overlay_root = Node3D.new()
	_collision_overlay_root.name = "CollisionOverlay"
	_collision_overlay_root.visible = false
	_overlay_root_3d.add_child(_collision_overlay_root)

	_camera_3d = Camera3D.new()
	_camera_3d.name = "StudioCamera3D"
	_camera_3d.current = true
	_camera_3d.near = 0.05
	_camera_3d.far = 500.0
	_world_root_3d.add_child(_camera_3d)
	_pixel_effect = preload("res://_studio/backend/pixel_pass_effect.gd").new()
	_outline_effect = preload("res://_studio/backend/lens_outline_effect.gd").new()
	_pixel_compositor = Compositor.new()
	_pixel_compositor.compositor_effects = [_outline_effect, _pixel_effect]
	_build_image_lens()

	_world_root_2d = Node2D.new()
	_world_root_2d.name = "WorldRoot2D"
	_world_root_2d.visible = false
	viewport.add_child(_world_root_2d)

	_backdrop_2d = Polygon2D.new()
	_backdrop_2d.name = "Backdrop2D"
	_backdrop_2d.color = Color(0.085, 0.095, 0.12, 1.0)
	_backdrop_2d.polygon = PackedVector2Array([
		Vector2(-4000.0, -4000.0),
		Vector2(4000.0, -4000.0),
		Vector2(4000.0, 4000.0),
		Vector2(-4000.0, 4000.0),
	])
	_world_root_2d.add_child(_backdrop_2d)

	_asset_mount_2d = Node2D.new()
	_asset_mount_2d.name = "AssetMount2D"
	_world_root_2d.add_child(_asset_mount_2d)

	_asset_transform_2d = Node2D.new()
	_asset_transform_2d.name = "AssetTransform2D"
	_asset_mount_2d.add_child(_asset_transform_2d)

	_camera_2d = Camera2D.new()
	_camera_2d.name = "StudioCamera2D"
	_camera_2d.enabled = false
	_world_root_2d.add_child(_camera_2d)

	apply_environment_preset("studio")
	_apply_camera_transform()

func get_viewport_node() -> SubViewport:
	return viewport

func get_active_instance() -> Node:
	return _active_instance if (_active_instance != null and is_instance_valid(_active_instance)) else null

func is_2d_mode() -> bool:
	return _is_2d_mode

func has_asset_own_environment() -> bool:
	return _asset_has_own_env

func get_measured_bounds() -> Dictionary:
	return {
		"position": StudioContracts.variant_to_json(_measured_aabb.position),
		"size": StudioContracts.variant_to_json(_measured_aabb.size),
		"center": StudioContracts.variant_to_json(_measured_aabb.get_center()),
		"estimated": _bounds_estimated,
		"source": _bounds_source,
		"ignored_shader_boxes": _ignored_shader_boxes,
	}

func mount_asset(instance: Node, metadata: Dictionary = {}, auto_frame: bool = true) -> void:
	clear_asset()
	_active_instance = instance
	_is_2d_mode = _detect_is_2d(instance, metadata)
	_world_root_3d.visible = not _is_2d_mode
	_world_root_2d.visible = _is_2d_mode
	_camera_3d.current = not _is_2d_mode
	_camera_2d.enabled = _is_2d_mode
	_rigid_body_initial_freeze.clear()

	if _is_2d_mode:
		if instance is Control:
			var ctrl := instance as Control
			_control_holder = Control.new()
			_control_holder.name = "ControlHolder"
			_control_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_control_holder.size = Vector2(viewport.size)
			_asset_transform_2d.add_child(_control_holder)
			_control_holder.add_child(ctrl)
		else:
			_asset_transform_2d.add_child(instance)
		_camera_2d.make_current()
	else:
		_sync_asset_mount_transform()
		_asset_transform_3d.add_child(instance)
		_camera_3d.current = true
		_discover_asset_lighting(instance)
		_asset_cam_hint = _capture_asset_camera_hint(instance)
		_disable_asset_cameras(instance)
	_set_showroom_canvas_visible(not _is_2d_mode)
	_apply_asset_canvas_visible()

	_snapshot_rigid_bodies(instance)
	var preview_meta: Dictionary = metadata.get("preview", {}) if metadata.get("preview") is Dictionary else {}
	var requested_env := str(preview_meta.get("environment", "studio" if _env_preset == "asset" else _env_preset))
	if requested_env == "asset" and not _asset_has_own_env:
		requested_env = "studio"
	if _showroom_instance == null:
		apply_environment_preset(requested_env)
	else:
		_apply_environment_state()

	set_simulation_paused(false)
	set_simulation_speed(1.0)
	recompute_bounds()
	if _showroom_instance != null and is_instance_valid(_showroom_instance) and not _is_2d_mode:
		if _showroom_instance.has_method("attach_asset"):
			_showroom_instance.call("attach_asset", _active_instance)
	_sync_showroom_to_asset()
	_rebuild_collision_overlay()
	_anchor_turntable_spin()
	asset_transform_changed.emit(get_asset_transform())
	_mount_serial += 1
	_frame_mounted_asset(auto_frame)
	_settle_reframe_ok = true
	if not _is_2d_mode:
		_settle_after_mount(_mount_serial, auto_frame)

func _frame_mounted_asset(auto_frame: bool) -> void:
	if _iso_lock and not _is_2d_mode:
		apply_isometric_view()
		return
	if _bounds_source == "asset_camera" and _hint_eye_dir_mount.length_squared() > 0.0001:
		_orbit_pitch = clampf(asin(clampf(_hint_eye_dir_mount.y, -1.0, 1.0)), -1.52, 1.52)
		_orbit_yaw = atan2(_hint_eye_dir_mount.x, _hint_eye_dir_mount.z)
	if has_reference_camera_view() and not _is_2d_mode:
		if _should_use_reference_view_for_active_asset():
			return_to_reference_view()
		else:
			var ref_pose: Dictionary = _showroom_instance.call("get_reference_camera_pose")
			_cam_fov = clampf(float(ref_pose.get("fov", 30.0)), 15.0, 110.0)
			_orbit_pitch = clampf(deg_to_rad(float(ref_pose.get("pitch_deg", 32.0))), -1.52, 1.52)
			_orbit_yaw = deg_to_rad(float(ref_pose.get("yaw_deg", 29.0)))
			frame_asset(".")
	elif auto_frame:
		frame_asset()

func _settle_after_mount(serial: int, auto_frame: bool) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if serial != _mount_serial or _active_instance == null or not is_instance_valid(_active_instance):
		return
	_discover_asset_lighting(_active_instance)
	_apply_environment_state()
	if _asset_cam_hint.is_empty():
		return
	var cam := instance_from_id(int(_asset_cam_hint.get("camera_id", 0))) as Camera3D
	if cam == null or not is_instance_valid(cam) or not (_active_instance is Node3D):
		return
	var old_hint := _asset_cam_hint
	_asset_cam_hint = _read_camera_hint(cam, _active_instance as Node3D)
	if _asset_cam_hint.is_empty() or _same_camera_hint(old_hint, _asset_cam_hint):
		return
	recompute_bounds()
	if _bounds_source == "asset_camera":
		_sync_showroom_to_asset()
		if _settle_reframe_ok:
			_frame_mounted_asset(auto_frame)

static func _same_camera_hint(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return a.is_empty() == b.is_empty()
	return (a["target"] as Vector3).distance_to(b["target"]) < 0.001 and absf(float(a["radius"]) - float(b["radius"])) < 0.001 and (a["eye_dir"] as Vector3).distance_to(b["eye_dir"]) < 0.001

func _capture_asset_camera_hint(root_node: Node) -> Dictionary:
	if not (root_node is Node3D):
		return {}
	var chosen: Camera3D = null
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is Camera3D:
			var c := n as Camera3D
			if chosen == null or (c.current and not chosen.current):
				chosen = c
		for ch: Node in n.get_children(true):
			stack.append(ch)
	if chosen == null:
		return {}
	return _read_camera_hint(chosen, root_node as Node3D)

func _read_camera_hint(cam: Camera3D, root3: Node3D) -> Dictionary:
	var to_local := root3.global_transform.affine_inverse()
	var eye := to_local * cam.global_position
	var fwd := (to_local.basis * -cam.global_transform.basis.z).normalized()
	var target := Vector3.ZERO
	var dist := 0.0
	var t_prop: Variant = cam.get("target")
	if t_prop is Vector3:
		target = t_prop
		dist = eye.distance_to(target)
		var d_prop: Variant = cam.get("distance")
		if (d_prop is float or d_prop is int) and float(d_prop) > 0.0 and dist < float(d_prop) * 0.25:
			dist = float(d_prop)
	else:
		dist = maxf((-eye).dot(fwd), 1.0)
		target = eye + fwd * dist
	var eye_dir := (eye - target).normalized() if eye.distance_to(target) > 0.01 else -fwd
	var radius := 0.0
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		radius = cam.size * 0.5
	else:
		radius = dist * sin(deg_to_rad(clampf(cam.fov, 5.0, 150.0) * 0.5)) / 0.96
	if radius < 0.01:
		return {}
	return {"camera_id": cam.get_instance_id(), "target": target, "eye_dir": eye_dir, "radius": radius}

func _geometry_shaped_on_gpu(gi: GeometryInstance3D) -> bool:
	var mats: Array[Material] = []
	var mesh: Mesh = null
	if gi.material_override != null:
		mats.append(gi.material_override)
	if gi is MeshInstance3D:
		var mi := gi as MeshInstance3D
		mesh = mi.mesh
		if mesh != null:
			for si: int in mesh.get_surface_count():
				var sm := mi.get_surface_override_material(si)
				if sm == null:
					sm = mesh.surface_get_material(si)
				if sm != null:
					mats.append(sm)
	elif gi is MultiMeshInstance3D:
		var mm := (gi as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null:
			mesh = mm.mesh
			for si2: int in mesh.get_surface_count():
				var sm2 := mesh.surface_get_material(si2)
				if sm2 != null:
					mats.append(sm2)
	if _rx_vertex_write == null:
		_rx_vertex_write = RegEx.new()
		_rx_vertex_write.compile("\\bVERTEX\\s*[-+*/]?=(?!=)")
	var has_shader := false
	for m_raw: Material in mats:
		var m: Material = m_raw.get_meta("_wb_source", m_raw) as Material
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			has_shader = true
			if _rx_vertex_write.search((m as ShaderMaterial).shader.code) != null:
				return true
	if not has_shader:
		return false
	var culling_box := gi.custom_aabb.size.length_squared() > 0.0001
	if mesh is ArrayMesh and (mesh as ArrayMesh).custom_aabb.size.length_squared() > 0.0001:
		culling_box = true
	return culling_box

func clear_asset() -> void:
	Engine.time_scale = 1.0
	_sim_paused = false
	_sim_speed = 1.0
	_mount_serial += 1
	_asset_cam_hint = {}
	_hint_eye_dir_mount = Vector3.ZERO
	_asset_world_envs.clear()
	_asset_dir_lights.clear()
	_asset_has_own_env = false
	_rigid_body_initial_freeze.clear()
	if _showroom_instance != null and is_instance_valid(_showroom_instance) and _showroom_instance.has_method("detach_asset"):
		_showroom_instance.call("detach_asset")
	if _active_instance != null and is_instance_valid(_active_instance):
		var par := _active_instance.get_parent()
		if par != null:
			par.remove_child(_active_instance)
		_active_instance.free()
	for child: Node in _asset_transform_3d.get_children():
		_asset_transform_3d.remove_child(child)
		child.free()
	for child2: Node in _asset_transform_2d.get_children():
		_asset_transform_2d.remove_child(child2)
		child2.free()
	_asset_transform_3d.transform = Transform3D.IDENTITY
	_asset_transform_2d.position = Vector2.ZERO
	_asset_transform_2d.rotation = 0.0
	_asset_transform_2d.scale = Vector2.ONE
	_clear_collision_overlay()
	_active_instance = null
	_control_holder = null
	_is_2d_mode = false
	_world_root_3d.visible = true
	_world_root_2d.visible = false
	_set_showroom_canvas_visible(true)
	_camera_3d.current = true
	_camera_2d.enabled = false
	_bbox_mesh.visible = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_apply_environment_state()
	simulation_changed.emit(get_simulation_state())
	asset_transform_changed.emit(get_asset_transform())

func gizmo_projection() -> PackedVector2Array:
	if not is_instance_valid(_active_instance):
		return []
	if _is_2d_mode:
		var canvas := _asset_mount_2d.get_global_transform_with_canvas()
		return [_asset_transform_2d.get_global_transform_with_canvas().origin, canvas.x, canvas.y, Vector2.ZERO]
	var pivot := _asset_transform_3d.global_position
	if _camera_3d.is_position_behind(pivot):
		return []
	var view := _camera_3d.get_camera_transform()
	var local := view.affine_inverse() * pivot
	var center := _camera_3d.unproject_position(pivot)
	var result := PackedVector2Array([center])
	for i in 3:
		var direction := view.basis.inverse() * _asset_mount_3d.global_basis[i]
		if _camera_3d.projection == Camera3D.PROJECTION_PERSPECTIVE:
			direction -= local * (direction.z / local.z)
		direction.z = 0.0
		result.append(_camera_3d.unproject_position(pivot + view.basis * direction) - center)
	return result

func get_asset_transform() -> Dictionary:
	if _is_2d_mode and _asset_transform_2d != null:
		var p2 := _asset_transform_2d.position
		var s2 := _asset_transform_2d.scale
		var u2 := (s2.x + s2.y) * 0.5
		return {
			"is_2d": true,
			"position": StudioContracts.variant_to_json(Vector3(p2.x, p2.y, 0.0)),
			"rotation_degrees": StudioContracts.variant_to_json(Vector3(0.0, 0.0, _asset_transform_2d.rotation_degrees)),
			"scale": StudioContracts.variant_to_json(Vector3(s2.x, s2.y, 1.0)),
			"uniform_scale": u2,
		}
	var pos := _asset_transform_3d.position if _asset_transform_3d != null else Vector3.ZERO
	var rot := _asset_transform_3d.rotation_degrees if _asset_transform_3d != null else Vector3.ZERO
	var scl := _asset_transform_3d.scale if _asset_transform_3d != null else Vector3.ONE
	var uni := (scl.x + scl.y + scl.z) / 3.0
	return {
		"is_2d": false,
		"position": StudioContracts.variant_to_json(pos),
		"rotation_degrees": StudioContracts.variant_to_json(rot),
		"scale": StudioContracts.variant_to_json(scl),
		"uniform_scale": uni,
	}

func set_asset_transform(params: Dictionary) -> Dictionary:
	if _is_2d_mode:
		if params.has("position") and (params["position"] is Vector3 or params["position"] is Dictionary or params["position"] is Array):
			var pv: Vector3 = StudioContracts.json_to_variant(params["position"], TYPE_VECTOR3)
			_asset_transform_2d.position = Vector2(pv.x, pv.y)
		if params.has("rotation_degrees") and (params["rotation_degrees"] is Vector3 or params["rotation_degrees"] is Dictionary or params["rotation_degrees"] is Array):
			var rv: Vector3 = StudioContracts.json_to_variant(params["rotation_degrees"], TYPE_VECTOR3)
			_asset_transform_2d.rotation_degrees = rv.z
		if params.has("uniform_scale"):
			var us_p := StudioContracts.try_parse_float(params["uniform_scale"])
			if bool(us_p["ok"]):
				var us := clampf(float(us_p["value"]), 0.01, 100.0)
				_asset_transform_2d.scale = Vector2(us, us)
		elif params.has("scale") and (params["scale"] is Vector3 or params["scale"] is Dictionary or params["scale"] is Array):
			var sv: Vector3 = StudioContracts.json_to_variant(params["scale"], TYPE_VECTOR3)
			_asset_transform_2d.scale = Vector2(clampf(sv.x, 0.01, 100.0), clampf(sv.y, 0.01, 100.0))
	else:
		if params.has("position") and (params["position"] is Vector3 or params["position"] is Dictionary or params["position"] is Array):
			_asset_transform_3d.position = StudioContracts.json_to_variant(params["position"], TYPE_VECTOR3)
		if params.has("rotation_degrees") and (params["rotation_degrees"] is Vector3 or params["rotation_degrees"] is Dictionary or params["rotation_degrees"] is Array):
			_asset_transform_3d.rotation_degrees = StudioContracts.json_to_variant(params["rotation_degrees"], TYPE_VECTOR3)
		if params.has("uniform_scale"):
			var us3_p := StudioContracts.try_parse_float(params["uniform_scale"])
			if bool(us3_p["ok"]):
				var us3 := clampf(float(us3_p["value"]), 0.01, 100.0)
				_asset_transform_3d.scale = Vector3(us3, us3, us3)
		elif params.has("scale") and (params["scale"] is Vector3 or params["scale"] is Dictionary or params["scale"] is Array):
			var sv3: Vector3 = StudioContracts.json_to_variant(params["scale"], TYPE_VECTOR3)
			_asset_transform_3d.scale = Vector3(
				clampf(sv3.x, 0.01, 100.0),
				clampf(sv3.y, 0.01, 100.0),
				clampf(sv3.z, 0.01, 100.0)
			)
		recompute_bounds()
		_rebuild_collision_overlay()
	if not _turntable_spin_capture_hold:
		_anchor_turntable_spin()
	var state := get_asset_transform()
	asset_transform_changed.emit(state)
	return state

func reset_asset_transform() -> Dictionary:
	_asset_transform_3d.transform = Transform3D.IDENTITY
	_asset_transform_2d.position = Vector2.ZERO
	_asset_transform_2d.rotation = 0.0
	_asset_transform_2d.scale = Vector2.ONE
	if not _is_2d_mode:
		recompute_bounds()
		_rebuild_collision_overlay()
	_anchor_turntable_spin()
	var state := get_asset_transform()
	asset_transform_changed.emit(state)
	return state

func drop_asset_to_floor() -> Dictionary:
	if _is_2d_mode or _active_instance == null:
		return get_asset_transform()
	recompute_bounds()
	var min_y := _framing_aabb.position.y
	_asset_transform_3d.position.y -= min_y
	recompute_bounds()
	_rebuild_collision_overlay()
	_anchor_turntable_spin()
	var state := get_asset_transform()
	asset_transform_changed.emit(state)
	return state

func center_asset_xz() -> Dictionary:
	if _is_2d_mode or _active_instance == null:
		return get_asset_transform()
	recompute_bounds()
	var c := _framing_aabb.get_center()
	_asset_transform_3d.position.x -= c.x
	_asset_transform_3d.position.z -= c.z
	recompute_bounds()
	_rebuild_collision_overlay()
	_anchor_turntable_spin()
	var state := get_asset_transform()
	asset_transform_changed.emit(state)
	return state

func get_turntable_spin_state() -> Dictionary:
	return {
		"enabled": _turntable_spin_enabled,
		"speed": _turntable_spin_speed,
		"deg_per_sec": float(TURNTABLE_SPEEDS.get(_turntable_spin_speed, 36.0)),
	}

func set_turntable_spin(params: Dictionary) -> Dictionary:
	var was_enabled := _turntable_spin_enabled
	if params.has("speed"):
		var sp := str(params["speed"]).strip_edges().to_lower()
		if TURNTABLE_SPEEDS.has(sp):
			_turntable_spin_speed = sp
	if params.has("enabled"):
		_turntable_spin_enabled = bool(params["enabled"])
	if _turntable_spin_enabled and not was_enabled:
		_anchor_turntable_spin()
	elif not _turntable_spin_enabled and was_enabled and not _is_2d_mode and _active_instance != null:
		recompute_bounds()
		_rebuild_collision_overlay()
		asset_transform_changed.emit(get_asset_transform())
	var st := get_turntable_spin_state()
	turntable_spin_changed.emit(st)
	return st

func set_turntable_capture_active(active: bool) -> void:
	_turntable_spin_capture_hold = active
	if not active:
		_anchor_turntable_spin()

func _anchor_turntable_spin() -> void:
	if _asset_transform_3d == null:
		return
	_turntable_spin_base_pos = _asset_transform_3d.position
	_turntable_spin_base_rot = _asset_transform_3d.rotation_degrees
	_turntable_spin_pivot = framing_center()
	_turntable_spin_angle = 0.0

func get_showroom_instance() -> Node:
	return _showroom_instance if (_showroom_instance != null and is_instance_valid(_showroom_instance)) else null

func is_asset_mounted_at_showroom_slot() -> bool:
	if _active_instance == null or not is_instance_valid(_active_instance) or _is_2d_mode:
		return false
	if _showroom_asset_slot == null or not is_instance_valid(_showroom_asset_slot):
		return false
	return _active_instance.get_parent() == _asset_transform_3d and _asset_mount_3d.global_transform.origin.distance_to(_showroom_asset_slot.global_transform.origin) < 0.001

func _sync_asset_mount_transform() -> void:
	if _asset_mount_3d == null:
		return
	if _showroom_asset_slot != null and is_instance_valid(_showroom_asset_slot) and _showroom_asset_slot != _asset_mount_3d:
		_asset_mount_3d.global_transform = _showroom_asset_slot.global_transform
	else:
		_asset_mount_3d.transform = Transform3D.IDENTITY

func _should_use_reference_view_for_active_asset() -> bool:
	if _bounds_source == "asset_camera":
		return false
	if _active_instance == null or _bounds_estimated:
		return true
	return _framing_aabb.size.length() >= 4.5

func get_showroom_state() -> Dictionary:
	return {
		"id": _showroom_id,
		"name": _showroom_name,
		"path": _showroom_path,
		"active": _showroom_instance != null and is_instance_valid(_showroom_instance),
		"has_own_env": _showroom_has_env,
		"has_asset_slot": _showroom_asset_slot != null and is_instance_valid(_showroom_asset_slot),
		"has_reference_view": has_reference_camera_view(),
		"bend_stats": _showroom_instance.call("get_bend_stats") if (_showroom_instance != null and is_instance_valid(_showroom_instance) and _showroom_instance.has_method("get_bend_stats")) else {},
	}

func has_reference_camera_view() -> bool:
	return _showroom_instance != null and is_instance_valid(_showroom_instance) and _showroom_instance.has_method("get_reference_camera_pose")

func return_to_reference_view() -> Dictionary:
	if has_reference_camera_view():
		var pose: Dictionary = _showroom_instance.call("get_reference_camera_pose")
		return set_camera_params(pose)
	frame_asset(".")
	return get_camera_state()

func set_still_time(t: float) -> void:
	_showroom_still_mode = not is_nan(t)
	_showroom_still_time = 0.0 if is_nan(t) else t
	if _showroom_instance != null and is_instance_valid(_showroom_instance) and _showroom_instance.has_method("advance_showroom"):
		_showroom_instance.call("advance_showroom", 0.0, _showroom_still_mode, _showroom_still_time)

func set_showroom(id_or_path: String) -> Dictionary:
	var key := id_or_path.strip_edges()
	var key_low := key.to_lower()
	if key.is_empty() or key_low == "none" or key_low == "studio" or key_low == "plain":
		_clear_showroom()
		_apply_environment_state()
		showroom_changed.emit(get_showroom_state())
		return {"ok": true, "showroom": get_showroom_state()}

	var scene_path := ""
	var chosen_id := "custom"
	var chosen_name := ""
	if StudioContracts.BUILTIN_SHOWROOMS.has(key_low):
		chosen_id = key_low
		scene_path = str(StudioContracts.BUILTIN_SHOWROOMS[key_low])
		match key_low:
			"trophy": chosen_name = "Trophy"
			"warehouse": chosen_name = "Warehouse Hall"
			"holo": chosen_name = "Holo Space"
			_: chosen_name = StudioContracts.humanize_name(key_low)
	else:
		scene_path = StudioContracts.normalize_path(key)
		chosen_id = StudioContracts.sanitize_id(scene_path.get_file().get_basename())
		chosen_name = StudioContracts.humanize_name(scene_path.get_file().get_basename())

	if not scene_path.begins_with("res://") and not FileAccess.file_exists(scene_path):
		return {"ok": false, "error": "Showroom .tscn file not found: %s" % scene_path}

	var cache_mode := ResourceLoader.CACHE_MODE_REUSE if scene_path.begins_with("res://") else ResourceLoader.CACHE_MODE_IGNORE_DEEP
	var res := ResourceLoader.load(scene_path, "", cache_mode)
	if not (res is PackedScene) or not (res as PackedScene).can_instantiate():
		return {"ok": false, "error": "Failed to load showroom PackedScene: %s" % scene_path}
	var inst := (res as PackedScene).instantiate()
	if inst == null:
		return {"ok": false, "error": "Showroom scene instantiation returned null: %s" % scene_path}
	if not (inst is Node3D):
		var cls := inst.get_class()
		inst.free()
		return {"ok": false, "error": "Showroom root must be a Node3D (got %s): %s" % [cls, scene_path]}

	_clear_showroom()
	_showroom_instance = inst
	_showroom_mount.add_child(inst)
	_showroom_id = chosen_id
	_showroom_path = scene_path
	if inst.has_meta("moodgd_room") and inst.get_meta("moodgd_room") is Dictionary:
		var sm: Dictionary = inst.get_meta("moodgd_room")
		if str(sm.get("name", "")) != "":
			chosen_name = str(sm["name"])
	_showroom_name = chosen_name

	var slot := inst.find_child("AssetSlot", true, false)
	if slot is Node3D:
		_showroom_asset_slot = slot as Node3D
	elif inst is Node3D:
		_showroom_asset_slot = inst as Node3D
	else:
		_showroom_asset_slot = _asset_mount_3d

	_showroom_has_env = _has_world_env(inst)
	_disable_asset_cameras(inst)
	_sync_asset_mount_transform()

	if _active_instance != null and is_instance_valid(_active_instance) and not _is_2d_mode:
		if _showroom_instance.has_method("attach_asset"):
			_showroom_instance.call("attach_asset", _active_instance)

	_set_showroom_canvas_visible(not _is_2d_mode)
	_apply_asset_canvas_visible()
	if _showroom_instance.has_method("set_viewport_size"):
		_showroom_instance.call("set_viewport_size", viewport.size)
	if _showroom_instance.has_method("advance_showroom"):
		_showroom_instance.call("advance_showroom", 0.0, _showroom_still_mode, _showroom_still_time)

	recompute_bounds()
	_sync_showroom_to_asset()
	if _room_fade_adapter != null:
		if _showroom_instance is Miniature25DRig:
			_room_fade_adapter.restore_all()
		else:
			_room_fade_adapter.adapt_subtree(_showroom_instance)
			_room_fade_adapter.push_parameters(Vector3.ZERO, Vector3.FORWARD, Vector3(0.0, 16.0, 3.0))
			_push_room_camera_fade()
	_apply_environment_state()
	if _iso_lock and not _is_2d_mode:
		apply_isometric_view()
	elif has_reference_camera_view() and not _is_2d_mode:
		if _should_use_reference_view_for_active_asset():
			return_to_reference_view()
		else:
			var ref_pose: Dictionary = _showroom_instance.call("get_reference_camera_pose")
			_cam_fov = clampf(float(ref_pose.get("fov", 30.0)), 15.0, 110.0)
			_orbit_pitch = clampf(deg_to_rad(float(ref_pose.get("pitch_deg", 32.0))), -1.52, 1.52)
			_orbit_yaw = deg_to_rad(float(ref_pose.get("yaw_deg", 29.0)))
			frame_asset(".")
	else:
		_cam_fov = 45.0
		if _active_instance != null and not _is_2d_mode:
			frame_asset(".")
		else:
			_apply_camera_transform()
	showroom_changed.emit(get_showroom_state())
	return {"ok": true, "showroom": get_showroom_state()}

func _clear_showroom() -> void:
	_room_collider.clear()
	if _room_fade_adapter != null:
		_room_fade_adapter.restore_all()
	if _showroom_instance != null and is_instance_valid(_showroom_instance) and _showroom_instance.has_method("detach_asset"):
		_showroom_instance.call("detach_asset")
	for ch: Node in _showroom_mount.get_children():
		_showroom_mount.remove_child(ch)
		ch.free()
	_showroom_instance = null
	_showroom_asset_slot = null
	_showroom_has_env = false
	_showroom_id = "none"
	_showroom_name = "Studio Grid"
	_showroom_path = ""
	_cam_fov = 45.0
	_sync_asset_mount_transform()
	if _camera_3d != null:
		_camera_3d.attributes = null
	_apply_camera_transform()

func rebuild_room_collider() -> void:
	if _showroom_instance != null and is_instance_valid(_showroom_instance):
		_room_collider.rebuild(_showroom_instance)
	else:
		_room_collider.clear()
	_apply_camera_transform(true)

func _sync_showroom_to_asset() -> void:
	if _showroom_instance == null or not is_instance_valid(_showroom_instance):
		_room_collider.clear()
		if _camera_3d != null:
			_camera_3d.attributes = null
		return
	var center := _room_aabb.get_center()
	var radius := maxf(_room_aabb.size.length() * 0.5, 0.55)
	var ground_y := minf(_room_aabb.position.y, 0.0)
	if _showroom_instance.has_method("configure_for_asset"):
		_showroom_instance.call("configure_for_asset", center, radius, ground_y, _shadows_enabled)
	_room_collider.rebuild(_showroom_instance)
	if _camera_3d != null:
		if _showroom_instance.has_method("get_camera_attributes"):
			_camera_3d.attributes = _showroom_instance.call("get_camera_attributes", radius)
		else:
			_camera_3d.attributes = null

func _has_world_env(root_node: Node) -> bool:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is WorldEnvironment and (n as WorldEnvironment).environment != null:
			return true
		for ch: Node in n.get_children():
			stack.append(ch)
	return false

func _set_showroom_canvas_visible(vis: bool) -> void:
	if _showroom_instance == null or not is_instance_valid(_showroom_instance):
		return
	var stack: Array[Node] = [_showroom_instance]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasLayer:
			(n as CanvasLayer).visible = vis
		for ch: Node in n.get_children():
			stack.append(ch)

func _apply_asset_canvas_visible() -> void:
	if _active_instance == null or not is_instance_valid(_active_instance):
		return
	var stack: Array[Node] = [_active_instance]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is CanvasLayer:
			(n as CanvasLayer).visible = _show_scene_ui
		for ch: Node in n.get_children(true):
			stack.append(ch)

func _is_transparent_billboard_mesh(gi: GeometryInstance3D) -> bool:
	var mat: Material = gi.material_override
	if mat == null and gi is MeshInstance3D:
		var mi := gi as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			mat = mi.get_surface_override_material(0)
			if mat == null:
				mat = mi.mesh.surface_get_material(0)
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader != null:
			var code := sm.shader.code
			if code.contains("depth_draw_never") and code.contains("blend_mix"):
				return true
	return false

func recompute_bounds() -> void:
	_measure_bounds()
	if _asset_transform_3d == null or _asset_transform_3d.transform.is_equal_approx(Transform3D.IDENTITY):
		_room_aabb = _measured_aabb
		_room_framing_aabb = _framing_aabb

func _measure_bounds() -> void:
	if _active_instance == null or _is_2d_mode:
		_measured_aabb = AABB(Vector3(-0.75, 0.0, -0.75), Vector3(1.5, 1.5, 1.5))
		_framing_aabb = _measured_aabb
		_bounds_estimated = true
		_bounds_source = "geometry"
		_ignored_shader_boxes = 0
		_rebuild_bbox_mesh()
		return
	var found := false
	var combined := AABB()
	var boxes: Array[Dictionary] = []
	var inv_root := _asset_mount_3d.global_transform.affine_inverse()
	var stack: Array[Node] = [_active_instance]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is GeometryInstance3D and not (n is GPUParticles3D or n is CPUParticles3D):
			var gi := n as GeometryInstance3D
			if gi.is_visible_in_tree() and gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				var local_box := gi.custom_aabb if gi.custom_aabb.size.length_squared() > 0.0001 else gi.get_aabb()
				if local_box.size.length_squared() > 0.00001:
					var rel_xf := inv_root * gi.global_transform
					var world_box := _transform_aabb(rel_xf, local_box)
					combined = combined.merge(world_box) if found else world_box
					found = true
					var span_xz := maxf(world_box.size.x, world_box.size.z)
					boxes.append({
						"box": world_box,
						"is_flat_floor": world_box.size.y < 0.25 and span_xz >= 6.0 and (span_xz / maxf(world_box.size.y, 0.001)) >= 20.0,
						"is_soft_fx": _is_transparent_billboard_mesh(gi),
						"span_xz": span_xz,
						"span_max": maxf(span_xz, world_box.size.y),
						"gpu_shaped": _geometry_shaped_on_gpu(gi),
					})
		for ch: Node in n.get_children(true):
			stack.append(ch)
	_bounds_source = "geometry"
	_ignored_shader_boxes = 0
	_hint_eye_dir_mount = Vector3.ZERO
	if found and not _asset_cam_hint.is_empty() and _active_instance is Node3D:
		var rel := inv_root * (_active_instance as Node3D).global_transform
		var sc := rel.basis.get_scale()
		var r := float(_asset_cam_hint["radius"]) * (absf(sc.x) + absf(sc.y) + absf(sc.z)) / 3.0
		var ignored := 0
		for rec_g: Dictionary in boxes:
			if bool(rec_g["gpu_shaped"]) and float(rec_g["span_max"]) > r * 8.0:
				ignored += 1
		if ignored > 0:
			var half := r / sqrt(3.0)
			var c := rel * (_asset_cam_hint["target"] as Vector3)
			var cam_box := AABB(c - Vector3(half, half, half), Vector3(half, half, half) * 2.0)
			_measured_aabb = cam_box
			_framing_aabb = cam_box
			_bounds_estimated = true
			_bounds_source = "asset_camera"
			_ignored_shader_boxes = ignored
			_hint_eye_dir_mount = (rel.basis * (_asset_cam_hint["eye_dir"] as Vector3)).normalized()
			_rebuild_bbox_mesh()
			return
	if not found:
		var fallback := AABB()
		var fallback_found := false
		var pstack: Array[Node] = [_active_instance]
		while not pstack.is_empty():
			var pn: Node = pstack.pop_back()
			if pn is SubViewport:
				continue
			if pn is GPUParticles3D:
				var gp := pn as GPUParticles3D
				var pb := _transform_aabb(inv_root * gp.global_transform, gp.visibility_aabb)
				fallback = fallback.merge(pb) if fallback_found else pb
				fallback_found = true
			elif pn is Node3D and pn != _active_instance:
				var p3 := (inv_root * (pn as Node3D).global_transform).origin
				var tiny := AABB(p3 - Vector3(0.5, 0.5, 0.5), Vector3(1.0, 1.0, 1.0))
				fallback = fallback.merge(tiny) if fallback_found else tiny
				fallback_found = true
			for ch2: Node in pn.get_children(true):
				pstack.append(ch2)
		if fallback_found:
			_measured_aabb = fallback
			_framing_aabb = fallback
			_bounds_estimated = true
		else:
			_measured_aabb = AABB(Vector3(-1.0, 0.0, -1.0), Vector3(2.0, 2.0, 2.0))
			_framing_aabb = _measured_aabb
			_bounds_estimated = true
	else:
		_measured_aabb = combined
		_framing_aabb = _compute_framing_aabb(boxes, combined)
		_bounds_estimated = false
	_rebuild_bbox_mesh()

func _compute_framing_aabb(boxes: Array[Dictionary], fallback: AABB) -> AABB:
	var solid_found := false
	var solid_box := AABB()
	var non_floor_found := false
	var non_floor_box := AABB()
	var max_floor_span := 0.0
	for rec: Dictionary in boxes:
		var b: AABB = rec["box"]
		if bool(rec["is_flat_floor"]):
			max_floor_span = maxf(max_floor_span, float(rec["span_xz"]))
			continue
		non_floor_box = non_floor_box.merge(b) if non_floor_found else b
		non_floor_found = true
		if not bool(rec["is_soft_fx"]):
			solid_box = solid_box.merge(b) if solid_found else b
			solid_found = true
	var chosen := fallback
	if non_floor_found and max_floor_span >= maxf(maxf(non_floor_box.size.x, non_floor_box.size.z), 0.1) * 3.0:
		chosen = non_floor_box
	if solid_found:
		var solid_span := maxf(solid_box.size.x, maxf(solid_box.size.y, solid_box.size.z))
		var chosen_span := maxf(chosen.size.x, maxf(chosen.size.y, chosen.size.z))
		if chosen_span > solid_span * 1.35:
			var merged_top := maxf(solid_box.end.y, minf(chosen.end.y, solid_box.end.y + solid_span * 0.65))
			var tightened := AABB(solid_box.position, Vector3(solid_box.size.x, maxf(merged_top - solid_box.position.y, solid_box.size.y), solid_box.size.z))
			chosen = tightened
	return chosen

func frame_asset(node_path: String = ".") -> void:
	if _is_2d_mode:
		if _fills_preview():
			_cam2d_offset = Vector2(viewport.size) * 0.5
			_cam2d_zoom = 1.0
			_apply_camera_transform()
			return
		var rect := _measure_2d_bounds()
		_cam2d_offset = rect.get_center()
		var vp_size := Vector2(viewport.size)
		if vp_size.x < 10.0:
			vp_size = Vector2(760.0, 560.0)
		var sx := (vp_size.x * 0.78) / maxf(rect.size.x, 32.0)
		var sy := (vp_size.y * 0.78) / maxf(rect.size.y, 32.0)
		_cam2d_zoom = clampf(minf(sx, sy), 0.15, 8.0)
		_apply_camera_transform()
		return
	if _iso_lock and (node_path == "" or node_path == "."):
		apply_isometric_view()
		return
	recompute_bounds()
	_frame_waits_for_size = viewport.size.y < 10
	_frame_wait_path = node_path
	var target_box := _framing_aabb
	if _active_instance != null and node_path != "" and node_path != ".":
		var sub := _active_instance.get_node_or_null(NodePath(node_path))
		if sub != null:
			var sub_box := _measure_subtree_aabb(sub)
			if sub_box.size.length_squared() > 0.00001:
				target_box = sub_box
	var center := target_box.get_center()
	var radius := maxf(target_box.size.length() * 0.5, 0.08)
	_orbit_target = center
	var half_fov := deg_to_rad(clampf(_cam_fov, 15.0, 110.0) * 0.5)
	_orbit_distance = clampf((radius / maxf(sin(half_fov), 0.15)) * 0.96, 0.22, 220.0)
	_ground_mesh.position.y = minf(_room_framing_aabb.position.y, 0.0) - 0.004
	_grid_mesh.position.y = minf(_room_framing_aabb.position.y, 0.0) + 0.001
	_sync_showroom_to_asset()
	_apply_camera_transform()

func _measure_subtree_aabb(sub_root: Node) -> AABB:
	var found := false
	var combined := AABB()
	var inv_root := _asset_mount_3d.global_transform.affine_inverse()
	var stack: Array[Node] = [sub_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is GeometryInstance3D and not (n is GPUParticles3D or n is CPUParticles3D):
			var gi := n as GeometryInstance3D
			if gi.is_visible_in_tree() and gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				var local_box := gi.custom_aabb if gi.custom_aabb.size.length_squared() > 0.0001 else gi.get_aabb()
				if local_box.size.length_squared() > 0.00001:
					var world_box := _transform_aabb(inv_root * gi.global_transform, local_box)
					combined = combined.merge(world_box) if found else world_box
					found = true
		for ch: Node in n.get_children(true):
			stack.append(ch)
	return combined if found else AABB()

func set_camera_view(view_name: String) -> void:
	match view_name.to_lower():
		"front":
			_orbit_yaw = 0.0
			_orbit_pitch = 0.0
		"back":
			_orbit_yaw = PI
			_orbit_pitch = 0.0
		"left":
			_orbit_yaw = -PI * 0.5
			_orbit_pitch = 0.0
		"right":
			_orbit_yaw = PI * 0.5
			_orbit_pitch = 0.0
		"top":
			_orbit_yaw = 0.0
			_orbit_pitch = 1.48
		"bottom":
			_orbit_yaw = 0.0
			_orbit_pitch = -1.48
		_:
			_orbit_yaw = 0.62
			_orbit_pitch = 0.36
	_apply_camera_transform()

func framing_center() -> Vector3:
	return _framing_aabb.get_center()

func is_isometric_view() -> bool:
	return _iso_lock

func apply_isometric_view() -> void:
	if _is_2d_mode:
		return
	recompute_bounds()
	_frame_waits_for_size = false
	_settle_reframe_ok = false
	var quarter := PI * 0.5
	_orbit_yaw = roundf((_orbit_yaw - ISO_YAW) / quarter) * quarter + ISO_YAW
	_iso_yaw_goal = _orbit_yaw
	_iso_drag = 0.0
	_orbit_pitch = ISO_PITCH
	_orbit_target = _framing_aabb.get_center()
	_cam_ortho = true
	_iso_lock = true
	_orbit_distance = _iso_fit_distance()
	_sync_showroom_to_asset()
	_apply_camera_transform()

func _iso_fit_distance() -> float:
	var basis := Basis.from_euler(Vector3(-_orbit_pitch, _iso_yaw_goal, 0.0))
	var center := _framing_aabb.get_center()
	var half_w := 0.0
	var half_h := 0.0
	for i: int in 8:
		var rel := _framing_aabb.get_endpoint(i) - center
		half_w = maxf(half_w, absf(rel.dot(basis.x)))
		half_h = maxf(half_h, absf(rel.dot(basis.y)))
	var vp := Vector2(viewport.size) if viewport != null and viewport.size.y > 10 else Vector2(1280.0, 720.0)
	var ortho_size := maxf(half_h * 2.0, half_w * 2.0 * vp.y / maxf(vp.x, 1.0)) * ISO_MARGIN
	return clampf(maxf(ortho_size, 0.4) / ORTHO_SIZE_PER_DISTANCE, 0.25, 250.0)

func apply_standard_view() -> void:
	_iso_lock = false
	_cam_ortho = false
	_cam_fov = 45.0
	_orbit_yaw = 0.62
	_orbit_pitch = 0.36
	_frame_mounted_asset(true)
	_apply_camera_transform()

func _step_iso_yaw(dx: float) -> void:
	_iso_drag += dx
	if absf(_iso_drag) >= ISO_STEP_DRAG_PX:
		_iso_yaw_goal -= signf(_iso_drag) * PI * 0.5
		_iso_drag = 0.0

func orbit_delta(dx: float, dy: float) -> void:
	if _is_2d_mode:
		_cam2d_offset -= Vector2(dx, dy) / maxf(_cam2d_zoom, 0.05)
		_apply_camera_transform()
		return
	if _iso_lock:
		_step_iso_yaw(dx)
		return
	_orbit_yaw -= dx * 0.0085
	_orbit_pitch = clampf(_orbit_pitch + dy * 0.0085, -1.52, 1.52)
	_apply_camera_transform(false)

func pan_delta(dx: float, dy: float) -> void:
	if _is_2d_mode:
		_cam2d_offset -= Vector2(dx, dy) / maxf(_cam2d_zoom, 0.05)
		_apply_camera_transform()
		return
	var basis := _camera_3d.global_transform.basis
	var scale := _effective_distance * 0.0018
	_orbit_target -= basis.x * (dx * scale)
	_orbit_target += basis.y * (dy * scale)
	_apply_camera_transform(false)

func zoom_step(factor: float) -> void:
	if _is_2d_mode:
		_cam2d_zoom = clampf(_cam2d_zoom * factor, 0.1, 16.0)
		_apply_camera_transform()
		return
	if factor > 1.0 and not _camera_noclip and not _cam_ortho and _effective_distance < _orbit_distance - 0.05:
		_orbit_distance = _effective_distance
	_orbit_distance = clampf(_orbit_distance / maxf(factor, 0.1), 0.18, 250.0)
	_apply_camera_transform(false)

func set_camera_noclip(enabled: bool) -> Dictionary:
	_camera_noclip = enabled
	_apply_camera_transform(true)
	return get_camera_state()

func set_camera_params(params: Dictionary) -> Dictionary:
	if params.has("distance") or params.has("target") or params.has("yaw_deg") or params.has("pitch_deg"):
		_frame_waits_for_size = false
		_settle_reframe_ok = false
	if params.has("view") or params.has("yaw_deg") or params.has("yaw") or params.has("pitch_deg") or params.has("pitch") or (params.has("orthographic") and not bool(params["orthographic"])):
		_iso_lock = false
	if params.has("noclip") and params["noclip"] is bool:
		_camera_noclip = bool(params["noclip"])
	if params.has("view") and params["view"] is String:
		set_camera_view(str(params["view"]))
	if params.has("yaw_deg"):
		var py := StudioContracts.try_parse_float(params["yaw_deg"])
		if bool(py["ok"]):
			_orbit_yaw = deg_to_rad(float(py["value"]))
	elif params.has("yaw"):
		var py2 := StudioContracts.try_parse_float(params["yaw"])
		if bool(py2["ok"]):
			_orbit_yaw = float(py2["value"])
	if params.has("pitch_deg"):
		var pp := StudioContracts.try_parse_float(params["pitch_deg"])
		if bool(pp["ok"]):
			_orbit_pitch = clampf(deg_to_rad(float(pp["value"])), -1.52, 1.52)
	elif params.has("pitch"):
		var pp2 := StudioContracts.try_parse_float(params["pitch"])
		if bool(pp2["ok"]):
			_orbit_pitch = clampf(float(pp2["value"]), -1.52, 1.52)
	if params.has("distance"):
		var pd := StudioContracts.try_parse_float(params["distance"])
		if bool(pd["ok"]):
			_orbit_distance = clampf(float(pd["value"]), 0.25, 250.0)
	if params.has("target") and (params["target"] is Vector3 or params["target"] is Dictionary or params["target"] is Array):
		_orbit_target = StudioContracts.json_to_variant(params["target"], TYPE_VECTOR3)
	if params.has("fov"):
		var pf := StudioContracts.try_parse_float(params["fov"])
		if bool(pf["ok"]):
			_cam_fov = clampf(float(pf["value"]), 15.0, 110.0)
	if params.has("orthographic") and params["orthographic"] is bool:
		_cam_ortho = bool(params["orthographic"])
	if params.has("zoom_2d"):
		var pz := StudioContracts.try_parse_float(params["zoom_2d"])
		if bool(pz["ok"]):
			_cam2d_zoom = clampf(float(pz["value"]), 0.1, 16.0)
	if params.has("offset_2d") and (params["offset_2d"] is Vector2 or params["offset_2d"] is Dictionary or params["offset_2d"] is Array):
		_cam2d_offset = StudioContracts.json_to_variant(params["offset_2d"], TYPE_VECTOR2)
	_apply_camera_transform(true)
	return get_camera_state()

func get_camera_state() -> Dictionary:
	return {
		"is_2d": _is_2d_mode,
		"yaw": _orbit_yaw,
		"yaw_deg": rad_to_deg(_orbit_yaw),
		"pitch": _orbit_pitch,
		"pitch_deg": rad_to_deg(_orbit_pitch),
		"distance": _orbit_distance,
		"effective_distance": _effective_distance,
		"noclip": _camera_noclip,
		"target": StudioContracts.variant_to_json(_orbit_target),
		"fov": _cam_fov,
		"orthographic": _cam_ortho,
		"preset": "isometric" if _iso_lock else "free",
		"zoom_2d": _cam2d_zoom,
		"offset_2d": StudioContracts.variant_to_json(_cam2d_offset),
		"viewport_px": [viewport.size.x if viewport != null else 0, viewport.size.y if viewport != null else 0],
	}

func _compute_safe_camera_distance(rot: Basis) -> float:
	if _camera_noclip or _cam_ortho or _is_2d_mode or _room_collider.is_empty():
		return _orbit_distance
	var desired_pos := _orbit_target + rot * Vector3(0.0, 0.0, _orbit_distance)
	var bend: Dictionary = {}
	if _showroom_instance != null and is_instance_valid(_showroom_instance) and _showroom_instance.has_method("get_bend_state"):
		var bs: Dictionary = _showroom_instance.call("get_bend_state")
		if bool(bs.get("enabled", false)) and float(bs.get("amount", 0.0)) > 0.0005:
			var fwd_ov: Vector3 = bs.get("forward_override", Vector3.ZERO)
			var flat_ov := Vector3(fwd_ov.x, 0.0, fwd_ov.z)
			var fwd := Vector3.FORWARD
			if flat_ov.length_squared() > 0.0001:
				fwd = flat_ov.normalized()
			else:
				var cam_fwd := -rot.z
				var flat_fwd := Vector3(cam_fwd.x, 0.0, cam_fwd.z)
				fwd = flat_fwd.normalized() if flat_fwd.length_squared() > 0.0001 else Vector3.FORWARD
			bend = {
				"enabled": true,
				"amount": float(bs.get("amount", 0.0)),
				"log_radius": float(bs.get("log_radius", 11.5)),
				"flat_radius": float(bs.get("flat_radius", 3.0)),
				"origin": Vector3(_orbit_target.x, float(bs.get("ground_height", 0.0)), _orbit_target.z),
				"forward": fwd,
			}
	return _room_collider.sweep_orbit_distance(_orbit_target, desired_pos, rot.x, rot.y, bend)

func _update_camera_node_pose() -> void:
	if _camera_3d == null:
		return
	var rot := Basis.from_euler(Vector3(-_orbit_pitch, _orbit_yaw, 0.0))
	var offset := rot * Vector3(0.0, 0.0, _effective_distance)
	_camera_3d.global_transform = Transform3D(rot, _orbit_target + offset)
	_camera_3d.fov = _cam_fov
	if _cam_ortho:
		_camera_3d.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera_3d.size = maxf(_orbit_distance * ORTHO_SIZE_PER_DISTANCE, 0.4)
	else:
		_camera_3d.projection = Camera3D.PROJECTION_PERSPECTIVE
	if _showroom_instance != null and is_instance_valid(_showroom_instance) and not _is_2d_mode:
		if _showroom_instance.has_method("update_from_camera"):
			_showroom_instance.call("update_from_camera", _camera_3d, _orbit_target, _effective_distance)
		if not (_showroom_instance is Miniature25DRig) and _room_fade_adapter != null:
			_push_room_camera_fade()

func _apply_camera_transform(snap_collision: bool = true) -> void:
	if _camera_3d == null:
		return
	var rot := Basis.from_euler(Vector3(-_orbit_pitch, _orbit_yaw, 0.0))
	_wall_safe_distance = _compute_safe_camera_distance(rot)
	if snap_collision or _wall_safe_distance < _effective_distance:
		_effective_distance = _wall_safe_distance
	_update_camera_node_pose()
	if _camera_2d != null:
		_camera_2d.position = _cam2d_offset
		_camera_2d.zoom = Vector2(_cam2d_zoom, _cam2d_zoom)
	camera_changed.emit(get_camera_state())

func _push_room_camera_fade() -> void:
	if _room_fade_adapter == null or _camera_3d == null:
		return
	var floor_y := minf(_room_framing_aabb.position.y, 0.0)
	_room_fade_adapter.push_camera_fade(_camera_3d.global_position, _orbit_target, floor_y, true)

func apply_environment_preset(preset: String) -> Dictionary:
	var p := preset.strip_edges().to_lower()
	if not StudioContracts.ENV_PRESETS.has(p):
		p = "studio"
	_env_preset = p
	match p:
		"studio":
			_bg_color = Color(0.078, 0.078, 0.078, 1.0)
			_ambient_energy = 0.60
			_sun_energy = 1.25
			_sun_pitch_deg = -44.0
			_sun_yaw_deg = 38.0
			_exposure = 1.0
			_shadows_enabled = true
			_ground_mat.albedo_color = Color(0.149, 0.149, 0.149, 1.0)
		"daylight":
			_bg_color = Color(0.42, 0.62, 0.85, 1.0)
			_ambient_energy = 0.85
			_sun_energy = 2.1
			_sun_pitch_deg = -50.0
			_sun_yaw_deg = 25.0
			_exposure = 1.05
			_shadows_enabled = true
			_ground_mat.albedo_color = Color(0.24, 0.25, 0.27, 1.0)
		"dark":
			_bg_color = Color(0.02, 0.02, 0.02, 1.0)
			_ambient_energy = 0.22
			_sun_energy = 0.85
			_sun_pitch_deg = -35.0
			_sun_yaw_deg = 52.0
			_exposure = 0.95
			_shadows_enabled = true
			_ground_mat.albedo_color = Color(0.055, 0.055, 0.055, 1.0)
		"hdri":
			_bg_color = Color(0.12, 0.12, 0.13, 1.0)
			_ambient_energy = 0.95
			_sun_energy = 1.55
			_sun_pitch_deg = -28.0
			_sun_yaw_deg = 62.0
			_exposure = 1.08
			_shadows_enabled = true
			_ground_mat.albedo_color = Color(0.14, 0.14, 0.15, 1.0)
		"unlit":
			_bg_color = Color(0.08, 0.08, 0.08, 1.0)
			_ambient_energy = 1.0
			_sun_energy = 0.0
			_exposure = 1.0
			_shadows_enabled = false
		"asset":
			pass
	_apply_environment_state()
	return get_environment_state()

func set_environment_params(params: Dictionary) -> Dictionary:
	if params.has("preset") and params["preset"] is String:
		apply_environment_preset(str(params["preset"]))
	if params.has("ambient_energy"):
		var pa := StudioContracts.try_parse_float(params["ambient_energy"])
		if bool(pa["ok"]):
			_ambient_energy = clampf(float(pa["value"]), 0.0, 4.0)
	if params.has("sun_energy"):
		var ps := StudioContracts.try_parse_float(params["sun_energy"])
		if bool(ps["ok"]):
			_sun_energy = clampf(float(ps["value"]), 0.0, 6.0)
	if params.has("sun_pitch_deg"):
		var psp := StudioContracts.try_parse_float(params["sun_pitch_deg"])
		if bool(psp["ok"]):
			_sun_pitch_deg = clampf(float(psp["value"]), -89.0, 10.0)
	if params.has("sun_yaw_deg"):
		var psy := StudioContracts.try_parse_float(params["sun_yaw_deg"])
		if bool(psy["ok"]):
			_sun_yaw_deg = float(psy["value"])
	if params.has("exposure"):
		var pe := StudioContracts.try_parse_float(params["exposure"])
		if bool(pe["ok"]):
			_exposure = clampf(float(pe["value"]), 0.1, 4.0)
	if params.has("shadows"):
		_shadows_enabled = bool(params["shadows"])
	if params.has("single_key_light"):
		_single_key_light = bool(params["single_key_light"])
	if params.has("bloom"):
		_bloom_enabled = bool(params["bloom"])
	if params.has("bg_color") and (params["bg_color"] is Color or params["bg_color"] is String or params["bg_color"] is Dictionary or params["bg_color"] is Array):
		_bg_color = StudioContracts.json_to_variant(params["bg_color"], TYPE_COLOR)
	if params.has("show_grid"):
		_show_grid = bool(params["show_grid"])
	if params.has("show_ground"):
		_show_ground = bool(params["show_ground"])
	if params.has("show_bbox"):
		_show_bbox = bool(params["show_bbox"])
	if params.has("show_wireframe"):
		_show_wireframe = bool(params["show_wireframe"])
	if params.has("show_collision"):
		_show_collision = bool(params["show_collision"])
	if params.has("show_scene_ui"):
		_show_scene_ui = bool(params["show_scene_ui"])
	if params.has("pixel_size"):
		_pixel_size = clampi(StudioContracts.safe_int(params["pixel_size"], _pixel_size), 1, 8)
	if params.has("chromatic_aberration"):
		var pca := StudioContracts.try_parse_float(params["chromatic_aberration"])
		if bool(pca["ok"]):
			_chromatic_aberration = clampf(float(pca["value"]), 0.0, 1.0)
	if params.has("lens_outline"):
		_lens_outline = bool(params["lens_outline"])
	if params.has("lens_color") and LENS_COLOR_MODES.has(str(params["lens_color"])):
		_lens_color = str(params["lens_color"])
	if params.has("lens_palette") and _lens_palette_tex.has(str(params["lens_palette"])):
		_lens_palette = str(params["lens_palette"])
	if params.has("lens_dither"):
		_lens_dither = bool(params["lens_dither"])
	if params.has("lens_crt"):
		_lens_crt = bool(params["lens_crt"])
	_apply_pixel_pass()
	_apply_environment_state()
	return get_environment_state()

func _fills_preview() -> bool:
	if not is_instance_valid(_control_holder) or not is_instance_valid(_active_instance) or not (_active_instance is Control):
		return false
	var ctrl := _active_instance as Control
	return ctrl.anchor_left == 0.0 and ctrl.anchor_top == 0.0 and ctrl.anchor_right == 1.0 and ctrl.anchor_bottom == 1.0

func _on_viewport_size_changed() -> void:
	if is_instance_valid(_control_holder):
		var old_center := _control_holder.size * 0.5
		_control_holder.size = Vector2(viewport.size)
		if _fills_preview():
			_cam2d_offset += _control_holder.size * 0.5 - old_center
			_apply_camera_transform()
	if viewport.size.y < 10:
		return
	if _frame_waits_for_size and _active_instance != null and is_instance_valid(_active_instance):
		_frame_waits_for_size = false
		frame_asset(_frame_wait_path)

func _apply_pixel_pass() -> void:
	if _pixel_effect == null or _camera_3d == null:
		return
	_pixel_effect.set("pixel_size", _pixel_size)
	_outline_effect.set("enabled", _lens_outline)
	_outline_effect.set("line_width", _pixel_size)
	_camera_3d.compositor = _pixel_compositor if (_pixel_size > 1 or _lens_outline) else null
	_apply_image_lens()

func _build_image_lens() -> void:
	for pal: Dictionary in LensPalettes.PALETTES:
		var cols: Array = pal["colors"]
		var rgb := Image.create_empty(cols.size(), 1, false, Image.FORMAT_RGBF)
		var lab := Image.create_empty(cols.size(), 1, false, Image.FORMAT_RGBF)
		for i: int in cols.size():
			var c := Color.html(str(cols[i]))
			rgb.set_pixel(i, 0, Color(c.r, c.g, c.b))
			var l := srgb_to_oklab(c)
			lab.set_pixel(i, 0, Color(l.x, l.y, l.z))
		_lens_palette_tex[str(pal["id"])] = {"rgb": ImageTexture.create_from_image(rgb), "lab": ImageTexture.create_from_image(lab), "size": cols.size()}
	_lens_mat = ShaderMaterial.new()
	_lens_mat.shader = preload("res://_studio/backend/shaders/lens_image.gdshader")
	_lens_layer = CanvasLayer.new()
	_lens_layer.name = "StudioImageLens"
	_lens_layer.layer = 0
	_lens_rect = ColorRect.new()
	_lens_rect.name = "LensRect"
	_lens_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lens_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lens_rect.material = _lens_mat
	_lens_layer.add_child(_lens_rect)
	_lens_layer.visible = false
	viewport.add_child(_lens_layer)

	_ca_mat = ShaderMaterial.new()
	_ca_mat.shader = preload("res://_studio/backend/shaders/chromatic_aberration.gdshader")
	_ca_layer = CanvasLayer.new()
	_ca_layer.name = "StudioChromaticAberration"
	_ca_layer.layer = 0
	_ca_rect = ColorRect.new()
	_ca_rect.name = "ChromaticAberrationRect"
	_ca_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ca_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ca_rect.material = _ca_mat
	_ca_layer.add_child(_ca_rect)
	_ca_layer.visible = false
	viewport.add_child(_ca_layer)

static func srgb_to_oklab(c: Color) -> Vector3:
	var lin := Vector3(c.srgb_to_linear().r, c.srgb_to_linear().g, c.srgb_to_linear().b)
	var l := 0.4122214708 * lin.x + 0.5363325363 * lin.y + 0.0514459929 * lin.z
	var m := 0.2119034982 * lin.x + 0.6806995451 * lin.y + 0.1073969566 * lin.z
	var s := 0.0883024619 * lin.x + 0.2817188376 * lin.y + 0.6299787005 * lin.z
	l = signf(l) * pow(absf(l), 1.0 / 3.0)
	m = signf(m) * pow(absf(m), 1.0 / 3.0)
	s = signf(s) * pow(absf(s), 1.0 / 3.0)
	return Vector3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)

func _apply_image_lens() -> void:
	if _lens_mat == null:
		return
	var mode := LENS_COLOR_MODES.find(_lens_color)
	_lens_layer.visible = mode > 0 or _lens_crt
	var pal: Dictionary = _lens_palette_tex.get(_lens_palette, {})
	_lens_mat.set_shader_parameter("color_mode", mode)
	_lens_mat.set_shader_parameter("dither", _lens_dither)
	_lens_mat.set_shader_parameter("block", _pixel_size)
	_lens_mat.set_shader_parameter("crt", _lens_crt)
	if not pal.is_empty():
		_lens_mat.set_shader_parameter("palette_rgb", pal["rgb"])
		_lens_mat.set_shader_parameter("palette_lab", pal["lab"])
		_lens_mat.set_shader_parameter("palette_size", int(pal["size"]))
	if _ca_mat != null and _ca_layer != null:
		_ca_layer.visible = _chromatic_aberration > 0.001
		_ca_mat.set_shader_parameter("strength", _chromatic_aberration)

func lens_palettes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pal: Dictionary in LensPalettes.PALETTES:
		out.append({"id": pal["id"], "name": pal["name"], "colors": (pal["colors"] as Array).size()})
	return out

func get_pixel_pass_effect() -> CompositorEffect:
	return _pixel_effect

func get_environment_state() -> Dictionary:
	return {
		"preset": _env_preset,
		"asset_has_own_env": _asset_has_own_env,
		"ambient_energy": _ambient_energy,
		"sun_energy": _sun_energy,
		"sun_pitch_deg": _sun_pitch_deg,
		"sun_yaw_deg": _sun_yaw_deg,
		"exposure": _exposure,
		"shadows": _shadows_enabled,
		"single_key_light": _single_key_light,
		"bloom": _bloom_enabled,
		"bg_color": StudioContracts.variant_to_json(_bg_color),
		"show_grid": _show_grid,
		"show_ground": _show_ground,
		"show_bbox": _show_bbox,
		"show_wireframe": _show_wireframe,
		"show_collision": _show_collision,
		"show_scene_ui": _show_scene_ui,
		"pixel_size": _pixel_size,
		"chromatic_aberration": _chromatic_aberration,
		"lens_outline": _lens_outline,
		"lens_color": _lens_color,
		"lens_palette": _lens_palette,
		"lens_dither": _lens_dither,
		"lens_crt": _lens_crt,
	}

func _apply_environment_state() -> void:
	if viewport == null:
		return
	var use_asset_env := (_env_preset == "asset") and _asset_has_own_env
	var has_showroom := _showroom_instance != null and is_instance_valid(_showroom_instance) and not _is_2d_mode
	var use_showroom_env := has_showroom and _showroom_has_env and not use_asset_env
	_studio_env_node.environment = null if (use_asset_env or use_showroom_env) else _studio_env
	_key_light.visible = not use_asset_env and not use_showroom_env and _env_preset != "unlit"
	_fill_light.visible = not use_asset_env and not use_showroom_env and _env_preset != "unlit" and not _single_key_light
	_rim_light.visible = not use_asset_env and not use_showroom_env and _env_preset != "unlit" and not _single_key_light

	for we: WorldEnvironment in _asset_world_envs:
		if not is_instance_valid(we):
			continue
		for prop: String in ["environment", "compositor", "camera_attributes"]:
			var key := "_studio_saved_" + prop
			if use_asset_env:
				if we.has_meta(key):
					we.set(prop, we.get_meta(key))
			elif we.get(prop) != null:
				we.set_meta(key, we.get(prop))
				we.set(prop, null)
	for dl: DirectionalLight3D in _asset_dir_lights:
		if is_instance_valid(dl):
			dl.visible = use_asset_env

	if _env_preset == "daylight":
		_studio_env.background_mode = Environment.BG_SKY
		_studio_sky_mat.sky_top_color = Color(0.24, 0.48, 0.84, 1.0)
		_studio_sky_mat.sky_horizon_color = Color(0.68, 0.78, 0.88, 1.0)
		_studio_sky_mat.ground_bottom_color = Color(0.18, 0.20, 0.22, 1.0)
		_studio_sky_mat.ground_horizon_color = Color(0.45, 0.50, 0.54, 1.0)
		_studio_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_key_light.light_color = Color(1.0, 0.96, 0.88, 1.0)
		_fill_light.light_energy = 0.35
		_rim_light.light_energy = 0.25
	elif _env_preset == "hdri":
		_studio_env.background_mode = Environment.BG_SKY
		_studio_sky_mat.sky_top_color = Color(0.12, 0.20, 0.36, 1.0)
		_studio_sky_mat.sky_horizon_color = Color(0.86, 0.56, 0.38, 1.0)
		_studio_sky_mat.ground_bottom_color = Color(0.08, 0.09, 0.12, 1.0)
		_studio_sky_mat.ground_horizon_color = Color(0.32, 0.26, 0.28, 1.0)
		_studio_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_key_light.light_color = Color(1.0, 0.88, 0.76, 1.0)
		_fill_light.light_energy = 0.42
		_rim_light.light_energy = 0.55
	else:
		_studio_env.background_mode = Environment.BG_COLOR
		_studio_env.background_color = _bg_color
		_studio_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_studio_env.ambient_light_color = Color(0.75, 0.80, 0.90, 1.0)
		_key_light.light_color = Color(1.0, 0.98, 0.95, 1.0)
		_fill_light.light_energy = 0.42 if _env_preset == "studio" else 0.18
		_rim_light.light_energy = 0.55 if _env_preset == "studio" else 0.35

	_studio_env.ambient_light_energy = _ambient_energy
	_studio_env.tonemap_exposure = _exposure
	_studio_env.glow_enabled = _bloom_enabled
	_key_light.light_energy = _sun_energy
	_key_light.shadow_enabled = _shadows_enabled
	_key_light.rotation_degrees = Vector3(_sun_pitch_deg, _sun_yaw_deg, 0.0)
	_backdrop_2d.color = _bg_color

	_ground_mesh.visible = _show_ground and not _is_2d_mode and not has_showroom
	_grid_mesh.visible = _show_grid and not _is_2d_mode and not has_showroom
	_bbox_mesh.visible = _show_bbox and _active_instance != null and not _is_2d_mode
	_collision_overlay_root.visible = _show_collision and _active_instance != null and not _is_2d_mode
	_apply_asset_canvas_visible()
	if has_showroom:
		_sync_showroom_to_asset()

	if _show_wireframe:
		viewport.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
	elif _env_preset == "unlit":
		viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	else:
		viewport.debug_draw = Viewport.DEBUG_DRAW_DISABLED

	environment_changed.emit(get_environment_state())

func set_simulation_paused(paused: bool) -> Dictionary:
	_sim_paused = paused
	if _active_instance != null and is_instance_valid(_active_instance):
		_active_instance.process_mode = Node.PROCESS_MODE_DISABLED if _sim_paused else Node.PROCESS_MODE_INHERIT
		_apply_pause_to_subtree(_active_instance, _sim_paused)
	Engine.time_scale = 1.0 if _sim_paused else _sim_speed
	simulation_changed.emit(get_simulation_state())
	return get_simulation_state()

func set_simulation_speed(speed: float) -> Dictionary:
	_sim_speed = clampf(speed, 0.05, 4.0)
	if not _sim_paused:
		Engine.time_scale = _sim_speed
	if _active_instance != null:
		_apply_speed_to_subtree(_active_instance, _sim_speed)
	simulation_changed.emit(get_simulation_state())
	return get_simulation_state()

func get_simulation_state() -> Dictionary:
	return {
		"paused": _sim_paused,
		"speed": _sim_speed,
		"has_asset": _active_instance != null,
	}

func capture_screenshot(abs_path: String, transparent: bool = false, crop_norm: Rect2 = Rect2()) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {"ok": false, "error": "Viewport screenshot requires GPU rendering (not available in --headless mode)."}
	var dir_p := abs_path.get_base_dir()
	if dir_p != "":
		DirAccess.make_dir_recursive_absolute(dir_p)
	var img: Image = null
	if transparent:
		img = await _capture_transparent_image()
	else:
		var tex := viewport.get_texture()
		if tex == null:
			return {"ok": false, "error": "Preview SubViewport texture unavailable."}
		img = tex.get_image()
	if img == null or img.is_empty():
		return {"ok": false, "error": "Captured image is empty."}
	if crop_norm.size.x > 0.0 and crop_norm.size.y > 0.0:
		var iw := img.get_width()
		var ih := img.get_height()
		var rx := clampi(int(roundf(crop_norm.position.x * float(iw))), 0, maxi(iw - 1, 0))
		var ry := clampi(int(roundf(crop_norm.position.y * float(ih))), 0, maxi(ih - 1, 0))
		var rw := clampi(int(roundf(crop_norm.size.x * float(iw))), 1, iw - rx)
		var rh := clampi(int(roundf(crop_norm.size.y * float(ih))), 1, ih - ry)
		img = img.get_region(Rect2i(rx, ry, rw, rh))
	var err := img.save_png(abs_path)
	if err != OK:
		return {"ok": false, "error": "Failed to save screenshot PNG (err %d)" % err}
	return {"ok": true, "path": abs_path, "width": img.get_width(), "height": img.get_height(), "transparent": transparent}

func _capture_transparent_image() -> Image:
	var prev_transparent := viewport.transparent_bg
	var prev_clear := RenderingServer.get_default_clear_color()
	var prev_ground := _ground_mesh.visible
	var prev_grid := _grid_mesh.visible
	var prev_backdrop_2d := _backdrop_2d.visible
	var prev_showroom_vis := _showroom_mount.visible
	var prev_studio_env := _studio_env_node.environment
	var prev_bg_mode := _studio_env.background_mode
	var prev_bg_color := _studio_env.background_color
	var prev_glow := _studio_env.glow_enabled
	var prev_key := _key_light.visible
	var prev_fill := _fill_light.visible
	var prev_rim := _rim_light.visible
	var prev_cam_attr := _camera_3d.attributes
	var saved_room_envs: Array[Dictionary] = []
	var saved_asset_envs: Array[Dictionary] = []

	RenderingServer.set_default_clear_color(Color(0.0, 0.0, 0.0, 0.0))
	viewport.transparent_bg = true
	if _lens_mat != null:
		_lens_mat.set_shader_parameter("keep_alpha", true)
	if _ca_mat != null:
		_ca_mat.set_shader_parameter("keep_alpha", true)
	if _is_2d_mode:
		_backdrop_2d.visible = false
	else:
		_ground_mesh.visible = false
		_grid_mesh.visible = false
		if _showroom_instance != null and is_instance_valid(_showroom_instance):
			_showroom_mount.visible = false
			_set_showroom_canvas_visible(false)
			var rstack: Array[Node] = [_showroom_instance]
			while not rstack.is_empty():
				var rn: Node = rstack.pop_back()
				if rn is SubViewport:
					continue
				if rn is WorldEnvironment:
					var rwe := rn as WorldEnvironment
					saved_room_envs.append({"node": rwe, "env": rwe.environment, "comp": rwe.compositor, "attr": rwe.camera_attributes})
					rwe.environment = null
					rwe.compositor = null
					rwe.camera_attributes = null
				for rch: Node in rn.get_children(true):
					rstack.append(rch)
			_camera_3d.attributes = null
			_studio_env_node.environment = _studio_env
			_key_light.visible = _env_preset != "unlit"
			_fill_light.visible = _env_preset != "unlit" and not _single_key_light
			_rim_light.visible = _env_preset != "unlit" and not _single_key_light
		_studio_env.background_mode = Environment.BG_CLEAR_COLOR
		_studio_env.background_color = Color(0.0, 0.0, 0.0, 0.0)
		_studio_env.glow_enabled = false
		if _env_preset == "asset" and _asset_has_own_env:
			for awe: WorldEnvironment in _asset_world_envs:
				if is_instance_valid(awe) and awe.environment != null:
					saved_asset_envs.append({"env": awe.environment, "mode": awe.environment.background_mode, "color": awe.environment.background_color})
					awe.environment.background_mode = Environment.BG_CLEAR_COLOR
					awe.environment.background_color = Color(0.0, 0.0, 0.0, 0.0)

	var tree := get_tree()
	if tree != null:
		await tree.process_frame
		await RenderingServer.frame_post_draw
		await tree.process_frame
		await RenderingServer.frame_post_draw

	var tex := viewport.get_texture()
	var img: Image = tex.get_image() if tex != null else null

	for rec_a: Dictionary in saved_asset_envs:
		var ae: Environment = rec_a["env"]
		ae.background_mode = int(rec_a["mode"])
		ae.background_color = rec_a["color"]
	for rec_r: Dictionary in saved_room_envs:
		var rwe2: WorldEnvironment = rec_r["node"]
		if is_instance_valid(rwe2):
			rwe2.environment = rec_r["env"]
			rwe2.compositor = rec_r["comp"]
			rwe2.camera_attributes = rec_r["attr"]
	_studio_env.background_mode = prev_bg_mode
	_studio_env.background_color = prev_bg_color
	_studio_env.glow_enabled = prev_glow
	_studio_env_node.environment = prev_studio_env
	_key_light.visible = prev_key
	_fill_light.visible = prev_fill
	_rim_light.visible = prev_rim
	_camera_3d.attributes = prev_cam_attr
	_showroom_mount.visible = prev_showroom_vis
	if _showroom_instance != null and is_instance_valid(_showroom_instance):
		_set_showroom_canvas_visible(not _is_2d_mode)
	_ground_mesh.visible = prev_ground
	_grid_mesh.visible = prev_grid
	_backdrop_2d.visible = prev_backdrop_2d
	if _lens_mat != null:
		_lens_mat.set_shader_parameter("keep_alpha", false)
	if _ca_mat != null:
		_ca_mat.set_shader_parameter("keep_alpha", false)
	viewport.transparent_bg = prev_transparent
	RenderingServer.set_default_clear_color(prev_clear)
	return img

func _apply_pause_to_subtree(root_node: Node, paused: bool) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimationPlayer:
			var ap := n as AnimationPlayer
			if paused:
				ap.pause()
			elif ap.assigned_animation != "":
				ap.play()
		elif n is GPUParticles3D:
			(n as GPUParticles3D).speed_scale = 0.0 if paused else _sim_speed
		elif n is CPUParticles3D:
			(n as CPUParticles3D).speed_scale = 0.0 if paused else _sim_speed
		elif n is RigidBody3D:
			var rb := n as RigidBody3D
			var orig_freeze := bool(_rigid_body_initial_freeze.get(rb.get_instance_id(), false))
			rb.freeze = true if paused else orig_freeze
		for ch: Node in n.get_children():
			stack.append(ch)

func _apply_speed_to_subtree(root_node: Node, speed: float) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimationPlayer:
			(n as AnimationPlayer).speed_scale = speed
		elif n is GPUParticles3D and not _sim_paused:
			(n as GPUParticles3D).speed_scale = speed
		elif n is CPUParticles3D and not _sim_paused:
			(n as CPUParticles3D).speed_scale = speed
		for ch: Node in n.get_children():
			stack.append(ch)

func _snapshot_rigid_bodies(root_node: Node) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is RigidBody3D:
			_rigid_body_initial_freeze[n.get_instance_id()] = (n as RigidBody3D).freeze
		for ch: Node in n.get_children():
			stack.append(ch)

func _detect_is_2d(instance: Node, metadata: Dictionary) -> bool:
	if instance is Node2D or instance is Control:
		return true
	if instance is Node3D:
		return false
	return str(metadata.get("type", "3D")).to_upper() == "2D"

func _discover_asset_lighting(root_node: Node) -> void:
	_asset_world_envs.clear()
	_asset_dir_lights.clear()
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is WorldEnvironment:
			_asset_world_envs.append(n as WorldEnvironment)
		elif n is DirectionalLight3D:
			_asset_dir_lights.append(n as DirectionalLight3D)
		for ch: Node in n.get_children(true):
			stack.append(ch)
	_asset_has_own_env = false
	for we: WorldEnvironment in _asset_world_envs:
		if we.environment != null or we.get_meta("_studio_saved_environment", null) != null:
			_asset_has_own_env = true

func _disable_asset_cameras(root_node: Node) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is Camera3D:
			(n as Camera3D).current = false
		for ch: Node in n.get_children(true):
			stack.append(ch)

func _measure_2d_bounds() -> Rect2:
	if _active_instance == null:
		return Rect2(-128, -128, 256, 256)
	var found := false
	var acc := Rect2()
	var stack: Array[Node] = [_active_instance]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control:
			var c := n as Control
			var sz := c.size
			if sz.x < 1.0 or sz.y < 1.0:
				sz = c.custom_minimum_size
			if sz.x > 1.0 and sz.y > 1.0:
				var r := Rect2(c.position, sz)
				acc = acc.merge(r) if found else r
				found = true
		elif n is Sprite2D and (n as Sprite2D).texture != null:
			var sp := n as Sprite2D
			var ts := sp.texture.get_size() * sp.scale.abs()
			var r2 := Rect2(sp.position - ts * 0.5, ts)
			acc = acc.merge(r2) if found else r2
			found = true
		elif n is Polygon2D:
			var poly := n as Polygon2D
			for pt: Vector2 in poly.polygon:
				var gp := poly.position + pt
				var rp := Rect2(gp, Vector2(2.0, 2.0))
				acc = acc.merge(rp) if found else rp
				found = true
		for ch: Node in n.get_children():
			stack.append(ch)
	if not found:
		return Rect2(-180, -180, 360, 360)
	return acc

func _rebuild_bbox_mesh() -> void:
	if _bbox_mesh == null:
		return
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.32, 0.82, 1.0, 1.0)
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	var p := _measured_aabb.position
	var s := _measured_aabb.size
	var corners: Array[Vector3] = [
		p,
		p + Vector3(s.x, 0, 0),
		p + Vector3(s.x, 0, s.z),
		p + Vector3(0, 0, s.z),
		p + Vector3(0, s.y, 0),
		p + Vector3(s.x, s.y, 0),
		p + Vector3(s.x, s.y, s.z),
		p + Vector3(0, s.y, s.z),
	]
	var edges: Array[Vector2i] = [
		Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 3), Vector2i(3, 0),
		Vector2i(4, 5), Vector2i(5, 6), Vector2i(6, 7), Vector2i(7, 4),
		Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
	]
	for e: Vector2i in edges:
		im.surface_add_vertex(corners[e.x])
		im.surface_add_vertex(corners[e.y])
	im.surface_end()
	_bbox_mesh.mesh = im

func _clear_collision_overlay() -> void:
	for ch: Node in _collision_overlay_root.get_children():
		_collision_overlay_root.remove_child(ch)
		ch.queue_free()

func _rebuild_collision_overlay() -> void:
	_clear_collision_overlay()
	if _active_instance == null or _is_2d_mode:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.20, 0.92, 0.56, 0.32)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var inv_root := _asset_mount_3d.global_transform.affine_inverse()
	var stack: Array[Node] = [_active_instance]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionShape3D:
			var cs := n as CollisionShape3D
			if cs.shape != null:
				var dbg_mesh := cs.shape.get_debug_mesh()
				if dbg_mesh != null:
					var mi := MeshInstance3D.new()
					mi.mesh = dbg_mesh
					mi.material_override = mat
					mi.transform = inv_root * cs.global_transform
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					_collision_overlay_root.add_child(mi)
		for ch: Node in n.get_children():
			stack.append(ch)

static func _transform_aabb(xf: Transform3D, box: AABB) -> AABB:
	var p := box.position
	var s := box.size
	var corners: Array[Vector3] = [
		xf * p,
		xf * (p + Vector3(s.x, 0, 0)),
		xf * (p + Vector3(0, s.y, 0)),
		xf * (p + Vector3(0, 0, s.z)),
		xf * (p + Vector3(s.x, s.y, 0)),
		xf * (p + Vector3(s.x, 0, s.z)),
		xf * (p + Vector3(0, s.y, s.z)),
		xf * (p + s),
	]
	var out := AABB(corners[0], Vector3.ZERO)
	for i: int in range(1, corners.size()):
		out = out.expand(corners[i])
	return out
