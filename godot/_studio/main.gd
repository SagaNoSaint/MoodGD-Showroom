extends Node

var _diag: DiagHarness
var _backend: StudioBackend
var _shell: StudioShell

var _perf_active: bool = false
var _perf_warmup: int = 120
var _perf_collected: int = 0
var _perf_frame_ms: Array[float] = []
var _perf_gpu_ms: Array[float] = []
var _session_scratch_dir: String = ""
var _background_throttle: bool = false
var _app_focused: bool = true
var _throttle_check: float = 0.0

const UNFOCUSED_FPS := 30
const MINIMIZED_FPS := 2

func _exit_tree() -> void:
	if _session_scratch_dir != "":
		PreviewProcessManager._remove_dir_recursive(_session_scratch_dir)

func _ready() -> void:
	_diag = DiagHarness.parse()
	if _diag.extra.has("worker-validate"):
		_run_worker_validate(str(_diag.extra["worker-validate"]))
		return
	_boot_studio()

func _boot_studio() -> void:
	var is_diag := _diag.is_diagnostic_run() or _diag.extra.has("batch-api") or _diag.extra.has("panel-open")
	PreviewProcessManager.sweep_dead_scratch_dirs(OS.get_user_data_dir())
	var data_dir := str(_diag.extra.get("data-dir", ""))
	if data_dir.is_empty() and is_diag:
		data_dir = OS.get_user_data_dir().path_join("_diag_session_%d" % OS.get_process_id())
		_session_scratch_dir = data_dir

	var enable_api := not _diag.extra.has("no-api") and not _diag.extra.has("selftest-file") and _diag.capture_path == "" and _diag.perf_frames == 0
	var api_port := int(str(_diag.extra.get("api-port", "49152")))
	var api_token := str(_diag.extra.get("api-token", ""))
	var trust_all := _diag.extra.has("trust-all-session")

	_backend = StudioBackend.new()
	_backend.name = "StudioBackend"
	add_child(_backend)
	_backend.initialize({
		"diagnostic_mode": is_diag,
		"data_dir": data_dir,
		"enable_api": enable_api,
		"api_port": api_port,
		"api_token": api_token,
		"trust_all_session": trust_all,
	})

	if _diag.extra.has("batch-api"):
		_run_batch_api(str(_diag.extra["batch-api"]), str(_diag.extra.get("batch-out", "")))
		return

	if _diag.selftest_file != "":
		_run_selftest()
		return

	if _diag.extra.has("preview-worker"):
		_boot_preview_worker_ui()
		return

	_shell = StudioShell.new()
	_shell.name = "StudioShell"
	add_child(_shell)
	_shell.bind_backend(_backend)
	_background_throttle = not is_diag
	if _diag.no_ui:
		_shell.set_ui_chrome_visible(false)

	if _diag.extra.has("preload-dir"):
		var pdir := StudioContracts.normalize_path(str(_diag.extra["preload-dir"]))
		var d := DirAccess.open(pdir)
		if d != null:
			d.list_dir_begin()
			while true:
				var entry := d.get_next()
				if entry == "":
					break
				if entry.begins_with("."):
					continue
				var full := pdir.path_join(entry)
				if d.current_is_dir() or entry.ends_with(".tscn") or ModelBundler.is_model_path(entry):
					_backend.import_asset(full)
			d.list_dir_end()

	if _diag.extra.has("load-demo-asset"):
		var filename := str(_diag.extra["load-demo-asset"]).get_file()
		var directory := StudioContracts.demo_directory()
		var path := directory.path_join(filename)
		if directory.is_empty() or not FileAccess.file_exists(path):
			push_error("Missing demo asset: %s" % filename)
			get_tree().quit(1)
			return
		_diag.extra["load"] = path

	if _diag.extra.has("load"):
		var lp := str(_diag.extra["load"])
		var imp := _backend.import_asset(lp)
		if bool(imp.get("ok", false)):
			var aid := str(imp["asset_id"])
			var loaded := await _backend.load_asset(aid, "", is_diag)
			if _diag.extra.has("load-demo-asset") and not bool(loaded.get("ok", false)):
				push_error(str(loaded.get("error", "Demo failed to load")))
				get_tree().quit(1)
				return
		elif _diag.extra.has("load-demo-asset"):
			push_error(str(imp.get("error", "Demo import failed")))
			get_tree().quit(1)
			return

	if _diag.extra.has("env"):
		_backend.set_environment({"preset": str(_diag.extra["env"])})
	if _diag.extra.has("showroom"):
		_backend.set_showroom(str(_diag.extra["showroom"]))
	if _diag.extra.has("backdrop"):
		var sinst := _backend.stage.get_showroom_instance()
		if sinst != null and sinst.has_method("set_backdrop"):
			sinst.call("set_backdrop", str(_diag.extra["backdrop"]))
	if _diag.extra.has("no-dof"):
		_backend.set_showroom_property("dof_enabled", false)
	if _diag.extra.has("inspector-tab"):
		var tab_name := str(_diag.extra["inspector-tab"])
		if tab_name == "showroom" or tab_name == "room":
			_shell._inspector_panel.open_showroom_tab()
	if _diag.extra.has("pixel"):
		_backend.set_environment({"pixel_size": int(str(_diag.extra["pixel"]))})
	if _diag.extra.has("view"):
		_backend.set_camera({"view": str(_diag.extra["view"])})
	if _diag.extra.has("camera-preset"):
		_backend.apply_camera_preset(str(_diag.extra["camera-preset"]))
	if _diag.extra.has("open"):
		var open_list := str(_diag.extra["open"]).split(",")
		if open_list.has("library"):
			_shell._asset_picker.chip.button_pressed = true
		if open_list.has("light"):
			_shell._viewport_panel.get_light_button().button_pressed = true
		if open_list.has("turntable"):
			_shell._viewport_panel.get_turntable_button().button_pressed = true
		if open_list.has("lens"):
			_shell._viewport_panel.get_lens_button().button_pressed = true
	if _diag.extra.has("clean-view"):
		_shell.set_clean_view(true)
	if _diag.extra.has("snapshot-mode"):
		_shell.set_snapshot_mode(true)
		var r_arg := str(_diag.extra.get("snapshot-ratio", ""))
		if not r_arg.is_empty():
			_shell._snapshot_overlay.select_ratio_id(r_arg)
	if _diag.extra.has("frame-node"):
		_backend.frame_camera(str(_diag.extra["frame-node"]))
	if _diag.extra.has("camera-ref"):
		_backend.return_to_reference_view()
	if _diag.extra.has("cam-dist"):
		_backend.set_camera({"distance": float(str(_diag.extra["cam-dist"]))})
	if _diag.extra.has("cam-pitch"):
		_backend.set_camera({"pitch_deg": float(str(_diag.extra["cam-pitch"]))})
	if _diag.extra.has("cam-yaw"):
		_backend.set_camera({"yaw_deg": float(str(_diag.extra["cam-yaw"]))})
	if _diag.extra.has("cam-target"):
		var tp := str(_diag.extra["cam-target"]).split(",")
		if tp.size() == 3:
			_backend.set_camera({"target": Vector3(float(tp[0]), float(tp[1]), float(tp[2]))})
	if _diag.extra.has("panels"):
		var plist := str(_diag.extra["panels"])
		_shell.set_open_panels(PackedStringArray([]) if plist == "none" else plist.split(","))
	if _diag.extra.has("inspector-tab"):
		_shell._inspector_panel.open_tab(str(_diag.extra["inspector-tab"]))
	if _diag.extra.has("panel-open"):
		_shell.set_ui_chrome_visible(true)
	if not is_nan(_diag.still):
		_backend.set_simulation_paused(true)
		_backend.stage.set_still_time(_diag.still)

	if _diag.ready_file != "":
		DiagHarness.write_json(_diag.ready_file, {
			"ok": true,
			"pid": OS.get_process_id(),
			"status": _backend.get_status(),
		})

	if _diag.capture_path != "":
		_run_capture_mode()
		return

	if _diag.perf_frames > 0:
		DiagHarness.begin_perf(get_viewport())
		_perf_active = true
		_perf_warmup = 120
		_perf_collected = 0
		_perf_frame_ms.clear()
		_perf_gpu_ms.clear()

func _boot_preview_worker_ui() -> void:
	var root_ctrl := Control.new()
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.theme = StudioTheme.build_theme()
	add_child(root_ctrl)

	var vp_panel := ViewportPanel.new()
	vp_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.add_child(vp_panel)
	vp_panel.bind_backend(_backend)

	if _diag.extra.has("load"):
		var lp := str(_diag.extra["load"])
		var imp := _backend.import_asset(lp)
		if bool(imp.get("ok", false)):
			var aid := str(imp["asset_id"])
			await _backend.load_asset(aid, "", true)

static func background_fps(focused: bool, minimized: bool) -> int:
	if minimized:
		return MINIMIZED_FPS
	return 0 if focused else UNFOCUSED_FPS

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_app_focused = false
		_apply_background_throttle()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_app_focused = true
		_apply_background_throttle()

func _apply_background_throttle() -> void:
	if not _background_throttle:
		return
	Engine.max_fps = background_fps(_app_focused, DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED)

func _process(delta: float) -> void:
	if _background_throttle:
		_throttle_check += delta
		if _throttle_check >= 0.5:
			_throttle_check = 0.0
			_apply_background_throttle()
	if not _perf_active:
		return
	if _perf_warmup > 0:
		_perf_warmup -= 1
		return
	_perf_frame_ms.append(delta * 1000.0)
	_perf_gpu_ms.append(DiagHarness.read_gpu_ms(get_viewport()))
	_perf_collected += 1
	if _perf_collected >= _diag.perf_frames:
		_perf_active = false
		_finish_perf()

func _finish_perf() -> void:
	_perf_frame_ms.sort()
	_perf_gpu_ms.sort()
	var frame_p50 := DiagHarness.percentile(_perf_frame_ms, 0.50)
	var frame_p95 := DiagHarness.percentile(_perf_frame_ms, 0.95)
	var frame_max := _perf_frame_ms[_perf_frame_ms.size() - 1] if not _perf_frame_ms.is_empty() else 0.0
	var gpu_p50 := DiagHarness.percentile(_perf_gpu_ms, 0.50)
	var gpu_p95 := DiagHarness.percentile(_perf_gpu_ms, 0.95)
	var fps := 1000.0 / maxf(frame_p50, 0.001)
	var report := {
		"ok": true,
		"frames": _perf_collected,
		"fps": snappedf(fps, 0.1),
		"frame_ms": {"p50": snappedf(frame_p50, 0.02), "p95": snappedf(frame_p95, 0.02), "max": snappedf(frame_max, 0.02)},
		"gpu_ms": {"p50": snappedf(gpu_p50, 0.02), "p95": snappedf(gpu_p95, 0.02)},
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")),
		"viewport_size": [get_viewport().size.x, get_viewport().size.y],
	}
	if _diag.perf_file != "":
		DiagHarness.write_json(_diag.perf_file, report)
	print("STUDIO_PERF " + JSON.stringify(report))
	_backend.shutdown()
	get_tree().quit(0)

func _run_capture_mode() -> void:
	for _i: int in maxi(_diag.capture_frames, 4):
		await get_tree().process_frame
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
	var err := DiagHarness.capture_viewport(get_viewport(), _diag.capture_path)
	var state_path := _diag.capture_path.get_basename() + ".json"
	DiagHarness.write_json(state_path, {
		"ok": err == OK,
		"capture": _diag.capture_path,
		"status": _backend.get_status(),
	})
	_backend.shutdown()
	get_tree().quit(0 if err == OK else 1)

func _run_batch_api(batch_path: String, out_path: String) -> void:
	await get_tree().process_frame
	var results: Array[Dictionary] = []
	var all_ok := true
	if FileAccess.file_exists(batch_path):
		var f := FileAccess.open(batch_path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Array:
			for req_var: Variant in (parsed as Array):
				if req_var is Dictionary:
					var req: Dictionary = req_var
					var cmd := str(req.get("command", ""))
					var payload: Dictionary = req.get("payload", {}) if req.get("payload") is Dictionary else {}
					var resp := await _backend.automation.dispatch_command(cmd, payload)
					results.append(resp)
					if not bool(resp.get("ok", false)):
						all_ok = false
	var summary := {"ok": all_ok, "count": results.size(), "results": results}
	if out_path != "":
		DiagHarness.write_json(out_path, summary)
	print("STUDIO_BATCH " + JSON.stringify({"ok": all_ok, "count": results.size()}))
	_backend.shutdown()
	get_tree().quit(0 if all_ok else 1)

func _run_selftest() -> void:
	_shell = StudioShell.new()
	_shell.name = "StudioShell"
	add_child(_shell)
	_shell.bind_backend(_backend)
	var st_script: GDScript = load("res://tests/self_test.gd")
	var runner: Node = st_script.new()
	add_child(runner)
	var report: Dictionary = await runner.run_all(_backend, _shell, _diag)
	DiagHarness.write_json(_diag.selftest_file, report)
	print("STUDIO_SELFTEST %s (%d/%d passed)" % [
		"PASS" if bool(report.get("ok", false)) else "FAIL",
		int(report.get("passed", 0)),
		int(report.get("total", 0)),
	])
	_backend.shutdown()
	get_tree().quit(0 if bool(report.get("ok", false)) else 1)

class _WorkerProbeLogger extends Logger:
	var errors: Array[String] = []
	var _mutex: Mutex = Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		var msg := rationale if not rationale.is_empty() else code
		var low := ("%s %s %s" % [file, code, rationale]).to_lower()
		var is_script_err := error_type == Logger.ERROR_TYPE_SCRIPT
		if not is_script_err and error_type == Logger.ERROR_TYPE_ERROR:
			if low.contains("parse error") or low.contains("compile error") or low.contains("failed to load script") or low.contains("script error") or low.contains("cannot preload") or low.contains("could not resolve") or file.ends_with(".gd") or file.ends_with(".cs") or file.begins_with("res://_pkg/"):
				is_script_err = true
		if not is_script_err:
			return
		_mutex.lock()
		if errors.size() < 32:
			var loc := "%s:%d" % [file, line] if not file.is_empty() else function
			errors.append("%s: %s" % [loc, msg])
		_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

func _run_worker_validate(job_file: String) -> void:
	await get_tree().process_frame
	var out := {"ok": false, "error": "Worker job file unreadable", "root_class": "", "node_count": 0, "action_checks": [], "script_errors": []}
	var out_file := ""
	if FileAccess.file_exists(job_file):
		var f := FileAccess.open(job_file, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Dictionary:
			var job: Dictionary = parsed
			out_file = str(job.get("out_file", ""))
			var pack_zip := str(job.get("pack_zip", ""))
			var csharp_dll := str(job.get("csharp_dll", ""))
			var scene_path := str(job.get("scene_path", ""))
			if pack_zip != "" and FileAccess.file_exists(pack_zip):
				if not ProjectSettings.load_resource_pack(pack_zip, true):
					out["error"] = "Worker failed to mount resource pack: %s" % pack_zip
					DiagHarness.write_json(out_file, out)
					get_tree().quit(0)
					return
			var bridge_node: Node = null
			if csharp_dll != "":
				var bscript: Script = load("res://_studio/dotnet/CSharpAssetBridge.cs")
				if bscript != null:
					bridge_node = Node.new()
					bridge_node.set_script(bscript)
					add_child(bridge_node)
					var bres: Dictionary = bridge_node.call("LoadDynamicAssembly", csharp_dll)
					if not bool(bres.get("ok", false)):
						out["error"] = "Worker failed to load C# assembly: %s" % str(bres.get("error", ""))
						DiagHarness.write_json(out_file, out)
						get_tree().quit(0)
						return
			var probe_logger := _WorkerProbeLogger.new()
			OS.add_logger(probe_logger)
			var res := ResourceLoader.load(scene_path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
			if res is PackedScene and (res as PackedScene).can_instantiate():
				var inst := (res as PackedScene).instantiate()
				if inst != null:
					add_child(inst)
					await get_tree().process_frame
					await get_tree().process_frame
					out["root_class"] = inst.get_class()
					out["node_count"] = _count_nodes(inst)
					var diag_tmp := DiagnosticsService.new()
					var inter := InteractionService.new(diag_tmp)
					var meta := MetadataResolver.resolve_from_parse(TscnParser.parse_file(scene_path), scene_path)
					if inst.has_meta("moodgd") and inst.get_meta("moodgd") is Dictionary:
						meta.merge(inst.get_meta("moodgd") as Dictionary, true)
					inter.bind_scene(inst, meta)
					var act_checks: Array[Dictionary] = []
					for a: Dictionary in inter.list_actions():
						act_checks.append({
							"method": str(a.get("method", "")),
							"valid": bool(a.get("valid", false)),
							"note": str(a.get("validation_note", "")),
						})
					out["action_checks"] = act_checks
					inter.unbind_scene()
					remove_child(inst)
					inst.free()
					if bridge_node != null and is_instance_valid(bridge_node) and bridge_node.has_method("ForceGcCleanup"):
						bridge_node.call("ForceGcCleanup")
					if probe_logger.errors.is_empty():
						out["ok"] = true
						out["error"] = ""
					else:
						out["ok"] = false
						out["script_errors"] = probe_logger.errors.duplicate()
						out["error"] = "Script error during preflight: %s" % probe_logger.errors[0]
				else:
					out["error"] = "PackedScene.instantiate() returned null"
					out["script_errors"] = probe_logger.errors.duplicate()
			else:
				out["error"] = "ResourceLoader.load failed or returned non-PackedScene for: %s" % scene_path
				out["script_errors"] = probe_logger.errors.duplicate()
			OS.remove_logger(probe_logger)
	if out_file != "":
		DiagHarness.write_json(out_file, out)
	get_tree().quit(0)

static func _count_nodes(n: Node) -> int:
	var c := 1
	for ch: Node in n.get_children():
		c += _count_nodes(ch)
	return c
