class_name StudioContracts
extends RefCounted

const STUDIO_VERSION := "1.0.0"
const STUDIO_NAME := "MoodGD Showroom"

static func demo_directory() -> String:
	for start: String in [OS.get_executable_path().get_base_dir(), ProjectSettings.globalize_path("res://")]:
		var folder := normalize_path(start).trim_suffix("/")
		while not folder.is_empty():
			var candidate := folder.path_join("demo_assets")
			if DirAccess.dir_exists_absolute(candidate):
				return candidate
			var parent := folder.get_base_dir()
			if parent == folder:
				break
			folder = parent
	return ""

static func snapshots_directory() -> String:
	if OS.has_feature("standalone"):
		var exe_dir := normalize_path(OS.get_executable_path().get_base_dir()).trim_suffix("/")
		if not exe_dir.is_empty():
			return exe_dir.path_join("Snapshots")
	var proj_dir := normalize_path(ProjectSettings.globalize_path("res://")).trim_suffix("/")
	var program_dir := proj_dir.get_base_dir()
	if not program_dir.is_empty() and program_dir != proj_dir:
		return program_dir.path_join("Snapshots")
	return proj_dir.path_join("Snapshots")

const METADATA_KEYS: Array[String] = ["smart_asset", "moodgd", "smart_asset_studio", "asset_meta"]
const ENV_PRESETS: Array[String] = ["studio", "daylight", "dark", "hdri", "unlit", "asset"]
const CAMERA_VIEWS: Array[String] = ["iso", "front", "back", "left", "right", "top", "bottom"]
const SHOWROOM_PRESETS: Array[String] = ["none", "warehouse", "holo", "trophy"]
const BUILTIN_SHOWROOMS: Dictionary = {
	"warehouse": "res://_studio/showrooms/warehouse_hall.tscn",
	"holo": "res://_studio/showrooms/holo_space.tscn",
	"trophy": "res://_studio/showrooms/trophy_room.tscn",
}

const KIND_SINGLE_TSCN := "single_tscn"
const KIND_PACKAGE_DIR := "package_dir"
const KIND_PACKAGE_ZIP := "package_zip"

const PORTABILITY_SELF_CONTAINED := "self_contained"
const PORTABILITY_SELF_CONTAINED_DYNAMIC_UNVERIFIED := "self_contained_static_only"
const PORTABILITY_EXTERNAL_DEPS := "external_dependencies"
const PORTABILITY_BROKEN_REFS := "broken_references"

const STATUS_PASS := "pass"
const STATUS_WARN := "warn"
const STATUS_FAIL := "fail"
const STATUS_SKIPPED := "skipped"

static func normalize_path(path: String) -> String:
	return path.strip_edges().replace("\\", "/")

const WINDOWS_RESERVED_IDS: Array[String] = [
	"con", "prn", "aux", "nul",
	"com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9",
	"lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9",
]

static func sanitize_id(text: String) -> String:
	var lowered := text.strip_edges().to_lower()
	var out := ""
	var prev_under := false
	for i: int in lowered.length():
		var code := lowered.unicode_at(i)
		var is_alnum := (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
		if is_alnum:
			out += char(code)
			prev_under = false
		elif not prev_under and out.length() > 0:
			out += "_"
			prev_under = true
	out = out.trim_suffix("_")
	if out.is_empty():
		return "asset"
	out = out.substr(0, mini(out.length(), 48))
	if WINDOWS_RESERVED_IDS.has(out):
		out += "_asset"
	return out

static func humanize_name(stem: String) -> String:
	var cleaned := stem.replace("_", " ").replace("-", " ").strip_edges()
	if cleaned.is_empty():
		return "Untitled Asset"
	var parts := cleaned.split(" ", false)
	var titled: PackedStringArray = []
	for p: String in parts:
		if p.length() > 0:
			titled.append(p.substr(0, 1).to_upper() + p.substr(1))
	return " ".join(titled)

static func compute_file_sha256(abs_path: String) -> String:
	if not FileAccess.file_exists(abs_path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return ""
	while f.get_position() < f.get_length():
		var chunk := f.get_buffer(65536)
		if chunk.is_empty():
			break
		ctx.update(chunk)
	f.close()
	return ctx.finish().hex_encode()

static func compute_dir_sha256(abs_dir: String) -> String:
	var files := collect_files_recursive(abs_dir)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var norm_root := normalize_path(abs_dir).trim_suffix("/") + "/"
	for fp: String in files:
		var rel := normalize_path(fp).trim_prefix(norm_root)
		ctx.update(rel.to_utf8_buffer())
		ctx.update(PackedByteArray([0]))
		var fh := compute_file_sha256(fp)
		ctx.update(fh.to_utf8_buffer())
		ctx.update(PackedByteArray([10]))
	return ctx.finish().hex_encode()

static func collect_files_recursive(abs_dir: String, skip_dirs: PackedStringArray = PackedStringArray([".godot", ".git", "__pycache__"])) -> PackedStringArray:
	var out: PackedStringArray = []
	var stack: Array[String] = [normalize_path(abs_dir)]
	while not stack.is_empty():
		var cur: String = stack.pop_back()
		var d := DirAccess.open(cur)
		if d == null:
			continue
		d.list_dir_begin()
		while true:
			var entry := d.get_next()
			if entry == "":
				break
			if entry == "." or entry == "..":
				continue
			var full := cur.path_join(entry)
			if d.current_is_dir():
				if not skip_dirs.has(entry):
					stack.append(full)
			else:
				out.append(full)
		d.list_dir_end()
	return out

static func now_iso() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"

static func type_name(t: int) -> String:
	match t:
		TYPE_NIL: return "null"
		TYPE_BOOL: return "bool"
		TYPE_INT: return "int"
		TYPE_FLOAT: return "float"
		TYPE_STRING: return "String"
		TYPE_STRING_NAME: return "StringName"
		TYPE_NODE_PATH: return "NodePath"
		TYPE_VECTOR2: return "Vector2"
		TYPE_VECTOR2I: return "Vector2i"
		TYPE_VECTOR3: return "Vector3"
		TYPE_VECTOR3I: return "Vector3i"
		TYPE_VECTOR4: return "Vector4"
		TYPE_VECTOR4I: return "Vector4i"
		TYPE_COLOR: return "Color"
		TYPE_RECT2: return "Rect2"
		TYPE_AABB: return "AABB"
		TYPE_QUATERNION: return "Quaternion"
		TYPE_BASIS: return "Basis"
		TYPE_TRANSFORM3D: return "Transform3D"
		TYPE_ARRAY: return "Array"
		TYPE_DICTIONARY: return "Dictionary"
		TYPE_OBJECT: return "Resource"
		_: return "Variant(%d)" % t

static func variant_to_json(v: Variant) -> Variant:
	match typeof(v):
		TYPE_NIL:
			return null
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return v
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_VECTOR2:
			var u: Vector2 = v
			return {"x": u.x, "y": u.y}
		TYPE_VECTOR2I:
			var u2: Vector2i = v
			return {"x": u2.x, "y": u2.y}
		TYPE_VECTOR3:
			var u3: Vector3 = v
			return {"x": u3.x, "y": u3.y, "z": u3.z}
		TYPE_VECTOR3I:
			var u3i: Vector3i = v
			return {"x": u3i.x, "y": u3i.y, "z": u3i.z}
		TYPE_VECTOR4:
			var u4: Vector4 = v
			return {"x": u4.x, "y": u4.y, "z": u4.z, "w": u4.w}
		TYPE_VECTOR4I:
			var u4i: Vector4i = v
			return {"x": u4i.x, "y": u4i.y, "z": u4i.z, "w": u4i.w}
		TYPE_COLOR:
			var c: Color = v
			return {"r": c.r, "g": c.g, "b": c.b, "a": c.a, "html": "#" + c.to_html(true)}
		TYPE_AABB:
			var box: AABB = v
			return {"position": variant_to_json(box.position), "size": variant_to_json(box.size)}
		TYPE_RECT2:
			var rc: Rect2 = v
			return {"position": variant_to_json(rc.position), "size": variant_to_json(rc.size)}
		TYPE_QUATERNION:
			var q: Quaternion = v
			return {"x": q.x, "y": q.y, "z": q.z, "w": q.w}
		TYPE_ARRAY:
			var out_arr: Array = []
			for item: Variant in (v as Array):
				out_arr.append(variant_to_json(item))
			return out_arr
		TYPE_PACKED_STRING_ARRAY:
			var out_sa: Array = []
			for s: String in (v as PackedStringArray):
				out_sa.append(s)
			return out_sa
		TYPE_DICTIONARY:
			var out_dict: Dictionary = {}
			var src: Dictionary = v
			for k: Variant in src.keys():
				out_dict[str(k)] = variant_to_json(src[k])
			return out_dict
		TYPE_OBJECT:
			if v == null:
				return null
			if v is Resource:
				var res: Resource = v
				return {"class": res.get_class(), "path": res.resource_path, "name": res.resource_name}
			return {"class": (v as Object).get_class()}
		_:
			return str(v)

static func try_parse_float(raw: Variant) -> Dictionary:
	if raw is float:
		var fv: float = raw
		if is_nan(fv) or is_inf(fv):
			return {"ok": false, "value": 0.0}
		return {"ok": true, "value": fv}
	if raw is int:
		return {"ok": true, "value": float(raw)}
	if raw is String:
		var s := (raw as String).strip_edges()
		if s.is_valid_float():
			var fv2 := s.to_float()
			if not is_nan(fv2) and not is_inf(fv2):
				return {"ok": true, "value": fv2}
	return {"ok": false, "value": 0.0}

static func safe_float(raw: Variant, fallback: float = 0.0) -> float:
	var res := try_parse_float(raw)
	return float(res["value"]) if bool(res["ok"]) else fallback

static func safe_int(raw: Variant, fallback: int = 0) -> int:
	if raw is int:
		return raw
	if raw is float:
		var fv: float = raw
		if not is_nan(fv) and not is_inf(fv):
			return int(fv)
		return fallback
	if raw is bool:
		return 1 if raw else 0
	if raw is String:
		var s := (raw as String).strip_edges()
		if s.is_valid_int():
			return s.to_int()
		if s.is_valid_float():
			var fv2 := s.to_float()
			if not is_nan(fv2) and not is_inf(fv2):
				return int(fv2)
	return fallback

static func json_to_variant(raw: Variant, target_type: int) -> Variant:
	match target_type:
		TYPE_BOOL:
			if raw is bool:
				return raw
			if raw is int or raw is float:
				return raw != 0
			if raw is String:
				var s := (raw as String).strip_edges().to_lower()
				return s == "true" or s == "1" or s == "yes"
			return bool(raw)
		TYPE_INT:
			return safe_int(raw, 0)
		TYPE_FLOAT:
			return safe_float(raw, 0.0)
		TYPE_STRING:
			return str(raw)
		TYPE_STRING_NAME:
			return StringName(str(raw))
		TYPE_NODE_PATH:
			return NodePath(str(raw))
		TYPE_COLOR:
			if raw is Color:
				return raw
			if raw is String:
				return Color.from_string(raw as String, Color.WHITE)
			if raw is Dictionary:
				var d: Dictionary = raw
				if d.has("html") and not d.has("r"):
					return Color.from_string(str(d["html"]), Color.WHITE)
				return Color(safe_float(d.get("r", 1.0), 1.0), safe_float(d.get("g", 1.0), 1.0), safe_float(d.get("b", 1.0), 1.0), safe_float(d.get("a", 1.0), 1.0))
			if raw is Array:
				var a: Array = raw
				var r := safe_float(a[0], 1.0) if a.size() > 0 else 1.0
				var g := safe_float(a[1], 1.0) if a.size() > 1 else 1.0
				var b := safe_float(a[2], 1.0) if a.size() > 2 else 1.0
				var al := safe_float(a[3], 1.0) if a.size() > 3 else 1.0
				return Color(r, g, b, al)
			return Color.WHITE
		TYPE_VECTOR2:
			if raw is Vector2:
				return raw
			if raw is Dictionary:
				var d2: Dictionary = raw
				return Vector2(safe_float(d2.get("x", 0.0), 0.0), safe_float(d2.get("y", 0.0), 0.0))
			if raw is Array:
				var a2: Array = raw
				return Vector2(safe_float(a2[0], 0.0) if a2.size() > 0 else 0.0, safe_float(a2[1], 0.0) if a2.size() > 1 else 0.0)
			return Vector2.ZERO
		TYPE_VECTOR2I:
			var v2: Vector2 = json_to_variant(raw, TYPE_VECTOR2)
			return Vector2i(int(roundf(v2.x)), int(roundf(v2.y)))
		TYPE_VECTOR3:
			if raw is Vector3:
				return raw
			if raw is Dictionary:
				var d3: Dictionary = raw
				return Vector3(safe_float(d3.get("x", 0.0), 0.0), safe_float(d3.get("y", 0.0), 0.0), safe_float(d3.get("z", 0.0), 0.0))
			if raw is Array:
				var a3: Array = raw
				return Vector3(
					safe_float(a3[0], 0.0) if a3.size() > 0 else 0.0,
					safe_float(a3[1], 0.0) if a3.size() > 1 else 0.0,
					safe_float(a3[2], 0.0) if a3.size() > 2 else 0.0
				)
			return Vector3.ZERO
		TYPE_VECTOR3I:
			var v3: Vector3 = json_to_variant(raw, TYPE_VECTOR3)
			return Vector3i(int(roundf(v3.x)), int(roundf(v3.y)), int(roundf(v3.z)))
		TYPE_VECTOR4:
			if raw is Vector4:
				return raw
			if raw is Dictionary:
				var d4: Dictionary = raw
				return Vector4(safe_float(d4.get("x", 0.0), 0.0), safe_float(d4.get("y", 0.0), 0.0), safe_float(d4.get("z", 0.0), 0.0), safe_float(d4.get("w", 0.0), 0.0))
			if raw is Array:
				var a4: Array = raw
				return Vector4(
					safe_float(a4[0], 0.0) if a4.size() > 0 else 0.0,
					safe_float(a4[1], 0.0) if a4.size() > 1 else 0.0,
					safe_float(a4[2], 0.0) if a4.size() > 2 else 0.0,
					safe_float(a4[3], 0.0) if a4.size() > 3 else 0.0
				)
			return Vector4.ZERO
		TYPE_VECTOR4I:
			var v4: Vector4 = json_to_variant(raw, TYPE_VECTOR4)
			return Vector4i(int(roundf(v4.x)), int(roundf(v4.y)), int(roundf(v4.z)), int(roundf(v4.w)))
		_:
			return raw
