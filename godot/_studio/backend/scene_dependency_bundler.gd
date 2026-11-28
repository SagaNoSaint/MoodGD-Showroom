class_name SceneDependencyBundler
extends RefCounted

const TEXT_EXTENSIONS: Array[String] = [
	"tscn", "tres", "gd", "cs", "csproj", "gdshader", "gdshaderinc", "cfg", "json", "txt", "md", "import", "gltf",
]
const BINARY_IMPORT_EXTS: Array[String] = [
	"png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr",
	"glb", "gltf", "obj", "fbx", "dae", "escn",
	"wav", "ogg", "mp3", "ttf", "otf", "woff", "woff2",
]

static func needs_bundling(scene_abs_path: String, parse_info: Dictionary = {}) -> bool:
	var info := parse_info if not parse_info.is_empty() else TscnParser.parse_file(scene_abs_path)
	if not bool(info.get("ok", false)):
		return false
	var ext_res: Array = info.get("ext_resources", [])
	if not ext_res.is_empty():
		return true
	# Also check embedded scripts/shaders for static res:// preload/load/#include references
	var f := FileAccess.open(scene_abs_path, FileAccess.READ)
	if f == null:
		return false
	var txt := f.get_as_text()
	f.close()
	var rx := RegEx.new()
	rx.compile("(?:preload|load|extends)\\s*\\(?\\s*[\"']res://[^\"']+[\"']|#include\\s+\"res://[^\"]+\"")
	return rx.search(txt) != null

static func bundle_scene_to_zip(scene_abs_path: String, out_zip_path: String, asset_id_override: String = "") -> Dictionary:
	var norm_scene := StudioContracts.normalize_path(scene_abs_path)
	if not FileAccess.file_exists(norm_scene):
		return {"ok": false, "error": "Scene file not found: %s" % norm_scene}

	var root_info := _resolve_source_root(norm_scene)
	var source_root := str(root_info["root_dir"])
	var install_prefix := str(root_info["install_prefix"])
	var root_kind := str(root_info["kind"])
	var project_meta := _read_project_meta(source_root) if root_kind == "project" else {"autoloads": [], "shader_globals": [], "input_actions": []}
	var class_map := _build_class_name_map(source_root)

	var scene_base := norm_scene.get_file().get_basename()
	var asset_id := StudioContracts.sanitize_id(asset_id_override if asset_id_override != "" else scene_base)
	var entry_parse := TscnParser.parse_file(norm_scene)
	var meta_name := StudioContracts.humanize_name(scene_base)
	var root_meta: Dictionary = entry_parse.get("root_metadata", {})
	if root_meta.has("name") and str(root_meta["name"]).strip_edges() != "":
		meta_name = str(root_meta["name"]).strip_edges()
	if asset_id_override.is_empty() and root_meta.has("id") and str(root_meta["id"]).strip_edges() != "":
		asset_id = StudioContracts.sanitize_id(str(root_meta["id"]))

	var collected: Dictionary = {} # norm_abs_path -> rel_path_in_package
	var res_rewrite_map: Dictionary = {} # original_res_path -> new_res_path
	var missing_refs: Array[String] = []
	var warnings: Array[String] = []
	var queue: Array[String] = [norm_scene]
	var visited: Dictionary = {}
	var csharp_project_collected := false

	_register_file(norm_scene, source_root, install_prefix, asset_id, collected, res_rewrite_map)

	while not queue.is_empty():
		var cur_abs: String = queue.pop_front()
		var key := cur_abs.to_lower()
		if visited.has(key):
			continue
		visited[key] = true

		var ext := cur_abs.get_extension().to_lower()
		if ext == "cs" and not csharp_project_collected:
			csharp_project_collected = true
			_collect_csharp_project_sources(source_root, install_prefix, asset_id, collected, res_rewrite_map, queue)
		if ext == "scn" or ext == "res":
			for br: String in _scan_binary_res_refs(cur_abs):
				_enqueue_ref(br, cur_abs, source_root, install_prefix, asset_id, collected, res_rewrite_map, queue, missing_refs)
			continue
		if BINARY_IMPORT_EXTS.has(ext):
			var imp_sidecar := cur_abs + ".import"
			if FileAccess.file_exists(imp_sidecar):
				_register_file(imp_sidecar, source_root, install_prefix, asset_id, collected, res_rewrite_map)
			if ext == "gltf":
				for ref_g: String in _scan_gltf_refs(cur_abs):
					_enqueue_ref(ref_g, cur_abs, source_root, install_prefix, asset_id, collected, res_rewrite_map, queue, missing_refs)
			continue

		if not TEXT_EXTENSIONS.has(ext):
			continue
		var f := FileAccess.open(cur_abs, FileAccess.READ)
		if f == null:
			continue
		var text := f.get_as_text()
		f.close()

		var refs: Array[String] = []
		if ext == "tscn" or ext == "tres":
			refs.append_array(_scan_tscn_tres_refs(text))
			refs.append_array(_scan_gdscript_refs(text, class_map, project_meta, cur_abs.get_file(), warnings))
			refs.append_array(_scan_shader_refs(text, cur_abs.get_file(), warnings))
		elif ext == "gd":
			refs.append_array(_scan_gdscript_refs(text, class_map, project_meta, cur_abs.get_file(), warnings))
		elif ext == "cs":
			refs.append_array(_scan_csharp_refs(text, source_root, install_prefix, asset_id, collected, res_rewrite_map, queue))
		elif ext == "json":
			var paths := RegEx.new()
			paths.compile('"(?<path>res://[^"\\\\]+)"')
			for match_path: RegExMatch in paths.search_all(text):
				var path := match_path.get_string("path")
				if SecurityGuard.is_safe_relative_path(path.trim_prefix("res://")) and not refs.has(path):
					refs.append(path)
		elif ext == "gdshader" or ext == "gdshaderinc":
			refs.append_array(_scan_shader_refs(text, cur_abs.get_file(), warnings))

		for r: String in refs:
			_enqueue_ref(r, cur_abs, source_root, install_prefix, asset_id, collected, res_rewrite_map, queue, missing_refs)

	if collected.size() <= 1:
		return {
			"ok": false,
			"no_external_files_found": true,
			"source_scene": norm_scene,
			"missing_refs": missing_refs,
			"warnings": warnings,
			"error": "No resolvable external dependency files found on disk for '%s'." % norm_scene.get_file(),
		}

	# Build clean ZIP package matching output_rules.md (assets/<asset_id>/...)
	var out_norm := StudioContracts.normalize_path(out_zip_path)
	DirAccess.make_dir_recursive_absolute(out_norm.get_base_dir())
	var packer := ZIPPacker.new()
	var open_err := packer.open(out_norm, ZIPPacker.APPEND_CREATE)
	if open_err != OK:
		return {"ok": false, "error": "Failed to create bundled ZIP '%s' (err %d)" % [out_norm, open_err]}

	var entry_rel := str(collected[norm_scene])
	var install_root := "assets/%s/" % asset_id
	var packed_files: Array[String] = []
	var converted_bin_texts: Dictionary = _convert_binary_resources_from_source(source_root, collected)
	var bin_path_rewrites: Dictionary = {}
	for src_bin: Variant in converted_bin_texts.keys():
		var sb := str(src_bin)
		var old_rel := str(collected[sb])
		var ext_b := old_rel.get_extension().to_lower()
		var new_rel := old_rel.substr(0, old_rel.length() - ext_b.length()) + ("tscn" if ext_b == "scn" else "tres")
		bin_path_rewrites[old_rel] = new_rel
		if entry_rel == old_rel:
			entry_rel = new_rel
		collected[sb] = new_rel
		var old_res := "res://" + old_rel
		var new_res := "res://" + install_root + new_rel
		res_rewrite_map[old_res] = new_res
		res_rewrite_map["res://" + new_rel] = new_res
		res_rewrite_map["res://" + install_root + old_rel] = new_res

	for src_abs_v: Variant in collected.keys():
		var src_abs := str(src_abs_v)
		var rel_pkg := str(collected[src_abs])
		var zip_member := install_root + rel_pkg
		var ext := rel_pkg.get_extension().to_lower()
		var bytes: PackedByteArray
		if converted_bin_texts.has(src_abs):
			var conv_content := str(converted_bin_texts[src_abs])
			var rewritten_c := _rewrite_text_content(conv_content, ext, res_rewrite_map, install_root)
			bytes = rewritten_c.to_utf8_buffer()
		elif TEXT_EXTENSIONS.has(ext):
			var rf := FileAccess.open(src_abs, FileAccess.READ)
			if rf == null:
				continue
			var content := rf.get_as_text()
			rf.close()
			for old_b: Variant in bin_path_rewrites.keys():
				if content.contains(str(old_b)):
					content = content.replace(str(old_b), str(bin_path_rewrites[old_b]))
			var rewritten := _rewrite_text_content(content, ext, res_rewrite_map, install_root)
			bytes = rewritten.to_utf8_buffer()
		else:
			bytes = FileAccess.get_file_as_bytes(src_abs)
		packer.start_file(zip_member)
		packer.write_file(bytes)
		packer.close_file()
		packed_files.append(zip_member)

	var manifest := {
		"name": meta_name,
		"id": asset_id,
		"version": str(root_meta.get("version", "1.0.0")),
		"description": str(root_meta.get("description", "Auto-bundled portable package from %s" % norm_scene.get_file())),
		"category": str(root_meta.get("category", "uncategorized")),
		"type": str(root_meta.get("type", "3D")),
		"tags": root_meta.get("tags", ["auto-bundled"]),
		"license": str(root_meta.get("license", "Unspecified")),
		"entry_scene": entry_rel,
		"install_path": "res://" + install_root,
		"dependencies": warnings.duplicate(),
		"bundled_from": norm_scene,
		"bundled_at": StudioContracts.now_iso(),
		"file_count": packed_files.size(),
		"missing_dependencies": missing_refs.duplicate(),
	}
	if root_meta.has("preview") and root_meta["preview"] is Dictionary:
		manifest["preview"] = root_meta["preview"]

	packer.start_file(install_root + "manifest.json")
	packer.write_file(JSON.stringify(manifest, "  ").to_utf8_buffer())
	packer.close_file()
	packer.close()

	return {
		"ok": true,
		"zip_path": out_norm,
		"asset_id": asset_id,
		"entry_scene": entry_rel,
		"source_scene": norm_scene,
		"source_root": source_root,
		"root_kind": root_kind,
		"file_count": packed_files.size(),
		"files": packed_files,
		"missing_refs": missing_refs,
		"warnings": warnings,
	}

static func _resolve_source_root(scene_abs: String) -> Dictionary:
	var dir := scene_abs.get_base_dir()
	var cur := dir
	for _i: int in 14:
		if FileAccess.file_exists(cur.path_join("project.godot")):
			return {"root_dir": StudioContracts.normalize_path(cur), "install_prefix": "", "kind": "project"}
		if FileAccess.file_exists(cur.path_join("manifest.json")):
			var mf := FileAccess.open(cur.path_join("manifest.json"), FileAccess.READ)
			if mf != null:
				var parsed: Variant = JSON.parse_string(mf.get_as_text())
				mf.close()
				if parsed is Dictionary:
					var ip := str((parsed as Dictionary).get("install_path", "")).trim_prefix("res://").trim_prefix("/").trim_suffix("/")
					return {"root_dir": StudioContracts.normalize_path(cur), "install_prefix": ip, "kind": "manifest"}
		var par := cur.get_base_dir()
		if par == cur or par.is_empty():
			break
		cur = par
	return {"root_dir": StudioContracts.normalize_path(dir), "install_prefix": "", "kind": "folder"}

static func _read_project_meta(project_root: String) -> Dictionary:
	var out := {"autoloads": [], "shader_globals": [], "input_actions": []}
	var pfile := project_root.path_join("project.godot")
	var f := FileAccess.open(pfile, FileAccess.READ)
	if f == null:
		return out
	var section := ""
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2)
			continue
		if line.is_empty() or line.begins_with(";"):
			continue
		var eq := line.find("=")
		if eq <= 0:
			continue
		var k := line.substr(0, eq).strip_edges()
		if section == "autoload":
			(out["autoloads"] as Array).append(k)
		elif section == "shader_globals":
			(out["shader_globals"] as Array).append(k)
		elif section == "input":
			(out["input_actions"] as Array).append(k)
	f.close()
	return out

static func _build_class_name_map(source_root: String) -> Dictionary:
	var out: Dictionary = {}
	var cache_file := source_root.path_join(".godot/global_script_class_cache.cfg")
	if FileAccess.file_exists(cache_file):
		var f := FileAccess.open(cache_file, FileAccess.READ)
		if f != null:
			var txt := f.get_as_text()
			f.close()
			var rx_cls := RegEx.new()
			rx_cls.compile("\"class\":\\s*&\"([A-Za-z_][A-Za-z0-9_]*)\"[\\s\\S]*?\"path\":\\s*\"(res://[^\"]+)\"")
			for m: RegExMatch in rx_cls.search_all(txt):
				out[m.get_string(1)] = m.get_string(2)
	if not out.is_empty():
		return out
	# Fallback lightweight scan of .gd files under source_root (skipping .godot/ and build/)
	var rx_gd := RegEx.new()
	rx_gd.compile("(?m)^\\s*class_name\\s+([A-Za-z_][A-Za-z0-9_]*)")
	var stack: Array[String] = [source_root]
	var scanned := 0
	while not stack.is_empty() and scanned < 400:
		var dpath: String = stack.pop_back()
		var d := DirAccess.open(dpath)
		if d == null:
			continue
		d.list_dir_begin()
		while true:
			var name := d.get_next()
			if name == "":
				break
			if name.begins_with(".") or name == "build" or name == "addons":
				continue
			var full := StudioContracts.normalize_path(dpath.path_join(name))
			if d.current_is_dir():
				stack.append(full)
			elif name.to_lower().ends_with(".gd"):
				scanned += 1
				var gf := FileAccess.open(full, FileAccess.READ)
				if gf != null:
					var head := gf.get_as_text().substr(0, 1024)
					gf.close()
					var m := rx_gd.search(head)
					if m != null:
						var rel := full.trim_prefix(source_root).trim_prefix("/")
						out[m.get_string(1)] = "res://" + rel
		d.list_dir_end()
	return out

static func _register_file(
	abs_path: String,
	source_root: String,
	install_prefix: String,
	asset_id: String,
	collected: Dictionary,
	res_rewrite_map: Dictionary
) -> String:
	var norm := StudioContracts.normalize_path(abs_path)
	if collected.has(norm):
		return str(collected[norm])
	var rel := ""
	if norm.to_lower().begins_with(source_root.to_lower() + "/"):
		rel = norm.substr(source_root.length() + 1)
	else:
		rel = "external/" + norm.get_file()
	rel = rel.trim_prefix("/")
	collected[norm] = rel
	var new_res := "res://assets/%s/%s" % [asset_id, rel]
	var orig_res := "res://" + (install_prefix + "/" + rel if install_prefix != "" else rel)
	res_rewrite_map[orig_res] = new_res
	if install_prefix != "":
		res_rewrite_map["res://" + rel] = new_res
	return rel

static func _enqueue_ref(
	raw_ref: String,
	from_file_abs: String,
	source_root: String,
	install_prefix: String,
	asset_id: String,
	collected: Dictionary,
	res_rewrite_map: Dictionary,
	queue: Array[String],
	missing_refs: Array[String]
) -> void:
	var ref := raw_ref.strip_edges()
	if ref.is_empty() or ref.begins_with("uid://") or ref.begins_with("user://") or ref.begins_with("http://") or ref.begins_with("https://"):
		return
	var resolved := _resolve_ref_abs(ref, from_file_abs, source_root, install_prefix)
	if resolved.is_empty() or not FileAccess.file_exists(resolved):
		if not missing_refs.has(ref):
			missing_refs.append(ref)
		return
	var is_new := not collected.has(resolved)
	var rel := _register_file(resolved, source_root, install_prefix, asset_id, collected, res_rewrite_map)
	if ref.begins_with("res://"):
		res_rewrite_map[ref] = "res://assets/%s/%s" % [asset_id, rel]
	if is_new:
		queue.append(resolved)

static func _resolve_ref_abs(ref: String, from_file_abs: String, source_root: String, install_prefix: String) -> String:
	if ref.begins_with("res://"):
		var sub := ref.trim_prefix("res://").trim_prefix("/")
		var direct := StudioContracts.normalize_path(source_root.path_join(sub))
		if FileAccess.file_exists(direct):
			return direct
		if install_prefix != "" and sub.begins_with(install_prefix + "/"):
			var stripped := sub.substr(install_prefix.length() + 1)
			var p2 := StudioContracts.normalize_path(source_root.path_join(stripped))
			if FileAccess.file_exists(p2):
				return p2
		# Fallback: match trailing relative path inside source_root when no project.godot was found
		var parts := sub.split("/")
		for skip: int in range(1, parts.size()):
			var tail := "/".join(parts.slice(skip))
			var cand := StudioContracts.normalize_path(source_root.path_join(tail))
			if FileAccess.file_exists(cand):
				return cand
		return ""
	var rel_abs := StudioContracts.normalize_path(from_file_abs.get_base_dir().path_join(ref)).simplify_path()
	if FileAccess.file_exists(rel_abs):
		return rel_abs
	return ""

static func _scan_tscn_tres_refs(text: String) -> Array[String]:
	var out: Array[String] = []
	var rx := RegEx.new()
	rx.compile("\\[ext_resource\\b[^\\]]*\\bpath=\"([^\"]+)\"")
	for m: RegExMatch in rx.search_all(text):
		var p := m.get_string(1)
		if not out.has(p):
			out.append(p)
	return out

static func _scan_shader_refs(text: String, file_label: String, warnings: Array[String]) -> Array[String]:
	var out: Array[String] = []
	var rx_inc := RegEx.new()
	rx_inc.compile("#include\\s+\"([^\"]+)\"")
	for m: RegExMatch in rx_inc.search_all(text):
		var p := m.get_string(1)
		if not out.has(p):
			out.append(p)
	var rx_glob := RegEx.new()
	rx_glob.compile("\\bglobal\\s+uniform\\s+[A-Za-z0-9_]+\\s+([A-Za-z0-9_]+)")
	for gm: RegExMatch in rx_glob.search_all(text):
		var w := "Shader '%s' uses project global uniform '%s' (must exist in target project.godot [shader_globals])" % [file_label, gm.get_string(1)]
		if not warnings.has(w):
			warnings.append(w)
	return out

static func _scan_gdscript_refs(text: String, class_map: Dictionary, project_meta: Dictionary, file_label: String, warnings: Array[String]) -> Array[String]:
	var out: Array[String] = []
	var rx_static := RegEx.new()
	rx_static.compile("(?:preload|load|ResourceLoader\\.load)\\s*\\(\\s*[\"']((?:res://|\\.\\.?/)[^\"']+)[\"']\\s*\\)")
	for m: RegExMatch in rx_static.search_all(text):
		var p := m.get_string(1)
		if not out.has(p):
			out.append(p)

	var rx_any_res := RegEx.new()
	rx_any_res.compile("[\"'](res://[^\"'\\s]+)[\"']")
	for ma: RegExMatch in rx_any_res.search_all(text):
		var rp := ma.get_string(1)
		if rp.ends_with("/") or rp.begins_with("res://addons/"):
			continue
		if not out.has(rp):
			out.append(rp)

	var rx_ext := RegEx.new()
	rx_ext.compile("(?m)^\\s*extends\\s+[\"']((?:res://|\\.\\.?/)[^\"']+)[\"']")
	for me: RegExMatch in rx_ext.search_all(text):
		var ep := me.get_string(1)
		if not out.has(ep):
			out.append(ep)

	var rx_dyn := RegEx.new()
	rx_dyn.compile("(?:load|ResourceLoader\\.load|DirAccess\\.open)\\s*\\(\\s*[^)\"']*[\"']res://[^\"']*[\"']\\s*(?:\\+|%|\\.path_join)")
	if rx_dyn.search(text) != null:
		var wd := "Script '%s' constructs dynamic res:// paths at runtime; verify all runtime-loaded files are included." % file_label
		if not warnings.has(wd):
			warnings.append(wd)

	# Detect referenced project class_name scripts cleanly
	for cname_v: Variant in class_map.keys():
		var cname := str(cname_v)
		if cname.is_empty() or ClassDB.class_exists(cname):
			continue
		if not text.contains(cname):
			continue
		var rx_word := RegEx.new()
		rx_word.compile("\\b" + cname + "\\b")
		if rx_word.search(text) != null:
			var cp := str(class_map[cname])
			if not out.has(cp):
				out.append(cp)

	for al_v: Variant in (project_meta.get("autoloads", []) as Array):
		var al := str(al_v)
		if al != "" and (text.contains(al + ".") or text.contains("/root/" + al)):
			var wa := "Script '%s' references project autoload '%s' which is not bundled automatically." % [file_label, al]
			if not warnings.has(wa):
				warnings.append(wa)

	return out

static func _collect_csharp_project_sources(
	source_root: String,
	install_prefix: String,
	asset_id: String,
	collected: Dictionary,
	res_rewrite_map: Dictionary,
	queue: Array[String]
) -> void:
	var stack: Array[String] = [source_root]
	while not stack.is_empty():
		var dir_p: String = stack.pop_back()
		var d := DirAccess.open(dir_p)
		if d == null:
			continue
		d.list_dir_begin()
		while true:
			var name := d.get_next()
			if name == "":
				break
			if name.begins_with(".") or name == "addons" or name == "bin" or name == "obj" or name == "build" or name == "tests":
				continue
			var full := StudioContracts.normalize_path(dir_p.path_join(name))
			if d.current_is_dir():
				stack.append(full)
			else:
				var ext := name.get_extension().to_lower()
				if ext == "cs" or (ext == "csproj" and dir_p == source_root):
					var is_new := not collected.has(full)
					_register_file(full, source_root, install_prefix, asset_id, collected, res_rewrite_map)
					if is_new:
						queue.append(full)
		d.list_dir_end()

static func _scan_csharp_refs(
	text: String,
	source_root: String,
	install_prefix: String,
	asset_id: String,
	collected: Dictionary,
	res_rewrite_map: Dictionary,
	queue: Array[String]
) -> Array[String]:
	var out: Array[String] = []
	var rx_static := RegEx.new()
	rx_static.compile("\"((?:res://)[^\"{}\\\\]+)\"")
	for m: RegExMatch in rx_static.search_all(text):
		var p := m.get_string(1)
		if not p.ends_with("/") and not out.has(p):
			out.append(p)
	var rx_interp := RegEx.new()
	rx_interp.compile("\\$\"res://([^\"{}]+/)[^\"{}]*\\{")
	for mi: RegExMatch in rx_interp.search_all(text):
		var rel_dir := mi.get_string(1).trim_suffix("/")
		var abs_dir := StudioContracts.normalize_path(source_root.path_join(rel_dir))
		if DirAccess.dir_exists_absolute(abs_dir):
			for fp: String in StudioContracts.collect_files_recursive(abs_dir, PackedStringArray([".git", ".godot", "bin", "obj"])):
				var norm := StudioContracts.normalize_path(fp)
				if norm.ends_with(".uid"):
					continue
				var is_new := not collected.has(norm)
				_register_file(norm, source_root, install_prefix, asset_id, collected, res_rewrite_map)
				if is_new:
					queue.append(norm)
	return out

static func _convert_binary_resources_from_source(source_root: String, collected: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var items: Array[Dictionary] = []
	var tmp_dir := OS.get_user_data_dir().path_join("_tmp_bin_conv_%d_%d" % [OS.get_process_id(), Time.get_ticks_msec()])
	for src_abs_v: Variant in collected.keys():
		var src_abs := str(src_abs_v)
		var ext := src_abs.get_extension().to_lower()
		if ext == "scn" or ext == "res":
			var rel := str(collected[src_abs])
			var out_ext := "tscn" if ext == "scn" else "tres"
			var tmp_out := StudioContracts.normalize_path(tmp_dir.path_join("conv_%d.%s" % [items.size(), out_ext]))
			items.append({"src_abs": src_abs, "res_path": "res://" + rel, "tmp_out": tmp_out})
	if items.is_empty():
		return out
	var godot_bin := SettingsStore.detect_godot_editor_path()
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		return out
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var script_path := StudioContracts.normalize_path(tmp_dir.path_join("conv.gd"))
	var script_src := """extends SceneTree
func _initialize() -> void:
	var items: Array = JSON.parse_string(%s)
	for item: Variant in items:
		var d: Dictionary = item
		var res := ResourceLoader.load(str(d["res_path"]), "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if res != null:
			ResourceSaver.save(res, str(d["tmp_out"]))
	quit(0)
""" % JSON.stringify(JSON.stringify(items))
	var sf := FileAccess.open(script_path, FileAccess.WRITE)
	if sf == null:
		return out
	sf.store_string(script_src)
	sf.close()
	var args := PackedStringArray(["--headless", "--path", source_root, "--script", script_path, "--quit-after", "6"])
	var pid := OS.create_process(godot_bin, args, false)
	if pid > 0:
		var started := Time.get_ticks_msec()
		while OS.is_process_running(pid):
			if int(Time.get_ticks_msec() - started) > 20000:
				OS.kill(pid)
				break
			OS.delay_msec(25)
	for it: Dictionary in items:
		var tmp_out := str(it["tmp_out"])
		if FileAccess.file_exists(tmp_out):
			var rf := FileAccess.open(tmp_out, FileAccess.READ)
			if rf != null:
				out[str(it["src_abs"])] = rf.get_as_text()
				rf.close()
	PreviewProcessManager._remove_dir_recursive(tmp_dir)
	return out

static func _scan_binary_res_refs(abs_path: String) -> Array[String]:
	var out: Array[String] = []
	var bytes := FileAccess.get_file_as_bytes(abs_path)
	if bytes.is_empty():
		return out
	var ascii_buf := PackedByteArray()
	ascii_buf.resize(bytes.size())
	for i: int in bytes.size():
		var b := bytes[i]
		ascii_buf[i] = b if (b >= 32 and b <= 126) else 10
	var s := ascii_buf.get_string_from_ascii()
	var rx := RegEx.new()
	rx.compile("res://[A-Za-z0-9_./\\-+ ]+\\.[A-Za-z0-9_]+")
	for m: RegExMatch in rx.search_all(s):
		var p := m.get_string(0).strip_edges()
		if not p.begins_with("res://addons/") and not out.has(p):
			out.append(p)
	return out

static func _scan_gltf_refs(gltf_abs: String) -> Array[String]:
	var out: Array[String] = []
	var f := FileAccess.open(gltf_abs, FileAccess.READ)
	if f == null:
		return out
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return out
	var d := parsed as Dictionary
	for section_key: String in ["buffers", "images"]:
		if d.get(section_key) is Array:
			for item: Variant in (d[section_key] as Array):
				if item is Dictionary:
					var uri := str((item as Dictionary).get("uri", ""))
					if uri != "" and not uri.begins_with("data:") and not out.has(uri):
						out.append(uri)
	return out

static func _rewrite_text_content(content: String, ext: String, res_rewrite_map: Dictionary, install_root: String) -> String:
	var out := content
	# Sort longest keys first to prevent partial prefix clobbering
	var keys: Array[String] = []
	for k: Variant in res_rewrite_map.keys():
		keys.append(str(k))
	keys.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for k: String in keys:
		var target := str(res_rewrite_map[k])
		if k != target and out.contains(k):
			out = out.replace(k, target)
	if ext == "cs":
		var prefix_full := "res://" + install_root
		var rx_cs_res := RegEx.new()
		rx_cs_res.compile("res://(?!%s)" % install_root.replace("/", "\\/"))
		out = rx_cs_res.sub(out, prefix_full, true)
	elif ext == "tscn" or ext == "tres":
		var rx_uid := RegEx.new()
		rx_uid.compile("(\\bext_resource\\b[^\\]]*?)\\s+uid=\"uid://[^\"]+\"")
		out = rx_uid.sub(out, "$1", true)
	elif ext == "import":
		# Keep [params] intact and rewrite source_file so Godot reimports cleanly in target projects
		var lines := out.split("\n")
		var cleaned: Array[String] = []
		var section := ""
		for line: String in lines:
			var t := line.strip_edges()
			if t.begins_with("[") and t.ends_with("]"):
				section = t
			if section == "[remap]" and (t.begins_with("path=") or t.begins_with("uid=")):
				continue
			if section == "[deps]" and t.begins_with("dest_files="):
				continue
			cleaned.append(line)
		out = "\n".join(cleaned)
	return out
