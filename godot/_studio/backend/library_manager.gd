class_name LibraryManager
extends RefCounted

signal library_changed()
signal asset_updated(asset_id: String)
signal source_file_changed(asset_id: String)

var _settings: SettingsStore
var _entries: Dictionary = {}
var _lock := Mutex.new()

func _init(settings: SettingsStore) -> void:
	_settings = settings
	if not _settings.diagnostic_mode:
		if load_index():
			prune_orphan_files()

func index_path() -> String:
	return _settings.data_dir.path_join("library.json")


func preset_path_for(asset_id: String) -> String:
	return _settings.data_dir.path_join("presets").path_join("%s.json" % asset_id)

func workspace_dir_for(asset_id: String) -> String:
	return _settings.temp_dir.path_join("workspaces").path_join(asset_id)

func bundle_zip_for(asset_id: String) -> String:
	return _settings.temp_dir.path_join("bundles").path_join("%s.zip" % asset_id)

func load_index() -> bool:
	var p := index_path()
	if not FileAccess.file_exists(p):
		return false
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var raw_entries: Variant = (parsed as Dictionary).get("assets", {})
		if raw_entries is Dictionary:
			_entries = (raw_entries as Dictionary).duplicate(true)
			for e_var: Variant in _entries.values():
				if e_var is Dictionary:
					(e_var as Dictionary).erase("thumbnail_path")
					(e_var as Dictionary).erase("has_thumbnail")
			return true
	return false

func save_index() -> bool:
	if _settings.diagnostic_mode:
		return true
	var payload := {
		"format": "moodgd-showroom-library",
		"version": 1,
		"updated_at": StudioContracts.now_iso(),
		"assets": _entries,
	}
	return DiagHarness.write_json(index_path(), payload)

func upsert_entry(entry: Dictionary) -> Dictionary:
	var asset_id := str(entry.get("id", ""))
	if asset_id.is_empty():
		return {}
	var now := StudioContracts.now_iso()
	if _entries.has(asset_id):
		var prev: Dictionary = _entries[asset_id]
		entry["favorite"] = bool(entry.get("favorite", prev.get("favorite", false)))
		entry["user_tags"] = entry.get("user_tags", prev.get("user_tags", []))
		entry["imported_at"] = str(prev.get("imported_at", now))
		entry["last_viewed_at"] = str(entry.get("last_viewed_at", prev.get("last_viewed_at", "")))
		var history: Array = (prev.get("version_history", []) as Array).duplicate(true)
		var prev_hash := str(prev.get("content_hash", ""))
		var new_hash := str(entry.get("content_hash", ""))
		if new_hash != "" and new_hash != prev_hash:
			history.append({
				"version": str((entry.get("metadata", {}) as Dictionary).get("version", "1.0.0")),
				"content_hash": new_hash,
				"recorded_at": now,
			})
			if history.size() > 32:
				history = history.slice(history.size() - 32)
		entry["version_history"] = history
		if new_hash != "" and new_hash == prev_hash:
			entry["revision"] = int(prev.get("revision", 1))
			for kept: String in ["validation_status", "validation_summary"]:
				if prev.has(kept):
					entry[kept] = prev[kept]
		else:
			entry["revision"] = int(prev.get("revision", 0)) + 1
	else:
		entry["favorite"] = bool(entry.get("favorite", false))
		entry["user_tags"] = entry.get("user_tags", [])
		entry["imported_at"] = now
		entry["last_viewed_at"] = str(entry.get("last_viewed_at", ""))
		entry["revision"] = 1
		entry["version_history"] = [{
			"version": str((entry.get("metadata", {}) as Dictionary).get("version", "1.0.0")),
			"content_hash": str(entry.get("content_hash", "")),
			"recorded_at": now,
		}]
	entry["updated_at"] = now
	_lock.lock()
	_entries[asset_id] = entry
	_lock.unlock()
	save_index()
	library_changed.emit()
	asset_updated.emit(asset_id)
	return entry.duplicate(true)

func find_id_by_source_path(source_path: String) -> String:
	_lock.lock()
	var found := _find_id_unlocked(source_path)
	_lock.unlock()
	return found

func _find_id_unlocked(source_path: String) -> String:
	var norm := StudioContracts.normalize_path(source_path).to_lower()
	for id_key: Variant in _entries.keys():
		var e: Dictionary = _entries[id_key]
		if StudioContracts.normalize_path(str(e.get("source_path", ""))).to_lower() == norm:
			return str(id_key)
		var orig := StudioContracts.normalize_path(str(e.get("original_scene_path", ""))).to_lower()
		if orig != "" and orig == norm:
			return str(id_key)
	return ""

func allocate_unique_id(base_id: String, source_path: String) -> String:
	_lock.lock()
	var id := _find_id_unlocked(source_path)
	if id == "":
		var clean := StudioContracts.sanitize_id(base_id)
		id = clean
		var idx := 2
		while _entries.has(id):
			id = "%s_%d" % [clean, idx]
			idx += 1
	_lock.unlock()
	return id

func get_entry(asset_id: String) -> Dictionary:
	if not _entries.has(asset_id):
		return {}
	return (_entries[asset_id] as Dictionary).duplicate(true)

func has_asset(asset_id: String) -> bool:
	return _entries.has(asset_id)

func remove_asset(asset_id: String) -> bool:
	if not _entries.has(asset_id):
		return false
	_lock.lock()
	_entries.erase(asset_id)
	_lock.unlock()
	var preset := preset_path_for(asset_id)
	if FileAccess.file_exists(preset):
		DirAccess.remove_absolute(preset)
	save_index()
	library_changed.emit()
	return true

func prune_orphan_files() -> PackedStringArray:
	var removed := PackedStringArray()
	var dir := _settings.data_dir.path_join("presets")
	for f: String in DirAccess.get_files_at(dir):
		if not _entries.has(f.get_basename()):
			DirAccess.remove_absolute(dir.path_join(f))
			removed.append("presets/" + f)
	return removed

func set_favorite(asset_id: String, fav: bool) -> bool:
	if not _entries.has(asset_id):
		return false
	(_entries[asset_id] as Dictionary)["favorite"] = fav
	save_index()
	asset_updated.emit(asset_id)
	library_changed.emit()
	return true

func set_user_tags(asset_id: String, tags: Array) -> bool:
	if not _entries.has(asset_id):
		return false
	var clean: Array[String] = []
	for t: Variant in tags:
		var s := str(t).strip_edges().to_lower()
		if s != "" and not clean.has(s):
			clean.append(s)
	(_entries[asset_id] as Dictionary)["user_tags"] = clean
	save_index()
	asset_updated.emit(asset_id)
	library_changed.emit()
	return true

func mark_viewed(asset_id: String) -> void:
	if not _entries.has(asset_id):
		return
	(_entries[asset_id] as Dictionary)["last_viewed_at"] = StudioContracts.now_iso()
	save_index()
	asset_updated.emit(asset_id)

func update_validation_status(asset_id: String, status: String, summary: Dictionary) -> void:
	if not _entries.has(asset_id):
		return
	var e: Dictionary = _entries[asset_id]
	e["validation_status"] = status
	e["validation_summary"] = summary.duplicate(true)
	save_index()
	asset_updated.emit(asset_id)

func save_preview_preset(asset_id: String, preset: Dictionary) -> bool:
	if _settings.diagnostic_mode or asset_id.is_empty():
		return false
	return DiagHarness.write_json(preset_path_for(asset_id), preset)

func load_preview_preset(asset_id: String) -> Dictionary:
	var p := preset_path_for(asset_id)
	if not FileAccess.file_exists(p):
		return {}
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

func get_all_categories() -> Array[String]:
	var cats: Array[String] = []
	for e_var: Variant in _entries.values():
		var meta: Dictionary = (e_var as Dictionary).get("metadata", {})
		var c := str(meta.get("category", "props")).strip_edges().to_lower()
		if c != "" and not cats.has(c):
			cats.append(c)
	cats.sort()
	return cats

func get_all_tags() -> Array[String]:
	var tags: Array[String] = []
	for e_var: Variant in _entries.values():
		var e: Dictionary = e_var
		var meta: Dictionary = e.get("metadata", {})
		for t: Variant in (meta.get("tags", []) as Array):
			var ts := str(t).strip_edges().to_lower()
			if ts != "" and not tags.has(ts):
				tags.append(ts)
		for ut: Variant in (e.get("user_tags", []) as Array):
			var uts := str(ut).strip_edges().to_lower()
			if uts != "" and not tags.has(uts):
				tags.append(uts)
	tags.sort()
	return tags

func query_assets(filters: Dictionary = {}) -> Array[Dictionary]:
	var search := str(filters.get("search", "")).strip_edges().to_lower()
	var category := str(filters.get("category", "")).strip_edges().to_lower()
	var tag := str(filters.get("tag", "")).strip_edges().to_lower()
	var favorites_only := bool(filters.get("favorites_only", false))
	var recent_only := bool(filters.get("recent_only", false))
	var sort_by := str(filters.get("sort", _settings.get_value("library_sort", "recent")))

	var out: Array[Dictionary] = []
	for e_var: Variant in _entries.values():
		var e: Dictionary = (e_var as Dictionary).duplicate(true)
		var meta: Dictionary = e.get("metadata", {})
		if favorites_only and not bool(e.get("favorite", false)):
			continue
		if recent_only and str(e.get("last_viewed_at", "")).is_empty():
			continue
		if category != "" and category != "all":
			if str(meta.get("category", "")).to_lower() != category:
				continue
		if tag != "" and tag != "all":
			var combined_tags: Array = []
			combined_tags.append_array(meta.get("tags", []) as Array)
			combined_tags.append_array(e.get("user_tags", []) as Array)
			var matched_tag := false
			for ct: Variant in combined_tags:
				if str(ct).to_lower() == tag:
					matched_tag = true
					break
			if not matched_tag:
				continue
		if search != "":
			var hay := "%s %s %s %s %s" % [
				str(e.get("id", "")),
				str(meta.get("name", "")),
				str(meta.get("description", "")),
				str(meta.get("category", "")),
				str(e.get("source_path", "")),
			]
			for t2: Variant in (meta.get("tags", []) as Array):
				hay += " " + str(t2)
			for ut2: Variant in (e.get("user_tags", []) as Array):
				hay += " " + str(ut2)
			if not hay.to_lower().contains(search):
				continue
		out.append(e)

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ma: Dictionary = a.get("metadata", {})
		var mb: Dictionary = b.get("metadata", {})
		match sort_by:
			"name":
				return str(ma.get("name", "")).naturalnocasecmp_to(str(mb.get("name", ""))) < 0
			"category":
				var ca := str(ma.get("category", ""))
				var cb := str(mb.get("category", ""))
				if ca != cb:
					return ca < cb
				return str(ma.get("name", "")).naturalnocasecmp_to(str(mb.get("name", ""))) < 0
			"modified":
				return int(a.get("source_mtime", 0)) > int(b.get("source_mtime", 0))
			_:
				var la := str(a.get("last_viewed_at", a.get("imported_at", "")))
				var lb := str(b.get("last_viewed_at", b.get("imported_at", "")))
				if la != lb:
					return la > lb
				return str(ma.get("name", "")).naturalnocasecmp_to(str(mb.get("name", ""))) < 0
	)
	return out

func check_source_changes() -> Array[String]:
	var changed: Array[String] = []
	for id_key: Variant in _entries.keys():
		var asset_id := str(id_key)
		var e: Dictionary = _entries[asset_id]
		var orig_scene := str(e.get("original_scene_path", ""))
		var src := orig_scene if orig_scene != "" else str(e.get("source_path", ""))
		var kind := StudioContracts.KIND_SINGLE_TSCN if orig_scene != "" else str(e.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
		var cur_mtime := _compute_source_mtime(src, kind)
		var prev_mtime := int(e.get("source_mtime", 0))
		if cur_mtime > 0 and prev_mtime > 0 and cur_mtime != prev_mtime:
			e["source_mtime"] = cur_mtime
			e["source_dirty"] = true
			changed.append(asset_id)
			source_file_changed.emit(asset_id)
	return changed

func _compute_source_mtime(src: String, kind: String) -> int:
	if kind == StudioContracts.KIND_PACKAGE_DIR:
		var files := StudioContracts.collect_files_recursive(src)
		var newest := 0
		for fp: String in files:
			var mt := int(FileAccess.get_modified_time(fp))
			if mt > newest:
				newest = mt
		return newest
	if FileAccess.file_exists(src):
		return int(FileAccess.get_modified_time(src))
	return 0

func export_asset(asset_id: String, dest_path: String) -> Dictionary:
	if not _entries.has(asset_id):
		return {"ok": false, "error": "Asset not found: %s" % asset_id}
	var e: Dictionary = _entries[asset_id]
	var src := StudioContracts.normalize_path(str(e.get("source_path", "")))
	var kind := str(e.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var dest := StudioContracts.normalize_path(dest_path)
	if dest.is_empty():
		return {"ok": false, "error": "Export destination path is empty"}

	if kind == StudioContracts.KIND_SINGLE_TSCN:
		if not FileAccess.file_exists(src):
			return {"ok": false, "error": "Original source file missing: %s" % src}
		var final_dest := dest
		if DirAccess.dir_exists_absolute(dest) or dest.ends_with("/"):
			final_dest = dest.path_join(src.get_file())
		elif not final_dest.to_lower().ends_with(".tscn"):
			final_dest += ".tscn"
		DirAccess.make_dir_recursive_absolute(final_dest.get_base_dir())
		var err := _copy_file_exact(src, final_dest)
		if err != OK:
			return {"ok": false, "error": "Failed to copy .tscn (err %d)" % err}
		return {"ok": true, "format": "single_tscn", "output_path": final_dest, "preserved_original": true}

	if kind == StudioContracts.KIND_PACKAGE_ZIP:
		if not FileAccess.file_exists(src):
			return {"ok": false, "error": "Original ZIP package missing: %s" % src}
		var final_zip := dest
		if DirAccess.dir_exists_absolute(dest) or dest.ends_with("/"):
			final_zip = dest.path_join(src.get_file())
		elif not final_zip.to_lower().ends_with(".zip"):
			final_zip += ".zip"
		DirAccess.make_dir_recursive_absolute(final_zip.get_base_dir())
		var err2 := _copy_file_exact(src, final_zip)
		if err2 != OK:
			return {"ok": false, "error": "Failed to copy ZIP package (err %d)" % err2}
		return {"ok": true, "format": "package_zip", "output_path": final_zip, "preserved_original": true}

	if kind == StudioContracts.KIND_PACKAGE_DIR:
		if not DirAccess.dir_exists_absolute(src):
			return {"ok": false, "error": "Original package directory missing: %s" % src}
		if dest.to_lower().ends_with(".zip"):
			DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
			var zp := ZIPPacker.new()
			var zerr := zp.open(dest)
			if zerr != OK:
				return {"ok": false, "error": "Failed to create export ZIP (err %d)" % zerr}
			var files := StudioContracts.collect_files_recursive(src)
			var base_prefix := src.trim_suffix("/") + "/"
			for fp: String in files:
				var rel := StudioContracts.normalize_path(fp).trim_prefix(base_prefix)
				var rf := FileAccess.open(fp, FileAccess.READ)
				if rf == null:
					continue
				var buf := rf.get_buffer(rf.get_length())
				rf.close()
				zp.start_file(rel)
				zp.write_file(buf)
				zp.close_file()
			zp.close()
			return {"ok": true, "format": "package_zip", "output_path": dest, "preserved_original": true}
		DirAccess.make_dir_recursive_absolute(dest)
		var files2 := StudioContracts.collect_files_recursive(src)
		var base_prefix2 := src.trim_suffix("/") + "/"
		for fp2: String in files2:
			var rel2 := StudioContracts.normalize_path(fp2).trim_prefix(base_prefix2)
			var target := dest.path_join(rel2)
			DirAccess.make_dir_recursive_absolute(target.get_base_dir())
			var cerr := _copy_file_exact(fp2, target)
			if cerr != OK:
				return {"ok": false, "error": "Failed to copy package file %s (err %d)" % [rel2, cerr]}
		return {"ok": true, "format": "package_dir", "output_path": dest, "preserved_original": true}

	return {"ok": false, "error": "Unsupported asset kind: %s" % kind}

static func _copy_file_exact(src_path: String, dst_path: String) -> Error:
	var rf := FileAccess.open(src_path, FileAccess.READ)
	if rf == null:
		return FileAccess.get_open_error()
	var data := rf.get_buffer(rf.get_length())
	rf.close()
	var wf := FileAccess.open(dst_path, FileAccess.WRITE)
	if wf == null:
		return FileAccess.get_open_error()
	wf.store_buffer(data)
	wf.close()
	return OK
