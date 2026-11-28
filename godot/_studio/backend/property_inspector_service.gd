class_name PropertyInspectorService
extends RefCounted

signal properties_changed(node_path: String)

var _root: Node = null
var _defaults: Dictionary = {}

func bind_scene(root_node: Node) -> void:
	_root = root_node
	_defaults.clear()
	if _root == null:
		return
	_snapshot_node(_root, ".")
	properties_changed.emit(".")

func clear() -> void:
	_root = null
	_defaults.clear()

func list_properties(node_path: String = ".") -> Array[Dictionary]:
	var target := _resolve_node(node_path)
	if target == null:
		return []
	if not _defaults.has(node_path):
		_snapshot_node(target, node_path)
	var snap: Dictionary = _defaults.get(node_path, {})
	var out: Array[Dictionary] = []
	var cur_category := ""
	var cur_group := ""
	var cur_subgroup := ""
	var has_script := target.get_script() != null
	for p: Dictionary in target.get_property_list():
		var name := str(p.get("name", ""))
		var usage := int(p.get("usage", 0))
		var ptype := int(p.get("type", TYPE_NIL))
		var hint := int(p.get("hint", PROPERTY_HINT_NONE))
		var hint_str := str(p.get("hint_string", ""))
		if (usage & PROPERTY_USAGE_CATEGORY) != 0:
			cur_category = name
			cur_group = ""
			cur_subgroup = ""
			continue
		if (usage & PROPERTY_USAGE_GROUP) != 0:
			cur_group = name
			cur_subgroup = ""
			continue
		if (usage & PROPERTY_USAGE_SUBGROUP) != 0:
			cur_subgroup = name
			continue
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		var is_script_var := (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0
		if has_script and not is_script_var:
			continue
		if not has_script:
			if not ["position", "rotation_degrees", "scale", "visible", "modulate", "light_color", "light_energy", "emitting", "amount", "speed_scale"].has(name):
				continue
		if not _is_supported_type(ptype):
			continue
		var cur_val: Variant = target.get(name)
		var def_val: Variant = snap.get(name, cur_val)
		out.append({
			"node_path": node_path,
			"name": name,
			"type": ptype,
			"type_name": StudioContracts.type_name(ptype),
			"hint": hint,
			"hint_string": hint_str,
			"category": cur_category,
			"group": cur_group,
			"subgroup": cur_subgroup,
			"is_script_var": is_script_var,
			"value": StudioContracts.variant_to_json(cur_val),
			"default_value": StudioContracts.variant_to_json(def_val),
			"modified": cur_val != def_val,
			"range": _parse_range_hint(hint, hint_str),
			"enum_options": _parse_enum_hint(hint, hint_str),
		})
	return out

func get_property(prop_name: String, node_path: String = ".") -> Dictionary:
	var target := _resolve_node(node_path)
	if target == null:
		return {"ok": false, "error": "Target node not found: %s" % node_path}
	var pinfo := _find_prop_info(target, prop_name)
	if pinfo.is_empty():
		return {"ok": false, "error": "Property not found: %s" % prop_name}
	var val: Variant = target.get(prop_name)
	return {
		"ok": true,
		"node_path": node_path,
		"name": prop_name,
		"type": int(pinfo["type"]),
		"type_name": StudioContracts.type_name(int(pinfo["type"])),
		"value": StudioContracts.variant_to_json(val),
	}

func set_property(prop_name: String, raw_value: Variant, node_path: String = ".") -> Dictionary:
	var target := _resolve_node(node_path)
	if target == null:
		return {"ok": false, "error": "Target node not found: %s" % node_path}
	var pinfo := _find_prop_info(target, prop_name)
	if pinfo.is_empty():
		return {"ok": false, "error": "Property not found: %s" % prop_name}
	if not _defaults.has(node_path):
		_snapshot_node(target, node_path)
	var ptype := int(pinfo["type"])
	var typed_val: Variant = StudioContracts.json_to_variant(raw_value, ptype)
	target.set(prop_name, typed_val)
	properties_changed.emit(node_path)
	return {
		"ok": true,
		"node_path": node_path,
		"name": prop_name,
		"value": StudioContracts.variant_to_json(target.get(prop_name)),
	}

func reset_property(prop_name: String, node_path: String = ".") -> Dictionary:
	var target := _resolve_node(node_path)
	if target == null:
		return {"ok": false, "error": "Target node not found: %s" % node_path}
	var snap: Dictionary = _defaults.get(node_path, {})
	if not snap.has(prop_name):
		return {"ok": false, "error": "No default recorded for property: %s" % prop_name}
	target.set(prop_name, snap[prop_name])
	properties_changed.emit(node_path)
	return {"ok": true, "node_path": node_path, "name": prop_name, "value": StudioContracts.variant_to_json(target.get(prop_name))}

func reset_all(node_path: String = ".") -> Dictionary:
	var target := _resolve_node(node_path)
	if target == null:
		return {"ok": false, "error": "Target node not found: %s" % node_path}
	var snap: Dictionary = _defaults.get(node_path, {})
	var count := 0
	for k: Variant in snap.keys():
		target.set(str(k), snap[k])
		count += 1
	properties_changed.emit(node_path)
	return {"ok": true, "reset_count": count}

func _snapshot_node(target: Node, node_path: String) -> void:
	var snap := {}
	for p: Dictionary in target.get_property_list():
		var usage := int(p.get("usage", 0))
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		var ptype := int(p.get("type", TYPE_NIL))
		if not _is_supported_type(ptype):
			continue
		var name := str(p.get("name", ""))
		snap[name] = target.get(name)
	_defaults[node_path] = snap

func _resolve_node(node_path: String) -> Node:
	if _root == null or not is_instance_valid(_root):
		return null
	if node_path == "." or node_path == "":
		return _root
	return _root.get_node_or_null(NodePath(node_path))

func _find_prop_info(target: Node, prop_name: String) -> Dictionary:
	for p: Dictionary in target.get_property_list():
		if str(p.get("name", "")) == prop_name:
			return p
	return {}

static func _is_supported_type(t: int) -> bool:
	return [
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME,
		TYPE_COLOR, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I,
		TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_OBJECT,
	].has(t)

static func _parse_range_hint(hint: int, hint_str: String) -> Dictionary:
	if hint != PROPERTY_HINT_RANGE or hint_str.is_empty():
		return {}
	var parts := hint_str.split(",")
	var out := {}
	if parts.size() >= 2:
		out["min"] = float(parts[0])
		out["max"] = float(parts[1])
		out["step"] = float(parts[2]) if (parts.size() >= 3 and parts[2].strip_edges().is_valid_float()) else 0.01
	return out

static func _parse_enum_hint(hint: int, hint_str: String) -> Array[Dictionary]:
	if hint != PROPERTY_HINT_ENUM or hint_str.is_empty():
		return []
	var out: Array[Dictionary] = []
	var next_val := 0
	for raw_opt: String in hint_str.split(","):
		var opt := raw_opt.strip_edges()
		if opt.is_empty():
			continue
		var colon := opt.find(":")
		if colon > 0:
			var lbl := opt.substr(0, colon).strip_edges()
			var v := int(opt.substr(colon + 1).strip_edges())
			out.append({"label": lbl, "value": v})
			next_val = v + 1
		else:
			out.append({"label": opt, "value": next_val})
			next_val += 1
	return out
