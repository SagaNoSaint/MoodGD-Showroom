class_name SecurityGuard
extends RefCounted

const MAX_ZIP_FILES := 2048
const MAX_ZIP_BYTES := 536870912

var _settings: SettingsStore
var _api_token: String = ""

func _init(settings: SettingsStore, _session_trust_all: bool = true, explicit_token: String = "") -> void:
	_settings = settings
	_api_token = explicit_token if explicit_token != "" else _generate_token()

func _generate_token() -> String:
	var crypto := Crypto.new()
	var bytes := crypto.generate_random_bytes(16)
	return bytes.hex_encode()

func get_api_token() -> String:
	return _api_token

func verify_api_token(candidate: String) -> bool:
	if _api_token.is_empty() or candidate.length() != _api_token.length():
		return false
	var diff := 0
	for i: int in _api_token.length():
		diff |= (_api_token.unicode_at(i) ^ candidate.unicode_at(i))
	return diff == 0

func build_security_summary(parse_info: Dictionary, source_kind: String) -> Dictionary:
	var embedded_scripts: Array = parse_info.get("embedded_scripts", [])
	var ext_scripts: Array[String] = []
	for er: Variant in (parse_info.get("ext_resources", []) as Array):
		var erd: Dictionary = er
		if str(erd.get("type", "")) == "Script" or str(erd.get("path", "")).ends_with(".gd"):
			ext_scripts.append(str(erd.get("path", "")))
	var dyn_hints: Array = parse_info.get("dynamic_load_hints", [])
	var priv_hints: Array = parse_info.get("privileged_api_hints", [])
	var risk_level := "low"
	if not priv_hints.is_empty():
		risk_level = "high"
	elif not embedded_scripts.is_empty() or not ext_scripts.is_empty():
		risk_level = "medium"
	return {
		"source_kind": source_kind,
		"embedded_script_count": embedded_scripts.size(),
		"external_script_count": ext_scripts.size(),
		"external_scripts": ext_scripts,
		"dynamic_load_hints": dyn_hints.duplicate(),
		"privileged_api_hints": priv_hints.duplicate(),
		"portability": str(parse_info.get("portability", "")),
		"risk_level": risk_level,
		"sandbox_note": "Execution runs inside the Godot runtime. Process isolation provides crash stability, not a hardened OS security sandbox.",
	}

static func is_safe_relative_path(rel_path: String) -> bool:
	if rel_path.is_empty():
		return false
	var norm := rel_path.replace("\\", "/")
	if norm.begins_with("/") or norm.contains(":") or norm.to_utf8_buffer().has(0):
		return false
	for seg: String in norm.split("/"):
		if seg == "..":
			return false
	return true

static func _preflight_zip_uncompressed_limit(zip_path: String, max_bytes: int, max_files: int) -> Dictionary:
	var f := FileAccess.open(zip_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Could not open ZIP archive for inspection"}
	var file_len := f.get_length()
	if file_len < 22:
		f.close()
		return {"ok": true}
	var tail_len := mini(file_len, 65557)
	f.seek(file_len - tail_len)
	var tail := f.get_buffer(tail_len)
	var eocd := -1
	for i: int in range(tail.size() - 22, -1, -1):
		if tail[i] == 0x50 and tail[i + 1] == 0x4B and tail[i + 2] == 0x05 and tail[i + 3] == 0x06:
			eocd = i
			break
	if eocd == -1:
		f.close()
		return {"ok": true}
	var cd_entries := tail.decode_u16(eocd + 10)
	var cd_size := tail.decode_u32(eocd + 12)
	var cd_offset := tail.decode_u32(eocd + 16)
	if cd_entries > max_files and cd_entries != 0xFFFF:
		f.close()
		return {"ok": false, "error": "ZIP exceeds file limit (%d > %d)" % [cd_entries, max_files]}
	if cd_offset == 0xFFFFFFFF or cd_size == 0xFFFFFFFF or cd_offset + cd_size > file_len:
		f.close()
		return {"ok": true}
	f.seek(cd_offset)
	var cd := f.get_buffer(cd_size)
	f.close()
	var pos := 0
	var count := 0
	var total_uncomp := 0
	while pos + 46 <= cd.size():
		if cd[pos] != 0x50 or cd[pos + 1] != 0x4B or cd[pos + 2] != 0x01 or cd[pos + 3] != 0x02:
			break
		var uncomp := cd.decode_u32(pos + 24)
		var name_len := cd.decode_u16(pos + 28)
		var extra_len := cd.decode_u16(pos + 30)
		var comment_len := cd.decode_u16(pos + 32)
		if uncomp == 0xFFFFFFFF:
			var ex_pos := pos + 46 + name_len
			var ex_end := mini(ex_pos + extra_len, cd.size())
			while ex_pos + 4 <= ex_end:
				var hid := cd.decode_u16(ex_pos)
				var hsz := cd.decode_u16(ex_pos + 2)
				if hid == 0x0001 and hsz >= 8 and ex_pos + 12 <= ex_end:
					uncomp = cd.decode_u64(ex_pos + 4)
					break
				ex_pos += 4 + hsz
		count += 1
		if count > max_files:
			return {"ok": false, "error": "ZIP exceeds file limit (%d > %d)" % [count, max_files]}
		total_uncomp += uncomp
		if uncomp > max_bytes or total_uncomp > max_bytes:
			return {"ok": false, "error": "ZIP exceeds uncompressed size safety limit (declared %d bytes > %d)" % [total_uncomp, max_bytes]}
		pos += 46 + name_len + extra_len + comment_len
	return {"ok": true}

func extract_zip_safely(zip_path: String, dest_dir: String) -> Dictionary:
	var result := {"ok": false, "files": [], "total_bytes": 0, "error": ""}
	if not FileAccess.file_exists(zip_path):
		result["error"] = "ZIP file does not exist: %s" % zip_path
		return result
	var pre := _preflight_zip_uncompressed_limit(zip_path, MAX_ZIP_BYTES, MAX_ZIP_FILES)
	if not bool(pre.get("ok", false)):
		result["error"] = str(pre.get("error", "ZIP exceeds safety limits"))
		return result
	var reader := ZIPReader.new()
	var err := reader.open(zip_path)
	if err != OK:
		result["error"] = "Failed to open ZIP archive (err %d)" % err
		return result
	var entries := reader.get_files()
	if entries.size() > MAX_ZIP_FILES:
		reader.close()
		result["error"] = "ZIP exceeds file limit (%d > %d)" % [entries.size(), MAX_ZIP_FILES]
		return result
	var norm_dest := StudioContracts.normalize_path(dest_dir).trim_suffix("/")
	DirAccess.make_dir_recursive_absolute(norm_dest)
	var total_bytes := 0
	var extracted: Array[String] = []
	for entry: String in entries:
		var clean_entry := entry.replace("\\", "/")
		if clean_entry.ends_with("/"):
			var sub_rel := clean_entry.trim_suffix("/")
			if not sub_rel.is_empty() and not is_safe_relative_path(sub_rel):
				reader.close()
				result["error"] = "Unsafe ZIP directory path rejected: %s" % entry
				return result
			continue
		if not is_safe_relative_path(clean_entry):
			reader.close()
			result["error"] = "Unsafe ZIP path rejected (path traversal): %s" % entry
			return result
		var bytes := reader.read_file(entry)
		total_bytes += bytes.size()
		if total_bytes > MAX_ZIP_BYTES:
			reader.close()
			result["error"] = "ZIP exceeds uncompressed size safety limit"
			return result
		var out_path := norm_dest.path_join(clean_entry)
		if not StudioContracts.normalize_path(out_path).begins_with(norm_dest + "/"):
			reader.close()
			result["error"] = "Resolved extraction path escaped destination: %s" % entry
			return result
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			reader.close()
			result["error"] = "Could not write extracted file: %s" % out_path
			return result
		f.store_buffer(bytes)
		f.close()
		extracted.append(clean_entry)
	reader.close()
	result["ok"] = true
	result["files"] = extracted
	result["total_bytes"] = total_bytes
	return result

func validate_automation_write_path(abs_path: String) -> Dictionary:
	var norm := StudioContracts.normalize_path(abs_path)
	if norm.is_empty():
		return {"ok": false, "error": "Output path is empty"}
	for seg: String in norm.split("/"):
		if seg == "..":
			return {"ok": false, "error": "Path traversal '..' is not allowed in automation output paths"}
	var allowed: Array = _settings.get_value("allowed_automation_dirs", [])
	var norm_lower := norm.to_lower()
	for base_raw: Variant in allowed:
		var base := StudioContracts.normalize_path(str(base_raw)).trim_suffix("/")
		if base.is_empty():
			continue
		var base_lower := base.to_lower()
		if norm_lower == base_lower or norm_lower.begins_with(base_lower + "/"):
			return {"ok": true, "path": norm}
	return {
		"ok": false,
		"error": "Path outside authorized automation directories. Allowed roots: %s" % JSON.stringify(allowed),
	}
