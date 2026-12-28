class_name DraggableDeskToken
extends PanelContainer

## Reusable drag source for S3.5 physical desk tools:
##   - AP Copper Coin ("ap_coin")
##   - Wooden-Handle Disposition Stamp ("stamp")
##   - Blackmail Folder ("blackmail")

signal drag_started(kind: String)
signal drag_ended(kind: String)

var drag_kind: String = "stamp"
var drag_label: String = "印章"
var payload: Dictionary = {}
var drag_enabled: bool = true
var bg_color: Color = Color(0.55, 0.32, 0.18)
var border_color: Color = Color(0.82, 0.62, 0.34)
var text_color: Color = Color(0.98, 0.94, 0.86)

var _lbl: Label


func setup(
	p_kind: String,
	p_label: String,
	p_bg: Color,
	p_border: Color,
	p_text: Color = Color(0.98, 0.94, 0.86),
	p_payload: Dictionary = {}
) -> void:
	drag_kind = p_kind
	drag_label = p_label
	bg_color = p_bg
	border_color = p_border
	text_color = p_text
	payload = p_payload.duplicate(true)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG if drag_enabled else Control.CURSOR_FORBIDDEN
	_build()


func set_enabled(enabled: bool) -> void:
	drag_enabled = enabled
	mouse_default_cursor_shape = Control.CURSOR_DRAG if drag_enabled else Control.CURSOR_FORBIDDEN
	modulate = Color(1, 1, 1, 1) if drag_enabled else Color(0.55, 0.55, 0.55, 0.72)


func set_label_text(p_label: String) -> void:
	drag_label = p_label
	if _lbl != null:
		_lbl.text = drag_label


func _build() -> void:
	for ch in get_children():
		ch.queue_free()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	add_theme_stylebox_override("panel", sb)

	_lbl = Label.new()
	_lbl.text = drag_label
	_lbl.add_theme_font_size_override("font_size", 14)
	_lbl.add_theme_color_override("font_color", text_color)
	_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_lbl)


func _get_drag_data(_at_position: Vector2) -> Variant:
	if not drag_enabled:
		return null
	drag_started.emit(drag_kind)
	var preview := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(bg_color.r, bg_color.g, bg_color.b, 0.90)
	psb.border_color = border_color
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(6)
	psb.content_margin_left = 10
	psb.content_margin_right = 10
	psb.content_margin_top = 6
	psb.content_margin_bottom = 6
	preview.add_theme_stylebox_override("panel", psb)
	var pl := Label.new()
	pl.text = drag_label
	pl.add_theme_font_size_override("font_size", 15)
	pl.add_theme_color_override("font_color", text_color)
	preview.add_child(pl)
	set_drag_preview(preview)
	var data: Dictionary = payload.duplicate(true)
	data["kind"] = drag_kind
	return data


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		drag_ended.emit(drag_kind)
