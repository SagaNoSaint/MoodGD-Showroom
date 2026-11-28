class_name PreviewProcessManager
extends RefCounted

signal worker_crashed(asset_id: String, reason: String)
signal worker_started(asset_id: String, pid: int)
signal worker_stopped(asset_id: String)

var _settings: SettingsStore
var _tracked_pids: Dictionary = {}
var _detached_pid: int = -1
var _detached_asset_id: String = ""

func _init(settings: SettingsStore) -> void:
	_settings = settings

func get_tracked_pids() -> Array[int]:
	var out: Array[int] = []
	for p: Variant in _tracked_pids.keys():
		out.append(int(p))
	return out

func get_detached_status() -> Dictionary:
	var running := _detached_pid > 0 and OS.is_process_running(_detached_pid)
	return {
		"running": running,
		"pid": _detached_pid if running else -1,
		"asset_id": _detached_asset_id if running else "",
	}

func poll_health() -> void:
	var finished: Array[int] = []
	for pid_var: Variant in _tracked_pids.keys():
		var pid := int(pid_var)
		if not OS.is_process_running(pid):
			finished.append(pid)
	for pid: int in finished:
		var info: Dictionary = _tracked_pids.get(pid, {})
		_tracked_pids.erase(pid)
		if pid == _detached_pid:
			var aid := _detached_asset_id
			_detached_pid = -1
			_detached_asset_id = ""
			if not bool(info.get("intentional_stop", false)):
				worker_crashed.emit(aid, "Isolated preview process (PID %d) exited unexpectedly." % pid)

func shutdown_all() -> void:
	for pid_var: Variant in _tracked_pids.keys():
		var pid := int(pid_var)
		if pid > 0 and OS.is_process_running(pid):
			OS.kill(pid)
	_tracked_pids.clear()
	_detached_pid = -1
	_detached_asset_id = ""

func stop_detached_preview() -> void:
	if _detached_pid > 0:
		if _tracked_pids.has(_detached_pid):
			(_tracked_pids[_detached_pid] as Dictionary)["intentional_stop"] = true
		if OS.is_process_running(_detached_pid):
			OS.kill(_detached_pid)
		var aid := _detached_asset_id
		_tracked_pids.erase(_detached_pid)
		_detached_pid = -1
		_detached_asset_id = ""
		worker_stopped.emit(aid)

func launch_detached_preview(asset_id: String, scene_path: String, data_dir: String) -> Dictionary:
	stop_detached_preview()
	var exe := StudioContracts.normalize_path(OS.get_executable_path())
	var args: PackedStringArray = _build_self_launch_prefix()
	args.append("--")
	args.append("--preview-worker")
	args.append("--data-dir=%s" % data_dir)
	args.append("--load=%s" % scene_path)
	args.append("--trust-all-session")
	args.append("--no-api")
	var pid := OS.create_process(exe, args, false)
	if pid <= 0:
		return {"ok": false, "error": "Failed to spawn isolated preview process"}
	_detached_pid = pid
	_detached_asset_id = asset_id
	_tracked_pids[pid] = {"kind": "detached_preview", "asset_id": asset_id, "intentional_stop": false}
	worker_started.emit(asset_id, pid)
	return {"ok": true, "pid": pid, "asset_id": asset_id}

func run_subprocess_with_timeout(tree: SceneTree, exe: String, args: PackedStringArray, timeout_ms: int, log_file: String = "") -> Dictionary:
	if exe.is_empty() or not FileAccess.file_exists(exe):
		return {"ok": false, "timed_out": false, "exit_code": -1, "log": "", "error": "Executable not found: %s" % exe}
	var full_args := args.duplicate()
	if log_file != "":
		DirAccess.make_dir_recursive_absolute(log_file.get_base_dir())
		if FileAccess.file_exists(log_file):
			DirAccess.remove_absolute(log_file)
	var pid := OS.create_process(exe, full_args, false)
	if pid <= 0:
		return {"ok": false, "timed_out": false, "exit_code": -1, "log": "", "error": "Failed to launch process: %s" % exe}
	_tracked_pids[pid] = {"kind": "job", "exe": exe, "intentional_stop": false}
	var started := Time.get_ticks_msec()
	var timed_out := false
	while OS.is_process_running(pid):
		if int(Time.get_ticks_msec() - started) > timeout_ms:
			timed_out = true
			OS.kill(pid)
			break
		if tree != null:
			await tree.process_frame
		else:
			OS.delay_msec(25)
	_tracked_pids.erase(pid)
	var log_text := ""
	if log_file != "" and FileAccess.file_exists(log_file):
		var lf := FileAccess.open(log_file, FileAccess.READ)
		if lf != null:
			log_text = lf.get_as_text()
			lf.close()
	return {
		"ok": not timed_out,
		"timed_out": timed_out,
		"pid": pid,
		"elapsed_ms": int(Time.get_ticks_msec() - started),
		"log": log_text,
		"error": "Process timed out after %d ms" % timeout_ms if timed_out else "",
	}

func run_isolated_worker_probe(tree: SceneTree, scene_path: String, pack_zip: String, timeout_ms: int = 20000, csharp_dll: String = "") -> Dictionary:
	var exe := StudioContracts.normalize_path(OS.get_executable_path())
	var job_id := "probe_%d_%d" % [Time.get_ticks_msec(), randi() % 100000]
	var jobs_dir := _settings.data_dir.path_join("logs")
	DirAccess.make_dir_recursive_absolute(jobs_dir)
	var job_file := jobs_dir.path_join("%s.job.json" % job_id)
	var out_file := jobs_dir.path_join("%s.out.json" % job_id)
	var log_file := jobs_dir.path_join("%s.log" % job_id)
	DiagHarness.write_json(job_file, {
		"scene_path": scene_path,
		"pack_zip": pack_zip,
		"csharp_dll": csharp_dll,
		"out_file": out_file,
	})
	var args: PackedStringArray = ["--headless", "--log-file", log_file]
	args.append_array(_build_self_launch_prefix())
	args.append("--quit-after")
	args.append("90")
	args.append("--")
	args.append("--no-joypad")
	args.append("--no-api")
	args.append("--worker-validate=%s" % job_file)
	var run := await run_subprocess_with_timeout(tree, exe, args, timeout_ms, log_file)
	var worker_result := {}
	if FileAccess.file_exists(out_file):
		var f := FileAccess.open(out_file, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				worker_result = parsed
	if FileAccess.file_exists(job_file):
		DirAccess.remove_absolute(job_file)
	if FileAccess.file_exists(out_file):
		DirAccess.remove_absolute(out_file)
	if worker_result.is_empty():
		return {
			"ok": false,
			"crashed": not bool(run.get("timed_out", false)),
			"timed_out": bool(run.get("timed_out", false)),
			"log": str(run.get("log", "")),
			"error": str(run.get("error", "")) if str(run.get("error", "")) != "" else "Isolated worker exited without writing a report (possible crash or fatal parse error).",
		}
	var log_text := str(run.get("log", ""))
	worker_result["log"] = log_text
	worker_result["elapsed_ms"] = int(run.get("elapsed_ms", 0))
	worker_result["timed_out"] = bool(run.get("timed_out", false))
	if bool(worker_result.get("ok", false)):
		var log_err := _find_probe_log_script_error(log_text)
		if not log_err.is_empty():
			worker_result["ok"] = false
			worker_result["error"] = "Script error during preflight: %s" % log_err
	return worker_result

static func _find_probe_log_script_error(log_text: String) -> String:
	for line: String in log_text.split("\n"):
		var s := line.strip_edges()
		if s.is_empty():
			continue
		if s.contains("SCRIPT ERROR:") or s.contains("Parse Error:") or s.contains("Compile Error:") or s.contains("Failed to load script"):
			return s
	return ""

func detect_dotnet_exe() -> String:
	var candidates: Array[String] = [
		"C:/Program Files/dotnet/dotnet.exe",
		"C:/Program Files (x86)/dotnet/dotnet.exe",
	]
	var dotnet_root := OS.get_environment("DOTNET_ROOT")
	if dotnet_root != "":
		candidates.push_front(StudioContracts.normalize_path(dotnet_root).path_join("dotnet.exe"))
	for c: String in candidates:
		if FileAccess.file_exists(c):
			return c
	var out: Array = []
	if OS.execute("where", PackedStringArray(["dotnet"]), out, true) == 0 and not out.is_empty():
		var first := str(out[0]).split("\n")[0].strip_edges()
		if first != "" and FileAccess.file_exists(first):
			return StudioContracts.normalize_path(first)
	return ""

func run_dotnet_build(tree: SceneTree, csproj_path: String, timeout_ms: int = 120000) -> Dictionary:
	var dotnet_bin := detect_dotnet_exe()
	if dotnet_bin.is_empty():
		return {
			"ok": false,
			"error": ".NET SDK (dotnet.exe) not found. Install .NET 8 SDK to import C# Godot projects.",
			"log": "",
		}
	var log_file := _settings.data_dir.path_join("logs").path_join("dotnet_%d.log" % Time.get_ticks_msec())
	DirAccess.make_dir_recursive_absolute(log_file.get_base_dir())
	var args := PackedStringArray([
		"build",
		csproj_path,
		"-c", "Release",
		"--nologo",
		"-v:minimal",
		"-fl",
		"-flp:LogFile=%s;Verbosity=minimal" % log_file,
	])
	var run := await run_subprocess_with_timeout(tree, dotnet_bin, args, timeout_ms, log_file)
	var log_text := str(run.get("log", ""))
	var errors: Array[String] = []
	for line: String in log_text.split("\n"):
		if line.contains(": error ") or line.to_lower().contains("build failed"):
			errors.append(line.strip_edges())
	return {
		"ok": bool(run.get("ok", false)) and errors.is_empty(),
		"timed_out": bool(run.get("timed_out", false)),
		"elapsed_ms": int(run.get("elapsed_ms", 0)),
		"errors": errors,
		"log": log_text,
		"error": str(run.get("error", "")) if not bool(run.get("ok", false)) else ("; ".join(errors) if not errors.is_empty() else ""),
	}

func run_godot_import(tree: SceneTree, workspace_dir: String, timeout_ms: int = 60000) -> Dictionary:
	var godot_bin := str(_settings.get_value("godot_editor_path", ""))
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		godot_bin = SettingsStore.detect_godot_editor_path()
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		return {
			"ok": false,
			"skipped": true,
			"error": "No Godot editor executable configured/detected for external resource importing.",
			"log": "",
		}
	var log_file := _settings.data_dir.path_join("logs").path_join("import_%d.log" % Time.get_ticks_msec())
	var args := PackedStringArray([
		"--headless",
		"--log-file", log_file,
		"--path", workspace_dir,
		"--import",
	])
	var run := await run_subprocess_with_timeout(tree, godot_bin, args, timeout_ms, log_file)
	var log_text := str(run.get("log", ""))
	var errors: Array[String] = []
	for line: String in log_text.split("\n"):
		var low := line.to_lower()
		if low.contains("error:") or low.contains("script error") or low.contains("parse error"):
			errors.append(line.strip_edges())
	return {
		"ok": bool(run.get("ok", false)) and errors.is_empty(),
		"skipped": false,
		"timed_out": bool(run.get("timed_out", false)),
		"elapsed_ms": int(run.get("elapsed_ms", 0)),
		"errors": errors,
		"log": log_text,
		"error": str(run.get("error", "")) if not bool(run.get("ok", false)) else ("; ".join(errors) if not errors.is_empty() else ""),
	}

func run_clean_project_validation(tree: SceneTree, scene_abs_path: String, source_kind: String, package_root: String, timeout_ms: int = 35000) -> Dictionary:
	var godot_bin := str(_settings.get_value("godot_editor_path", ""))
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		godot_bin = SettingsStore.detect_godot_editor_path()
	if godot_bin.is_empty() or not FileAccess.file_exists(godot_bin):
		return {
			"status": StudioContracts.STATUS_SKIPPED,
			"message": "Clean-project portability check skipped (no Godot editor binary configured).",
			"details": [],
		}
	var clean_dir := _settings.temp_dir.path_join("clean_checks").path_join("_clean_check_%d" % Time.get_ticks_msec())
	DirAccess.make_dir_recursive_absolute(clean_dir)
	var proj_f := FileAccess.open(clean_dir.path_join("project.godot"), FileAccess.WRITE)
	proj_f.store_string("config_version=5\n\n[application]\nconfig/name=\"CleanValidation\"\n\n[rendering]\nrenderer/rendering_method=\"forward_plus\"\n")
	proj_f.close()

	var target_res_path := ""
	if source_kind == StudioContracts.KIND_SINGLE_TSCN:
		var dest_scene := clean_dir.path_join(scene_abs_path.get_file())
		LibraryManager._copy_file_exact(scene_abs_path, dest_scene)
		target_res_path = "res://%s" % scene_abs_path.get_file()
	else:
		var files := StudioContracts.collect_files_recursive(package_root)
		var norm_root := StudioContracts.normalize_path(package_root).trim_suffix("/") + "/"
		for fp: String in files:
			var rel := StudioContracts.normalize_path(fp).trim_prefix(norm_root)
			if rel == "project.godot":
				continue
			var dst := clean_dir.path_join(rel)
			DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
			LibraryManager._copy_file_exact(fp, dst)
		var rel_scene := StudioContracts.normalize_path(scene_abs_path).trim_prefix(norm_root)
		target_res_path = "res://%s" % rel_scene

	var out_json := clean_dir.path_join("_result.json")
	var checker_path := clean_dir.path_join("_check.gd")
	var checker_src := """extends SceneTree
var _tick := 0
func _process(_delta: float) -> bool:
	_tick += 1
	if _tick == 1:
		var res := {"ok": false, "loaded": false, "instantiated": false, "root_class": "", "child_count": 0, "error": ""}
		var packed := ResourceLoader.load("%s", "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if packed is PackedScene and (packed as PackedScene).can_instantiate():
			res["loaded"] = true
			var inst := (packed as PackedScene).instantiate()
			if inst != null:
				root.add_child(inst)
				res["instantiated"] = true
				res["root_class"] = inst.get_class()
				res["child_count"] = inst.get_child_count()
				res["ok"] = true
				inst.queue_free()
		else:
			res["error"] = "Failed to load PackedScene in clean project"
		var f := FileAccess.open("%s", FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(res))
			f.close()
		quit(0)
		return true
	return false
""" % [target_res_path, out_json]
	var cf := FileAccess.open(checker_path, FileAccess.WRITE)
	cf.store_string(checker_src)
	cf.close()

	if source_kind != StudioContracts.KIND_SINGLE_TSCN:
		await run_godot_import(tree, clean_dir, timeout_ms)

	var log_file := clean_dir.path_join("_run.log")
	var args := PackedStringArray([
		"--headless",
		"--log-file", log_file,
		"--path", clean_dir,
		"--script", "res://_check.gd",
		"--quit-after", "6",
	])
	var run := await run_subprocess_with_timeout(tree, godot_bin, args, timeout_ms, log_file)
	var parsed: Dictionary = {}
	if FileAccess.file_exists(out_json):
		var rf := FileAccess.open(out_json, FileAccess.READ)
		if rf != null:
			var j: Variant = JSON.parse_string(rf.get_as_text())
			rf.close()
			if j is Dictionary:
				parsed = j
	var log_errors: Array[String] = []
	for line: String in str(run.get("log", "")).split("\n"):
		var low := line.to_lower()
		if low.contains("error:") or low.contains("script error") or low.contains("parse error"):
			log_errors.append(line.strip_edges())
	_remove_dir_recursive(clean_dir)
	if bool(run.get("timed_out", false)):
		return {"status": StudioContracts.STATUS_FAIL, "message": "Clean-project check timed out.", "details": log_errors}
	if bool(parsed.get("ok", false)) and log_errors.is_empty():
		return {
			"status": StudioContracts.STATUS_PASS,
			"message": "Loaded and instantiated cleanly in an isolated Godot project (%s)." % str(parsed.get("root_class", "Node")),
			"details": [],
		}
	if bool(parsed.get("ok", false)):
		return {
			"status": StudioContracts.STATUS_WARN,
			"message": "Loaded in clean project with %d engine error(s)." % log_errors.size(),
			"details": log_errors,
		}
	return {
		"status": StudioContracts.STATUS_FAIL,
		"message": str(parsed.get("error", "Failed to load in isolated clean Godot project.")),
		"details": log_errors,
	}

func _build_self_launch_prefix() -> PackedStringArray:
	var out: PackedStringArray = []
	if not OS.has_feature("template"):
		out.append("--path")
		out.append(ProjectSettings.globalize_path("res://"))
	return out

const SCRATCH_DIR_PATTERN := "^_(?:diag_session|solo_backend_test|tmp_[a-z_]+?)_(?<pid>\\d+)(?:_\\d+)?$"

static func sweep_dead_scratch_dirs(root_dir: String) -> PackedStringArray:
	var removed := PackedStringArray()
	var pattern := RegEx.create_from_string(SCRATCH_DIR_PATTERN)
	for entry: String in DirAccess.get_directories_at(root_dir):
		var m := pattern.search(entry)
		if m == null:
			continue
		var pid := int(m.get_string("pid"))
		if pid == OS.get_process_id() or OS.is_process_running(pid):
			continue
		_remove_dir_recursive(root_dir.path_join(entry))
		removed.append(entry)
	return removed

static func _remove_dir_recursive(abs_dir: String) -> void:
	var norm := StudioContracts.normalize_path(abs_dir)
	if not DirAccess.dir_exists_absolute(norm):
		return
	var d := DirAccess.open(norm)
	if d == null:
		return
	d.list_dir_begin()
	while true:
		var entry := d.get_next()
		if entry == "":
			break
		if entry == "." or entry == "..":
			continue
		var full := norm.path_join(entry)
		if d.current_is_dir():
			_remove_dir_recursive(full)
		else:
			DirAccess.remove_absolute(full)
	d.list_dir_end()
	DirAccess.remove_absolute(norm)
