extends Node3D

const SEED := 20261106
const FIELD_SIZE := 30.0
const POINTS := 60000
const RIBBONS := 10
const RIBBON_POINTS := 3600
const RIBBON_LENGTH := 16.0
const COMETS := 48
const COMET_TRAIL := 40
const FIELD_FOV := 60.0
const SHEEN_M_PER_S := 4.0
const SHEEN_CYCLE_M := 64.0
const SHEEN_START_M := -22.0
const WAVE_DISTANCE_M := 12.0
const WAVE_AT_CYCLE_M := 7.0
const RIPPLE_SLOTS := 4
const BASE_GLOW_INTENSITY := 1.5
const BASE_GLOW_BLOOM := 0.04
const DRIFT_M_PER_S := 0.55

const GLINTS_SHADER := preload("res://_studio/showrooms/holo/glints.gdshader")
const RIBBONS_SHADER := preload("res://_studio/showrooms/holo/ribbons.gdshader")
const COMETS_SHADER := preload("res://_studio/showrooms/holo/comets.gdshader")

static var _cached_glints_mesh: ArrayMesh = null
static var _cached_ribbons_mesh: ArrayMesh = null
static var _cached_comets_mesh: ArrayMesh = null

@export_group("Colour")
@export_range(0.0, 1.0, 0.01) var hue: float = 0.0:
	set(v): hue = v; _push_tune()
@export_range(0.0, 1.5, 0.01) var hue_spread: float = 1.0:
	set(v): hue_spread = v; _push_tune()
@export_range(0.0, 1.5, 0.01) var saturation: float = 1.0:
	set(v): saturation = v; _push_tune()
@export_range(0.0, 2.5, 0.01) var brightness: float = 1.0:
	set(v): brightness = v; _push_tune()
@export_range(0.0, 2.0, 0.01) var halo: float = 1.0:
	set(v): halo = v; _push_tune()
@export_range(0.0, 2.0, 0.01) var bloom: float = 1.0:
	set(v): bloom = v; _push_tune()
@export_range(0.0, 2.0, 0.01) var flash: float = 1.0:
	set(v): flash = v; _push_tune()

@export_group("Field")
@export_range(10.0, 400.0, 1.0) var sharp: float = 150.0:
	set(v): sharp = v; _push_tune()
@export_range(0.0, 2.0, 0.01) var twinkle: float = 1.0:
	set(v): twinkle = v; _push_tune()
@export_range(0.05, 1.0, 0.01) var density: float = 1.0:
	set(v): density = v; _push_tune()
@export_range(1.0, 4.0, 1.0) var pixel: float = 2.0:
	set(v): pixel = v; _push_tune()
@export_range(0.0, 5.0, 0.01) var grids: float = 1.0:
	set(v): grids = v; _push_tune()
@export_range(0.0, 3.0, 0.01) var drift: float = 1.0
@export_range(0.0, 2.0, 0.01) var fog: float = 1.0:
	set(v): fog = v; _push_tune()

@export_group("Effects")
@export_range(0.0, 2.0, 0.01) var sheen: float = 1.0
@export_range(0.1, 3.0, 0.01) var sheen_speed: float = 1.0
@export_range(0.0, 2.0, 0.01) var ripple: float = 1.0:
	set(v): ripple = v; _push_tune()
@export_range(0.0, 1.0, 0.01) var ribbons: float = 1.0:
	set(v): ribbons = v; _push_tune()
@export_range(0.0, 3.0, 0.01) var twist: float = 1.0
@export_range(0.0, 1.0, 0.01) var comets: float = 0.6:
	set(v): comets = v; _push_tune()
@export_range(0.1, 3.0, 0.01) var comet_speed: float = 1.0

var _field_vp: SubViewport
var _field_env: Environment
var _fly_cam: Camera3D
var _backdrop_layer: CanvasLayer
var _backdrop_rect: TextureRect
var _key_light: DirectionalLight3D
var _glints_mat: ShaderMaterial
var _ribbons_mat: ShaderMaterial
var _comets_mat: ShaderMaterial
var _ripples: Array[Vector4] = []
var _ripple_next: int = 0
var _wave_cycle: float = -1.0
var _clock: float = 6.0
var _sheen_travel: float = 24.0
var _twist_phase: float = 2.1
var _comet_time: float = 6.0
var _cam_goal: Vector3 = Vector3.ZERO
var _built: bool = false

func _ready() -> void:
	_ensure_built()
	_push_tune()
	_push_motion()

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_key_light = get_node_or_null("HoloKey") as DirectionalLight3D

	_field_env = Environment.new()
	_field_env.background_mode = Environment.BG_COLOR
	_field_env.background_color = Color(0.004, 0.006, 0.012, 1.0)
	_field_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_field_env.glow_enabled = true
	_field_env.glow_normalized = false
	_field_env.glow_hdr_threshold = 1.0
	_field_env.glow_hdr_scale = 1.6
	_field_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_field_env.set_glow_level(0, 1.0)
	_field_env.set_glow_level(1, 1.0)
	_field_env.set_glow_level(2, 0.8)
	_field_env.set_glow_level(3, 0.25)
	_field_env.set_glow_level(4, 0.0)

	_field_vp = SubViewport.new()
	_field_vp.name = "HoloField"
	_field_vp.own_world_3d = true
	_field_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_field_vp.size = Vector2i(760, 560)
	add_child(_field_vp)

	_fly_cam = Camera3D.new()
	_fly_cam.name = "FlyCamera"
	_fly_cam.fov = FIELD_FOV
	_fly_cam.near = 0.05
	_fly_cam.far = 200.0
	_fly_cam.environment = _field_env
	_fly_cam.current = true
	_field_vp.add_child(_fly_cam)

	_glints_mat = ShaderMaterial.new()
	_glints_mat.shader = GLINTS_SHADER
	_glints_mat.render_priority = 1
	_add_field_layer("Glints", _get_glints_mesh(), _glints_mat)

	_ribbons_mat = ShaderMaterial.new()
	_ribbons_mat.shader = RIBBONS_SHADER
	_ribbons_mat.render_priority = 2
	_add_field_layer("Ribbons", _get_ribbons_mesh(), _ribbons_mat)

	_comets_mat = ShaderMaterial.new()
	_comets_mat.shader = COMETS_SHADER
	_comets_mat.render_priority = 3
	_add_field_layer("Comets", _get_comets_mesh(), _comets_mat)

	_backdrop_layer = CanvasLayer.new()
	_backdrop_layer.name = "HoloBackdrop"
	_backdrop_layer.layer = -1
	add_child(_backdrop_layer)

	_backdrop_rect = TextureRect.new()
	_backdrop_rect.name = "HoloPicture"
	_backdrop_rect.position = Vector2.ZERO
	_backdrop_rect.size = Vector2(760, 560)
	_backdrop_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_backdrop_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_rect.texture = _field_vp.get_texture()
	_backdrop_layer.add_child(_backdrop_rect)

	_ripples.clear()
	for _i: int in RIPPLE_SLOTS:
		_ripples.append(Vector4(0.0, 0.0, 0.0, -100.0))
	_push_ripples()

func _add_field_layer(layer_name: String, mesh: ArrayMesh, mat: ShaderMaterial) -> void:
	var mi := MeshInstance3D.new()
	mi.name = layer_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_field_vp.add_child(mi)

func configure_for_asset(_center: Vector3, _radius: float, _ground_y: float, shadows: bool) -> void:
	_ensure_built()
	if _key_light != null:
		_key_light.shadow_enabled = shadows

func set_viewport_size(vp_size: Vector2i) -> void:
	_ensure_built()
	if vp_size.x > 0 and vp_size.y > 0:
		if _field_vp.size != vp_size:
			_field_vp.size = vp_size
		_backdrop_rect.size = Vector2(vp_size)

func advance_showroom(delta: float, is_still: bool, still_time: float) -> void:
	_ensure_built()
	var dt := minf(delta, 0.05)
	if is_still:
		_clock = still_time + 6.0
		_sheen_travel = _clock * SHEEN_M_PER_S * sheen_speed
		_twist_phase = _clock * 0.35 * twist
		_comet_time = _clock * comet_speed
	else:
		_clock += dt
		_sheen_travel += dt * SHEEN_M_PER_S * sheen_speed
		_twist_phase += dt * 0.35 * twist
		_comet_time += dt * comet_speed
		_cam_goal += (-_fly_cam.global_basis.z) * DRIFT_M_PER_S * drift * dt
		_fly_cam.position = _fly_cam.position.lerp(_cam_goal, 1.0 - exp(-dt * 4.0))
	_set_all("uTime", _clock)
	_push_motion()

func _push_tune() -> void:
	if not _built:
		return
	var dscale := 1.0
	if is_inside_tree():
		dscale = maxf(roundf(get_viewport().get_visible_rect().size.y / 800.0), 1.0)
	_glints_mat.set_shader_parameter("uDensity", density)
	_set_all("uPixel", pixel * dscale)
	_glints_mat.set_shader_parameter("uFlash", flash)
	_ribbons_mat.set_shader_parameter("uFlash", flash)
	_glints_mat.set_shader_parameter("uSharp", sharp)
	_glints_mat.set_shader_parameter("uTwinkle", twinkle)
	_set_all("uFog", fog)
	_set_all("uHue", hue)
	_set_all("uHueSpread", hue_spread)
	_set_all("uSaturation", saturation)
	_set_all("uGain", brightness)
	_set_all("uHalo", halo)
	_glints_mat.set_shader_parameter("uGrid", grids)
	_field_env.glow_intensity = BASE_GLOW_INTENSITY * bloom
	_field_env.glow_bloom = BASE_GLOW_BLOOM * bloom
	_field_env.glow_enabled = bloom > 0.001
	_glints_mat.set_shader_parameter("uRipple", ripple)
	_ribbons_mat.set_shader_parameter("uRipple", ripple)
	_ribbons_mat.set_shader_parameter("uRibbons", ribbons)
	_comets_mat.set_shader_parameter("uComets", comets)

func _set_all(param: String, val: Variant) -> void:
	_glints_mat.set_shader_parameter(param, val)
	_ribbons_mat.set_shader_parameter(param, val)
	_comets_mat.set_shader_parameter(param, val)

func _push_motion() -> void:
	var cycle := floorf(_sheen_travel / SHEEN_CYCLE_M)
	var angle := cycle * 2.39996
	var direction := Vector3(cos(angle), 0.35 * sin(angle * 1.7), sin(angle)).normalized()
	var in_cycle := _sheen_travel - cycle * SHEEN_CYCLE_M
	var wave_turn := (int(cycle) % 2) == 1
	var sheen_val := 0.0 if wave_turn else sheen
	var rate := maxf(SHEEN_M_PER_S * sheen_speed, 0.001)
	for mat: ShaderMaterial in [_glints_mat, _ribbons_mat]:
		mat.set_shader_parameter("uWaveSpeed", rate)
		mat.set_shader_parameter("uSheenDir", direction)
		mat.set_shader_parameter("uSheenPos", in_cycle + SHEEN_START_M)
		mat.set_shader_parameter("uSheen", sheen_val)
	if wave_turn and in_cycle >= WAVE_AT_CYCLE_M and not is_equal_approx(_wave_cycle, cycle):
		_wave_cycle = cycle
		var b := _fly_cam.global_basis
		var off := Vector2(sin(angle * 3.1) * 4.0, cos(angle * 2.3) * 2.5)
		var origin := _fly_cam.global_position + (-b.z) * WAVE_DISTANCE_M + b.x * off.x + b.y * off.y
		var age := (in_cycle - WAVE_AT_CYCLE_M) / rate
		_ripples[_ripple_next] = Vector4(origin.x, origin.y, origin.z, _clock - age)
		_ripple_next = (_ripple_next + 1) % RIPPLE_SLOTS
		_push_ripples()
	_ribbons_mat.set_shader_parameter("uTwistPhase", _twist_phase)
	_comets_mat.set_shader_parameter("uCometTime", _comet_time)

func _push_ripples() -> void:
	_glints_mat.set_shader_parameter("uRipples", _ripples)
	_ribbons_mat.set_shader_parameter("uRipples", _ripples)

static func _get_glints_mesh() -> ArrayMesh:
	if _cached_glints_mesh != null:
		return _cached_glints_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var custom := PackedFloat32Array()
	verts.resize(POINTS)
	norms.resize(POINTS)
	custom.resize(POINTS * 4)
	for i: int in POINTS:
		verts[i] = Vector3(rng.randf(), rng.randf(), rng.randf()) * FIELD_SIZE
		norms[i] = Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var c := i * 4
		custom[c] = rng.randf()
		custom[c + 1] = rng.randf()
		custom[c + 2] = rng.randf()
		custom[c + 3] = rng.randf()
	_cached_glints_mesh = _points_mesh(verts, norms, PackedFloat32Array(), custom)
	return _cached_glints_mesh

static func _get_ribbons_mesh() -> ArrayMesh:
	if _cached_ribbons_mesh != null:
		return _cached_ribbons_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 7
	var total := RIBBONS * RIBBON_POINTS
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tangs := PackedFloat32Array()
	var custom := PackedFloat32Array()
	verts.resize(total)
	norms.resize(total)
	tangs.resize(total * 4)
	custom.resize(total * 4)
	for r: int in RIBBONS:
		var center := Vector3(rng.randf(), rng.randf(), rng.randf()) * FIELD_SIZE
		var axis := Vector3(rng.randfn(), rng.randfn() * 0.6, rng.randfn()).normalized()
		var side := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
		var lift := axis.cross(side).normalized()
		var bend_a := rng.randf_range(0.8, 1.8)
		var bend_b := rng.randf_range(0.5, 1.4)
		var waves := rng.randf_range(0.7, 1.6)
		var rseed := (float(r) + 0.5) / float(RIBBONS)
		for j: int in RIBBON_POINTS:
			var i := r * RIBBON_POINTS + j
			var u := rng.randf()
			var v := rng.randf_range(-1.0, 1.0)
			if rng.randf() < 0.3:
				v = signf(v) * rng.randf_range(0.9, 1.0)
			var p := _spine(center, axis, side, lift, bend_a, bend_b, waves, u)
			var ahead := _spine(center, axis, side, lift, bend_a, bend_b, waves, u + 0.002)
			var t := (ahead - p).normalized()
			var n0 := (lift - t * lift.dot(t)).normalized()
			verts[i] = p
			norms[i] = t
			var c := i * 4
			tangs[c] = n0.x
			tangs[c + 1] = n0.y
			tangs[c + 2] = n0.z
			tangs[c + 3] = 1.0
			custom[c] = u
			custom[c + 1] = v
			custom[c + 2] = rseed
			custom[c + 3] = rng.randf()
	_cached_ribbons_mesh = _points_mesh(verts, norms, tangs, custom)
	return _cached_ribbons_mesh

static func _get_comets_mesh() -> ArrayMesh:
	if _cached_comets_mesh != null:
		return _cached_comets_mesh
	var total := COMETS * COMET_TRAIL
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var custom := PackedFloat32Array()
	verts.resize(total)
	norms.resize(total)
	custom.resize(total * 4)
	for c: int in COMETS:
		for j: int in COMET_TRAIL:
			var i := c * COMET_TRAIL + j
			norms[i] = Vector3.UP
			var k := i * 4
			custom[k] = (float(c) + 0.5) / float(COMETS)
			custom[k + 1] = float(j) / float(COMET_TRAIL - 1)
	_cached_comets_mesh = _points_mesh(verts, norms, PackedFloat32Array(), custom)
	return _cached_comets_mesh

static func _spine(center: Vector3, axis: Vector3, side: Vector3, lift: Vector3, bend_a: float, bend_b: float, waves: float, u: float) -> Vector3:
	return center + axis * (u - 0.5) * RIBBON_LENGTH + side * sin(u * PI * waves) * bend_a + lift * sin(u * TAU * waves * 0.7 + 1.3) * bend_b

static func _points_mesh(verts: PackedVector3Array, norms: PackedVector3Array, tangs: PackedFloat32Array, custom: PackedFloat32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	if not tangs.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangs
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	var mesh := ArrayMesh.new()
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays, [], {}, flags)
	mesh.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	return mesh
