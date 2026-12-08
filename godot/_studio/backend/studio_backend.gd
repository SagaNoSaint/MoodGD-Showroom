class_name StudioBackend
extends Node

signal library_changed()
signal asset_updated(asset_id: String)
signal asset_loading_started(asset_id: String)
signal asset_loading_cancelled(asset_id: String)
signal asset_loading_phase(asset_id: String, phase: String)
signal asset_loaded(asset_id: String, info: Dictionary)
signal asset_load_failed(asset_id: String, error: String)
signal asset_unloaded()
signal source_file_changed(asset_id: String)
signal properties_changed(node_path: String)
signal shaders_changed()
signal animations_changed()
signal actions_changed()
signal camera_changed(state: Dictionary)
signal environment_changed(state: Dictionary)
signal showroom_changed(state: Dictionary)
signal simulation_changed(state: Dictionary)
signal asset_transform_changed(state: Dictionary)
signal diagnostics_changed()
signal signal_event_logged(entry: Dictionary)
signal validation_completed(report: Dictionary)
signal worker_crashed(asset_id: String, reason: String)
signal api_status_changed(info: Dictionary)
signal turntable_progress(done: int, total: int)
signal turntable_finished(result: Dictionary)
signal turntable_spin_changed(state: Dictionary)

var settings: SettingsStore
var security: SecurityGuard
var library: LibraryManager
var diagnostics: DiagnosticsService
var process_mgr: PreviewProcessManager
var importer: PackageImporter
var scene_loader: SceneLoader
var stage: PreviewStage
var csharp_bridge: Node = null
var gif_encoder: Node = null
var properties: PropertyInspectorService
var showroom_properties: PropertyInspectorService
var shaders: ShaderInspectorService
var interactions: InteractionService
var validator: ValidatorService
var turntable: TurntableService
var _turntable_busy: bool = false
var _turntable_cancel: bool = false
var _compare_camera: Dictionary = {}
var automation: AutomationServer

var active_asset_id: String = ""
var active_scene_path: String = ""
var active_parse_info: Dictionary = {}
var _active_prepared: Dictionary = {}
var _source_poll_accum: float = 0.0
var _initialized: bool = false
var _bend_restore: Variant = null
var _probe_passes: Dictionary = {}
var _load_serial: int = 0

func initialize(config: Dictionary = {}) -> void:
	if _initialized:
		return
	var diagnostic_mode := bool(config.get("diagnostic_mode", false))
	var data_dir := str(config.get("data_dir", ""))
	if data_dir.is_empty():
		data_dir = OS.get_user_data_dir().path_join("studio_data")
	var session_trust_all := bool(config.get("trust_all_session", false))
	var explicit_token := str(config.get("api_token", ""))

	settings = SettingsStore.new(data_dir, diagnostic_mode)
	PreviewProcessManager.sweep_dead_scratch_dirs(settings.data_dir)
	remove_legacy_dirs(settings.data_dir)
	security = SecurityGuard.new(settings, session_trust_all, explicit_token)
	library = LibraryManager.new(settings)
	diagnostics = DiagnosticsService.new()
	process_mgr = PreviewProcessManager.new(settings)
	importer = PackageImporter.new(settings, security, library, process_mgr)
	importer.phase_reporter = _report_phase
	if ResourceLoader.exists("res://_studio/dotnet/CSharpAssetBridge.cs"):
		var bridge_script: Script = load("res://_studio/dotnet/CSharpAssetBridge.cs")
		if bridge_script != null:
			csharp_bridge = Node.new()
			csharp_bridge.name = "CSharpAssetBridge"
			csharp_bridge.set_script(bridge_script)
			add_child(csharp_bridge)
	if ResourceLoader.exists("res://_studio/dotnet/GifEncoder.cs"):
		var gif_script: Script = load("res://_studio/dotnet/GifEncoder.cs")
		if gif_script != null:
			gif_encoder = Node.new()
			gif_encoder.name = "GifEncoder"
			gif_encoder.set_script(gif_script)
			add_child(gif_encoder)
	scene_loader = SceneLoader.new(importer, diagnostics, csharp_bridge)
	properties = PropertyInspectorService.new()
	showroom_properties = PropertyInspectorService.new()
	shaders = ShaderInspectorService.new()
	interactions = InteractionService.new(diagnostics)
	validator = ValidatorService.new(library, scene_loader, process_mgr, diagnostics)
	turntable = TurntableService.new(settings, process_mgr, gif_encoder)

	stage = PreviewStage.new()
	stage.name = "PreviewStage"
	add_child(stage)

	automation = AutomationServer.new()
	automation.name = "AutomationServer"
	automation.setup(self)
	add_child(automation)

	_connect_signals()

	stage.set_environment_params({
		"preset": str(settings.get_value("default_env_preset", "studio")),
		"show_grid": bool(settings.get_value("show_grid", true)),
		"show_ground": bool(settings.get_value("show_ground", true)),
	})
	if not diagnostic_mode:
		var recovered := _consume_crash_guard()
		if not recovered.is_empty():
			diagnostics.log_warning("recovery", "Previous session ended unexpectedly during %s (%s). Resetting showroom to Studio Grid." % [
				str(recovered.get("phase", "load")),
				str(recovered.get("target", "")),
			])
			settings.set_value("showroom_id", "none")
		var saved_room := str(settings.get_value("showroom_id", "none"))
		if saved_room == "custom":
			var cpath := str(settings.get_value("showroom_custom_path", ""))
			if cpath != "" and FileAccess.file_exists(cpath):
				set_showroom(cpath)
		elif saved_room != "none" and StudioContracts.SHOWROOM_PRESETS.has(saved_room):
			set_showroom(saved_room)

	var enable_api := bool(config.get("enable_api", settings.get_value("api_enabled", true)))
	if enable_api:
		var api_port := int(config.get("api_port", settings.get_value("api_port", 49152)))
		var api_res := automation.start_server(api_port)
		if bool(api_res.get("ok", false)):
			diagnostics.log_info("automation", "Localhost API listening on 127.0.0.1:%d" % int(api_res["port"]), "automation")
		else:
			diagnostics.log_warning("automation", str(api_res.get("error", "API failed to start")), "automation")

	_initialized = true

func _connect_signals() -> void:
	library.library_changed.connect(func() -> void: library_changed.emit())
	library.asset_updated.connect(func(aid: String) -> void: asset_updated.emit(aid))
	library.source_file_changed.connect(func(aid: String) -> void:
		source_file_changed.emit(aid)
		diagnostics.log_info("library", "Detected source modification on disk for '%s'" % aid, aid)
	)
	properties.properties_changed.connect(func(np: String) -> void: properties_changed.emit(np))
	shaders.shaders_changed.connect(func() -> void: shaders_changed.emit())
	interactions.animations_changed.connect(func() -> void: animations_changed.emit())
	interactions.actions_changed.connect(func() -> void: actions_changed.emit())
	stage.camera_changed.connect(_on_stage_camera_changed)
	stage.environment_changed.connect(func(st: Dictionary) -> void: environment_changed.emit(st))
	stage.showroom_changed.connect(func(st: Dictionary) -> void:
		showroom_properties.bind_scene(stage.get_showroom_instance())
		showroom_changed.emit(st)
	)
	stage.simulation_changed.connect(func(st: Dictionary) -> void: simulation_changed.emit(st))
	stage.asset_transform_changed.connect(func(st: Dictionary) -> void: asset_transform_changed.emit(st))
	stage.turntable_spin_changed.connect(func(st: Dictionary) -> void: turntable_spin_changed.emit(st))
	diagnostics.diagnostics_changed.connect(func() -> void: diagnostics_changed.emit())
	diagnostics.signal_event_logged.connect(func(ev: Dictionary) -> void: signal_event_logged.emit(ev))
	process_mgr.worker_crashed.connect(func(aid: String, reason: String) -> void:
		diagnostics.log_error("process", reason, aid)
		worker_crashed.emit(aid, reason)
	)
	automation.api_status_changed.connect(func(info: Dictionary) -> void: api_status_changed.emit(info))

func _process(delta: float) -> void:
	if not _initialized:
		return
	process_mgr.poll_health()
	_source_poll_accum += delta
	if _source_poll_accum >= 1.5:
		_source_poll_accum = 0.0
		var changed := library.check_source_changes()
		if bool(settings.get_value("auto_reload_on_change", true)) and active_asset_id != "" and changed.has(active_asset_id):
			reload_asset(active_asset_id)

func shutdown() -> void:
	if not _initialized:
		return
	var gp := _session_guard_path()
	if not gp.is_empty() and FileAccess.file_exists(gp):
		DirAccess.remove_absolute(gp)
	ThreadJob.wait_all()
	Engine.time_scale = 1.0
	if automation != null:
		automation.stop_server()
	if process_mgr != null:
		process_mgr.shutdown_all()
	if interactions != null:
		interactions.unbind_scene()
	if gif_encoder != null and is_instance_valid(gif_encoder) and gif_encoder.has_method("Cancel"):
		gif_encoder.call("Cancel")
	if stage != null:
		stage.clear_asset()
	if csharp_bridge != null and is_instance_valid(csharp_bridge) and csharp_bridge.has_method("ForceGcCleanup"):
		csharp_bridge.call("ForceGcCleanup")
	if settings != null:
		PreviewProcessManager._remove_dir_recursive(settings.temp_dir)

func _exit_tree() -> void:
	shutdown()

func get_preview_viewport() -> SubViewport:
	return stage.get_viewport_node() if stage != null else null

func get_status() -> Dictionary:
	return {
		"studio_version": StudioContracts.STUDIO_VERSION,
		"godot_version": Engine.get_version_info(),
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")),
		"active_asset_id": active_asset_id,
		"active_scene_path": active_scene_path,
		"asset_loaded": stage.get_active_instance() != null,
		"is_2d": stage.is_2d_mode(),
		"library_count": library.query_assets().size(),
		"camera": stage.get_camera_state(),
		"environment": stage.get_environment_state(),
		"showroom": stage.get_showroom_state(),
		"simulation": stage.get_simulation_state(),
		"transform": stage.get_asset_transform(),
		"turntable_spin": stage.get_turntable_spin_state(),
		"detached_worker": process_mgr.get_detached_status(),
		"api": automation.get_status(),
		"data_dir": settings.data_dir,
	}

func import_asset(path: String) -> Dictionary:
	var res := importer.import_path(path)
	_log_import(path, res)
	return res

func import_asset_async(path: String) -> Dictionary:
	await _wait_turn()
	_phase_asset_id = path.get_file()
	_report_phase("Bundling")
	var built: Variant = await ThreadJob.run(get_tree(), importer.build_import.bind(path), "import")
	_busy = false
	var res := importer.commit_import(built if built is Dictionary else {"ok": false, "error": "Import failed."})
	_log_import(path, res)
	return res

func _log_import(path: String, res: Dictionary) -> void:
	if bool(res.get("ok", false)):
		var aid := str(res["asset_id"])
		if bool(res.get("auto_bundled", false)):
			var br: Dictionary = res.get("bundle_report", {})
			diagnostics.log_info("bundler", "Auto-bundled '%s' -> portable ZIP (%d files, %d missing)" % [
				path.get_file(),
				int(br.get("file_count", 0)),
				(br.get("missing_refs", []) as Array).size(),
			], aid)
			for w: Variant in (br.get("warnings", []) as Array):
				diagnostics.log_warning("bundler", str(w), aid)
			for m: Variant in (br.get("missing_refs", []) as Array):
				diagnostics.log_warning("bundler", "Missing dependency: %s" % str(m), aid)
		else:
			diagnostics.log_info("library", "Imported asset '%s' from %s" % [aid, path], aid)
	else:
		diagnostics.log_error("library", str(res.get("error", "Import failed")), path)

func bundle_scene_to_zip(scene_path: String, out_zip_path: String, asset_id_override: String = "") -> Dictionary:
	var res := SceneDependencyBundler.bundle_scene_to_zip(scene_path, out_zip_path, asset_id_override)
	if bool(res.get("ok", false)):
		diagnostics.log_info("bundler", "Bundled '%s' -> '%s' (%d files)" % [scene_path.get_file(), out_zip_path, int(res.get("file_count", 0))], str(res.get("asset_id", "")))
	else:
		diagnostics.log_error("bundler", str(res.get("error", "Bundle failed")), scene_path)
	return res

func list_assets(filters: Dictionary = {}) -> Array[Dictionary]:
	return library.query_assets(filters)

func get_asset_entry(asset_id: String) -> Dictionary:
	return library.get_entry(asset_id)

func remove_asset(asset_id: String) -> bool:
	if asset_id == active_asset_id or (_busy and asset_id == _phase_asset_id):
		unload_asset()
	return library.remove_asset(asset_id)

func set_favorite(asset_id: String, fav: bool) -> bool:
	return library.set_favorite(asset_id, fav)

func set_user_tags(asset_id: String, tags: Array) -> bool:
	return library.set_user_tags(asset_id, tags)

func inspect_asset(asset_id: String) -> Dictionary:
	var built := ensure_built(asset_id)
	if not bool(built.get("ok", false)):
		return built
	var entry := library.get_entry(asset_id)
	if entry.is_empty():
		return {"ok": false, "error": "Asset not found: %s" % asset_id}
	var scene_abs := str(entry.get("entry_scene_path", ""))
	var parse_info := TscnParser.parse_file(scene_abs)
	var out := {
		"ok": true,
		"asset_id": asset_id,
		"entry": entry,
		"parse": parse_info,
		"is_active": asset_id == active_asset_id and stage.get_active_instance() != null,
		"technical": {},
	}
	if asset_id == active_asset_id and stage.get_active_instance() != null:
		out["technical"] = interactions.build_technical_inspection(parse_info, stage.get_measured_bounds())
		out["properties"] = properties.list_properties(".")
		out["materials"] = shaders.list_materials()
		out["actions"] = interactions.list_actions()
	return out

const LEGACY_TEMP_DIRS: Array[String] = ["workspaces", "bundled_zips", "thumbnails"]

static func remove_legacy_dirs(data_dir: String) -> void:
	for legacy: String in LEGACY_TEMP_DIRS:
		PreviewProcessManager._remove_dir_recursive(data_dir.path_join(legacy))
const SESSION_GUARD_FILE := "session_guard.json"
var _guard_serial: int = 0

func _session_guard_path() -> String:
	return settings.data_dir.path_join(SESSION_GUARD_FILE) if settings != null else ""

func _consume_crash_guard() -> Dictionary:
	var gp := _session_guard_path()
	if gp.is_empty() or not FileAccess.file_exists(gp):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(gp))
	DirAccess.remove_absolute(gp)
	return parsed if parsed is Dictionary else {"phase": "load", "target": ""}

func _arm_crash_guard(phase: String, target: String) -> void:
	if settings == null or settings.diagnostic_mode:
		return
	var gp := _session_guard_path()
	if gp.is_empty():
		return
	_guard_serial += 1
	DiagHarness.write_json(gp, {"phase": phase, "target": target, "ts": Time.get_unix_time_from_system()})

func _disarm_crash_guard_later() -> void:
	if settings == null or settings.diagnostic_mode:
		return
	var serial := _guard_serial
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if serial != _guard_serial:
		return
	var gp := _session_guard_path()
	if not gp.is_empty() and FileAccess.file_exists(gp):
		DirAccess.remove_absolute(gp)

const PROBE_CACHE_FILE := "probe_passes.json"
const PROBE_CACHE_MAX := 256

static func probe_cache_key(entry: Dictionary, scene_abs: String) -> String:
	var kind := str(entry.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var root := StudioContracts.normalize_path(str(entry.get("package_root", ""))).trim_suffix("/")
	var content := str(entry.get("content_hash", ""))
	if kind == StudioContracts.KIND_SINGLE_TSCN:
		content = FileAccess.get_md5(scene_abs)
	elif kind == StudioContracts.KIND_PACKAGE_DIR:
		content = StudioContracts.compute_dir_sha256(root)
	var scene := StudioContracts.normalize_path(scene_abs)
	var rel_scene := scene.trim_prefix(root + "/") if root != "" and scene.begins_with(root + "/") else scene.get_file()
	var exe := OS.get_executable_path()
	return ",".join(PackedStringArray([StudioContracts.STUDIO_VERSION, str(FileAccess.get_modified_time(exe)), kind, content, rel_scene])).md5_text()

func _probe_cache() -> Dictionary:
	if _probe_passes.is_empty():
		var path := settings.data_dir.path_join(PROBE_CACHE_FILE)
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				_probe_passes = parsed
	return _probe_passes

func _probe_passed(key: String) -> bool:
	return key != "" and _probe_cache().has(key)

func _remember_probe_pass(key: String) -> void:
	if key == "":
		return
	var cache := _probe_cache()
	cache[key] = Time.get_unix_time_from_system()
	if cache.size() > PROBE_CACHE_MAX:
		var keys := cache.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return float(cache[a]) < float(cache[b]))
		for i: int in cache.size() - PROBE_CACHE_MAX:
			cache.erase(keys[i])
	DiagHarness.write_json(settings.data_dir.path_join(PROBE_CACHE_FILE), cache)

static func original_source_of(entry: Dictionary) -> String:
	var orig := str(entry.get("original_scene_path", ""))
	return orig if orig != "" else str(entry.get("source_path", ""))

func _derived_files_present(entry: Dictionary) -> bool:
	if str(entry.get("source_kind", "")) != StudioContracts.KIND_PACKAGE_ZIP:
		return true
	if not FileAccess.file_exists(str(entry.get("entry_scene_path", ""))):
		return false
	if not DirAccess.dir_exists_absolute(str(entry.get("package_root", ""))):
		return false
	return not bool(entry.get("auto_bundled", false)) or FileAccess.file_exists(str(entry.get("source_path", "")))

func _rebuild_source(asset_id: String) -> Dictionary:
	var entry := library.get_entry(asset_id)
	if entry.is_empty():
		return {"ok": false, "error": "Asset not found in library: %s" % asset_id}
	if _derived_files_present(entry):
		return {"ok": true, "rebuilt": false}
	var src := original_source_of(entry)
	if not FileAccess.file_exists(src) and not DirAccess.dir_exists_absolute(src):
		return {"ok": false, "error": "The original of '%s' is gone: %s" % [asset_id, src]}
	return {"ok": true, "src": src}

func ensure_built(asset_id: String) -> Dictionary:
	var need := _rebuild_source(asset_id)
	if not need.has("src"):
		return need
	return _finish_rebuild(asset_id, str(need["src"]), importer.import_path(str(need["src"])))

func ensure_built_async(asset_id: String) -> Dictionary:
	var need := _rebuild_source(asset_id)
	if not need.has("src"):
		return need
	_report_phase("Rebuilding")
	var built: Variant = await ThreadJob.run(get_tree(), importer.build_import.bind(str(need["src"])), "rebuild")
	return _finish_rebuild(asset_id, str(need["src"]), importer.commit_import(built if built is Dictionary else {"ok": false, "error": "Rebuild failed."}))

func _finish_rebuild(asset_id: String, src: String, reimp: Dictionary) -> Dictionary:
	if not bool(reimp.get("ok", false)):
		return reimp
	if str(reimp.get("asset_id", "")) != asset_id:
		return {"ok": false, "error": "Rebuilding '%s' from %s produced '%s' instead." % [asset_id, src, str(reimp.get("asset_id", ""))]}
	diagnostics.log_info("library", "Rebuilt the temporary files of '%s' from %s." % [asset_id, src], asset_id)
	return {"ok": true, "rebuilt": true}

var _phase_asset_id: String = ""

func _report_phase(phase: String) -> void:
	asset_loading_phase.emit(_phase_asset_id, phase)

var _busy := false

func is_busy() -> bool:
	return _busy

func _wait_turn() -> void:
	while _busy and is_inside_tree():
		await get_tree().process_frame
	_busy = true

func load_asset(asset_id: String, target_scene_override: String = "", skip_preflight: bool = false) -> Dictionary:
	_load_serial += 1
	var req_serial := _load_serial
	await _wait_turn()
	if req_serial != _load_serial:
		_busy = false
		return {"ok": false, "cancelled": true, "error": "Load cancelled."}
	var res := await _load_asset_inner(asset_id, target_scene_override, skip_preflight, true, req_serial)
	if res.get("cancelled", false):
		asset_loading_cancelled.emit(asset_id)
	_busy = false
	return res

func _load_asset_inner(asset_id: String, target_scene_override: String, skip_preflight: bool, announce: bool, req_serial: int) -> Dictionary:
	if _turntable_busy:
		cancel_turntable()
	_phase_asset_id = asset_id
	if announce:
		asset_loading_started.emit(asset_id)
	_report_phase("Preparing")
	var built := await ensure_built_async(asset_id)
	if req_serial != _load_serial:
		return {"ok": false, "cancelled": true, "error": "Load cancelled."}
	if not bool(built.get("ok", false)):
		var berr := str(built.get("error", "Could not prepare the asset."))
		asset_load_failed.emit(asset_id, berr)
		return {"ok": false, "error": berr}
	if target_scene_override != "" and not FileAccess.file_exists(target_scene_override):
		target_scene_override = ""
	var entry := library.get_entry(asset_id)
	if entry.is_empty():
		var err := "Asset not found in library: %s" % asset_id
		asset_load_failed.emit(asset_id, err)
		return {"ok": false, "error": err}

	var scene_abs := target_scene_override if target_scene_override != "" else str(entry.get("entry_scene_path", ""))
	_report_phase("Reading scene")
	var parsed: Variant = await ThreadJob.run(get_tree(), TscnParser.parse_file.bind(scene_abs), "parse")
	if req_serial != _load_serial:
		return {"ok": false, "cancelled": true, "error": "Load cancelled."}
	var parse_info: Dictionary = parsed if parsed is Dictionary else {"ok": false}
	if not bool(parse_info.get("ok", false)):
		for se: Variant in (parse_info.get("syntax_errors", []) as Array):
			diagnostics.log_error("resource", str(se), asset_id)

	var prepared := await scene_loader.prepare_scene_path(get_tree(), entry, scene_abs)
	if req_serial != _load_serial:
		return {"ok": false, "cancelled": true, "error": "Load cancelled."}
	if not bool(prepared.get("ok", false)):
		var perr := str(prepared.get("error", "Failed to prepare scene."))
		diagnostics.log_error("resource", perr, asset_id)
		asset_load_failed.emit(asset_id, perr)
		return {"ok": false, "error": perr}

	var use_preflight := (not skip_preflight) and bool(settings.get_value("preflight_isolation_probe", true)) and bool(parse_info.get("has_scripts", false))
	_report_phase("Safety check")
	if use_preflight and SceneLoader.needs_rendering_device(prepared):
		use_preflight = false
		diagnostics.log_info("process", "Skipped the headless preflight probe for '%s': it drives the RenderingDevice, which a headless probe does not have." % asset_id, asset_id)
	var probe_key := probe_cache_key(entry, scene_abs) if use_preflight else ""
	if use_preflight and _probe_passed(probe_key):
		use_preflight = false
		diagnostics.log_info("process", "Skipped the preflight probe for '%s': the same content passed it before." % asset_id, asset_id)
	if use_preflight:
		var probe := await process_mgr.run_isolated_worker_probe(get_tree(), str(prepared["load_target"]), str(prepared.get("pack_zip", "")), 25000, str(prepared.get("csharp_dll", "")))
		if req_serial != _load_serial:
			return {"ok": false, "cancelled": true, "error": "Load cancelled."}
		diagnostics.ingest_engine_log(str(probe.get("log", "")), asset_id)
		if not bool(probe.get("ok", false)):
			var werr := str(probe.get("error", "Isolated preflight probe failed."))
			diagnostics.log_error("process", "Preflight isolation blocked unsafe/broken asset '%s': %s" % [asset_id, werr], asset_id)
			asset_load_failed.emit(asset_id, werr)
			return {"ok": false, "isolated_failure": true, "error": werr, "probe": probe}
		_remember_probe_pass(probe_key)

	if req_serial != _load_serial or library.get_entry(asset_id).is_empty():
		return {"ok": false, "cancelled": true, "error": "Load cancelled."}
	if _turntable_busy:
		cancel_turntable()
	_report_phase("Opening scene")
	_arm_crash_guard("load_asset", asset_id)
	if stage.get_active_instance() != null:
		interactions.unbind_scene()
		properties.clear()
		shaders.clear()
		stage.clear_asset()
		if is_inside_tree():
			await get_tree().process_frame
	var inst_res := scene_loader.instantiate_prepared(prepared)
	if not bool(inst_res.get("ok", false)):
		_disarm_crash_guard_later()
		var ierr := str(inst_res.get("error", "Failed to instantiate scene."))
		asset_load_failed.emit(asset_id, ierr)
		return {"ok": false, "error": ierr}

	var instance: Node = inst_res["instance"]
	active_asset_id = asset_id
	active_scene_path = scene_abs
	active_parse_info = parse_info
	_active_prepared = prepared

	var meta: Dictionary = entry.get("metadata", {})
	var preview_cfg: Dictionary = meta.get("preview", {}) if meta.get("preview") is Dictionary else {}
	_report_phase("Placing")
	stage.mount_asset(instance, meta, bool(preview_cfg.get("auto_frame", true)))

	var saved_preset := library.load_preview_preset(asset_id)
	if not saved_preset.is_empty():
		if saved_preset.has("environment"):
			stage.set_environment_params(saved_preset["environment"])
		if saved_preset.has("camera"):
			stage.set_camera_params(saved_preset["camera"])

	properties.bind_scene(instance)
	shaders.bind_scene(instance)
	interactions.bind_scene(instance, meta)
	if bool(preview_cfg.get("auto_play", true)):
		var anim_state := interactions.get_primary_animation_state()
		if bool(anim_state.get("has_animations", false)) and not bool(anim_state.get("is_playing", false)):
			interactions.play_animation()

	library.mark_viewed(asset_id)
	_reapply_compare_camera()
	diagnostics.log_info("loader", "Loaded '%s' via %s" % [asset_id, str(prepared.get("loading_path", ""))], asset_id)

	var load_info := {
		"ok": true,
		"state": "ready",
		"asset_id": asset_id,
		"scene_path": scene_abs,
		"loading_path": str(prepared.get("loading_path", "")),
		"is_2d": stage.is_2d_mode(),
		"bounds": stage.get_measured_bounds(),
		"metadata": meta,
		"technical": interactions.build_technical_inspection(active_parse_info, stage.get_measured_bounds()),
	}
	asset_loaded.emit(asset_id, load_info)
	_disarm_crash_guard_later()
	return load_info

func reload_asset(asset_id: String = "") -> Dictionary:
	_load_serial += 1
	var req_serial := _load_serial
	await _wait_turn()
	if req_serial != _load_serial:
		_busy = false
		return {"ok": false, "cancelled": true, "error": "Reload cancelled."}
	var target_id := asset_id if not asset_id.is_empty() else active_asset_id
	var res := await _reload_asset_inner(target_id, req_serial)
	if res.get("cancelled", false):
		asset_loading_cancelled.emit(target_id)
	_busy = false
	return res

func _reload_asset_inner(asset_id: String, req_serial: int) -> Dictionary:
	var target_id := asset_id if asset_id != "" else active_asset_id
	if target_id.is_empty():
		return {"ok": false, "error": "No asset specified or loaded to reload."}
	var prev := library.get_entry(target_id)
	if prev.is_empty():
		return {"ok": false, "error": "Asset not found: %s" % target_id}
	var orig_scene := str(prev.get("original_scene_path", ""))
	var src_path := orig_scene if orig_scene != "" else str(prev.get("source_path", ""))
	_phase_asset_id = target_id
	asset_loading_started.emit(target_id)
	_report_phase("Bundling")
	var built: Variant = await ThreadJob.run(get_tree(), importer.build_import.bind(src_path), "reload")
	if req_serial != _load_serial:
		return {"ok": false, "cancelled": true, "error": "Reload cancelled."}
	var reimp := importer.commit_import(built if built is Dictionary else {"ok": false, "error": "Reload failed."})
	if not bool(reimp.get("ok", false)):
		asset_load_failed.emit(target_id, str(reimp.get("error", "Reload failed.")))
		return reimp
	var keep_scene := active_scene_path if target_id == active_asset_id else ""
	if keep_scene != "" and not FileAccess.file_exists(keep_scene):
		keep_scene = ""
	return await _load_asset_inner(target_id, keep_scene, false, false, req_serial)

func unload_asset() -> void:
	_load_serial += 1
	if _turntable_busy:
		cancel_turntable()
	interactions.unbind_scene()
	properties.clear()
	shaders.clear()
	stage.clear_asset()
	if csharp_bridge != null and is_instance_valid(csharp_bridge) and csharp_bridge.has_method("ForceGcCleanup"):
		csharp_bridge.call("ForceGcCleanup")
	active_asset_id = ""
	active_scene_path = ""
	active_parse_info = {}
	_active_prepared = {}
	asset_unloaded.emit()

func reset_simulation() -> Dictionary:
	if active_asset_id.is_empty():
		return {"ok": false, "error": "No asset loaded."}
	return await load_asset(active_asset_id, active_scene_path, true)

func save_current_preview_preset() -> bool:
	if active_asset_id.is_empty():
		return false
	return library.save_preview_preset(active_asset_id, {
		"camera": stage.get_camera_state(),
		"environment": stage.get_environment_state(),
	})

func launch_detached_preview(asset_id: String = "") -> Dictionary:
	var aid := asset_id if asset_id != "" else active_asset_id
	var entry := library.get_entry(aid)
	if entry.is_empty():
		return {"ok": false, "error": "Asset not found: %s" % aid}
	return process_mgr.launch_detached_preview(aid, original_source_of(entry), settings.data_dir)

func stop_detached_preview() -> void:
	process_mgr.stop_detached_preview()

func set_camera(params: Dictionary) -> Dictionary:
	return stage.set_camera_params(params)

func set_camera_noclip(enabled: bool) -> Dictionary:
	return stage.set_camera_noclip(enabled)

const CAMERA_PRESETS: Array[String] = ["standard", "isometric"]

func apply_camera_preset(preset: String) -> Dictionary:
	match preset:
		"isometric":
			if stage.is_2d_mode():
				return {"ok": false, "error": "Isometric needs a 3D asset."}
			stage.apply_isometric_view()
			_suspend_room_bend()
		"standard":
			stage.apply_standard_view()
			_restore_room_bend()
		_:
			return {"ok": false, "error": "Unknown camera preset '%s' (known: %s)." % [preset, ", ".join(CAMERA_PRESETS)]}
	return {"ok": true, "camera": stage.get_camera_state()}

func _room_has_bend() -> bool:
	var room := stage.get_showroom_instance()
	return room != null and is_instance_valid(room) and "bend_enabled" in room

func _suspend_room_bend() -> void:
	if not _room_has_bend():
		return
	var on := bool(stage.get_showroom_instance().get("bend_enabled"))
	if _bend_restore == null:
		_bend_restore = on
	if on:
		set_showroom_property("bend_enabled", false)

func _restore_room_bend() -> void:
	if _bend_restore == null:
		return
	var want := bool(_bend_restore)
	_bend_restore = null
	if _room_has_bend() and bool(stage.get_showroom_instance().get("bend_enabled")) != want:
		set_showroom_property("bend_enabled", want)

func _on_stage_camera_changed(st: Dictionary) -> void:
	if _bend_restore != null and str(st.get("preset", "")) != "isometric":
		_restore_room_bend()
	camera_changed.emit(st)

func frame_camera(node_path: String = ".") -> Dictionary:
	stage.frame_asset(node_path)
	return stage.get_camera_state()

func return_to_reference_view() -> Dictionary:
	return stage.return_to_reference_view()

func gizmo_projection() -> PackedVector2Array:
	return stage.gizmo_projection()

func get_asset_transform() -> Dictionary:
	return stage.get_asset_transform()

func set_asset_transform(params: Dictionary) -> Dictionary:
	return stage.set_asset_transform(params)

func reset_asset_transform() -> Dictionary:
	return stage.reset_asset_transform()

func drop_asset_to_floor() -> Dictionary:
	return stage.drop_asset_to_floor()

func center_asset_xz() -> Dictionary:
	return stage.center_asset_xz()

func set_environment(params: Dictionary) -> Dictionary:
	return stage.set_environment_params(params)

func get_showroom_state() -> Dictionary:
	return stage.get_showroom_state()

func list_showrooms() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"id": "none", "name": "Studio Grid", "path": "", "builtin": true, "description": "Neutral dark studio stage with subtle grid floor."},
		{"id": "warehouse", "name": "Warehouse Hall", "path": str(StudioContracts.BUILTIN_SHOWROOMS["warehouse"]), "builtin": true, "description": "Industrial concrete hall with warm tripod work lamp, overhead bays, fog, and dust."},
		{"id": "holo", "name": "Holo Space", "path": str(StudioContracts.BUILTIN_SHOWROOMS["holo"]), "builtin": true, "description": "Animated holographic foil glint field, twisting ribbons, and comets backdrop."},
		{"id": "trophy", "name": "Trophy", "path": str(StudioContracts.BUILTIN_SHOWROOMS["trophy"]), "builtin": true, "description": "Matte black gallery floor with a dark round display plinth under a warm overhead spotlight."},
	]
	var seen_paths: Dictionary = {}
	var seen_ids: Dictionary = {"none": true, "warehouse": true, "holo": true, "trophy": true}
	for d_path: String in _discover_showroom_dirs():
		var d := DirAccess.open(d_path)
		if d == null:
			continue
		d.list_dir_begin()
		while true:
			var fname := d.get_next()
			if fname == "":
				break
			if fname.to_lower().ends_with(".tscn"):
				var full := StudioContracts.normalize_path(d_path.path_join(fname))
				if seen_paths.has(full.to_lower()):
					continue
				var s_name := StudioContracts.humanize_name(fname.get_basename())
				var s_desc := "Custom showroom scene (.tscn)"
				var s_id := StudioContracts.sanitize_id(fname.get_basename())
				var parsed_sr := _read_showroom_meta_static(full)
				if str(parsed_sr.get("name", "")) != "":
					s_name = str(parsed_sr["name"])
				if str(parsed_sr.get("description", "")) != "":
					s_desc = str(parsed_sr["description"])
				if str(parsed_sr.get("id", "")) != "":
					s_id = str(parsed_sr["id"])
				if seen_ids.has(s_id.to_lower()):
					continue
				seen_paths[full.to_lower()] = true
				seen_ids[s_id.to_lower()] = true
				out.append({
					"id": s_id,
					"name": s_name,
					"path": full,
					"builtin": false,
					"description": s_desc,
				})
		d.list_dir_end()
	var saved_custom: Array = settings.get_value("saved_custom_showrooms", [])
	for raw_p: Variant in saved_custom:
		var cp := StudioContracts.normalize_path(str(raw_p))
		if cp == "" or not FileAccess.file_exists(cp) or seen_paths.has(cp.to_lower()):
			continue
		var c_name := StudioContracts.humanize_name(cp.get_file().get_basename())
		var c_desc := "User custom showroom (.tscn)"
		var c_id := StudioContracts.sanitize_id(cp.get_file().get_basename())
		var parsed_c := _read_showroom_meta_static(cp)
		if str(parsed_c.get("name", "")) != "":
			c_name = str(parsed_c["name"])
		if str(parsed_c.get("description", "")) != "":
			c_desc = str(parsed_c["description"])
		if str(parsed_c.get("id", "")) != "":
			c_id = str(parsed_c["id"])
		if seen_ids.has(c_id.to_lower()):
			continue
		seen_paths[cp.to_lower()] = true
		seen_ids[c_id.to_lower()] = true
		out.append({
			"id": c_id,
			"name": c_name,
			"path": cp,
			"builtin": false,
			"description": c_desc,
		})
	return out

func set_showroom(id_or_path: String) -> Dictionary:
	_arm_crash_guard("set_showroom", id_or_path)
	var res := stage.set_showroom(id_or_path)
	_disarm_crash_guard_later()
	if bool(res.get("ok", false)):
		_bend_restore = null
		if stage.is_isometric_view():
			_suspend_room_bend()
		_reapply_compare_camera()
		var st: Dictionary = res["showroom"]
		var sid := str(st.get("id", "none"))
		var spath := str(st.get("path", ""))
		if StudioContracts.SHOWROOM_PRESETS.has(sid):
			settings.set_value("showroom_id", sid)
		else:
			settings.set_value("showroom_id", "custom")
			settings.set_value("showroom_custom_path", spath)
			if spath != "" and not _is_in_discovered_showroom_dir(spath):
				var saved: Array = (settings.get_value("saved_custom_showrooms", []) as Array).duplicate()
				if not saved.has(spath):
					saved.append(spath)
					settings.set_value("saved_custom_showrooms", saved)
		if stage.get_active_instance() != null:
			shaders.bind_scene(stage.get_active_instance())
		diagnostics.log_info("showroom", "Active showroom set to '%s'" % str(st.get("name", sid)), sid)
		var bstats: Dictionary = st.get("bend_stats", {}) if st.get("bend_stats") is Dictionary else {}
		if not bstats.is_empty():
			diagnostics.log_info("showroom", "WorldBend adapted: std=%d custom=%d skipped_alpha=%d skipped_custom=%d" % [
				int(bstats.get("converted_standard", 0)),
				int(bstats.get("wrapped_custom", 0)),
				int(bstats.get("skipped_transparent", 0)),
				int(bstats.get("skipped_custom", 0)),
			], sid)
	else:
		diagnostics.log_error("showroom", str(res.get("error", "Failed to load showroom")), id_or_path)
	return res

func list_showroom_properties() -> Array[Dictionary]:
	if stage.get_showroom_instance() == null:
		return []
	return showroom_properties.list_properties(".")

func set_showroom_property(name: String, value: Variant) -> Dictionary:
	if stage.get_showroom_instance() == null:
		return {"ok": false, "error": "No showroom active."}
	var res := showroom_properties.set_property(name, value, ".")
	if bool(res.get("ok", false)):
		stage._sync_showroom_to_asset()
		stage._apply_camera_transform(true)
	return res

func reset_showroom_properties() -> Dictionary:
	if stage.get_showroom_instance() == null:
		return {"ok": false, "error": "No showroom active."}
	var res := showroom_properties.reset_all(".")
	stage._sync_showroom_to_asset()
	stage._apply_camera_transform(true)
	return res

func _is_in_discovered_showroom_dir(path: String) -> bool:
	var norm_dir := StudioContracts.normalize_path(path).get_base_dir().to_lower()
	for d: String in _discover_showroom_dirs():
		if StudioContracts.normalize_path(d).to_lower() == norm_dir:
			return true
	return false

func _discover_showroom_dirs() -> Array[String]:
	var dirs: Array[String] = []
	var seen: Dictionary = {}
	var candidates: Array[String] = []
	var exe_dir := StudioContracts.normalize_path(OS.get_executable_path()).get_base_dir()
	var cur := exe_dir
	for _i: int in 5:
		candidates.append(cur.path_join("showrooms"))
		var par := cur.get_base_dir()
		if par == cur:
			break
		cur = par
	if not OS.has_feature("standalone"):
		var res_root := StudioContracts.normalize_path(ProjectSettings.globalize_path("res://")).trim_suffix("/")
		if res_root.is_absolute_path():
			candidates.append(res_root.get_base_dir().path_join("showrooms"))
	candidates.append(settings.data_dir.path_join("showrooms"))
	for c: String in candidates:
		var norm := StudioContracts.normalize_path(c)
		if not norm.is_absolute_path():
			continue
		var key := norm.to_lower()
		if DirAccess.dir_exists_absolute(norm) and not seen.has(key):
			seen[key] = true
			dirs.append(norm)
	return dirs

static func _read_showroom_meta_static(tscn_path: String) -> Dictionary:
	var f := FileAccess.open(tscn_path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var idx := txt.find("metadata/moodgd_room")
	if idx < 0:
		return {}
	var b0 := txt.find("{", idx)
	var b1 := txt.find("}", b0)
	if b0 < 0 or b1 <= b0:
		return {}
	var parsed: Variant = JSON.parse_string(txt.substr(b0, b1 - b0 + 1))
	return parsed if parsed is Dictionary else {}

func set_simulation_paused(paused: bool) -> Dictionary:
	return stage.set_simulation_paused(paused)

func set_simulation_speed(speed: float) -> Dictionary:
	return stage.set_simulation_speed(speed)

func list_properties(node_path: String = ".") -> Array[Dictionary]:
	return properties.list_properties(node_path)

func get_property(name: String, node_path: String = ".") -> Dictionary:
	return properties.get_property(name, node_path)

func set_property(name: String, value: Variant, node_path: String = ".") -> Dictionary:
	return properties.set_property(name, value, node_path)

func reset_property(name: String, node_path: String = ".") -> Dictionary:
	return properties.reset_property(name, node_path)

func reset_all_properties(node_path: String = ".") -> Dictionary:
	return properties.reset_all(node_path)

func list_materials() -> Array[Dictionary]:
	return shaders.list_materials()

func list_shader_uniforms() -> Array[Dictionary]:
	return shaders.list_shader_uniforms()

func get_shader_uniform(name: String, material_id: String = "") -> Dictionary:
	return shaders.get_uniform(name, material_id)

func set_shader_uniform(name: String, value: Variant, material_id: String = "") -> Dictionary:
	return shaders.set_uniform(name, value, material_id)

func reset_shader_uniform(name: String, material_id: String) -> Dictionary:
	return shaders.reset_uniform(name, material_id)

func set_standard_material_property(material_id: String, prop_name: String, value: Variant) -> Dictionary:
	return shaders.set_standard_material_property(material_id, prop_name, value)

func list_animations() -> Array[Dictionary]:
	return interactions.list_animations()

func get_primary_animation_state() -> Dictionary:
	return interactions.get_primary_animation_state()

func play_animation(anim_name: String = "", player_path: String = "", speed: float = 1.0) -> Dictionary:
	return interactions.play_animation(anim_name, player_path, speed)

func pause_animation(player_path: String = "") -> Dictionary:
	return interactions.pause_animation(player_path)

func seek_animation(seconds: float, anim_name: String = "", player_path: String = "") -> Dictionary:
	return interactions.seek_animation(seconds, anim_name, player_path)

func list_actions() -> Array[Dictionary]:
	return interactions.list_actions()

func invoke_action(method_or_label: String, args: Array = [], use_args: bool = false) -> Dictionary:
	return interactions.invoke_action(method_or_label, args, use_args)

func get_technical_inspection() -> Dictionary:
	return interactions.build_technical_inspection(active_parse_info, stage.get_measured_bounds())

func get_diagnostics() -> Dictionary:
	return diagnostics.get_snapshot()

func validate_asset(asset_id: String = "", options: Dictionary = {}) -> Dictionary:
	var aid := asset_id if asset_id != "" else active_asset_id
	var built := ensure_built(aid)
	if not bool(built.get("ok", false)):
		return built
	var rep := await validator.validate_asset(get_tree(), aid, options)
	validation_completed.emit(rep)
	return rep

const COMPARE_CAMERA_KEYS: Array[String] = ["yaw_deg", "pitch_deg", "distance", "target", "fov", "orthographic", "zoom_2d", "offset_2d"]

func compare_pin() -> Image:
	await RenderingServer.frame_post_draw
	var img := stage.viewport.get_texture().get_image()
	var cam := stage.get_camera_state()
	_compare_camera = {}
	for key: String in COMPARE_CAMERA_KEYS:
		_compare_camera[key] = cam.get(key)
	return img

func compare_clear() -> void:
	_compare_camera = {}

func is_comparing() -> bool:
	return not _compare_camera.is_empty()

func _reapply_compare_camera() -> void:
	if not _compare_camera.is_empty():
		stage.set_camera_params(_compare_camera)

func get_turntable_spin() -> Dictionary:
	return stage.get_turntable_spin_state()

func set_turntable_spin(params: Dictionary) -> Dictionary:
	return stage.set_turntable_spin(params)

func turntable_formats() -> Dictionary:
	var out := {}
	for f: String in TurntableService.FORMATS:
		out[f] = TurntableService.format_available(f)
	return out

func is_turntable_running() -> bool:
	return _turntable_busy

func cancel_turntable() -> void:
	_turntable_cancel = true

func capture_turntable(out_path: String, opts: Dictionary = {}) -> Dictionary:
	if _turntable_busy:
		return {"ok": false, "error": "A turntable is already recording."}
	if active_asset_id.is_empty() or stage.get_active_instance() == null:
		return {"ok": false, "error": "Load an asset first."}
	var fmt := str(opts.get("format", "gif"))
	var do_spin := true if fmt == "sheet" else bool(opts.get("spin", true))
	var keep_motion := bool(opts.get("keep_motion", not do_spin))
	if stage.is_2d_mode() and do_spin:
		return {"ok": false, "error": "Spinning turntable needs a 3D asset."}
	_turntable_busy = true
	_turntable_cancel = false
	stage.set_turntable_capture_active(true)
	var was_paused := bool(stage.get_simulation_state().get("paused", false))
	var scene_ui := bool(stage.get_environment_state().get("show_scene_ui", true))
	if not keep_motion:
		stage.set_simulation_paused(true)
	elif was_paused:
		stage.set_simulation_paused(false)
	if scene_ui:
		stage.set_environment_params({"show_scene_ui": false})
	var res: Dictionary = await turntable.record(get_tree(), stage, out_path, opts, func(done: int, total: int) -> void: turntable_progress.emit(done, total), func() -> bool: return _turntable_cancel)
	if scene_ui:
		stage.set_environment_params({"show_scene_ui": true})
	stage.set_simulation_paused(was_paused)
	stage.set_turntable_capture_active(false)
	_turntable_busy = false
	if bool(res.get("ok", false)):
		diagnostics.log_info("capture", "Turntable saved: %s" % out_path, active_asset_id)
	turntable_finished.emit(res)
	return res

func capture_screenshot(abs_path: String, transparent: bool = false, crop_norm: Rect2 = Rect2()) -> Dictionary:
	var res := await stage.capture_screenshot(abs_path, transparent, crop_norm)
	if bool(res.get("ok", false)):
		diagnostics.log_info("viewport", "Saved screenshot: %s" % abs_path, active_asset_id)
	return res

func build_snapshot_path(target_dir: String = "") -> String:
	var base_dir := StudioContracts.normalize_path(target_dir).trim_suffix("/") if not target_dir.strip_edges().is_empty() else StudioContracts.snapshots_directory()
	var stem := StudioContracts.sanitize_id(active_asset_id) if not active_asset_id.is_empty() else "snapshot"
	var dt := Time.get_datetime_dict_from_system()
	var stamp := "%04d%02d%02d_%02d%02d%02d" % [
		int(dt.get("year", 2026)),
		int(dt.get("month", 1)),
		int(dt.get("day", 1)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
		int(dt.get("second", 0)),
	]
	var candidate := base_dir.path_join("%s_%s.png" % [stem, stamp])
	if not FileAccess.file_exists(candidate):
		return candidate
	for seq: int in range(2, 1000):
		var alt := base_dir.path_join("%s_%s_%02d.png" % [stem, stamp, seq])
		if not FileAccess.file_exists(alt):
			return alt
	return base_dir.path_join("%s_%s_%d.png" % [stem, stamp, Time.get_ticks_msec()])

func capture_snapshot(transparent: bool = false, crop_norm: Rect2 = Rect2(), target_dir: String = "") -> Dictionary:
	var dest := build_snapshot_path(target_dir)
	return await capture_screenshot(dest, transparent, crop_norm)

func export_asset(asset_id: String, dest_path: String) -> Dictionary:
	var built := ensure_built(asset_id)
	if not bool(built.get("ok", false)):
		return built
	var res := library.export_asset(asset_id, dest_path)
	if bool(res.get("ok", false)):
		diagnostics.log_info("library", "Exported '%s' to %s" % [asset_id, str(res.get("output_path", dest_path))], asset_id)
	else:
		diagnostics.log_error("library", str(res.get("error", "Export failed")), asset_id)
	return res

func reveal_in_file_manager(asset_id: String) -> bool:
	var entry := library.get_entry(asset_id)
	if entry.is_empty():
		return false
	var src := original_source_of(entry)
	var target := src if DirAccess.dir_exists_absolute(src) else src.get_base_dir()
	if target.is_empty():
		return false
	return OS.shell_open(target) == OK
