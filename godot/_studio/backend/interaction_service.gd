class_name InteractionService
extends RefCounted

signal animations_changed()
signal actions_changed()

var _diagnostics: DiagnosticsService
var _root: Node = null
var _metadata: Dictionary = {}
var _anim_players: Array[Dictionary] = []
var _actions: Array[Dictionary] = []
var _connected_signals: Array[Dictionary] = []

func _init(diagnostics: DiagnosticsService) -> void:
	_diagnostics = diagnostics

func bind_scene(root_node: Node, metadata: Dictionary) -> void:
	unbind_scene()
	_root = root_node
	_metadata = metadata.duplicate(true)
	if _root == null:
		return
	_discover_animations()
	_discover_actions()
	_connect_observable_signals()
	animations_changed.emit()
	actions_changed.emit()

func unbind_scene() -> void:
	for rec: Dictionary in _connected_signals:
		var obj: Object = rec["object"]
		var sname: String = str(rec["signal"])
		var cb: Callable = rec["callable"]
		if is_instance_valid(obj) and obj.is_connected(sname, cb):
			obj.disconnect(sname, cb)
	_connected_signals.clear()
	_anim_players.clear()
	_actions.clear()
	_root = null
	_metadata = {}

func list_animations() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ap_rec: Dictionary in _anim_players:
		var ap: AnimationPlayer = ap_rec["player"]
		if not is_instance_valid(ap):
			continue
		var anim_names: Array[String] = []
		for an: StringName in ap.get_animation_list():
			anim_names.append(str(an))
		var cur_name := str(ap.current_animation)
		var cur_len := 0.0
		var cur_pos := 0.0
		if cur_name != "" and ap.has_animation(cur_name):
			cur_len = ap.get_animation(cur_name).length
			cur_pos = ap.current_animation_position
		elif ap.assigned_animation != "" and ap.has_animation(ap.assigned_animation):
			cur_name = str(ap.assigned_animation)
			cur_len = ap.get_animation(cur_name).length
			cur_pos = ap.current_animation_position
		out.append({
			"player_path": str(ap_rec["path"]),
			"animations": anim_names,
			"current": cur_name,
			"is_playing": ap.is_playing(),
			"position": cur_pos,
			"length": cur_len,
			"speed_scale": ap.speed_scale,
		})
	return out

func get_primary_animation_state() -> Dictionary:
	var all := list_animations()
	if all.is_empty():
		return {"has_animations": false, "animations": [], "current": "", "is_playing": false, "position": 0.0, "length": 0.0}
	var first: Dictionary = all[0]
	first["has_animations"] = true
	return first

func play_animation(anim_name: String = "", player_path: String = "", speed: float = 1.0) -> Dictionary:
	var ap := _resolve_anim_player(player_path)
	if ap == null:
		return {"ok": false, "error": "No AnimationPlayer found in loaded asset."}
	var chosen := anim_name
	if chosen.is_empty():
		var list := ap.get_animation_list()
		if list.is_empty():
			return {"ok": false, "error": "AnimationPlayer has no animations."}
		chosen = str(list[0])
		for an: StringName in list:
			if str(an) != "RESET":
				chosen = str(an)
				break
	if not ap.has_animation(chosen):
		return {"ok": false, "error": "Animation not found: %s" % chosen}
	ap.speed_scale = clampf(speed, 0.05, 4.0)
	ap.play(chosen)
	animations_changed.emit()
	return {"ok": true, "animation": chosen, "length": ap.get_animation(chosen).length, "is_playing": true}

func pause_animation(player_path: String = "") -> Dictionary:
	var ap := _resolve_anim_player(player_path)
	if ap == null:
		return {"ok": false, "error": "No AnimationPlayer found in loaded asset."}
	ap.pause()
	animations_changed.emit()
	return {"ok": true, "is_playing": false, "position": ap.current_animation_position}

func seek_animation(seconds: float, anim_name: String = "", player_path: String = "") -> Dictionary:
	var ap := _resolve_anim_player(player_path)
	if ap == null:
		return {"ok": false, "error": "No AnimationPlayer found in loaded asset."}
	if anim_name != "" and ap.has_animation(anim_name) and str(ap.assigned_animation) != anim_name:
		ap.assigned_animation = anim_name
	elif ap.assigned_animation == "":
		var list := ap.get_animation_list()
		if not list.is_empty():
			ap.assigned_animation = list[0]
	var cur := str(ap.assigned_animation)
	var max_len := ap.get_animation(cur).length if (cur != "" and ap.has_animation(cur)) else 0.0
	var clamped := clampf(seconds, 0.0, maxf(max_len, 0.0))
	ap.seek(clamped, true)
	animations_changed.emit()
	return {"ok": true, "animation": cur, "position": clamped, "length": max_len}

func list_actions() -> Array[Dictionary]:
	return _actions.duplicate(true)

func invoke_action(method_or_label: String, override_args: Array = [], use_override_args: bool = false) -> Dictionary:
	if _root == null or not is_instance_valid(_root):
		return {"ok": false, "error": "No asset is currently loaded."}
	var matched := {}
	for act: Dictionary in _actions:
		if str(act.get("method", "")) == method_or_label or str(act.get("label", "")).to_lower() == method_or_label.to_lower():
			matched = act
			break
	if matched.is_empty():
		return {"ok": false, "error": "Action '%s' is not declared in asset metadata. Undeclared internal methods are not invoked." % method_or_label}
	if not bool(matched.get("valid", false)):
		return {"ok": false, "error": "Declared action '%s' failed validation: %s" % [method_or_label, str(matched.get("validation_note", ""))]}
	var target_path := str(matched.get("node_path", "."))
	var target: Node = _root if target_path == "." else _root.get_node_or_null(NodePath(target_path))
	if target == null:
		return {"ok": false, "error": "Action target node not found: %s" % target_path}
	var method_name := str(matched.get("method", ""))
	var call_args: Array = override_args if use_override_args else (matched.get("args", []) as Array)
	var ret: Variant = target.callv(method_name, call_args)
	_diagnostics.log_info("action", "Invoked declared action '%s' (%s)" % [str(matched.get("label", method_name)), method_name], target_path)
	return {
		"ok": true,
		"label": str(matched.get("label", method_name)),
		"method": method_name,
		"node_path": target_path,
		"result": StudioContracts.variant_to_json(ret),
	}

func build_technical_inspection(parse_info: Dictionary = {}, bounds_info: Dictionary = {}) -> Dictionary:
	var hierarchy: Array[Dictionary] = []
	var mesh_count := 0
	var vertex_count := 0
	var triangle_count := 0
	var mesh_estimated := false
	var collision_count := 0
	var particle_count := 0
	var audio_count := 0
	var light_count := 0
	var script_nodes: Array[String] = []
	var textures_seen: Array[Dictionary] = []

	if _root != null and is_instance_valid(_root):
		_walk_hierarchy(_root, _root, 0, hierarchy)
		var stack: Array[Node] = [_root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is SubViewport:
				continue
			var rel := "." if n == _root else str(_root.get_path_to(n))
			if n.get_script() != null:
				script_nodes.append(rel)
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.mesh != null:
					mesh_count += 1
					var stats := _measure_mesh(mi.mesh)
					vertex_count += int(stats["verts"])
					triangle_count += int(stats["tris"])
					if bool(stats["estimated"]):
						mesh_estimated = true
			elif n is MultiMeshInstance3D:
				var mmi := n as MultiMeshInstance3D
				if mmi.multimesh != null and mmi.multimesh.mesh != null:
					mesh_count += 1
					var base_s := _measure_mesh(mmi.multimesh.mesh)
					var ic := maxi(mmi.multimesh.visible_instance_count, mmi.multimesh.instance_count)
					vertex_count += int(base_s["verts"]) * maxi(ic, 1)
					triangle_count += int(base_s["tris"]) * maxi(ic, 1)
					if bool(base_s["estimated"]):
						mesh_estimated = true
			elif n is Sprite2D and (n as Sprite2D).texture != null:
				var t2 := (n as Sprite2D).texture
				textures_seen.append({"node": rel, "width": t2.get_width(), "height": t2.get_height(), "class": t2.get_class()})
			elif n is CollisionShape3D or n is CollisionPolygon3D or n is CollisionShape2D or n is CollisionPolygon2D:
				collision_count += 1
			elif n is GPUParticles3D or n is CPUParticles3D or n is GPUParticles2D or n is CPUParticles2D:
				particle_count += 1
			elif n is AudioStreamPlayer or n is AudioStreamPlayer3D or n is AudioStreamPlayer2D:
				audio_count += 1
			elif n is Light3D or n is Light2D:
				light_count += 1
			for ch: Node in n.get_children(true):
				stack.append(ch)

	var fps := Engine.get_frames_per_second()
	var frame_ms := (1000.0 / maxf(fps, 1.0)) if fps > 0.0 else 0.0
	var render_stats := {
		"fps": fps,
		"fps_measurement": "measured",
		"frame_time_ms": snappedf(frame_ms, 0.01),
		"draw_calls_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"primitives_in_frame": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.01),
		"static_mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.01),
	}

	return {
		"hierarchy": hierarchy,
		"node_count": hierarchy.size(),
		"mesh_count": mesh_count,
		"vertex_count": vertex_count,
		"triangle_count": triangle_count,
		"geometry_measurement": "estimated" if mesh_estimated else "measured",
		"collision_count": collision_count,
		"particle_count": particle_count,
		"audio_count": audio_count,
		"light_count": light_count,
		"scripted_nodes": script_nodes,
		"textures_2d": textures_seen,
		"animations": list_animations(),
		"bounds": bounds_info,
		"embedded_resources": parse_info.get("sub_resources", []),
		"external_resources": parse_info.get("ext_resources", []),
		"portability": str(parse_info.get("portability", "")),
		"portability_notes": parse_info.get("portability_notes", []),
		"dynamic_load_hints": parse_info.get("dynamic_load_hints", []),
		"performance": render_stats,
	}

func _discover_animations() -> void:
	var stack: Array[Node] = [_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimationPlayer:
			var rel := "." if n == _root else str(_root.get_path_to(n))
			_anim_players.append({"path": rel, "player": n})
		for ch: Node in n.get_children():
			stack.append(ch)

func _discover_actions() -> void:
	var preview: Dictionary = _metadata.get("preview", {}) if _metadata.get("preview") is Dictionary else {}
	var declared: Variant = preview.get("actions", [])
	if not (declared is Array):
		return
	for item: Variant in (declared as Array):
		if not (item is Dictionary):
			continue
		var ad: Dictionary = item
		var method_name := str(ad.get("method", "")).strip_edges()
		if method_name.is_empty():
			continue
		var node_path := str(ad.get("node_path", "."))
		var args: Array = ad.get("args", []) if ad.get("args") is Array else []
		var check := validate_declared_action(node_path, method_name, args)
		_actions.append({
			"label": str(ad.get("label", StudioContracts.humanize_name(method_name))),
			"method": method_name,
			"node_path": node_path,
			"args": args,
			"description": str(ad.get("description", "")),
			"valid": bool(check["valid"]),
			"validation_note": str(check["note"]),
		})

func validate_declared_action(node_path: String, method_name: String, args: Array) -> Dictionary:
	if _root == null or not is_instance_valid(_root):
		return {"valid": false, "note": "No scene mounted."}
	var target: Node = _root if (node_path == "." or node_path == "") else _root.get_node_or_null(NodePath(node_path))
	if target == null:
		return {"valid": false, "note": "Target node '%s' not found." % node_path}
	if not target.has_method(method_name):
		return {"valid": false, "note": "Method '%s' does not exist on '%s'." % [method_name, node_path]}
	for m: Dictionary in target.get_method_list():
		if str(m.get("name", "")) == method_name:
			var total_args := (m.get("args", []) as Array).size()
			var default_args := (m.get("default_args", []) as Array).size()
			var min_args := maxi(0, total_args - default_args)
			if args.size() < min_args or args.size() > total_args:
				return {"valid": false, "note": "Method '%s' expects %d..%d args, action supplies %d." % [method_name, min_args, total_args, args.size()]}
			return {"valid": true, "note": "OK (%d..%d args)" % [min_args, total_args]}
	return {"valid": true, "note": "Method present."}

func _connect_observable_signals() -> void:
	var stack: Array[Node] = [_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var script: Script = n.get_script()
		if script != null:
			var rel := "." if n == _root else str(_root.get_path_to(n))
			for sig: Dictionary in script.get_script_signal_list():
				var sname := str(sig.get("name", ""))
				if sname.is_empty() or not n.has_signal(sname):
					continue
				var argc := (sig.get("args", []) as Array).size()
				var cb: Callable
				match argc:
					0: cb = Callable(self, "_on_sig_0").bind(rel, sname)
					1: cb = Callable(self, "_on_sig_1").bind(rel, sname)
					2: cb = Callable(self, "_on_sig_2").bind(rel, sname)
					3: cb = Callable(self, "_on_sig_3").bind(rel, sname)
					4: cb = Callable(self, "_on_sig_4").bind(rel, sname)
					_: cb = Callable(self, "_on_sig_0").unbind(argc).bind(rel, sname)
				if not n.is_connected(sname, cb):
					n.connect(sname, cb)
					_connected_signals.append({"object": n, "signal": sname, "callable": cb})
		for ch: Node in n.get_children():
			stack.append(ch)

func _on_sig_0(node_path: String, sname: String) -> void:
	_diagnostics.record_signal_event(node_path, sname, [])

func _on_sig_1(a0: Variant, node_path: String, sname: String) -> void:
	_diagnostics.record_signal_event(node_path, sname, [a0])

func _on_sig_2(a0: Variant, a1: Variant, node_path: String, sname: String) -> void:
	_diagnostics.record_signal_event(node_path, sname, [a0, a1])

func _on_sig_3(a0: Variant, a1: Variant, a2: Variant, node_path: String, sname: String) -> void:
	_diagnostics.record_signal_event(node_path, sname, [a0, a1, a2])

func _on_sig_4(a0: Variant, a1: Variant, a2: Variant, a3: Variant, node_path: String, sname: String) -> void:
	_diagnostics.record_signal_event(node_path, sname, [a0, a1, a2, a3])

func _resolve_anim_player(player_path: String) -> AnimationPlayer:
	if _anim_players.is_empty():
		return null
	if player_path.is_empty():
		var first: AnimationPlayer = _anim_players[0]["player"]
		return first if is_instance_valid(first) else null
	for rec: Dictionary in _anim_players:
		if str(rec["path"]) == player_path:
			var ap: AnimationPlayer = rec["player"]
			return ap if is_instance_valid(ap) else null
	return null

func _walk_hierarchy(root_node: Node, cur: Node, depth: int, out: Array[Dictionary]) -> void:
	var rel := "." if cur == root_node else str(root_node.get_path_to(cur))
	out.append({
		"name": str(cur.name),
		"type": cur.get_class(),
		"path": rel,
		"depth": depth,
		"has_script": cur.get_script() != null,
		"child_count": cur.get_child_count(),
	})
	for ch: Node in cur.get_children():
		_walk_hierarchy(root_node, ch, depth + 1, out)

static func _measure_mesh(mesh: Mesh) -> Dictionary:
	var verts := 0
	var tris := 0
	var estimated := false
	var sc := mesh.get_surface_count()
	if sc == 0 and mesh is PrimitiveMesh:
		var arrs := (mesh as PrimitiveMesh).get_mesh_arrays()
		if not arrs.is_empty():
			var v_arr: Variant = arrs[Mesh.ARRAY_VERTEX]
			var i_arr: Variant = arrs[Mesh.ARRAY_INDEX]
			if v_arr is PackedVector3Array:
				verts = (v_arr as PackedVector3Array).size()
			if i_arr is PackedInt32Array and (i_arr as PackedInt32Array).size() > 0:
				tris = (i_arr as PackedInt32Array).size() / 3
			else:
				tris = verts / 3
		else:
			estimated = true
		return {"verts": verts, "tris": tris, "estimated": estimated}
	for s: int in sc:
		var arrays := mesh.surface_get_arrays(s)
		if arrays.is_empty():
			estimated = true
			continue
		var va: Variant = arrays[Mesh.ARRAY_VERTEX]
		var ia: Variant = arrays[Mesh.ARRAY_INDEX]
		var sv := (va as PackedVector3Array).size() if va is PackedVector3Array else 0
		verts += sv
		if ia is PackedInt32Array and (ia as PackedInt32Array).size() > 0:
			tris += (ia as PackedInt32Array).size() / 3
		else:
			tris += sv / 3
	return {"verts": verts, "tris": tris, "estimated": estimated}
