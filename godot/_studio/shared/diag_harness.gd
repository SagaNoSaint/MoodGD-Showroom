class_name DiagHarness
extends RefCounted

var still: float = NAN
var capture_path: String = ""
var capture_frames: int = 8
var seq_prefix: String = ""
var seq_count: int = 0
var seq_every: int = 1
var perf_frames: int = 0
var perf_file: String = ""
var ready_file: String = ""
var selftest_file: String = ""
var sweep_key: String = ""
var no_joypad: bool = false
var no_ui: bool = false
var extra: Dictionary = {}

static func parse(user_args: PackedStringArray = OS.get_cmdline_user_args()) -> DiagHarness:
	var h := DiagHarness.new()
	for raw: String in user_args:
		if raw == "--no-joypad":
			h.no_joypad = true
		elif raw == "--no-ui":
			h.no_ui = true
		elif raw.begins_with("--still="):
			h.still = float(raw.substr(8))
		elif raw.begins_with("--capture="):
			h.capture_path = raw.substr(10)
		elif raw.begins_with("--capture-frames="):
			h.capture_frames = maxi(1, int(raw.substr(17)))
		elif raw.begins_with("--sequence="):
			var parts := raw.substr(11).split(",")
			if parts.size() >= 2:
				h.seq_prefix = parts[0]
				h.seq_count = maxi(0, int(parts[1]))
				h.seq_every = maxi(1, int(parts[2])) if parts.size() >= 3 else 1
		elif raw.begins_with("--perf="):
			h.perf_frames = maxi(1, int(raw.substr(7)))
		elif raw.begins_with("--perf-file="):
			h.perf_file = raw.substr(12)
		elif raw.begins_with("--ready-file="):
			h.ready_file = raw.substr(13)
		elif raw.begins_with("--selftest-file="):
			h.selftest_file = raw.substr(16)
		elif raw.begins_with("--sweep="):
			h.sweep_key = raw.substr(8)
		elif raw.begins_with("--"):
			var eq := raw.find("=")
			if eq > 2:
				h.extra[raw.substr(2, eq - 2)] = raw.substr(eq + 1)
			else:
				h.extra[raw.substr(2)] = "1"
	return h

func is_diagnostic_run() -> bool:
	return (
		no_joypad
		or no_ui
		or not is_nan(still)
		or capture_path != ""
		or seq_count > 0
		or perf_frames > 0
		or perf_file != ""
		or ready_file != ""
		or selftest_file != ""
		or sweep_key != ""
	)

static func begin_perf(viewport: Viewport) -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)

static func read_gpu_ms(viewport: Viewport) -> float:
	var rid := viewport.get_viewport_rid()
	return RenderingServer.viewport_get_measured_render_time_gpu(rid)

static func write_json(abs_path: String, data: Dictionary) -> bool:
	if abs_path == "":
		return false
	var dir_path := abs_path.get_base_dir()
	if dir_path != "":
		DirAccess.make_dir_recursive_absolute(dir_path)
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return true

static func capture_viewport(viewport: Viewport, abs_path: String) -> Error:
	var dir_path := abs_path.get_base_dir()
	if dir_path != "":
		DirAccess.make_dir_recursive_absolute(dir_path)
	var img := viewport.get_texture().get_image()
	return img.save_png(abs_path)

static func percentile(sorted_vals: Array[float], p: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx := clampi(int(roundf((sorted_vals.size() - 1) * p)), 0, sorted_vals.size() - 1)
	return sorted_vals[idx]
