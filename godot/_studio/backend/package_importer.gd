class_name PackageImporter
extends RefCounted

const IMPORTABLE_EXTS: Array[String] = [
	"png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "hdr", "exr",
	"glb", "gltf", "obj", "fbx", "dae", "blend",
	"wav", "ogg", "mp3",
	"ttf", "otf", "woff", "woff2",
]

const TEXT_REWRITE_EXTS: Array[String] = [
	"tscn", "tres", "gd", "cs", "gdshader", "gdshaderinc", "import", "cfg", "json",
]

var _settings: SettingsStore
var _security: SecurityGuard
var _library: LibraryManager
var _process_mgr: PreviewProcessManager
var phase_reporter: Callable = Callable()

func _phase(text: String) -> void:
	if phase_reporter.is_valid():
		phase_reporter.call(text)

func _init(settings: SettingsStore, security: SecurityGuard, library: LibraryManager, process_mgr: PreviewProcessManager) -> void:
	_settings = settings
	_security = security
	_library = library
	_process_mgr = process_mgr

func import_path(raw_path: String) -> Dictionary:
	return commit_import(build_import(raw_path))

func commit_import(res: Dictionary) -> Dictionary:
	if res.has("pending_entry"):
		res["entry"] = _library.upsert_entry(res["pending_entry"])
		res.erase("pending_entry")
	return res

func build_import(raw_path: String) -> Dictionary:
	var norm := StudioContracts.normalize_path(raw_path)
	if norm.is_empty():
		return {"ok": false, "error": "Import path is empty."}
	if DirAccess.dir_exists_absolute(norm):
		return _import_package_dir(norm)
	if not FileAccess.file_exists(norm):
		return {"ok": false, "error": "Path does not exist: %s" % norm}
	var ext := norm.get_extension().to_lower()
	if ext == "tscn":
		return _import_single_tscn(norm)
	if ext == "zip":
		return _import_package_zip(norm)
	if ModelBundler.is_model_path(norm):
		return _import_model(norm)
	return {"ok": false, "error": "Unsupported asset format '.%s'. Expected .tscn, .glb, .gltf, .zip, or package directory." % ext}

func _import_model(abs_path: String) -> Dictionary:
	var asset_id := _library.allocate_unique_id(abs_path.get_file().get_basename(), abs_path)
	var bundle_zip := _library.bundle_zip_for(asset_id)
	var bres := ModelBundler.bundle_model_to_zip(abs_path, bundle_zip, asset_id)
	if not bool(bres.get("ok", false)):
		return bres
	var zimp := _import_package_zip(bundle_zip, asset_id, abs_path, bres)
	if bool(zimp.get("ok", false)):
		zimp["auto_bundled"] = true
		zimp["bundle_report"] = bres
	return zimp

func _import_single_tscn(abs_path: String) -> Dictionary:
	var parse_info := TscnParser.parse_file(abs_path)
	if int(parse_info.get("file_size", 0)) == 0 or (parse_info.get("header", {}) as Dictionary).is_empty():
		return {"ok": false, "error": "Invalid or empty .tscn file (missing [gd_scene] header): %s" % abs_path.get_file()}
	var meta := MetadataResolver.resolve_from_parse(parse_info, abs_path)
	var asset_id := _library.allocate_unique_id(str(meta.get("id", abs_path.get_file().get_basename())), abs_path)
	meta["id"] = asset_id

	if SceneDependencyBundler.needs_bundling(abs_path, parse_info):
		var bundle_zip := _library.bundle_zip_for(asset_id)
		var bres := SceneDependencyBundler.bundle_scene_to_zip(abs_path, bundle_zip, asset_id)
		if bool(bres.get("ok", false)):
			var zimp := _import_package_zip(bundle_zip, asset_id, abs_path, bres)
			if bool(zimp.get("ok", false)):
				zimp["auto_bundled"] = true
				zimp["bundle_report"] = bres
				return zimp

	var content_hash := StudioContracts.compute_file_sha256(abs_path)
	var ext_count := (parse_info.get("ext_resources", []) as Array).size()
	var mtime := int(FileAccess.get_modified_time(abs_path))
	var entry := {
		"id": asset_id,
		"source_path": abs_path,
		"source_kind": StudioContracts.KIND_SINGLE_TSCN,
		"entry_scene_path": abs_path,
		"package_root": str(parse_info.get("project_root", "")),
		"content_hash": content_hash,
		"source_mtime": mtime,
		"source_dirty": false,
		"import_status": "ready" if bool(parse_info.get("ok", false)) else "parse_error",
		"needs_import_pipeline": ext_count > 0,
		"portability": str(parse_info.get("portability", StudioContracts.PORTABILITY_SELF_CONTAINED)),
		"portability_notes": parse_info.get("portability_notes", []),
		"validation_status": "not_run",
		"metadata": meta,
		"static_analysis": _summarize_parse(parse_info),
		"security_summary": _security.build_security_summary(parse_info, StudioContracts.KIND_SINGLE_TSCN),
		"demo_scenes": [],
	}
	return {"ok": true, "asset_id": asset_id, "pending_entry": entry, "parse_info": parse_info}

func _import_package_dir(abs_dir: String) -> Dictionary:
	var pkg_info := _inspect_package_directory(abs_dir)
	if not bool(pkg_info.get("ok", false)):
		return pkg_info
	var entry_scene := str(pkg_info["entry_scene"])
	var manifest_path := str(pkg_info["manifest_path"])
	var demo_scenes: Array = pkg_info["demo_scenes"]
	var parse_info := TscnParser.parse_file(entry_scene)
	var meta := MetadataResolver.resolve_from_parse(parse_info, abs_dir, manifest_path, demo_scenes)
	var asset_id := _library.allocate_unique_id(str(meta.get("id", abs_dir.get_file())), abs_dir)
	meta["id"] = asset_id
	var content_hash := StudioContracts.compute_dir_sha256(abs_dir)
	var mtime := _library._compute_source_mtime(abs_dir, StudioContracts.KIND_PACKAGE_DIR)
	var entry := {
		"id": asset_id,
		"source_path": abs_dir,
		"source_kind": StudioContracts.KIND_PACKAGE_DIR,
		"entry_scene_path": entry_scene,
		"package_root": abs_dir,
		"content_hash": content_hash,
		"source_mtime": mtime,
		"source_dirty": false,
		"import_status": "imported_metadata",
		"needs_import_pipeline": _dir_needs_import(abs_dir),
		"portability": StudioContracts.PORTABILITY_EXTERNAL_DEPS,
		"portability_notes": ["Multi-file asset package (%d files)." % int(pkg_info["file_count"])],
		"validation_status": "not_run",
		"metadata": meta,
		"static_analysis": _summarize_parse(parse_info),
		"security_summary": _security.build_security_summary(parse_info, StudioContracts.KIND_PACKAGE_DIR),
		"demo_scenes": demo_scenes,
	}
	return {"ok": true, "asset_id": asset_id, "pending_entry": entry, "parse_info": parse_info}

static func bundle_content_hash(root_dir: String) -> String:
	var norm_root := StudioContracts.normalize_path(root_dir).trim_suffix("/") + "/"
	var files := StudioContracts.collect_files_recursive(root_dir)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for fp: String in files:
		var rel := StudioContracts.normalize_path(fp).trim_prefix(norm_root)
		if rel.get_file() == "manifest.json" and FileAccess.get_file_as_string(fp).contains("\"bundled_at\""):
			continue
		ctx.update(rel.to_utf8_buffer())
		ctx.update(PackedByteArray([0]))
		ctx.update(StudioContracts.compute_file_sha256(fp).to_utf8_buffer())
		ctx.update(PackedByteArray([10]))
	return ctx.finish().hex_encode()

func _import_package_zip(abs_zip: String, forced_asset_id: String = "", original_scene_path: String = "", bundle_report: Dictionary = {}) -> Dictionary:
	var temp_id := forced_asset_id if forced_asset_id != "" else _library.allocate_unique_id(abs_zip.get_file().get_basename(), abs_zip)
	var extract_dir := _library.workspace_dir_for(temp_id).path_join("extracted")
	PreviewProcessManager._remove_dir_recursive(extract_dir)
	var ext_res := _security.extract_zip_safely(abs_zip, extract_dir)
	if not bool(ext_res.get("ok", false)):
		return {"ok": false, "error": str(ext_res.get("error", "ZIP extraction failed"))}
	var effective_root := _unwrap_single_root_dir(extract_dir)
	var pkg_info := _inspect_package_directory(effective_root)
	if not bool(pkg_info.get("ok", false)):
		return pkg_info
	var entry_scene := str(pkg_info["entry_scene"])
	var manifest_path := str(pkg_info["manifest_path"])
	var demo_scenes: Array = pkg_info["demo_scenes"]
	var parse_info := TscnParser.parse_file(entry_scene)
	var meta := MetadataResolver.resolve_from_parse(parse_info, original_scene_path if original_scene_path != "" else abs_zip, manifest_path, demo_scenes)
	var asset_id := forced_asset_id if forced_asset_id != "" else _library.allocate_unique_id(str(meta.get("id", temp_id)), abs_zip)
	meta["id"] = asset_id
	var content_hash := bundle_content_hash(effective_root) if original_scene_path != "" else StudioContracts.compute_file_sha256(abs_zip)
	var mtime := int(FileAccess.get_modified_time(original_scene_path if original_scene_path != "" else abs_zip))
	var notes: Array = ["ZIP multi-file package (%d files extracted safely)." % int(pkg_info["file_count"])]
	if original_scene_path != "":
		notes = ["Auto-bundled to portable ZIP from '%s' (%d files)." % [original_scene_path.get_file(), int(bundle_report.get("file_count", int(pkg_info["file_count"])))]]
		for bw: Variant in (bundle_report.get("warnings", []) as Array):
			notes.append(str(bw))
		for bm: Variant in (bundle_report.get("missing_refs", []) as Array):
			notes.append("Missing dependency during bundling: %s" % str(bm))
	var entry := {
		"id": asset_id,
		"source_path": abs_zip,
		"original_scene_path": original_scene_path,
		"auto_bundled": original_scene_path != "",
		"bundle_report": bundle_report,
		"source_kind": StudioContracts.KIND_PACKAGE_ZIP,
		"entry_scene_path": entry_scene,
		"package_root": effective_root,
		"content_hash": content_hash,
		"source_mtime": mtime,
		"source_dirty": false,
		"import_status": "auto_bundled_zip" if original_scene_path != "" else "extracted_zip",
		"needs_import_pipeline": _dir_needs_import(effective_root),
		"portability": StudioContracts.PORTABILITY_EXTERNAL_DEPS,
		"portability_notes": notes,
		"validation_status": "not_run",
		"metadata": meta,
		"static_analysis": _summarize_parse(parse_info),
		"security_summary": _security.build_security_summary(parse_info, StudioContracts.KIND_PACKAGE_ZIP),
		"demo_scenes": demo_scenes,
	}
	return {"ok": true, "asset_id": asset_id, "pending_entry": entry, "parse_info": parse_info}

static func session_build_tag(entry: Dictionary, kind: String, pkg_root: String) -> String:
	var content := StudioContracts.compute_dir_sha256(pkg_root) if kind == StudioContracts.KIND_PACKAGE_DIR else str(entry.get("content_hash", ""))
	return content.substr(0, 10)

func _build_marker_path(asset_id: String, build_tag: String) -> String:
	return _library.workspace_dir_for(asset_id).path_join("built_%s.json" % build_tag)

func _reuse_session_build(tree: SceneTree, asset_id: String, safe_id: String, build_tag: String, scene_rel: String) -> Dictionary:
	var marker_path := _build_marker_path(asset_id, build_tag)
	var pack_zip := _library.workspace_dir_for(asset_id).path_join("pack_%s.zip" % build_tag)
	if not FileAccess.file_exists(marker_path) or not FileAccess.file_exists(pack_zip):
		return {}
	var marker: Variant = JSON.parse_string(FileAccess.get_file_as_string(marker_path))
	if not (marker is Dictionary):
		return {}
	var scene_map: Dictionary = (marker as Dictionary).get("scene_map", {})
	var mounted_rel := str(scene_map.get(scene_rel, scene_rel))
	var mount_prefix := "_pkg/%s_%s/" % [safe_id, build_tag]
	var csharp_dll := ""
	if bool((marker as Dictionary).get("has_csharp", false)):
		var cs_res := await _build_csharp_assembly(tree, asset_id, _library.workspace_dir_for(asset_id).path_join("godot_ws"), mount_prefix, build_tag)
		if not bool(cs_res.get("ok", false)) or not bool(cs_res.get("cached", false)):
			return {}
		csharp_dll = str(cs_res.get("dll_path", ""))
	if not ProjectSettings.load_resource_pack(pack_zip, true):
		return {}
	return {
		"ok": true,
		"pack_zip": pack_zip,
		"csharp_dll": csharp_dll,
		"mount_prefix": mount_prefix,
		"mounted_scene_path": "res://%s%s" % [mount_prefix, mounted_rel],
		"import_report": (marker as Dictionary).get("import_report", {"ok": true, "skipped": true}),
		"reused_session_build": true,
	}

func prepare_mountable_package(tree: SceneTree, entry: Dictionary, target_scene_abs: String = "") -> Dictionary:
	var asset_id := str(entry.get("id", "pkg"))
	var kind := str(entry.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var pkg_root := StudioContracts.normalize_path(str(entry.get("package_root", "")))
	if kind == StudioContracts.KIND_PACKAGE_ZIP:
		var extract_dir := _library.workspace_dir_for(asset_id).path_join("extracted")
		if not DirAccess.dir_exists_absolute(pkg_root):
			_phase("Unpacking")
			var zip_src := str(entry.get("source_path", ""))
			var ext_res: Dictionary = await ThreadJob.run(tree, func() -> Dictionary:
				PreviewProcessManager._remove_dir_recursive(extract_dir)
				return _security.extract_zip_safely(zip_src, extract_dir)
			, "unpack")
			if not bool(ext_res.get("ok", false)):
				return {"ok": false, "error": str(ext_res.get("error", "ZIP extraction failed"))}
			pkg_root = _unwrap_single_root_dir(extract_dir)

	if pkg_root.is_empty() or not DirAccess.dir_exists_absolute(pkg_root):
		return {"ok": false, "error": "Package root directory not found: %s" % pkg_root}

	var scene_abs := StudioContracts.normalize_path(target_scene_abs if target_scene_abs != "" else str(entry.get("entry_scene_path", "")))
	var norm_root := pkg_root.trim_suffix("/") + "/"
	if not scene_abs.begins_with(norm_root):
		return {"ok": false, "error": "Entry scene escapes package root."}
	var scene_rel := scene_abs.trim_prefix(norm_root)

	_phase("Checking package")
	var build_tag := session_build_tag(entry, kind, pkg_root)
	var safe_id := StudioContracts.sanitize_id(asset_id)
	if build_tag != "":
		var reused := await _reuse_session_build(tree, asset_id, safe_id, build_tag, scene_rel)
		if not reused.is_empty():
			return reused

	_phase("Copying files")
	var ws_dir := _library.workspace_dir_for(asset_id).path_join("godot_ws")
	await ThreadJob.run(tree, _copy_into_workspace.bind(pkg_root, norm_root, ws_dir), "copy")

	var import_report := {"ok": true, "skipped": true, "log": "", "errors": []}
	if _dir_needs_import(ws_dir):
		_phase("Importing resources")
		import_report = await _process_mgr.run_godot_import(tree, ws_dir, 60000)

	_phase("Converting resources")
	await _textify_imported_resources_with_deps(tree, ws_dir)
	var bin_converted := await _convert_binary_scenes_in_workspace(tree, ws_dir)
	if not bin_converted.is_empty():
		for old_rel: Variant in bin_converted.keys():
			if scene_rel == str(old_rel):
				scene_rel = str(bin_converted[old_rel])

	var rev := int(entry.get("revision", 1))
	var has_csharp := _dir_has_csharp(ws_dir)
	var hash_tag := build_tag
	if hash_tag.is_empty():
		hash_tag = "r%d_%d" % [rev, Time.get_ticks_msec() % 1000000]
	var mount_prefix := "_pkg/%s_%s/" % [safe_id, hash_tag]
	var pack_zip := _library.workspace_dir_for(asset_id).path_join("pack_%s.zip" % hash_tag)
	_phase("Packing")
	var packed: Variant = await ThreadJob.run(tree, _build_rewritten_zip.bind(ws_dir, mount_prefix, pack_zip), "pack")
	var pack_res: Dictionary = packed if packed is Dictionary else {"ok": false, "error": "Packing failed."}
	if not bool(pack_res.get("ok", false)):
		return pack_res

	var csharp_dll := ""
	if has_csharp:
		_phase("Compiling C#")
		var cs_res := await _build_csharp_assembly(tree, asset_id, ws_dir, mount_prefix, hash_tag)
		if not bool(cs_res.get("ok", false)):
			return cs_res
		csharp_dll = str(cs_res.get("dll_path", ""))

	_phase("Mounting")
	var mounted := ProjectSettings.load_resource_pack(pack_zip, true)
	if not mounted:
		return {"ok": false, "error": "ProjectSettings.load_resource_pack failed for %s" % pack_zip}
	if build_tag != "":
		DiagHarness.write_json(_build_marker_path(asset_id, build_tag), {"scene_map": bin_converted, "has_csharp": has_csharp, "import_report": import_report})

	return {
		"ok": true,
		"pack_zip": pack_zip,
		"csharp_dll": csharp_dll,
		"mount_prefix": mount_prefix,
		"mounted_scene_path": "res://%s%s" % [mount_prefix, scene_rel],
		"import_report": import_report,
		"rewritten_classes": pack_res.get("class_map", {}),
	}

func _copy_into_workspace(pkg_root: String, norm_root: String, ws_dir: String) -> bool:
	PreviewProcessManager._remove_dir_recursive(ws_dir)
	DirAccess.make_dir_recursive_absolute(ws_dir)
	var has_project_godot := false
	for fp: String in StudioContracts.collect_files_recursive(pkg_root):
		var rel := StudioContracts.normalize_path(fp).trim_prefix(norm_root)
		if not _security.is_safe_relative_path(rel):
			continue
		if rel == "project.godot":
			has_project_godot = true
		var dst := ws_dir.path_join(rel)
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		LibraryManager._copy_file_exact(fp, dst)
	if not has_project_godot:
		var pf := FileAccess.open(ws_dir.path_join("project.godot"), FileAccess.WRITE)
		pf.store_string("config_version=5\n\n[application]\nconfig/name=\"MoodGDShowroomWorkspace\"\n\n[rendering]\nrenderer/rendering_method=\"forward_plus\"\n")
		pf.close()
	return true

func _textify_imported_resources_with_deps(tree: SceneTree, ws_dir: String) -> int:
	var rx_path := RegEx.new()
	rx_path.compile("(?m)^(path(?:\\.[a-z0-9_]+)?)=\"(res://\\.godot/imported/[^\"]+\\.(?:scn|res))\"")
	var import_files: Dictionary = {}
	var targets: Array[String] = []
	for fp: String in StudioContracts.collect_files_recursive(ws_dir, PackedStringArray([".git", ".godot", "bin", "obj"])):
		if fp.get_extension().to_lower() != "import":
			continue
		var txt := FileAccess.get_file_as_string(fp)
		for m: RegExMatch in rx_path.search_all(txt):
			var p := m.get_string(2)
			if not targets.has(p):
				targets.append(p)
			import_files[fp] = true
	if targets.is_empty():
		return 0
	var godot_bin := str(_settings.get_value("godot_editor_path", ""))
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		godot_bin = SettingsStore.detect_godot_editor_path()
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		return 0
	var conv_script := ws_dir.path_join("_studio_textify_imported.gd")
	var src := """extends SceneTree
func _initialize() -> void:
	var items: Array = JSON.parse_string(%s)
	for item: Variant in items:
		var p := str(item)
		if ResourceLoader.get_dependencies(p).is_empty():
			continue
		var res := ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE)
		if res != null:
			ResourceSaver.save(res, p.get_basename() + (".tscn" if p.get_extension() == "scn" else ".tres"))
	quit(0)
""" % JSON.stringify(JSON.stringify(targets))
	var sf := FileAccess.open(conv_script, FileAccess.WRITE)
	if sf == null:
		return 0
	sf.store_string(src)
	sf.close()
	var args := PackedStringArray(["--headless", "--path", ws_dir, "--script", "res://_studio_textify_imported.gd", "--quit-after", "6"])
	await _process_mgr.run_subprocess_with_timeout(tree, godot_bin, args, 120000)
	if FileAccess.file_exists(conv_script):
		DirAccess.remove_absolute(conv_script)
	var converted: Dictionary = {}
	for p: String in targets:
		var text_res := p.get_basename() + (".tscn" if p.get_extension() == "scn" else ".tres")
		if FileAccess.file_exists(ws_dir.path_join(text_res.trim_prefix("res://"))):
			converted[p] = text_res
	if converted.is_empty():
		return 0
	for fp: String in import_files.keys():
		var txt := FileAccess.get_file_as_string(fp)
		var changed := false
		for old_p: String in converted.keys():
			if txt.contains("\"%s\"" % old_p):
				txt = txt.replace("\"%s\"" % old_p, "\"%s\"" % str(converted[old_p]))
				changed = true
		if changed:
			var wf := FileAccess.open(fp, FileAccess.WRITE)
			if wf != null:
				wf.store_string(txt)
				wf.close()
	return converted.size()

func _convert_binary_scenes_in_workspace(tree: SceneTree, ws_dir: String) -> Dictionary:
	var norm_ws := StudioContracts.normalize_path(ws_dir).trim_suffix("/") + "/"
	var targets: Array[Dictionary] = []
	for fp: String in StudioContracts.collect_files_recursive(ws_dir, PackedStringArray([".git", ".godot", "bin", "obj"])):
		var ext := fp.get_extension().to_lower()
		if ext == "scn" or ext == "res":
			var rel := StudioContracts.normalize_path(fp).trim_prefix(norm_ws)
			var new_rel := rel.substr(0, rel.length() - ext.length()) + ("tscn" if ext == "scn" else "tres")
			targets.append({"old_rel": rel, "new_rel": new_rel, "old_abs": fp, "new_abs": ws_dir.path_join(new_rel)})
	if targets.is_empty():
		return {}
	var godot_bin := str(_settings.get_value("godot_editor_path", ""))
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		godot_bin = SettingsStore.detect_godot_editor_path()
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		return {}
	var conv_script := ws_dir.path_join("_studio_conv_bin.gd")
	var list_json := JSON.stringify(targets)
	var src := """extends SceneTree
func _initialize() -> void:
	var items: Array = JSON.parse_string(%s)
	for item: Variant in items:
		var d: Dictionary = item
		var res := ResourceLoader.load("res://" + str(d["old_rel"]), "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if res != null:
			ResourceSaver.save(res, "res://" + str(d["new_rel"]))
	quit(0)
""" % JSON.stringify(list_json)
	var sf := FileAccess.open(conv_script, FileAccess.WRITE)
	if sf == null:
		return {}
	sf.store_string(src)
	sf.close()
	var args := PackedStringArray(["--headless", "--path", ws_dir, "--script", "res://_studio_conv_bin.gd", "--quit-after", "6"])
	await _process_mgr.run_subprocess_with_timeout(tree, godot_bin, args, 30000)
	if FileAccess.file_exists(conv_script):
		DirAccess.remove_absolute(conv_script)
	var mapped: Dictionary = {}
	for t: Dictionary in targets:
		if FileAccess.file_exists(str(t["new_abs"])):
			mapped[str(t["old_rel"])] = str(t["new_rel"])
			if FileAccess.file_exists(str(t["old_abs"])):
				DirAccess.remove_absolute(str(t["old_abs"]))
	if not mapped.is_empty():
		for fp2: String in StudioContracts.collect_files_recursive(ws_dir, PackedStringArray([".git", ".godot", "bin", "obj"])):
			if not TEXT_REWRITE_EXTS.has(fp2.get_extension().to_lower()):
				continue
			var rf := FileAccess.open(fp2, FileAccess.READ)
			if rf == null:
				continue
			var txt := rf.get_as_text()
			rf.close()
			var changed := false
			for old_r: Variant in mapped.keys():
				var os := str(old_r)
				var ns := str(mapped[old_r])
				if txt.contains(os):
					txt = txt.replace(os, ns)
					changed = true
			if changed:
				var wf := FileAccess.open(fp2, FileAccess.WRITE)
				if wf != null:
					wf.store_string(txt)
					wf.close()
	return mapped

func _dir_has_csharp(abs_dir: String) -> bool:
	for fp: String in StudioContracts.collect_files_recursive(abs_dir, PackedStringArray([".git", ".godot", "bin", "obj"])):
		if fp.get_extension().to_lower() == "cs":
			return true
	return false

static func _rewrite_res_paths(text: String, mount_prefix: String) -> String:
	var rx := RegEx.new()
	rx.compile("res://(?![\\s\"'\\\\,;\\)\\]\\}]|_pkg/)")
	return rx.sub(text, "res://%s" % mount_prefix, true)

static func _sanitize_define_constants(raw: String) -> String:
	var rx := RegEx.new()
	rx.compile("[^A-Za-z0-9_; ]")
	return rx.sub(raw, "", true).strip_edges()

static func _sanitize_package_ref(raw_tag: String) -> String:
	var rx_inc := RegEx.new()
	rx_inc.compile("\\bInclude=\"([A-Za-z0-9_.\\-]+)\"")
	var rx_ver := RegEx.new()
	rx_ver.compile("\\bVersion=\"([A-Za-z0-9_.\\-\\*]+)\"")
	var m_inc := rx_inc.search(raw_tag)
	var m_ver := rx_ver.search(raw_tag)
	if m_inc == null or m_ver == null:
		return ""
	return "<PackageReference Include=\"%s\" Version=\"%s\" />" % [m_inc.get_string(1), m_ver.get_string(1)]

func _build_csharp_assembly(tree: SceneTree, asset_id: String, ws_dir: String, mount_prefix: String, hash_tag: String) -> Dictionary:
	var safe_id := StudioContracts.sanitize_id(asset_id)
	var asm_name := "TscnPkg_%s_%s" % [safe_id, hash_tag]
	var cs_dir := _library.workspace_dir_for(asset_id).path_join("cs_" + hash_tag)
	var out_dll := cs_dir.path_join(".godot/mono/temp/bin/Release/%s.dll" % asm_name)
	if FileAccess.file_exists(out_dll):
		return {"ok": true, "dll_path": out_dll, "assembly_name": asm_name, "cached": true}

	PreviewProcessManager._remove_dir_recursive(cs_dir)
	DirAccess.make_dir_recursive_absolute(cs_dir)

	var pf := FileAccess.open(cs_dir.path_join("project.godot"), FileAccess.WRITE)
	pf.store_string("config_version=5\n\n[application]\nconfig/name=\"%s\"\nconfig/features=PackedStringArray(\"4.7\", \"C#\")\n\n[dotnet]\nproject/assembly_name=\"%s\"\n" % [asm_name, asm_name])
	pf.close()

	var norm_ws := StudioContracts.normalize_path(ws_dir).trim_suffix("/") + "/"
	var extra_refs: Array[String] = []
	var define_consts := ""
	var all_files := StudioContracts.collect_files_recursive(ws_dir, PackedStringArray([".git", ".godot", "bin", "obj"]))
	for fp: String in all_files:
		var rel := StudioContracts.normalize_path(fp).trim_prefix(norm_ws)
		var ext := rel.get_extension().to_lower()
		if ext == "cs":
			var rf := FileAccess.open(fp, FileAccess.READ)
			if rf == null:
				continue
			var src := rf.get_as_text()
			rf.close()
			src = _rewrite_res_paths(src, mount_prefix)
			var dst := cs_dir.path_join(mount_prefix + rel)
			DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
			var wf := FileAccess.open(dst, FileAccess.WRITE)
			if wf != null:
				wf.store_string(src)
				wf.close()
		elif ext == "csproj":
			var cf := FileAccess.open(fp, FileAccess.READ)
			if cf != null:
				var ctxt := cf.get_as_text()
				cf.close()
				var rx_pkg := RegEx.new()
				rx_pkg.compile("<PackageReference\\b[^>]*/>")
				for mp: RegExMatch in rx_pkg.search_all(ctxt):
					var clean_tag := _sanitize_package_ref(mp.get_string(0))
					if clean_tag != "" and not extra_refs.has(clean_tag):
						extra_refs.append(clean_tag)
				var rx_def := RegEx.new()
				rx_def.compile("<DefineConstants>([^<]+)</DefineConstants>")
				var md := rx_def.search(ctxt)
				if md != null:
					define_consts = _sanitize_define_constants(md.get_string(1))

	var ver_info := Engine.get_version_info()
	var sdk_ver := "%d.%d.%d" % [int(ver_info["major"]), int(ver_info["minor"]), int(ver_info["patch"])]
	var extra_props := ("    <DefineConstants>%s</DefineConstants>\n" % define_consts) if define_consts != "" else ""
	var pkg_block := ""
	if not extra_refs.is_empty():
		pkg_block = "  <ItemGroup>\n"
		for pr: String in extra_refs:
			pkg_block += "    %s\n" % pr
		pkg_block += "  </ItemGroup>\n"
	var csproj_text := """<Project Sdk="Godot.NET.Sdk/%s">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <EnableDynamicLoading>true</EnableDynamicLoading>
    <AssemblyName>%s</AssemblyName>
    <LangVersion>latest</LangVersion>
    <Nullable>disable</Nullable>
    <Optimize>true</Optimize>
    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>
    <InvariantGlobalization>true</InvariantGlobalization>
    <UseSharedCompilation>false</UseSharedCompilation>
    <GodotProjectDir>$(MSBuildProjectDirectory)</GodotProjectDir>
%s  </PropertyGroup>
%s</Project>
""" % [sdk_ver, asm_name, extra_props, pkg_block]

	var csproj_path := cs_dir.path_join("%s.csproj" % asm_name)
	var wcs := FileAccess.open(csproj_path, FileAccess.WRITE)
	wcs.store_string(csproj_text)
	wcs.close()

	var build_res := await _process_mgr.run_dotnet_build(tree, csproj_path, 120000)
	if not bool(build_res.get("ok", false)):
		return {
			"ok": false,
			"error": "C# build failed for '%s': %s" % [asset_id, str(build_res.get("error", "dotnet build failed"))],
			"build_log": str(build_res.get("log", "")),
		}
	if not FileAccess.file_exists(out_dll):
		for cand: String in StudioContracts.collect_files_recursive(cs_dir, PackedStringArray(["obj"])):
			if cand.get_file().to_lower() == (asm_name + ".dll").to_lower():
				out_dll = StudioContracts.normalize_path(cand)
				break
	if not FileAccess.file_exists(out_dll):
		return {"ok": false, "error": "C# build succeeded but output assembly was not found: %s" % out_dll}
	return {"ok": true, "dll_path": out_dll, "assembly_name": asm_name, "cached": false}

func _build_rewritten_zip(ws_dir: String, mount_prefix: String, out_zip: String) -> Dictionary:
	var all_files := StudioContracts.collect_files_recursive(ws_dir, PackedStringArray([".git", "__pycache__"]))
	var norm_ws := StudioContracts.normalize_path(ws_dir).trim_suffix("/") + "/"
	var class_map: Dictionary = {}
	var rx_class := RegEx.new()
	rx_class.compile("(?m)^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)(?:\\s*,\\s*\"[^\"]*\")?(\\s+extends\\s+[^\\n]*)?[ \\t]*\\r?$")

	for fp: String in all_files:
		if fp.get_extension().to_lower() != "gd":
			continue
		var rel := StudioContracts.normalize_path(fp).trim_prefix(norm_ws)
		var rf := FileAccess.open(fp, FileAccess.READ)
		if rf == null:
			continue
		var src := rf.get_as_text()
		rf.close()
		var m := rx_class.search(src)
		if m != null:
			class_map[m.get_string(1)] = "res://%s%s" % [mount_prefix, rel]

	var zp := ZIPPacker.new()
	var zerr := zp.open(out_zip)
	if zerr != OK:
		return {"ok": false, "error": "Failed to open pack ZIP for writing (err %d)" % zerr}

	var rx_uid := RegEx.new()
	rx_uid.compile("\\s+uid=\"uid://[^\"]*\"")
	var rx_extends := RegEx.new()
	rx_extends.compile("(?m)^extends\\s+([A-Za-z_][A-Za-z0-9_]*)[ \\t]*\\r?$")

	for fp2: String in all_files:
		var rel2 := StudioContracts.normalize_path(fp2).trim_prefix(norm_ws)
		if rel2 == "project.godot" or rel2.ends_with(".uid"):
			continue
		if rel2.begins_with(".godot/") and not rel2.begins_with(".godot/imported/"):
			continue
		var ext := rel2.get_extension().to_lower()
		var bytes: PackedByteArray
		if TEXT_REWRITE_EXTS.has(ext):
			var tf := FileAccess.open(fp2, FileAccess.READ)
			if tf == null:
				continue
			var text := tf.get_as_text()
			tf.close()
			text = _rewrite_res_paths(text, mount_prefix)
			if ext == "tscn" or ext == "tres":
				text = rx_uid.sub(text, "", true)
			elif ext == "gd":
				text = _rewrite_gdscript_classes(text, "res://%s%s" % [mount_prefix, rel2], class_map, rx_class, rx_extends)
			bytes = text.to_utf8_buffer()
		else:
			var bf := FileAccess.open(fp2, FileAccess.READ)
			if bf == null:
				continue
			bytes = bf.get_buffer(bf.get_length())
			bf.close()
		zp.start_file(mount_prefix + rel2)
		zp.write_file(bytes)
		zp.close_file()
	zp.close()
	return {"ok": true, "class_map": class_map}

func _rewrite_gdscript_classes(src: String, self_res_path: String, class_map: Dictionary, rx_class: RegEx, rx_extends: RegEx) -> String:
	var text := src.replace("\r\n", "\n")
	var self_class_name := ""
	var m_cls := rx_class.search(text)
	if m_cls != null:
		self_class_name = m_cls.get_string(1)
		var inline_ext := m_cls.get_string(2).strip_edges()
		text = rx_class.sub(text, inline_ext, false)
	if self_class_name != "" and text.contains(self_class_name):
		var rx_self_new_infer := RegEx.new()
		rx_self_new_infer.compile("(\\bvar\\s+[A-Za-z_][A-Za-z0-9_]*)\\s*:=(\\s*[^\\n]*\\b%s\\.new\\()" % self_class_name)
		text = rx_self_new_infer.sub(text, "$1 =$2", true)
		var rx_self_new := RegEx.new()
		rx_self_new.compile("\\b%s\\.new\\(" % self_class_name)
		text = rx_self_new.sub(text, "(ResourceLoader.load(\"%s\") as GDScript).new(" % self_res_path, true)
		var rx_self_arr := RegEx.new()
		rx_self_arr.compile("\\bArray\\[\\s*%s\\s*\\]" % self_class_name)
		text = rx_self_arr.sub(text, "Array", true)
		text = _rewrite_self_calls_in_inner_classes(text, self_class_name, self_res_path)
		var rx_self_dot := RegEx.new()
		rx_self_dot.compile("\\b%s\\.([A-Za-z_][A-Za-z0-9_]*)" % self_class_name)
		text = rx_self_dot.sub(text, "$1", true)
		var rx_self_ret := RegEx.new()
		rx_self_ret.compile("->\\s*%s\\b" % self_class_name)
		text = rx_self_ret.sub(text, "-> Variant", true)
		var rx_self_type := RegEx.new()
		rx_self_type.compile(":\\s*%s\\b" % self_class_name)
		text = rx_self_type.sub(text, ": Variant", true)
	var m_ext := rx_extends.search(text)
	if m_ext != null:
		var base_name := m_ext.get_string(1)
		if class_map.has(base_name):
			text = rx_extends.sub(text, "extends \"%s\"" % str(class_map[base_name]), false)
	var preloads: PackedStringArray = []
	for cname_var: Variant in class_map.keys():
		var cname := str(cname_var)
		var target := str(class_map[cname])
		if target == self_res_path:
			continue
		var rx_word := RegEx.new()
		rx_word.compile("\\b%s\\b" % cname)
		if rx_word.search(text) != null:
			preloads.append("const %s = preload(\"%s\")" % [cname, target])
			var rx_ref_infer := RegEx.new()
			rx_ref_infer.compile("(\\bvar\\s+[A-Za-z_][A-Za-z0-9_]*)\\s*:=(\\s*[^\\n]*\\b%s\\b)" % cname)
			text = rx_ref_infer.sub(text, "$1 =$2", true)
	if not preloads.is_empty():
		var lines := text.split("\n")
		var insert_at := 0
		for idx: int in lines.size():
			var raw_ln := lines[idx]
			var trimmed := raw_ln.strip_edges()
			if trimmed.is_empty() or trimmed.begins_with("#"):
				continue
			if raw_ln.begins_with("\t") or raw_ln.begins_with(" "):
				break
			if trimmed.begins_with("extends ") or trimmed.begins_with("@tool") or trimmed.begins_with("@icon"):
				insert_at = idx + 1
				continue
			break
		var out_lines: PackedStringArray = []
		for idx2: int in lines.size():
			if idx2 == insert_at:
				out_lines.append_array(preloads)
			out_lines.append(lines[idx2])
		if insert_at >= lines.size():
			out_lines.append_array(preloads)
		text = "\n".join(out_lines)
	return text

func _rewrite_self_calls_in_inner_classes(text: String, self_class_name: String, self_res_path: String) -> String:
	var rx_inner_start := RegEx.new()
	rx_inner_start.compile("^class\\s+[A-Za-z_][A-Za-z0-9_]*")
	var rx_call := RegEx.new()
	rx_call.compile("\\b%s\\.([A-Za-z_][A-Za-z0-9_]*)\\s*\\(" % self_class_name)
	var rx_infer := RegEx.new()
	rx_infer.compile("(\\bvar\\s+[A-Za-z_][A-Za-z0-9_]*)\\s*:=")
	var lines := text.split("\n")
	var inside := false
	for i: int in lines.size():
		var line := lines[i]
		if rx_inner_start.search(line) != null:
			inside = true
			continue
		if inside and line.strip_edges() != "" and not line.begins_with("\t") and not line.begins_with(" ") and not line.strip_edges().begins_with("#"):
			inside = false
		if not inside or rx_call.search(line) == null:
			continue
		line = rx_call.sub(line, "ResourceLoader.load(\"%s\").$1(" % self_res_path, true)
		lines[i] = rx_infer.sub(line, "$1 =", true)
	return "\n".join(lines)

func _inspect_package_directory(abs_dir: String) -> Dictionary:
	var files := StudioContracts.collect_files_recursive(abs_dir)
	var norm_root := StudioContracts.normalize_path(abs_dir).trim_suffix("/") + "/"
	var manifest_path := ""
	var manifest_dir := abs_dir
	var manifest_entry := ""
	if FileAccess.file_exists(abs_dir.path_join("manifest.json")):
		manifest_path = abs_dir.path_join("manifest.json")
	else:
		for fp_m: String in files:
			if fp_m.get_file().to_lower() == "manifest.json":
				manifest_path = StudioContracts.normalize_path(fp_m)
				manifest_dir = manifest_path.get_base_dir()
				break
	if manifest_path != "":
		var mf := FileAccess.open(manifest_path, FileAccess.READ)
		if mf != null:
			var parsed: Variant = JSON.parse_string(mf.get_as_text())
			mf.close()
			if parsed is Dictionary:
				manifest_entry = str((parsed as Dictionary).get("entry_scene", "")).strip_edges()

	var root_tscns: Array[String] = []
	var all_tscns: Array[String] = []
	var demo_scenes: Array[String] = []
	for fp: String in files:
		if fp.get_extension().to_lower() != "tscn":
			continue
		var norm_fp := StudioContracts.normalize_path(fp)
		var rel := norm_fp.trim_prefix(norm_root)
		all_tscns.append(norm_fp)
		if rel.to_lower().begins_with("demo/") or rel.to_lower().contains("/demo/"):
			demo_scenes.append(norm_fp)
		elif not rel.contains("/"):
			root_tscns.append(norm_fp)

	var entry_scene := ""
	if manifest_entry != "" and SecurityGuard.is_safe_relative_path(manifest_entry):
		var cand := StudioContracts.normalize_path(manifest_dir.path_join(manifest_entry)).simplify_path()
		var cand_root := StudioContracts.normalize_path(abs_dir.path_join(manifest_entry)).simplify_path()
		if cand.to_lower().begins_with(norm_root.to_lower()) and FileAccess.file_exists(cand):
			entry_scene = cand
		elif cand_root.to_lower().begins_with(norm_root.to_lower()) and FileAccess.file_exists(cand_root):
			entry_scene = cand_root
	if entry_scene == "":
		var folder_match := abs_dir.path_join("%s.tscn" % abs_dir.get_file())
		if FileAccess.file_exists(folder_match):
			entry_scene = StudioContracts.normalize_path(folder_match)
	if entry_scene == "" and not root_tscns.is_empty():
		root_tscns.sort()
		entry_scene = root_tscns[0]
	if entry_scene == "":
		for t: String in all_tscns:
			if not demo_scenes.has(t):
				entry_scene = t
				break
	if entry_scene == "" and not all_tscns.is_empty():
		entry_scene = all_tscns[0]
	if entry_scene == "":
		return {"ok": false, "error": "No .tscn entry scene found in package: %s" % abs_dir}

	return {
		"ok": true,
		"entry_scene": entry_scene,
		"manifest_path": manifest_path,
		"demo_scenes": demo_scenes,
		"file_count": files.size(),
	}

func _dir_needs_import(abs_dir: String) -> bool:
	var has_cache := DirAccess.dir_exists_absolute(abs_dir.path_join(".godot/imported"))
	var files := StudioContracts.collect_files_recursive(abs_dir)
	for fp: String in files:
		var ext := fp.get_extension().to_lower()
		if IMPORTABLE_EXTS.has(ext):
			if not has_cache or not FileAccess.file_exists(fp + ".import"):
				return true
	return false

func _unwrap_single_root_dir(extract_dir: String) -> String:
	var d := DirAccess.open(extract_dir)
	if d == null:
		return extract_dir
	var dirs: Array[String] = []
	var files: Array[String] = []
	d.list_dir_begin()
	while true:
		var entry := d.get_next()
		if entry == "":
			break
		if entry == "." or entry == ".." or entry == "__MACOSX":
			continue
		if d.current_is_dir():
			dirs.append(extract_dir.path_join(entry))
		else:
			files.append(entry)
	d.list_dir_end()
	if files.is_empty() and dirs.size() == 1:
		var folder_name := dirs[0].get_file().to_lower()
		if folder_name == "assets":
			return extract_dir
		return dirs[0]
	return extract_dir

func _summarize_parse(parse_info: Dictionary) -> Dictionary:
	return {
		"ok": bool(parse_info.get("ok", false)),
		"node_count": (parse_info.get("nodes", []) as Array).size(),
		"sub_resource_count": (parse_info.get("sub_resources", []) as Array).size(),
		"ext_resource_count": (parse_info.get("ext_resources", []) as Array).size(),
		"embedded_script_count": (parse_info.get("embedded_scripts", []) as Array).size(),
		"embedded_shader_count": (parse_info.get("embedded_shaders", []) as Array).size(),
		"syntax_errors": parse_info.get("syntax_errors", []),
		"warnings": parse_info.get("warnings", []),
		"has_scripts": bool(parse_info.get("has_scripts", false)),
		"has_shaders": bool(parse_info.get("has_shaders", false)),
		"has_animations": bool(parse_info.get("has_animations", false)),
		"has_particles": bool(parse_info.get("has_particles", false)),
		"has_physics": bool(parse_info.get("has_physics", false)),
		"has_audio": bool(parse_info.get("has_audio", false)),
		"ext_resources": parse_info.get("ext_resources", []),
		"sub_resources": parse_info.get("sub_resources", []),
		"dynamic_load_hints": parse_info.get("dynamic_load_hints", []),
	}
