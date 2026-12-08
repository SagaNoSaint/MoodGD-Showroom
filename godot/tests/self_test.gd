extends Node

const Fixtures = preload("res://tests/release_fixtures.gd")
var _fixture_dir: String
var _cases: Array[Dictionary] = []
var _rig_room: String = ""
var _harness_log: HarnessErrorLog = null

class HarnessErrorLog extends Logger:
	var hits: PackedStringArray = []
	var _mutex: Mutex = Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if not file.ends_with("tests/self_test.gd"):
			return
		_mutex.lock()
		hits.append("%s:%d %s %s %s" % [file, line, function, code, rationale])
		_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

func _check(name: String, cond: bool, detail: String = "") -> void:
	_cases.append({"name": name, "passed": cond, "detail": detail})

func run_all(backend: StudioBackend, shell: StudioShell, diag: DiagHarness) -> Dictionary:
	_cases.clear()
	if _harness_log == null:
		_harness_log = HarnessErrorLog.new()
		OS.add_logger(_harness_log)
	await get_tree().process_frame
	await get_tree().process_frame

	var assets_dir := StudioContracts.demo_directory()
	_check("locate_demo_assets", assets_dir != "", assets_dir)
	if assets_dir == "":
		return _build_report()
	_fixture_dir = backend.settings.data_dir.path_join("release_fixtures")
	Fixtures.build(_fixture_dir)
	_rig_room = assets_dir.get_base_dir().path_join("showrooms/25d_coastal_cliff.tscn")
	if diag.extra.has("selftest-case"):
		var inputs := {"backend":backend,"shell":shell,"assets_dir":assets_dir}
		for group: String in str(diag.extra["selftest-case"]).split(","):
			var method := "_test_" + group
			var found := false
			for info: Dictionary in get_script().get_script_method_list():
				if str(info.name) != method:
					continue
				found = true
				var args := []
				for param: Dictionary in info.args:
					args.append(inputs[param.name])
				await callv(method,args)
				break
			if not found:
				_check("unknown_selftest_case",false,group)
		return _build_report()

	await _test_modular_backend_standalone(assets_dir)
	await _test_all_single_tscn_assets(backend, assets_dir)
	await _test_casket_actions(backend, assets_dir)
	await _test_shader_inspector(backend, assets_dir)
	await _test_procedural_and_2d_and_embedded(backend, assets_dir)
	await _test_multifile_dir_and_zip_and_zipslip(backend, assets_dir)
	await _test_auto_bundle_loose_non_self_contained_tscn(backend, assets_dir)
	await _test_validation_and_broken_asset(backend, assets_dir)
	await _test_showrooms_and_asset_slot(backend, assets_dir)
	await _test_edge_cases_pixel_pass_rooms_panels_and_framing(backend, shell)
	await _test_export_preservation_and_automation_security(backend, assets_dir)
	await _test_http_tcp_server_auth(backend)
	await _test_frontend_deck_safety(shell, backend)
	await _test_rooms_settings_tab_and_pixel_pass(shell, backend, assets_dir)
	await _test_gltf_model_import(backend)
	await _test_glass_shell_and_docks(shell, backend, assets_dir)
	await _test_tool_rail_presets_and_library_picker(shell, backend, assets_dir)
	await _test_asset_edits_leave_room_still(backend, assets_dir)
	_test_windowed_mode_uses_own_frame(shell)
	await _test_preflight_probe_cache(backend)
	await _test_temporary_derived_files(backend, assets_dir)
	_test_orphan_thumbnails_and_presets()
	await _test_turntable(shell, backend, assets_dir)
	await _test_transparent_screenshot_and_clean_view(shell, backend, assets_dir)
	await _test_ab_wipe(shell, backend, assets_dir)
	await _test_style_lenses(shell, backend)
	await _test_room_camera_fade(backend, assets_dir)
	await _test_camera_wall_slide_and_noclip(shell, backend, assets_dir)
	_test_background_throttle()
	_test_scratch_dir_sweep()
	await _test_showroom_deduplication(backend, assets_dir)
	await _test_loading_circle_and_background_steps(shell, backend, assets_dir)

	return _build_report()

func _test_loading_circle_and_background_steps(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	var counter := {"n": 0}
	var tick := func() -> void: counter["n"] = int(counter["n"]) + 1
	get_tree().process_frame.connect(tick)
	var f0 := int(counter["n"])
	var slow: Variant = await ThreadJob.run(get_tree(), func() -> int:
		OS.delay_msec(400)
		return 42
	, "selftest_slow")
	var frames_slow := int(counter["n"]) - f0
	get_tree().process_frame.disconnect(tick)
	var job_ok := int(slow) == 42 and frames_slow >= 8 and not ThreadJob.busy()
	_check("thread_job_keeps_frames_moving", job_ok, "result=%s frames_during_400ms=%d" % [str(slow), frames_slow])

	backend.unload_asset()
	ThreadJob.history.clear()
	var loose := _fixture_dir.path_join("package/sample.tscn")
	var imp := await backend.import_asset_async(loose)
	var import_labels := ThreadJob.history.duplicate()
	var loading := shell._loading
	var saw_circle := {"v": false}
	var watch := func() -> void:
		if loading.is_showing() and loading.mouse_filter == Control.MOUSE_FILTER_STOP:
			saw_circle["v"] = true
	get_tree().process_frame.connect(watch)
	loading.begin("selftest")
	await get_tree().create_timer(LoadingCircle.SHOW_DELAY + 0.25).timeout
	var shown := loading.is_showing() and loading.mouse_filter == Control.MOUSE_FILTER_STOP and loading.get_index() > shell._top_bar.get_index() and loading.get_index() < shell._window_controls.get_index()
	var phase_text := (loading.find_child("LoadingPhase", true, false) as Label).text
	loading.end()
	var load_res := await backend.load_asset(str(imp.get("asset_id", "")))
	var clicks_free_after_load := loading.mouse_filter == Control.MOUSE_FILTER_IGNORE
	await get_tree().create_timer(LoadingCircle.FADE_TIME + 0.2).timeout
	await _frames(3)
	get_tree().process_frame.disconnect(watch)
	var load_labels := ThreadJob.history.duplicate()
	var gone := not loading.is_active() and not loading.visible and loading.mouse_filter == Control.MOUSE_FILTER_IGNORE
	var no_os_dialog := not ResourceLoader.exists("res://_studio/frontend/widgets/ImportProgress.cs")
	var threads_ok := bool(imp.get("ok", false)) and import_labels.has("import") and load_labels.has("parse") and bool(load_res.get("ok", false))
	_check("loading_circle_in_app_and_steps_run_in_background", threads_ok and shown and saw_circle["v"] and gone and no_os_dialog and phase_text != "" and clicks_free_after_load, "import=%s load=%s labels=%s shown=%s seen=%s gone=%s no_os_dialog=%s phase=%s clicks_free_after_load=%s" % [str(imp.get("ok", false)), str(load_res.get("ok", false)), str(load_labels), str(shown), str(saw_circle["v"]), str(gone), str(no_os_dialog), phase_text, str(clicks_free_after_load)])

	var chest := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	var order: Array = []
	var record := func(aid: String, _info: Dictionary) -> void: order.append(aid)
	backend.asset_loaded.connect(record)
	var first_id := str(imp.get("asset_id", ""))
	var second_id := str(chest.get("asset_id", ""))
	var cancelled := []
	var record_cancel := func(aid: String) -> void: cancelled.append(aid)
	backend.asset_loading_cancelled.connect(record_cancel)
	backend.reload_asset(first_id)
	var queued_busy := backend.is_busy()
	var second := await backend.load_asset(second_id, "", true)
	backend.asset_loaded.disconnect(record)
	backend.asset_loading_cancelled.disconnect(record_cancel)
	await get_tree().create_timer(LoadingCircle.FADE_TIME + 0.2).timeout
	await _frames(3)
	var queue_ok := queued_busy and bool(second.get("ok", false)) and cancelled == [first_id] and order == [second_id] and backend.active_asset_id == second_id and not backend.is_busy() and not loading.is_active()
	_check("latest_load_cancels_reload_and_releases_circle", queue_ok, "cancelled=%s loaded=%s active=%s circle=%s" % [str(cancelled), str(order), backend.active_asset_id, str(loading.is_active())])
	backend.unload_asset()

func _frames(n: int) -> void:
	for _i: int in n:
		await get_tree().process_frame

func _test_tool_rail_presets_and_library_picker(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	shell.set_open_panels(PackedStringArray(["left", "right", "bottom"]))
	await _frames(3)

	var rail := shell._viewport_panel.get_tool_rail()
	var rail_buttons := rail.find_children("*", "Button", true, false)
	var icon_only := rail_buttons.size() >= 12
	for b: Node in rail_buttons:
		var btn := b as Button
		icon_only = icon_only and btn.text == "" and btn.tooltip_text != "" and btn.get_child_count() > 0 and btn.get_child(0) is GlyphIcon
	var rail_in_dock := shell._dock_left.is_ancestor_of(rail) and absf(shell._dock_left.size.x - StudioShell.RAIL_W) < 0.5
	var no_cam_in_rail := rail.find_child("CameraPreset*", true, false) == null and rail.find_child("Projection*", true, false) == null and rail.find_child("ShotButton", true, false) == null
	_check("left_dock_is_icon_tool_rail", icon_only and rail_in_dock and no_cam_in_rail, "buttons=%d icon_only=%s in_dock=%s no_camera_buttons=%s" % [rail_buttons.size(), str(icon_only), str(rail_in_dock), str(no_cam_in_rail)])

	shell._inspector_panel.open_tab("transform")
	await _frames(1)
	var iso_btn := shell._inspector_panel.find_child("CameraPresetIsometric", true, false) as Button
	var std_btn := shell._inspector_panel.find_child("CameraPresetStandard", true, false) as Button
	var cam_card_ok := iso_btn != null and std_btn != null and iso_btn.text == "Isometric" and std_btn.text == "Standard" and iso_btn.toggle_mode and iso_btn.is_visible_in_tree()
	_check("camera_presets_are_text_buttons_in_settings", cam_card_ok, "iso=%s std=%s" % [str(iso_btn), str(std_btn)])
	iso_btn.button_pressed = true
	await _frames(2)
	var st := backend.stage.get_camera_state()
	var yaw_q := fposmod(float(st["yaw_deg"]) - 45.0, 90.0)
	var iso_ok := bool(st["orthographic"]) and str(st["preset"]) == "isometric" and absf(float(st["pitch_deg"]) - 30.0) < 0.01 and minf(yaw_q, 90.0 - yaw_q) < 0.01 and iso_btn.button_pressed
	var yaw_before := float(st["yaw_deg"])
	backend.stage.orbit_delta(40.0, 0.0)
	backend.stage.orbit_delta(40.0, 60.0)
	await get_tree().create_timer(0.4).timeout
	var st2 := backend.stage.get_camera_state()
	var turned := absf(absf(float(st2["yaw_deg"]) - yaw_before) - 90.0) < 0.01 and absf(float(st2["pitch_deg"]) - 30.0) < 0.01 and str(st2["preset"]) == "isometric"
	var vp := Vector2(backend.stage.get_viewport_node().size)
	var cam := backend.stage.get_viewport_node().get_camera_3d()
	var box := backend.stage._framing_aabb
	var all_in := true
	for i: int in 8:
		var p := cam.unproject_position(box.get_endpoint(i))
		all_in = all_in and Rect2(Vector2.ZERO, vp).has_point(p)
	_check("isometric_preset_is_2to1_ortho_framed_and_turns_in_quarters", iso_ok and turned and all_in, "state=%s turned=%s yaw %.1f->%.1f in_view=%s" % [str(iso_ok), str(turned), yaw_before, float(st2["yaw_deg"]), str(all_in)])

	backend.set_showroom(_rig_room)
	await _frames(3)
	var room := backend.stage.get_showroom_instance()
	var bend_off := room != null and not bool(room.get("bend_enabled")) and backend.stage.is_isometric_view()
	std_btn.pressed.emit()
	await _frames(2)
	var st3 := backend.stage.get_camera_state()
	var bend_back := room != null and bool(room.get("bend_enabled"))
	var std_ok := not bool(st3["orthographic"]) and str(st3["preset"]) == "free" and not iso_btn.button_pressed
	_check("iso_turns_room_bend_off_and_standard_restores_it", bend_off and bend_back and std_ok, "bend_off=%s bend_back=%s std=%s" % [str(bend_off), str(bend_back), str(std_ok)])
	backend.set_showroom("none")
	await _frames(2)

	var chip := shell._asset_picker.chip
	var bottom_rect := shell._dock_bottom.get_global_rect()
	var chip_in_bottom := shell._dock_bottom.is_ancestor_of(chip)
	chip.button_pressed = true
	await _frames(2)
	var pop := shell._library_popover
	var rows := shell._library_panel.find_children("LibraryRow_*", "PanelContainer", true, false)
	var picture_paths := PackedStringArray()
	for pn: Node in shell._library_panel.find_children("*", "TextureRect", true, false) + shell._asset_picker.find_children("*", "TextureRect", true, false):
		if pn.get_parent().get_children(false).has(pn):
			picture_paths.append(str(shell.get_path_to(pn)))
	var pictures := picture_paths.size()
	var paths_ok := rows.size() == backend.list_assets({}).size() and rows.size() > 0
	for r: Node in rows:
		var aid_r := str(r.name).trim_prefix("LibraryRow_")
		var path_lbl := r.find_child("AssetPath", true, false) as Label
		var src := StudioBackend.original_source_of(backend.get_asset_entry(aid_r))
		paths_ok = paths_ok and path_lbl != null and path_lbl.visible and not src.is_empty() and path_lbl.text == src.replace("/", "\\") and src.is_absolute_path() and r.tooltip_text == path_lbl.text
	var pop_ok := pop.visible and pop.get_global_rect().end.y <= bottom_rect.position.y + 0.5 and pop.get_global_rect().size.x >= StudioShell.POPOVER_MIN_W - 0.5 and paths_ok and pictures == 0 and pop.is_ancestor_of(shell._library_panel)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	shell.get_viewport().push_input(esc)
	await _frames(1)
	var esc_closed := not pop.visible and not chip.button_pressed
	chip.button_pressed = true
	await _frames(1)
	var reopened := pop.visible
	shell._library_panel.asset_selected.emit(backend.active_asset_id)
	await _frames(2)
	var pick_closed := not pop.visible and shell._asset_picker._name_lbl.text != "" and shell._asset_picker._name_lbl.text != "Library"
	_check("bottom_library_chip_opens_path_list_without_thumbnails", chip_in_bottom and pop_ok and esc_closed and reopened and pick_closed, "chip_in_bottom=%s pop=%s rows=%d pictures=%d %s paths=%s esc=%s reopen=%s pick=%s name=%s" % [str(chip_in_bottom), str(pop_ok), rows.size(), pictures, str(picture_paths), str(paths_ok), str(esc_closed), str(reopened), str(pick_closed), shell._asset_picker._name_lbl.text])

	var light_btn := shell._viewport_panel.get_light_button()
	light_btn.button_pressed = true
	await _frames(2)
	var fly := shell._light_flyout
	var fly_ok := fly.visible and fly.get_global_rect().position.x >= shell._dock_left.get_global_rect().end.x and fly.find_children("*", "HSlider", true, false).size() == 4
	light_btn.button_pressed = false
	await _frames(1)
	_check("light_flyout_opens_beside_rail", fly_ok and not fly.visible, "visible_after_off=%s ok=%s" % [str(fly.visible), str(fly_ok)])
	backend.unload_asset()

func _room_pose(room: Node) -> Array:
	var pose: Array = []
	for key: String in ["_lamp", "_set", "_head", "_bounce", "_backdrop_mount", "_key_sun"]:
		var n := room.get(key) as Node3D if key in room else null
		if n != null:
			pose.append(n.global_transform)
	if "ground_height" in room:
		pose.append(float(room.get("ground_height")))
	return pose

func _test_asset_edits_leave_room_still(backend: StudioBackend, assets_dir: String) -> void:
	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	var report := ""
	var ok := true
	for room_id: String in ["warehouse", _rig_room]:
		backend.set_showroom(room_id)
		await _frames(3)
		var room := backend.stage.get_showroom_instance()
		var before := _room_pose(room)
		backend.set_asset_transform({"position": Vector3(1.6, 0.8, -1.2), "rotation_degrees": Vector3(0.0, 70.0, 0.0), "uniform_scale": 1.7})
		backend.drop_asset_to_floor()
		backend.center_asset_xz()
		backend.frame_camera(".")
		await _frames(2)
		var moved := _room_pose(room)
		var asset_moved := not backend.stage._asset_transform_3d.transform.is_equal_approx(Transform3D.IDENTITY)
		var same := before.size() >= 3 and before == moved
		ok = ok and same and asset_moved
		report += "%s still=%s parts=%d asset_moved=%s; " % [room_id.get_file(), str(same), before.size(), str(asset_moved)]
		if not same:
			report += "before=%s after=%s; " % [var_to_str(before), var_to_str(moved)]
		backend.reset_asset_transform()
		await _frames(1)
	backend.set_showroom("none")
	backend.unload_asset()
	_check("asset_edits_leave_room_lamp_set_and_ground_still", ok, report)

	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	backend.set_showroom("warehouse")
	backend.frame_camera(".")
	await _frames(2)
	var cam := backend.stage.get_viewport_node().get_camera_3d()
	var dof_report := ""
	var dof_ok := true
	for step: int in 3:
		var attrs := cam.attributes as CameraAttributesPractical
		var target: Vector3 = StudioContracts.json_to_variant(backend.stage.get_camera_state()["target"], TYPE_VECTOR3)
		var depth := (target - cam.global_position).dot(-cam.global_basis.z)
		var behind := attrs.dof_blur_far_distance - depth if attrs != null else -1.0
		dof_ok = dof_ok and attrs != null and attrs.dof_blur_far_enabled and behind > 0.5
		dof_report += "depth %.2f blur_from %.2f; " % [depth, attrs.dof_blur_far_distance if attrs != null else -1.0]
		backend.stage.zoom_step(0.5)
		await _frames(2)
	backend.set_showroom("none")
	backend.unload_asset()
	_check("warehouse_blur_starts_behind_asset_at_any_zoom", dof_ok, dof_report)

func _test_windowed_mode_uses_own_frame(shell: StudioShell) -> void:
	shell._last_window_full = -1
	shell._sync_window_mode_glyph()
	var mode := DisplayServer.window_get_mode()
	var is_full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	var grips := shell._window_grips
	var band := shell._viewport_panel.window_drag_band
	var band_ok := band == (0.0 if is_full else WindowGrips.DRAG_BAND_H) and band < StudioShell.DOCK_TOP
	var order_ok := grips.get_index() < shell._top_bar.get_index() and grips.get_index() < shell._window_controls.get_index()
	var grip_count := grips.find_children("ResizeGrip_*", "Control", false, false).size()
	var project_borderless := bool(ProjectSettings.get_setting("display/window/size/borderless", false))
	var shown_when_windowed := grips.visible == (not is_full)
	_check("windowed_mode_uses_own_frame_no_os_title_bar", project_borderless and shown_when_windowed and order_ok and band_ok and grip_count == 8, "borderless=%s full=%s grips_visible=%s order=%s band=%.0f grips=%d" % [str(project_borderless), str(is_full), str(grips.visible), str(order_ok), band, grip_count])

func _probe_runs(backend: StudioBackend) -> int:
	var n := 0
	for f: String in DirAccess.get_files_at(backend.settings.data_dir.path_join("logs")):
		if f.begins_with("probe_") and f.ends_with(".log"):
			n += 1
	return n

func _test_preflight_probe_cache(backend: StudioBackend) -> void:
	var dir := OS.get_user_data_dir().path_join("_tmp_probe_cache_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var scene := dir.path_join("probe_cache_prop.tscn")
	var body := "[gd_scene load_steps=2 format=3]\n\n[sub_resource type=\"GDScript\" id=\"S\"]\nscript/source = \"extends Node3D\nvar tag := %d\n\"\n\n[node name=\"ProbeCacheProp\" type=\"Node3D\"]\nscript = SubResource(\"S\")\n"
	var f := FileAccess.open(scene, FileAccess.WRITE)
	f.store_string(body % 1)
	f.close()
	var auto_reload: bool = backend.settings.get_value("auto_reload_on_change", true)
	backend.settings.set_value("auto_reload_on_change", false)
	var imp := backend.import_asset(scene)
	var aid := str(imp.get("asset_id", ""))
	var runs0 := _probe_runs(backend)
	var t_first := Time.get_ticks_msec()
	var first := await backend.load_asset(aid, "", false)
	var first_ms := Time.get_ticks_msec() - t_first
	var runs1 := _probe_runs(backend)
	var t0 := Time.get_ticks_msec()
	var second := await backend.load_asset(aid, "", false)
	var second_ms := Time.get_ticks_msec() - t0
	var runs2 := _probe_runs(backend)
	f = FileAccess.open(scene, FileAccess.WRITE)
	f.store_string(body % 2)
	f.close()
	var third := await backend.load_asset(aid, "", false)
	var runs3 := _probe_runs(backend)
	var ok := bool(first.get("ok", false)) and bool(second.get("ok", false)) and bool(third.get("ok", false)) and runs1 == runs0 + 1 and runs2 == runs1 and runs3 == runs2 + 1
	_check("preflight_probe_runs_once_per_content", ok, "probe runs %d->%d->%d->%d, probed load %d ms, cached load %d ms" % [runs0, runs1, runs2, runs3, first_ms, second_ms])
	backend.settings.set_value("auto_reload_on_change", auto_reload)
	backend.unload_asset()
	backend.remove_asset(aid)
	PreviewProcessManager._remove_dir_recursive(dir)

func _copy_tree(src: String, dst: String) -> void:
	var root := StudioContracts.normalize_path(src).trim_suffix("/") + "/"
	for fp: String in StudioContracts.collect_files_recursive(src):
		var rel := StudioContracts.normalize_path(fp).trim_prefix(root)
		DirAccess.make_dir_recursive_absolute(dst.path_join(rel).get_base_dir())
		LibraryManager._copy_file_exact(fp, dst.path_join(rel))

func _test_temporary_derived_files(backend: StudioBackend, assets_dir: String) -> void:
	var dir := OS.get_user_data_dir().path_join("_tmp_derived_%d" % OS.get_process_id())
	PreviewProcessManager._remove_dir_recursive(dir)
	_copy_tree(_fixture_dir.path_join("package"), dir.path_join("lantern_src"))
	var auto_reload: bool = backend.settings.get_value("auto_reload_on_change", true)
	backend.settings.set_value("auto_reload_on_change", false)
	var original := dir.path_join("lantern_src/sample.tscn")
	var imp := backend.import_asset(original)
	var aid := str(imp.get("asset_id", ""))
	backend.set_user_tags(aid, ["keep-me"])
	var temp := StudioContracts.normalize_path(backend.settings.temp_dir)
	var entry := backend.get_asset_entry(aid)
	var in_temp := str(entry.get("source_path", "")).begins_with(temp) and str(entry.get("entry_scene_path", "")).begins_with(temp)
	var no_legacy := not DirAccess.dir_exists_absolute(backend.settings.data_dir.path_join("workspaces")) and not DirAccess.dir_exists_absolute(backend.settings.data_dir.path_join("bundled_zips"))
	var runs0 := _probe_runs(backend)
	var first := await backend.load_asset(aid, "", false)
	var runs1 := _probe_runs(backend)
	var second := await backend.load_asset(aid, "", false)
	var runs2 := _probe_runs(backend)
	var reused_same := bool(backend._active_prepared.get("reused_session_build", false))
	var lantern_gd := ""
	for fp: String in StudioContracts.collect_files_recursive(dir.path_join("lantern_src")):
		if fp.get_extension() == "gd":
			lantern_gd = fp
			break
	var gd_text := FileAccess.get_file_as_string(lantern_gd)
	var gdf := FileAccess.open(lantern_gd, FileAccess.WRITE)
	gdf.store_string(gd_text + "\n")
	gdf.close()
	await backend.reload_asset(aid)
	var rebuilt_on_edit := not bool(backend._active_prepared.get("reused_session_build", true)) and backend.stage.get_active_instance() != null
	gdf = FileAccess.open(lantern_gd, FileAccess.WRITE)
	gdf.store_string(gd_text)
	gdf.close()
	await backend.reload_asset(aid)
	var runs_edit := _probe_runs(backend)
	var rev_before := int(backend.get_asset_entry(aid).get("revision", 0))
	backend.unload_asset()
	PreviewProcessManager._remove_dir_recursive(StudioContracts.normalize_path(str(backend.get_asset_entry(aid).get("source_path", ""))).get_base_dir())
	PreviewProcessManager._remove_dir_recursive(backend.library.workspace_dir_for(aid).path_join("extracted"))
	var rebuilt := await backend.load_asset(aid, "", false)
	var runs3 := _probe_runs(backend)
	var after := backend.get_asset_entry(aid)
	var same_entry := (after.get("user_tags", []) as Array).has("keep-me") and int(after.get("revision", 0)) == rev_before and backend.list_assets({}).filter(func(e: Dictionary) -> bool: return str(e.get("original_scene_path", "")) == original).size() == 1
	backend.unload_asset()
	PreviewProcessManager._remove_dir_recursive(dir.path_join("lantern_src"))
	PreviewProcessManager._remove_dir_recursive(backend.library.workspace_dir_for(aid).path_join("extracted"))
	var gone := await backend.load_asset(aid, "", false)
	var gone_clean := not bool(gone.get("ok", true)) and str(gone.get("error", "")).contains("is gone")
	var probe_ok := runs1 == runs0 + 1 and runs2 == runs1 and runs_edit == runs2 + 1 and runs3 == runs_edit
	var loads_ok := bool(first.get("ok", false)) and bool(second.get("ok", false)) and bool(rebuilt.get("ok", false))
	_check("derived_files_are_temporary_and_rebuilt_from_original", in_temp and no_legacy and loads_ok and same_entry and gone_clean, "in_temp=%s no_legacy=%s loads=%s same_entry=%s gone=%s (%s)" % [str(in_temp), str(no_legacy), str(loads_ok), str(same_entry), str(gone_clean), str(gone.get("error", ""))])
	_check("bundled_package_probed_once_across_rebuilds", probe_ok, "probe runs %d->%d->%d->%d->%d (open, same, edit+revert, rebuild)" % [runs0, runs1, runs2, runs_edit, runs3])
	_check("session_build_reused_for_same_content_rebuilt_after_edit", reused_same and rebuilt_on_edit, "reused_same=%s rebuilt_on_edit=%s" % [str(reused_same), str(rebuilt_on_edit)])
	backend.settings.set_value("auto_reload_on_change", auto_reload)
	backend.remove_asset(aid)
	PreviewProcessManager._remove_dir_recursive(dir)

func _write_file(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _test_orphan_thumbnails_and_presets() -> void:
	var dir := OS.get_user_data_dir().path_join("_tmp_orphans_%d" % OS.get_process_id())
	PreviewProcessManager._remove_dir_recursive(dir)
	for sub: String in ["good", "corrupt"]:
		var d := dir.path_join(sub)
		_write_file(d.path_join("presets/kept.json"), "{}")
		_write_file(d.path_join("presets/gone.json"), "{}")
		_write_file(d.path_join("library.json"), "{\"assets\": {\"kept\": {\"id\": \"kept\"}}}" if sub == "good" else "{not json")
	var good := LibraryManager.new(SettingsStore.new(dir.path_join("good"), false))
	var good_ok := FileAccess.file_exists(dir.path_join("good/presets/kept.json")) and not FileAccess.file_exists(dir.path_join("good/presets/gone.json"))
	LibraryManager.new(SettingsStore.new(dir.path_join("corrupt"), false))
	var corrupt_kept := FileAccess.file_exists(dir.path_join("corrupt/presets/gone.json")) and FileAccess.file_exists(dir.path_join("corrupt/presets/kept.json"))
	good.remove_asset("kept")
	var removed_clean := not FileAccess.file_exists(dir.path_join("good/presets/kept.json"))
	_check("orphan_presets_pruned_never_on_corrupt_library", good_ok and corrupt_kept and removed_clean, "good=%s corrupt_kept=%s removed_clean=%s" % [str(good_ok), str(corrupt_kept), str(removed_clean)])

	var old := dir.path_join("old")
	_write_file(old.path_join("thumbnails/kept.png"), "x")
	_write_file(old.path_join("library.json"), "{\"assets\": {\"kept\": {\"id\": \"kept\", \"thumbnail_path\": \"x.png\", \"has_thumbnail\": true}}}")
	StudioBackend.remove_legacy_dirs(old)
	var old_settings := SettingsStore.new(old, false)
	var old_lib := LibraryManager.new(old_settings)
	var e := old_lib.get_entry("kept")
	var listed := old_lib.query_assets({})
	var keys_gone := not e.is_empty() and not e.has("thumbnail_path") and not e.has("has_thumbnail") and listed.size() == 1 and not (listed[0] as Dictionary).has("thumbnail_path")
	var folder_gone := not DirAccess.dir_exists_absolute(old.path_join("thumbnails"))
	_check("no_thumbnails_old_folder_and_entry_keys_removed", keys_gone and folder_gone, "keys_gone=%s folder_gone=%s entry=%s" % [str(keys_gone), str(folder_gone), str(e)])
	PreviewProcessManager._remove_dir_recursive(dir)

func _test_turntable(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	var dir := OS.get_user_data_dir().path_join("_tmp_turntable_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	backend.unload_asset()
	await _frames(2)
	var tt_btn := shell._viewport_panel.get_turntable_button()
	var light_btn := shell._viewport_panel.get_light_button()
	tt_btn.button_pressed = true
	await _frames(2)
	var fly := shell._turntable_flyout
	var record := fly.find_child("TurntableRecordButton", true, false) as Button
	var no_asset_disabled := record.disabled
	var beside_rail := fly.visible and fly.get_global_rect().position.x >= shell._dock_left.get_global_rect().end.x
	(fly.find_child("TurntableFormat_sheet", true, false) as Button).pressed.emit()
	var sheet_labels := (fly.find_child("TurntableLength_0", true, false) as Button).text == "8 dir" and fly.selected_frames() == 16
	(fly.find_child("TurntableFormat_gif", true, false) as Button).pressed.emit()
	light_btn.button_pressed = true
	await _frames(2)
	var exclusive := light_btn.button_pressed and not tt_btn.button_pressed and not fly.visible
	light_btn.button_pressed = false
	_check("turntable_flyout_beside_rail_exclusive_with_light", no_asset_disabled and beside_rail and sheet_labels and exclusive, "disabled_without_asset=%s beside=%s sheet_labels=%s exclusive=%s" % [str(no_asset_disabled), str(beside_rail), str(sheet_labels), str(exclusive)])

	var imp := backend.import_asset(assets_dir.path_join("retro_parking_tower.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	await _frames(3)
	backend.set_asset_transform({"position": Vector3(0.4, 0.0, -0.3), "rotation_degrees": Vector3(0.0, 20.0, 0.0)})
	var before := backend.get_asset_transform()
	var center0 := backend.stage.framing_center()
	var base_pos: Vector3 = StudioContracts.json_to_variant(before["position"], TYPE_VECTOR3)
	var base_rot: Vector3 = StudioContracts.json_to_variant(before["rotation_degrees"], TYPE_VECTOR3)
	var wrapper := backend.stage._asset_transform_3d
	var local_pivot := wrapper.transform.affine_inverse() * center0
	backend.set_asset_transform({"rotation_degrees": base_rot + Vector3(0, 137.0, 0), "position": TurntableService.spin_position(base_pos, center0, 137.0)})
	var moved_pivot := wrapper.transform * local_pivot
	var pivot_ok := moved_pivot.distance_to(center0) < 0.001
	backend.set_asset_transform({"rotation_degrees": base_rot, "position": base_pos})
	_check("turntable_spins_about_asset_centre", pivot_ok, "pivot %s -> %s" % [str(center0), str(moved_pivot)])

	var sheet_path := dir.path_join("sheet.png")
	var ui_before := bool(backend.stage.get_environment_state().get("show_scene_ui", true))
	var res := await backend.capture_turntable(sheet_path, {"format": "sheet", "frames": 8})
	var sheet := Image.load_from_file(sheet_path) if FileAccess.file_exists(sheet_path) else null
	var cell: Array = res.get("cell", [0, 0])
	var after := backend.get_asset_transform()
	var pos_back := (StudioContracts.json_to_variant(after["position"], TYPE_VECTOR3) as Vector3).distance_to(base_pos) < 0.0005
	var rot_back := (StudioContracts.json_to_variant(after["rotation_degrees"], TYPE_VECTOR3) as Vector3).distance_to(base_rot) < 0.01
	var pause_back := not bool(backend.stage.get_simulation_state()["paused"])
	var ui_back := bool(backend.stage.get_environment_state().get("show_scene_ui", true)) == ui_before
	var restored := pos_back and rot_back and pause_back and ui_back and not backend.is_turntable_running()
	var sheet_ok := bool(res.get("ok", false)) and sheet != null and sheet.get_width() == int(cell[0]) * 8 and sheet.get_height() == int(cell[1]) and int(cell[1]) == TurntableService.SHEET_CELL_HEIGHT
	_check("turntable_sprite_sheet_written_and_state_restored", sheet_ok and restored, "sheet=%s pos=%s rot=%s pause=%s ui=%s res=%s" % [str(sheet_ok), str(pos_back), str(rot_back), str(pause_back), str(ui_back), str(res)])

	var gif_path := dir.path_join("spin_builtin.gif")
	var gif := await backend.capture_turntable(gif_path, {"format": "gif", "frames": 8})
	var gif_bytes := FileAccess.get_file_as_bytes(gif_path) if FileAccess.file_exists(gif_path) else PackedByteArray()
	var gif_head := gif_bytes.slice(0, 6).get_string_from_ascii() if gif_bytes.size() >= 16 else ""
	var has_netscape := gif_bytes.size() >= 795 and gif_bytes.slice(784, 795).get_string_from_ascii() == "NETSCAPE2.0"
	var gif_trailer := gif_bytes.size() > 0 and gif_bytes[gif_bytes.size() - 1] == 0x3b
	var gif_btn_enabled := not (fly.find_child("TurntableFormat_gif", true, false) as Button).disabled
	var gif_ok := bool(gif.get("ok", false)) and str(gif.get("encoder", "")) == "builtin" and gif_head == "GIF89a" and has_netscape and gif_trailer and gif_btn_enabled
	_check("turntable_zero_dep_builtin_gif", gif_ok, "ok=%s enc=%s head=%s loop=%s end=%s bytes=%d btn=%s err=%s" % [str(gif.get("ok", false)), str(gif.get("encoder", "")), gif_head, str(has_netscape), str(gif_trailer), gif_bytes.size(), str(gif_btn_enabled), str(gif.get("error", ""))])

	if TurntableService.find_ffmpeg() != "":
		var mp4 := await backend.capture_turntable(dir.path_join("spin.mp4"), {"format": "mp4", "frames": 12})
		var mp4_ok := bool(mp4.get("ok", false)) and FileAccess.file_exists(dir.path_join("spin.mp4"))
		_check("turntable_mp4_via_ffmpeg", mp4_ok, "mp4=%s" % str(mp4.get("error", "ok")))
	else:
		_check("turntable_mp4_via_ffmpeg", (fly.find_child("TurntableFormat_mp4", true, false) as Button).disabled, "no ffmpeg: MP4 must be disabled")

	var spin_opt := shell._dock_bottom.find_child("TurntableSpinOption", true, false) as OptionButton
	var spin_items := PackedStringArray()
	for i_s: int in spin_opt.item_count:
		spin_items.append(spin_opt.get_item_text(i_s))
	var spin_menu_ok := spin_items == PackedStringArray(["Spin: OFF", "Spin: Slow", "Spin: Normal", "Spin: Fast"]) and spin_opt.selected == 0
	var yaw_start := float((StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3) as Vector3).y)
	spin_opt.select(2)
	spin_opt.item_selected.emit(2)
	await get_tree().create_timer(0.25).timeout
	await _frames(2)
	var yaw_normal := float((StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3) as Vector3).y)
	spin_opt.select(3)
	spin_opt.item_selected.emit(3)
	await get_tree().create_timer(0.25).timeout
	await _frames(2)
	var yaw_fast := float((StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3) as Vector3).y)
	var spin_speed := str(backend.get_turntable_spin().get("speed", ""))
	spin_opt.select(0)
	spin_opt.item_selected.emit(0)
	await _frames(3)
	backend.set_turntable_spin({"enabled": true, "speed": "slow"})
	await _frames(1)
	spin_menu_ok = spin_menu_ok and spin_opt.get_item_text(spin_opt.selected) == "Spin: Slow"
	backend.set_turntable_spin({"enabled": false})
	await _frames(1)
	spin_menu_ok = spin_menu_ok and spin_opt.selected == 0
	var yaw_stopped_a := float((StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3) as Vector3).y)
	await get_tree().create_timer(0.15).timeout
	await _frames(2)
	var yaw_stopped_b := float((StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3) as Vector3).y)
	var spin_moved := absf(wrapf(yaw_normal - yaw_start, -180.0, 180.0)) > 2.0 and absf(wrapf(yaw_fast - yaw_normal, -180.0, 180.0)) > 5.0
	var spin_stopped := absf(wrapf(yaw_stopped_b - yaw_stopped_a, -180.0, 180.0)) < 0.05 and not bool(backend.get_turntable_spin().get("enabled", true))
	_check("turntable_live_spin_and_speeds", spin_moved and spin_stopped and spin_speed == "fast" and spin_menu_ok, "yaw %.1f->%.1f->%.1f stopped=%.1f/%.1f speed=%s menu=%s %s" % [yaw_start, yaw_normal, yaw_fast, yaw_stopped_a, yaw_stopped_b, spin_speed, str(spin_menu_ok), str(spin_items)])
	backend.set_asset_transform({"rotation_degrees": base_rot, "position": base_pos})

	var saw_unpaused := {"ok": true, "checked": 0}
	var check_unpaused := func(_done: int, _total: int) -> void:
		saw_unpaused["checked"] = int(saw_unpaused["checked"]) + 1
		if bool(backend.stage.get_simulation_state().get("paused", true)):
			saw_unpaused["ok"] = false
	backend.turntable_progress.connect(check_unpaused)
	var anim_gif_path := dir.path_join("animated_spin.gif")
	var anim_gif := await backend.capture_turntable(anim_gif_path, {"format": "gif", "frames": 8, "fps": 24, "spin": true, "keep_motion": true})
	backend.turntable_progress.disconnect(check_unpaused)
	var anim_spin_ok := bool(anim_gif.get("ok", false)) and bool(anim_gif.get("keep_motion", false)) and bool(saw_unpaused["ok"]) and int(saw_unpaused["checked"]) == 8 and int(anim_gif.get("capture_ms", 0)) >= 200 and FileAccess.file_exists(anim_gif_path)

	var rot_stationary := {"ok": true, "checked": 0}
	var check_stationary := func(_done: int, _total: int) -> void:
		rot_stationary["checked"] = int(rot_stationary["checked"]) + 1
		var cur_r: Vector3 = StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3)
		if cur_r.distance_to(base_rot) > 0.05 or bool(backend.stage.get_simulation_state().get("paused", true)):
			rot_stationary["ok"] = false
	backend.turntable_progress.connect(check_stationary)
	var loop_gif_path := dir.path_join("stationary_loop.gif")
	var loop_gif := await backend.capture_turntable(loop_gif_path, {"format": "gif", "frames": 6, "fps": 24, "spin": false, "keep_motion": true})
	backend.turntable_progress.disconnect(check_stationary)
	var stationary_ok := bool(loop_gif.get("ok", false)) and not bool(loop_gif.get("spin", true)) and bool(rot_stationary["ok"]) and int(rot_stationary["checked"]) == 6 and FileAccess.file_exists(loop_gif_path)
	_check("turntable_animated_loop_keeps_motion_and_stationary_mode", anim_spin_ok and stationary_ok, "anim_spin=%s(%dms) stationary=%s(%s)" % [str(anim_spin_ok), int(anim_gif.get("capture_ms", 0)), str(stationary_ok), str(loop_gif.get("error", "ok"))])

	var cancel_path := dir.path_join("cancel.gif")
	var cancel_once := func(done: int, _total: int) -> void:
		if done == 3:
			backend.cancel_turntable()
	backend.turntable_progress.connect(cancel_once)
	var cres := await backend.capture_turntable(cancel_path, {"format": "gif", "frames": 48})
	backend.turntable_progress.disconnect(cancel_once)
	var after_cancel := backend.get_asset_transform()
	var cancel_ok := bool(cres.get("cancelled", false)) and not FileAccess.file_exists(cancel_path) and (StudioContracts.json_to_variant(after_cancel["position"], TYPE_VECTOR3) as Vector3).distance_to(base_pos) < 0.0005
	_check("turntable_cancel_leaves_no_file_and_restores", cancel_ok, "res=%s file=%s" % [str(cres), str(FileAccess.file_exists(cancel_path))])
	tt_btn.button_pressed = false
	backend.set_turntable_spin({"enabled": false, "speed": "normal"})
	backend.reset_asset_transform()
	backend.unload_asset()
	PreviewProcessManager._remove_dir_recursive(dir)

func _test_transparent_screenshot_and_clean_view(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	var dir := OS.get_user_data_dir().path_join("_tmp_shot_clean_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	backend.set_showroom("none")
	shell.set_open_panels(PackedStringArray(["left", "right", "bottom"]))
	await _frames(4)

	var rail := shell._viewport_panel.get_tool_rail()
	var light_btn := shell._viewport_panel.get_light_button()
	var no_shot_in_rail := rail.find_child("ShotButton", true, false) == null
	var no_tbg_in_bottom := shell._dock_bottom.find_child("TransparentBgToggle", true, false) == null
	var snap_btn := shell._dock_bottom.find_child("SnapshotModeButton", true, false) as Button
	var snap_lbl := snap_btn.find_child("SnapshotModeLabel", true, false) as Label if snap_btn != null else null
	var snap_line := snap_btn.find_child("SnapshotModeLine", true, false) as ColorRect if snap_btn != null else null
	var snap_icon := snap_btn.find_child("SnapshotModeIcon", true, false) as GlyphIcon if snap_btn != null else null
	var bottom_snap_ok := no_shot_in_rail and no_tbg_in_bottom and snap_btn != null and shell._dock_bottom.is_ancestor_of(snap_btn) and snap_lbl != null and snap_lbl.text == "Snapshot Mode" and snap_line != null and snap_line.custom_minimum_size.y > snap_line.custom_minimum_size.x and snap_icon != null and snap_icon.kind == "shot"

	light_btn.button_pressed = true
	await _frames(2)
	snap_btn.pressed.emit()
	await _frames(3)

	var ov := shell._snapshot_overlay
	var hud_hidden_in_snap := shell.is_snapshot_mode() and ov != null and ov.visible and not shell._top_bar.visible and not shell._window_controls.visible and not shell._dock_left.visible and not shell._dock_right.visible and not shell._dock_bottom.visible and not shell._fps_layer.visible and not shell._screen_frame.visible and not shell._light_flyout.visible
	var tgl := ov.find_child("TransparentBgToggle", true, false) as Button if ov != null else null
	var back_btn := ov.find_child("SnapshotBackButton", true, false) as Button if ov != null else null
	var shutter_btn := ov.find_child("SnapshotShutterButton", true, false) as Button if ov != null else null
	var r16_9 := ov.find_child("SnapshotRatio_16_9", true, false) as Button if ov != null else null
	var r16_10 := ov.find_child("SnapshotRatio_16_10", true, false) as Button if ov != null else null
	var r5_4 := ov.find_child("SnapshotRatio_5_4", true, false) as Button if ov != null else null
	var r4_5 := ov.find_child("SnapshotRatio_4_5", true, false) as Button if ov != null else null
	var r1_1 := ov.find_child("SnapshotRatio_1_1", true, false) as Button if ov != null else null
	var snap_controls_ok := tgl != null and tgl.text == "Transparent Background" and tgl.is_visible_in_tree() and back_btn != null and back_btn.text == "Back" and shutter_btn != null and r16_9 != null and r16_10 != null and r5_4 != null and r4_5 != null and r1_1 != null

	r4_5.pressed.emit()
	await _frames(2)
	var rect_45 := ov.get_crop_rect()
	var aspect_45_ok := rect_45.size.x > 10.0 and rect_45.size.y > 10.0 and absf(rect_45.size.x / rect_45.size.y - 0.8) < 0.03
	var esc_snap := InputEventKey.new()
	esc_snap.keycode = KEY_ESCAPE
	esc_snap.pressed = true
	shell._input(esc_snap)
	await _frames(1)
	var esc_stayed_in_snap := shell.is_snapshot_mode()
	var snap_dir_ok := StudioContracts.snapshots_directory().get_file() == "Snapshots"

	if DisplayServer.get_name() != "headless":
		var snap_res := await shell._on_snapshot_shutter(dir)
		var flash_fired := ov.get_flash_alpha() > 0.5
		ov._process(SnapshotOverlay.FLASH_DURATION + 0.08)
		var flash_decayed := ov.get_flash_alpha() < 0.02
		var snap_path := str(snap_res.get("path", ""))
		var snap_img := Image.load_from_file(snap_path) if FileAccess.file_exists(snap_path) else null
		var crop_45_ok := snap_img != null and absf(float(snap_img.get_width()) / maxf(float(snap_img.get_height()), 1.0) - 0.8) < 0.04

		r1_1.pressed.emit()
		tgl.button_pressed = true
		await _frames(2)
		var tgl_ok := shell.is_transparent_screenshot()
		var ground_before := backend.stage._ground_mesh.visible
		var grid_before := backend.stage._grid_mesh.visible
		var alpha_res := await shell._on_snapshot_shutter(dir)
		var alpha_path := str(alpha_res.get("path", ""))
		var img := Image.load_from_file(alpha_path) if FileAccess.file_exists(alpha_path) else null
		var square_ok := img != null and absf(float(img.get_width()) / maxf(float(img.get_height()), 1.0) - 1.0) < 0.04
		var corner_clear := img != null and img.get_pixel(4, 4).a < 0.05
		var has_opaque_obj := false
		if img != null:
			var cx := img.get_width() / 2
			var cy := img.get_height() / 2
			for dy: int in range(-40, 41, 8):
				for dx: int in range(-40, 41, 8):
					if img.get_pixel(cx + dx, cy + dy).a > 0.95:
						has_opaque_obj = true
						break
		var restored := not backend.stage.viewport.transparent_bg and backend.stage._ground_mesh.visible == ground_before and backend.stage._grid_mesh.visible == grid_before

		backend.set_showroom("warehouse")
		await _frames(4)
		var wh_res := await shell._on_snapshot_shutter(dir)
		var wh_path := str(wh_res.get("path", ""))
		var wh_img := Image.load_from_file(wh_path) if FileAccess.file_exists(wh_path) else null
		var wh_clear := wh_img != null and wh_img.get_pixel(4, 4).a < 0.05
		var wh_restored := backend.stage._showroom_mount.visible and str(backend.stage.get_showroom_state().get("id", "")) == "warehouse"
		backend.set_showroom("none")
		await _frames(2)
		tgl.button_pressed = false
		back_btn.pressed.emit()
		await _frames(2)
		var exited_snap := not shell.is_snapshot_mode() and not ov.visible and shell._top_bar.visible and shell._dock_left.visible and shell._dock_right.visible and shell._dock_bottom.visible and shell._fps_layer.visible and shell._screen_frame.visible
		_check(
			"snapshot_mode_hud_crop_flash_transparent_and_back",
			bottom_snap_ok and hud_hidden_in_snap and snap_controls_ok and aspect_45_ok and esc_stayed_in_snap and snap_dir_ok and flash_fired and flash_decayed and crop_45_ok and tgl_ok and square_ok and corner_clear and has_opaque_obj and restored and wh_clear and wh_restored and exited_snap,
			"btn=%s hid=%s ctrls=%s a45=%s esc=%s dir=%s flash=%s/%s crop45=%s sq=%s alpha=%s/%s rest=%s wh=%s/%s exit=%s" % [str(bottom_snap_ok), str(hud_hidden_in_snap), str(snap_controls_ok), str(aspect_45_ok), str(esc_stayed_in_snap), str(snap_dir_ok), str(flash_fired), str(flash_decayed), str(crop_45_ok), str(square_ok), str(corner_clear), str(has_opaque_obj), str(restored), str(wh_clear), str(wh_restored), str(exited_snap)]
		)
	else:
		tgl.button_pressed = true
		var tgl_ok := shell.is_transparent_screenshot()
		tgl.button_pressed = false
		back_btn.pressed.emit()
		await _frames(2)
		var exited_snap := not shell.is_snapshot_mode() and not ov.visible and shell._top_bar.visible and shell._dock_left.visible and shell._dock_right.visible and shell._dock_bottom.visible
		_check("snapshot_mode_hud_crop_flash_transparent_and_back", bottom_snap_ok and hud_hidden_in_snap and snap_controls_ok and aspect_45_ok and esc_stayed_in_snap and snap_dir_ok and tgl_ok and exited_snap, "headless: btn=%s hid=%s ctrls=%s a45=%s esc=%s dir=%s tgl=%s exit=%s" % [str(bottom_snap_ok), str(hud_hidden_in_snap), str(snap_controls_ok), str(aspect_45_ok), str(esc_stayed_in_snap), str(snap_dir_ok), str(tgl_ok), str(exited_snap)])

	light_btn.button_pressed = true
	await _frames(2)
	shell.set_clean_view(true)
	await _frames(2)
	var all_hidden := shell.is_clean_view() and not shell._top_bar.visible and not shell._window_controls.visible and not shell._dock_left.visible and not shell._dock_right.visible and not shell._dock_bottom.visible and not shell._fps_layer.visible and not shell._screen_frame.visible and not shell._show_panels_pill.visible and not shell._light_flyout.visible
	var mv := InputEventMouseMotion.new()
	mv.position = Vector2(200, 200)
	mv.relative = Vector2(12, 0)
	shell._input(mv)
	await _frames(1)
	var revealed := shell._show_panels_pill.visible
	shell._process(StudioShell.REVEAL_SECONDS + 0.1)
	var auto_hid := not shell._show_panels_pill.visible
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	shell._input(esc)
	await _frames(2)
	var restored_ui := not shell.is_clean_view() and shell._top_bar.visible and shell._window_controls.visible and shell._dock_left.visible and shell._dock_right.visible and shell._dock_bottom.visible and shell._fps_layer.visible and shell._screen_frame.visible
	_check("clean_view_hides_everything_reveals_on_mouse_and_restores_on_esc", all_hidden and revealed and auto_hid and restored_ui, "hidden=%s revealed=%s auto_hid=%s restored=%s" % [str(all_hidden), str(revealed), str(auto_hid), str(restored_ui)])

	backend.unload_asset()
	PreviewProcessManager._remove_dir_recursive(dir)

func _region_mean_diff(a: Image, b: Image, r: Rect2i) -> float:
	var total := 0.0
	var n := 0
	for y: int in range(r.position.y, r.end.y, 4):
		for x: int in range(r.position.x, r.end.x, 4):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			total += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			n += 3
	return total / maxf(float(n), 1.0) * 255.0

func _test_ab_wipe(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	shell.set_open_panels(PackedStringArray(["left", "right", "bottom"]))
	var imp := backend.import_asset(assets_dir.path_join("retro_parking_tower.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	backend.set_environment({"pixel_size": 1})
	var fade_wait := Time.get_ticks_msec()
	while shell._loading.is_showing() and Time.get_ticks_msec() - fade_wait < 2000:
		await get_tree().process_frame
	await _frames(4)
	var vp := shell._viewport_panel
	var btn := vp.get_compare_button()
	var wipe := vp.get_wipe()
	btn.button_pressed = true
	await _frames(4)
	var sub_size := Vector2(backend.stage.get_viewport_node().size)
	var pinned_ok := wipe.visible and wipe.pinned != null and wipe.pinned.get_size() == sub_size and backend.is_comparing()
	var pinned_img := wipe.pinned.get_image() if wipe.pinned != null else null
	var cam_pinned := backend.stage.get_camera_state()

	backend.set_environment({"pixel_size": 8})
	await _frames(3)
	await RenderingServer.frame_post_draw
	var screen := shell.get_viewport().get_texture().get_image()
	var live := backend.stage.get_viewport_node().get_texture().get_image()
	var w := screen.get_width()
	var h := screen.get_height()
	var left_r := Rect2i(int(w * 0.22), int(h * 0.3), int(w * 0.2), int(h * 0.4))
	var right_r := Rect2i(int(w * 0.58), int(h * 0.3), int(w * 0.2), int(h * 0.4))
	var halves_ok := false
	var detail := "no images"
	if pinned_img != null and screen.get_size() == pinned_img.get_size():
		var left_vs_pinned := _region_mean_diff(screen, pinned_img, left_r)
		var right_vs_live := _region_mean_diff(screen, live, right_r)
		var right_vs_pinned := _region_mean_diff(screen, pinned_img, right_r)
		halves_ok = left_vs_pinned < 1.0 and right_vs_live < 1.0 and right_vs_pinned > 1.0
		detail = "left~pinned %.2f, right~live %.2f, right~pinned %.2f (of 255)" % [left_vs_pinned, right_vs_live, right_vs_pinned]
	else:
		detail = "screen %s pinned %s" % [str(screen.get_size()), str(pinned_img.get_size() if pinned_img != null else Vector2i.ZERO)]
	_check("ab_wipe_left_shows_pinned_right_shows_live", pinned_ok and halves_ok, "pinned=%s %s" % [str(pinned_ok), detail])

	var start := wipe.get_global_rect().get_center()
	_gizmo_drag(shell, start, start + Vector2(-200.0, 30.0))
	await _frames(2)
	var split_moved := wipe.split < 0.45
	var cam_now := backend.stage.get_camera_state()
	var cam_same: bool = float(cam_now["yaw_deg"]) == float(cam_pinned["yaw_deg"]) and float(cam_now["distance"]) == float(cam_pinned["distance"])

	var imp2 := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp2.get("asset_id", "")), "", true)
	await _frames(3)
	var cam_after := backend.stage.get_camera_state()
	var kept := absf(float(cam_after["yaw_deg"]) - float(cam_pinned["yaw_deg"])) < 0.01 and absf(float(cam_after["distance"]) - float(cam_pinned["distance"])) < 0.001
	_check("ab_wipe_drag_moves_line_not_camera_and_loads_keep_pinned_view", split_moved and cam_same and kept, "split=%.2f cam_same=%s kept_after_load=%s" % [wipe.split, str(cam_same), str(kept)])

	(wipe.find_child("WipeCloseButton", true, false) as Button).pressed.emit()
	await _frames(2)
	_check("ab_wipe_close_ends_comparison", not wipe.visible and not backend.is_comparing() and not btn.button_pressed, "visible=%s comparing=%s" % [str(wipe.visible), str(backend.is_comparing())])
	backend.set_environment({"pixel_size": 1})
	backend.unload_asset()

func _preview_image(backend: StudioBackend) -> Image:
	await _frames(4)
	await RenderingServer.frame_post_draw
	return backend.stage.get_viewport_node().get_texture().get_image()

func _test_style_lenses(shell: StudioShell, backend: StudioBackend) -> void:
	var dir := OS.get_user_data_dir().path_join("_tmp_lenses_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var scene := dir.path_join("lens_ui_probe.tscn")
	_write_file(scene, "[gd_scene format=3]\n\n[node name=\"LensProbe\" type=\"Node3D\"]\n\n[node name=\"Box\" type=\"CSGBox3D\" parent=\".\"]\nsize = Vector3(1.6, 1.2, 1.2)\n\n[node name=\"Hud\" type=\"CanvasLayer\" parent=\".\"]\n\n[node name=\"Magenta\" type=\"ColorRect\" parent=\"Hud\"]\noffset_left = 20.0\noffset_top = 20.0\noffset_right = 120.0\noffset_bottom = 80.0\ncolor = Color(1, 0, 1, 1)\n")
	var imp := backend.import_asset(scene)
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	var off := {"pixel_size": 1, "lens_outline": false, "lens_color": "off", "lens_dither": false, "lens_crt": false}
	backend.set_environment(off)
	var plain := await _preview_image(backend)

	var green: Array = []
	for pal: Dictionary in LensPalettes.PALETTES:
		if str(pal["id"]) == "green4":
			for h: Variant in pal["colors"]:
				green.append(Color.html(str(h)))
	backend.set_environment({"lens_color": "palette", "lens_palette": "green4"})
	var snapped := await _preview_image(backend)
	var in_pal := 0
	var samples := 0
	for y: int in range(100, snapped.get_height() - 20, 13):
		for x: int in range(160, snapped.get_width() - 20, 17):
			samples += 1
			var c := snapped.get_pixel(x, y)
			for g: Color in green:
				if absf(c.r - g.r) < 0.01 and absf(c.g - g.g) < 0.01 and absf(c.b - g.b) < 0.01:
					in_pal += 1
					break
	var ui := snapped.get_pixel(60, 50)
	var ui_kept := ui.r > 0.95 and ui.g < 0.05 and ui.b > 0.95
	_check("lens_palette_snaps_scene_but_not_asset_ui", float(in_pal) / samples >= 0.99 and ui_kept, "in palette %d/%d, asset UI pixel %s" % [in_pal, samples, str(ui)])

	backend.set_environment({"lens_color": "15bit", "lens_dither": true})
	var q := await _preview_image(backend)
	var on_grid := 0
	var n15 := 0
	var worst := 0.0
	for y: int in range(100, q.get_height() - 20, 13):
		for x: int in range(160, q.get_width() - 20, 17):
			var c := q.get_pixel(x, y)
			for ch: float in [c.r, c.g, c.b]:
				n15 += 1
				var err := absf(ch * 31.0 - roundf(ch * 31.0))
				worst = maxf(worst, err)
				if err < 0.065:
					on_grid += 1
	_check("lens_15bit_quantizes_channels", on_grid == n15, "on 5-bit grid %d/%d, worst %.3f steps (8-bit readback allows 0.061)" % [on_grid, n15, worst])

	backend.set_environment(off)
	backend.set_environment({"lens_outline": true})
	var inked := await _preview_image(backend)
	var darkened := 0
	for y: int in range(0, inked.get_height(), 2):
		for x: int in range(0, inked.get_width(), 2):
			if plain.get_pixel(x, y).get_luminance() - inked.get_pixel(x, y).get_luminance() > 0.3:
				darkened += 1
	_check("lens_outline_inks_silhouettes", darkened > 150, "pixels darkened by > 0.3 luminance (every 2nd px): %d" % darkened)

	backend.set_environment(off)
	backend.set_environment({"lens_crt": true})
	var crt := await _preview_image(backend)
	var row_sum: Array[float] = [0.0, 0.0, 0.0]
	var row_n: Array[int] = [0, 0, 0]
	for y: int in range(200, 500):
		for x: int in range(500, 780, 5):
			row_sum[y % 3] += crt.get_pixel(x, y).get_luminance()
			row_n[y % 3] += 1
	var dark_row: float = row_sum[0] / float(row_n[0])
	var other: float = (row_sum[1] + row_sum[2]) / float(row_n[1] + row_n[2])
	_check("lens_crt_scanlines", other > 0.0 and dark_row < other * 0.85, "row0 %.3f vs others %.3f" % [dark_row, other])
	backend.set_environment(off)

	shell._inspector_panel.open_tab("transform")
	await _frames(2)
	var px_sl := shell._inspector_panel.find_child("PixelPassSlider", true, false) as HSlider
	var ca_sl := shell._inspector_panel.find_child("ChromaticAberrationSlider", true, false) as HSlider
	var ca_lbl := shell._inspector_panel.find_child("ChromaticAberrationValue", true, false) as Label
	var ca_ui_ok := px_sl != null and ca_sl != null and ca_lbl != null and ca_sl.is_visible_in_tree() and ca_sl.global_position.y > px_sl.global_position.y and is_zero_approx(float(ca_sl.value)) and ca_lbl.text == "OFF"
	if ca_sl != null:
		ca_sl.value = 0.85
	var ca_img := await _preview_image(backend)
	var max_chroma_gain := 0.0
	for y: int in range(60, ca_img.get_height() - 60, 4):
		for x: int in range(160, ca_img.get_width() - 60, 4):
			var p0 := plain.get_pixel(x, y)
			var p1 := ca_img.get_pixel(x, y)
			var g := absf((p1.r - p1.b) - (p0.r - p0.b))
			if g > max_chroma_gain:
				max_chroma_gain = g
	var ca_on_ok := absf(float(backend.stage.get_environment_state().get("chromatic_aberration", 0.0)) - 0.85) < 0.01 and ca_lbl != null and ca_lbl.text == "85%" and max_chroma_gain > 0.06
	if ca_sl != null:
		ca_sl.value = 0.0
	await _frames(1)
	var ca_off_ok := is_zero_approx(float(backend.stage.get_environment_state().get("chromatic_aberration", 1.0))) and ca_lbl != null and ca_lbl.text == "OFF" and not backend.stage._ca_layer.visible
	_check("settings_tab_lens_aberration_below_pixel_pass", ca_ui_ok and ca_on_ok and ca_off_ok, "ui=%s on=%s gain=%.3f off=%s" % [str(ca_ui_ok), str(ca_on_ok), max_chroma_gain, str(ca_off_ok)])

	var lens_btn := shell._viewport_panel.get_lens_button()
	lens_btn.button_pressed = true
	await _frames(2)
	var fly := shell._lens_flyout
	var shown := fly.visible
	(fly.find_child("LensColor_palette", true, false) as Button).pressed.emit()
	await _frames(1)
	var pal_row_shown := (fly.find_child("LensPalette_weeping_idol", true, false) as Button).is_visible_in_tree()
	(fly.find_child("LensPalette_weeping_idol", true, false) as Button).pressed.emit()
	var state_ok := str(backend.stage.get_environment_state()["lens_palette"]) == "weeping_idol" and str(backend.stage.get_environment_state()["lens_color"]) == "palette"
	(fly.find_child("LensAllOff", true, false) as Button).pressed.emit()
	await _frames(1)
	var all_off := str(backend.stage.get_environment_state()["lens_color"]) == "off" and not (fly.find_child("LensPalette_weeping_idol", true, false) as Button).is_visible_in_tree()
	shell._viewport_panel.get_light_button().button_pressed = true
	await _frames(1)
	var exclusive := not lens_btn.button_pressed and not fly.visible
	shell._viewport_panel.get_light_button().button_pressed = false
	_check("lens_flyout_drives_lenses_and_is_exclusive", shown and pal_row_shown and state_ok and all_off and exclusive, "shown=%s palette_row=%s state=%s all_off=%s exclusive=%s" % [str(shown), str(pal_row_shown), str(state_ok), str(all_off), str(exclusive)])
	backend.unload_asset()
	backend.remove_asset(str(imp.get("asset_id", "")))
	PreviewProcessManager._remove_dir_recursive(dir)

func _test_background_throttle() -> void:
	var main_script: Script = load("res://_studio/main.gd")
	var mapping_ok := int(main_script.call("background_fps", true, false)) == 0 and int(main_script.call("background_fps", false, false)) == 30 and int(main_script.call("background_fps", true, true)) == 2 and int(main_script.call("background_fps", false, true)) == 2
	var main := get_tree().current_scene
	var diag_off := main != null and not bool(main.get("_background_throttle"))
	var before := Engine.max_fps
	if main != null:
		main.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
		main.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_check("background_throttle_maps_focus_and_skips_diagnostic_runs", mapping_ok and diag_off and Engine.max_fps == before, "mapping=%s diag_off=%s max_fps %d->%d" % [str(mapping_ok), str(diag_off), before, Engine.max_fps])

func _test_scratch_dir_sweep() -> void:
	var root := OS.get_user_data_dir().path_join("_sweep_root_%d" % OS.get_process_id())
	var dead_pid := 4194000
	while OS.is_process_running(dead_pid):
		dead_pid += 4
	var own := "_tmp_edge_cases_%d" % OS.get_process_id()
	var dead: Array[String] = ["_diag_session_%d" % dead_pid, "_tmp_bin_conv_%d_123456" % dead_pid, "_solo_backend_test_%d" % dead_pid]
	var keep: Array[String] = [own, "studio_data", "_diag_session_notapid"]
	for name: String in dead + keep:
		DirAccess.make_dir_recursive_absolute(root.path_join(name).path_join("inner"))
	var removed := PreviewProcessManager.sweep_dead_scratch_dirs(root)
	var left := DirAccess.get_directories_at(root)
	var ok := removed.size() == dead.size()
	for name: String in dead:
		ok = ok and not left.has(name)
	for name: String in keep:
		ok = ok and left.has(name)
	_check("scratch_dirs_of_dead_processes_are_swept", ok, "removed=%s left=%s" % [str(removed), str(left)])
	PreviewProcessManager._remove_dir_recursive(root)

func _test_modular_backend_standalone(assets_dir: String) -> void:
	var solo_dir := OS.get_user_data_dir().path_join("_solo_backend_test_%d" % OS.get_process_id())
	var solo := StudioBackend.new()
	add_child(solo)
	solo.initialize({
		"diagnostic_mode": true,
		"data_dir": solo_dir,
		"enable_api": false,
		"trust_all_session": false,
	})
	var chest_path := assets_dir.path_join("purple_eclipse.tscn")
	var imp := solo.import_asset(chest_path)
	_check("backend_standalone_import", bool(imp.get("ok", false)), str(imp.get("error", "")))
	var aid := str(imp.get("asset_id", ""))
	var entry := solo.get_asset_entry(aid)
	var meta: Dictionary = entry.get("metadata", {})
	_check("backend_static_metadata_no_exec", str(meta.get("name", "")) == "Purple Eclipse Tuner", str(meta.get("name", "")))
	var loaded := await solo.load_asset(aid, "", true)
	_check("backend_direct_load_no_trust_prompt", bool(loaded.get("ok", false)), str(loaded.get("error", "")))
	solo.shutdown()
	remove_child(solo)
	solo.queue_free()
	PreviewProcessManager._remove_dir_recursive(solo_dir)

func _test_all_single_tscn_assets(backend: StudioBackend, assets_dir: String) -> void:
	var valid_files := DirAccess.get_files_at(assets_dir)
	_check("demo_catalog_contains_release_examples", valid_files.has("purple_eclipse.tscn") and valid_files.has("nasacore_orbiter.tscn") and valid_files.has("roman_warrior.tscn") and valid_files.has("retro_parking_tower.tscn") and valid_files.has("vigil_gargoyle.tscn") and valid_files.has("red_vending_machine.tscn"))
	for fname: String in valid_files:
		var full := assets_dir.path_join(fname)
		if fname.get_extension() != "tscn":
			continue
		var imp := backend.import_asset(full)
		var aid := str(imp.get("asset_id", ""))
		var res := await backend.load_asset(aid, "", true)
		await get_tree().process_frame
		var tech := backend.get_technical_inspection()
		var ok := bool(imp.get("ok", false)) and bool(res.get("ok", false)) and int(tech.get("node_count", 0)) > 0
		_check("load_" + fname.get_basename(), ok, "nodes=%d meshes=%d verts=%d" % [
			int(tech.get("node_count", 0)),
			int(tech.get("mesh_count", 0)),
			int(tech.get("vertex_count", 0)),
		])

func _ensure_action_fixture_tscn() -> String:
	var path := _fixture_dir.path_join("action_box.tscn")
	if FileAccess.file_exists(path):
		return path
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("""[gd_scene format=3]

[sub_resource type="GDScript" id="1"]
script/source = "extends Node3D
func open() -> void:
	($Hinge as Node3D).rotation.y = -2.4
func close() -> void:
	($Hinge as Node3D).rotation.y = 0.0
func travel() -> void:
	pass
"

[node name="ActionBox" type="Node3D"]
script = SubResource("1")
metadata/moodgd = {
"id": "action_box",
"name": "Action Box",
"preview": {
"actions": [{"label": "Open", "method": "open"}, {"label": "Close", "method": "close"}]
}
}

[node name="Hinge" type="Node3D" parent="."]
""")
	f.close()
	return path

func _test_casket_actions(backend: StudioBackend, _assets_dir: String) -> void:
	var imp := backend.import_asset(_ensure_action_fixture_tscn())
	var aid := str(imp["asset_id"])
	await backend.load_asset(aid, "", true)
	await get_tree().process_frame

	var hinge := backend.stage.get_active_instance().get_node("Hinge") as Node3D
	var opened := backend.invoke_action("open")
	await _frames(2)
	var open_angle := hinge.rotation.y
	var closed := backend.invoke_action("close")
	await _frames(2)
	_check("demo_casket_opens_and_closes", bool(opened.get("ok")) and bool(closed.get("ok")) and open_angle < -2.0 and absf(hinge.rotation.y) < 0.05)
	_check("undeclared_method_rejected", not bool(backend.invoke_action("travel").get("ok", true)))

func _test_shader_inspector(backend: StudioBackend, assets_dir: String) -> void:
	var imp := backend.import_asset(assets_dir.path_join("vigil_gargoyle.tscn"))
	var aid := str(imp["asset_id"])
	await backend.load_asset(aid, "", true)
	await get_tree().process_frame

	var uniforms := backend.list_shader_uniforms()
	var names: Array[String] = []
	for u: Dictionary in uniforms:
		names.append(str(u["name"]))
	_check("shader_uniforms_discovered", names.has("detail_scale") and names.has("micro_scale"), str(names))

	var set_u := backend.set_shader_uniform("detail_scale", 3.75)
	var get_u := backend.get_shader_uniform("detail_scale")
	_check("shader_uniform_live_edit", bool(set_u.get("ok", false)) and absf(float(get_u.get("value", 0.0)) - 3.75) < 0.01, str(get_u))

func _test_procedural_and_2d_and_embedded(backend: StudioBackend, assets_dir: String) -> void:
	var imp_proc := backend.import_asset(_fixture_dir.path_join("procedural.tscn"))
	var pid := str(imp_proc["asset_id"])
	await backend.load_asset(pid, "", true)
	await get_tree().process_frame
	var v1 := int(backend.get_technical_inspection().get("vertex_count", 0))
	var props := backend.list_properties(".")
	_check("procedural_property_discovered", props.any(func(p: Dictionary) -> bool: return p.get("name") == "sides"))
	backend.diagnostics.clear_signals()
	backend.set_property("sides", 12)
	await get_tree().process_frame
	var v2 := int(backend.get_technical_inspection().get("vertex_count", 0))
	_check("procedural_mesh_live_rebuild", v1 > 0 and v2 > v1, "v1=%d v2=%d" % [v1, v2])

	var events: Array = backend.get_diagnostics().get("signal_events", [])
	_check("procedural_rebuild_signal", events.any(func(e: Dictionary) -> bool: return e.get("signal") == "rebuilt"))
	backend.reset_property("sides")
	_check("procedural_property_reset", backend.get_property("sides").get("value") == 6)

	var tmp_fix := OS.get_user_data_dir().path_join("_tmp_synth_fixtures_%d" % OS.get_process_id())
	PreviewProcessManager._remove_dir_recursive(tmp_fix)
	DirAccess.make_dir_recursive_absolute(tmp_fix)

	var anim_path := tmp_fix.path_join("synth_animated.tscn")
	var af := FileAccess.open(anim_path, FileAccess.WRITE)
	af.store_string("""[gd_scene load_steps=5 format=3]

[sub_resource type="BoxMesh" id="BoxMesh_a"]

[sub_resource type="Animation" id="Animation_scan"]
resource_name = "scan_sweep"
length = 2.0
tracks/0/type = "value"
tracks/0/imported = false
tracks/0/enabled = true
tracks/0/path = NodePath("Mesh:rotation")
tracks/0/interp = 1
tracks/0/loop_wrap = true
tracks/0/keys = {
"times": PackedFloat32Array(0, 2),
"transitions": PackedFloat32Array(1, 1),
"update": 0,
"values": [Vector3(0, 0, 0), Vector3(0, 3.14159, 0)]
}

[sub_resource type="AnimationLibrary" id="AnimationLibrary_a"]
_data = {
&"scan_sweep": SubResource("Animation_scan")
}

[node name="SynthAnim" type="Node3D"]

[node name="Mesh" type="MeshInstance3D" parent="."]
mesh = SubResource("BoxMesh_a")

[node name="AnimationPlayer" type="AnimationPlayer" parent="."]
libraries = {
&"": SubResource("AnimationLibrary_a")
}
""")
	af.close()
	var imp_anim := backend.import_asset(anim_path)
	var anid := str(imp_anim.get("asset_id", ""))
	await backend.load_asset(anid, "", true)
	var play_r := backend.play_animation("scan_sweep")
	var seek_r := backend.seek_animation(1.1, "scan_sweep")
	_check("animation_play_and_seek", bool(play_r.get("ok", false)) and bool(seek_r.get("ok", false)) and absf(float(seek_r.get("position", 0.0)) - 1.1) < 0.02, str(seek_r))

	var imp_2d := backend.import_asset(_fixture_dir.path_join("control.tscn"))
	var id2 := str(imp_2d.get("asset_id", ""))
	var load_2d := await backend.load_asset(id2, "", true)
	_check("2d_asset_mode_detected", bool(load_2d.get("ok", false)) and bool(load_2d.get("is_2d", false)), str(load_2d.get("is_2d", false)))

	var emb_path := tmp_fix.path_join("synth_embedded_tex.tscn")
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.3, 0.5, 0.7, 1.0))
	img.generate_mipmaps()
	var pct := PortableCompressedTexture2D.new()
	pct.keep_compressed_buffer = true
	pct.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS, false)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = pct
	var bm := BoxMesh.new()
	bm.material = mat
	var root_e := Node3D.new()
	root_e.name = "SynthEmbeddedCrate"
	var mi := MeshInstance3D.new()
	mi.name = "Box"
	mi.mesh = bm
	root_e.add_child(mi)
	mi.owner = root_e
	var ps := PackedScene.new()
	ps.pack(root_e)
	ResourceSaver.save(ps, emb_path)
	root_e.free()
	var imp_emb := backend.import_asset(emb_path)
	var id9 := str(imp_emb.get("asset_id", ""))
	await backend.load_asset(id9, "", true)
	var mats := backend.list_materials()
	var saw_64 := false
	for m: Dictionary in mats:
		for tx: Variant in (m.get("textures", []) as Array):
			var txd: Dictionary = tx
			if int(txd.get("width", 0)) == 64 and int(txd.get("height", 0)) == 64:
				saw_64 = true
	_check("embedded_image_texture_64x64", saw_64, "materials=%d" % mats.size())
	PreviewProcessManager._remove_dir_recursive(tmp_fix)

func _test_multifile_dir_and_zip_and_zipslip(backend: StudioBackend, assets_dir: String) -> void:
	var dir_path := _fixture_dir.path_join("package")
	var imp_dir := backend.import_asset(dir_path)
	var did := str(imp_dir.get("asset_id", ""))
	var load_dir := await backend.load_asset(did, "", true)
	await get_tree().process_frame
	var mood_res := backend.invoke_action("read_sample")
	var mood_dict: Dictionary = mood_res.get("result", {}) if mood_res.get("result") is Dictionary else {}
	var mats := backend.list_materials()
	var saw_ext_tex := false
	for m: Dictionary in mats:
		for tx: Variant in (m.get("textures", []) as Array):
			if int((tx as Dictionary).get("width", 0)) == 128:
				saw_ext_tex = true
	_check(
		"multifile_dir_class_name_and_import",
		bool(load_dir.get("ok", false)) and str(mood_dict.get("sample", "")) == "ready" and saw_ext_tex,
		"mood=%s ext_tex_128=%s" % [str(mood_dict.get("sample", "")), str(saw_ext_tex)]
	)

	var entry := backend.get_asset_entry(did)
	var demos: Array = entry.get("demo_scenes", [])
	var demo_ok := false
	if not demos.is_empty():
		var dload := await backend.load_asset(did, str(demos[0]), true)
		demo_ok = bool(dload.get("ok", false))
	_check("multifile_demo_scene_switch", demo_ok, "demos=%d" % demos.size())

	var zip_path := _fixture_dir.path_join("package.zip")
	var imp_zip := backend.import_asset(zip_path)
	var zid := str(imp_zip.get("asset_id", ""))
	var load_zip := await backend.load_asset(zid, "", true)
	_check("multifile_zip_import_and_load", bool(imp_zip.get("ok", false)) and bool(load_zip.get("ok", false)), str(load_zip.get("error", "")))

	var evil_zip := backend.settings.data_dir.path_join("evil_slip.zip")
	var zp := ZIPPacker.new()
	if zp.open(evil_zip) == OK:
		zp.start_file("../escaped_evil.txt")
		zp.write_file("nope".to_utf8_buffer())
		zp.close_file()
		zp.close()
	var ext_evil := backend.security.extract_zip_safely(evil_zip, backend.settings.data_dir.path_join("evil_out"))
	_check("security_zip_slip_blocked", not bool(ext_evil.get("ok", true)), str(ext_evil.get("error", "")))

func _test_auto_bundle_loose_non_self_contained_tscn(backend: StudioBackend, assets_dir: String) -> void:
	# 1. Self-contained .tscn must bypass auto-bundling completely
	var sc_imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	var sc_entry: Dictionary = sc_imp.get("entry", {})
	_check(
		"auto_bundle_skips_self_contained",
		bool(sc_imp.get("ok", false)) and not bool(sc_imp.get("auto_bundled", false)) and str(sc_entry.get("source_kind", "")) == StudioContracts.KIND_SINGLE_TSCN,
		"kind=%s" % str(sc_entry.get("source_kind", ""))
	)

	# 2. Loose non-self-contained .tscn from 10_multifile_lantern (picked as .tscn, NOT folder/zip)
	var loose_lantern := _fixture_dir.path_join("package/sample.tscn")
	var imp_l := backend.import_asset(loose_lantern)
	var lid := str(imp_l.get("asset_id", ""))
	var br_l: Dictionary = imp_l.get("bundle_report", {})
	var load_l := await backend.load_asset(lid, "", true)
	var mats_l := backend.list_materials()
	_check(
		"auto_bundle_loose_sample_tscn_loads",
		bool(imp_l.get("ok", false)) and bool(imp_l.get("auto_bundled", false)) and int(br_l.get("file_count", 0)) == 4 and bool(load_l.get("ok", false)) and not mats_l.is_empty(),
		"files=%d mats=%d err=%s" % [int(br_l.get("file_count", 0)), mats_l.size(), str(load_l.get("error", ""))]
	)

	# 3. Full external Godot project with project.godot, nested shader #include, class_name helper, PNG texture, reload & warnings
	var proj := OS.get_user_data_dir().path_join("_tmp_bundle_proj_%d" % OS.get_process_id())
	PreviewProcessManager._remove_dir_recursive(proj)
	DirAccess.make_dir_recursive_absolute(proj.path_join("scenes"))
	DirAccess.make_dir_recursive_absolute(proj.path_join("scripts"))
	DirAccess.make_dir_recursive_absolute(proj.path_join("shaders/inc"))
	DirAccess.make_dir_recursive_absolute(proj.path_join("textures"))

	var pf := FileAccess.open(proj.path_join("project.godot"), FileAccess.WRITE)
	pf.store_string("config_version=5\n\n[application]\nconfig/name=\"BundleSourceProj\"\n\n[autoload]\nFakeAudio=\"*res://scripts/fake_audio.gd\"\n")
	pf.close()

	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.7, 0.9))
	img.save_png(proj.path_join("textures/rune.png"))

	var inc_f := FileAccess.open(proj.path_join("shaders/inc/tint.gdshaderinc"), FileAccess.WRITE)
	inc_f.store_string("vec3 beacon_tint(vec3 c) { return c * vec3(1.0, 0.85, 0.6); }\n")
	inc_f.close()

	var sh_f := FileAccess.open(proj.path_join("shaders/beacon.gdshader"), FileAccess.WRITE)
	sh_f.store_string("shader_type spatial;\n#include \"res://shaders/inc/tint.gdshaderinc\"\nuniform sampler2D rune_tex : source_color;\nuniform float glow_scale = 1.4;\nvoid fragment() { vec3 t = texture(rune_tex, UV).rgb; ALBEDO = beacon_tint(t); EMISSION = t * glow_scale * 0.2; }\n")
	sh_f.close()

	var helper_f := FileAccess.open(proj.path_join("scripts/beacon_math.gd"), FileAccess.WRITE)
	helper_f.store_string("class_name BeaconMath\nextends RefCounted\nstatic func boosted(v: float) -> float: return v * 2.0\n")
	helper_f.close()

	var ctrl_f := FileAccess.open(proj.path_join("scripts/beacon_ctrl.gd"), FileAccess.WRITE)
	ctrl_f.store_string("extends Node3D\n@export var power: float = 3.0\nvar computed: float = 0.0\nfunc _ready() -> void:\n\tcomputed = BeaconMath.boosted(power)\nfunc _unused_warn_probe(n: String) -> void:\n\tvar _x = load(\"res://textures/\" + n + \".png\")\n\tvar _a = get_node_or_null(\"/root/FakeAudio\")\n")
	ctrl_f.close()

	var scene_p := proj.path_join("scenes/beacon.tscn")
	var sc_f := FileAccess.open(scene_p, FileAccess.WRITE)
	sc_f.store_string("""[gd_scene load_steps=6 format=3]

[ext_resource type="Script" path="res://scripts/beacon_ctrl.gd" id="1_sc"]
[ext_resource type="Shader" path="res://shaders/beacon.gdshader" id="2_sh"]
[ext_resource type="Texture2D" path="res://textures/rune.png" id="3_tx"]

[sub_resource type="ShaderMaterial" id="ShaderMaterial_1"]
shader = ExtResource("2_sh")
shader_parameter/rune_tex = ExtResource("3_tx")
shader_parameter/glow_scale = 1.4

[sub_resource type="BoxMesh" id="BoxMesh_1"]
material = SubResource("ShaderMaterial_1")

[node name="BeaconProp" type="Node3D"]
script = ExtResource("1_sc")
power = 4.0

[node name="Body" type="MeshInstance3D" parent="."]
mesh = SubResource("BoxMesh_1")
""")
	sc_f.close()

	var imp_b := backend.import_asset(scene_p)
	var bid := str(imp_b.get("asset_id", ""))
	var br_b: Dictionary = imp_b.get("bundle_report", {})
	var warns_b: Array = br_b.get("warnings", [])
	var load_b := await backend.load_asset(bid, "", true)
	var inst_b := backend.stage.get_active_instance()
	var computed_v: Variant = inst_b.get("computed") if inst_b != null else null
	var computed_val := float(computed_v) if computed_v != null else 0.0
	_check(
		"auto_bundle_project_scene_nested_include_and_class_name",
		bool(imp_b.get("ok", false)) and bool(imp_b.get("auto_bundled", false)) and int(br_b.get("file_count", 0)) == 6 and warns_b.size() >= 2 and bool(load_b.get("ok", false)) and absf(computed_val - 8.0) < 0.01,
		"files=%d warns=%d computed=%.1f err=%s" % [int(br_b.get("file_count", 0)), warns_b.size(), computed_val, str(load_b.get("error", ""))]
	)

	# Edit source .tscn and verify Reload re-bundles seamlessly
	var auto_reload: bool = backend.settings.get_value("auto_reload_on_change", true)
	backend.settings.set_value("auto_reload_on_change", false)
	var sc_f2 := FileAccess.open(scene_p, FileAccess.READ)
	var updated_txt := sc_f2.get_as_text().replace("power = 4.0", "power = 7.5")
	sc_f2.close()
	var sc_w2 := FileAccess.open(scene_p, FileAccess.WRITE)
	sc_w2.store_string(updated_txt)
	sc_w2.close()
	var rel_b := await backend.reload_asset(bid)
	backend.settings.set_value("auto_reload_on_change", auto_reload)
	var inst_b2 := backend.stage.get_active_instance()
	var computed_v2: Variant = inst_b2.get("computed") if inst_b2 != null else null
	var computed_val2 := float(computed_v2) if computed_v2 != null else 0.0
	_check(
		"auto_bundle_reload_rebundles_source_edits",
		bool(rel_b.get("ok", false)) and absf(computed_val2 - 15.0) < 0.01,
		"computed2=%.1f" % computed_val2
	)

	# Export bundled ZIP and confirm manifest.json + portable assets/<id>/ layout
	var exp_zip := proj.path_join("exported_beacon.zip")
	var exp_r := backend.export_asset(bid, exp_zip)
	var zr := ZIPReader.new()
	var has_manifest := false
	if bool(exp_r.get("ok", false)) and zr.open(exp_zip) == OK:
		for fz: String in zr.get_files():
			if fz.ends_with("/manifest.json"):
				has_manifest = true
		zr.close()
	_check("auto_bundle_export_produces_portable_zip", bool(exp_r.get("ok", false)) and has_manifest, exp_zip)

	# Clean-project validation on the auto-bundled ZIP
	var val_b := await backend.validate_asset(bid, {"clean_project": true})
	var cp_status := ""
	for ch: Variant in (val_b.get("checks", []) as Array):
		if ch is Dictionary and str((ch as Dictionary).get("id", "")) == "clean_project_portability":
			cp_status = str((ch as Dictionary).get("status", ""))
	_check("auto_bundle_clean_project_validation_pass", cp_status == "pass", "clean_project=%s" % cp_status)

	PreviewProcessManager._remove_dir_recursive(proj)

func _test_validation_and_broken_asset(backend: StudioBackend, assets_dir: String) -> void:
	var imp_ok := backend.import_asset(assets_dir.path_join("roman_warrior.tscn"))
	var rep_ok := await backend.validate_asset(str(imp_ok["asset_id"]), {"isolated_probe": true, "clean_project": false})
	_check("validate_static_prop_pass", str(rep_ok.get("status", "")) == StudioContracts.STATUS_PASS, str(rep_ok.get("counts", {})))

	var imp_chest := backend.import_asset(_ensure_action_fixture_tscn())
	var rep_chest := await backend.validate_asset(str(imp_chest["asset_id"]), {"isolated_probe": true, "clean_project": false})
	_check("validate_scripted_portability_distinction", str(rep_chest.get("portability", "")) == StudioContracts.PORTABILITY_SELF_CONTAINED_DYNAMIC_UNVERIFIED, str(rep_chest.get("portability", "")))

	var imp_bad := backend.import_asset(_fixture_dir.path_join("invalid.tscn"))
	var rep_bad := await backend.validate_asset(str(imp_bad["asset_id"]), {"isolated_probe": true, "clean_project": false})
	var bad_counts: Dictionary = rep_bad.get("counts", {})
	_check("validate_broken_asset_fails_cleanly", str(rep_bad.get("status", "")) == StudioContracts.STATUS_FAIL and int(bad_counts.get("fail", 0)) >= 2, str(bad_counts))

func _test_showrooms_and_asset_slot(backend: StudioBackend, assets_dir: String) -> void:
	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	var aid := str(imp["asset_id"])
	await backend.load_asset(aid, "", true)
	await get_tree().process_frame

	var wh := backend.set_showroom("warehouse")
	await get_tree().process_frame
	var wh_inst := backend.stage.get_showroom_instance()
	var wh_props := backend.list_showroom_properties()
	var wh_set := backend.set_showroom_property("lamp_energy", 12.5)
	var asset_in_slot := backend.stage.is_asset_mounted_at_showroom_slot()
	_check(
		"showroom_warehouse_tscn_and_slot",
		bool(wh.get("ok", false)) and wh_inst != null and wh_props.size() > 0 and bool(wh_set.get("ok", false)) and asset_in_slot,
		"props=%d in_slot=%s" % [wh_props.size(), str(asset_in_slot)]
	)

	var holo := backend.set_showroom("holo")
	await get_tree().process_frame
	var holo_props := backend.list_showroom_properties()
	var holo_set := backend.set_showroom_property("hue", 0.35)
	var asset_in_holo := backend.stage.is_asset_mounted_at_showroom_slot()
	_check(
		"showroom_holo_space_tscn_and_tune",
		bool(holo.get("ok", false)) and holo_props.size() >= 15 and bool(holo_set.get("ok", false)) and asset_in_holo,
		"props=%d in_slot=%s" % [holo_props.size(), str(asset_in_holo)]
	)

	var custom_path := assets_dir.get_base_dir().path_join("showrooms/25d_sun_terrace.tscn")
	var custom_ok := false
	if FileAccess.file_exists(custom_path):
		var cr := backend.set_showroom(custom_path)
		await get_tree().process_frame
		custom_ok = bool(cr.get("ok", false)) and backend.stage.is_asset_mounted_at_showroom_slot()
	_check("showroom_custom_external_tscn", custom_ok, custom_path)

	var rose_path := assets_dir.path_join("retro_parking_tower.tscn")
	var imp_rose := backend.import_asset(rose_path)
	var rose_id := str(imp_rose.get("asset_id", ""))
	var load_rose := await backend.load_asset(rose_id, "", true)
	var room_25d := backend.set_showroom(_rig_room)
	await get_tree().process_frame
	var cam_ref := backend.stage.get_camera_state()
	var at_25m := absf(float(cam_ref["distance"]) - 25.0) < 0.1 and absf(float(cam_ref["pitch_deg"]) - 32.0) < 0.2 and absf(float(cam_ref["fov"]) - 30.0) < 0.2
	var bstats: Dictionary = (room_25d.get("showroom", {}) as Dictionary).get("bend_stats", {})
	_check("showroom_25d_25m_reference_and_bend", bool(load_rose.get("ok", false)) and bool(room_25d.get("ok", false)) and at_25m and int(bstats.get("converted_standard", 0)) > 0, "dist=%.1f fov=%.0f std=%d" % [float(cam_ref["distance"]), float(cam_ref["fov"]), int(bstats.get("converted_standard", 0))])

	var framed_rose := backend.frame_camera("CarRampClimber/Headlight2")
	await get_tree().process_frame
	var close_ok := float(framed_rose["distance"]) < 2.5
	var hero_node := backend.stage.get_active_instance().get_node_or_null("CarRampClimber/Headlight2") as Node3D
	var scale_unchanged := hero_node != null and hero_node.scale.is_equal_approx(Vector3.ONE)
	var back_25 := backend.return_to_reference_view()
	await get_tree().process_frame
	var returned_25 := absf(float(back_25["distance"]) - 25.0) < 0.1
	_check("showroom_25d_frame_tower_headlight_and_return_25m", close_ok and scale_unchanged and returned_25, "close=%.2fm return=%.1fm" % [float(framed_rose["distance"]), float(back_25["distance"])])

	var imp_crys := backend.import_asset(assets_dir.path_join("vigil_gargoyle.tscn"))
	var load_crys := await backend.load_asset(str(imp_crys["asset_id"]), "", true)
	await get_tree().process_frame
	var crys_bstats: Dictionary = backend.get_showroom_state().get("bend_stats", {})
	_check("showroom_25d_wraps_custom_shader_asset", bool(load_crys.get("ok", false)) and int(crys_bstats.get("wrapped_custom", 0)) > 0, str(crys_bstats))

	var cleared := backend.set_showroom("none")
	await get_tree().process_frame
	var survived := backend.stage.get_active_instance() != null and is_instance_valid(backend.stage.get_active_instance())
	var crys_mi := backend.stage.get_active_instance().get_node_or_null("GargoyleBody") as MeshInstance3D
	var mat_restored := crys_mi != null and crys_mi.get_surface_override_material(0) == null
	var fov_restored := absf(float(backend.stage.get_camera_state()["fov"]) - 45.0) < 0.2
	_check("showroom_clear_preserves_asset_and_restores_materials", bool(cleared.get("ok", false)) and survived and mat_restored and fov_restored, "survived=%s restored=%s fov=%.0f" % [str(survived), str(mat_restored), float(backend.stage.get_camera_state()["fov"])])

func _test_edge_cases_pixel_pass_rooms_panels_and_framing(backend: StudioBackend, shell: StudioShell) -> void:
	var tmp_dir := OS.get_user_data_dir().path_join("_tmp_edge_cases_%d" % OS.get_process_id())
	PreviewProcessManager._remove_dir_recursive(tmp_dir)
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	# 1. Pixel-pass + INTERNAL_MODE_BACK asset surviving all showroom switches without firing _exit_tree()
	var pp_scene_path := tmp_dir.path_join("edge_pixel_pass_asset.tscn")
	var pp_f := FileAccess.open(pp_scene_path, FileAccess.WRITE)
	pp_f.store_string("""[gd_scene load_steps=3 format=3]

[sub_resource type="Shader" id="Shader_pp"]
code = "shader_type spatial;
uniform uint display_layer = 65536u;
uniform float pass_marker = 8.0;
void fragment() {
	if ((CAMERA_VISIBLE_LAYERS & display_layer) != 0u) {
		ALBEDO = vec3(0.8, 0.3, 0.1);
	} else {
		ALBEDO = vec3(0.8, 0.3, 0.1);
		EMISSION = vec3(pass_marker);
	}
}
"

[sub_resource type="GDScript" id="GDScript_pp"]
script/source = "extends Node3D

@export_storage var _sh: Shader
var exit_tree_count: int = 0
var pass_vp: SubViewport = null
var orig_mat: ShaderMaterial = null
var mesh_node: MeshInstance3D = null

func _ready() -> void:
	orig_mat = ShaderMaterial.new()
	orig_mat.shader = _sh
	mesh_node = MeshInstance3D.new()
	mesh_node.name = \\"InternalHero\\"
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 0.9, 1.2)
	mesh_node.mesh = bm
	mesh_node.material_override = orig_mat
	add_child(mesh_node, false, Node.INTERNAL_MODE_BACK)
	pass_vp = SubViewport.new()
	pass_vp.name = \\"EdgeTestPixelPass\\"
	pass_vp.size = Vector2i(64, 64)
	get_viewport().add_child.call_deferred(pass_vp, false, Node.INTERNAL_MODE_BACK)

func _exit_tree() -> void:
	exit_tree_count += 1
	if pass_vp != null and is_instance_valid(pass_vp):
		pass_vp.queue_free()
	pass_vp = null
"

[node name="EdgePixelPassAsset" type="Node3D"]
script = SubResource("GDScript_pp")
_sh = SubResource("Shader_pp")
""")
	pp_f.close()

	var imp_pp := backend.import_asset(pp_scene_path)
	var pp_id := str(imp_pp.get("asset_id", ""))
	var load_pp := await backend.load_asset(pp_id, "", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var pp_inst := backend.stage.get_active_instance()
	var pp_bounds := backend.stage.get_measured_bounds()
	var pp_mats := backend.list_materials()
	var pp_tech := backend.get_technical_inspection()
	_check(
		"edge_internal_mode_bounds_shaders_and_tech",
		bool(load_pp.get("ok", false)) and not bool(pp_bounds.get("estimated", true)) and pp_mats.size() >= 1 and int(pp_tech.get("mesh_count", 0)) >= 1,
		"est=%s mats=%d meshes=%d" % [str(pp_bounds.get("estimated", true)), pp_mats.size(), int(pp_tech.get("mesh_count", 0))]
	)

	var survived_all_rooms := true
	var room_25d_kept_orig_mat := false
	var room_25d_framed_small_prop := false
	for room_id: String in ["warehouse", _rig_room, "holo", "trophy", "none"]:
		var sr := backend.set_showroom(room_id)
		await get_tree().process_frame
		await get_tree().process_frame
		var exits := int(pp_inst.get("exit_tree_count"))
		var pvp: Variant = pp_inst.get("pass_vp")
		var alive := pvp != null and is_instance_valid(pvp)
		if not bool(sr.get("ok", false)) or exits != 0 or not alive:
			survived_all_rooms = false
		if room_id == _rig_room:
			var mnode: MeshInstance3D = pp_inst.get("mesh_node")
			var omat: ShaderMaterial = pp_inst.get("orig_mat")
			var bstats: Dictionary = (sr.get("showroom", {}) as Dictionary).get("bend_stats", {})
			room_25d_kept_orig_mat = mnode != null and mnode.material_override == omat and int(bstats.get("skipped_custom", 0)) >= 1
			room_25d_framed_small_prop = float(backend.stage.get_camera_state().get("distance", 99.0)) < 10.0

	_check("edge_pixel_pass_survives_all_room_switches", survived_all_rooms, "exits=%d" % int(pp_inst.get("exit_tree_count")))
	_check("edge_25d_preserves_multipass_shader_and_frames_small_prop", room_25d_kept_orig_mat and room_25d_framed_small_prop, "kept_mat=%s framed=%s" % [str(room_25d_kept_orig_mat), str(room_25d_framed_small_prop)])

	# Unload and verify clean SubViewport teardown (no leaked EdgeTestPixelPass on PreviewSubViewport)
	backend.unload_asset()
	await get_tree().process_frame
	await get_tree().process_frame
	var leaked_pass := backend.get_preview_viewport().find_child("EdgeTestPixelPass", true, false)
	_check("edge_pixel_pass_clean_teardown_on_unload", leaked_pass == null, "leaked=%s" % str(leaked_pass != null))

	# 2. Huge flat floor plane + small hero framing + interactive scene CanvasLayer panels
	var ui_scene_path := tmp_dir.path_join("edge_scene_panels_and_floor.tscn")
	var ui_f := FileAccess.open(ui_scene_path, FileAccess.WRITE)
	ui_f.store_string("""[gd_scene load_steps=4 format=3]

[sub_resource type="PlaneMesh" id="PlaneMesh_bigfloor"]
size = Vector2(20, 20)

[sub_resource type="BoxMesh" id="BoxMesh_hero"]
size = Vector3(1.0, 1.0, 1.0)

[sub_resource type="GDScript" id="GDScript_ui"]
script/source = "extends Node3D

var button_clicks: int = 0
var panel_btn: Button
var ui_layer: CanvasLayer

func _ready() -> void:
	var vig_layer := CanvasLayer.new()
	vig_layer.layer = 5
	add_child(vig_layer)
	var vig := ColorRect.new()
	vig.color = Color(0, 0, 0, 0.05)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vig_layer.add_child(vig)

	ui_layer = CanvasLayer.new()
	ui_layer.layer = 20
	add_child(ui_layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(14, 14)
	panel.size = Vector2(160, 44)
	ui_layer.add_child(panel)
	panel_btn = Button.new()
	panel_btn.text = \\"Scene Action\\"
	panel_btn.focus_mode = Control.FOCUS_NONE
	panel_btn.custom_minimum_size = Vector2(150, 36)
	panel_btn.pressed.connect(func() -> void: button_clicks += 1)
	panel.add_child(panel_btn)
"

[node name="EdgePanelsFloor" type="Node3D"]
script = SubResource("GDScript_ui")

[node name="HugeFloor" type="MeshInstance3D" parent="."]
mesh = SubResource("PlaneMesh_bigfloor")

[node name="HeroBox" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.5, 0)
mesh = SubResource("BoxMesh_hero")
""")
	ui_f.close()

	var imp_ui := backend.import_asset(ui_scene_path)
	var ui_id := str(imp_ui.get("asset_id", ""))
	var load_ui := await backend.load_asset(ui_id, "", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var cam_dist := float(backend.stage.get_camera_state().get("distance", 99.0))
	_check("edge_huge_floor_frames_hero_not_floor", bool(load_ui.get("ok", false)) and cam_dist < 6.0, "dist=%.2fm" % cam_dist)

	var ui_inst := backend.stage.get_active_instance()
	var ui_layer: CanvasLayer = ui_inst.get("ui_layer")
	var panel_btn: Button = ui_inst.get("panel_btn")
	var vp_rect := shell._viewport_panel._vp_container.get_global_rect()
	var yaw_before_click := float(backend.stage.get_camera_state().get("yaw", 0.0))

	# Click inside the scene's own panel button via the main viewport
	var btn_center := vp_rect.position + panel_btn.get_global_rect().get_center()
	var mv := InputEventMouseMotion.new()
	mv.position = btn_center
	mv.global_position = btn_center
	shell.get_viewport().push_input(mv, true)
	await get_tree().process_frame
	var mb_down := InputEventMouseButton.new()
	mb_down.button_index = MOUSE_BUTTON_LEFT
	mb_down.pressed = true
	mb_down.position = btn_center
	mb_down.global_position = btn_center
	shell.get_viewport().push_input(mb_down, true)
	await get_tree().process_frame
	var mb_up := InputEventMouseButton.new()
	mb_up.button_index = MOUSE_BUTTON_LEFT
	mb_up.pressed = false
	mb_up.position = btn_center
	mb_up.global_position = btn_center
	shell.get_viewport().push_input(mb_up, true)
	await get_tree().process_frame
	await get_tree().process_frame

	var clicks := int(ui_inst.get("button_clicks"))
	var yaw_after_click := float(backend.stage.get_camera_state().get("yaw", 0.0))
	_check(
		"edge_scene_own_panel_clickable_without_orbiting",
		ui_layer != null and ui_layer.visible and clicks >= 1 and absf(yaw_after_click - yaw_before_click) < 0.01,
		"clicks=%d yaw_delta=%.4f" % [clicks, absf(yaw_after_click - yaw_before_click)]
	)

	# Drag on empty 3D viewport area (over MOUSE_FILTER_IGNORE vignette) must still orbit camera
	var empty_pt := vp_rect.position + vp_rect.size * Vector2(0.65, 0.55)
	var mv0 := InputEventMouseMotion.new()
	mv0.position = empty_pt
	mv0.global_position = empty_pt
	shell.get_viewport().push_input(mv0, true)
	await get_tree().process_frame
	var d_down := InputEventMouseButton.new()
	d_down.button_index = MOUSE_BUTTON_LEFT
	d_down.pressed = true
	d_down.position = empty_pt
	d_down.global_position = empty_pt
	shell.get_viewport().push_input(d_down, true)
	await get_tree().process_frame
	var d_move := InputEventMouseMotion.new()
	d_move.position = empty_pt + Vector2(60, 0)
	d_move.global_position = empty_pt + Vector2(60, 0)
	d_move.relative = Vector2(60, 0)
	d_move.button_mask = MOUSE_BUTTON_MASK_LEFT
	shell.get_viewport().push_input(d_move, true)
	await get_tree().process_frame
	var d_up := InputEventMouseButton.new()
	d_up.button_index = MOUSE_BUTTON_LEFT
	d_up.pressed = false
	d_up.position = empty_pt + Vector2(60, 0)
	d_up.global_position = empty_pt + Vector2(60, 0)
	shell.get_viewport().push_input(d_up, true)
	await get_tree().process_frame

	var yaw_after_drag := float(backend.stage.get_camera_state().get("yaw", 0.0))
	_check("edge_empty_viewport_still_orbits_over_ignore_overlay", absf(yaw_after_drag - yaw_after_click) > 0.1, "yaw_delta=%.3f" % absf(yaw_after_drag - yaw_after_click))

	# Scene UI toggle hides and restores CanvasLayer
	backend.set_environment({"show_scene_ui": false})
	await get_tree().process_frame
	var ui_hidden := not ui_layer.visible
	backend.set_environment({"show_scene_ui": true})
	await get_tree().process_frame
	var ui_restored := ui_layer.visible
	_check("edge_scene_ui_toggle_hides_and_restores", ui_hidden and ui_restored, "hidden=%s restored=%s" % [str(ui_hidden), str(ui_restored)])

	# 3. Loading pixel-pass asset directly into active showroom (warehouse -> 25d -> reload -> studio), plus 3D->2D->3D inside showroom
	backend.set_showroom("warehouse")
	await get_tree().process_frame
	var load_in_wh := await backend.load_asset(pp_id, "", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var inst_wh := backend.stage.get_active_instance()
	var wh_exits_0 := inst_wh != null and int(inst_wh.get("exit_tree_count")) == 0 and is_instance_valid(inst_wh.get("pass_vp"))
	backend.set_showroom(_rig_room)
	await get_tree().process_frame
	var room_25d_exits_0 := inst_wh != null and int(inst_wh.get("exit_tree_count")) == 0 and is_instance_valid(inst_wh.get("pass_vp"))
	var rel_pp := await backend.reload_asset(pp_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var inst_reloaded := backend.stage.get_active_instance()
	var reload_ok := bool(rel_pp.get("ok", false)) and inst_reloaded != null and int(inst_reloaded.get("exit_tree_count")) == 0 and is_instance_valid(inst_reloaded.get("pass_vp"))
	_check("edge_load_directly_in_showroom_switch_and_reload", bool(load_in_wh.get("ok", false)) and wh_exits_0 and room_25d_exits_0 and reload_ok, "wh=%s 25d=%s reload=%s" % [str(wh_exits_0), str(room_25d_exits_0), str(reload_ok)])

	# 4. AssetSlot dynamic transform tracking without firing _exit_tree()
	var sr_inst := backend.stage.get_showroom_instance()
	var slot_node := sr_inst.find_child("AssetSlot", true, false) as Node3D if sr_inst != null else null
	var slot_sync_ok := false
	if slot_node != null and inst_reloaded != null:
		var old_slot_pos := slot_node.position
		slot_node.position = Vector3(1.25, 0.5, -0.75)
		await get_tree().process_frame
		slot_sync_ok = backend.stage.is_asset_mounted_at_showroom_slot() and int(inst_reloaded.get("exit_tree_count")) == 0
		slot_node.position = old_slot_pos
		await get_tree().process_frame
	_check("edge_showroom_asset_slot_transform_sync_no_exit_tree", slot_sync_ok, "slot_sync=%s" % str(slot_sync_ok))

	# 5. Scene with own WorldEnvironment, DirectionalLight3D, and Camera3D (Studio camera stays active; Env: Asset toggles scene lighting cleanly)
	var env_scene_path := tmp_dir.path_join("edge_own_env_cam_and_slider.tscn")
	var ef := FileAccess.open(env_scene_path, FileAccess.WRITE)
	ef.store_string("""[gd_scene load_steps=4 format=3]

[sub_resource type="Environment" id="Env_own"]
background_mode = 1
background_color = Color(0.12, 0.05, 0.18, 1)

[sub_resource type="Compositor" id="Comp_own"]

[sub_resource type="BoxMesh" id="BoxMesh_own"]

[sub_resource type="GDScript" id="GDScript_own"]
script/source = "extends Node3D

var slider_value: float = 0.0
var test_slider: HSlider

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	panel.size = Vector2(200, 44)
	layer.add_child(panel)
	test_slider = HSlider.new()
	test_slider.min_value = 0.0
	test_slider.max_value = 100.0
	test_slider.value = 0.0
	test_slider.custom_minimum_size = Vector2(180, 28)
	test_slider.focus_mode = Control.FOCUS_NONE
	test_slider.scrollable = false
	test_slider.value_changed.connect(func(v: float) -> void: slider_value = v)
	panel.add_child(test_slider)
"

[node name="EdgeOwnEnv" type="Node3D"]
script = SubResource("GDScript_own")

[node name="WorldEnvironment" type="WorldEnvironment" parent="."]
environment = SubResource("Env_own")
compositor = SubResource("Comp_own")

[node name="OwnSun" type="DirectionalLight3D" parent="."]

[node name="OwnCamera" type="Camera3D" parent="."]
current = true

[node name="Cube" type="MeshInstance3D" parent="."]
mesh = SubResource("BoxMesh_own")
""")
	ef.close()

	backend.set_showroom("none")
	await get_tree().process_frame
	var imp_env := backend.import_asset(env_scene_path)
	var eid := str(imp_env.get("asset_id", ""))
	var load_env := await backend.load_asset(eid, "", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var env_inst := backend.stage.get_active_instance()
	var own_cam := env_inst.get_node("OwnCamera") as Camera3D
	var own_sun := env_inst.get_node("OwnSun") as DirectionalLight3D
	var own_we := env_inst.get_node("WorldEnvironment") as WorldEnvironment
	var cam_safe := own_cam != null and not own_cam.current and backend.stage._camera_3d.current
	await get_tree().process_frame
	var viewer_wins := not own_sun.visible and own_we.environment == null and own_we.compositor == null and backend.stage.has_asset_own_environment()
	backend.set_environment({"preset": "asset"})
	await get_tree().process_frame
	var asset_env_restored := own_sun.visible and own_we.environment != null and own_we.compositor != null
	backend.set_environment({"preset": "studio"})
	await get_tree().process_frame
	var studio_env_override := not own_sun.visible and own_we.environment == null and own_we.compositor == null
	backend.set_showroom(_rig_room)
	await get_tree().process_frame
	var room_strips := own_we.environment == null and own_we.compositor == null
	backend.set_showroom("none")
	await get_tree().process_frame
	_check("edge_asset_own_env_viewer_always_wins", bool(load_env.get("ok", false)) and cam_safe and viewer_wins and asset_env_restored and studio_env_override and room_strips, "cam=%s viewer_wins=%s asset=%s studio=%s room=%s" % [str(cam_safe), str(viewer_wins), str(asset_env_restored), str(studio_env_override), str(room_strips)])

	# 6. Nested stage Transform wrapper (position/rotation/scale/drop-to-floor/reset) survives room switches without mutating asset root
	var xf_set := backend.set_asset_transform({
		"position": {"x": 1.2, "y": 1.5, "z": -0.8},
		"rotation_degrees": {"x": 0.0, "y": 45.0, "z": 0.0},
		"uniform_scale": 2.0,
	})
	await get_tree().process_frame
	var root_untouched := (env_inst as Node3D).position.is_equal_approx(Vector3.ZERO) and (env_inst as Node3D).scale.is_equal_approx(Vector3.ONE)
	var xf_scaled := absf(float(xf_set.get("uniform_scale", 0.0)) - 2.0) < 0.01
	var dropped := backend.drop_asset_to_floor()
	var centered := backend.center_asset_xz()
	var bounds_after := backend.stage.get_measured_bounds()
	var bpos: Dictionary = bounds_after.get("position", {})
	var on_floor := absf(float(bpos.get("y", 99.0))) < 0.05
	backend.set_showroom("warehouse")
	await get_tree().process_frame
	var xf_kept_in_room := absf(float(backend.get_asset_transform().get("uniform_scale", 0.0)) - 2.0) < 0.01
	var xf_reset := backend.reset_asset_transform()
	var reset_ok := absf(float(xf_reset.get("uniform_scale", 0.0)) - 1.0) < 0.01
	backend.set_showroom("none")
	await get_tree().process_frame
	_check(
		"edge_nested_asset_transform_wrapper_and_room_persistence",
		root_untouched and xf_scaled and on_floor and xf_kept_in_room and reset_ok and not dropped.is_empty() and not centered.is_empty(),
		"untouched=%s scale2=%s floor=%s kept=%s reset=%s" % [str(root_untouched), str(xf_scaled), str(on_floor), str(xf_kept_in_room), str(reset_ok)]
	)

	var has_xf_tab := shell.find_child("InspectorTab_transform", true, false) != null
	var has_room_tab := shell.find_child("InspectorTab_showroom", true, false) != null
	var no_info_tab := shell.find_child("InspectorTab_info", true, false) == null
	var no_props_tab := shell.find_child("InspectorTab_properties", true, false) == null
	var has_scale_slider := shell.find_child("AssetUniformScaleSlider", true, false) != null
	_check("edge_inspector_settings_and_room_tabs_only", has_xf_tab and has_room_tab and no_info_tab and no_props_tab and has_scale_slider, "xf=%s room=%s no_info=%s slider=%s" % [str(has_xf_tab), str(has_room_tab), str(no_info_tab), str(has_scale_slider)])

	# Drag HSlider inside scene's own CanvasLayer panel without orbiting camera
	var sld: HSlider = env_inst.get("test_slider")
	var sld_rect := sld.get_global_rect()
	var sld_start := vp_rect.position + Vector2(sld_rect.position.x + 8.0, sld_rect.get_center().y)
	var sld_end := vp_rect.position + Vector2(sld_rect.end.x - 8.0, sld_rect.get_center().y)
	var yaw_before_sld := float(backend.stage.get_camera_state().get("yaw", 0.0))
	var sm0 := InputEventMouseMotion.new()
	sm0.position = sld_start
	sm0.global_position = sld_start
	shell.get_viewport().push_input(sm0, true)
	await get_tree().process_frame
	var sb_down := InputEventMouseButton.new()
	sb_down.button_index = MOUSE_BUTTON_LEFT
	sb_down.pressed = true
	sb_down.position = sld_start
	sb_down.global_position = sld_start
	shell.get_viewport().push_input(sb_down, true)
	await get_tree().process_frame
	var sm1 := InputEventMouseMotion.new()
	sm1.position = sld_end
	sm1.global_position = sld_end
	sm1.relative = sld_end - sld_start
	sm1.button_mask = MOUSE_BUTTON_MASK_LEFT
	shell.get_viewport().push_input(sm1, true)
	await get_tree().process_frame
	var sb_up := InputEventMouseButton.new()
	sb_up.button_index = MOUSE_BUTTON_LEFT
	sb_up.pressed = false
	sb_up.position = sld_end
	sb_up.global_position = sld_end
	shell.get_viewport().push_input(sb_up, true)
	await get_tree().process_frame
	var sld_val := float(env_inst.get("slider_value"))
	var yaw_after_sld := float(backend.stage.get_camera_state().get("yaw", 0.0))
	_check("edge_scene_panel_slider_drag_without_orbiting", sld_val > 50.0 and absf(yaw_after_sld - yaw_before_sld) < 0.01, "val=%.1f yaw_delta=%.4f" % [sld_val, absf(yaw_after_sld - yaw_before_sld)])

	# 7. Auto-bundling multi-file project with class_name static factory + := inference (like PixelAsset + PixelAssetPass)
	var ff_proj := tmp_dir.path_join("ff_class_infer_proj")
	DirAccess.make_dir_recursive_absolute(ff_proj.path_join("scripts"))
	var ff_pg := FileAccess.open(ff_proj.path_join("project.godot"), FileAccess.WRITE)
	ff_pg.store_string("config_version=5\n\n[application]\nconfig/name=\"FfClassInferProj\"\n")
	ff_pg.close()
	var ff_pass := FileAccess.open(ff_proj.path_join("scripts/mini_pass.gd"), FileAccess.WRITE)
	ff_pass.store_string("""class_name MiniPassHelper
extends Node

var registered_count: int = 0

static func of(node: Node) -> MiniPassHelper:
	var vp := node.get_viewport()
	if vp.has_meta(&"mini_pass_helper"):
		var existing: MiniPassHelper = vp.get_meta(&"mini_pass_helper")
		if is_instance_valid(existing):
			return existing
	var created := MiniPassHelper.new()
	created.name = "MiniPassHelper"
	vp.set_meta(&"mini_pass_helper", created)
	vp.add_child(created)
	return created

func add_item() -> void:
	registered_count += 1
""")
	ff_pass.close()
	var ff_asset := FileAccess.open(ff_proj.path_join("scripts/mini_asset.gd"), FileAccess.WRITE)
	ff_asset.store_string("""class_name MiniPixelUnit
extends Node3D

var pass_ok: bool = false
var _helper: Node = null

func _ready() -> void:
	var pass_owner := MiniPassHelper.of(self)
	pass_owner.add_item()
	_helper = pass_owner
	pass_ok = pass_owner.registered_count == 1

func _exit_tree() -> void:
	if _helper != null and is_instance_valid(_helper):
		_helper.queue_free()
	_helper = null
""")
	ff_asset.close()
	var ff_sh := FileAccess.open(ff_proj.path_join("scripts/mini_shell.gdshader"), FileAccess.WRITE)
	ff_sh.store_string("shader_type spatial;\nrender_mode unshaded;\nuniform sampler2D pass_tex : filter_nearest;\nvoid fragment() { vec4 c = texelFetch(pass_tex, ivec2(FRAGCOORD.xy), 0); ALBEDO = c.rgb; }\n")
	ff_sh.close()
	var ff_sc := FileAccess.open(ff_proj.path_join("mini_unit.tscn"), FileAccess.WRITE)
	ff_sc.store_string("""[gd_scene load_steps=5 format=3]

[ext_resource type="Script" path="res://scripts/mini_asset.gd" id="1_a"]
[ext_resource type="Shader" path="res://scripts/mini_shell.gdshader" id="2_sh"]

[sub_resource type="ShaderMaterial" id="ShaderMaterial_shell"]
shader = ExtResource("2_sh")

[sub_resource type="BoxMesh" id="BoxMesh_unit"]

[node name="MiniUnit" type="Node3D"]
script = ExtResource("1_a")

[node name="OffscreenModel" type="MeshInstance3D" parent="."]
layers = 1024
mesh = SubResource("BoxMesh_unit")

[node name="PixelShell" type="MeshInstance3D" parent="."]
material_override = SubResource("ShaderMaterial_shell")
mesh = SubResource("BoxMesh_unit")
""")
	ff_sc.close()

	var imp_ff := backend.import_asset(ff_proj.path_join("mini_unit.tscn"))
	var ff_id := str(imp_ff.get("asset_id", ""))
	var load_ff := await backend.load_asset(ff_id, "", true)
	await get_tree().process_frame
	var ff_inst := backend.stage.get_active_instance()
	var ff_ran := ff_inst != null and bool(ff_inst.get("pass_ok"))
	var ff_25d := backend.set_showroom(_rig_room)
	await get_tree().process_frame
	var ff_bstats: Dictionary = (ff_25d.get("showroom", {}) as Dictionary).get("bend_stats", {})
	var ff_skipped_both := int(ff_bstats.get("skipped_custom", 0)) >= 2 and int(ff_bstats.get("wrapped_custom", 0)) == 0
	_check("edge_class_name_static_factory_infer_and_fragcoord_skip", bool(load_ff.get("ok", false)) and ff_ran and ff_skipped_both, "ran=%s bstats=%s" % [str(ff_ran), str(ff_bstats)])
	backend.set_showroom("none")
	await get_tree().process_frame

	var ic_proj := tmp_dir.path_join("inner_class_self_call_proj")
	DirAccess.make_dir_recursive_absolute(ic_proj.path_join("scripts"))
	var ic_pg := FileAccess.open(ic_proj.path_join("project.godot"), FileAccess.WRITE)
	ic_pg.store_string("config_version=5\n\n[application]\nconfig/name=\"InnerClassProj\"\n")
	ic_pg.close()
	var ic_lib := FileAccess.open(ic_proj.path_join("scripts/mini_grid.gd"), FileAccess.WRITE)
	ic_lib.store_string("""class_name MiniGrid
extends RefCounted

const SIDE := 3

static func _cells(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i: int in n:
		out.append(i * SIDE)
	return out

static func build(n: int) -> int:
	var b := Builder.new()
	return b.total(n) + MiniGrid._cells(1).size()

class Builder:
	func total(n: int) -> int:
		var cells := MiniGrid._cells(n)
		var s := 0
		for v: int in cells:
			s += v
		return s + MiniGrid.SIDE
""")
	ic_lib.close()
	var ic_unit := FileAccess.open(ic_proj.path_join("scripts/grid_unit.gd"), FileAccess.WRITE)
	ic_unit.store_string("extends Node3D\n\nvar grid_total: int = 0\n\nfunc _ready() -> void:\n\tgrid_total = MiniGrid.build(3)\n")
	ic_unit.close()
	var ic_sc := FileAccess.open(ic_proj.path_join("grid_unit.tscn"), FileAccess.WRITE)
	ic_sc.store_string("[gd_scene load_steps=3 format=3]\n\n[ext_resource type=\"Script\" path=\"res://scripts/grid_unit.gd\" id=\"1_g\"]\n\n[sub_resource type=\"BoxMesh\" id=\"BoxMesh_g\"]\n\n[node name=\"GridUnit\" type=\"Node3D\"]\nscript = ExtResource(\"1_g\")\n\n[node name=\"Cube\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"BoxMesh_g\")\n")
	ic_sc.close()
	var imp_ic := backend.import_asset(ic_proj.path_join("grid_unit.tscn"))
	var load_ic := await backend.load_asset(str(imp_ic.get("asset_id", "")), "", true)
	await get_tree().process_frame
	var ic_inst := backend.stage.get_active_instance()
	var ic_total := int(ic_inst.get("grid_total")) if ic_inst != null else -1
	_check("edge_class_name_inner_class_calls_outer_static", bool(load_ic.get("ok", false)) and ic_total == 13, "total=%d (want 13)" % ic_total)

	var gpu_scene := tmp_dir.path_join("gpu_shaped_field_with_camera.tscn")
	var wind_scene := tmp_dir.path_join("wind_sway_small_with_camera.tscn")
	var shaped_tpl := """[gd_scene load_steps=6 format=3]

[sub_resource type="GDScript" id="GDScript_cam"]
script/source = "extends Camera3D
@export var target := Vector3(0, 1, 0)
func _process(_d: float) -> void:
	position = Vector3(0, 1, 12)
"

[sub_resource type="Shader" id="Shader_v"]
code = "shader_type spatial;
void vertex() { %s }
"

[sub_resource type="ShaderMaterial" id="Mat_v"]
shader = SubResource("Shader_v")

[sub_resource type="BoxMesh" id="Box_v"]
size = Vector3(%s, %s, %s)

[node name="%s" type="Node3D"]

[node name="Field" type="MeshInstance3D" parent="."]
material_override = SubResource("Mat_v")
mesh = SubResource("Box_v")

[node name="Cam" type="Camera3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 10)
current = true
fov = 45.0
script = SubResource("GDScript_cam")
"""
	var gf := FileAccess.open(gpu_scene, FileAccess.WRITE)
	gf.store_string(shaped_tpl % ["VERTEX = VERTEX * 0.001;", "4000", "4000", "4000", "GpuShapedField"])
	gf.close()
	var wf := FileAccess.open(wind_scene, FileAccess.WRITE)
	wf.store_string(shaped_tpl % ["VERTEX += NORMAL * 0.01;", "1", "1", "1", "WindSway"])
	wf.close()
	var imp_gpu := backend.import_asset(gpu_scene)
	var load_gpu := await backend.load_asset(str(imp_gpu.get("asset_id", "")), "", true)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var gb := backend.stage.get_measured_bounds()
	var gsize: Dictionary = gb.get("size", {})
	var gcenter: Dictionary = gb.get("center", {})
	var gcam := backend.stage.get_camera_state()
	var gpu_ok := str(gb.get("source", "")) == "asset_camera" and float(gsize.get("x", 9999.0)) < 10.0 and absf(float(gcenter.get("y", 99.0)) - 1.0) < 0.05 and absf(float(gcam.get("yaw", 9.0))) < 0.05 and absf(float(gcam.get("pitch", 9.0))) < 0.05 and float(gcam.get("distance", 0.0)) < 40.0
	var set_res := backend.set_camera({"yaw_deg": 90.0, "pitch_deg": 20.0})
	var saved_ok := DiagHarness.write_json(backend.library.preset_path_for(str(imp_gpu.get("asset_id", ""))), {"camera": backend.stage.get_camera_state()})
	backend.unload_asset()
	await get_tree().process_frame
	await backend.load_asset(str(imp_gpu.get("asset_id", "")), "", true)
	for _p: int in 5:
		await get_tree().process_frame
	var kept_cam := backend.stage.get_camera_state()
	var preset_kept := absf(float(kept_cam.get("yaw_deg", 0.0)) - 90.0) < 0.5 and absf(float(kept_cam.get("pitch_deg", 0.0)) - 20.0) < 0.5
	gpu_ok = gpu_ok and preset_kept
	var imp_wind := backend.import_asset(wind_scene)
	var load_wind := await backend.load_asset(str(imp_wind.get("asset_id", "")), "", true)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var wb := backend.stage.get_measured_bounds()
	var wsize: Dictionary = wb.get("size", {})
	var wind_ok := str(wb.get("source", "")) == "geometry" and absf(float(wsize.get("x", 0.0)) - 1.0) < 0.1
	_check("edge_gpu_shaped_asset_frames_from_its_camera", bool(load_gpu.get("ok", false)) and bool(load_wind.get("ok", false)) and gpu_ok and wind_ok, "gpu=%s %s cam=%s preset_kept=%s set=%s saved=%s kept=%s | wind=%s %s" % [str(gpu_ok), JSON.stringify(gb), JSON.stringify(gcam), str(preset_kept), JSON.stringify(set_res), str(saved_ok), JSON.stringify(kept_cam), str(wind_ok), JSON.stringify(wb)])
	backend.set_showroom(_rig_room)
	await get_tree().process_frame

	var late_scene := tmp_dir.path_join("late_uniform_after_mount.tscn")
	var lf := FileAccess.open(late_scene, FileAccess.WRITE)
	lf.store_string("""[gd_scene load_steps=5 format=3]

[sub_resource type="Shader" id="Sh_l"]
code = "shader_type spatial;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
void vertex() { UV = UV; }
void fragment() { ALBEDO = tint.rgb; }
"

[sub_resource type="ShaderMaterial" id="Mat_l"]
shader = SubResource("Sh_l")

[sub_resource type="BoxMesh" id="Box_l"]

[sub_resource type="GDScript" id="Gd_l"]
script/source = "extends Node3D
@export var mat: ShaderMaterial
var _frames: int = 0
func _process(_d: float) -> void:
	_frames += 1
	if _frames == 3:
		mat.set_shader_parameter('tint', Color(0.9, 0.6, 0.1, 1.0))
"

[node name="LateUniform" type="Node3D"]
script = SubResource("Gd_l")
mat = SubResource("Mat_l")

[node name="Cube" type="MeshInstance3D" parent="."]
material_override = SubResource("Mat_l")
mesh = SubResource("Box_l")
""")
	lf.close()
	var imp_late := backend.import_asset(late_scene)
	var load_late := await backend.load_asset(str(imp_late.get("asset_id", "")), "", true)
	for _i: int in 8:
		await get_tree().process_frame
	var late_inst := backend.stage.get_active_instance()
	var late_cube := late_inst.get_node_or_null("Cube") as MeshInstance3D if late_inst != null else null
	var late_mat := late_cube.material_override as ShaderMaterial if late_cube != null else null
	var late_wrapped := late_mat != null and bool(late_mat.get_meta("_wb_custom_wrapped", false))
	var late_tint: Variant = late_mat.get_shader_parameter("tint") if late_mat != null else null
	var late_synced := late_tint is Color and (late_tint as Color).is_equal_approx(Color(0.9, 0.6, 0.1, 1.0))
	var direct_kept := false
	if late_mat != null:
		late_mat.set_shader_parameter("tint", Color(0.2, 0.3, 0.4, 1.0))
		for _j: int in 4:
			await get_tree().process_frame
		var after_direct: Variant = late_mat.get_shader_parameter("tint")
		direct_kept = after_direct is Color and (after_direct as Color).is_equal_approx(Color(0.2, 0.3, 0.4, 1.0))
	_check("edge_25d_wrapped_shader_follows_late_uniform_changes", bool(load_late.get("ok", false)) and late_wrapped and late_synced and direct_kept, "wrapped=%s tint=%s direct_kept=%s" % [str(late_wrapped), str(late_tint), str(direct_kept)])

	var floor_scene := tmp_dir.path_join("plain_floor_with_camera.tscn")
	var flf := FileAccess.open(floor_scene, FileAccess.WRITE)
	flf.store_string("""[gd_scene load_steps=4 format=3]

[sub_resource type="GDScript" id="GDScript_fc"]
script/source = "extends Camera3D
@export var target := Vector3(0, 1, 0)
"

[sub_resource type="BoxMesh" id="Box_floor"]
size = Vector3(60, 0.5, 60)

[sub_resource type="BoxMesh" id="Box_hero"]

[node name="PlainFloor" type="Node3D"]

[node name="Floor" type="MeshInstance3D" parent="."]
mesh = SubResource("Box_floor")

[node name="Hero" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 0)
mesh = SubResource("Box_hero")

[node name="Cam" type="Camera3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 10)
fov = 45.0
script = SubResource("GDScript_fc")
""")
	flf.close()
	var imp_floor := backend.import_asset(floor_scene)
	var load_floor := await backend.load_asset(str(imp_floor.get("asset_id", "")), "", true)
	for _k: int in 6:
		await get_tree().process_frame
	backend.frame_camera(".")
	await get_tree().process_frame
	var fb := backend.stage.get_measured_bounds()
	_check("edge_25d_room_bend_does_not_fake_shader_shaped_bounds", bool(load_floor.get("ok", false)) and str(fb.get("source", "")) == "geometry", JSON.stringify(fb))

	# 8. Room lighting controls: Single Key Light + Bloom in 2.5D, Warehouse, and Studio Grid
	var room_25d_1lit := backend.set_showroom_property("single_key_light", true)
	var room_25d_nobloom := backend.set_showroom_property("bloom_enabled", false)
	var room_25d_rig := backend.stage.get_showroom_instance() as Miniature25DRig
	var room_25d_light_ok := bool(room_25d_1lit.get("ok", false)) and bool(room_25d_nobloom.get("ok", false)) and room_25d_rig != null and not room_25d_rig._cool_fill.visible and not room_25d_rig._rim_light.visible and not room_25d_rig._world_env.environment.glow_enabled
	backend.set_showroom("warehouse")
	await get_tree().process_frame
	var wh_1lit := backend.set_showroom_property("single_key_light", true)
	var wh_inst2 := backend.stage.get_showroom_instance()
	var wh_light_ok := bool(wh_1lit.get("ok", false)) and wh_inst2 != null and not (wh_inst2.get("_bounce") as Light3D).visible
	backend.set_showroom("none")
	await get_tree().process_frame
	backend.set_environment({"single_key_light": true, "bloom": false})
	await get_tree().process_frame
	var st_light_ok := not backend.stage._fill_light.visible and not backend.stage._rim_light.visible and not backend.stage._studio_env.glow_enabled
	backend.set_environment({"single_key_light": false, "bloom": true})
	_check("edge_room_single_key_light_and_bloom_controls", room_25d_light_ok and wh_light_ok and st_light_ok, "25d=%s wh=%s studio=%s" % [str(room_25d_light_ok), str(wh_light_ok), str(st_light_ok)])

	# 9. External C# (.NET) Godot project auto-bundle, dotnet compile, preflight probe, live instantiation, and clean teardown
	var cs_proj := tmp_dir.path_join("cs_dotnet_proj")
	DirAccess.make_dir_recursive_absolute(cs_proj.path_join("src"))
	DirAccess.make_dir_recursive_absolute(cs_proj.path_join("scenes"))
	var cs_pg := FileAccess.open(cs_proj.path_join("project.godot"), FileAccess.WRITE)
	cs_pg.store_string("config_version=5\n\n[application]\nconfig/name=\"CsTestProj\"\nconfig/features=PackedStringArray(\"4.7\", \"C#\")\n\n[dotnet]\nproject/assembly_name=\"CsTestProj\"\n")
	cs_pg.close()
	var cs_csproj := FileAccess.open(cs_proj.path_join("CsTestProj.csproj"), FileAccess.WRITE)
	cs_csproj.store_string("<Project Sdk=\"Godot.NET.Sdk/4.7.2\">\n  <PropertyGroup>\n    <TargetFramework>net8.0</TargetFramework>\n    <EnableDynamicLoading>true</EnableDynamicLoading>\n    <Nullable>disable</Nullable>\n  </PropertyGroup>\n</Project>\n")
	cs_csproj.close()
	var cs_helper := FileAccess.open(cs_proj.path_join("src/CsMath.cs"), FileAccess.WRITE)
	cs_helper.store_string("namespace CsTestProj;\npublic static class CsMath { public static int Triple(int x) => x * 3; }\n")
	cs_helper.close()
	var cs_node := FileAccess.open(cs_proj.path_join("src/CsHero.cs"), FileAccess.WRITE)
	cs_node.store_string("""using Godot;

namespace CsTestProj;

public partial class CsHero : Node3D
{
	[Export]
	public int SeedVal { get; set; } = 7;

	public int Computed { get; private set; } = 0;

	public override void _Ready()
	{
		Computed = CsMath.Triple(SeedVal);
		var mi = new MeshInstance3D { Name = "CsCube", Mesh = new BoxMesh() };
		AddChild(mi);
	}
}
""")
	cs_node.close()
	var cs_sc := FileAccess.open(cs_proj.path_join("scenes/cs_hero.tscn"), FileAccess.WRITE)
	cs_sc.store_string("""[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://src/CsHero.cs" id="1_cs"]

[node name="CsHero" type="Node3D"]
script = ExtResource("1_cs")
SeedVal = 9
""")
	cs_sc.close()

	var imp_cs := backend.import_asset(cs_proj.path_join("scenes/cs_hero.tscn"))
	var csid := str(imp_cs.get("asset_id", ""))
	var load_cs := await backend.load_asset(csid, "", false)
	await get_tree().process_frame
	var cs_inst := backend.stage.get_active_instance()
	var cs_raw: Variant = cs_inst.get("Computed") if cs_inst != null else null
	var cs_comp := int(cs_raw) if (cs_raw is int or cs_raw is float) else 0
	_check(
		"edge_csharp_dotnet_project_auto_bundle_preflight_and_load",
		bool(imp_cs.get("ok", false)) and bool(load_cs.get("ok", false)) and cs_comp == 27,
		"imp=%s load=%s computed=%d err=%s" % [str(imp_cs.get("ok", false)), str(load_cs.get("ok", false)), cs_comp, str(load_cs.get("error", ""))]
	)

	# 10. Auto-bundling project with const res:// string + binary .scn referencing external .tres material (like luchador-wrestler)
	var bin_proj := tmp_dir.path_join("bin_scn_proj")
	DirAccess.make_dir_recursive_absolute(bin_proj.path_join("assets"))
	DirAccess.make_dir_recursive_absolute(bin_proj.path_join("scripts"))
	var bp_pg := FileAccess.open(bin_proj.path_join("project.godot"), FileAccess.WRITE)
	bp_pg.store_string("config_version=5\n\n[application]\nconfig/name=\"BinScnProj\"\n")
	bp_pg.close()
	var bp_mat := StandardMaterial3D.new()
	bp_mat.albedo_color = Color(0.85, 0.25, 0.2, 1.0)
	var sub_root := Node3D.new()
	sub_root.name = "HeroModel"
	var sub_mi := MeshInstance3D.new()
	sub_mi.name = "Mesh"
	var sub_box := BoxMesh.new()
	sub_box.material = bp_mat
	sub_mi.mesh = sub_box
	sub_root.add_child(sub_mi)
	sub_mi.owner = sub_root
	var sub_ps := PackedScene.new()
	sub_ps.pack(sub_root)
	ResourceSaver.save(sub_ps, bin_proj.path_join("assets/hero_model.scn"))
	sub_root.free()
	var bp_gd := FileAccess.open(bin_proj.path_join("scripts/loader.gd"), FileAccess.WRITE)
	bp_gd.store_string("extends Node3D\nconst MODEL_PATH := \"res://assets/hero_model.scn\"\nvar loaded_ok := false\nfunc _ready() -> void:\n\tvar ps := load(MODEL_PATH) as PackedScene\n\tif ps != null:\n\t\tvar inst := ps.instantiate()\n\t\tadd_child(inst)\n\t\tloaded_ok = inst != null\n")
	bp_gd.close()
	var bp_sc := FileAccess.open(bin_proj.path_join("main.tscn"), FileAccess.WRITE)
	bp_sc.store_string("[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Script\" path=\"res://scripts/loader.gd\" id=\"1\"]\n\n[node name=\"BinMain\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	bp_sc.close()
	var imp_bp := backend.import_asset(bin_proj.path_join("main.tscn"))
	var bpid := str(imp_bp.get("asset_id", ""))
	var load_bp := await backend.load_asset(bpid, "", true)
	await get_tree().process_frame
	var bp_inst := backend.stage.get_active_instance()
	var bp_ok := bool(imp_bp.get("ok", false)) and bool(load_bp.get("ok", false)) and bp_inst != null and bool(bp_inst.get("loaded_ok"))
	_check("edge_const_res_string_and_binary_scn_auto_bundle", bp_ok, "imp=%s load=%s ok=%s" % [str(imp_bp.get("ok", false)), str(load_bp.get("ok", false)), str(bp_ok)])

	# 11. RenderingDevice Control asset like the Cinder Rose viewer: data path only named in a JSON file, full-rect root, preflight on
	var rd_proj := tmp_dir.path_join("rd_control_proj")
	DirAccess.make_dir_recursive_absolute(rd_proj.path_join("data"))
	var rd_pg := FileAccess.open(rd_proj.path_join("project.godot"), FileAccess.WRITE)
	rd_pg.store_string("config_version=5\n\n[application]\nconfig/name=\"RdControlProj\"\n")
	rd_pg.close()
	var rd_cfg := FileAccess.open(rd_proj.path_join("data/cfg.json"), FileAccess.WRITE)
	rd_cfg.store_string("{\"blob\": \"res://data/blob.vol\"}")
	rd_cfg.close()
	var rd_blob_bytes := PackedByteArray()
	rd_blob_bytes.resize(1234)
	rd_blob_bytes.fill(7)
	var rd_blob := FileAccess.open(rd_proj.path_join("data/blob.vol"), FileAccess.WRITE)
	rd_blob.store_buffer(rd_blob_bytes)
	rd_blob.close()
	var rd_gd := FileAccess.open(rd_proj.path_join("rd_view.gd"), FileAccess.WRITE)
	rd_gd.store_string("""extends Control
const CFG := "res://data/cfg.json"
var blob_size := -1
var spirv_ok := false
func _ready() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CFG))
	blob_size = FileAccess.get_file_as_bytes(str(cfg["blob"])).size()
	var rd := RenderingServer.get_rendering_device()
	var src := RDShaderSource.new()
	src.source_compute = "#version 450\\nlayout(local_size_x = 1) in;\\nvoid main() {}\\n"
	spirv_ok = rd.shader_compile_spirv_from_source(src).compile_error_compute.is_empty()
""")
	rd_gd.close()
	var rd_sc := FileAccess.open(rd_proj.path_join("rd_view.tscn"), FileAccess.WRITE)
	rd_sc.store_string("[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Script\" path=\"res://rd_view.gd\" id=\"1\"]\n\n[node name=\"RdView\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\ngrow_horizontal = 2\ngrow_vertical = 2\nscript = ExtResource(\"1\")\n")
	rd_sc.close()
	var imp_rd := backend.import_asset(rd_proj.path_join("rd_view.tscn"))
	var load_rd := await backend.load_asset(str(imp_rd.get("asset_id", "")), "", false)
	await get_tree().process_frame
	await get_tree().process_frame
	var rd_inst := backend.stage.get_active_instance()
	var rd_ctrl := rd_inst as Control
	var rd_vp := Vector2(backend.stage.viewport.size)
	var rd_ok := bool(load_rd.get("ok", false)) and rd_ctrl != null and bool(rd_ctrl.get("spirv_ok"))
	_check("edge_rendering_device_asset_skips_headless_probe_and_loads", rd_ok, "load=%s err=%s" % [str(load_rd.get("ok", false)), str(load_rd.get("error", ""))])
	var rd_blob_size := int(rd_ctrl.get("blob_size")) if rd_ctrl != null else -1
	_check("edge_res_path_named_only_in_json_is_bundled", rd_blob_size == 1234, "blob_size=%d" % rd_blob_size)
	var rd_fill_ok := rd_ctrl != null and rd_ctrl.size.is_equal_approx(rd_vp) and rd_ctrl.get_global_transform_with_canvas().origin.is_equal_approx(Vector2.ZERO)
	_check("edge_full_rect_control_asset_fills_preview", rd_fill_ok, "size=%s vp=%s origin=%s" % [str(rd_ctrl.size if rd_ctrl != null else Vector2.ZERO), str(rd_vp), str(rd_ctrl.get_global_transform_with_canvas().origin if rd_ctrl != null else Vector2.ZERO)])

	backend.unload_asset()
	PreviewProcessManager._remove_dir_recursive(tmp_dir)

func _test_export_preservation_and_automation_security(backend: StudioBackend, assets_dir: String) -> void:
	var orig := assets_dir.path_join("roman_warrior.tscn")
	var orig_hash := StudioContracts.compute_file_sha256(orig)
	var imp := backend.import_asset(orig)
	var aid := str(imp["asset_id"])
	var export_dst := backend.settings.data_dir.path_join("exports").path_join("exported_prop.tscn")
	var exp_res := backend.export_asset(aid, export_dst)
	var exp_hash := StudioContracts.compute_file_sha256(export_dst)
	_check("export_preserves_original_bytes", bool(exp_res.get("ok", false)) and orig_hash == exp_hash, "hash_match=%s" % str(orig_hash == exp_hash))

	var api_status := await backend.automation.dispatch_command("status", {})
	var api_list := await backend.automation.dispatch_command("list", {})
	var api_bad_path := await backend.automation.dispatch_command("screenshot", {"path": "C:/Windows/Temp/unauthorized_shot.png"})
	_check("automation_dispatch_and_path_guard", bool(api_status.get("ok", false)) and bool(api_list.get("ok", false)) and not bool(api_bad_path.get("ok", true)), str(api_bad_path.get("error", "")))

func _test_http_tcp_server_auth(backend: StudioBackend) -> void:
	var start_res := backend.automation.start_server(0)
	var port := int(start_res.get("port", 0))
	var unauth_code := await _http_post_raw(port, "/api/v1/status", "{}", "")
	var auth_code := await _http_post_raw(port, "/api/v1/status", "{}", backend.security.get_api_token())
	backend.automation.stop_server()
	_check("http_tcp_auth_enforcement", unauth_code == 401 and auth_code == 200, "unauth=%d auth=%d" % [unauth_code, auth_code])

func _http_post_raw(port: int, path: String, body: String, token: String) -> int:
	if port <= 0:
		return 0
	var client := StreamPeerTCP.new()
	if client.connect_to_host("127.0.0.1", port) != OK:
		return 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		client.poll()
		if client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		await get_tree().process_frame
	if client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return 0
	var auth_line := ("Authorization: Bearer %s\r\n" % token) if token != "" else ""
	var req := "POST %s HTTP/1.1\r\nHost: 127.0.0.1\r\n%sContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [
		path, auth_line, body.to_utf8_buffer().size(), body,
	]
	client.put_data(req.to_utf8_buffer())
	var raw := PackedByteArray()
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		client.poll()
		var st := client.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			break
		var avail := client.get_available_bytes()
		if avail > 0:
			var got := client.get_data(avail)
			if int(got[0]) == OK:
				raw.append_array(got[1] as PackedByteArray)
		await get_tree().process_frame
	client.disconnect_from_host()
	var txt := raw.get_string_from_utf8()
	var first_line := txt.split("\r\n")[0] if txt.contains("\r\n") else txt
	var parts := first_line.split(" ")
	return int(parts[1]) if parts.size() >= 2 else 0

func _test_frontend_deck_safety(shell: StudioShell, backend: StudioBackend) -> void:
	var sliders := shell.find_children("*", "Slider", true, false)
	var bad_sliders := 0
	for n: Node in sliders:
		var sl := n as Slider
		if sl.focus_mode != Control.FOCUS_NONE or sl.scrollable:
			bad_sliders += 1
	_check("frontend_deck_sliders_safe", sliders.size() > 0 and bad_sliders == 0, "sliders=%d bad=%d" % [sliders.size(), bad_sliders])
	var has_min := shell.find_child("WindowMinimizeButton", true, false) != null
	var has_mode := shell.find_child("WindowModeButton", true, false) != null
	var has_close := shell.find_child("WindowCloseButton", true, false) != null
	_check("frontend_window_controls_present", has_min and has_mode and has_close, "min=%s mode=%s close=%s" % [str(has_min), str(has_mode), str(has_close)])

	backend.set_showroom(_rig_room)
	shell._inspector_panel.open_showroom_tab()
	await get_tree().process_frame
	await get_tree().process_frame
	var no_cam_buttons := shell.find_child("RoomRefViewButton", true, false) == null and shell.find_child("RoomFrameAssetButton", true, false) == null
	var room_texts := PackedStringArray()
	for rb: Node in shell._inspector_panel.find_children("*", "Button", true, false):
		room_texts.append((rb as Button).text)
	no_cam_buttons = no_cam_buttons and not room_texts.has("25m Ref View") and not room_texts.has("Frame Asset")
	var cam_moved := backend.set_camera({"target": Vector3(0.0, 0.8, -9.0)})
	await get_tree().process_frame
	var rig := backend.stage.get_showroom_instance() as Miniature25DRig
	var bend_tracks_cam := rig != null and absf(rig._last_bend_origin.z - (-9.0)) < 0.05
	var key_r := InputEventKey.new()
	key_r.keycode = KEY_R
	key_r.pressed = true
	shell._unhandled_key_input(key_r)
	await get_tree().process_frame
	var r_key_returned := absf(float(backend.stage.get_camera_state()["distance"]) - 25.0) < 0.1 and absf(rig._last_bend_origin.z) < 0.05
	backend.set_showroom("none")
	await get_tree().process_frame
	_check("frontend_25d_ui_flow_and_bend_tracking", no_cam_buttons and bend_tracks_cam and r_key_returned, "no_cam_buttons=%s track=%s r_key=%s target=%s" % [str(no_cam_buttons), str(bend_tracks_cam), str(r_key_returned), str(cam_moved.get("target"))])

	var standalone_rig := (load("res://_studio/showrooms/25d_miniature.tscn") as PackedScene).instantiate() as Miniature25DRig
	add_child(standalone_rig)
	await get_tree().process_frame
	var rig_ok := standalone_rig != null and standalone_rig.get_node_or_null("AssetSlot") != null and standalone_rig.get_node_or_null("RigCamera") != null and standalone_rig.get_node_or_null("KeySun") != null
	var bd_ok := true
	for bd_key: String in ["coastal_cliff", "sun_terrace", "gorge_bridge", "gothic_veranda", "storefronts"]:
		var br: Dictionary = standalone_rig.set_backdrop(bd_key)
		await get_tree().process_frame
		bd_ok = bd_ok and bool(br.get("ok", false)) and bool(standalone_rig.get_backdrop_state().get("active", false)) and not standalone_rig._stage_ground.visible
	standalone_rig.set_backdrop("none")
	await get_tree().process_frame
	bd_ok = bd_ok and not bool(standalone_rig.get_backdrop_state().get("active", true)) and standalone_rig._stage_ground.visible
	remove_child(standalone_rig)
	standalone_rig.free()
	_check("25d_rig_reusable_standalone_and_backdrops", rig_ok and bd_ok, "rig=%s backdrops=%s" % [str(rig_ok), str(bd_ok)])

func _test_rooms_settings_tab_and_pixel_pass(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	var imp := backend.import_asset(assets_dir.path_join("roman_warrior.tscn"))
	await backend.load_asset(str(imp["asset_id"]), "", true)
	await get_tree().process_frame
	var names: Array[String] = []
	for sr: Dictionary in backend.list_showrooms():
		names.append(str(sr.get("name", "")))
	var list_ok := names.has("Trophy") and not names.has("2.5D Miniature") and not names.has("2.5D Plinth") and not names.has("Gallery Plinth (Custom .tscn)") and names.has("2.5D Coastal Cliff") and names.has("2.5D Sun Terrace") and names.has("2.5D Gothic Veranda") and names.has("2.5D Storefronts")
	_check("rooms_trophy_builtin_and_miniature_plinth_removed", list_ok, ", ".join(names))

	backend.set_showroom(assets_dir.get_base_dir().path_join("showrooms/25d_gothic_veranda.tscn"))
	await get_tree().process_frame
	await get_tree().process_frame
	var goth := backend.stage.get_showroom_instance()
	var goth_ok := goth != null and absf(float(goth.get("bend_amount")) - 1.14) < 0.001 and absf(float(goth.get("dof_blur")) - 0.33) < 0.001 and absf(float(goth.get("sharp_depth")) - 0.03) < 0.001 and int(goth.get("backdrop_preset")) == 4
	_check("gothic_veranda_starts_with_user_tuned_bend_and_dof", goth_ok, "bend=%s blur=%s sharp=%s preset=%s" % [str(goth.get("bend_amount")) if goth != null else "-", str(goth.get("dof_blur")) if goth != null else "-", str(goth.get("sharp_depth")) if goth != null else "-", str(goth.get("backdrop_preset")) if goth != null else "-"])
	backend.set_showroom("none")
	await get_tree().process_frame

	backend.set_showroom("warehouse")
	await get_tree().process_frame
	var wh := backend.stage.get_showroom_instance()
	wh.call("configure_for_asset", Vector3.ZERO, 9.0, 0.0, true)
	var hall_big := (wh.get("_set") as Node3D).scale
	wh.call("configure_for_asset", Vector3.ZERO, 0.3, 0.0, true)
	var hall_small := (wh.get("_set") as Node3D).scale
	_check("warehouse_hall_keeps_its_scale", hall_big.is_equal_approx(Vector3.ONE) and hall_small.is_equal_approx(Vector3.ONE), "big=%s small=%s" % [str(hall_big), str(hall_small)])

	var insp := shell._inspector_panel
	var vpp := shell._viewport_panel
	insp.open_showroom_tab()
	backend.set_showroom("none")
	await get_tree().process_frame
	await get_tree().process_frame
	var w_studio := vpp.size.x
	var trophy := backend.set_showroom("trophy")
	await get_tree().process_frame
	await get_tree().process_frame
	var w_trophy := vpp.size.x
	var room_btns := insp.find_children("RoomButton_*", "Button", true, false).size()
	_check("trophy_room_keeps_viewport_width_and_room_buttons", bool(trophy.get("ok", false)) and absf(w_studio - w_trophy) < 0.5 and room_btns >= 5, "studio=%.0f trophy=%.0f buttons=%d" % [w_studio, w_trophy, room_btns])

	var settings_tab := insp.find_child("InspectorTab_transform", true, false) as Button
	insp._set_tab("transform")
	await get_tree().process_frame
	var px_slider := insp.find_child("PixelPassSlider", true, false) as HSlider
	var default_off := px_slider != null and int(px_slider.value) == 1 and int(backend.stage.get_environment_state().get("pixel_size", 0)) == 1
	var cont: SubViewportContainer = vpp._vp_container
	var sub := backend.get_preview_viewport()
	var cam := backend.stage.get_viewport_node().get_camera_3d()
	var blocks_off := await _uniform_block_share(sub, 4)
	if px_slider != null:
		px_slider.value = 4.0
	for _i: int in 4:
		await get_tree().process_frame
	var blocks_on := await _uniform_block_share(sub, 4)
	var eff := backend.stage.get_pixel_pass_effect()
	var on_ok := cont.stretch_shrink == 1 and sub.size == Vector2i(cont.size) and cam != null and cam.compositor != null and int(eff.get("pixel_size")) == 4 and str(eff.get("compile_error")) == "" and blocks_on > 0.9 and blocks_on > blocks_off + 0.2
	var on_detail := "shrink=%d cont=%s sub=%s blocks_off=%.2f blocks_on=%.2f err=%s" % [cont.stretch_shrink, str(cont.size), str(sub.size), blocks_off, blocks_on, str(eff.get("compile_error"))]
	if px_slider != null:
		px_slider.value = 1.0
	await get_tree().process_frame
	await get_tree().process_frame
	var off_ok := cam != null and cam.compositor == null and sub.size == Vector2i(cont.size)
	_check("settings_tab_pixel_pass_full_res_off_by_default_and_integer", settings_tab != null and settings_tab.text == "Settings" and default_off and on_ok and off_ok, on_detail)

	var leftover := 0
	for n: Node in shell.find_children("*", "Label", true, false):
		var t := str((n as Label).text)
		if t.begins_with("Dist ") or t.contains("Moves, rotates") or t.contains("stay nested inside") or t.begins_with("Select and load a .tscn"):
			leftover += 1
	_check("inspector_explanations_and_camera_readout_removed", leftover == 0, "leftover=%d" % leftover)
	backend.set_showroom("none")
	await get_tree().process_frame

func _make_textured_model_root() -> Node3D:
	var root := Node3D.new()
	root.name = "Crate"
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y: int in 8:
		for x: int in 8:
			img.set_pixel(x, y, Color(0.9, 0.2, 0.1) if (x + y) % 2 == 0 else Color(0.1, 0.3, 0.9))
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	var mi := MeshInstance3D.new()
	mi.name = "CrateMesh"
	var bm := BoxMesh.new()
	bm.size = Vector3(1.0, 0.8, 1.0)
	bm.material = mat
	mi.mesh = bm
	root.add_child(mi)
	mi.owner = root
	return root

func _model_mesh_report(inst: Node) -> Dictionary:
	var meshes := 0
	var textured := 0
	if inst == null:
		return {"meshes": 0, "textured": 0}
	for n: Node in inst.find_children("*", "MeshInstance3D", true, false):
		var m := (n as MeshInstance3D).mesh
		if m == null:
			continue
		meshes += 1
		for s: int in m.get_surface_count():
			var sm := (n as MeshInstance3D).get_active_material(s)
			if sm is BaseMaterial3D and (sm as BaseMaterial3D).albedo_texture != null:
				textured += 1
	return {"meshes": meshes, "textured": textured}

func _test_gltf_model_import(backend: StudioBackend) -> void:
	var tmp_dir := OS.get_user_data_dir().path_join("_tmp_gltf_%d" % OS.get_process_id())
	PreviewProcessManager._remove_dir_recursive(tmp_dir)
	DirAccess.make_dir_recursive_absolute(tmp_dir.path_join("Model Files"))
	var root := _make_textured_model_root()
	var glb_path := tmp_dir.path_join("Test Crate.glb")
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var e1 := doc.append_from_scene(root, st)
	var w1 := doc.write_to_filesystem(st, glb_path) if e1 == OK else e1
	var gltf_path := tmp_dir.path_join("Model Files/crate_split.gltf")
	var doc2 := GLTFDocument.new()
	var st2 := GLTFState.new()
	var e2 := doc2.append_from_scene(root, st2)
	var w2 := doc2.write_to_filesystem(st2, gltf_path) if e2 == OK else e2
	root.free()
	var bin_moved := false
	var gj: Variant = JSON.parse_string(FileAccess.get_file_as_string(gltf_path))
	if gj is Dictionary and (gj as Dictionary).has("buffers"):
		var buf: Dictionary = ((gj as Dictionary)["buffers"] as Array)[0]
		var bin_name := str(buf.get("uri", "")).uri_decode()
		if bin_name != "" and DirAccess.rename_absolute(tmp_dir.path_join("Model Files").path_join(bin_name), tmp_dir.path_join(bin_name)) == OK:
			buf["uri"] = "../" + bin_name
			var gf := FileAccess.open(gltf_path, FileAccess.WRITE)
			gf.store_string(JSON.stringify(gj, "  ", false, true))
			gf.close()
			bin_moved = true
	_check("gltf_test_models_written", w1 == OK and w2 == OK and bin_moved, "glb=%d gltf=%d bin_moved=%s" % [w1, w2, str(bin_moved)])

	var imp := backend.import_asset(glb_path)
	var aid := str(imp.get("asset_id", ""))
	var entry := backend.library.get_entry(aid)
	var lres: Dictionary = await backend.load_asset(aid)
	for _i: int in 3:
		await get_tree().process_frame
	var rep := _model_mesh_report(backend.stage.get_active_instance())
	_check("glb_import_loads_textured_mesh", bool(imp.get("ok", false)) and bool(lres.get("ok", false)) and str(entry.get("original_scene_path", "")) == StudioContracts.normalize_path(glb_path) and int(rep["meshes"]) >= 1 and int(rep["textured"]) >= 1, "imp=%s load=%s rep=%s" % [str(imp.get("error", "ok")), str(lres.get("error", "ok")), str(rep)])

	var re := await backend.reload_asset(aid)
	for _i: int in 2:
		await get_tree().process_frame
	var rep_re := _model_mesh_report(backend.stage.get_active_instance())
	var reimp := backend.import_asset(glb_path)
	_check("glb_reload_and_reimport_keep_one_entry", bool(re.get("ok", false)) and int(rep_re["textured"]) >= 1 and str(reimp.get("asset_id", "")) == aid, "reload=%s again=%s" % [str(re.get("error", "ok")), str(reimp.get("asset_id", ""))])

	var imp2 := backend.import_asset(gltf_path)
	_check("gltf_rejects_buffer_outside_model_folder", bin_moved and not bool(imp2.get("ok", true)) and str(imp2.get("error", "")).contains("escapes model directory"), str(imp2.get("error", "")))
	var buffer: Dictionary = gj.buffers[0]
	var filename := str(buffer.uri).get_file()
	DirAccess.rename_absolute(tmp_dir.path_join(filename), gltf_path.get_base_dir().path_join(filename))
	buffer.uri = filename
	_write_file(gltf_path,JSON.stringify(gj))
	imp2 = backend.import_asset(gltf_path)
	var lres2: Dictionary = await backend.load_asset(str(imp2.get("asset_id", "")), "", true)
	for _i: int in 3:
		await get_tree().process_frame
	var rep2 := _model_mesh_report(backend.stage.get_active_instance())
	var br: Dictionary = imp2.get("bundle_report", {})
	_check("gltf_import_with_sibling_buffer", bool(imp2.get("ok", false)) and bool(lres2.get("ok", false)) and (br.get("missing_refs", []) as Array).is_empty() and int(rep2["meshes"]) >= 1 and int(rep2["textured"]) >= 1, "imp=%s load=%s rep=%s warnings=%s" % [str(imp2.get("error", "ok")), str(lres2.get("error", "ok")), str(rep2), str(br.get("warnings", []))])

	var junk := tmp_dir.path_join("junk.glb")
	var jf := FileAccess.open(junk, FileAccess.WRITE)
	jf.store_string("this is not a model")
	jf.close()
	var jimp := backend.import_asset(junk)
	_check("glb_import_rejects_non_gltf_file", not bool(jimp.get("ok", true)) and str(jimp.get("error", "")).contains("glTF"), str(jimp.get("error", "")))

	backend.unload_asset()
	for id_rm: String in [aid, str(imp2.get("asset_id", ""))]:
		if id_rm != "":
			backend.remove_asset(id_rm)
	PreviewProcessManager._remove_dir_recursive(tmp_dir)

func _gizmo_drag(shell: StudioShell, start: Vector2, finish: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = start
	move.global_position = start
	shell.get_viewport().push_input(move, true)
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.position = start
	button.global_position = start
	button.pressed = true
	shell.get_viewport().push_input(button, true)
	move.position = finish
	move.global_position = finish
	move.relative = finish - start
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	shell.get_viewport().push_input(move, true)
	button.position = finish
	button.global_position = finish
	button.pressed = false
	shell.get_viewport().push_input(button, true)

func _test_gizmo_drag(shell: StudioShell, backend: StudioBackend) -> void:
	var gizmo := shell._viewport_panel._gizmo
	var move := shell.find_child("MoveTool", true, false) as Button
	var rotate := shell.find_child("RotateTool", true, false) as Button
	var camera := backend.stage.get_camera_state()
	move.button_pressed = true
	var path := gizmo._paths[0]
	var start := path[0].lerp(path[1], 0.7)
	_gizmo_drag(shell, start, start + (path[1] - path[0]).normalized() * 15.0)
	var pos: Vector3 = StudioContracts.json_to_variant(backend.get_asset_transform()["position"], TYPE_VECTOR3)
	_check("gizmo_drag_moves_only_x", pos.x > 0.0 and is_zero_approx(pos.y) and is_zero_approx(pos.z), str(pos))
	rotate.button_pressed = true
	var ring := gizmo._paths[1]
	for i in 64:
		if gizmo._pick(ring[i]) == 1:
			_gizmo_drag(shell, ring[i], ring[(i + 8) % 64])
			break
	var rot: Vector3 = StudioContracts.json_to_variant(backend.get_asset_transform()["rotation_degrees"], TYPE_VECTOR3)
	_check("gizmo_ring_rotates_only_y", absf(rot.y) > 1.0 and absf(rot.x) < 0.01 and absf(rot.z) < 0.01, str(rot))
	rotate.button_pressed = false
	_check("gizmo_tools_toggle_off_and_camera_stays", not gizmo.visible and not move.button_pressed and camera == backend.stage.get_camera_state(), str(gizmo.mode))
	backend.reset_asset_transform()

func _has_glass(ci: CanvasItem) -> bool:
	var m := ci.material as ShaderMaterial
	return m != null and m.shader == StudioTheme.GLASS_SHADER

func _notch_buttons_inside(notch: TopBar) -> Array:
	var outside: Array = []
	var lo := notch.global_position.x + TopBar.SLANT
	var hi := notch.global_position.x + notch.size.x - TopBar.SLANT
	for c: Node in notch.find_child("NotchRow", false, false).get_children():
		var ctl := c as Control
		if ctl == null or not ctl.visible:
			continue
		var r := ctl.get_global_rect()
		if r.position.x < lo - 0.5 or r.end.x > hi + 0.5:
			outside.append("%s %s" % [ctl.name, str(r)])
	return outside

func _test_glass_shell_and_docks(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	backend.unload_asset()
	await _frames(3)
	var empty_w := shell._top_bar.size.x
	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	await _frames(3)
	var outside := _notch_buttons_inside(shell._top_bar)
	var centred := absf(shell._top_bar.position.x + shell._top_bar.size.x * 0.5 - shell.size.x * 0.5) <= 1.0
	_check("notch_fits_its_buttons_after_load", outside.is_empty() and centred and shell._top_bar.size.x > empty_w, "outside=%s width %.0f -> %.0f centred=%s" % [str(outside), empty_w, shell._top_bar.size.x, str(centred)])
	shell.set_open_panels(PackedStringArray(["left", "right", "bottom"]))
	for _i: int in 3:
		await get_tree().process_frame
	var w := shell.size.x
	_test_gizmo_drag(shell, backend)
	var cont: SubViewportContainer = shell._viewport_panel._vp_container
	var full_vp := absf(cont.size.x - w) < 1.0 and absf(cont.size.y - shell.size.y) < 1.0
	var notch := shell._top_bar
	var notch_ok := notch.visible and notch.position.y == 0.0 and absf(notch.position.x + notch.size.x * 0.5 - w * 0.5) <= 1.0 and notch.size.x < w * 0.75
	var docks_notch := true
	for d: GlassDock in [shell._dock_left, shell._dock_right, shell._dock_bottom]:
		var body := d.find_child("NotchPanel", false, false) as PanelContainer
		docks_notch = docks_notch and body != null and body.material == null and d.material == null and body.get_theme_stylebox("panel") is StyleBoxEmpty and d.outline().size() >= 3
	var h := shell.size.y
	var lr := shell._dock_left.get_global_rect()
	var rr := shell._dock_right.get_global_rect()
	var br := shell._dock_bottom.get_global_rect()
	var flush := absf(lr.position.x) < 0.5 and absf(rr.end.x - w) < 0.5 and absf(br.end.y - h) < 0.5 and absf(br.get_center().x - w * 0.5) <= 1.0 and br.position.x >= lr.end.x and br.end.x <= rr.position.x
	var close_btn := shell.find_child("WindowCloseButton", true, false) as Button
	var wc_ok := close_btn != null and close_btn.material == null and close_btn.get_theme_stylebox("normal") is StyleBoxEmpty and close_btn.get_theme_stylebox("hover") is StyleBoxEmpty and close_btn.get_global_rect().end.x > w - 40.0 and close_btn.get_global_rect().position.y < 20.0
	var fps_ok := shell._fps_pill != null and _has_glass(shell._fps_pill)
	_check("shell_fullscreen_viewport_notch_docks_flush_and_bare_window_symbols", full_vp and notch_ok and docks_notch and flush and wc_ok and fps_ok, "full_vp=%s notch=%s/%s docks_notch=%s flush=%s (l=%s r=%s b=%s) wc=%s fps=%s" % [str(full_vp), str(notch.position), str(notch.size), str(docks_notch), str(flush), str(lr), str(rr), str(br), str(wc_ok), str(fps_ok)])

	var junk_words: Array[String] = ["Diag", "Sigs", "Valid", "Perf/API", "Pause", "Play", "Rst", "No Anim", "Fit", "Iso", "Fnt", "Rgt", "Top", "Ort", "Rm", "Fav", "Rec", "All Cats", "All Tags", "SCRIPT", "SELF", "PKG", "Load Custom Showroom .tscn...", "Showroom Camera Actions", "Clear", "Info", "Declared Scene Actions", "Axes", "Position", "Rotation", "Stage", "R", "float", "bool", "Scene Hierarchy (Read-Only)", "Portability"]
	var junk_found: Array[String] = []
	shell._inspector_panel.open_showroom_tab()
	await get_tree().process_frame
	await get_tree().process_frame
	for n: Node in shell.find_children("*", "", true, false):
		var txt := ""
		if n is Button:
			txt = (n as Button).text
		elif n is Label:
			txt = (n as Label).text
		elif n is OptionButton:
			txt = (n as OptionButton).text
		if txt != "" and (junk_words.has(txt) or junk_words.has(txt.to_upper().capitalize()) or txt.begins_with("Drop .") or txt.begins_with("Errors:")):
			junk_found.append(txt)
	for n2: Node in notch.find_children("*", "Label", true, false):
		if (n2 as Label).text.length() > 6:
			junk_found.append("notch:" + (n2 as Label).text)
	var proj := shell._dock_bottom.find_child("ProjectionOption", true, false) as OptionButton
	var proj_ok := proj != null and proj.item_count == 2 and proj.get_item_text(0) == "Perspective" and proj.get_item_text(1) == "Orthographic"
	if proj != null:
		proj.select(1)
		proj.item_selected.emit(1)
		await get_tree().process_frame
		proj_ok = proj_ok and bool(backend.stage.get_camera_state().get("orthographic", false))
		proj.select(0)
		proj.item_selected.emit(0)
		await get_tree().process_frame
		proj_ok = proj_ok and not bool(backend.stage.get_camera_state().get("orthographic", true))
		backend.set_camera({"orthographic": true})
		await get_tree().process_frame
		proj_ok = proj_ok and proj.selected == 1
		backend.set_camera({"orthographic": false})
		await get_tree().process_frame
		proj_ok = proj_ok and proj.selected == 0
	_check("viewer_ui_only_keeps_showroom_controls", junk_found.is_empty() and proj_ok, "junk=%s proj=%s" % [str(junk_found), str(proj_ok)])

	shell._inspector_panel.open_tab("transform")
	await get_tree().process_frame
	var spins_left := shell._inspector_panel.find_children("*", "SpinBox", true, false).size()
	var turn_ok := backend.active_asset_id.is_empty()
	var turn_slider := shell._inspector_panel.find_child("AssetTurnSlider", true, false) as HSlider
	var quarter := shell._inspector_panel.find_child("TurnQuarterButton", true, false) as Button
	if turn_slider != null and quarter != null:
		turn_slider.value = 45.0
		await get_tree().process_frame
		var y1 := float((StudioContracts.json_to_variant(backend.get_asset_transform().get("rotation_degrees"), TYPE_VECTOR3) as Vector3).y)
		quarter.pressed.emit()
		await get_tree().process_frame
		var y2 := float((StudioContracts.json_to_variant(backend.get_asset_transform().get("rotation_degrees"), TYPE_VECTOR3) as Vector3).y)
		turn_ok = absf(y1 - 45.0) < 0.5 and absf(y2 - 135.0) < 0.5 and absf(turn_slider.value - 135.0) < 0.5
		backend.reset_asset_transform()
		await get_tree().process_frame
	var action_count := backend.list_actions().size() if not backend.active_asset_id.is_empty() else 0
	var action_btns := shell._inspector_panel.find_children("SceneAction_*", "Button", true, false).size()
	_check("settings_tab_is_for_play_actions_size_turn", spins_left == 0 and turn_ok and action_btns == action_count, "spinboxes=%d turn=%s actions %d/%d asset=%s" % [spins_left, str(turn_ok), action_btns, action_count, backend.active_asset_id])

	var cam := backend.stage.get_viewport_node().get_camera_3d()
	var cam_open := cam.global_transform
	var left := shell._dock_left
	var widths_ok := absf(left.size.x - StudioShell.RAIL_W) < 0.5 and absf(shell._dock_right.size.x - StudioShell.SIDE_W) < 0.5
	var open_rect := left.get_global_rect()
	var handle := left.find_child("DockHandle_left", true, false) as Button
	var handle_at_bottom := handle != null and absf(handle.get_global_rect().end.y - open_rect.end.y) < 1.5 and handle.get_global_rect().size.x > open_rect.size.x * 0.7
	shell._on_toggle_panel("left", false)
	await get_tree().create_timer(GlassDock.SLIDE_TIME * 0.4).timeout
	var mid_rect := left.get_global_rect()
	await get_tree().create_timer(GlassDock.SLIDE_TIME * 0.9).timeout
	await get_tree().process_frame
	var closed_rect := left.get_global_rect()
	var cam_closed := cam.global_transform
	var offsets_closed := Vector2(cam.h_offset, cam.v_offset)
	var chevron_down := (handle.get_child(0) as GlyphIcon).kind == "chevron_down"
	var bottom_widened := absf(shell._dock_bottom.get_global_rect().get_center().x - w * 0.5) <= 1.0 and absf(shell._dock_bottom.get_global_rect().end.y - shell.size.y) < 0.5
	shell._on_toggle_panel("left", true)
	await get_tree().create_timer(GlassDock.SLIDE_TIME + 0.1).timeout
	await get_tree().process_frame
	var reopened := left.get_global_rect()
	var rolled := mid_rect.size.y < open_rect.size.y - 4.0 and mid_rect.size.y > closed_rect.size.y + 4.0 and absf(mid_rect.position.y - open_rect.position.y) < 0.5 and absf(mid_rect.position.x - open_rect.position.x) < 0.5
	var tucked := absf(closed_rect.size.y - GlassDock.STRIP) <= 1.0 and absf(closed_rect.position.y - open_rect.position.y) < 0.5 and absf(closed_rect.size.x - open_rect.size.x) < 0.5 and chevron_down and bottom_widened
	var camera_still := cam_closed.is_equal_approx(cam_open) and offsets_closed.is_zero_approx() and Vector2(cam.h_offset, cam.v_offset).is_zero_approx()
	_check("tool_rail_rolls_up_camera_stays_rail_and_inspector_widths", widths_ok and handle_at_bottom and rolled and tucked and camera_still and reopened.is_equal_approx(open_rect), "open=%s mid=%s closed=%s handle_bottom=%s chevron_down=%s bottom_centered=%s camera_still=%s reopened=%s" % [str(open_rect), str(mid_rect), str(closed_rect), str(handle_at_bottom), str(chevron_down), str(bottom_widened), str(camera_still), str(reopened)])

	var right := shell._dock_right
	var bottom := shell._dock_bottom
	var right_open := right.get_global_rect()
	var bottom_open := bottom.get_global_rect()
	shell._on_toggle_panel("right", false)
	shell._on_toggle_panel("bottom", false)
	await get_tree().create_timer(GlassDock.SLIDE_TIME + 0.1).timeout
	await get_tree().process_frame
	var right_closed := right.get_global_rect()
	var bottom_closed := bottom.get_global_rect()
	var right_strip := absf(right_closed.position.x - (w - GlassDock.STRIP)) < 0.5 and right.outline().size() >= 3 and absf(right_closed.size.y - right_open.size.y) < 0.5
	var bottom_strip := absf(bottom_closed.position.y - (shell.size.y - GlassDock.STRIP)) < 0.5 and bottom.outline().size() >= 3
	var shapes_on_edge := true
	for d: GlassDock in [right, bottom]:
		var o := d.outline()
		var ext := Rect2(o[0], Vector2.ZERO)
		for p: Vector2 in o:
			ext = ext.expand(p)
		var g := Rect2(d.global_position + ext.position, ext.size)
		shapes_on_edge = shapes_on_edge and (g.end.x >= w if d == right else g.end.y >= shell.size.y) and (g.size.x <= GlassDock.STRIP + 2.5 if d == right else g.size.y <= GlassDock.STRIP + 2.5)
	shell._on_toggle_panel("right", true)
	shell._on_toggle_panel("bottom", true)
	await get_tree().create_timer(GlassDock.SLIDE_TIME + 0.1).timeout
	await get_tree().process_frame
	var back := right.get_global_rect().is_equal_approx(right_open) and bottom.get_global_rect().is_equal_approx(bottom_open)
	_check("right_and_bottom_docks_tuck_to_a_strip_on_their_edge", right_strip and bottom_strip and shapes_on_edge and back, "right %s -> %s, bottom %s -> %s, on_edge=%s back=%s" % [str(right_open), str(right_closed), str(bottom_open), str(bottom_closed), str(shapes_on_edge), str(back)])

func _uniform_block_share(sub: SubViewport, px: int) -> float:
	await RenderingServer.frame_post_draw
	var img := sub.get_texture().get_image()
	var w := img.get_width()
	var h := img.get_height()
	var x0 := int(w * 0.3) / px * px
	var y0 := int(h * 0.55) / px * px
	var x1 := int(w * 0.7) / px * px
	var y1 := int(h * 0.9) / px * px
	var total := 0
	var flat := 0
	for by: int in range(y0, y1, px):
		for bx: int in range(x0, x1, px):
			var c := img.get_pixel(bx, by)
			var same := true
			for yy: int in px:
				for xx: int in px:
					if not img.get_pixel(bx + xx, by + yy).is_equal_approx(c):
						same = false
			total += 1
			if same:
				flat += 1
	return float(flat) / float(maxi(total, 1))

func _snap_preview(backend: StudioBackend) -> Image:
	await _frames(2)
	await RenderingServer.frame_post_draw
	return backend.stage.get_viewport_node().get_texture().get_image()

func _test_room_camera_fade(backend: StudioBackend, assets_dir: String) -> void:
	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	var storefronts := assets_dir.get_base_dir().path_join("showrooms/25d_storefronts.tscn")
	backend.set_showroom(storefronts)
	await _frames(2)
	var rig := backend.stage.get_showroom_instance() as Miniature25DRig
	var rig_ok := rig != null and rig._backdrop_adapter != null and rig._backdrop_adapter.camera_fade_enabled and rig._adapter != null and not rig._adapter.camera_fade_enabled and not rig._backdrop_adapter._bent_materials.is_empty()

	backend.set_camera({"yaw_deg": -90.0, "pitch_deg": 8.0, "distance": 6.6, "noclip": true})
	var near_on := await _snap_preview(backend)
	var tokyo_near_diff := 0.0
	if rig != null and rig._backdrop_adapter != null:
		rig._backdrop_adapter.camera_fade_enabled = false
		rig._push_backdrop_camera_fade()
		var near_off := await _snap_preview(backend)
		rig._backdrop_adapter.camera_fade_enabled = true
		rig._push_backdrop_camera_fade()
		var center_r := Rect2i(int(near_on.get_width() * 0.35), int(near_on.get_height() * 0.25), int(near_on.get_width() * 0.30), int(near_on.get_height() * 0.50))
		tokyo_near_diff = _region_mean_diff(near_on, near_off, center_r)

	backend.set_camera({"yaw_deg": -90.0, "pitch_deg": 10.0, "distance": 11.5, "noclip": true})
	var far_on := await _snap_preview(backend)
	var tokyo_far_diff := 999.0
	if rig != null and rig._backdrop_adapter != null:
		rig._backdrop_adapter.camera_fade_enabled = false
		rig._push_backdrop_camera_fade()
		var far_off := await _snap_preview(backend)
		rig._backdrop_adapter.camera_fade_enabled = true
		rig._push_backdrop_camera_fade()
		var far_r := Rect2i(int(far_on.get_width() * 0.35), int(far_on.get_height() * 0.25), int(far_on.get_width() * 0.30), int(far_on.get_height() * 0.50))
		tokyo_far_diff = _region_mean_diff(far_on, far_off, far_r)

	backend.set_showroom_property("bend_enabled", false)
	await _frames(1)
	var stays_without_bend := rig != null and rig._backdrop_adapter != null and not rig._backdrop_adapter._bent_materials.is_empty() and rig._backdrop_adapter._last_cf_enabled

	var collide_src := "shader_type spatial;\nuniform vec3 amount = vec3(1.0);\nuniform vec3 radius = vec3(1.0);\nuniform vec3 dir = vec3(1.0);\nuniform vec3 axis = vec3(1.0);\nuniform vec3 along = vec3(1.0);\nvoid fragment() {\n\tALBEDO = clamp(amount * radius * dir * axis * along, vec3(0.0), vec3(1.0));\n}\n"
	var wrapped_collide := WorldBendAdapter._inject_bend_into_spatial_shader(collide_src, true)
	var rx_bare := RegEx.new()
	rx_bare.compile("\\b(?:float|vec2|vec3|bool)\\s+(?:amount|radius|dir|axis|along|depth|side|dist|theta|flat_radius)\\b")
	var no_shadow_collision := not wrapped_collide.is_empty() and rx_bare.search(WorldBendAdapter.INJECT_UNIFORMS + "\n" + WorldBendAdapter.INJECT_CAMERA_FADE) == null

	await _test_world_bend_emission_texture(backend, rig)

	backend.set_showroom("warehouse")
	await _frames(2)
	var rfa := backend.stage._room_fade_adapter
	var wh_adapted := rfa != null and not rfa._bent_materials.is_empty() and rfa._last_cf_enabled
	backend.set_camera({"yaw_deg": 79.0, "pitch_deg": 32.0, "distance": 3.8})
	var wh_on := await _snap_preview(backend)
	var wh_diff := 0.0
	if rfa != null:
		rfa.camera_fade_enabled = false
		backend.stage._push_room_camera_fade()
		var wh_off := await _snap_preview(backend)
		rfa.camera_fade_enabled = true
		backend.stage._push_room_camera_fade()
		var wh_r := Rect2i(int(wh_on.get_width() * 0.35), int(wh_on.get_height() * 0.25), int(wh_on.get_width() * 0.30), int(wh_on.get_height() * 0.50))
		wh_diff = _region_mean_diff(wh_on, wh_off, wh_r)

	backend.set_showroom("trophy")
	await _frames(1)
	var trophy_adapted := rfa != null and not rfa._bent_materials.is_empty() and rfa._last_cf_enabled
	backend.set_camera_noclip(false)
	backend.set_showroom("none")
	backend.unload_asset()
	await _frames(1)
	var ok := rig_ok and tokyo_near_diff > 10.0 and tokyo_far_diff < 1.0 and stays_without_bend and no_shadow_collision and wh_adapted and wh_diff > 6.0 and trophy_adapted
	_check("room_camera_fade_clears_sightline_in_all_rooms", ok, "rig=%s near=%.2f far=%.2f nobend=%s nocol=%s wh=%s wh_diff=%.2f trophy=%s" % [str(rig_ok), tokyo_near_diff, tokyo_far_diff, str(stays_without_bend), str(no_shadow_collision), str(wh_adapted), wh_diff, str(trophy_adapted)])

func _test_world_bend_emission_texture(backend: StudioBackend, rig: Miniature25DRig) -> void:
	if rig == null or rig._adapter == null:
		_check("world_bend_preserves_emission_texture", false, "rig_or_adapter_null")
		return
	var em_img := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	em_img.set_pixel(0, 0, Color(1.0, 0.0, 0.0, 1.0))
	em_img.set_pixel(1, 0, Color(0.0, 0.0, 0.0, 1.0))
	var em_tex := ImageTexture.create_from_image(em_img)

	var active_inst := backend.stage.get_active_instance() as Node3D
	var prev_vis: bool = active_inst.visible if active_inst != null else true
	if active_inst != null:
		active_inst.visible = false

	var cam_target: Vector3 = StudioContracts.json_to_variant(backend.stage.get_camera_state().get("target"), TYPE_VECTOR3)
	var em_root := Node3D.new()
	em_root.name = "EmissionTextureTestRig"
	rig.add_child(em_root)
	em_root.global_position = cam_target

	var top_mat := StandardMaterial3D.new()
	top_mat.albedo_color = Color(0.02, 0.02, 0.02, 1.0)
	top_mat.roughness = 1.0
	top_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	top_mat.emission_enabled = true
	top_mat.emission = Color.WHITE
	top_mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	top_mat.emission_energy_multiplier = 3.0
	top_mat.emission_texture = em_tex
	var top_mesh := QuadMesh.new()
	top_mesh.size = Vector2(2.0, 0.9)
	top_mesh.material = top_mat
	var top_mi := MeshInstance3D.new()
	top_mi.mesh = top_mesh
	top_mi.position = Vector3(0.0, 0.55, 0.0)
	em_root.add_child(top_mi)

	var bot_mat := StandardMaterial3D.new()
	bot_mat.albedo_color = Color(0.02, 0.02, 0.02, 1.0)
	bot_mat.roughness = 1.0
	bot_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bot_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	bot_mat.emission_enabled = true
	bot_mat.emission = Color.BLACK
	bot_mat.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
	bot_mat.emission_energy_multiplier = 3.0
	bot_mat.emission_texture = em_tex
	var bot_mesh := QuadMesh.new()
	bot_mesh.size = Vector2(2.0, 0.9)
	bot_mesh.material = bot_mat
	var bot_mi := MeshInstance3D.new()
	bot_mi.mesh = bot_mesh
	bot_mi.position = Vector3(0.0, -0.55, 0.0)
	em_root.add_child(bot_mi)

	rig._adapter.adapt_subtree(em_root)
	var top_sm := top_mi.material_override as ShaderMaterial
	if top_sm == null:
		top_sm = top_mi.get_surface_override_material(0) as ShaderMaterial
	var bot_sm := bot_mi.material_override as ShaderMaterial
	if bot_sm == null:
		bot_sm = bot_mi.get_surface_override_material(0) as ShaderMaterial

	var uniforms_ok: bool = (
		top_sm != null
		and top_sm.shader == WorldBendAdapter.SHADER_OPAQUE
		and bool(top_sm.get_shader_parameter(&"use_emission_texture"))
		and int(top_sm.get_shader_parameter(&"emission_operator")) == int(BaseMaterial3D.EMISSION_OP_MULTIPLY)
		and top_sm.get_shader_parameter(&"emission_texture") == em_tex
		and top_sm.get_shader_parameter(&"emission_texture_nearest") == em_tex
		and bot_sm != null
		and bot_sm.shader == WorldBendAdapter.SHADER_TWOSIDED
		and bool(bot_sm.get_shader_parameter(&"use_emission_texture"))
		and int(bot_sm.get_shader_parameter(&"emission_operator")) == int(BaseMaterial3D.EMISSION_OP_ADD)
		and bot_sm.get_shader_parameter(&"emission_texture") == em_tex
		and bot_sm.get_shader_parameter(&"emission_texture_nearest") == em_tex
	)

	backend.set_camera({"yaw_deg": 0.0, "pitch_deg": 0.0, "distance": 2.6, "noclip": true})
	var cam := backend.stage.get_viewport_node().get_camera_3d()
	em_root.look_at(cam.global_position, Vector3.UP, true)
	var img := await _snap_preview(backend)
	var iw := img.get_width()
	var ih := img.get_height()
	var sample_pt := func(mi: MeshInstance3D, lx: float) -> Color:
		var sp := cam.unproject_position(mi.to_global(Vector3(lx, 0.0, 0.0)))
		var px := clampi(int(roundf(sp.x)), 0, iw - 1)
		var py := clampi(int(roundf(sp.y)), 0, ih - 1)
		return img.get_pixel(px, py)
	var top_lit: Color = sample_pt.call(top_mi, -0.5)
	var top_dark: Color = sample_pt.call(top_mi, 0.5)
	var bot_lit: Color = sample_pt.call(bot_mi, -0.5)
	var bot_dark: Color = sample_pt.call(bot_mi, 0.5)

	var top_px_ok := top_lit.r > 0.65 and (top_lit.r - top_lit.g) > 0.35 and (top_lit.r - top_lit.b) > 0.35 and top_dark.r < 0.25 and top_dark.g < 0.25 and top_dark.b < 0.25
	var bot_px_ok := bot_lit.r > 0.65 and (bot_lit.r - bot_lit.g) > 0.35 and (bot_lit.r - bot_lit.b) > 0.35 and bot_dark.r < 0.25 and bot_dark.g < 0.25 and bot_dark.b < 0.25

	rig._adapter.restore_all()
	em_root.queue_free()
	if active_inst != null:
		active_inst.visible = prev_vis
	await _frames(1)

	_check(
		"world_bend_preserves_emission_texture",
		uniforms_ok and top_px_ok and bot_px_ok,
		"uniforms=%s mul_lit=%s mul_dark=%s add_lit=%s add_dark=%s" % [
			str(uniforms_ok), str(top_lit), str(top_dark), str(bot_lit), str(bot_dark)
		]
	)

func _test_camera_wall_slide_and_noclip(shell: StudioShell, backend: StudioBackend, assets_dir: String) -> void:
	shell._inspector_panel.open_tab("transform")
	await _frames(2)
	var btn := shell._inspector_panel.find_child("CameraNoClipToggle", true, false) as Button
	var ui_default_ok := btn != null and btn.text == "No-Clip" and btn.toggle_mode and not btn.button_pressed and btn.is_visible_in_tree() and not bool(backend.stage.get_camera_state().get("noclip", true))

	var imp := backend.import_asset(assets_dir.path_join("purple_eclipse.tscn"))
	await backend.load_asset(str(imp.get("asset_id", "")), "", true)
	var storefronts := assets_dir.get_base_dir().path_join("showrooms/25d_storefronts.tscn")
	backend.set_showroom(storefronts)
	await _frames(2)

	var st_wall := backend.set_camera({"yaw_deg": -90.0, "pitch_deg": 8.0, "distance": 8.5})
	var eff_wall := float(st_wall.get("effective_distance", 8.5))
	var st_slide := backend.set_camera({"yaw_deg": -75.0, "pitch_deg": 8.0, "distance": 8.5})
	var eff_slide := float(st_slide.get("effective_distance", 8.5))
	var st_open := backend.set_camera({"yaw_deg": 0.0, "pitch_deg": 20.0, "distance": 8.0})
	var eff_open := float(st_open.get("effective_distance", 0.0))

	btn = shell._inspector_panel.find_child("CameraNoClipToggle", true, false) as Button
	if btn != null:
		btn.button_pressed = true
	await _frames(1)
	var st_noclip := backend.set_camera({"yaw_deg": -90.0, "pitch_deg": 8.0, "distance": 8.5})
	var eff_noclip := float(st_noclip.get("effective_distance", 0.0))
	var noclip_on := btn != null and bool(st_noclip.get("noclip", false)) and absf(eff_noclip - 8.5) < 0.01

	if btn != null:
		btn.button_pressed = false
	await _frames(1)
	var st_back := backend.stage.get_camera_state()
	var eff_back := float(st_back.get("effective_distance", 8.5))

	backend.set_showroom("warehouse")
	await _frames(2)
	var st_wh := backend.set_camera({"yaw_deg": 0.0, "pitch_deg": 10.0, "distance": 24.0})
	var eff_wh := float(st_wh.get("effective_distance", 24.0))

	backend.set_showroom("none")
	backend.unload_asset()
	await _frames(1)

	var wall_ok := eff_wall < 6.5 and eff_slide < 7.0 and absf(eff_open - 8.0) < 0.05 and eff_back < 6.5 and eff_wh < 20.0
	_check(
		"camera_wall_slide_and_noclip_toggle",
		ui_default_ok and wall_ok and noclip_on,
		"ui=%s wall=%.2f slide=%.2f open=%.2f noclip=%.2f(%s) back=%.2f wh=%.2f" % [
			str(ui_default_ok), eff_wall, eff_slide, eff_open, eff_noclip, str(noclip_on), eff_back, eff_wh
		]
	)

func _test_showroom_deduplication(backend: StudioBackend, assets_dir: String) -> void:
	var dirs := backend._discover_showroom_dirs()
	var dirs_abs := true
	var seen_dirs: Dictionary = {}
	for d: String in dirs:
		if not d.is_absolute_path() or seen_dirs.has(d.to_lower()):
			dirs_abs = false
		seen_dirs[d.to_lower()] = true

	var prev_saved: Array = (backend.settings.get_value("saved_custom_showrooms", []) as Array).duplicate()
	backend.settings.set_value("saved_custom_showrooms", [])
	var storefronts := assets_dir.get_base_dir().path_join("showrooms/25d_storefronts.tscn")
	backend.set_showroom(storefronts)
	await _frames(1)
	var after_pick: Array = backend.settings.get_value("saved_custom_showrooms", [])
	var not_saved := after_pick.is_empty()

	var dup_dir := _fixture_dir.path_join("dup_rooms")
	DirAccess.make_dir_recursive_absolute(dup_dir)
	var dup_path := dup_dir.path_join("25d_storefronts.tscn")
	var src_txt := FileAccess.get_file_as_string(storefronts)
	var wf := FileAccess.open(dup_path, FileAccess.WRITE)
	wf.store_string(src_txt)
	wf.close()
	backend.settings.set_value("saved_custom_showrooms", [dup_path])

	var rooms := backend.list_showrooms()
	var ids: Dictionary = {}
	var names: Dictionary = {}
	var unique_ok := true
	for r: Dictionary in rooms:
		var rid := str(r.get("id", "")).to_lower()
		var rname := str(r.get("name", "")).to_lower()
		if ids.has(rid) or names.has(rname):
			unique_ok = false
		ids[rid] = true
		names[rname] = true

	backend.set_showroom("none")
	backend.settings.set_value("saved_custom_showrooms", prev_saved)
	await _frames(1)
	_check(
		"showroom_list_has_no_duplicates_across_dirs_or_saved_paths",
		dirs_abs and not_saved and unique_ok,
		"dirs_abs=%s not_saved=%s unique=%s count=%d" % [str(dirs_abs), str(not_saved), str(unique_ok), rooms.size()]
	)

func _build_report() -> Dictionary:
	if _harness_log != null:
		OS.remove_logger(_harness_log)
		_check("selftest_ran_without_script_errors_in_itself", _harness_log.hits.is_empty(), "; ".join(_harness_log.hits))
		_harness_log = null
	var passed := 0
	for c: Dictionary in _cases:
		if bool(c["passed"]):
			passed += 1
	return {
		"ok": passed == _cases.size() and not _cases.is_empty(),
		"passed": passed,
		"total": _cases.size(),
		"cases": _cases,
	}
