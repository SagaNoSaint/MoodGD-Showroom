class_name ModelBundler
extends RefCounted

const MODEL_EXTS: Array[String] = ["glb", "gltf"]

static func is_model_path(path: String) -> bool:
	return MODEL_EXTS.has(path.get_extension().to_lower())

static func bundle_model_to_zip(model_abs_path: String, out_zip_path: String, asset_id: String) -> Dictionary:
	var src := StudioContracts.normalize_path(model_abs_path)
	if not FileAccess.file_exists(src):
		return {"ok": false, "error": "Model file not found: %s" % src}
	var ext := src.get_extension().to_lower()
	var stem := src.get_file().get_basename()
	var file_id := StudioContracts.sanitize_id(stem)
	if file_id.is_empty():
		file_id = "model"
	var model_rel := "%s.%s" % [file_id, ext]
	var warnings: Array[String] = []
	var missing: Array[String] = []
	var members: Dictionary = {}

	if ext == "glb":
		var bytes := FileAccess.get_file_as_bytes(src)
		if bytes.size() < 20 or bytes.slice(0, 4).get_string_from_ascii() != "glTF":
			return {"ok": false, "error": "'%s' is not a binary glTF (missing glTF header)." % src.get_file()}
		var glb_version := bytes.decode_u32(4)
		var glb_total_len := bytes.decode_u32(8)
		var chunk0_len := bytes.decode_u32(12)
		var chunk0_type := bytes.decode_u32(16)
		if glb_version != 2 or glb_total_len < 20 or glb_total_len > bytes.size() or chunk0_type != 0x4E4F534A or 20 + chunk0_len > bytes.size():
			return {"ok": false, "error": "'%s' is a truncated or malformed GLB archive." % src.get_file()}
		var json_chunk := bytes.slice(20, 20 + chunk0_len).get_string_from_utf8()
		if not (JSON.parse_string(json_chunk) is Dictionary):
			return {"ok": false, "error": "'%s' has an invalid GLB JSON chunk." % src.get_file()}
		members[model_rel] = bytes
	else:
		var gres := _collect_gltf(src, model_rel, members, missing, warnings)
		if not bool(gres.get("ok", false)):
			return gres

	var display_name := StudioContracts.humanize_name(stem)
	var node_name := display_name.validate_node_name()
	if node_name.strip_edges().is_empty():
		node_name = "Model"
	var scene_rel := "%s.tscn" % file_id
	var scene_text := "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"PackedScene\" path=\"res://%s\" id=\"1_model\"]\n\n[node name=\"%s\" type=\"Node3D\"]\n\n[node name=\"Model\" parent=\".\" instance=ExtResource(\"1_model\")]\n" % [model_rel, node_name.c_escape()]
	members[scene_rel] = scene_text.to_utf8_buffer()
	var manifest := {
		"name": display_name,
		"id": asset_id,
		"version": "1.0.0",
		"description": "glTF model imported from %s" % src.get_file(),
		"entry_scene": scene_rel,
		"source_model": src.get_file(),
		"missing_dependencies": missing.duplicate(),
	}
	members["manifest.json"] = JSON.stringify(manifest, "  ").to_utf8_buffer()

	var out_norm := StudioContracts.normalize_path(out_zip_path)
	DirAccess.make_dir_recursive_absolute(out_norm.get_base_dir())
	if FileAccess.file_exists(out_norm):
		DirAccess.remove_absolute(out_norm)
	var packer := ZIPPacker.new()
	var err := packer.open(out_norm)
	if err != OK:
		return {"ok": false, "error": "Failed to create model package '%s' (err %d)" % [out_norm, err]}
	for rel: String in members.keys():
		packer.start_file(rel)
		packer.write_file(members[rel])
		packer.close_file()
	packer.close()
	return {"ok": true, "zip_path": out_norm, "file_count": members.size(), "missing_refs": missing, "warnings": warnings, "entry_scene": scene_rel}

static func _collect_gltf(src: String, model_rel: String, members: Dictionary, missing: Array[String], warnings: Array[String]) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(src))
	if not (parsed is Dictionary):
		return {"ok": false, "error": "'%s' is not valid glTF JSON." % src.get_file()}
	var doc: Dictionary = parsed
	var base_dir := StudioContracts.normalize_path(src.get_base_dir()).simplify_path().trim_suffix("/")
	var base_prefix := base_dir.to_lower() + "/"
	var used: Dictionary = {}
	var changed := false
	for list_key: String in ["buffers", "images"]:
		var arr: Variant = doc.get(list_key, [])
		if not (arr is Array):
			continue
		for item: Variant in (arr as Array):
			if not (item is Dictionary) or not (item as Dictionary).has("uri"):
				continue
			var d: Dictionary = item
			var uri := str(d["uri"])
			if uri.begins_with("data:"):
				continue
			var rel := uri.uri_decode().replace("\\", "/")
			if not SecurityGuard.is_safe_relative_path(rel):
				return {"ok": false, "error": "Unsafe glTF URI rejected (path escapes model directory): %s" % uri}
			var dep_abs := StudioContracts.normalize_path(base_dir.path_join(rel)).simplify_path()
			if not dep_abs.to_lower().begins_with(base_prefix):
				return {"ok": false, "error": "Unsafe glTF URI rejected (resolved path escapes model directory): %s" % uri}
			if not FileAccess.file_exists(dep_abs):
				missing.append(rel)
				continue
			var safe := rel
			used[safe] = dep_abs
			if safe != rel:
				d["uri"] = safe.uri_encode().replace("%2F", "/")
				changed = true
			members[safe] = FileAccess.get_file_as_bytes(dep_abs)
	if changed:
		members[model_rel] = JSON.stringify(doc, "", false, true).to_utf8_buffer()
	else:
		members[model_rel] = FileAccess.get_file_as_bytes(src)
	return {"ok": true}
