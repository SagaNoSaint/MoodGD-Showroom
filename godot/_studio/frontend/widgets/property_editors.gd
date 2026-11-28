class_name PropertyEditors
extends RefCounted

static func build_editor_row(spec: Dictionary, on_change: Callable, on_reset: Callable) -> Control:
	var container := VBoxContainer.new()
	container.add_theme_constant_override("separation", 3)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	container.add_child(header)

	var name_lbl := Label.new()
	name_lbl.text = StudioContracts.humanize_name(str(spec.get("name", "")))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.tooltip_text = "%s (%s)" % [str(spec.get("name", "")), str(spec.get("type_name", ""))]
	header.add_child(name_lbl)

	if on_reset.is_valid():
		var rst := StudioTheme.make_deck_button("R", "Restore default value")
		rst.custom_minimum_size = Vector2(22, 20)
		rst.add_theme_font_size_override("font_size", 10)
		rst.pressed.connect(on_reset)
		header.add_child(rst)

	var ptype := int(spec.get("type", TYPE_NIL))
	var val: Variant = spec.get("value")
	var rng: Dictionary = spec.get("range", {}) if spec.get("range") is Dictionary else {}
	var enum_opts: Array = spec.get("enum_options", []) if spec.get("enum_options") is Array else []

	match ptype:
		TYPE_BOOL:
			var chk := StudioTheme.make_deck_toggle("Enabled" if bool(val) else "Disabled", bool(val))
			chk.toggled.connect(func(p: bool) -> void:
				chk.text = "Enabled" if p else "Disabled"
				on_change.call(p)
			)
			container.add_child(chk)
		TYPE_INT:
			if not enum_opts.is_empty():
				var opt := OptionButton.new()
				opt.focus_mode = Control.FOCUS_NONE
				var sel_idx := 0
				for i: int in enum_opts.size():
					var eo: Dictionary = enum_opts[i]
					opt.add_item(str(eo.get("label", "")), int(eo.get("value", i)))
					if int(eo.get("value", i)) == int(val):
						sel_idx = i
				opt.selected = sel_idx
				opt.item_selected.connect(func(idx: int) -> void:
					on_change.call(opt.get_item_id(idx))
				)
				container.add_child(opt)
			elif not rng.is_empty():
				container.add_child(_build_range_row(float(rng["min"]), float(rng["max"]), maxf(1.0, float(rng.get("step", 1.0))), float(val), true, on_change))
			else:
				container.add_child(_build_spin_row(float(val), true, on_change))
		TYPE_FLOAT:
			if not rng.is_empty():
				container.add_child(_build_range_row(float(rng["min"]), float(rng["max"]), maxf(0.001, float(rng.get("step", 0.01))), float(val), false, on_change))
			else:
				container.add_child(_build_spin_row(float(val), false, on_change))
		TYPE_STRING, TYPE_STRING_NAME:
			var le := LineEdit.new()
			le.text = str(val if val != null else "")
			le.text_submitted.connect(func(t: String) -> void:
				on_change.call(t)
				le.release_focus()
			)
			le.focus_exited.connect(func() -> void:
				on_change.call(le.text)
			)
			container.add_child(le)
		TYPE_COLOR:
			var col_row := HBoxContainer.new()
			col_row.add_theme_constant_override("separation", 6)
			var c := StudioContracts.json_to_variant(val, TYPE_COLOR) as Color
			var picker := ColorPickerButton.new()
			picker.focus_mode = Control.FOCUS_NONE
			picker.custom_minimum_size = Vector2(54, 24)
			picker.color = c
			var hex_lbl := Label.new()
			hex_lbl.text = "#" + c.to_html(true).to_upper()
			hex_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
			picker.color_changed.connect(func(nc: Color) -> void:
				hex_lbl.text = "#" + nc.to_html(true).to_upper()
				on_change.call(StudioContracts.variant_to_json(nc))
			)
			col_row.add_child(picker)
			col_row.add_child(hex_lbl)
			container.add_child(col_row)
		TYPE_VECTOR2, TYPE_VECTOR2I:
			container.add_child(_build_vector_row(val, ["x", "y"], ptype == TYPE_VECTOR2I, on_change))
		TYPE_VECTOR3, TYPE_VECTOR3I:
			container.add_child(_build_vector_row(val, ["x", "y", "z"], ptype == TYPE_VECTOR3I, on_change))
		TYPE_VECTOR4, TYPE_VECTOR4I:
			container.add_child(_build_vector_row(val, ["x", "y", "z", "w"], ptype == TYPE_VECTOR4I, on_change))
		TYPE_OBJECT:
			var res_lbl := Label.new()
			if val is Dictionary:
				var d: Dictionary = val
				res_lbl.text = "%s (%s)" % [str(d.get("class", "Resource")), str(d.get("path", "embedded"))]
			else:
				res_lbl.text = "<empty resource>"
			res_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
			res_lbl.clip_text = true
			container.add_child(res_lbl)
		_:
			var raw_lbl := Label.new()
			raw_lbl.text = str(val)
			raw_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
			container.add_child(raw_lbl)

	return container

static func _build_range_row(lo: float, hi: float, stp: float, cur: float, is_int: bool, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var slider := StudioTheme.make_deck_slider(lo, hi, stp, cur)
	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(46, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	StudioTheme.apply_mono_font(val_lbl, 11)
	val_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	val_lbl.text = str(int(roundf(cur))) if is_int else "%.2f" % cur
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = str(int(roundf(v))) if is_int else "%.2f" % v
		on_change.call(int(roundf(v)) if is_int else v)
	)
	row.add_child(slider)
	row.add_child(val_lbl)
	return row

static func _build_spin_row(cur: float, is_int: bool, on_change: Callable) -> Control:
	var spin := SpinBox.new()
	spin.min_value = -100000.0
	spin.max_value = 100000.0
	spin.step = 1.0 if is_int else 0.05
	spin.allow_greater = true
	spin.allow_lesser = true
	spin.value = cur
	spin.focus_mode = Control.FOCUS_NONE
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(v: float) -> void:
		on_change.call(int(roundf(v)) if is_int else v)
	)
	return spin

static func _build_vector_row(raw_val: Variant, axes: Array[String], is_int: bool, on_change: Callable) -> Control:
	var row := GridContainer.new()
	row.columns = 2
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 3)
	var state := {}
	if raw_val is Dictionary:
		state = (raw_val as Dictionary).duplicate()
	var axis_colors := {
		"x": Color(0.90, 0.36, 0.36, 1.0),
		"y": Color(0.36, 0.85, 0.46, 1.0),
		"z": Color(0.36, 0.62, 0.96, 1.0),
		"w": Color(0.75, 0.45, 0.95, 1.0),
	}
	for ax: String in axes:
		if not state.has(ax):
			state[ax] = 0.0
		var lbl := Label.new()
		lbl.text = ax.to_upper()
		lbl.custom_minimum_size = Vector2(10, 0)
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", axis_colors.get(ax, StudioTheme.TEXT_MUTED))
		row.add_child(lbl)
		var sp := SpinBox.new()
		sp.min_value = -10000.0
		sp.max_value = 10000.0
		sp.step = 1.0 if is_int else 0.05
		sp.value = float(state[ax])
		sp.focus_mode = Control.FOCUS_NONE
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var axis_key := ax
		sp.value_changed.connect(func(v: float) -> void:
			state[axis_key] = int(roundf(v)) if is_int else v
			on_change.call(state.duplicate())
		)
		row.add_child(sp)
	return row
