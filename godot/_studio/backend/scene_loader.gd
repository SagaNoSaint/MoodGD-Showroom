class_name SceneLoader
extends RefCounted

var _importer: PackageImporter
var _diagnostics: DiagnosticsService
var _csharp_bridge: Node = null

func _init(importer: PackageImporter, diagnostics: DiagnosticsService, csharp_bridge: Node = null) -> void:
	_importer = importer
	_diagnostics = diagnostics
	_csharp_bridge = csharp_bridge

func prepare_scene_path(tree: SceneTree, entry: Dictionary, target_scene_abs: String = "") -> Dictionary:
	var kind := str(entry.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var scene_abs := StudioContracts.normalize_path(target_scene_abs if target_scene_abs != "" else str(entry.get("entry_scene_path", "")))
	if scene_abs.is_empty() or not FileAccess.file_exists(scene_abs):
		return {"ok": false, "error": "Target scene file missing: %s" % scene_abs}

	var needs_pack := kind != StudioContracts.KIND_SINGLE_TSCN
	if not needs_pack and bool(entry.get("needs_import_pipeline", false)) and str(entry.get("package_root", "")) != "":
		needs_pack = true

	if not needs_pack:
		return {
			"ok": true,
			"loading_path": "self_contained_direct",
			"load_target": scene_abs,
			"pack_zip": "",
			"import_report": {"ok": true, "skipped": true, "reason": "Self-contained .tscn loaded directly without external import pipeline."},
		}

	var pack_res := await _importer.prepare_mountable_package(tree, entry, scene_abs)
	if not bool(pack_res.get("ok", false)):
		return {
			"ok": false,
			"loading_path": "multifile_package",
			"error": str(pack_res.get("error", "Failed to prepare multi-file package.")),
		}
	var import_rep: Dictionary = pack_res.get("import_report", {})
	if not bool(import_rep.get("ok", true)):
		_diagnostics.log_warning("resource", "Package import reported issues: %s" % str(import_rep.get("error", "")), str(entry.get("id", "")))
	return {
		"ok": true,
		"loading_path": "multifile_package",
		"load_target": str(pack_res["mounted_scene_path"]),
		"pack_zip": str(pack_res.get("pack_zip", "")),
		"csharp_dll": str(pack_res.get("csharp_dll", "")),
		"mount_prefix": str(pack_res.get("mount_prefix", "")),
		"reused_session_build": bool(pack_res.get("reused_session_build", false)),
		"import_report": import_rep,
	}

const RENDERING_DEVICE_SCRIPT_EXTS: Array[String] = ["gd", "cs", "tscn", "tres"]
const RENDERING_DEVICE_CALLS := "get_rendering_device|GetRenderingDevice|create_local_rendering_device|CreateLocalRenderingDevice"

static func needs_rendering_device(prepared: Dictionary) -> bool:
	var calls := RegEx.create_from_string(RENDERING_DEVICE_CALLS)
	var pack_zip := str(prepared.get("pack_zip", ""))
	if pack_zip != "":
		var zip := ZIPReader.new()
		if zip.open(pack_zip) != OK:
			return false
		var found := false
		for member: String in zip.get_files():
			if RENDERING_DEVICE_SCRIPT_EXTS.has(member.get_extension().to_lower()):
				if calls.search(zip.read_file(member).get_string_from_utf8()) != null:
					found = true
					break
		zip.close()
		return found
	var load_target := str(prepared.get("load_target", ""))
	return FileAccess.file_exists(load_target) and calls.search(FileAccess.get_file_as_string(load_target)) != null

func instantiate_prepared(prepared: Dictionary) -> Dictionary:
	var load_target := str(prepared.get("load_target", ""))
	if load_target.is_empty():
		return {"ok": false, "error": "No load target provided."}
	var csharp_dll := str(prepared.get("csharp_dll", ""))
	if csharp_dll != "":
		if _csharp_bridge == null or not is_instance_valid(_csharp_bridge):
			var msg := "C# (.NET) bridge is unavailable in this runtime."
			_diagnostics.log_error("resource", msg, load_target)
			return {"ok": false, "error": msg}
		var bres: Dictionary = _csharp_bridge.call("LoadDynamicAssembly", csharp_dll)
		if not bool(bres.get("ok", false)):
			var berr := "Failed to register C# assembly: %s" % str(bres.get("error", "unknown error"))
			_diagnostics.log_error("resource", berr, load_target)
			return {"ok": false, "error": berr}
	var res := ResourceLoader.load(load_target, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	if res == null:
		_diagnostics.log_error("resource", "ResourceLoader.load returned null for: %s" % load_target, load_target)
		return {"ok": false, "error": "Failed to load scene resource: %s" % load_target}
	if not (res is PackedScene):
		_diagnostics.log_error("resource", "Loaded resource is not a PackedScene (%s)" % res.get_class(), load_target)
		return {"ok": false, "error": "Resource is not a PackedScene: %s" % res.get_class()}
	var packed: PackedScene = res
	if not packed.can_instantiate():
		_diagnostics.log_error("resource", "PackedScene.can_instantiate() returned false", load_target)
		return {"ok": false, "error": "Scene cannot be instantiated."}
	var instance := packed.instantiate()
	if instance == null:
		_diagnostics.log_error("resource", "PackedScene.instantiate() returned null", load_target)
		return {"ok": false, "error": "Scene instantiation returned null."}
	return {
		"ok": true,
		"instance": instance,
		"packed_scene": packed,
		"load_target": load_target,
	}
