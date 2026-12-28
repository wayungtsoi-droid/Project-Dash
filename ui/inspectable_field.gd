class_name InspectableField
extends PanelContainer

## Clickable inspectable field node for S3.5 Papers, Please desk.
## Used on main dossier (8 fields), attachments, evidence drawer entries, and logistics map nodes.

signal field_clicked(field_id: String, node_ref: InspectableField)

var field_id: String = ""
var label_text: String = ""
var value_text: String = ""
var highlight_state: String = "normal"  # normal | selected | ok | wrong | coin | guide
var red_pen_active: bool = false
var _pulse_active: bool = false
var _pulse_phase: float = 0.0

var _title_lbl: Label
var _val_lbl: Label
var _paper_mode: bool = true


func setup(p_field_id: String, p_label: String, p_value: String, paper_mode: bool = true) -> void:
	field_id = p_field_id
	label_text = p_label
	value_text = p_value
	_paper_mode = paper_mode
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(0, 42)
	set_process(false)
	_build_content()
	_apply_style()


func _process(delta: float) -> void:
	if not _pulse_active:
		return
	_pulse_phase += delta * 4.5
	var t: float = 0.5 + 0.5 * sin(_pulse_phase)
	self_modulate = Color(1.0, 0.90 + 0.10 * t, 0.72 + 0.28 * t, 1.0)


func set_pulse_active(active: bool) -> void:
	_pulse_active = active
	set_process(active)
	if not active:
		self_modulate = Color.WHITE
	_apply_style()


func _build_content() -> void:
	for ch in get_children():
		ch.queue_free()
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)

	var lbl_col: Color = Color(0.36, 0.31, 0.23) if _paper_mode else Color(0.68, 0.72, 0.76)
	var val_col: Color = Color(0.11, 0.10, 0.09) if _paper_mode else Color(0.93, 0.93, 0.90)

	_title_lbl = Label.new()
	_title_lbl.text = label_text
	_title_lbl.add_theme_font_size_override("font_size", 11)
	_title_lbl.add_theme_color_override("font_color", lbl_col)
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_title_lbl)

	_val_lbl = Label.new()
	_val_lbl.text = value_text
	_val_lbl.add_theme_font_size_override("font_size", 14)
	_val_lbl.add_theme_color_override("font_color", val_col)
	_val_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_val_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_val_lbl)


func set_value_text(p_value: String) -> void:
	value_text = p_value
	if _val_lbl != null:
		_val_lbl.text = value_text


func set_highlight_state(state: String) -> void:
	highlight_state = state
	_apply_style()


func set_red_pen_active(active: bool) -> void:
	red_pen_active = active
	_apply_style()


func get_global_center() -> Vector2:
	return global_position + size * 0.5


func _apply_style() -> void:
	var sb := StyleBoxFlat.new()
	var base_bg: Color = Color(0.96, 0.93, 0.87) if _paper_mode else Color(0.20, 0.22, 0.25)
	var base_border: Color = Color(0.72, 0.67, 0.56) if _paper_mode else Color(0.34, 0.37, 0.42)
	var bw: int = 1
	match highlight_state:
		"selected":
			sb.bg_color = Color(0.99, 0.88, 0.84) if _paper_mode else Color(0.38, 0.20, 0.20)
			sb.border_color = Color(0.82, 0.14, 0.14)
			bw = 3
		"guide":
			sb.bg_color = Color(1.0, 0.93, 0.72) if _paper_mode else Color(0.38, 0.30, 0.14)
			sb.border_color = Color(0.88, 0.48, 0.08)
			bw = 3
		"ok", "coin":
			sb.bg_color = Color(0.99, 0.90, 0.89) if _paper_mode else Color(0.34, 0.18, 0.18)
			sb.border_color = Color(0.74, 0.12, 0.12)
			bw = 2
		"wrong":
			sb.bg_color = Color(0.86, 0.85, 0.83) if _paper_mode else Color(0.22, 0.22, 0.22)
			sb.border_color = Color(0.48, 0.48, 0.48)
			bw = 2
		_:
			sb.bg_color = base_bg
			sb.border_color = Color(0.78, 0.35, 0.28) if red_pen_active else base_border
			bw = 1
	if _pulse_active and highlight_state == "normal":
		sb.bg_color = Color(1.0, 0.93, 0.72) if _paper_mode else Color(0.38, 0.30, 0.14)
		sb.border_color = Color(0.88, 0.48, 0.08)
		bw = 3
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	add_theme_stylebox_override("panel", sb)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			field_clicked.emit(field_id, self)
			accept_event()
