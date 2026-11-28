class_name AutomationServer
extends Node

signal api_status_changed(info: Dictionary)

var _backend: StudioBackend
var _server: TCPServer = null
var _port: int = 0
var _running: bool = false
var _request_count: int = 0
var _session_file: String = ""

func setup(backend: StudioBackend) -> void:
	_backend = backend

func start_server(preferred_port: int = 49152) -> Dictionary:
	stop_server()
	_server = TCPServer.new()
	var err := _server.listen(preferred_port, "127.0.0.1")
	if err != OK:
		err = _server.listen(0, "127.0.0.1")
	if err != OK:
		_server = null
		_running = false
		return {"ok": false, "error": "Failed to bind 127.0.0.1 automation TCP server (err %d)" % err}
	_port = _server.get_local_port()
	_running = true
	_session_file = _backend.settings.data_dir.path_join("api_session.json")
	DiagHarness.write_json(_session_file, {
		"host": "127.0.0.1",
		"port": _port,
		"token": _backend.security.get_api_token(),
		"pid": OS.get_process_id(),
		"started_at": StudioContracts.now_iso(),
		"base_url": "http://127.0.0.1:%d/api/v1" % _port,
	})
	api_status_changed.emit(get_status())
	return {"ok": true, "host": "127.0.0.1", "port": _port, "session_file": _session_file}

func stop_server() -> void:
	if _server != null:
		_server.stop()
		_server = null
	_running = false
	_port = 0
	if _session_file != "" and FileAccess.file_exists(_session_file):
		DirAccess.remove_absolute(_session_file)
	api_status_changed.emit(get_status())

func get_status() -> Dictionary:
	return {
		"running": _running,
		"host": "127.0.0.1",
		"port": _port,
		"token": _backend.security.get_api_token() if _backend != null else "",
		"base_url": "http://127.0.0.1:%d/api/v1" % _port if _running else "",
		"session_file": _session_file,
		"requests_handled": _request_count,
	}

func _process(_delta: float) -> void:
	if not _running or _server == null:
		return
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer != null:
			_handle_peer(peer)

func _handle_peer(peer: StreamPeerTCP) -> void:
	var req := await _read_http_request(peer)
	if not bool(req.get("ok", false)):
		_write_http_json(peer, int(req.get("http_status", 400)), {"ok": false, "state": "failed", "error": str(req.get("error", "Malformed HTTP request"))})
		peer.disconnect_from_host()
		return

	var headers: Dictionary = req.get("headers", {})
	var auth_header := str(headers.get("authorization", ""))
	var token := ""
	if auth_header.begins_with("Bearer "):
		token = auth_header.substr(7).strip_edges()
	elif headers.has("x-studio-token"):
		token = str(headers["x-studio-token"]).strip_edges()

	if not _backend.security.verify_api_token(token):
		_write_http_json(peer, 401, {
			"ok": false,
			"state": "unauthorized",
			"error": "Missing or invalid Bearer token. Read token from api_session.json or pass --api-token.",
		})
		peer.disconnect_from_host()
		return

	_request_count += 1
	var route := str(req.get("path", "")).trim_prefix("/api/v1/").trim_prefix("/").trim_suffix("/")
	var body_text := str(req.get("body", "")).strip_edges()
	var payload: Dictionary = {}
	if not body_text.is_empty():
		var parsed: Variant = JSON.parse_string(body_text)
		if parsed is Dictionary:
			payload = parsed
		else:
			_write_http_json(peer, 400, {"ok": false, "state": "failed", "error": "Request body must be a JSON object."})
			peer.disconnect_from_host()
			return

	var resp := await dispatch_command(route, payload)
	var status_code := 200 if bool(resp.get("ok", false)) else int(resp.get("http_status", 400))
	resp.erase("http_status")
	_write_http_json(peer, status_code, resp)
	peer.disconnect_from_host()

func dispatch_command(command: String, payload: Dictionary = {}) -> Dictionary:
	var cmd := command.strip_edges().to_lower()
	match cmd:
		"status", "health":
			return _ok(cmd, "ready", _backend.get_status())
		"import":
			var p := str(payload.get("path", ""))
			var res := _backend.import_asset(p)
			return _from_result(cmd, res)
		"bundle":
			var sp := str(payload.get("path", ""))
			var out_z := str(payload.get("output", ""))
			if sp.is_empty() or out_z.is_empty():
				return _fail(cmd, "path and output are required.")
			var bcheck := _backend.security.validate_automation_write_path(out_z)
			if not bool(bcheck.get("ok", false)):
				return _fail(cmd, str(bcheck.get("error", "Output path is outside allowed automation write directories.")), 403)
			var bres := _backend.bundle_scene_to_zip(sp, str(bcheck["path"]), str(payload.get("asset_id", "")))
			return _from_result(cmd, bres)
		"list", "assets":
			var assets := _backend.list_assets(payload)
			return _ok(cmd, "completed", {"assets": assets, "count": assets.size()})
		"inspect":
			var aid := str(payload.get("asset_id", _backend.active_asset_id))
			var res := _backend.inspect_asset(aid)
			return _from_result(cmd, res)
		"trust":
			return _ok(cmd, "ready", {"trust_gating": false})
		"load":
			var aid := str(payload.get("asset_id", ""))
			var scene_override := str(payload.get("scene_path", ""))
			var res := await _backend.load_asset(aid, scene_override)
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"reload":
			var aid := str(payload.get("asset_id", _backend.active_asset_id))
			var res := await _backend.reload_asset(aid)
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"unload":
			_backend.unload_asset()
			return _ok(cmd, "ready", {"unloaded": true})
		"camera/set", "camera_set":
			var cam := _backend.set_camera(payload)
			await _wait_render_ready()
			return _ok(cmd, "ready", cam)
		"camera/frame", "camera_frame":
			var np_frame := str(payload.get("node_path", "."))
			var cam2 := _backend.frame_camera(np_frame)
			await _wait_render_ready()
			return _ok(cmd, "ready", cam2)
		"camera/preset", "camera_preset":
			var cam_pre := _backend.apply_camera_preset(str(payload.get("preset", "")))
			await _wait_render_ready()
			return _from_result(cmd, cam_pre)
		"camera/reference", "camera_reference":
			var cam_ref := _backend.return_to_reference_view()
			await _wait_render_ready()
			return _ok(cmd, "ready", cam_ref)
		"transform/get", "transform_get":
			return _ok(cmd, "completed", _backend.get_asset_transform())
		"transform/set", "transform_set":
			var xf := _backend.set_asset_transform(payload)
			await _wait_render_ready()
			return _ok(cmd, "ready", xf)
		"transform/reset", "transform_reset":
			var xfr := _backend.reset_asset_transform()
			await _wait_render_ready()
			return _ok(cmd, "ready", xfr)
		"transform/drop_to_floor", "transform_drop_to_floor":
			var xfd := _backend.drop_asset_to_floor()
			await _wait_render_ready()
			return _ok(cmd, "ready", xfd)
		"transform/center_xz", "transform_center_xz":
			var xfc := _backend.center_asset_xz()
			await _wait_render_ready()
			return _ok(cmd, "ready", xfc)
		"environment/set", "environment_set":
			if payload.has("showroom"):
				_backend.set_showroom(str(payload["showroom"]))
			elif payload.has("showroom_path"):
				_backend.set_showroom(str(payload["showroom_path"]))
			var env := _backend.set_environment(payload)
			await _wait_render_ready()
			return _ok(cmd, "ready", env)
		"showroom/list", "showroom_list":
			return _ok(cmd, "completed", {"showrooms": _backend.list_showrooms(), "active": _backend.get_showroom_state()})
		"showroom/set", "showroom_set":
			var target := str(payload.get("path", payload.get("showroom", "none")))
			var sres := _backend.set_showroom(target)
			if bool(sres.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, sres)
		"showroom/properties", "showroom_properties":
			return _ok(cmd, "completed", {"properties": _backend.list_showroom_properties()})
		"showroom/set_property", "showroom_set_property":
			var spres := _backend.set_showroom_property(str(payload.get("name", "")), payload.get("value"))
			if bool(spres.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, spres)
		"showroom/reset_properties", "showroom_reset_properties":
			var rres := _backend.reset_showroom_properties()
			await _wait_render_ready()
			return _from_result(cmd, rres)
		"showroom/set_backdrop", "showroom_set_backdrop":
			var sinst := _backend.stage.get_showroom_instance()
			if sinst == null or not sinst.has_method("set_backdrop"):
				return _fail(cmd, "Active showroom does not support backdrop stages.")
			var bres: Dictionary = sinst.call("set_backdrop", str(payload.get("backdrop", payload.get("path", "none"))))
			if bool(bres.get("ok", false)):
				_backend.stage.rebuild_room_collider()
				await _wait_render_ready()
			return _from_result(cmd, bres)
		"property/list", "property_list":
			var np := str(payload.get("node_path", "."))
			var props := _backend.list_properties(np)
			return _ok(cmd, "completed", {"node_path": np, "properties": props})
		"property/get", "property_get":
			var res := _backend.get_property(str(payload.get("name", "")), str(payload.get("node_path", ".")))
			return _from_result(cmd, res)
		"property/set", "property_set":
			var res := _backend.set_property(str(payload.get("name", "")), payload.get("value"), str(payload.get("node_path", ".")))
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"property/reset", "property_reset":
			var name := str(payload.get("name", ""))
			var np := str(payload.get("node_path", "."))
			var res := _backend.reset_all_properties(np) if name == "" else _backend.reset_property(name, np)
			return _from_result(cmd, res)
		"shader/list", "shader_list":
			return _ok(cmd, "completed", {"materials": _backend.list_materials(), "uniforms": _backend.list_shader_uniforms()})
		"shader/get", "shader_get":
			var res := _backend.get_shader_uniform(str(payload.get("name", "")), str(payload.get("material_id", "")))
			return _from_result(cmd, res)
		"shader/set", "shader_set":
			var res := _backend.set_shader_uniform(str(payload.get("name", "")), payload.get("value"), str(payload.get("material_id", "")))
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"action/list", "action_list":
			return _ok(cmd, "completed", {"actions": _backend.list_actions()})
		"action/invoke", "action_invoke":
			var args: Array = payload.get("args", []) if payload.get("args") is Array else []
			var res := _backend.invoke_action(str(payload.get("action", payload.get("method", ""))), args, payload.has("args"))
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"animation/play", "animation_play":
			var res := _backend.play_animation(str(payload.get("animation", "")), str(payload.get("player_path", "")), StudioContracts.safe_float(payload.get("speed", 1.0), 1.0))
			return _from_result(cmd, res)
		"animation/seek", "animation_seek":
			var res := _backend.seek_animation(StudioContracts.safe_float(payload.get("time", 0.0), 0.0), str(payload.get("animation", "")), str(payload.get("player_path", "")))
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"simulation/play", "simulation_play":
			var cur_speed := float(_backend.stage.get_simulation_state().get("speed", 1.0))
			var sp := StudioContracts.safe_float(payload.get("speed", cur_speed), cur_speed)
			_backend.set_simulation_speed(sp)
			return _ok(cmd, "running", _backend.set_simulation_paused(false))
		"simulation/pause", "simulation_pause":
			return _ok(cmd, "paused", _backend.set_simulation_paused(true))
		"simulation/reset", "simulation_reset":
			var res := await _backend.reset_simulation()
			if bool(res.get("ok", false)):
				await _wait_render_ready()
			return _from_result(cmd, res)
		"screenshot":
			var out_path := str(payload.get("path", ""))
			if out_path.is_empty():
				out_path = _backend.settings.data_dir.path_join("captures").path_join("shot_%d.png" % Time.get_ticks_msec())
			var check := _backend.security.validate_automation_write_path(out_path)
			if not bool(check.get("ok", false)):
				return _fail(cmd, str(check.get("error", "Path not allowed")), 403)
			await _wait_render_ready()
			var res := await _backend.capture_screenshot(str(check["path"]), bool(payload.get("transparent", false)))
			return _from_result(cmd, res)
		"turntable/spin", "turntable_spin":
			return _ok(cmd, "ready", _backend.set_turntable_spin(payload))
		"capture/turntable", "turntable":
			var fmt := str(payload.get("format", "gif"))
			var tt_path := str(payload.get("path", ""))
			if tt_path.is_empty():
				tt_path = _backend.settings.data_dir.path_join("captures").path_join("%s_turntable_%d.%s" % [_backend.active_asset_id, Time.get_ticks_msec(), TurntableService.extension_for(fmt)])
			var tt_check := _backend.security.validate_automation_write_path(tt_path)
			if not bool(tt_check.get("ok", false)):
				return _fail(cmd, str(tt_check.get("error", "Path not allowed")), 403)
			await _wait_render_ready()
			var tt_res := await _backend.capture_turntable(str(tt_check["path"]), payload)
			return _from_result(cmd, tt_res)
		"diagnostics":
			return _ok(cmd, "completed", _backend.get_diagnostics())
		"validate":
			var aid := str(payload.get("asset_id", _backend.active_asset_id))
			var res := await _backend.validate_asset(aid, payload)
			return _from_result(cmd, res)
		"export":
			var aid := str(payload.get("asset_id", _backend.active_asset_id))
			var dest := str(payload.get("path", ""))
			if dest.is_empty():
				dest = _backend.settings.data_dir.path_join("exports").path_join(aid)
			var check := _backend.security.validate_automation_write_path(dest)
			if not bool(check.get("ok", false)):
				return _fail(cmd, str(check.get("error", "Export path not allowed")), 403)
			var res := _backend.export_asset(aid, str(check["path"]))
			return _from_result(cmd, res)
		_:
			return _fail(cmd, "Unknown automation command: %s" % cmd, 404)

func _wait_render_ready() -> void:
	if get_tree() == null:
		return
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

const MAX_HTTP_HEADER_BYTES := 65536
const MAX_HTTP_BODY_BYTES := 16777216

static func _find_header_end_bytes(buf: PackedByteArray) -> int:
	var n := buf.size()
	for i: int in range(0, n - 3):
		if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
			return i + 4
	return -1

func _read_http_request(peer: StreamPeerTCP) -> Dictionary:
	var raw := PackedByteArray()
	var started := Time.get_ticks_msec()
	var header_end := -1
	var content_length := 0

	while Time.get_ticks_msec() - started < 5000:
		peer.poll()
		var st := peer.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			break
		var avail := peer.get_available_bytes()
		if avail > 0:
			var chunk := peer.get_data(avail)
			if int(chunk[0]) == OK:
				raw.append_array(chunk[1] as PackedByteArray)
			if header_end == -1:
				if raw.has(0):
					return {"ok": false, "http_status": 400, "error": "Invalid binary bytes in HTTP headers"}
				header_end = _find_header_end_bytes(raw)
				if header_end == -1 and raw.size() > MAX_HTTP_HEADER_BYTES:
					return {"ok": false, "http_status": 400, "error": "HTTP headers exceed size limit"}
				if header_end != -1:
					var htxt := raw.slice(0, header_end - 4).get_string_from_utf8()
					for hl: String in htxt.split("\r\n"):
						var low := hl.to_lower()
						if low.begins_with("content-length:"):
							var cl_str := hl.substr(15).strip_edges()
							if not cl_str.is_valid_int():
								return {"ok": false, "http_status": 400, "error": "Invalid Content-Length header"}
							content_length = cl_str.to_int()
							if content_length < 0:
								return {"ok": false, "http_status": 400, "error": "Negative Content-Length is not allowed"}
							if content_length > MAX_HTTP_BODY_BYTES:
								return {"ok": false, "http_status": 413, "error": "HTTP body exceeds size limit"}
			if header_end != -1:
				if raw.size() > header_end + MAX_HTTP_BODY_BYTES:
					return {"ok": false, "http_status": 413, "error": "HTTP body exceeds size limit"}
				if raw.size() >= header_end + content_length:
					break
		await get_tree().process_frame

	if header_end == -1:
		return {"ok": false, "http_status": 400, "error": "Incomplete HTTP headers"}
	var header_txt := raw.slice(0, header_end - 4).get_string_from_utf8()
	var lines := header_txt.split("\r\n")
	if lines.is_empty():
		return {"ok": false, "http_status": 400, "error": "Empty HTTP request"}
	var req_parts := lines[0].split(" ")
	if req_parts.size() < 2:
		return {"ok": false, "http_status": 400, "error": "Malformed HTTP request line"}
	var headers := {}
	for i: int in range(1, lines.size()):
		var colon := lines[i].find(":")
		if colon > 0:
			headers[lines[i].substr(0, colon).strip_edges().to_lower()] = lines[i].substr(colon + 1).strip_edges()
	var body := ""
	if content_length > 0 and raw.size() > header_end:
		body = raw.slice(header_end, mini(raw.size(), header_end + content_length)).get_string_from_utf8()
	var full_path := req_parts[1]
	var qmark := full_path.find("?")
	if qmark != -1:
		full_path = full_path.substr(0, qmark)
	return {
		"ok": true,
		"method": req_parts[0],
		"path": full_path,
		"headers": headers,
		"body": body,
	}

func _write_http_json(peer: StreamPeerTCP, status: int, body_dict: Dictionary) -> void:
	var reason := "OK"
	match status:
		400: reason = "Bad Request"
		401: reason = "Unauthorized"
		403: reason = "Forbidden"
		404: reason = "Not Found"
		413: reason = "Payload Too Large"
		500: reason = "Internal Server Error"
	var json_bytes := JSON.stringify(body_dict).to_utf8_buffer()
	var head := "HTTP/1.1 %d %s\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
		status, reason, json_bytes.size(),
	]
	peer.put_data(head.to_utf8_buffer())
	peer.put_data(json_bytes)

static func _ok(cmd: String, state: String, data: Dictionary) -> Dictionary:
	return {"ok": true, "command": cmd, "state": state, "data": data, "error": null}

static func _fail(cmd: String, msg: String, http_status: int = 400) -> Dictionary:
	return {"ok": false, "command": cmd, "state": "failed", "data": {}, "error": msg, "http_status": http_status}

static func _from_result(cmd: String, res: Dictionary) -> Dictionary:
	if bool(res.get("ok", false)):
		return {"ok": true, "command": cmd, "state": str(res.get("state", "ready")), "data": res, "error": null}
	return {
		"ok": false,
		"command": cmd,
		"state": "failed",
		"data": res,
		"error": str(res.get("error", "Operation failed")),
		"http_status": 400,
	}
