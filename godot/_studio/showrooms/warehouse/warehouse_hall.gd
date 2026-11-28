extends Node3D

const TRIPOD_AT := Vector3(2.35, 0.0, 0.45)
const CONCRETE_SHADER := preload("res://_studio/showrooms/warehouse/concrete.gdshader")
const SHEET_SHADER := preload("res://_studio/showrooms/warehouse/sheet.gdshader")
const GRIME_SHADER := preload("res://_studio/showrooms/warehouse/grime.gdshader")

@export_group("Warehouse Lighting")
@export_range(0.0, 24.0, 0.2) var lamp_energy: float = 11.0:
	set(v):
		lamp_energy = v
		_apply_live_settings()
@export var lamp_color: Color = Color("#ffc993"):
	set(v):
		lamp_color = v
		_apply_live_settings()
@export_range(0.0, 1.5, 0.02) var ambient_energy: float = 0.11:
	set(v):
		ambient_energy = v
		_apply_live_settings()
@export_range(0.0, 0.12, 0.002) var fog_density: float = 0.034:
	set(v):
		fog_density = v
		_apply_live_settings()
@export_range(0.0, 1.0, 0.05) var puddles: float = 1.0:
	set(v):
		puddles = v
		_apply_live_settings()
@export var dust_enabled: bool = true:
	set(v):
		dust_enabled = v
		_apply_live_settings()
@export var single_key_light: bool = false:
	set(v):
		single_key_light = v
		_apply_live_settings()
@export var dof_enabled: bool = true

var _set: Node3D
var _floor_mat: ShaderMaterial
var _scaled: Array[ShaderMaterial] = []
var _lamp: SpotLight3D
var _bays: Array[OmniLight3D] = []
var _bounce: OmniLight3D
var _spill: OmniLight3D
var _dust: GPUParticles3D
var _head: Node3D
var _tilt: Node3D
var _world_env: WorldEnvironment
var _reach: float = 1.0
var _last_radius: float = 1.5
var _last_shadows: bool = true
var _built: bool = false
var _dof_attrs: CameraAttributesPractical
var _dof_radius: float = 1.5
var _dof_focus_depth: float = 3.8

const DOF_BEHIND_FOCUS := 1.7

func _ready() -> void:
	_ensure_built()
	configure_for_asset(Vector3.ZERO, 1.5, 0.0, true)

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_world_env = get_node_or_null("WorldEnvironment") as WorldEnvironment
	if _world_env == null:
		_world_env = WorldEnvironment.new()
		_world_env.name = "WorldEnvironment"
		add_child(_world_env)
	if _world_env.environment == null:
		_world_env.environment = Environment.new()

	_set = Node3D.new()
	_set.name = "HallGeometry"
	add_child(_set)

	_lamp = SpotLight3D.new()
	_lamp.name = "WorkLamp"
	_lamp.light_color = lamp_color
	_lamp.shadow_enabled = true
	_lamp.shadow_blur = 1.4
	_lamp.spot_angle_attenuation = 0.55
	_lamp.spot_attenuation = 1.2
	_lamp.light_volumetric_fog_energy = 3.5

	_bounce = OmniLight3D.new()
	_bounce.name = "Bounce"
	_bounce.light_color = Color("#e0a878")
	_bounce.omni_attenuation = 1.4
	_bounce.light_volumetric_fog_energy = 0.0
	_bounce.light_specular = 0.1

	_spill = OmniLight3D.new()
	_spill.name = "Spill"
	_spill.light_color = lamp_color
	_spill.omni_attenuation = 2.0
	_spill.light_volumetric_fog_energy = 0.4
	_spill.light_specular = 0.6

	_head = Node3D.new()
	_head.name = "LampHead"
	_tilt = Node3D.new()
	_tilt.name = "Tilt"

	_dust = _build_dust()
	_build_hall()

func configure_for_asset(center: Vector3, radius: float, ground_y: float, shadows: bool) -> void:
	_ensure_built()
	_last_radius = maxf(radius, 0.5)
	_last_shadows = shadows
	_reach = 1.0
	var s := _reach
	var origin := Vector3(center.x, ground_y, center.z)
	_set.position = origin
	_set.scale = Vector3.ONE * s
	for mat: ShaderMaterial in _scaled:
		mat.set_shader_parameter("set_scale", s)

	var aim := Vector3(center.x, ground_y + maxf(_last_radius * 0.38, 0.25), center.z)
	var mount := origin + Vector3(TRIPOD_AT.x, 2.55, TRIPOD_AT.z) * s
	var beam := (aim - mount).normalized()
	var flat_beam := Vector3(beam.x, 0.0, beam.z)
	if flat_beam.length_squared() < 0.0001:
		flat_beam = Vector3.FORWARD
	_head.transform = Transform3D(Basis.looking_at(flat_beam, Vector3.UP).scaled(Vector3.ONE * s), mount)
	_tilt.rotation = Vector3(asin(clampf(beam.y, -0.99, 0.99)), 0.0, 0.0)
	_lamp.transform = Transform3D(Basis.looking_at(beam, Vector3.UP), mount + beam * 0.1 * s)
	_lamp.spot_range = 18.0 * s
	_lamp.spot_angle = 36.0
	_lamp.light_size = 0.22 * s
	_lamp.shadow_enabled = shadows

	var flat_aim := Vector3(aim.x, ground_y, aim.z)
	var flat_mount := Vector3(mount.x, ground_y, mount.z)
	var pool := flat_aim + (flat_mount - flat_aim) * 0.35
	_bounce.position = pool + Vector3.UP * 0.35 * s
	_bounce.omni_range = 4.5 * s
	_bounce.light_energy = 0.8

	_spill.position = mount - beam * 0.2 * s - Vector3.UP * 0.75 * s
	_spill.omni_range = 1.4 * s
	_spill.light_energy = 0.22

	for bay: OmniLight3D in _bays:
		bay.omni_range = 9.0 * s
		bay.shadow_enabled = false

	_apply_live_settings()

func get_camera_attributes(radius: float) -> CameraAttributes:
	if not dof_enabled:
		return null
	_dof_radius = maxf(radius, 0.5)
	if _dof_attrs == null:
		_dof_attrs = CameraAttributesPractical.new()
		_dof_attrs.dof_blur_far_enabled = true
		_dof_attrs.dof_blur_amount = 0.07
	_apply_dof()
	return _dof_attrs

func update_from_camera(cam: Camera3D, focus_point: Vector3, _distance: float) -> void:
	if cam == null:
		return
	_dof_focus_depth = maxf((focus_point - cam.global_position).dot(-cam.global_basis.z), 0.1)
	_apply_dof()

func _apply_dof() -> void:
	if _dof_attrs == null:
		return
	_dof_attrs.dof_blur_far_distance = _dof_focus_depth + _dof_radius * DOF_BEHIND_FOCUS
	_dof_attrs.dof_blur_far_transition = maxf(_dof_radius * 5.0, _dof_focus_depth * 2.0)

func _apply_live_settings() -> void:
	if not _built:
		return
	_lamp.light_energy = lamp_energy
	_lamp.light_color = lamp_color
	_spill.light_color = lamp_color
	_bounce.visible = not single_key_light
	_spill.visible = not single_key_light
	for bay: OmniLight3D in _bays:
		bay.visible = not single_key_light
	if _floor_mat != null:
		_floor_mat.set_shader_parameter("puddles", puddles)
	if _dust != null:
		_dust.visible = dust_enabled
		_dust.emitting = dust_enabled
	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("#070605")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("#6b5643")
		env.ambient_light_energy = ambient_energy
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.15
		env.ssao_enabled = true
		env.ssao_radius = 1.1 * _reach
		env.ssao_intensity = 2.2
		env.volumetric_fog_enabled = fog_density > 0.0005
		env.volumetric_fog_density = fog_density / maxf(_reach, 0.25)
		env.volumetric_fog_albedo = Color("#d9c7ae")
		env.volumetric_fog_anisotropy = 0.55
		env.volumetric_fog_length = 40.0 * _reach
		env.volumetric_fog_ambient_inject = 0.35

func _make_mat(shader: Shader, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	for k: Variant in params.keys():
		m.set_shader_parameter(str(k), params[k])
	_scaled.append(m)
	return m

func _grime(hex: String, metallic: float, roughness: float, wear: float = 0.3) -> ShaderMaterial:
	return _make_mat(GRIME_SHADER, {
		"tint": Color(hex),
		"metallic": metallic,
		"roughness": roughness,
		"wear": wear,
	})

func _add_box(parent: Node3D, center: Vector3, size: Vector3, material: Material, basis: Basis = Basis.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.transform = Transform3D(basis, center)
	parent.add_child(mi)
	return mi

func _add_wall(center: Vector3, size: Vector2, inward: Vector3, material: Material) -> void:
	var up := Vector3.FORWARD if absf(inward.y) > 0.5 else Vector3.UP
	var basis := Basis.looking_at(-inward, up)
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size
	mi.mesh = qm
	mi.material_override = material
	mi.transform = Transform3D(basis, center)
	_set.add_child(mi)

func _add_rod(parent: Node3D, from: Vector3, to: Vector3, radius: float, material: Material, sides: int = 10) -> MeshInstance3D:
	var length := from.distance_to(to)
	if length < 0.0001:
		return null
	var up := (to - from) / length
	var side := Vector3.RIGHT if absf(up.dot(Vector3.FORWARD)) > 0.95 else Vector3.FORWARD
	var x := up.cross(side).normalized()
	var basis := Basis(x, up, x.cross(up))
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = sides
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = material
	mi.transform = Transform3D(basis, (from + to) * 0.5)
	parent.add_child(mi)
	return mi

func _add_beam(parent: Node3D, from: Vector3, to: Vector3, depth: float, width: float, material: Material) -> void:
	var length := from.distance_to(to)
	if length < 0.0001:
		return
	var dir := (to - from) / length
	var up := Vector3.FORWARD if absf(dir.y) > 0.9 else Vector3.UP
	var basis := Basis.looking_at(dir, up)
	var mid := (from + to) * 0.5
	var y := basis.y
	_add_box(parent, mid, Vector3(width * 0.12, depth, length), material, basis)
	_add_box(parent, mid + y * (depth * 0.5 - 0.01), Vector3(width, 0.02, length), material, basis)
	_add_box(parent, mid - y * (depth * 0.5 - 0.01), Vector3(width, 0.02, length), material, basis)

func _build_hall() -> void:
	var left := -16.0
	var right := 16.0
	var back := -24.0
	var front := 14.0
	var roof := 10.0

	_floor_mat = _make_mat(CONCRETE_SHADER, {"puddles": puddles})
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(right - left, front - back)
	var floor_node := MeshInstance3D.new()
	floor_node.name = "ConcreteFloor"
	floor_node.mesh = floor_mesh
	floor_node.material_override = _floor_mat
	floor_node.position = Vector3(0.0, -0.002, (front + back) * 0.5)
	_set.add_child(floor_node)

	var block := _make_mat(CONCRETE_SHADER, {"tint": Color("#5d5a55"), "puddles": 0.0})
	var sheet := _make_mat(SHEET_SHADER, {"tint": Color("#59606a"), "along": Vector3.FORWARD})
	var sheet_x := _make_mat(SHEET_SHADER, {"tint": Color("#59606a"), "along": Vector3.RIGHT})
	var roof_sheet := _make_mat(SHEET_SHADER, {"tint": Color("#2b2d30"), "along": Vector3.RIGHT, "pitch": 0.25})

	for pair: Array in [[left, Vector3.RIGHT], [right, Vector3.LEFT]]:
		var x: float = pair[0]
		var inward: Vector3 = pair[1]
		_add_wall(Vector3(x, 1.25, (front + back) * 0.5), Vector2(front - back, 2.5), inward, block)
		_add_wall(Vector3(x, 2.5 + (roof - 2.5) * 0.5, (front + back) * 0.5), Vector2(front - back, roof - 2.5), inward, sheet)

	for pair2: Array in [[back, Vector3.BACK], [front, Vector3.FORWARD]]:
		var z: float = pair2[0]
		var inward2: Vector3 = pair2[1]
		_add_wall(Vector3(0.0, 1.25, z), Vector2(right - left, 2.5), inward2, block)
		_add_wall(Vector3(0.0, 2.5 + (roof - 2.5) * 0.5, z), Vector2(right - left, roof - 2.5), inward2, sheet_x)

	var door := _make_mat(SHEET_SHADER, {"tint": Color("#8a7b5c"), "along": Vector3.UP, "pitch": 0.12, "metallic": 0.3})
	_add_box(_set, Vector3(-4.0, 2.6, back + 0.2), Vector3(6.0, 5.2, 0.12), door)
	_add_box(_set, Vector3(-4.0, 5.35, back + 0.3), Vector3(6.4, 0.5, 0.3), _grime("#2f3236", 0.6, 0.5))
	_add_wall(Vector3(0.0, roof, (front + back) * 0.5), Vector2(right - left, front - back), Vector3.DOWN, roof_sheet)

	var steel := _grime("#3d434b", 0.65, 0.5, 0.35)
	var z_pos := back + 2.0
	while z_pos <= front - 1.0:
		_add_beam(_set, Vector3(left + 0.35, 0.0, z_pos), Vector3(left + 0.35, roof - 0.4, z_pos), 0.3, 0.3, steel)
		_add_beam(_set, Vector3(right - 0.35, 0.0, z_pos), Vector3(right - 0.35, roof - 0.4, z_pos), 0.3, 0.3, steel)
		_add_beam(_set, Vector3(left + 0.35, roof - 0.55, z_pos), Vector3(0.0, roof - 0.15, z_pos), 0.5, 0.22, steel)
		_add_beam(_set, Vector3(0.0, roof - 0.15, z_pos), Vector3(right - 0.35, roof - 0.55, z_pos), 0.5, 0.22, steel)
		z_pos += 6.0

	var x_pos := left + 2.0
	while x_pos < right - 1.0:
		_add_box(_set, Vector3(x_pos, roof - 0.2 - absf(x_pos) / 16.0 * 0.4, (front + back) * 0.5), Vector3(0.12, 0.18, front - back), steel)
		x_pos += 4.0

	for at: Vector3 in [Vector3(-7.0, roof - 1.6, -14.0), Vector3(6.0, roof - 1.6, -8.0), Vector3(-11.0, roof - 1.6, 4.0)]:
		_build_bay_lamp(at, steel)

	_build_tripod()
	add_child(_lamp)
	add_child(_bounce)
	add_child(_spill)
	_set.add_child(_dust)

func _build_bay_lamp(at: Vector3, steel: Material) -> void:
	_add_rod(_set, at, at + Vector3.UP * 1.4, 0.008, steel, 5)
	var shade_m := CylinderMesh.new()
	shade_m.top_radius = 0.12
	shade_m.bottom_radius = 0.32
	shade_m.height = 0.3
	shade_m.radial_segments = 18
	var shade := MeshInstance3D.new()
	shade.mesh = shade_m
	shade.material_override = _grime("#22252a", 0.6, 0.45)
	shade.position = at
	_set.add_child(shade)

	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("#1a120a")
	glow.emission_enabled = true
	glow.emission = Color("#ffb070")
	glow.emission_energy_multiplier = 6.0
	var bulb_m := CylinderMesh.new()
	bulb_m.top_radius = 0.28
	bulb_m.bottom_radius = 0.28
	bulb_m.height = 0.02
	bulb_m.radial_segments = 18
	var bulb := MeshInstance3D.new()
	bulb.mesh = bulb_m
	bulb.material_override = glow
	bulb.position = at - Vector3.UP * 0.15
	_set.add_child(bulb)

	var light := OmniLight3D.new()
	light.light_color = Color("#ff9e58")
	light.light_energy = 0.7
	light.omni_attenuation = 1.6
	light.position = at - Vector3.UP * 0.4
	light.light_volumetric_fog_energy = 0.6
	_set.add_child(light)
	_bays.append(light)

func _build_tripod() -> void:
	var black := _grime("#17181a", 0.4, 0.5, 0.3)
	var alloy := _grime("#8f9399", 0.85, 0.32, 0.2)
	var yellow := _grime("#e2a61a", 0.15, 0.4, 0.35)
	var cable := _grime("#d8521c", 0.0, 0.55, 0.3)
	var tripod := Node3D.new()
	tripod.name = "Tripod"
	tripod.position = TRIPOD_AT
	_set.add_child(tripod)

	var hub := Vector3(0.0, 1.05, 0.0)
	for i: int in 3:
		var ang := deg_to_rad(30.0 + float(i) * 120.0)
		var foot := Vector3(cos(ang) * 0.95, 0.02, sin(ang) * 0.95)
		_add_rod(tripod, hub, foot, 0.022, black)
		_add_rod(tripod, foot, foot + (hub - foot).normalized() * 0.5, 0.026, alloy)
		_add_box(tripod, foot + Vector3.UP * 0.012, Vector3(0.07, 0.024, 0.07), black)
		_add_rod(tripod, Vector3(0.0, 0.55, 0.0), foot.lerp(hub, 0.42), 0.01, alloy, 6)
	_add_rod(tripod, Vector3(0.0, 0.5, 0.0), Vector3(0.0, 1.65, 0.0), 0.032, black)
	_add_rod(tripod, Vector3(0.0, 1.65, 0.0), Vector3(0.0, 2.62, 0.0), 0.022, alloy)
	_add_box(tripod, Vector3(0.0, 1.05, 0.0), Vector3(0.12, 0.1, 0.12), black)
	_add_box(tripod, Vector3(0.0, 1.66, 0.0), Vector3(0.08, 0.06, 0.08), black)
	_add_rod(tripod, Vector3(0.08, 1.66, 0.0), Vector3(0.16, 1.66, 0.0), 0.01, black, 6)

	add_child(_head)
	_head.add_child(_tilt)
	_add_box(_head, Vector3(0.0, -0.27, 0.0), Vector3(0.6, 0.03, 0.045), black)
	_add_box(_head, Vector3(0.0, -0.31, 0.0), Vector3(0.05, 0.06, 0.05), black)
	for side_val: float in [-1.0, 1.0]:
		_add_box(_head, Vector3(side_val * 0.285, -0.13, 0.0), Vector3(0.03, 0.3, 0.045), black)
		_add_rod(_head, Vector3(side_val * 0.27, 0.0, 0.0), Vector3(side_val * 0.31, 0.0, 0.0), 0.03, black, 12)
	_add_box(_tilt, Vector3(0.0, 0.0, 0.01), Vector3(0.5, 0.38, 0.13), yellow)
	for side_val2: float in [-1.0, 1.0]:
		_add_box(_tilt, Vector3(side_val2 * 0.245, 0.0, -0.062), Vector3(0.03, 0.4, 0.02), black)
		_add_box(_tilt, Vector3(0.0, side_val2 * 0.185, -0.062), Vector3(0.52, 0.03, 0.02), black)

	var reflector := StandardMaterial3D.new()
	reflector.albedo_color = Color("#d9cdb8")
	reflector.metallic = 1.0
	reflector.roughness = 0.18
	reflector.emission_enabled = true
	reflector.emission = Color("#ffd8a8")
	reflector.emission_energy_multiplier = 7.0
	_add_box(_tilt, Vector3(0.0, 0.0, -0.058), Vector3(0.46, 0.34, 0.006), reflector)

	var tube := StandardMaterial3D.new()
	tube.albedo_color = Color.WHITE
	tube.emission_enabled = true
	tube.emission = Color("#fff0dc")
	tube.emission_energy_multiplier = 24.0
	_add_rod(_tilt, Vector3(-0.17, 0.0, -0.075), Vector3(0.17, 0.0, -0.075), 0.007, tube, 8)
	for side_val3: float in [-1.0, 1.0]:
		_add_box(_tilt, Vector3(side_val3 * 0.18, 0.0, -0.075), Vector3(0.025, 0.03, 0.02), alloy)

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(1.0, 0.95, 0.88, 0.12)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.04
	glass.metallic = 0.2
	_add_box(_tilt, Vector3(0.0, 0.0, -0.074), Vector3(0.46, 0.34, 0.004), glass)

	for i: int in 5:
		_add_rod(_tilt, Vector3(-0.24, -0.15 + float(i) * 0.075, -0.09), Vector3(0.24, -0.15 + float(i) * 0.075, -0.09), 0.004, black, 6)
	for side_val4: float in [-1.0, 1.0]:
		_add_box(_tilt, Vector3(side_val4 * 0.24, 0.0, -0.085), Vector3(0.012, 0.36, 0.025), black)
	for j: int in 11:
		_add_box(_tilt, Vector3(-0.225 + float(j) * 0.045, 0.0, 0.1), Vector3(0.01, 0.34, 0.06), yellow)
	_add_box(_tilt, Vector3(0.0, 0.215, 0.0), Vector3(0.05, 0.05, 0.04), black)
	_add_rod(_tilt, Vector3(-0.12, 0.26, 0.0), Vector3(0.12, 0.26, 0.0), 0.012, black, 8)
	_add_rod(_tilt, Vector3(-0.12, 0.19, 0.0), Vector3(-0.12, 0.26, 0.0), 0.01, black, 6)
	_add_rod(_tilt, Vector3(0.12, 0.19, 0.0), Vector3(0.12, 0.26, 0.0), 0.01, black, 6)

	var path: Array[Vector3] = [
		Vector3(0.03, 2.4, 0.03),
		Vector3(0.03, 0.6, 0.03),
		Vector3(0.12, 0.012, -0.16),
		Vector3(1.1, 0.012, -1.3),
		Vector3(1.6, 0.012, -3.4),
		Vector3(3.6, 0.012, -6.0),
		Vector3(4.4, 0.012, -10.5),
	]
	for k: int in path.size() - 1:
		_add_rod(tripod, path[k], path[k + 1], 0.009, cable, 6)

func _build_dust() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(2.4, 1.5, 2.4)
	process.gravity = Vector3(0.0, -0.004, 0.0)
	process.initial_velocity_min = 0.005
	process.initial_velocity_max = 0.03
	process.direction = Vector3.UP
	process.spread = 180.0
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.3
	process.turbulence_noise_scale = 2.5
	process.scale_min = 0.4
	process.scale_max = 1.2

	var mote := StandardMaterial3D.new()
	mote.albedo_color = Color(1.0, 0.95, 0.88, 0.55)
	mote.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mote.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mote.roughness = 1.0

	var quad := QuadMesh.new()
	quad.size = Vector2(0.006, 0.006)
	quad.material = mote

	var gp := GPUParticles3D.new()
	gp.name = "Dust"
	gp.amount = 260
	gp.lifetime = 14.0
	gp.preprocess = 14.0
	gp.process_material = process
	gp.draw_pass_1 = quad
	gp.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 6.0, 8.0))
	gp.position = Vector3(-1.0, 1.5, 0.6)
	return gp
