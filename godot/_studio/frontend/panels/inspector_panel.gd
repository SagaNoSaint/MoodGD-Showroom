class_name InspectorPanel
extends PanelContainer

signal load_showroom_requested()

var _backend: StudioBackend
var _active_tab: String = "transform"
var _tab_buttons: Dictionary = {}
var _scroll: ScrollContainer
var _content_box: VBoxContainer
var _reset_all_btn: Button
var _syncing_transform_ui: bool = false
var _size_slider: HSlider
var _turn_slider: HSlider

func _ready() -> void:
	clip_contents = true
	add_theme_stylebox_override("panel", StudioTheme.make_clear_box(4, 4))
	_build_ui()

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	root.add_child(head)

	var title := StudioTheme.make_section_label("Inspector")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)

	_reset_all_btn = StudioTheme.make_deck_button("Reset", "Put the asset back the way it came")
	_reset_all_btn.visible = false
	_reset_all_btn.pressed.connect(func() -> void:
		if _backend != null:
			_backend.reset_asset_transform()
	)
	head.add_child(_reset_all_btn)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 3)
	root.add_child(tab_row)

	for pair: Array in [
		["transform", "Settings"],
		["showroom", "Room"],
	]:
		var key: String = pair[0]
		var lbl: String = pair[1]
		var btn := StudioTheme.make_deck_toggle(lbl, key == _active_tab, "", true)
		btn.name = "InspectorTab_" + key
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void: _set_tab(key))
		_tab_buttons[key] = btn
		tab_row.add_child(btn)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.focus_mode = Control.FOCUS_NONE
	root.add_child(_scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content_box)

func bind_backend(backend: StudioBackend) -> void:
	_backend = backend
	_backend.asset_loaded.connect(func(_aid: String, _info: Dictionary) -> void:
		refresh()
	)
	_backend.asset_unloaded.connect(func() -> void:
		refresh()
	)
	_backend.showroom_changed.connect(func(_st: Dictionary) -> void:
		if _active_tab == "showroom":
			refresh()
	)
	_backend.asset_transform_changed.connect(_sync_transform_widgets)
	_backend.environment_changed.connect(_sync_pixel_widgets)
	_backend.camera_changed.connect(_sync_camera_widgets)
	refresh()

func open_showroom_tab() -> void:
	_set_tab("showroom")

func open_tab(tab_key: String) -> void:
	if _tab_buttons.has(tab_key):
		_set_tab(tab_key)

func _set_tab(tab_key: String) -> void:
	_active_tab = tab_key
	for k: Variant in _tab_buttons.keys():
		(_tab_buttons[k] as Button).set_pressed_no_signal(str(k) == _active_tab)
	refresh()

func refresh() -> void:
	_clear_content()
	_size_slider = null
	_turn_slider = null

	_reset_all_btn.visible = (_active_tab == "transform" and _backend != null and not _backend.active_asset_id.is_empty())

	if _backend == null:
		return
	if _active_tab == "showroom":
		_render_showroom_tab()
	elif _backend.active_asset_id.is_empty():
		if _active_tab == "transform":
			_render_camera_card()
			_render_pixel_pass_card()
			_render_chromatic_aberration_card()
	else:
		_render_transform_tab()
	_fit_to_dock_width(_content_box)

static func _fit_to_dock_width(root_node: Node) -> void:
	for n: Node in root_node.find_children("*", "", true, false):
		var parent := n.get_parent()
		if n is Label:
			var lbl := n as Label
			if lbl.clip_text or lbl.autowrap_mode != TextServer.AUTOWRAP_OFF:
				continue
			if parent is VBoxContainer:
				lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			elif (parent is PanelContainer and parent.get_parent() is VBoxContainer) or (lbl.size_flags_horizontal & Control.SIZE_EXPAND) != 0:
				lbl.clip_text = true
				lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		elif n is Button:
			var btn := n as Button
			if parent is VBoxContainer or (btn.size_flags_horizontal & Control.SIZE_EXPAND) != 0:
				btn.clip_text = true
				btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _render_transform_tab() -> void:
	var xf := _backend.get_asset_transform()
	var is_2d := bool(xf.get("is_2d", false))
	var rot := StudioContracts.json_to_variant(xf.get("rotation_degrees"), TYPE_VECTOR3) as Vector3
	var uni := float(xf.get("uniform_scale", 1.0))

	_render_actions_card()
	_render_camera_card()

	var card := StudioTheme.make_card_panel()
	_content_box.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	vb.add_child(StudioTheme.make_section_label("Size"))
	_size_slider = _add_value_slider(vb, "AssetUniformScaleSlider", 0.1, 5.0, 0.05, clampf(uni, 0.1, 5.0), _size_label, func(v: float) -> void:
		_backend.set_asset_transform({"uniform_scale": v})
	)
	var presets := GridContainer.new()
	presets.columns = 3
	presets.add_theme_constant_override("h_separation", 4)
	presets.add_theme_constant_override("v_separation", 4)
	vb.add_child(presets)
	for preset_v: float in [0.25, 0.5, 1.0, 2.0, 4.0]:
		var plbl := "%sx" % str(preset_v)
		var sbtn := StudioTheme.make_deck_button(plbl, "", false, true)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sv_capture := preset_v
		sbtn.pressed.connect(func() -> void:
			_backend.set_asset_transform({"uniform_scale": sv_capture})
		)
		presets.add_child(sbtn)

	vb.add_child(StudioTheme.make_section_label("Turn"))
	var turn_now := rot.z if is_2d else rot.y
	_turn_slider = _add_value_slider(vb, "AssetTurnSlider", -180.0, 180.0, 1.0, wrapf(turn_now, -180.0, 180.0), _turn_label, func(v: float) -> void:
		var cur := StudioContracts.json_to_variant(_backend.get_asset_transform().get("rotation_degrees"), TYPE_VECTOR3) as Vector3
		if is_2d:
			cur.z = v
		else:
			cur.y = v
		_backend.set_asset_transform({"rotation_degrees": StudioContracts.variant_to_json(cur)})
	)

	if not is_2d:
		var quick_row := GridContainer.new()
		quick_row.columns = 2
		quick_row.add_theme_constant_override("h_separation", 4)
		quick_row.add_theme_constant_override("v_separation", 4)
		vb.add_child(quick_row)
		var btn_floor := StudioTheme.make_deck_button("Floor", "Stand the asset on the floor", false, true)
		btn_floor.name = "DropToFloorButton"
		btn_floor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn_floor.pressed.connect(func() -> void: _backend.drop_asset_to_floor())
		quick_row.add_child(btn_floor)
		var btn_center := StudioTheme.make_deck_button("Center", "Move the asset to the middle of the room", false, true)
		btn_center.name = "CenterXZButton"
		btn_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn_center.pressed.connect(func() -> void: _backend.center_asset_xz())
		quick_row.add_child(btn_center)
		var btn_turn := StudioTheme.make_deck_button("+90", "Turn a quarter", false, true)
		btn_turn.name = "TurnQuarterButton"
		btn_turn.pressed.connect(func() -> void:
			var cur := StudioContracts.json_to_variant(_backend.get_asset_transform().get("rotation_degrees"), TYPE_VECTOR3) as Vector3
			cur.y = wrapf(cur.y + 90.0, -180.0, 180.0)
			_backend.set_asset_transform({"rotation_degrees": StudioContracts.variant_to_json(cur)})
		)
		_turn_slider.get_parent().add_child(btn_turn)

	_render_pixel_pass_card()
	_render_chromatic_aberration_card()

func _add_value_slider(parent: VBoxContainer, slider_name: String, lo: float, hi: float, stp: float, cur: float, fmt: Callable, on_change: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var slider := StudioTheme.make_deck_slider(lo, hi, stp, cur)
	slider.name = slider_name
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var val_lbl := Label.new()
	val_lbl.name = slider_name + "Value"
	val_lbl.custom_minimum_size = Vector2(38, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.text = fmt.call(cur)
	row.add_child(val_lbl)
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = fmt.call(v)
		if not _syncing_transform_ui:
			on_change.call(v)
	)
	return slider

static func _size_label(v: float) -> String:
	return "%.2fx" % v

static func _turn_label(v: float) -> String:
	return "%d°" % int(roundf(v))

func _render_camera_card() -> void:
	var st := _backend.stage.get_camera_state()
	var card := StudioTheme.make_card_panel()
	_content_box.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)
	vb.add_child(StudioTheme.make_section_label("Camera"))
	var row := GridContainer.new()
	row.columns = 2
	row.add_theme_constant_override("h_separation", 4)
	vb.add_child(row)
	var std_btn := StudioTheme.make_deck_button("Standard", "Perspective view, framed, room defaults", false, true)
	std_btn.name = "CameraPresetStandard"
	std_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	std_btn.pressed.connect(func() -> void: _backend.apply_camera_preset("standard"))
	row.add_child(std_btn)
	var iso_btn := StudioTheme.make_deck_toggle("Isometric", str(st.get("preset", "")) == "isometric", "2:1 orthographic view from the diagonal, world bend off. Drag turns it in 90 degree steps", true)
	iso_btn.name = "CameraPresetIsometric"
	iso_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	iso_btn.disabled = bool(st.get("is_2d", false))
	iso_btn.toggled.connect(func(on: bool) -> void: _backend.apply_camera_preset("isometric" if on else "standard"))
	row.add_child(iso_btn)
	var noclip_btn := StudioTheme.make_deck_toggle("No-Clip", bool(st.get("noclip", false)), "Let the camera fly through room walls and buildings instead of sliding along them", true)
	noclip_btn.name = "CameraNoClipToggle"
	noclip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	noclip_btn.disabled = bool(st.get("is_2d", false))
	noclip_btn.toggled.connect(func(on: bool) -> void: _backend.set_camera_noclip(on))
	vb.add_child(noclip_btn)

func _sync_camera_widgets(st: Dictionary) -> void:
	var iso_btn := _content_box.find_child("CameraPresetIsometric", true, false) as Button
	if iso_btn != null:
		iso_btn.set_pressed_no_signal(str(st.get("preset", "")) == "isometric")
		iso_btn.disabled = bool(st.get("is_2d", false))
	var noclip_btn := _content_box.find_child("CameraNoClipToggle", true, false) as Button
	if noclip_btn != null:
		noclip_btn.set_pressed_no_signal(bool(st.get("noclip", false)))
		noclip_btn.disabled = bool(st.get("is_2d", false))

func _render_pixel_pass_card() -> void:
	var px := int(_backend.stage.get_environment_state().get("pixel_size", 1))
	var card := StudioTheme.make_card_panel()
	_content_box.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)
	vb.add_child(StudioTheme.make_section_label("Pixel Pass"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	vb.add_child(row)
	var slider := StudioTheme.make_deck_slider(1.0, 8.0, 1.0, float(px))
	slider.name = "PixelPassSlider"
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var val_lbl := Label.new()
	val_lbl.name = "PixelPassValue"
	val_lbl.custom_minimum_size = Vector2(34, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.text = _pixel_label(px)
	row.add_child(val_lbl)
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = _pixel_label(int(v))
		_backend.set_environment({"pixel_size": int(v)})
	)

func _render_chromatic_aberration_card() -> void:
	var ca := float(_backend.stage.get_environment_state().get("chromatic_aberration", 0.0))
	var card := StudioTheme.make_card_panel()
	_content_box.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)
	vb.add_child(StudioTheme.make_section_label("Lens Aberration"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	vb.add_child(row)
	var slider := StudioTheme.make_deck_slider(0.0, 1.0, 0.05, ca)
	slider.name = "ChromaticAberrationSlider"
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var val_lbl := Label.new()
	val_lbl.name = "ChromaticAberrationValue"
	val_lbl.custom_minimum_size = Vector2(34, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.text = _ca_label(ca)
	row.add_child(val_lbl)
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = _ca_label(v)
		_backend.set_environment({"chromatic_aberration": v})
	)

func _sync_pixel_widgets(st: Dictionary) -> void:
	var px := int(st.get("pixel_size", 1))
	var slider := _content_box.find_child("PixelPassSlider", true, false) as HSlider
	if slider != null and int(slider.value) != px:
		slider.set_value_no_signal(float(px))
	var val_lbl := _content_box.find_child("PixelPassValue", true, false) as Label
	if val_lbl != null:
		val_lbl.text = _pixel_label(px)
	var ca := float(st.get("chromatic_aberration", 0.0))
	var ca_slider := _content_box.find_child("ChromaticAberrationSlider", true, false) as HSlider
	if ca_slider != null and not is_equal_approx(float(ca_slider.value), ca):
		ca_slider.set_value_no_signal(ca)
	var ca_lbl := _content_box.find_child("ChromaticAberrationValue", true, false) as Label
	if ca_lbl != null:
		ca_lbl.text = _ca_label(ca)

static func _pixel_label(px: int) -> String:
	return "OFF" if px <= 1 else "%dx" % px

static func _ca_label(v: float) -> String:
	return "OFF" if v <= 0.001 else "%d%%" % int(roundf(v * 100.0))

func _sync_transform_widgets(xf: Dictionary) -> void:
	if _active_tab != "transform":
		return
	_syncing_transform_ui = true
	var is_2d := bool(xf.get("is_2d", false))
	var rot := StudioContracts.json_to_variant(xf.get("rotation_degrees"), TYPE_VECTOR3) as Vector3
	var uni := float(xf.get("uniform_scale", 1.0))
	if _size_slider != null and is_instance_valid(_size_slider):
		_size_slider.value = clampf(uni, _size_slider.min_value, _size_slider.max_value)
	if _turn_slider != null and is_instance_valid(_turn_slider):
		_turn_slider.value = wrapf(rot.z if is_2d else rot.y, -180.0, 180.0)
	_syncing_transform_ui = false

func _render_actions_card() -> void:
	var actions := _backend.list_actions()
	if actions.is_empty():
		return
	var act_card := StudioTheme.make_card_panel()
	_content_box.add_child(act_card)
	var avb := VBoxContainer.new()
	avb.name = "SceneActionsCard"
	avb.add_theme_constant_override("separation", 6)
	act_card.add_child(avb)
	avb.add_child(StudioTheme.make_section_label("Actions"))
	for act: Dictionary in actions:
		var method_name := str(act["method"])
		var valid := bool(act.get("valid", false))
		var btn := StudioTheme.make_deck_button(str(act.get("label", method_name)), "", valid)
		btn.name = "SceneAction_" + method_name
		btn.disabled = not valid
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void: _backend.invoke_action(method_name))
		avb.add_child(btn)

func _render_showroom_tab() -> void:
	var active := _backend.get_showroom_state()
	var active_id := str(active.get("id", "none"))
	var active_path := str(active.get("path", "")).to_lower()

	var list_card := StudioTheme.make_card_panel()
	_content_box.add_child(list_card)
	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 5)
	list_card.add_child(lvb)
	var room_grid := GridContainer.new()
	room_grid.columns = 1
	room_grid.add_theme_constant_override("h_separation", 4)
	room_grid.add_theme_constant_override("v_separation", 4)
	lvb.add_child(room_grid)

	for sr: Dictionary in _backend.list_showrooms():
		var sid := str(sr.get("id", "none"))
		var spath := str(sr.get("path", ""))
		var is_cur := (active_path != "" and spath.to_lower() == active_path) or (active_path == "" and sid == active_id)
		var btn := StudioTheme.make_deck_toggle(str(sr.get("name", sid)), is_cur, str(sr.get("description", "")))
		btn.name = "RoomButton_" + sid
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.custom_minimum_size = Vector2(0, 30)
		var target := sid if StudioContracts.SHOWROOM_PRESETS.has(sid) else spath
		btn.pressed.connect(func() -> void:
			_backend.set_showroom(target)
		)
		room_grid.add_child(btn)

	var load_btn := StudioTheme.make_deck_button("Load Room .tscn...","Pick any .tscn file to host imported assets", true)
	load_btn.pressed.connect(func() -> void: load_showroom_requested.emit())
	lvb.add_child(load_btn)

	var props := _backend.list_showroom_properties()
	if props.is_empty():
		return

	var hdr := HBoxContainer.new()
	_content_box.add_child(hdr)
	var slbl := StudioTheme.make_section_label("Room Settings")
	slbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(slbl)
	var rst := StudioTheme.make_deck_button("Reset", "Restore showroom defaults", false, true)
	rst.pressed.connect(func() -> void:
		_backend.reset_showroom_properties()
		refresh()
	)
	hdr.add_child(rst)

	var current_group := ""
	var card_vb: VBoxContainer = null
	for p: Dictionary in props:
		var grp := str(p.get("group", ""))
		if grp.is_empty():
			grp = str(p.get("category", "Showroom Controls"))
		if grp != current_group or card_vb == null:
			current_group = grp
			var card := StudioTheme.make_card_panel()
			_content_box.add_child(card)
			card_vb = VBoxContainer.new()
			card_vb.add_theme_constant_override("separation", 6)
			card.add_child(card_vb)
			card_vb.add_child(StudioTheme.make_section_label(grp))
		var pname := str(p["name"])
		var row := PropertyEditors.build_editor_row(
			p,
			func(nv: Variant) -> void: _backend.set_showroom_property(pname, nv),
			Callable()
		)
		card_vb.add_child(row)

func _clear_content() -> void:
	for ch: Node in _content_box.get_children():
		_content_box.remove_child(ch)
		ch.queue_free()
