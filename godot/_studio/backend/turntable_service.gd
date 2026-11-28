class_name TurntableService
extends RefCounted

const FORMATS: Array[String] = ["gif", "mp4", "sheet"]
const DEFAULT_FPS := 24
const GIF_MAX_WIDTH := 800
const SHEET_CELL_HEIGHT := 256
const SHEET_COLUMNS := 8
const ENCODE_TIMEOUT_MS := 180000

static var _ffmpeg_path: String = ""
static var _ffmpeg_checked: bool = false

var _settings: SettingsStore
var _process_mgr: PreviewProcessManager
var _gif_encoder: Node

func _init(settings: SettingsStore, process_mgr: PreviewProcessManager, gif_encoder: Node = null) -> void:
	_settings = settings
	_process_mgr = process_mgr
	_gif_encoder = gif_encoder

static func find_ffmpeg() -> String:
	if _ffmpeg_checked:
		return _ffmpeg_path
	_ffmpeg_checked = true
	var override := OS.get_environment("TSCN_FFMPEG")
	if override != "" and FileAccess.file_exists(override):
		_ffmpeg_path = StudioContracts.normalize_path(override)
		return _ffmpeg_path
	var out: Array = []
	if OS.execute("where", PackedStringArray(["ffmpeg"]), out, true) == 0 and not out.is_empty():
		var first := str(out[0]).split("\n")[0].strip_edges()
		if first != "" and FileAccess.file_exists(first):
			_ffmpeg_path = StudioContracts.normalize_path(first)
	return _ffmpeg_path

static func format_available(format: String) -> bool:
	return format == "sheet" or format == "gif" or find_ffmpeg() != ""

static func spin_position(base_pos: Vector3, pivot: Vector3, turn_deg: float) -> Vector3:
	var offset := base_pos - Vector3(pivot.x, base_pos.y, pivot.z)
	return Vector3(pivot.x, base_pos.y, pivot.z) + offset.rotated(Vector3.UP, deg_to_rad(turn_deg))

static func extension_for(format: String) -> String:
	return "png" if format == "sheet" else format

func _has_builtin_gif() -> bool:
	return _gif_encoder != null and is_instance_valid(_gif_encoder) and _gif_encoder.has_method("StartEncode")

func record(tree: SceneTree, stage: PreviewStage, out_path: String, opts: Dictionary, progress: Callable, cancelled: Callable) -> Dictionary:
	var format := str(opts.get("format", "gif"))
	if not FORMATS.has(format):
		return {"ok": false, "error": "Unknown turntable format '%s' (known: %s)." % [format, ", ".join(FORMATS)]}
	var use_builtin_gif := format == "gif" and _has_builtin_gif() and str(opts.get("encoder", "builtin")) != "ffmpeg"
	if format == "gif" and not use_builtin_gif and find_ffmpeg() == "":
		return {"ok": false, "error": "Built-in GIF encoder is unavailable and ffmpeg was not found."}
	if format == "mp4" and find_ffmpeg() == "":
		return {"ok": false, "error": "MP4 needs ffmpeg, which was not found on this PC."}
	var frames := clampi(StudioContracts.safe_int(opts.get("frames", 72), 72), 4, 360)
	var fps := clampi(StudioContracts.safe_int(opts.get("fps", DEFAULT_FPS), DEFAULT_FPS), 1, 60)
	var do_spin := true if format == "sheet" else bool(opts.get("spin", true))
	var keep_motion := bool(opts.get("keep_motion", not do_spin))
	var start_instance: Node = stage.get_active_instance()
	if start_instance == null:
		return {"ok": false, "error": "Load an asset first."}
	var base_state := stage.get_asset_transform()
	var base_rot: Vector3 = StudioContracts.json_to_variant(base_state.get("rotation_degrees", {}), TYPE_VECTOR3)
	var base_pos: Vector3 = StudioContracts.json_to_variant(base_state.get("position", {}), TYPE_VECTOR3)
	var pivot := stage.framing_center()
	var cells: Array[Image] = []
	var encoder := {}
	var gif_started := false
	var was_cancelled := false
	var failure := ""
	var t_start := Time.get_ticks_msec()
	var start_usec := Time.get_ticks_usec()
	var frame_step_usec := int(round(1000000.0 / float(fps)))
	var write_ms := 0
	if format != "sheet" and FileAccess.file_exists(out_path):
		DirAccess.remove_absolute(out_path)
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	for i: int in frames:
		if cancelled.call() or stage.get_active_instance() != start_instance:
			was_cancelled = true
			break
		if keep_motion and i > 0:
			var due := start_usec + i * frame_step_usec
			while Time.get_ticks_usec() < due:
				if cancelled.call() or stage.get_active_instance() != start_instance:
					was_cancelled = true
					break
				await tree.process_frame
			if was_cancelled:
				break
		if do_spin:
			var turn := 360.0 * float(i) / float(frames)
			stage.set_asset_transform({"rotation_degrees": base_rot + Vector3(0.0, turn, 0.0), "position": spin_position(base_pos, pivot, turn)})
		await RenderingServer.frame_post_draw
		if cancelled.call() or stage.get_active_instance() != start_instance:
			was_cancelled = true
			break
		var img := stage.viewport.get_texture().get_image()
		if img == null or img.is_empty():
			failure = "Frame %d came back empty." % i
			break
		var t_write := Time.get_ticks_msec()
		if format == "sheet":
			var cell_w := maxi(int(roundf(float(img.get_width()) * SHEET_CELL_HEIGHT / float(img.get_height()))), 1)
			img.resize(cell_w, SHEET_CELL_HEIGHT, Image.INTERPOLATE_LANCZOS)
			cells.append(img)
		elif use_builtin_gif:
			var gw := mini(img.get_width(), GIF_MAX_WIDTH)
			var gh := maxi(int(roundf(float(img.get_height()) * float(gw) / float(maxi(img.get_width(), 1)))), 2)
			gw = maxi(gw - (gw % 2), 2)
			gh = maxi(gh - (gh % 2), 2)
			if img.get_width() != gw or img.get_height() != gh:
				img.resize(gw, gh, Image.INTERPOLATE_LANCZOS)
			if img.get_format() != Image.FORMAT_RGB8:
				img.convert(Image.FORMAT_RGB8)
			if not gif_started:
				var delay_cs := maxi(int(roundf(100.0 / float(fps))), 2)
				_gif_encoder.call("Begin", gw, gh, delay_cs)
				gif_started = true
			if not bool(_gif_encoder.call("AddFrameRgb", img.get_data())):
				failure = "Built-in GIF encoder rejected frame %d." % i
				break
		else:
			if img.get_format() != Image.FORMAT_RGB8:
				img.convert(Image.FORMAT_RGB8)
			if encoder.is_empty():
				encoder = _start_encoder(out_path, format, fps, img.get_width(), img.get_height())
				if not bool(encoder.get("ok", false)):
					failure = str(encoder.get("error", "ffmpeg did not start."))
					break
			(encoder["stdio"] as FileAccess).store_buffer(img.get_data())
		write_ms += Time.get_ticks_msec() - t_write
		progress.call(i + 1, frames)
	if do_spin and stage.get_active_instance() == start_instance and is_instance_valid(start_instance):
		stage.set_asset_transform({"rotation_degrees": base_rot, "position": base_pos})
	if was_cancelled or failure != "":
		if gif_started:
			_gif_encoder.call("Cancel")
		if not encoder.is_empty() and bool(encoder.get("ok", false)):
			var pid := int(encoder["pid"])
			(encoder["stdio"] as FileAccess).close()
			OS.kill(pid)
			var t_kill := Time.get_ticks_msec()
			while OS.is_process_running(pid) and Time.get_ticks_msec() - t_kill < 5000:
				await tree.process_frame
		var leftover := false
		if format != "sheet":
			var t_rm := Time.get_ticks_msec()
			while FileAccess.file_exists(out_path) and Time.get_ticks_msec() - t_rm < 3000:
				DirAccess.remove_absolute(out_path)
				await tree.process_frame
			leftover = FileAccess.file_exists(out_path)
		if was_cancelled:
			return {"ok": false, "cancelled": true, "leftover_file": leftover, "error": "Turntable cancelled."}
		return {"ok": false, "leftover_file": leftover, "error": failure}
	var capture_ms := Time.get_ticks_msec() - t_start
	var t_encode := Time.get_ticks_msec()
	var res := {}
	if format == "sheet":
		res = _write_sheet(cells, out_path)
	elif use_builtin_gif:
		res = await _finish_builtin_gif(tree, out_path, cancelled)
	else:
		res = await _finish_encoder(tree, encoder, out_path)
	if bool(res.get("ok", false)):
		res["frames"] = frames
		res["fps"] = fps
		res["format"] = format
		res["path"] = out_path
		res["spin"] = do_spin
		res["keep_motion"] = keep_motion
		res["encoder"] = "builtin" if use_builtin_gif else ("sheet" if format == "sheet" else "ffmpeg")
		res["capture_ms"] = capture_ms
		res["frame_write_ms"] = write_ms
		res["encode_ms"] = Time.get_ticks_msec() - t_encode
	return res

func _finish_builtin_gif(tree: SceneTree, out_path: String, cancelled: Callable) -> Dictionary:
	var started: Dictionary = _gif_encoder.call("StartEncode", out_path)
	if not bool(started.get("ok", false)):
		return {"ok": false, "error": str(started.get("error", "GIF encode failed to start."))}
	var t0 := Time.get_ticks_msec()
	while true:
		if cancelled.call():
			_gif_encoder.call("Cancel")
			return {"ok": false, "cancelled": true, "error": "Turntable cancelled."}
		var st: Dictionary = _gif_encoder.call("PollStatus")
		if bool(st.get("done", false)):
			if bool(st.get("cancelled", false)):
				return {"ok": false, "cancelled": true, "error": "Turntable cancelled."}
			if not bool(st.get("ok", false)):
				return {"ok": false, "error": str(st.get("error", "GIF encode failed."))}
			return {"ok": true, "bytes": int(st.get("bytes", 0))}
		if Time.get_ticks_msec() - t0 > ENCODE_TIMEOUT_MS:
			_gif_encoder.call("Cancel")
			return {"ok": false, "error": "GIF encode timed out."}
		await tree.process_frame
	return {"ok": false, "error": "GIF encode aborted."}

func _write_sheet(cells: Array[Image], out_path: String) -> Dictionary:
	if cells.is_empty():
		return {"ok": false, "error": "No frames to put on the sheet."}
	var cw := cells[0].get_width()
	var ch := cells[0].get_height()
	var cols := mini(cells.size(), SHEET_COLUMNS)
	var rows := int(ceil(float(cells.size()) / float(cols)))
	var sheet := Image.create_empty(cw * cols, ch * rows, false, cells[0].get_format())
	for i: int in cells.size():
		sheet.blit_rect(cells[i], Rect2i(0, 0, cw, ch), Vector2i((i % cols) * cw, (i / cols) * ch))
	var err := sheet.save_png(out_path)
	if err != OK:
		return {"ok": false, "error": "Saving the sprite sheet failed (err %d)." % err}
	return {"ok": true, "cell": [cw, ch], "columns": cols, "rows": rows}

func _start_encoder(out_path: String, format: String, fps: int, width: int, height: int) -> Dictionary:
	var args := PackedStringArray(["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % [width, height], "-r", str(fps), "-i", "-"])
	if format == "gif":
		args.append_array(["-vf", "scale='min(%d,iw)':-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a" % GIF_MAX_WIDTH, "-loop", "0"])
	else:
		args.append_array(["-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2", "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart"])
	args.append(out_path)
	var pipe := OS.execute_with_pipe(find_ffmpeg(), args, true)
	if pipe.is_empty() or not (pipe.get("stdio") is FileAccess):
		return {"ok": false, "error": "ffmpeg did not start."}
	return {"ok": true, "stdio": pipe["stdio"], "stderr": pipe.get("stderr"), "pid": int(pipe["pid"])}

func _finish_encoder(tree: SceneTree, encoder: Dictionary, out_path: String) -> Dictionary:
	(encoder["stdio"] as FileAccess).close()
	var pid := int(encoder["pid"])
	var started := Time.get_ticks_msec()
	while OS.is_process_running(pid):
		if Time.get_ticks_msec() - started > ENCODE_TIMEOUT_MS:
			OS.kill(pid)
			return {"ok": false, "error": "ffmpeg took longer than %d s." % (ENCODE_TIMEOUT_MS / 1000)}
		await tree.process_frame
	if not FileAccess.file_exists(out_path) or FileAccess.open(out_path, FileAccess.READ).get_length() == 0:
		var err_text := ""
		if encoder.get("stderr") is FileAccess:
			err_text = (encoder["stderr"] as FileAccess).get_as_text().strip_edges()
		return {"ok": false, "error": "ffmpeg did not write %s. %s" % [out_path.get_file(), err_text]}
	return {"ok": true}
