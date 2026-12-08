class_name WorldBendAdapter
extends RefCounted

const SHADER_OPAQUE := preload("res://_studio/showrooms/25d_miniature/bent_standard.gdshader")
const SHADER_TWOSIDED := preload("res://_studio/showrooms/25d_miniature/bent_standard_twosided.gdshader")

const INJECT_UNIFORMS := """
uniform vec3 _wb_origin = vec3(0.0, 0.0, 0.0);
uniform vec3 _wb_forward = vec3(0.0, 0.0, -1.0);
uniform vec3 _wb_params = vec3(1.0, 16.0, 3.0);

vec3 _wb_rotate(vec3 _wb_v, vec3 _wb_axis, float _wb_s, float _wb_c) {
	return _wb_v * _wb_c + cross(_wb_axis, _wb_v) * _wb_s + _wb_axis * dot(_wb_axis, _wb_v) * (1.0 - _wb_c);
}

void _wb_apply_world(inout vec3 _wb_pos, inout vec3 _wb_norm) {
	float _wb_amount = _wb_params.x;
	if (_wb_amount < 0.0005) {
		return;
	}
	float _wb_radius = max(_wb_params.y, 1.0) / _wb_amount;
	vec2 _wb_fwd = _wb_forward.xz;
	float _wb_fwd_len = length(_wb_fwd);
	_wb_fwd = _wb_fwd_len > 0.0001 ? _wb_fwd / _wb_fwd_len : vec2(0.0, -1.0);
	vec2 _wb_right = vec2(-_wb_fwd.y, _wb_fwd.x);
	vec2 _wb_rel = _wb_pos.xz - _wb_origin.xz;
	float _wb_depth = dot(_wb_rel, _wb_fwd);
	float _wb_side = dot(_wb_rel, _wb_right);
	float _wb_dist = abs(_wb_depth);
	float _wb_flat_radius = max(_wb_params.z, 0.0);
	if (_wb_dist <= _wb_flat_radius + 0.0001) {
		return;
	}
	vec2 _wb_dir = _wb_depth > 0.0 ? _wb_fwd : -_wb_fwd;
	float _wb_theta = min((_wb_dist - _wb_flat_radius) / _wb_radius, 3.0);
	float _wb_s = sin(_wb_theta);
	float _wb_c = cos(_wb_theta);
	float _wb_h = _wb_pos.y - _wb_origin.y;
	_wb_pos.xz = _wb_origin.xz + _wb_right * _wb_side + _wb_dir * (_wb_flat_radius + (_wb_radius + _wb_h) * _wb_s);
	_wb_pos.y = _wb_origin.y + (_wb_radius + _wb_h) * _wb_c - _wb_radius;
	vec3 _wb_axis = vec3(_wb_dir.y, 0.0, -_wb_dir.x);
	_wb_norm = normalize(_wb_rotate(_wb_norm, _wb_axis, _wb_s, _wb_c));
}
"""

const INJECT_CAMERA_FADE := """
uniform bool _cf_enabled = false;
uniform vec3 _cf_cam_pos = vec3(0.0, 0.0, 0.0);
uniform vec3 _cf_target = vec3(0.0, 0.0, 0.0);
uniform vec4 _cf_params = vec4(0.85, 2.6, 0.0, 0.0);
varying vec3 _cf_wpos;
varying vec3 _cf_wnorm;

float _cf_visibility(vec3 _cf_p, vec3 _cf_n) {
	if (!_cf_enabled) {
		return 1.0;
	}
	float _cf_seg_len = length(_cf_target - _cf_cam_pos);
	float _cf_cam_dist = length(_cf_p - _cf_cam_pos);
	float _cf_near_max = min(_cf_params.y, max(_cf_seg_len * 0.72, 0.65));
	float _cf_near_min = min(_cf_params.x, _cf_near_max * 0.42);
	float _cf_n_len = length(_cf_n);
	bool _cf_cam_above = _cf_cam_pos.y > _cf_params.w + 0.12;
	bool _cf_is_floor = _cf_cam_above && _cf_n.y > 0.72 * _cf_n_len && abs(_cf_p.y - _cf_params.w) < 0.45;
	float _cf_prox_min = _cf_is_floor ? 0.15 : _cf_near_min;
	float _cf_prox_max = _cf_is_floor ? 0.40 : _cf_near_max;
	return smoothstep(_cf_prox_min, _cf_prox_max, _cf_cam_dist);
}

float _cf_ign(vec2 _cf_px) {
	return fract(52.9829189 * fract(dot(_cf_px, vec2(0.06711056, 0.00583715))));
}
"""

var cull_margin: float = 16.0
var wrap_custom_shaders: bool = true
var camera_fade_enabled: bool = false
var coarse_area_per_vertex: float = 6.0

var _bent_materials: Array[ShaderMaterial] = []
var _standard_cache: Dictionary = {}
var _custom_cache: Dictionary = {}
static var _compiled_shader_cache: Dictionary = {}
var _restores: Array[Dictionary] = []
var _custom_pairs: Array[Dictionary] = []
var _last_origin: Vector3 = Vector3.ZERO
var _last_forward: Vector3 = Vector3.FORWARD
var _last_params: Vector3 = Vector3(1.0, 16.0, 3.0)
var _last_cf_enabled: bool = false
var _last_cf_cam_pos: Vector3 = Vector3.ZERO
var _last_cf_target: Vector3 = Vector3.ZERO
var _last_cf_params: Vector4 = Vector4(0.85, 2.6, 0.0, 0.0)
var _stats: Dictionary = {}

func get_stats() -> Dictionary:
	return _stats.duplicate(true)

func register_external_bent_material(mat: ShaderMaterial) -> void:
	if mat != null and not _bent_materials.has(mat):
		_bent_materials.append(mat)
		_push_single(mat)

func adapt_subtree(root_node: Node) -> Dictionary:
	restore_all()
	_stats = {
		"converted_standard": 0,
		"wrapped_custom": 0,
		"skipped_transparent": 0,
		"skipped_custom": 0,
		"skipped_unsupported_nodes": [],
		"coarse_meshes": [],
		"details": [],
	}
	if root_node == null or not is_instance_valid(root_node):
		return _stats.duplicate(true)
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n.is_in_group(&"world_bend_skip"):
			continue
		_adapt_node(n)
		for ch: Node in n.get_children(true):
			stack.append(ch)
	push_parameters(_last_origin, _last_forward, _last_params)
	return _stats.duplicate(true)

func restore_all() -> void:
	for i: int in range(_restores.size() - 1, -1, -1):
		var rec: Dictionary = _restores[i]
		var obj: Variant = rec.get("node")
		if not is_instance_valid(obj):
			continue
		var kind := str(rec.get("kind", ""))
		match kind:
			"surface_override":
				(obj as MeshInstance3D).set_surface_override_material(int(rec["surface"]), rec["prev"])
			"material_override":
				(obj as GeometryInstance3D).material_override = rec["prev"]
			"cull_margin":
				(obj as GeometryInstance3D).extra_cull_margin = float(rec["prev"])
			"csg_material":
				(obj as CSGPrimitive3D).material = rec["prev"]
			"multimesh_mesh":
				var mmi := obj as MultiMeshInstance3D
				if mmi.multimesh != null:
					mmi.multimesh.mesh = rec["prev"]
	_restores.clear()
	_standard_cache.clear()
	_custom_cache.clear()
	_custom_pairs.clear()
	var keep: Array[ShaderMaterial] = []
	for mat: ShaderMaterial in _bent_materials:
		if is_instance_valid(mat) and bool(mat.get_meta("_wb_external", false)):
			keep.append(mat)
	_bent_materials = keep

func push_parameters(origin: Vector3, forward: Vector3, params: Vector3) -> void:
	_last_origin = origin
	_last_forward = forward
	_last_params = params
	for mat: ShaderMaterial in _bent_materials:
		if is_instance_valid(mat):
			_push_single(mat)
	if ProjectSettings.has_setting("shader_globals/bend_origin"):
		RenderingServer.global_shader_parameter_set(&"bend_origin", origin)
	if ProjectSettings.has_setting("shader_globals/bend_forward"):
		RenderingServer.global_shader_parameter_set(&"bend_forward", Vector3(forward.x, 0.0, forward.z))
	if ProjectSettings.has_setting("shader_globals/bend_params"):
		RenderingServer.global_shader_parameter_set(&"bend_params", params)

func sync_wrapped_uniforms() -> int:
	var copied := 0
	for pair: Dictionary in _custom_pairs:
		var orig: ShaderMaterial = pair["orig"]
		var wrapped: ShaderMaterial = pair["wrapped"]
		if not is_instance_valid(orig) or not is_instance_valid(wrapped):
			continue
		var last_seen: Dictionary = pair["last"]
		for uname: StringName in (pair["names"] as Array[StringName]):
			var val: Variant = orig.get_shader_parameter(uname)
			if val == null:
				continue
			var prev: Variant = last_seen.get(uname)
			if typeof(prev) != typeof(val) or prev != val:
				wrapped.set_shader_parameter(uname, val)
				last_seen[uname] = val
				copied += 1
	return copied

static func _uniform_names(shader: Shader) -> Array[StringName]:
	var names: Array[StringName] = []
	for u: Dictionary in shader.get_shader_uniform_list():
		var uname := str(u.get("name", ""))
		if not uname.is_empty():
			names.append(StringName(uname))
	return names

func push_camera_fade(cam_pos: Vector3, target: Vector3, floor_y: float, enabled: bool = true) -> void:
	_last_cf_enabled = camera_fade_enabled and enabled
	_last_cf_cam_pos = cam_pos
	_last_cf_target = target
	_last_cf_params = Vector4(0.85, 2.6, 0.0, floor_y)
	for mat: ShaderMaterial in _bent_materials:
		if is_instance_valid(mat):
			_push_camera_fade_single(mat)

func _push_camera_fade_single(mat: ShaderMaterial) -> void:
	if bool(mat.get_meta("_wb_custom_wrapped", false)) and not bool(mat.get_meta("_cf_injected", false)):
		return
	mat.set_shader_parameter(&"_cf_enabled", _last_cf_enabled)
	if _last_cf_enabled:
		mat.set_shader_parameter(&"_cf_cam_pos", _last_cf_cam_pos)
		mat.set_shader_parameter(&"_cf_target", _last_cf_target)
		mat.set_shader_parameter(&"_cf_params", _last_cf_params)

func _push_single(mat: ShaderMaterial) -> void:
	if bool(mat.get_meta("_wb_custom_wrapped", false)):
		mat.set_shader_parameter(&"_wb_origin", _last_origin)
		mat.set_shader_parameter(&"_wb_forward", _last_forward)
		mat.set_shader_parameter(&"_wb_params", _last_params)
	else:
		mat.set_shader_parameter(&"bend_origin", _last_origin)
		mat.set_shader_parameter(&"bend_forward", _last_forward)
		mat.set_shader_parameter(&"bend_params", _last_params)
	_push_camera_fade_single(mat)

func _adapt_node(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if (mi.layers & 1) == 0:
			_stats["skipped_custom"] = int(_stats["skipped_custom"]) + 1
			(_stats["details"] as Array).append("Skipped offscreen pass mesh on %s (layers=%d)" % [str(mi.name), mi.layers])
			return
		var touched := false
		if mi.material_override != null:
			var bent_ov := _adapt_material(mi.material_override, str(mi.name))
			if bent_ov != mi.material_override:
				_restores.append({"kind": "material_override", "node": mi, "prev": mi.material_override})
				mi.material_override = bent_ov
				touched = true
		elif mi.mesh != null:
			var sc := mi.mesh.get_surface_count()
			if sc == 0 and mi.mesh is PrimitiveMesh:
				var pm := mi.mesh as PrimitiveMesh
				var base_mat: Material = pm.material if pm.material != null else StandardMaterial3D.new()
				var bent_pm := _adapt_material(base_mat, str(mi.name))
				if bent_pm != base_mat:
					_restores.append({"kind": "material_override", "node": mi, "prev": mi.material_override})
					mi.material_override = bent_pm
					touched = true
			else:
				for s: int in sc:
					var prev_ov := mi.get_surface_override_material(s)
					var cur_mat := prev_ov if prev_ov != null else mi.mesh.surface_get_material(s)
					if cur_mat == null:
						cur_mat = StandardMaterial3D.new()
					var bent_s := _adapt_material(cur_mat, "%s:surf%d" % [str(mi.name), s])
					if bent_s != cur_mat:
						_restores.append({"kind": "surface_override", "node": mi, "surface": s, "prev": prev_ov})
						mi.set_surface_override_material(s, bent_s)
						touched = true
			_check_mesh_density(mi)
		if touched:
			_restores.append({"kind": "cull_margin", "node": mi, "prev": mi.extra_cull_margin})
			mi.extra_cull_margin = maxf(mi.extra_cull_margin, cull_margin)
	elif node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			var orig_mesh := mmi.multimesh.mesh
			var dup := orig_mesh.duplicate() as Mesh
			var any_changed := false
			for s: int in dup.get_surface_count():
				var sm := dup.surface_get_material(s)
				var bent_mm := _adapt_material(sm if sm != null else StandardMaterial3D.new(), str(mmi.name))
				if bent_mm != sm:
					dup.surface_set_material(s, bent_mm)
					any_changed = true
			if any_changed:
				_restores.append({"kind": "multimesh_mesh", "node": mmi, "prev": orig_mesh})
				mmi.multimesh.mesh = dup
				_restores.append({"kind": "cull_margin", "node": mmi, "prev": mmi.extra_cull_margin})
				mmi.extra_cull_margin = maxf(mmi.extra_cull_margin, cull_margin)
	elif node is CSGPrimitive3D:
		var csg := node as CSGPrimitive3D
		var mat: Material = csg.material if csg.material != null else StandardMaterial3D.new()
		var bent_csg := _adapt_material(mat, str(csg.name))
		if bent_csg != csg.material:
			_restores.append({"kind": "csg_material", "node": csg, "prev": csg.material})
			csg.material = bent_csg
			_restores.append({"kind": "cull_margin", "node": csg, "prev": csg.extra_cull_margin})
			csg.extra_cull_margin = maxf(csg.extra_cull_margin, cull_margin)
	elif node is SpriteBase3D or node is Label3D or node is GPUParticles3D or node is CPUParticles3D:
		var tag := "%s (%s)" % [str(node.name), node.get_class()]
		(_stats["skipped_unsupported_nodes"] as Array).append(tag)

func _adapt_material(source: Material, label: String) -> Material:
	if source == null:
		return null
	if source is BaseMaterial3D:
		return _convert_base_material(source as BaseMaterial3D, label)
	if source is ShaderMaterial and wrap_custom_shaders:
		return _wrap_custom_shader_material(source as ShaderMaterial, label)
	return source

func _convert_base_material(base: BaseMaterial3D, label: String) -> Material:
	if _standard_cache.has(base):
		return _standard_cache[base]
	if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
		_stats["skipped_transparent"] = int(_stats["skipped_transparent"]) + 1
		(_stats["details"] as Array).append("Skipped alpha-blended BaseMaterial3D on %s (kept authored material)" % label)
		_standard_cache[base] = base
		return base
	var two_sided := base.cull_mode == BaseMaterial3D.CULL_DISABLED or base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	var converted := ShaderMaterial.new()
	converted.shader = SHADER_TWOSIDED if two_sided else SHADER_OPAQUE
	converted.resource_name = base.resource_name
	converted.set_shader_parameter(&"albedo_color", base.albedo_color)
	converted.set_shader_parameter(&"roughness", base.roughness)
	converted.set_shader_parameter(&"metallic", base.metallic)
	converted.set_shader_parameter(&"specular", base.metallic_specular)
	converted.set_shader_parameter(&"use_vertex_color", base.vertex_color_use_as_albedo)
	converted.set_shader_parameter(&"vertex_color_is_srgb", base.vertex_color_is_srgb)
	var is_nearest := base.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST or base.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	converted.set_shader_parameter(&"nearest_filter", is_nearest)
	converted.set_shader_parameter(&"uv_scale", Vector2(base.uv1_scale.x, base.uv1_scale.y))
	converted.set_shader_parameter(&"uv_offset", Vector2(base.uv1_offset.x, base.uv1_offset.y))
	if base.albedo_texture != null:
		converted.set_shader_parameter(&"use_albedo_texture", true)
		converted.set_shader_parameter(&"albedo_texture", base.albedo_texture)
		converted.set_shader_parameter(&"albedo_texture_nearest", base.albedo_texture)
		converted.set_shader_parameter(&"triplanar", base.uv1_triplanar)
		converted.set_shader_parameter(&"triplanar_scale", base.uv1_scale.x)
	if base.normal_enabled and base.normal_texture != null:
		converted.set_shader_parameter(&"use_normal_texture", true)
		converted.set_shader_parameter(&"normal_texture", base.normal_texture)
		converted.set_shader_parameter(&"normal_scale", base.normal_scale)
	if base.roughness_texture != null:
		converted.set_shader_parameter(&"use_roughness_texture", true)
		converted.set_shader_parameter(&"roughness_texture", base.roughness_texture)
	if base.metallic_texture != null:
		converted.set_shader_parameter(&"use_metallic_texture", true)
		converted.set_shader_parameter(&"metallic_texture", base.metallic_texture)
	if base.emission_enabled:
		converted.set_shader_parameter(&"emission_enabled", true)
		converted.set_shader_parameter(&"emission_color", base.emission)
		converted.set_shader_parameter(&"emission_energy", base.emission_energy_multiplier)
		converted.set_shader_parameter(&"emission_operator", int(base.emission_operator))
		if base.emission_texture != null:
			converted.set_shader_parameter(&"use_emission_texture", true)
			converted.set_shader_parameter(&"emission_texture", base.emission_texture)
			converted.set_shader_parameter(&"emission_texture_nearest", base.emission_texture)
	if two_sided and base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		converted.set_shader_parameter(&"use_alpha_scissor", true)
		converted.set_shader_parameter(&"alpha_scissor_threshold", base.alpha_scissor_threshold)
	converted.set_meta("_wb_source", base)
	_standard_cache[base] = converted
	_bent_materials.append(converted)
	_stats["converted_standard"] = int(_stats["converted_standard"]) + 1
	return converted

func _wrap_custom_shader_material(orig: ShaderMaterial, label: String) -> Material:
	if _custom_cache.has(orig):
		return _custom_cache[orig]
	if orig.shader == null:
		return orig
	var code := orig.shader.code
	if code.is_empty():
		return orig
	if code.contains("_wb_apply_world") or code.contains("world_bend("):
		_custom_cache[orig] = orig
		return orig
	var rx_type := RegEx.new()
	rx_type.compile("\\bshader_type\\s+spatial\\b")
	if rx_type.search(code) == null:
		return orig
	if code.contains("skip_vertex_transform") or code.contains("POSITION =") or code.contains("CAMERA_VISIBLE_LAYERS") or code.contains("SCREEN_UV") or code.contains("FRAGCOORD") or code.contains("texelFetch") or code.contains("hint_screen_texture") or code.contains("hint_depth_texture"):
		_stats["skipped_custom"] = int(_stats["skipped_custom"]) + 1
		(_stats["details"] as Array).append("Skipped screen/pass/layer custom shader on %s (preserves render-pass material)" % label)
		_custom_cache[orig] = orig
		return orig

	var wrapped_code := _inject_bend_into_spatial_shader(code, camera_fade_enabled)
	if wrapped_code.is_empty():
		_stats["skipped_custom"] = int(_stats["skipped_custom"]) + 1
		(_stats["details"] as Array).append("Skipped custom shader on %s (unsupported vertex structure)" % label)
		_custom_cache[orig] = orig
		return orig

	var shader_key := wrapped_code.md5_text()
	var new_shader: Shader = _compiled_shader_cache.get(shader_key)
	if new_shader == null:
		new_shader = Shader.new()
		new_shader.code = wrapped_code
		_compiled_shader_cache[shader_key] = new_shader
	var wrapped := ShaderMaterial.new()
	wrapped.shader = new_shader
	wrapped.resource_name = orig.resource_name
	wrapped.render_priority = orig.render_priority
	wrapped.set_meta("_wb_custom_wrapped", true)
	wrapped.set_meta("_cf_injected", camera_fade_enabled)
	for u: Dictionary in orig.shader.get_shader_uniform_list():
		var uname := str(u.get("name", ""))
		if uname.is_empty():
			continue
		var val: Variant = orig.get_shader_parameter(uname)
		if val != null:
			wrapped.set_shader_parameter(uname, val)
	wrapped.set_meta("_wb_source", orig)
	var names := _uniform_names(orig.shader)
	var last_seen: Dictionary = {}
	for nm: StringName in names:
		last_seen[nm] = orig.get_shader_parameter(nm)
	_custom_pairs.append({"orig": orig, "wrapped": wrapped, "names": names, "last": last_seen})
	_custom_cache[orig] = wrapped
	_bent_materials.append(wrapped)
	_stats["wrapped_custom"] = int(_stats["wrapped_custom"]) + 1
	(_stats["details"] as Array).append("Wrapped custom spatial shader on %s cleanly (local-space bend)" % label)
	return wrapped

static func _inject_bend_into_spatial_shader(code: String, with_camera_fade: bool = false) -> String:
	var src := code.replace("\r\n", "\n")
	var uses_world_coords := src.contains("world_vertex_coords")
	var cf_vtx := "\t_cf_wpos = _wb_p;\n\t_cf_wnorm = _wb_n;\n" if with_camera_fade else ""
	var apply_block := ""
	if uses_world_coords:
		apply_block = "\tvec3 _wb_p = VERTEX;\n\tvec3 _wb_n = NORMAL;\n\tif (_wb_params.x >= 0.0005) {\n\t\t_wb_apply_world(_wb_p, _wb_n);\n\t\tVERTEX = _wb_p;\n\t\tNORMAL = _wb_n;\n\t}\n" + cf_vtx
	else:
		apply_block = "\tvec3 _wb_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;\n\tvec3 _wb_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz + vec3(0.0, 0.0001, 0.0));\n\tif (_wb_params.x >= 0.0005) {\n\t\t_wb_apply_world(_wb_p, _wb_n);\n\t\tVERTEX = (inverse(MODEL_MATRIX) * vec4(_wb_p, 1.0)).xyz;\n\t\tNORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * _wb_n + vec3(0.0, 0.0001, 0.0));\n\t}\n" + cf_vtx

	var insert_after := _find_header_insert_pos(src)
	if insert_after < 0:
		return ""
	var helpers := INJECT_UNIFORMS + (INJECT_CAMERA_FADE if with_camera_fade else "")
	var with_helpers := src.substr(0, insert_after) + "\n" + helpers + "\n" + src.substr(insert_after)

	var rx_vtx := RegEx.new()
	rx_vtx.compile("\\bvoid\\s+vertex\\s*\\(\\s*\\)\\s*\\{")
	var m := rx_vtx.search(with_helpers)
	var out_code := ""
	if m == null:
		out_code = with_helpers + "\nvoid vertex() {\n" + apply_block + "}\n"
	else:
		var brace_start := m.get_end() - 1
		var brace_end := _find_matching_brace(with_helpers, brace_start)
		if brace_end < 0:
			return ""
		var inner_body := with_helpers.substr(brace_start + 1, brace_end - brace_start - 1)
		if inner_body.contains("return;"):
			return ""
		out_code = with_helpers.substr(0, brace_end) + "\n" + apply_block + with_helpers.substr(brace_end)

	if with_camera_fade:
		var frag_block := "\tif (_cf_enabled) {\n\t\tfloat _cf_v = _cf_visibility(_cf_wpos, _cf_wnorm);\n\t\tif (_cf_v < 0.999 && _cf_v <= _cf_ign(FRAGCOORD.xy)) {\n\t\t\tdiscard;\n\t\t}\n\t}\n"
		var rx_frag := RegEx.new()
		rx_frag.compile("\\bvoid\\s+fragment\\s*\\(\\s*\\)\\s*\\{")
		var fm := rx_frag.search(out_code)
		if fm == null:
			out_code = out_code + "\nvoid fragment() {\n" + frag_block + "}\n"
		else:
			var f_start := fm.get_end() - 1
			var f_end := _find_matching_brace(out_code, f_start)
			if f_end < 0:
				return ""
			out_code = out_code.substr(0, f_end) + "\n" + frag_block + out_code.substr(f_end)
	return out_code

static func _find_header_insert_pos(src: String) -> int:
	var lines := src.split("\n")
	var offset := 0
	var last_header_end := -1
	for line: String in lines:
		var t := line.strip_edges()
		offset += line.length() + 1
		if t.begins_with("shader_type") or t.begins_with("render_mode") or t.begins_with("#include"):
			last_header_end = mini(offset, src.length())
	return last_header_end

static func _find_matching_brace(src: String, open_idx: int) -> int:
	var depth := 0
	var i := open_idx
	var n := src.length()
	while i < n:
		var ch := src.unicode_at(i)
		if ch == 47 and i + 1 < n and src.unicode_at(i + 1) == 47:
			var nl := src.find("\n", i)
			if nl == -1:
				return -1
			i = nl + 1
			continue
		if ch == 47 and i + 1 < n and src.unicode_at(i + 1) == 42:
			var close_c := src.find("*/", i + 2)
			if close_c == -1:
				return -1
			i = close_c + 2
			continue
		if ch == 123:
			depth += 1
		elif ch == 125:
			depth -= 1
			if depth == 0:
				return i
		i += 1
	return -1

func _check_mesh_density(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	var verts := 0
	var sc := mi.mesh.get_surface_count()
	if sc == 0 and mi.mesh is PrimitiveMesh:
		var arrs := (mi.mesh as PrimitiveMesh).get_mesh_arrays()
		if not arrs.is_empty() and arrs[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			verts = (arrs[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	else:
		for s: int in sc:
			var a := mi.mesh.surface_get_arrays(s)
			if not a.is_empty() and a[Mesh.ARRAY_VERTEX] is PackedVector3Array:
				verts += (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var sz := mi.mesh.get_aabb().size * mi.global_basis.get_scale().abs()
	if verts > 0 and (sz.x * sz.z) / float(verts) > coarse_area_per_vertex:
		(_stats["coarse_meshes"] as Array).append("%s (%.1fx%.1fm, %d verts)" % [str(mi.name), sz.x, sz.z, verts])
