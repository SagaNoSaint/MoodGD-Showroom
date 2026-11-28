class_name TscnParser
extends RefCounted

const DYNAMIC_LOAD_PATTERNS: Array[String] = [
	"ResourceLoader.load(",
	"load(",
	"preload(",
	"FileAccess.open(",
	"DirAccess.open(",
	"Image.load_from_file(",
]

const PRIVILEGED_API_PATTERNS: Array[String] = [
	"OS.execute(",
	"OS.create_process(",
	"OS.shell_open(",
	".quit(",
	"HTTPRequest",
	"HTTPClient",
	"TCPServer",
	"StreamPeerTCP",
	"FileAccess.WRITE",
	"DirAccess.remove",
]

static func parse_file(abs_path: String) -> Dictionary:
	var result := {
		"ok": false,
		"path": StudioContracts.normalize_path(abs_path),
		"file_size": 0,
		"header": {},
		"ext_resources": [],
		"sub_resources": [],
		"nodes": [],
		"connections": [],
		"root_node": {},
		"root_metadata": {},
		"embedded_scripts": [],
		"embedded_shaders": [],
		"syntax_errors": [],
		"warnings": [],
		"dynamic_load_hints": [],
		"privileged_api_hints": [],
		"portability": StudioContracts.PORTABILITY_SELF_CONTAINED,
		"portability_notes": [],
		"has_scripts": false,
		"has_shaders": false,
		"has_animations": false,
		"has_particles": false,
		"has_physics": false,
		"has_audio": false,
		"project_root": find_project_root(abs_path),
	}
	if not FileAccess.file_exists(abs_path):
		result["syntax_errors"].append("Scene file does not exist: %s" % abs_path)
		return result
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		result["syntax_errors"].append("Failed to open scene file for reading: %s" % abs_path)
		return result
	result["file_size"] = f.get_length()
	var text := f.get_as_text()
	f.close()
	return parse_text(text, result)

static func parse_text(text: String, result: Dictionary) -> Dictionary:
	var lines := text.replace("\r\n", "\n").split("\n")
	var current_section_kind := ""
	var current_obj: Dictionary = {}
	var ext_ids: Dictionary = {}
	var sub_ids: Dictionary = {}
	var ext_refs_used: Array[String] = []
	var sub_refs_used: Array[String] = []

	var in_multiline_str := false
	var multiline_key := ""
	var multiline_buf: PackedStringArray = []
	var brace_depth := 0
	var brace_key := ""
	var brace_buf: PackedStringArray = []

	var i := 0
	while i < lines.size():
		var raw_line := lines[i]
		var trimmed := raw_line.strip_edges()

		if in_multiline_str:
			multiline_buf.append(raw_line)
			if _ends_unquoted_string(raw_line):
				in_multiline_str = false
				var joined := "\n".join(multiline_buf)
				var unquoted := _unquote_gd_string(joined)
				_assign_property(current_section_kind, current_obj, multiline_key, unquoted, true)
				multiline_key = ""
				multiline_buf = PackedStringArray()
			i += 1
			continue

		if brace_depth > 0:
			brace_buf.append(raw_line)
			brace_depth += _net_brace_delta(raw_line)
			if brace_depth <= 0:
				brace_depth = 0
				var expr := "\n".join(brace_buf)
				_assign_property(current_section_kind, current_obj, brace_key, expr, false)
				brace_key = ""
				brace_buf = PackedStringArray()
			i += 1
			continue

		if trimmed.is_empty() or trimmed.begins_with(";"):
			i += 1
			continue

		if trimmed.begins_with("["):
			if not trimmed.ends_with("]"):
				result["syntax_errors"].append("Line %d: unclosed section header: %s" % [i + 1, trimmed])
				i += 1
				continue
			_finalize_section(current_section_kind, current_obj, result, ext_ids, sub_ids)
			var inner := trimmed.substr(1, trimmed.length() - 2).strip_edges()
			var space_idx := inner.find(" ")
			var tag := inner if space_idx == -1 else inner.substr(0, space_idx)
			var attrs := {} if space_idx == -1 else _parse_header_attrs(inner.substr(space_idx + 1))
			current_section_kind = tag
			current_obj = attrs
			current_obj["_line"] = i + 1
			current_obj["properties"] = {}
			if tag == "gd_scene" or tag == "gd_resource":
				result["header"] = attrs.duplicate()
			i += 1
			continue

		var eq := raw_line.find("=")
		if eq > 0 and current_section_kind != "":
			var key := raw_line.substr(0, eq).strip_edges()
			var val := raw_line.substr(eq + 1).strip_edges()
			_collect_ref_ids(val, ext_refs_used, sub_refs_used)
			if val.begins_with("\"") and not _is_complete_quoted_string(val):
				in_multiline_str = true
				multiline_key = key
				multiline_buf = PackedStringArray([val])
			elif (val.begins_with("{") or val.begins_with("[")) and _net_brace_delta(val) > 0:
				brace_depth = _net_brace_delta(val)
				brace_key = key
				brace_buf = PackedStringArray([val])
			else:
				var is_str := val.begins_with("\"") and val.ends_with("\"")
				var parsed_val := _unquote_gd_string(val) if is_str else val
				_assign_property(current_section_kind, current_obj, key, parsed_val, is_str)
		i += 1

	_finalize_section(current_section_kind, current_obj, result, ext_ids, sub_ids)

	if in_multiline_str:
		result["syntax_errors"].append("Unterminated string literal at end of file")
	if brace_depth > 0:
		result["syntax_errors"].append("Unterminated dictionary/array literal at end of file")
	if (result["header"] as Dictionary).is_empty():
		result["syntax_errors"].append("Missing [gd_scene ...] header")

	for sid: String in sub_refs_used:
		if not sub_ids.has(sid):
			result["syntax_errors"].append("Broken SubResource reference: \"%s\"" % sid)
	for eid: String in ext_refs_used:
		if not ext_ids.has(eid):
			result["syntax_errors"].append("Broken ExtResource reference: \"%s\"" % eid)

	_analyze_semantics(result)
	result["ok"] = (result["syntax_errors"] as Array).is_empty()
	return result

static func _finalize_section(kind: String, obj: Dictionary, result: Dictionary, ext_ids: Dictionary, sub_ids: Dictionary) -> void:
	if kind == "":
		return
	match kind:
		"ext_resource":
			var eid := str(obj.get("id", ""))
			if eid != "":
				if ext_ids.has(eid):
					result["warnings"].append("Duplicate ext_resource id: %s" % eid)
				ext_ids[eid] = true
			var entry := {
				"id": eid,
				"type": str(obj.get("type", "")),
				"path": str(obj.get("path", "")),
				"uid": str(obj.get("uid", "")),
				"line": int(obj.get("_line", 0)),
			}
			(result["ext_resources"] as Array).append(entry)
			if entry["type"] == "Script":
				result["has_scripts"] = true
			elif entry["type"] == "Shader":
				result["has_shaders"] = true
		"sub_resource":
			var sid := str(obj.get("id", ""))
			if sid != "":
				if sub_ids.has(sid):
					result["warnings"].append("Duplicate sub_resource id: %s" % sid)
				sub_ids[sid] = true
			var stype := str(obj.get("type", ""))
			var props: Dictionary = obj.get("properties", {})
			var sub_entry := {
				"id": sid,
				"type": stype,
				"line": int(obj.get("_line", 0)),
				"property_keys": props.keys(),
			}
			(result["sub_resources"] as Array).append(sub_entry)
			if stype == "GDScript" or stype == "CSharpScript":
				result["has_scripts"] = true
				var src := str(props.get("script/source", ""))
				(result["embedded_scripts"] as Array).append({
					"id": sid,
					"type": stype,
					"line": int(obj.get("_line", 0)),
					"source": src,
					"line_count": src.split("\n").size() if src != "" else 0,
				})
			elif stype == "Shader":
				result["has_shaders"] = true
				var code := str(props.get("code", ""))
				(result["embedded_shaders"] as Array).append({
					"id": sid,
					"line": int(obj.get("_line", 0)),
					"code": code,
					"line_count": code.split("\n").size() if code != "" else 0,
				})
			elif stype.contains("Animation"):
				result["has_animations"] = true
			elif stype.contains("Particle"):
				result["has_particles"] = true
			elif stype.contains("AudioStream"):
				result["has_audio"] = true
		"node":
			var ntype := str(obj.get("type", ""))
			var props: Dictionary = obj.get("properties", {})
			var node_entry := {
				"name": str(obj.get("name", "")),
				"type": ntype,
				"parent": str(obj.get("parent", "")),
				"instance": str(obj.get("instance", "")),
				"line": int(obj.get("_line", 0)),
				"has_script": props.has("script"),
			}
			var nodes_arr: Array = result["nodes"]
			if nodes_arr.is_empty():
				result["root_node"] = node_entry
				var meta_out := {}
				for pk: Variant in props.keys():
					var pks := str(pk)
					if pks.begins_with("metadata/"):
						var mk := pks.substr(9)
						var raw_val: Variant = props[pk]
						var parsed_meta: Variant = _safe_parse_variant(raw_val)
						meta_out[mk] = parsed_meta
				result["root_metadata"] = meta_out
			nodes_arr.append(node_entry)
			if ntype == "AnimationPlayer" or ntype == "AnimationTree":
				result["has_animations"] = true
			elif ntype.contains("Particles"):
				result["has_particles"] = true
			elif ntype.contains("RigidBody") or ntype.contains("Physics") or ntype.contains("Joint") or ntype.contains("Collision"):
				result["has_physics"] = true
			elif ntype.contains("AudioStreamPlayer"):
				result["has_audio"] = true
		"connection":
			(result["connections"] as Array).append({
				"signal": str(obj.get("signal", "")),
				"from": str(obj.get("from", "")),
				"to": str(obj.get("to", "")),
				"method": str(obj.get("method", "")),
			})

static func _analyze_semantics(result: Dictionary) -> void:
	var ext_list: Array = result["ext_resources"]
	var proj_root: String = str(result["project_root"])
	var scene_dir: String = str(result["path"]).get_base_dir()
	var missing_ext: Array[String] = []

	for er: Variant in ext_list:
		var erd: Dictionary = er
		var ep := str(erd.get("path", ""))
		if ep.is_empty():
			continue
		var resolved := ""
		if ep.begins_with("res://"):
			if proj_root != "":
				resolved = proj_root.path_join(ep.substr(6))
		else:
			resolved = scene_dir.path_join(ep)
		var exists := resolved != "" and FileAccess.file_exists(resolved)
		erd["resolved_path"] = resolved
		erd["exists"] = exists
		if not exists:
			missing_ext.append(ep)

	for sc: Variant in (result["embedded_scripts"] as Array):
		var scd: Dictionary = sc
		var src := str(scd.get("source", ""))
		for pat: String in DYNAMIC_LOAD_PATTERNS:
			if src.contains(pat):
				var note := "Embedded script %s calls %s" % [str(scd.get("id", "")), pat]
				if not (result["dynamic_load_hints"] as Array).has(note):
					(result["dynamic_load_hints"] as Array).append(note)
		for pat2: String in PRIVILEGED_API_PATTERNS:
			if src.contains(pat2):
				var note2 := "Embedded script %s references %s" % [str(scd.get("id", "")), pat2]
				if not (result["privileged_api_hints"] as Array).has(note2):
					(result["privileged_api_hints"] as Array).append(note2)

	var notes: Array = result["portability_notes"]
	if not missing_ext.is_empty():
		result["portability"] = StudioContracts.PORTABILITY_BROKEN_REFS
		notes.append("Missing %d external resource(s): %s" % [missing_ext.size(), ", ".join(missing_ext)])
	elif not ext_list.is_empty():
		result["portability"] = StudioContracts.PORTABILITY_EXTERNAL_DEPS
		notes.append("References %d external resource(s)." % ext_list.size())
	elif bool(result["has_scripts"]):
		result["portability"] = StudioContracts.PORTABILITY_SELF_CONTAINED_DYNAMIC_UNVERIFIED
		notes.append("No serialized external resource references found.")
		notes.append("Contains scripts: static inspection cannot guarantee scripts do not dynamically load external files at runtime.")
	else:
		result["portability"] = StudioContracts.PORTABILITY_SELF_CONTAINED
		notes.append("Self-contained: zero external resource references and no executable scripts.")

static func find_project_root(abs_path: String) -> String:
	var cur := StudioContracts.normalize_path(abs_path).get_base_dir()
	for _depth: int in 12:
		if cur.is_empty():
			break
		if FileAccess.file_exists(cur.path_join("project.godot")):
			return cur
		var parent := cur.get_base_dir()
		if parent == cur:
			break
		cur = parent
	return ""

static func _assign_property(kind: String, obj: Dictionary, key: String, val: String, _is_str: bool) -> void:
	if kind == "":
		return
	var props: Dictionary = obj.get("properties", {})
	props[key] = val
	obj["properties"] = props

static func _safe_parse_variant(raw: Variant) -> Variant:
	if not (raw is String):
		return raw
	var s := (raw as String).strip_edges()
	if s.is_empty():
		return ""
	if s.begins_with("{") or s.begins_with("["):
		var parsed: Variant = str_to_var(s)
		if parsed != null:
			return parsed
		var j: Variant = JSON.parse_string(s)
		if j != null:
			return j
	elif s == "true":
		return true
	elif s == "false":
		return false
	elif s.is_valid_int():
		return s.to_int()
	elif s.is_valid_float():
		return s.to_float()
	return s

static func _parse_header_attrs(src: String) -> Dictionary:
	var attrs := {}
	var rx := RegEx.new()
	rx.compile("([A-Za-z0-9_]+)\\s*=\\s*(\"[^\"]*\"|[^\\s\\]]+)")
	for m: RegExMatch in rx.search_all(src):
		var k := m.get_string(1)
		var v := m.get_string(2)
		if v.begins_with("\"") and v.ends_with("\"") and v.length() >= 2:
			v = v.substr(1, v.length() - 2)
		attrs[k] = v
	return attrs

static func _collect_ref_ids(val: String, ext_refs: Array[String], sub_refs: Array[String]) -> void:
	var rx_sub := RegEx.new()
	rx_sub.compile("SubResource\\(\\s*\"([^\"]+)\"\\s*\\)")
	for m: RegExMatch in rx_sub.search_all(val):
		var sid := m.get_string(1)
		if not sub_refs.has(sid):
			sub_refs.append(sid)
	var rx_ext := RegEx.new()
	rx_ext.compile("ExtResource\\(\\s*\"([^\"]+)\"\\s*\\)")
	for m2: RegExMatch in rx_ext.search_all(val):
		var eid := m2.get_string(1)
		if not ext_refs.has(eid):
			ext_refs.append(eid)

static func _is_complete_quoted_string(s: String) -> bool:
	if s.length() < 2 or not s.begins_with("\""):
		return false
	var escaped := false
	for idx: int in range(1, s.length()):
		var ch := s.unicode_at(idx)
		if escaped:
			escaped = false
		elif ch == 92:
			escaped = true
		elif ch == 34:
			return idx == s.length() - 1
	return false

static func _ends_unquoted_string(line: String) -> bool:
	var trimmed := line.strip_edges(false, true)
	if not trimmed.ends_with("\""):
		return false
	var backslashes := 0
	var idx := trimmed.length() - 2
	while idx >= 0 and trimmed.unicode_at(idx) == 92:
		backslashes += 1
		idx -= 1
	return (backslashes % 2) == 0

static func _unquote_gd_string(s: String) -> String:
	var inner := s
	if inner.begins_with("\"") and inner.ends_with("\"") and inner.length() >= 2:
		inner = inner.substr(1, inner.length() - 2)
	var out := ""
	var i := 0
	var n := inner.length()
	while i < n:
		var ch := inner.unicode_at(i)
		if ch == 92 and i + 1 < n:
			var nxt := inner.unicode_at(i + 1)
			match nxt:
				110: out += "\n"
				116: out += "\t"
				114: out += "\r"
				34: out += "\""
				92: out += "\\"
				_: out += char(nxt)
			i += 2
		else:
			out += char(ch)
			i += 1
	return out

static func _net_brace_delta(line: String) -> int:
	var delta := 0
	var in_str := false
	var escaped := false
	for idx: int in line.length():
		var ch := line.unicode_at(idx)
		if in_str:
			if escaped:
				escaped = false
			elif ch == 92:
				escaped = true
			elif ch == 34:
				in_str = false
		else:
			if ch == 34:
				in_str = true
			elif ch == 123 or ch == 91:
				delta += 1
			elif ch == 125 or ch == 93:
				delta -= 1
	return delta
