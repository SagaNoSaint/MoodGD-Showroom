class_name Miniature25DRig
extends Node3D

const POST_SHADER := preload("res://_studio/showrooms/25d_miniature/25d_miniature_post.gdshader")
const GROUND_SHADER := preload("res://_studio/showrooms/25d_miniature/bent_standard.gdshader")

const BACKDROP_PATHS := {
	1: "res://_studio/showrooms/backdrops/coastal_cliff.tscn",
	2: "res://_studio/showrooms/backdrops/sun_terrace.tscn",
	3: "res://_studio/showrooms/backdrops/gorge_bridge.tscn",
	4: "res://_studio/showrooms/backdrops/gothic_veranda.tscn",
	5: "res://_studio/showrooms/backdrops/storefronts.tscn",
}
const BACKDROP_IDS := {
	"none": 0,
	"flat": 0,
	"coastal_cliff": 1,
	"cliff": 1,
	"sun_terrace": 2,
	"terrace": 2,
	"gorge_bridge": 3,
	"gothic_veranda": 4,
	"storefronts": 5,
	"gothic": 4,
	"bridge": 3,
}

@export_group("Backdrop Stage")
@export_enum("None (Flat Stage):0", "Coastal Cliff:1", "Sun Terrace:2", "Gorge Bridge:3", "Gothic Veranda:4", "Storefronts:5") var backdrop_preset: int = 0:
	set(v):
		backdrop_preset = clampi(v, 0, 5)
		_custom_backdrop_path = ""
		if _built:
			_apply_backdrop()
@export var auto_backdrop_mood: bool = true:
	set(v):
		auto_backdrop_mood = v
		if _built:
			_apply_backdrop_mood()

@export_group("World-Log Curvature")
@export var bend_enabled: bool = true:
	set(v):
		bend_enabled = v
		if _built:
			_sync_bend_adaptation()
			_push_bend()
@export_range(0.0, 1.5, 0.02) var bend_amount: float = 0.24:
	set(v):
		bend_amount = v
		_push_bend()
@export_range(6.0, 60.0, 0.5) var log_radius: float = 11.5:
	set(v):
		log_radius = v
		_push_bend()
@export_range(0.0, 12.0, 0.25) var flat_radius: float = 3.0:
	set(v):
		flat_radius = v
		_push_bend()
@export var ground_height: float = 0.0:
	set(v):
		ground_height = v
		_apply_stage_ground()
		_push_bend()
@export var bend_custom_shaders: bool = true:
	set(v):
		bend_custom_shaders = v
		if _adapter != null:
			_adapter.wrap_custom_shaders = v
			_sync_bend_adaptation()
			_push_bend()
@export_storage var bend_forward_override: Vector3 = Vector3.ZERO:
	set(v):
		bend_forward_override = v
		var flat_ov := Vector3(v.x, 0.0, v.z)
		if flat_ov.length_squared() > 0.0001:
			_last_bend_forward = flat_ov.normalized()
		_push_bend()

@export_group("Camera Reference")
@export_range(4.0, 90.0, 0.5) var reference_distance: float = 25.0
@export_range(15.0, 75.0, 0.5) var reference_pitch_deg: float = 32.0
@export_range(-180.0, 180.0, 1.0) var reference_yaw_deg: float = 29.0
@export_range(18.0, 60.0, 0.5) var reference_fov: float = 30.0
@export_range(0.0, 4.0, 0.05) var focus_lift: float = 1.85

@export_group("Miniature Depth & Post")
@export var dof_enabled: bool = true:
	set(v):
		dof_enabled = v
		_update_dof()
@export_range(0.0, 0.6, 0.01) var dof_blur: float = 0.22:
	set(v):
		dof_blur = v
		_update_dof()
@export_range(0.01, 0.25, 0.005) var sharp_depth: float = 0.10:
	set(v):
		sharp_depth = v
		_update_dof()
@export_range(0.05, 1.0, 0.02) var dof_falloff: float = 0.35:
	set(v):
		dof_falloff = v
		_update_dof()
@export_range(0.0, 0.8, 0.02) var haze_strength: float = 0.16:
	set(v):
		haze_strength = v
		_apply_lighting_and_env()
@export var haze_color: Color = Color("#242424"):
	set(v):
		haze_color = v
		_apply_lighting_and_env()
@export_range(0.0, 0.8, 0.02) var vignette: float = 0.68:
	set(v):
		vignette = v
		_apply_post()
@export_range(0.0, 1.0, 0.05) var split_tone: float = 0.65:
	set(v):
		split_tone = v
		_apply_post()

@export_group("Toy-Depth Lighting & Stage")
@export_range(0.0, 4.0, 0.05) var sun_energy: float = 0.36:
	set(v):
		sun_energy = v
		_apply_lighting_and_env()
@export var sun_color: Color = Color("#9EBDF5"):
	set(v):
		sun_color = v
		_apply_lighting_and_env()
@export_range(0.0, 1.5, 0.02) var ambient_energy: float = 0.18:
	set(v):
		ambient_energy = v
		_apply_lighting_and_env()
@export_range(0.0, 4.0, 0.1) var ssao_intensity: float = 2.2:
	set(v):
		ssao_intensity = v
		_apply_lighting_and_env()
@export_range(0.0, 2.0, 0.05) var rim_energy: float = 0.28:
	set(v):
		rim_energy = v
		_apply_lighting_and_env()
@export var single_key_light: bool = false:
	set(v):
		single_key_light = v
		_apply_lighting_and_env()
@export var bloom_enabled: bool = true:
	set(v):
		bloom_enabled = v
		_apply_lighting_and_env()
@export var show_stage_ground: bool = true:
	set(v):
		show_stage_ground = v
		_apply_stage_ground()
@export var ground_color: Color = Color(0.24, 0.27, 0.22, 1.0):
	set(v):
		ground_color = v
		_apply_stage_ground()

var _adapter: WorldBendAdapter
var _backdrop_adapter: WorldBendAdapter
var _world_env: WorldEnvironment
var _key_sun: DirectionalLight3D
var _cool_fill: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _rig_camera: Camera3D
var _stage_ground: MeshInstance3D
var _ground_mat: ShaderMaterial
var _backdrop_mount: Node3D
var _backdrop_instance: Node = null
var _custom_backdrop_path: String = ""
var _post_layer: CanvasLayer
var _post_rect: ColorRect
var _post_mat: ShaderMaterial
var _dof_attrs: CameraAttributesPractical

var _base_mood: Dictionary = {}
var _ambient_color_cur: Color = Color(0.38, 0.44, 0.62, 1.0)
var _glow_intensity_cur: float = 0.55
var _glow_bloom_cur: float = 0.03
var _glow_threshold_cur: float = 1.05
var _sky_top_cur: Color = Color(0.24, 0.34, 0.54, 1.0)
var _sky_horizon_cur: Color = Color(0.58, 0.63, 0.74, 1.0)
var _sky_ground_cur: Color = Color(0.24, 0.27, 0.36, 1.0)

var _attached_asset: Node = null
var _last_bend_origin: Vector3 = Vector3.ZERO
var _last_bend_forward: Vector3 = Vector3.FORWARD
var _last_focus_depth: float = 25.0
var _last_cam_distance: float = 25.0
var _last_cam_pos: Vector3 = Vector3(0.0, 8.0, 20.0)
var _last_focus_point: Vector3 = Vector3.ZERO
var _last_shadows: bool = true
var _built: bool = false

func _ready() -> void:
	_ensure_built()
	_snapshot_base_mood()
	_apply_backdrop()
	_apply_lighting_and_env()
	_apply_stage_ground()
	_apply_post()
	_push_bend()

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_adapter = WorldBendAdapter.new()
	_adapter.wrap_custom_shaders = bend_custom_shaders
	_backdrop_adapter = WorldBendAdapter.new()
	_backdrop_adapter.wrap_custom_shaders = bend_custom_shaders
	_backdrop_adapter.camera_fade_enabled = true

	_world_env = get_node_or_null("WorldEnvironment") as WorldEnvironment
	if _world_env == null:
		_world_env = WorldEnvironment.new()
		_world_env.name = "WorldEnvironment"
		add_child(_world_env)
	if _world_env.environment == null:
		_world_env.environment = Environment.new()
	else:
		_world_env.environment = _world_env.environment.duplicate(true) as Environment

	_key_sun = get_node_or_null("KeySun") as DirectionalLight3D
	_cool_fill = get_node_or_null("CoolFill") as DirectionalLight3D
	_rim_light = get_node_or_null("RimLight") as DirectionalLight3D
	_rig_camera = get_node_or_null("RigCamera") as Camera3D

	_dof_attrs = CameraAttributesPractical.new()
	if _rig_camera != null:
		_rig_camera.fov = reference_fov
		_rig_camera.attributes = _dof_attrs

	_backdrop_mount = Node3D.new()
	_backdrop_mount.name = "BackdropMount"
	add_child(_backdrop_mount)

	_stage_ground = get_node_or_null("StageGround") as MeshInstance3D
	if _stage_ground == null:
		_stage_ground = MeshInstance3D.new()
		_stage_ground.name = "StageGround"
		var pm := PlaneMesh.new()
		pm.size = Vector2(96.0, 96.0)
		pm.subdivide_width = 128
		pm.subdivide_depth = 128
		_stage_ground.mesh = pm
		_stage_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stage_ground.extra_cull_margin = 20.0
		add_child(_stage_ground)
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = GROUND_SHADER
	_ground_mat.set_meta("_wb_external", true)
	_ground_mat.set_shader_parameter(&"roughness", 0.92)
	_ground_mat.set_shader_parameter(&"metallic", 0.0)
	_ground_mat.set_shader_parameter(&"specular", 0.25)
	_stage_ground.material_override = _ground_mat
	_adapter.register_external_bent_material(_ground_mat)

	_post_layer = CanvasLayer.new()
	_post_layer.name = "Post25DLayer"
	_post_layer.layer = 0
	add_child(_post_layer)
	_post_rect = ColorRect.new()
	_post_rect.name = "PostGradeRect"
	_post_rect.position = Vector2.ZERO
	_post_rect.size = Vector2(760, 560)
	_post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = POST_SHADER
	_post_rect.material = _post_mat
	_post_layer.add_child(_post_rect)

func _snapshot_base_mood() -> void:
	if not _base_mood.is_empty():
		return
	_base_mood = {
		"sun_energy": sun_energy,
		"sun_color": sun_color,
		"ambient_energy": ambient_energy,
		"rim_energy": rim_energy,
		"haze_strength": haze_strength,
		"haze_color": haze_color,
		"dof_blur": dof_blur,
		"vignette": vignette,
		"ambient_color": Color(0.38, 0.44, 0.62, 1.0),
		"glow_intensity": 0.55,
		"glow_bloom": 0.03,
		"glow_threshold": 1.05,
		"sky_top": Color(0.24, 0.34, 0.54, 1.0),
		"sky_horizon": Color(0.58, 0.63, 0.74, 1.0),
		"sky_ground": Color(0.24, 0.27, 0.36, 1.0),
	}

func set_backdrop(id_or_path: String) -> Dictionary:
	_ensure_built()
	_snapshot_base_mood()
	var key := id_or_path.strip_edges()
	var key_low := key.to_lower()
	if BACKDROP_IDS.has(key_low):
		_custom_backdrop_path = ""
		backdrop_preset = int(BACKDROP_IDS[key_low])
		return {"ok": true, "backdrop": key_low, "preset": backdrop_preset}
	if not key.begins_with("res://") and not FileAccess.file_exists(key):
		return {"ok": false, "error": "Backdrop .tscn not found: %s" % key}
	_custom_backdrop_path = key
	_apply_backdrop()
	return {"ok": true, "backdrop": key, "preset": -1}

func get_backdrop_state() -> Dictionary:
	return {
		"preset": backdrop_preset,
		"custom_path": _custom_backdrop_path,
		"active": _backdrop_instance != null and is_instance_valid(_backdrop_instance),
	}

func _apply_backdrop() -> void:
	if not _built:
		return
	if _backdrop_adapter != null:
		_backdrop_adapter.restore_all()
	for ch: Node in _backdrop_mount.get_children():
		_backdrop_mount.remove_child(ch)
		ch.free()
	_backdrop_instance = null

	var scene_path := _custom_backdrop_path
	if scene_path.is_empty() and BACKDROP_PATHS.has(backdrop_preset):
		scene_path = str(BACKDROP_PATHS[backdrop_preset])
	if not scene_path.is_empty():
		var cache_mode := ResourceLoader.CACHE_MODE_REUSE if scene_path.begins_with("res://") else ResourceLoader.CACHE_MODE_IGNORE_DEEP
		var res := ResourceLoader.load(scene_path, "", cache_mode)
		if res is PackedScene and (res as PackedScene).can_instantiate():
			_backdrop_instance = (res as PackedScene).instantiate()
			_backdrop_mount.add_child(_backdrop_instance)
			_backdrop_mount.position = Vector3(0.0, ground_height, 0.0)
			_backdrop_adapter.adapt_subtree(_backdrop_instance)
	_apply_backdrop_mood()
	_apply_stage_ground()
	_push_bend()
	_push_backdrop_camera_fade()

func _apply_backdrop_mood() -> void:
	if not _built or _base_mood.is_empty():
		return
	if not auto_backdrop_mood or (backdrop_preset == 0 and _custom_backdrop_path.is_empty()):
		sun_energy = float(_base_mood["sun_energy"])
		sun_color = _base_mood["sun_color"]
		ambient_energy = float(_base_mood["ambient_energy"])
		rim_energy = float(_base_mood["rim_energy"])
		haze_strength = float(_base_mood["haze_strength"])
		haze_color = _base_mood["haze_color"]
		dof_blur = float(_base_mood["dof_blur"])
		vignette = float(_base_mood["vignette"])
		_ambient_color_cur = _base_mood["ambient_color"]
		_glow_intensity_cur = float(_base_mood["glow_intensity"])
		_glow_bloom_cur = float(_base_mood["glow_bloom"])
		_glow_threshold_cur = float(_base_mood["glow_threshold"])
		_sky_top_cur = _base_mood["sky_top"]
		_sky_horizon_cur = _base_mood["sky_horizon"]
		_sky_ground_cur = _base_mood["sky_ground"]
		_apply_lighting_and_env()
		_apply_post()
		_update_dof()
		return

	match backdrop_preset:
		1:
			# Coastal Cliff: golden blue-hour headland & sea-arch over teal foaming ocean
			sun_energy = 1.65
			sun_color = Color(1.0, 0.85, 0.62, 1.0)
			ambient_energy = 0.28
			rim_energy = 0.52
			haze_strength = 0.16
			haze_color = Color("#242424")
			dof_blur = 0.22
			vignette = 0.68
			_ambient_color_cur = Color(0.28, 0.40, 0.56, 1.0)
			_glow_intensity_cur = 0.78
			_glow_bloom_cur = 0.05
			_glow_threshold_cur = 0.96
			_sky_top_cur = Color(0.08, 0.16, 0.28, 1.0)
			_sky_horizon_cur = Color(0.46, 0.38, 0.36, 1.0)
			_sky_ground_cur = Color(0.05, 0.12, 0.19, 1.0)
		2:
			sun_energy = 1.85
			sun_color = Color("#fff0d4")
			ambient_energy = 0.5
			rim_energy = 0.3
			haze_strength = 0.2
			haze_color = Color("#bcd6e8")
			dof_blur = 0.18
			vignette = 0.3
			_ambient_color_cur = Color(0.56, 0.70, 0.90, 1.0)
			_glow_intensity_cur = 0.55
			_glow_bloom_cur = 0.03
			_glow_threshold_cur = 1.0
			_sky_top_cur = Color(0.24, 0.54, 0.92, 1.0)
			_sky_horizon_cur = Color(0.70, 0.86, 0.97, 1.0)
			_sky_ground_cur = Color(0.46, 0.58, 0.66, 1.0)
		3:
			# Gorge Bridge: golden autumn valley viaduct & maple canyon
			sun_energy = 1.65
			sun_color = Color(1.0, 0.87, 0.64, 1.0)
			ambient_energy = 0.28
			rim_energy = 0.44
			haze_strength = 0.16
			haze_color = Color("#242424")
			dof_blur = 0.22
			vignette = 0.68
			_ambient_color_cur = Color(0.36, 0.42, 0.60, 1.0)
			_glow_intensity_cur = 0.72
			_glow_bloom_cur = 0.045
			_glow_threshold_cur = 0.98
			_sky_top_cur = Color(0.22, 0.30, 0.48, 1.0)
			_sky_horizon_cur = Color(0.68, 0.54, 0.46, 1.0)
			_sky_ground_cur = Color(0.14, 0.22, 0.28, 1.0)
		4:
			sun_energy = 0.3
			sun_color = Color("#9fb2de")
			ambient_energy = 0.14
			rim_energy = 0.32
			haze_strength = 0.22
			haze_color = Color("#161b26")
			dof_blur = 0.33
			vignette = 0.72
			_ambient_color_cur = Color(0.20, 0.26, 0.42, 1.0)
			_glow_intensity_cur = 1.25
			_glow_bloom_cur = 0.09
			_glow_threshold_cur = 0.85
			_sky_top_cur = Color(0.02, 0.03, 0.07, 1.0)
			_sky_horizon_cur = Color(0.08, 0.11, 0.19, 1.0)
			_sky_ground_cur = Color(0.02, 0.03, 0.06, 1.0)
		5:
			sun_energy = 0.74
			sun_color = Color("#ffd199")
			ambient_energy = 0.34
			rim_energy = 0.44
			haze_strength = 0.12
			haze_color = Color("#3a2820")
			dof_blur = 0.115
			vignette = 0.32
			_ambient_color_cur = Color(0.60, 0.44, 0.34, 1.0)
			_glow_intensity_cur = 0.88
			_glow_bloom_cur = 0.058
			_glow_threshold_cur = 0.90
			_sky_top_cur = Color(0.13, 0.09, 0.16, 1.0)
			_sky_horizon_cur = Color(0.46, 0.27, 0.21, 1.0)
			_sky_ground_cur = Color(0.24, 0.14, 0.13, 1.0)
	_apply_lighting_and_env()
	_apply_post()
	_update_dof()

func get_reference_camera_pose() -> Dictionary:
	return {
		"distance": reference_distance,
		"pitch_deg": reference_pitch_deg,
		"yaw_deg": reference_yaw_deg,
		"fov": reference_fov,
		"target": Vector3(0.0, ground_height + focus_lift, 0.0),
		"orthographic": false,
	}

func attach_asset(asset_root: Node) -> Dictionary:
	_ensure_built()
	_attached_asset = asset_root
	_sync_bend_adaptation()
	_push_bend()
	return get_bend_stats()

func detach_asset() -> void:
	if _adapter != null:
		_adapter.restore_all()
	_attached_asset = null

func _sync_bend_adaptation() -> void:
	if _adapter == null:
		return
	if bend_enabled:
		if _attached_asset != null and is_instance_valid(_attached_asset):
			_adapter.adapt_subtree(_attached_asset)
	else:
		_adapter.restore_all()
	if _backdrop_adapter != null and _backdrop_instance != null and is_instance_valid(_backdrop_instance):
		_backdrop_adapter.adapt_subtree(_backdrop_instance)
		_push_backdrop_camera_fade()

func get_bend_stats() -> Dictionary:
	return _adapter.get_stats() if _adapter != null else {}

func get_bend_state() -> Dictionary:
	return {
		"enabled": bend_enabled,
		"amount": bend_amount if bend_enabled else 0.0,
		"log_radius": log_radius,
		"flat_radius": flat_radius,
		"ground_height": ground_height,
		"forward_override": bend_forward_override,
	}

func configure_for_asset(_center: Vector3, _radius: float, p_ground_y: float, shadows: bool) -> void:
	_ensure_built()
	_last_shadows = shadows
	ground_height = p_ground_y
	if _backdrop_mount != null:
		_backdrop_mount.position = Vector3(0.0, ground_height, 0.0)
	_apply_stage_ground()
	_apply_lighting_and_env()
	_push_bend()
	_push_backdrop_camera_fade()

func get_camera_attributes(_radius: float) -> CameraAttributes:
	_ensure_built()
	_update_dof()
	return _dof_attrs if dof_enabled else null

func set_viewport_size(vp_size: Vector2i) -> void:
	_ensure_built()
	if _post_rect != null and vp_size.x > 0 and vp_size.y > 0:
		_post_rect.size = Vector2(vp_size)

func update_from_camera(cam: Camera3D, focus_point: Vector3, distance: float) -> void:
	_ensure_built()
	if cam == null:
		return
	_last_cam_distance = maxf(distance, 0.15)
	_last_cam_pos = cam.global_position
	_last_focus_point = focus_point
	_last_bend_origin = Vector3(focus_point.x, ground_height, focus_point.z)
	var cam_fwd := -cam.global_basis.z
	var flat_ov := Vector3(bend_forward_override.x, 0.0, bend_forward_override.z)
	if flat_ov.length_squared() > 0.0001:
		_last_bend_forward = flat_ov.normalized()
	else:
		var flat_fwd := Vector3(cam_fwd.x, 0.0, cam_fwd.z)
		if flat_fwd.length_squared() > 0.0001:
			_last_bend_forward = flat_fwd.normalized()
	_last_focus_depth = maxf((focus_point - cam.global_position).dot(cam_fwd), 0.15)
	if _key_sun != null:
		_key_sun.directional_shadow_max_distance = clampf(_last_cam_distance * 2.4, 24.0, 90.0)
	_push_bend()
	_push_backdrop_camera_fade()
	_update_dof()
	_update_haze_range()

func _push_backdrop_camera_fade() -> void:
	if _backdrop_adapter == null:
		return
	_backdrop_adapter.push_camera_fade(_last_cam_pos, _last_focus_point, ground_height, true)

func _process(_delta: float) -> void:
	if _adapter != null:
		_adapter.sync_wrapped_uniforms()
	if _backdrop_adapter != null:
		_backdrop_adapter.sync_wrapped_uniforms()
	if _rig_camera != null and _rig_camera.current:
		var pitch := deg_to_rad(reference_pitch_deg)
		var yaw := deg_to_rad(reference_yaw_deg)
		var back := Vector3(0.0, sin(pitch), cos(pitch)).rotated(Vector3.UP, yaw)
		var look_pt := Vector3(0.0, ground_height + focus_lift, 0.0)
		_rig_camera.global_position = look_pt + back * reference_distance
		_rig_camera.look_at(look_pt, Vector3.UP)
		_rig_camera.fov = reference_fov
		update_from_camera(_rig_camera, look_pt, reference_distance)

func _push_bend() -> void:
	if _adapter == null:
		return
	var eff_amount := bend_amount if bend_enabled else 0.0
	var p := Vector3(eff_amount, log_radius, flat_radius)
	_adapter.push_parameters(_last_bend_origin, _last_bend_forward, p)
	if _backdrop_adapter != null:
		_backdrop_adapter.push_parameters(_last_bend_origin, _last_bend_forward, p)

func _update_dof() -> void:
	if _dof_attrs == null:
		return
	var focus := maxf(_last_focus_depth, 0.15)
	var close_relief := 1.0 - smoothstep(0.6, 4.0, focus)
	var eff_sharp := sharp_depth + close_relief * 0.14
	var eff_blur := dof_blur * (1.0 - close_relief * 0.45)
	var near_edge := maxf(focus * (1.0 - eff_sharp), 0.02)
	_dof_attrs.dof_blur_far_enabled = dof_enabled
	_dof_attrs.dof_blur_near_enabled = dof_enabled
	_dof_attrs.dof_blur_amount = eff_blur
	_dof_attrs.dof_blur_far_distance = focus * (1.0 + eff_sharp)
	_dof_attrs.dof_blur_far_transition = maxf(focus * dof_falloff, 0.12)
	_dof_attrs.dof_blur_near_distance = near_edge
	_dof_attrs.dof_blur_near_transition = clampf(focus * dof_falloff, 0.05, near_edge)

func _update_haze_range() -> void:
	if _world_env == null or _world_env.environment == null:
		return
	var env := _world_env.environment
	var focus := maxf(_last_focus_depth, 1.0)
	env.fog_depth_begin = focus * (1.0 + sharp_depth)
	env.fog_depth_end = maxf(focus * 3.4, focus + 24.0)

func _apply_stage_ground() -> void:
	if _stage_ground == null or _ground_mat == null:
		return
	var has_bd := _backdrop_instance != null and is_instance_valid(_backdrop_instance)
	_stage_ground.visible = show_stage_ground and not has_bd
	_stage_ground.position = Vector3(_last_bend_origin.x, ground_height - 0.004, _last_bend_origin.z)
	_ground_mat.set_shader_parameter(&"albedo_color", ground_color)

func _apply_post() -> void:
	if _post_mat == null:
		return
	_post_mat.set_shader_parameter(&"vignette", vignette)
	_post_mat.set_shader_parameter(&"split_tone", split_tone)

func _apply_lighting_and_env() -> void:
	if not _built:
		return
	if _key_sun != null:
		_key_sun.light_energy = sun_energy
		_key_sun.light_color = sun_color
		_key_sun.shadow_enabled = _last_shadows
	if _cool_fill != null:
		_cool_fill.visible = not single_key_light
	if _rim_light != null:
		_rim_light.visible = not single_key_light
		_rim_light.light_energy = rim_energy
	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sm := env.sky.sky_material as ProceduralSkyMaterial
			sm.sky_top_color = _sky_top_cur
			sm.sky_horizon_color = _sky_horizon_cur
			sm.ground_bottom_color = _sky_ground_cur
			sm.ground_horizon_color = _sky_horizon_cur.darkened(0.18)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = _ambient_color_cur
		env.ambient_light_energy = ambient_energy
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_white = 4.0
		env.tonemap_exposure = 1.05
		env.ssao_enabled = ssao_intensity > 0.01
		env.ssao_radius = 0.85
		env.ssao_intensity = ssao_intensity
		env.glow_enabled = bloom_enabled
		env.glow_intensity = _glow_intensity_cur
		env.glow_bloom = _glow_bloom_cur
		env.glow_hdr_threshold = _glow_threshold_cur
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
		env.adjustment_enabled = true
		env.adjustment_contrast = 1.07
		env.adjustment_saturation = 1.08
		env.fog_enabled = haze_strength > 0.005
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = haze_color
		env.fog_density = haze_strength
		env.fog_depth_curve = 1.5
		env.fog_sky_affect = 0.20
		_update_haze_range()

func _exit_tree() -> void:
	detach_asset()
	if _backdrop_adapter != null:
		_backdrop_adapter.restore_all()
