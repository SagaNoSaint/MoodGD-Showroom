class_name MetadataResolver
extends RefCounted

static func resolve_from_parse(parse_info: Dictionary, source_path: String, manifest_path: String = "", demo_scenes: Array = []) -> Dictionary:
	var norm_src := StudioContracts.normalize_path(source_path)
	var stem := norm_src.get_file().get_basename()
	if stem.is_empty():
		stem = norm_src.get_base_dir().get_file()
	var root_node: Dictionary = parse_info.get("root_node", {})
	var root_type := str(root_node.get("type", "Node"))
	var root_meta: Dictionary = parse_info.get("root_metadata", {})

	var raw_meta: Dictionary = {}
	if manifest_path != "" and FileAccess.file_exists(manifest_path):
		var mf := FileAccess.open(manifest_path, FileAccess.READ)
		if mf != null:
			var parsed: Variant = JSON.parse_string(mf.get_as_text())
			mf.close()
			if parsed is Dictionary:
				raw_meta = (parsed as Dictionary).duplicate(true)

	for mk: String in StudioContracts.METADATA_KEYS:
		if root_meta.has(mk) and root_meta[mk] is Dictionary:
			raw_meta.merge(root_meta[mk] as Dictionary, true)

	for flat_k: String in ["name", "id", "version", "description", "category", "type", "tags", "license", "min_godot_version", "tested_godot_version", "compatible_renderers", "preview"]:
		if not raw_meta.has(flat_k) and root_meta.has(flat_k):
			raw_meta[flat_k] = root_meta[flat_k]

	var inferred_type := _infer_dimension_type(root_type, parse_info)
	var inferred_category := _infer_category(inferred_type, parse_info)
	var nodes_count := (parse_info.get("nodes", []) as Array).size()
	var sub_count := (parse_info.get("sub_resources", []) as Array).size()

	var preview_raw: Dictionary = raw_meta.get("preview", {}) if raw_meta.get("preview") is Dictionary else {}
	var actions_clean: Array = []
	var raw_actions: Variant = preview_raw.get("actions", raw_meta.get("actions", []))
	if raw_actions is Array:
		for act: Variant in (raw_actions as Array):
			if act is Dictionary:
				var ad: Dictionary = act
				var method_name := str(ad.get("method", "")).strip_edges()
				if method_name != "":
					actions_clean.append({
						"label": str(ad.get("label", StudioContracts.humanize_name(method_name))),
						"method": method_name,
						"node_path": str(ad.get("node_path", ".")),
						"args": ad.get("args", []) if ad.get("args") is Array else [],
						"description": str(ad.get("description", "")),
					})

	var env_name := str(preview_raw.get("environment", "studio"))
	if not StudioContracts.ENV_PRESETS.has(env_name):
		env_name = "studio"

	var tags_clean: Array[String] = []
	var raw_tags: Variant = raw_meta.get("tags", [])
	if raw_tags is Array:
		for t: Variant in (raw_tags as Array):
			var ts := str(t).strip_edges().to_lower()
			if ts != "" and not tags_clean.has(ts):
				tags_clean.append(ts)
	if tags_clean.is_empty():
		tags_clean.append(inferred_type.to_lower())
		if bool(parse_info.get("has_shaders", false)):
			tags_clean.append("shader")
		if bool(parse_info.get("has_scripts", false)):
			tags_clean.append("scripted")
		if bool(parse_info.get("has_particles", false)):
			tags_clean.append("particles")
		if bool(parse_info.get("has_animations", false)):
			tags_clean.append("animated")
		if bool(parse_info.get("has_physics", false)):
			tags_clean.append("physics")

	var renderers: Array[String] = []
	var raw_rend: Variant = raw_meta.get("compatible_renderers", ["forward_plus", "mobile", "gl_compatibility"])
	if raw_rend is Array:
		for r: Variant in (raw_rend as Array):
			renderers.append(str(r))
	if renderers.is_empty():
		renderers = ["forward_plus", "mobile", "gl_compatibility"]

	var asset_name := str(raw_meta.get("name", "")).strip_edges()
	if asset_name.is_empty():
		asset_name = StudioContracts.humanize_name(stem)

	var raw_id := str(raw_meta.get("id", "")).strip_edges()
	var asset_id := StudioContracts.sanitize_id(raw_id if raw_id != "" else stem)

	var desc := str(raw_meta.get("description", "")).strip_edges()
	if desc.is_empty():
		desc = "%s Godot scene (%d node%s, %d embedded resource%s)" % [
			inferred_type,
			nodes_count,
			"" if nodes_count == 1 else "s",
			sub_count,
			"" if sub_count == 1 else "s",
		]

	return {
		"name": asset_name,
		"id": asset_id,
		"version": str(raw_meta.get("version", "1.0.0")),
		"description": desc,
		"category": str(raw_meta.get("category", inferred_category)).strip_edges().to_lower(),
		"type": str(raw_meta.get("type", inferred_type)),
		"tags": tags_clean,
		"license": str(raw_meta.get("license", "Unspecified")),
		"min_godot_version": str(raw_meta.get("min_godot_version", "4.3")),
		"tested_godot_version": str(raw_meta.get("tested_godot_version", "4.7.2")),
		"compatible_renderers": renderers,
		"entry_scene": str(raw_meta.get("entry_scene", "")),
		"demo_scenes": demo_scenes.duplicate(),
		"has_explicit_metadata": not raw_meta.is_empty(),
		"preview": {
			"environment": env_name,
			"auto_frame": bool(preview_raw.get("auto_frame", true)),
			"auto_play": bool(preview_raw.get("auto_play", true)),
			"actions": actions_clean,
		},
	}

static func _infer_dimension_type(root_type: String, parse_info: Dictionary) -> String:
	if root_type.ends_with("2D") or root_type == "CanvasItem" or root_type == "Sprite2D" or root_type == "TileMapLayer":
		return "2D"
	if root_type == "Control" or root_type.ends_with("Container") or root_type == "Panel" or root_type == "PanelContainer":
		return "2D"
	if root_type.ends_with("3D") or root_type == "MeshInstance3D" or root_type == "CharacterBody3D" or root_type == "RigidBody3D" or root_type == "StaticBody3D":
		return "3D"
	for n: Variant in (parse_info.get("nodes", []) as Array):
		var nt := str((n as Dictionary).get("type", ""))
		if nt.ends_with("3D"):
			return "3D"
		if nt.ends_with("2D") or nt == "Control":
			return "2D"
	return "3D"

static func _infer_category(dim_type: String, parse_info: Dictionary) -> String:
	if dim_type == "2D":
		return "2d"
	if bool(parse_info.get("has_particles", false)):
		return "vfx"
	if bool(parse_info.get("has_physics", false)):
		return "physics"
	if bool(parse_info.get("has_animations", false)):
		return "animated"
	if bool(parse_info.get("has_shaders", false)):
		return "shaders"
	return "props"
