class_name ShaderInspectorService
extends RefCounted

signal shaders_changed()

var _root: Node = null
var _materials: Array[Dictionary] = []
var _default_uniforms: Dictionary = {}

func bind_scene(root_node: Node) -> void:
	_root = root_node
	_materials.clear()
	_default_uniforms.clear()
	if _root != null:
		_scan_tree(_root)
	shaders_changed.emit()

func clear() -> void:
	_root = null
	_materials.clear()
	_default_uniforms.clear()

func list_materials() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for idx: int in _materials.size():
		var item: Dictionary = _materials[idx]
		var mat: Material = item["material"]
		if not is_instance_valid(mat):
			continue
		var entry := {
			"index": idx,
			"id": str(item["id"]),
			"node_path": str(item["node_path"]),
			"slot": str(item["slot"]),
			"class": mat.get_class(),
			"resource_name": mat.resource_name,
			"textures": _inspect_material_textures(mat),
			"uniforms": [],
			"standard_properties": {},
		}
		if mat is ShaderMaterial:
			entry["uniforms"] = _inspect_shader_uniforms(str(item["id"]), mat as ShaderMaterial)
		elif mat is BaseMaterial3D:
			var bm := mat as BaseMaterial3D
			entry["standard_properties"] = {
				"albedo_color": StudioContracts.variant_to_json(bm.albedo_color),
				"metallic": bm.metallic,
				"roughness": bm.roughness,
				"emission_enabled": bm.emission_enabled,
				"emission": StudioContracts.variant_to_json(bm.emission),
				"emission_energy_multiplier": bm.emission_energy_multiplier,
			}
		out.append(entry)
	return out

func list_shader_uniforms() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m: Dictionary in list_materials():
		for u: Variant in (m.get("uniforms", []) as Array):
			var ud: Dictionary = (u as Dictionary).duplicate(true)
			ud["material_id"] = str(m["id"])
			ud["node_path"] = str(m["node_path"])
			out.append(ud)
	return out

func get_uniform(param_name: String, material_id: String = "") -> Dictionary:
	var rec := _find_shader_material(material_id, param_name)
	if rec.is_empty():
		return {"ok": false, "error": "Shader parameter not found: %s" % param_name}
	var mat: ShaderMaterial = rec["material"]
	var val: Variant = mat.get_shader_parameter(param_name)
	if val == null and mat.shader != null:
		val = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), param_name)
	return {
		"ok": true,
		"material_id": str(rec["id"]),
		"node_path": str(rec["node_path"]),
		"name": param_name,
		"value": StudioContracts.variant_to_json(val),
	}

func set_uniform(param_name: String, raw_value: Variant, material_id: String = "") -> Dictionary:
	var rec := _find_shader_material(material_id, param_name)
	if rec.is_empty():
		return {"ok": false, "error": "Shader parameter not found: %s" % param_name}
	var mat: ShaderMaterial = rec["material"]
	var target_type := _get_uniform_type(mat, param_name)
	var typed: Variant = StudioContracts.json_to_variant(raw_value, target_type)
	mat.set_shader_parameter(param_name, typed)
	shaders_changed.emit()
	return {
		"ok": true,
		"material_id": str(rec["id"]),
		"name": param_name,
		"value": StudioContracts.variant_to_json(mat.get_shader_parameter(param_name)),
	}

func reset_uniform(param_name: String, material_id: String) -> Dictionary:
	var rec := _find_shader_material(material_id, param_name)
	if rec.is_empty():
		return {"ok": false, "error": "Shader parameter not found: %s" % param_name}
	var key := "%s::%s" % [str(rec["id"]), param_name]
	var mat: ShaderMaterial = rec["material"]
	if _default_uniforms.has(key):
		mat.set_shader_parameter(param_name, _default_uniforms[key])
	else:
		mat.set_shader_parameter(param_name, null)
	shaders_changed.emit()
	return {"ok": true, "material_id": str(rec["id"]), "name": param_name}

func set_standard_material_property(material_id: String, prop_name: String, raw_value: Variant) -> Dictionary:
	for item: Dictionary in _materials:
		if str(item["id"]) != material_id:
			continue
		var mat: Material = item["material"]
		if not (mat is BaseMaterial3D):
			return {"ok": false, "error": "Material is not a BaseMaterial3D"}
		var bm := mat as BaseMaterial3D
		match prop_name:
			"albedo_color": bm.albedo_color = StudioContracts.json_to_variant(raw_value, TYPE_COLOR)
			"metallic":
				var pm := StudioContracts.try_parse_float(raw_value)
				if not bool(pm["ok"]):
					return {"ok": false, "error": "Invalid numeric value for metallic"}
				bm.metallic = clampf(float(pm["value"]), 0.0, 1.0)
			"roughness":
				var pr := StudioContracts.try_parse_float(raw_value)
				if not bool(pr["ok"]):
					return {"ok": false, "error": "Invalid numeric value for roughness"}
				bm.roughness = clampf(float(pr["value"]), 0.0, 1.0)
			"emission_enabled": bm.emission_enabled = bool(raw_value)
			"emission": bm.emission = StudioContracts.json_to_variant(raw_value, TYPE_COLOR)
			"emission_energy_multiplier":
				var pe := StudioContracts.try_parse_float(raw_value)
				if not bool(pe["ok"]):
					return {"ok": false, "error": "Invalid numeric value for emission_energy_multiplier"}
				bm.emission_energy_multiplier = clampf(float(pe["value"]), 0.0, 16.0)
			_:
				return {"ok": false, "error": "Unsupported standard material property: %s" % prop_name}
		shaders_changed.emit()
		return {"ok": true, "material_id": material_id, "property": prop_name}
	return {"ok": false, "error": "Material not found: %s" % material_id}

func _scan_tree(root_node: Node) -> void:
	var seen_rids: Dictionary = {}
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		var rel_path := "." if n == root_node else str(root_node.get_path_to(n))
		if n is GeometryInstance3D:
			var gi := n as GeometryInstance3D
			if gi.material_override != null:
				_register_material(rel_path, "material_override", gi.material_override, seen_rids)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				var sc := mi.mesh.get_surface_count()
				for s: int in sc:
					var ov := mi.get_surface_override_material(s)
					if ov != null:
						_register_material(rel_path, "surface_override_%d" % s, ov, seen_rids)
					else:
						var sm := mi.mesh.surface_get_material(s)
						if sm != null:
							_register_material(rel_path, "surface_%d" % s, sm, seen_rids)
				if sc == 0 and mi.mesh is PrimitiveMesh:
					var pm := mi.mesh as PrimitiveMesh
					if pm.material != null:
						_register_material(rel_path, "primitive_material", pm.material, seen_rids)
		if n is GPUParticles3D:
			var gp := n as GPUParticles3D
			if gp.process_material is Material:
				_register_material(rel_path, "process_material", gp.process_material, seen_rids)
			if gp.draw_pass_1 != null and gp.draw_pass_1.get_surface_count() > 0:
				var dmat := gp.draw_pass_1.surface_get_material(0)
				if dmat != null:
					_register_material(rel_path, "draw_pass_1", dmat, seen_rids)
		if n is CanvasItem:
			var ci := n as CanvasItem
			if ci.material != null:
				_register_material(rel_path, "canvas_material", ci.material, seen_rids)
		for ch: Node in n.get_children(true):
			stack.append(ch)

func _register_material(node_path: String, slot: String, mat: Material, seen_rids: Dictionary) -> void:
	var rid_id := mat.get_instance_id()
	if seen_rids.has(rid_id):
		return
	seen_rids[rid_id] = true
	var mat_id := "mat_%d_%s" % [_materials.size(), StudioContracts.sanitize_id(slot)]
	_materials.append({
		"id": mat_id,
		"node_path": node_path,
		"slot": slot,
		"material": mat,
	})
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader != null:
			for u: Dictionary in sm.shader.get_shader_uniform_list():
				var uname := str(u.get("name", ""))
				var cur: Variant = sm.get_shader_parameter(uname)
				if cur == null:
					cur = RenderingServer.shader_get_parameter_default(sm.shader.get_rid(), uname)
				_default_uniforms["%s::%s" % [mat_id, uname]] = cur

const INTERNAL_UNIFORMS: Array[String] = [
	"_wb_origin", "_wb_forward", "_wb_params",
	"bend_origin", "bend_forward", "bend_params",
]

func _inspect_shader_uniforms(mat_id: String, mat: ShaderMaterial) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if mat.shader == null:
		return out
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		var uname := str(u.get("name", ""))
		if INTERNAL_UNIFORMS.has(uname):
			continue
		var utype := int(u.get("type", TYPE_NIL))
		var hint := int(u.get("hint", PROPERTY_HINT_NONE))
		var hint_str := str(u.get("hint_string", ""))
		var cur: Variant = mat.get_shader_parameter(uname)
		if cur == null:
			cur = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), uname)
		var def_val: Variant = _default_uniforms.get("%s::%s" % [mat_id, uname], cur)
		out.append({
			"name": uname,
			"type": utype,
			"type_name": StudioContracts.type_name(utype),
			"hint": hint,
			"hint_string": hint_str,
			"range": PropertyInspectorService._parse_range_hint(hint, hint_str),
			"value": StudioContracts.variant_to_json(cur),
			"default_value": StudioContracts.variant_to_json(def_val),
		})
	return out

func _inspect_material_textures(mat: Material) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		var slots: Dictionary = {
			"albedo_texture": bm.albedo_texture,
			"normal_texture": bm.normal_texture,
			"roughness_texture": bm.roughness_texture,
			"metallic_texture": bm.metallic_texture,
			"emission_texture": bm.emission_texture,
		}
		for sname: String in slots.keys():
			var tex: Texture2D = slots[sname]
			if tex != null:
				out.append({
					"slot": sname,
					"class": tex.get_class(),
					"width": tex.get_width(),
					"height": tex.get_height(),
					"path": tex.resource_path,
				})
	elif mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader != null:
			for u: Dictionary in sm.shader.get_shader_uniform_list():
				if int(u.get("type", 0)) == TYPE_OBJECT:
					var uname := str(u.get("name", ""))
					var v: Variant = sm.get_shader_parameter(uname)
					if v is Texture2D:
						var t2 := v as Texture2D
						out.append({
							"slot": uname,
							"class": t2.get_class(),
							"width": t2.get_width(),
							"height": t2.get_height(),
							"path": t2.resource_path,
						})
	return out

func _find_shader_material(material_id: String, param_name: String) -> Dictionary:
	for item: Dictionary in _materials:
		var mat: Material = item["material"]
		if not (mat is ShaderMaterial):
			continue
		if material_id != "" and str(item["id"]) != material_id:
			continue
		var sm := mat as ShaderMaterial
		if sm.shader == null:
			continue
		for u: Dictionary in sm.shader.get_shader_uniform_list():
			if str(u.get("name", "")) == param_name:
				return item
	return {}

func _get_uniform_type(mat: ShaderMaterial, param_name: String) -> int:
	if mat.shader == null:
		return TYPE_NIL
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		if str(u.get("name", "")) == param_name:
			return int(u.get("type", TYPE_NIL))
	return TYPE_NIL
