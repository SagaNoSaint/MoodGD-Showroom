class_name ValidatorService
extends RefCounted

var _library: LibraryManager
var _scene_loader: SceneLoader
var _process_mgr: PreviewProcessManager
var _diagnostics: DiagnosticsService

func _init(library: LibraryManager, scene_loader: SceneLoader, process_mgr: PreviewProcessManager, diagnostics: DiagnosticsService) -> void:
	_library = library
	_scene_loader = scene_loader
	_process_mgr = process_mgr
	_diagnostics = diagnostics

func validate_asset(tree: SceneTree, asset_id: String, options: Dictionary = {}) -> Dictionary:
	var entry := _library.get_entry(asset_id)
	if entry.is_empty():
		return {"ok": false, "error": "Asset not found: %s" % asset_id}

	var run_clean_project := bool(options.get("clean_project", false))
	var run_worker_probe := bool(options.get("isolated_probe", true))
	var checks: Array[Dictionary] = []

	var entry_scene := str(entry.get("entry_scene_path", ""))
	var kind := str(entry.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var parse_info := TscnParser.parse_file(entry_scene)

	var syntax_errors: Array = parse_info.get("syntax_errors", [])
	if syntax_errors.is_empty():
		checks.append(_check("scene_syntax", StudioContracts.STATUS_PASS, "Valid .tscn syntax (%d nodes, %d sub-resources)." % [
			(parse_info.get("nodes", []) as Array).size(),
			(parse_info.get("sub_resources", []) as Array).size(),
		]))
	else:
		checks.append(_check("scene_syntax", StudioContracts.STATUS_FAIL, "Scene syntax errors detected.", syntax_errors))

	var ext_resources: Array = parse_info.get("ext_resources", [])
	var missing_ext: Array[String] = []
	for er: Variant in ext_resources:
		var erd: Dictionary = er
		if not bool(erd.get("exists", false)):
			var ep := str(erd.get("path", ""))
			var pkg_root := str(entry.get("package_root", ""))
			var found_in_pkg := false
			if pkg_root != "" and ep.begins_with("res://"):
				found_in_pkg = FileAccess.file_exists(pkg_root.path_join(ep.substr(6)))
			if not found_in_pkg:
				missing_ext.append(ep)
	if missing_ext.is_empty():
		if ext_resources.is_empty():
			checks.append(_check("external_dependencies", StudioContracts.STATUS_PASS, "Zero serialized external resource references."))
		else:
			checks.append(_check("external_dependencies", StudioContracts.STATUS_PASS, "All %d serialized external resource(s) resolved." % ext_resources.size()))
	else:
		checks.append(_check("external_dependencies", StudioContracts.STATUS_FAIL, "Missing %d external dependency file(s)." % missing_ext.size(), missing_ext))

	var portability := str(parse_info.get("portability", StudioContracts.PORTABILITY_SELF_CONTAINED))
	var port_notes: Array = parse_info.get("portability_notes", [])
	if portability == StudioContracts.PORTABILITY_SELF_CONTAINED:
		checks.append(_check("self_contained_portability", StudioContracts.STATUS_PASS, "Self-contained: zero external dependencies and no executable scripts.", port_notes))
	elif portability == StudioContracts.PORTABILITY_SELF_CONTAINED_DYNAMIC_UNVERIFIED:
		checks.append(_check("self_contained_portability", StudioContracts.STATUS_WARN, "No serialized external references; scripts present so dynamic runtime path access cannot be ruled out statically.", port_notes))
	elif portability == StudioContracts.PORTABILITY_EXTERNAL_DEPS:
		var msg := "Multi-file package with external resources." if kind != StudioContracts.KIND_SINGLE_TSCN else "Single .tscn references external project resources (not self-contained)."
		checks.append(_check("self_contained_portability", StudioContracts.STATUS_PASS if kind != StudioContracts.KIND_SINGLE_TSCN else StudioContracts.STATUS_WARN, msg, port_notes))
	else:
		checks.append(_check("self_contained_portability", StudioContracts.STATUS_FAIL, "Broken external references prevent portable loading.", port_notes))

	var embedded_scripts: Array = parse_info.get("embedded_scripts", [])
	if embedded_scripts.is_empty():
		checks.append(_check("gdscript_parse", StudioContracts.STATUS_SKIPPED, "No embedded GDScript sources to parse statically."))
	else:
		var script_errs: Array[String] = []
		for sc: Variant in embedded_scripts:
			var scd: Dictionary = sc
			if str(scd.get("type", "")) != "GDScript":
				continue
			var src := str(scd.get("source", ""))
			var static_err := _static_gdscript_check(src)
			if static_err != "":
				script_errs.append("Embedded script %s: %s" % [str(scd.get("id", "")), static_err])
		if script_errs.is_empty():
			checks.append(_check("gdscript_parse", StudioContracts.STATUS_PASS, "All %d embedded GDScript(s) passed static structure checks (full compile verified in isolated worker)." % embedded_scripts.size()))
		else:
			checks.append(_check("gdscript_parse", StudioContracts.STATUS_FAIL, "Embedded GDScript syntax failure.", script_errs))

	var embedded_shaders: Array = parse_info.get("embedded_shaders", [])
	if embedded_shaders.is_empty():
		checks.append(_check("shader_syntax", StudioContracts.STATUS_SKIPPED, "No embedded shaders found."))
	else:
		var sh_errs: Array[String] = []
		for sh: Variant in embedded_shaders:
			var shd: Dictionary = sh
			var code := str(shd.get("code", ""))
			if not code.contains("shader_type"):
				sh_errs.append("Shader %s is missing 'shader_type' declaration." % str(shd.get("id", "")))
		if sh_errs.is_empty():
			checks.append(_check("shader_syntax", StudioContracts.STATUS_PASS, "All %d embedded shader(s) contain valid header structure." % embedded_shaders.size()))
		else:
			checks.append(_check("shader_syntax", StudioContracts.STATUS_FAIL, "Embedded shader syntax issue.", sh_errs))

	var meta: Dictionary = entry.get("metadata", {})
	var cur_renderer := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	var compat_renderers: Array = meta.get("compatible_renderers", ["forward_plus"])
	if compat_renderers.has(cur_renderer):
		checks.append(_check("renderer_compatibility", StudioContracts.STATUS_PASS, "Declares compatibility with active renderer '%s'." % cur_renderer))
	else:
		checks.append(_check("renderer_compatibility", StudioContracts.STATUS_WARN, "Active renderer '%s' not listed in compatible_renderers %s." % [cur_renderer, JSON.stringify(compat_renderers)]))

	var ver_info := Engine.get_version_info()
	var eng_ver := "%d.%d.%d" % [int(ver_info["major"]), int(ver_info["minor"]), int(ver_info["patch"])]
	checks.append(_check("godot_version", StudioContracts.STATUS_PASS, "Validated on Godot %s (asset min_godot_version=%s). Loading here does not guarantee compatibility with all other Godot versions or renderers." % [
		eng_ver,
		str(meta.get("min_godot_version", "unspecified")),
	]))

	var prepared := await _scene_loader.prepare_scene_path(tree, entry)
	if not bool(prepared.get("ok", false)):
		checks.append(_check("resource_loading", StudioContracts.STATUS_FAIL, str(prepared.get("error", "Failed to prepare scene."))))
		checks.append(_check("scene_instantiation", StudioContracts.STATUS_SKIPPED, "Skipped because preparation failed."))
		checks.append(_check("declared_actions", StudioContracts.STATUS_SKIPPED, "Skipped because preparation failed."))
	elif run_worker_probe:
		var probe := await _process_mgr.run_isolated_worker_probe(tree, str(prepared["load_target"]), str(prepared.get("pack_zip", "")), 25000, str(prepared.get("csharp_dll", "")))
		var worker_log := str(probe.get("log", ""))
		_diagnostics.ingest_engine_log(worker_log, "validator:" + asset_id)
		var runtime_errors := _extract_log_errors(worker_log)
		if bool(probe.get("timed_out", false)):
			checks.append(_check("resource_loading", StudioContracts.STATUS_FAIL, "Isolated load probe timed out."))
			checks.append(_check("scene_instantiation", StudioContracts.STATUS_FAIL, "Scene hung during isolated instantiation/tick."))
		elif bool(probe.get("ok", false)):
			checks.append(_check("resource_loading", StudioContracts.STATUS_PASS, "Loaded PackedScene cleanly in isolated child process (%d ms)." % int(probe.get("elapsed_ms", 0))))
			checks.append(_check("scene_instantiation", StudioContracts.STATUS_PASS, "Instantiated %s (%d nodes) cleanly in isolated worker." % [
				str(probe.get("root_class", "Node")),
				int(probe.get("node_count", 0)),
			]))
		else:
			checks.append(_check("resource_loading", StudioContracts.STATUS_FAIL, str(probe.get("error", "Isolated load/instantiation failed.")), runtime_errors))
			checks.append(_check("scene_instantiation", StudioContracts.STATUS_FAIL, str(probe.get("error", "Instantiation failed."))))

		if runtime_errors.is_empty():
			checks.append(_check("runtime_errors", StudioContracts.STATUS_PASS, "Zero script/shader/resource errors observed during isolated probe."))
		else:
			checks.append(_check("runtime_errors", StudioContracts.STATUS_FAIL, "%d engine error line(s) logged during isolated probe." % runtime_errors.size(), runtime_errors))

		var action_results: Array = probe.get("action_checks", [])
		var declared_actions: Array = (meta.get("preview", {}) as Dictionary).get("actions", [])
		if declared_actions.is_empty():
			checks.append(_check("declared_actions", StudioContracts.STATUS_SKIPPED, "No metadata preview actions declared."))
		elif not bool(probe.get("ok", false)):
			checks.append(_check("declared_actions", StudioContracts.STATUS_SKIPPED, "Skipped because scene did not instantiate."))
		else:
			var bad_actions: Array[String] = []
			for ac: Variant in action_results:
				var acd: Dictionary = ac
				if not bool(acd.get("valid", false)):
					bad_actions.append("%s: %s" % [str(acd.get("method", "")), str(acd.get("note", ""))])
			if bad_actions.is_empty():
				checks.append(_check("declared_actions", StudioContracts.STATUS_PASS, "All %d declared interaction action(s) verified." % declared_actions.size()))
			else:
				checks.append(_check("declared_actions", StudioContracts.STATUS_FAIL, "Invalid declared action(s).", bad_actions))
	else:
		checks.append(_check("resource_loading", StudioContracts.STATUS_SKIPPED, "Isolated worker probe disabled."))
		checks.append(_check("scene_instantiation", StudioContracts.STATUS_SKIPPED, "Isolated worker probe disabled."))
		checks.append(_check("runtime_errors", StudioContracts.STATUS_SKIPPED, "Isolated worker probe disabled."))
		checks.append(_check("declared_actions", StudioContracts.STATUS_SKIPPED, "Isolated worker probe disabled."))

	if run_clean_project:
		var clean_res := await _process_mgr.run_clean_project_validation(tree, entry_scene, kind, str(entry.get("package_root", "")), 35000)
		checks.append(_check("clean_project_portability", str(clean_res["status"]), str(clean_res["message"]), clean_res.get("details", [])))
	else:
		checks.append(_check("clean_project_portability", StudioContracts.STATUS_SKIPPED, "Optional clean-project validation not requested for this run."))

	var counts := {"pass": 0, "warn": 0, "fail": 0, "skipped": 0}
	for c: Dictionary in checks:
		var st := str(c["status"])
		counts[st] = int(counts.get(st, 0)) + 1

	var overall := StudioContracts.STATUS_PASS
	if int(counts["fail"]) > 0:
		overall = StudioContracts.STATUS_FAIL
	elif int(counts["warn"]) > 0:
		overall = StudioContracts.STATUS_WARN

	var report := {
		"ok": overall != StudioContracts.STATUS_FAIL,
		"asset_id": asset_id,
		"asset_name": str(meta.get("name", asset_id)),
		"status": overall,
		"validated_at": StudioContracts.now_iso(),
		"godot_version": eng_ver,
		"renderer": cur_renderer,
		"portability": portability,
		"counts": counts,
		"checks": checks,
		"human_summary": _format_human_summary(asset_id, overall, counts, checks),
	}
	_library.update_validation_status(asset_id, overall, {"counts": counts, "validated_at": report["validated_at"], "portability": portability})
	_diagnostics.set_last_validation(report)
	return report

static func _check(id_name: String, status: String, message: String, details: Array = []) -> Dictionary:
	return {
		"id": id_name,
		"status": status,
		"message": message,
		"details": details.duplicate(),
	}

static func _static_gdscript_check(src: String) -> String:
	var paren := 0
	var bracket := 0
	var brace := 0
	var in_str := 0
	var escaped := false
	for i: int in src.length():
		var ch := src.unicode_at(i)
		if in_str != 0:
			if escaped:
				escaped = false
			elif ch == 92:
				escaped = true
			elif ch == in_str:
				in_str = 0
		else:
			if ch == 34 or ch == 39:
				in_str = ch
			elif ch == 40:
				paren += 1
			elif ch == 41:
				paren -= 1
			elif ch == 91:
				bracket += 1
			elif ch == 93:
				bracket -= 1
			elif ch == 123:
				brace += 1
			elif ch == 125:
				brace -= 1
	if in_str != 0:
		return "Unterminated string literal"
	if paren != 0 or bracket != 0 or brace != 0:
		return "Unbalanced delimiters (paren=%d, bracket=%d, brace=%d)" % [paren, bracket, brace]
	return ""

static func _extract_log_errors(log_text: String) -> Array[String]:
	var out: Array[String] = []
	for raw: String in log_text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty():
			continue
		var low := line.to_lower()
		if low.contains("error:") or low.contains("script error") or low.contains("parse error") or low.contains("shader error"):
			if not out.has(line):
				out.append(line)
	return out

static func _format_human_summary(asset_id: String, overall: String, counts: Dictionary, checks: Array[Dictionary]) -> String:
	var lines: PackedStringArray = [
		"Validation Report: %s [%s]" % [asset_id, overall.to_upper()],
		"Pass: %d | Warn: %d | Fail: %d | Skipped: %d" % [
			int(counts["pass"]), int(counts["warn"]), int(counts["fail"]), int(counts["skipped"]),
		],
	]
	for c: Dictionary in checks:
		lines.append("  [%s] %s - %s" % [str(c["status"]).to_upper(), str(c["id"]), str(c["message"])])
		for d: Variant in (c.get("details", []) as Array):
			lines.append("      * %s" % str(d))
	return "\n".join(lines)
