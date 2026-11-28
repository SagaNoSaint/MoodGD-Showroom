class_name ModalDialogs
extends Node

signal file_import_chosen(path: String)
signal folder_import_chosen(path: String)
signal export_path_chosen(asset_id: String, path: String)
signal screenshot_path_chosen(path: String)
signal turntable_path_chosen(path: String)
signal showroom_file_chosen(path: String)
signal user_tags_saved(asset_id: String, tags: Array)

var _import_file_dlg: FileDialog
var _import_dir_dlg: FileDialog
var _export_dlg: FileDialog
var _shot_dlg: FileDialog
var _turntable_dlg: FileDialog
var _showroom_dlg: FileDialog
var _tags_win: Window
var _tags_edit: LineEdit
var _pending_export_id: String = ""
var _pending_tags_id: String = ""

func _ready() -> void:
	_import_file_dlg = FileDialog.new()
	_import_file_dlg.title = "Import Asset"
	_import_file_dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_file_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_import_file_dlg.filters = PackedStringArray(["*.tscn, *.glb, *.gltf, *.zip ; All Supported", "*.tscn ; Godot Scene", "*.glb, *.gltf ; glTF Model", "*.zip ; Asset Package ZIP"])
	_import_file_dlg.size = Vector2i(760, 480)
	_import_file_dlg.file_selected.connect(func(p: String) -> void: file_import_chosen.emit(p))
	add_child(_import_file_dlg)

	_import_dir_dlg = FileDialog.new()
	_import_dir_dlg.title = "Import Multi-File Asset Package Folder"
	_import_dir_dlg.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_import_dir_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_import_dir_dlg.size = Vector2i(760, 480)
	_import_dir_dlg.dir_selected.connect(func(p: String) -> void: folder_import_chosen.emit(p))
	add_child(_import_dir_dlg)

	_export_dlg = FileDialog.new()
	_export_dlg.title = "Export Asset in Original Native Format"
	_export_dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_export_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_export_dlg.size = Vector2i(760, 480)
	_export_dlg.file_selected.connect(func(p: String) -> void:
		if _pending_export_id != "":
			export_path_chosen.emit(_pending_export_id, p)
	)
	add_child(_export_dlg)

	_shot_dlg = FileDialog.new()
	_shot_dlg.title = "Save Viewport Screenshot"
	_shot_dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_shot_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_shot_dlg.filters = PackedStringArray(["*.png ; PNG Image"])
	_shot_dlg.size = Vector2i(760, 480)
	_shot_dlg.file_selected.connect(func(p: String) -> void: screenshot_path_chosen.emit(p))
	add_child(_shot_dlg)

	_turntable_dlg = FileDialog.new()
	_turntable_dlg.title = "Save Turntable"
	_turntable_dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_turntable_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_turntable_dlg.size = Vector2i(760, 480)
	_turntable_dlg.file_selected.connect(func(p: String) -> void: turntable_path_chosen.emit(p))
	add_child(_turntable_dlg)

	_showroom_dlg = FileDialog.new()
	_showroom_dlg.title = "Load Custom Showroom Scene (.tscn)"
	_showroom_dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_showroom_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_showroom_dlg.filters = PackedStringArray(["*.tscn ; Godot Showroom Scene"])
	_showroom_dlg.size = Vector2i(760, 480)
	_showroom_dlg.file_selected.connect(func(p: String) -> void: showroom_file_chosen.emit(p))
	add_child(_showroom_dlg)

	for picker: FileDialog in [_import_file_dlg, _import_dir_dlg, _export_dlg, _shot_dlg, _showroom_dlg, _turntable_dlg]:
		picker.use_native_dialog = true
	_build_tags_dialog()

func _build_tags_dialog() -> void:
	_tags_win = Window.new()
	_tags_win.title = "Edit User Tags"
	_tags_win.size = Vector2i(380, 140)
	_tags_win.visible = false
	_tags_win.close_requested.connect(func() -> void: _tags_win.hide())
	add_child(_tags_win)

	var pc := PanelContainer.new()
	pc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pc.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_PANEL, StudioTheme.BORDER_BRIGHT, 1, 0, 12, 14))
	_tags_win.add_child(pc)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)

	var lbl := Label.new()
	lbl.text = "Comma-separated custom tags (stored in studio library, never modifies source):"
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(lbl)

	_tags_edit = LineEdit.new()
	_tags_edit.placeholder_text = "hero, fantasy, ready"
	vb.add_child(_tags_edit)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 6)
	vb.add_child(btns)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.focus_mode = Control.FOCUS_ALL
	cancel.pressed.connect(func() -> void: _tags_win.hide())
	btns.add_child(cancel)

	var save := Button.new()
	save.text = "Save Tags"
	save.focus_mode = Control.FOCUS_ALL
	save.pressed.connect(_save_tags)
	btns.add_child(save)

func open_import_file(start_dir: String = "") -> void:
	if start_dir != "" and DirAccess.dir_exists_absolute(start_dir):
		_import_file_dlg.current_dir = start_dir
	_import_file_dlg.popup_centered()

func open_import_folder(start_dir: String = "") -> void:
	if start_dir != "" and DirAccess.dir_exists_absolute(start_dir):
		_import_dir_dlg.current_dir = start_dir
	_import_dir_dlg.popup_centered()

func open_export(asset_id: String, entry: Dictionary, default_dir: String) -> void:
	_pending_export_id = asset_id
	var kind := str(entry.get("source_kind", StudioContracts.KIND_SINGLE_TSCN))
	var src_file := str(entry.get("source_path", "")).get_file()
	if kind == StudioContracts.KIND_SINGLE_TSCN:
		_export_dlg.filters = PackedStringArray(["*.tscn ; Standalone Godot Scene"])
		_export_dlg.current_file = src_file if src_file.ends_with(".tscn") else "%s.tscn" % asset_id
	else:
		_export_dlg.filters = PackedStringArray(["*.zip ; Native Asset Package ZIP"])
		_export_dlg.current_file = src_file if src_file.ends_with(".zip") else "%s.zip" % asset_id
	if default_dir != "":
		_export_dlg.current_dir = default_dir
	_export_dlg.popup_centered()

func open_screenshot(default_dir: String, asset_id: String) -> void:
	if default_dir != "":
		_shot_dlg.current_dir = default_dir
	_shot_dlg.current_file = "%s_capture.png" % (asset_id if asset_id != "" else "viewport")
	_shot_dlg.popup_centered()

func open_turntable(default_dir: String, asset_id: String, ext: String) -> void:
	if default_dir != "":
		_turntable_dlg.current_dir = default_dir
	var labels := {"gif": "GIF Animation", "mp4": "MP4 Video", "png": "PNG Sprite Sheet"}
	_turntable_dlg.filters = PackedStringArray(["*.%s ; %s" % [ext, str(labels.get(ext, ext.to_upper()))]])
	_turntable_dlg.current_file = "%s_turntable.%s" % [asset_id if asset_id != "" else "asset", ext]
	_turntable_dlg.popup_centered()

func open_load_showroom(start_dir: String = "") -> void:
	if start_dir != "" and DirAccess.dir_exists_absolute(start_dir):
		_showroom_dlg.current_dir = start_dir
	_showroom_dlg.popup_centered()

func open_edit_tags(asset_id: String, current_tags: Array) -> void:
	_pending_tags_id = asset_id
	var parts: PackedStringArray = []
	for t: Variant in current_tags:
		parts.append(str(t))
	_tags_edit.text = ", ".join(parts)
	_tags_win.popup_centered()
	_tags_edit.grab_focus()

func _save_tags() -> void:
	_tags_win.hide()
	var parsed: Array[String] = []
	for raw: String in _tags_edit.text.split(","):
		var s := raw.strip_edges().to_lower()
		if s != "" and not parsed.has(s):
			parsed.append(s)
	user_tags_saved.emit(_pending_tags_id, parsed)
