class_name LibraryPanel
extends PanelContainer

signal asset_selected(asset_id: String)
signal export_asset_requested(asset_id: String)
signal edit_tags_requested(asset_id: String)

var _backend: StudioBackend
var _count_lbl: Label
var _search_edit: LineEdit
var _items_container: Control
var _scroll: ScrollContainer
var _ctx_menu: PopupMenu
var _ctx_asset_id: String = ""

func _ready() -> void:
	custom_minimum_size = Vector2(158, 0)
	add_theme_stylebox_override("panel", StudioTheme.make_clear_box(2, 2))
	_build_ui()

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 5)
	add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 3)
	root.add_child(head)

	var title := StudioTheme.make_section_label("Library")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)

	_count_lbl = Label.new()
	_count_lbl.text = "0"
	_count_lbl.add_theme_font_size_override("font_size", 11)
	_count_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	head.add_child(_count_lbl)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Search..."
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(_t: String) -> void: refresh_list())
	_search_edit.text_submitted.connect(func(_t: String) -> void: _search_edit.release_focus())
	root.add_child(_search_edit)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.focus_mode = Control.FOCUS_NONE
	root.add_child(_scroll)

	_items_container = VBoxContainer.new()
	_items_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items_container.add_theme_constant_override("separation", 4)
	_scroll.add_child(_items_container)

	_ctx_menu = PopupMenu.new()
	_ctx_menu.add_item("Load Asset", 0)
	_ctx_menu.add_item("Reload from Source", 1)
	_ctx_menu.add_item("Validate Asset", 2)
	_ctx_menu.add_item("Clean-Project Validate", 3)
	_ctx_menu.add_separator()
	_ctx_menu.add_item("Toggle Favorite", 4)
	_ctx_menu.add_item("Edit User Tags...", 5)
	_ctx_menu.add_item("Export Original...", 6)
	_ctx_menu.add_item("Reveal Source Location", 7)
	_ctx_menu.add_separator()
	_ctx_menu.add_item("Remove from Library", 8)
	_ctx_menu.id_pressed.connect(_on_ctx_action)
	add_child(_ctx_menu)

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_backend.library_changed.connect(refresh_all)
	_backend.asset_updated.connect(func(_aid: String) -> void: refresh_list())
	_backend.asset_loaded.connect(func(_aid: String, _info: Dictionary) -> void: refresh_list())
	_backend.asset_unloaded.connect(refresh_list)
	refresh_all()

func refresh_all() -> void:
	refresh_list()

func refresh_list() -> void:
	if _backend == null:
		return
	var assets := _backend.list_assets({
		"search": _search_edit.text,
		"sort": "recent",
	})
	_count_lbl.text = "%d" % assets.size()

	for ch: Node in _items_container.get_children():
		_items_container.remove_child(ch)
		ch.queue_free()

	if assets.is_empty():
		var empty := Label.new()
		empty.text = "No matching assets."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
		_items_container.add_child(empty)
		return

	for e: Dictionary in assets:
		_items_container.add_child(_build_list_row(e))

static func display_path(entry: Dictionary) -> String:
	return StudioBackend.original_source_of(entry).replace("/", "\\")

func _build_list_row(entry: Dictionary) -> Control:
	var aid := str(entry.get("id", ""))
	var meta: Dictionary = entry.get("metadata", {})
	var is_active := aid == _backend.active_asset_id
	var path_text := display_path(entry)

	var row_panel := PanelContainer.new()
	row_panel.name = "LibraryRow_%s" % aid
	row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_panel.add_theme_stylebox_override(
		"panel",
		StudioTheme.make_box(
			StudioTheme.BG_ACTIVE if is_active else StudioTheme.BG_CARD,
			StudioTheme.ACCENT if is_active else StudioTheme.BORDER,
			1, 4, 5, 8
		)
	)
	row_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row_panel.tooltip_text = path_text
	row_panel.gui_input.connect(func(ev: InputEvent) -> void: _on_card_input(ev, aid))

	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)
	row_panel.add_child(vb)

	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 6)
	vb.add_child(hb)

	var badge := StudioTheme.make_badge(str(meta.get("type", "3D")), _portability_color(str(entry.get("portability", ""))))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(badge)

	var name_lbl := Label.new()
	name_lbl.name = "AssetName"
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.text = str(meta.get("name", aid))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hb.add_child(name_lbl)

	var path_lbl := Label.new()
	path_lbl.name = "AssetPath"
	path_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	path_lbl.text = path_text
	path_lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	path_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_lbl.custom_minimum_size = Vector2(1, 0)
	StudioTheme.apply_mono_font(path_lbl, 10)
	path_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	vb.add_child(path_lbl)

	return row_panel

func _on_card_input(ev: InputEvent, aid: String) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			asset_selected.emit(aid)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_ctx_asset_id = aid
			_ctx_menu.position = Vector2i(get_viewport().get_mouse_position())
			_ctx_menu.popup()

func _on_ctx_action(id: int) -> void:
	if _backend == null or _ctx_asset_id.is_empty():
		return
	match id:
		0: asset_selected.emit(_ctx_asset_id)
		1: _backend.reload_asset(_ctx_asset_id)
		2: _backend.validate_asset(_ctx_asset_id, {"clean_project": false})
		3: _backend.validate_asset(_ctx_asset_id, {"clean_project": true})
		4:
			var e := _backend.get_asset_entry(_ctx_asset_id)
			_backend.set_favorite(_ctx_asset_id, not bool(e.get("favorite", false)))
		5: edit_tags_requested.emit(_ctx_asset_id)
		6: export_asset_requested.emit(_ctx_asset_id)
		7: _backend.reveal_in_file_manager(_ctx_asset_id)
		8: _backend.remove_asset(_ctx_asset_id)

static func _portability_color(port: String) -> Color:
	match port:
		StudioContracts.PORTABILITY_SELF_CONTAINED: return StudioTheme.SUCCESS
		StudioContracts.PORTABILITY_SELF_CONTAINED_DYNAMIC_UNVERIFIED: return StudioTheme.WARNING
		StudioContracts.PORTABILITY_EXTERNAL_DEPS: return StudioTheme.ACCENT
		_: return StudioTheme.DANGER
