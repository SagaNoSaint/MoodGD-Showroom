class_name SettingsStore
extends RefCounted

signal setting_changed(key: String, value: Variant)

var data_dir: String = ""
var temp_dir: String = ""
var diagnostic_mode: bool = false
var _values: Dictionary = {}

func _init(p_data_dir: String, p_diagnostic_mode: bool = false) -> void:
	diagnostic_mode = p_diagnostic_mode
	data_dir = StudioContracts.normalize_path(p_data_dir)
	temp_dir = data_dir.path_join("_tmp_session_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(data_dir)
	_apply_defaults()
	if not diagnostic_mode:
		load_from_disk()
	_ensure_runtime_dirs()

func _apply_defaults() -> void:
	_values = {
		"godot_editor_path": detect_godot_editor_path(),
		"default_env_preset": "studio",
		"showroom_id": "none",
		"showroom_custom_path": "",
		"saved_custom_showrooms": [],
		"show_grid": true,
		"show_ground": true,
		"show_fps": true,
		"auto_reload_on_change": true,
		"preflight_isolation_probe": true,
		"api_enabled": true,
		"api_port": 49152,
		"library_sort": "recent",
		"panel_left_visible": true,
		"panel_right_visible": true,
		"panel_bottom_visible": true,
		"window_mode": "fullscreen",
		"allowed_automation_dirs": [
			data_dir.path_join("captures"),
			data_dir.path_join("exports"),
		],
	}

func _ensure_runtime_dirs() -> void:
	for sub: String in ["presets", "captures", "exports", "logs"]:
		DirAccess.make_dir_recursive_absolute(data_dir.path_join(sub))

func settings_path() -> String:
	return data_dir.path_join("settings.json")

func load_from_disk() -> void:
	var p := settings_path()
	if not FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed
	for k: Variant in d.keys():
		var key := str(k)
		if _values.has(key):
			_values[key] = _validate_value(key, d[k])
	if str(_values.get("godot_editor_path", "")) == "" or not FileAccess.file_exists(str(_values.get("godot_editor_path", ""))):
		_values["godot_editor_path"] = detect_godot_editor_path()

func save_to_disk() -> bool:
	if diagnostic_mode:
		return true
	return DiagHarness.write_json(settings_path(), _values)

func get_value(key: String, fallback: Variant = null) -> Variant:
	return _values.get(key, fallback)

func get_all() -> Dictionary:
	return _values.duplicate(true)

func set_value(key: String, value: Variant, persist: bool = true) -> Variant:
	var clean: Variant = _validate_value(key, value)
	_values[key] = clean
	if persist and not diagnostic_mode:
		save_to_disk()
	setting_changed.emit(key, clean)
	return clean

func add_allowed_automation_dir(abs_dir: String) -> void:
	var norm := StudioContracts.normalize_path(abs_dir).trim_suffix("/")
	if norm.is_empty():
		return
	var dirs: Array = (_values.get("allowed_automation_dirs", []) as Array).duplicate()
	if not dirs.has(norm):
		dirs.append(norm)
		set_value("allowed_automation_dirs", dirs)

func _validate_value(key: String, value: Variant) -> Variant:
	match key:
		"default_env_preset":
			var s := str(value)
			return s if StudioContracts.ENV_PRESETS.has(s) else "studio"
		"show_grid", "show_ground", "show_fps", "auto_reload_on_change", "preflight_isolation_probe", "api_enabled", "panel_left_visible", "panel_right_visible", "panel_bottom_visible":
			return bool(value)
		"api_port":
			return clampi(int(value), 1024, 65535)
		"library_sort":
			var so := str(value)
			return so if ["recent", "name", "modified", "category"].has(so) else "recent"
		"window_mode":
			var wm := str(value)
			return wm if (wm == "fullscreen" or wm == "windowed") else "fullscreen"
		"showroom_id":
			return str(value).strip_edges()
		"showroom_custom_path":
			return StudioContracts.normalize_path(str(value))
		"saved_custom_showrooms":
			var sr_out: Array = []
			if value is Array:
				for item_sr: Variant in (value as Array):
					var p_sr := StudioContracts.normalize_path(str(item_sr))
					if p_sr != "" and not sr_out.has(p_sr):
						sr_out.append(p_sr)
			return sr_out
		"godot_editor_path":
			return StudioContracts.normalize_path(str(value))
		"allowed_automation_dirs":
			var out: Array = []
			if value is Array:
				for item: Variant in (value as Array):
					var norm := StudioContracts.normalize_path(str(item)).trim_suffix("/")
					if not norm.is_empty() and not out.has(norm):
						out.append(norm)
			var def_cap := StudioContracts.normalize_path(data_dir.path_join("captures")).trim_suffix("/")
			var def_exp := StudioContracts.normalize_path(data_dir.path_join("exports")).trim_suffix("/")
			if not out.has(def_cap):
				out.append(def_cap)
			if not out.has(def_exp):
				out.append(def_exp)
			return out
		_:
			return value

static func detect_godot_editor_path() -> String:
	for env_key: String in ["MOODGD_GODOT_EDITOR", "GODOT_BIN", "GODOT4_BIN"]:
		var val := OS.get_environment(env_key).strip_edges()
		if val != "" and FileAccess.file_exists(val):
			return StudioContracts.normalize_path(val)
	var exe_path := StudioContracts.normalize_path(OS.get_executable_path())
	var exe_lower := exe_path.get_file().to_lower()
	if exe_lower.contains("godot") and FileAccess.file_exists(exe_path):
		return exe_path
	var candidates: Array[String] = []
	var cur := exe_path.get_base_dir()
	for _depth: int in 6:
		if cur.is_empty():
			break
		candidates.append(cur.path_join("Programs/godot-4.7.2-dotnet/Godot_v4.7.2-stable_mono_win64_console.exe"))
		candidates.append(cur.path_join("Programs/godot-4.7.2-dotnet/Godot_v4.7.2-stable_mono_win64.exe"))
		var parent := cur.get_base_dir()
		if parent == cur:
			break
		cur = parent
	for c: String in candidates:
		if FileAccess.file_exists(c):
			return StudioContracts.normalize_path(c)
	return ""
