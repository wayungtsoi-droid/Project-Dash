class_name BribeMatPanel
extends PanelContainer

## S3.7 Physical Bribery Parcel Mat (delivered by courier or mail parcel with note).
## Player drags the bribe object into:
##   - 私人抽屜 (accept: relief + exposure risk)
##   - 舉報盒 (report: clean record + resentment)
## Includes a 0.8s muted beat pause when resolved.

signal bribe_resolved(action: String, item_data: Dictionary)

const DraggableTokenScript := preload("res://ui/stamp_tool.gd")
const DropZoneScript := preload("res://ui/desk_drop_zone.gd")

var _item_data: Dictionary = {}
var _lang: String = "zh_tw"
var _title_lbl: Label
var _note_lbl: Label
var _token_slot: HBoxContainer
var _drawer_zone: DeskDropZone
var _report_zone: DeskDropZone
var _resolved: bool = false


func _ready() -> void:
	visible = false
	_build_ui()


func _build_ui() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.24, 0.19, 0.14)
	sb.border_color = Color(0.78, 0.56, 0.24)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	add_child(hb)

	# Left: parcel delivery caption + handwritten note + draggable bribe item
	var left_vb := VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.add_theme_constant_override("separation", 2)
	hb.add_child(left_vb)

	_title_lbl = Label.new()
	_title_lbl.text = "包裹寄達 · 附信（傳令兵轉交）"
	_title_lbl.add_theme_font_size_override("font_size", 11)
	_title_lbl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.42))
	left_vb.add_child(_title_lbl)

	_note_lbl = Label.new()
	_note_lbl.text = ""
	_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note_lbl.add_theme_font_size_override("font_size", 12)
	_note_lbl.add_theme_color_override("font_color", Color(0.94, 0.90, 0.82))
	left_vb.add_child(_note_lbl)

	_token_slot = HBoxContainer.new()
	_token_slot.add_theme_constant_override("separation", 8)
	left_vb.add_child(_token_slot)

	# Right: Private Drawer & Report Box drop zones
	_drawer_zone = DropZoneScript.new()
	_drawer_zone.setup(["bribe"])
	_drawer_zone.custom_minimum_size = Vector2(180, 56)
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.32, 0.22, 0.14)
	dsb.border_color = Color(0.86, 0.62, 0.24)
	dsb.set_border_width_all(2)
	dsb.set_corner_radius_all(4)
	dsb.content_margin_left = 8
	dsb.content_margin_right = 8
	dsb.content_margin_top = 6
	dsb.content_margin_bottom = 6
	_drawer_zone.add_theme_stylebox_override("panel", dsb)
	_drawer_zone.token_dropped.connect(func(_d: Dictionary): _handle_choice("accept"))
	var dvb := VBoxContainer.new()
	dvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dl1 := Label.new()
	dl1.text = "私人抽屜（拖入收下）"
	dl1.add_theme_font_size_override("font_size", 12)
	dl1.add_theme_color_override("font_color", Color(0.98, 0.84, 0.50))
	dl1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dl2 := Label.new()
	dl2.text = "家計緩解 · 暴露風險"
	dl2.add_theme_font_size_override("font_size", 10)
	dl2.add_theme_color_override("font_color", Color(0.82, 0.74, 0.62))
	dl2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dvb.add_child(dl1)
	dvb.add_child(dl2)
	_drawer_zone.add_child(dvb)
	hb.add_child(_drawer_zone)

	_report_zone = DropZoneScript.new()
	_report_zone.setup(["bribe"])
	_report_zone.custom_minimum_size = Vector2(180, 56)
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(0.16, 0.24, 0.20)
	rsb.border_color = Color(0.42, 0.74, 0.52)
	rsb.set_border_width_all(2)
	rsb.set_corner_radius_all(4)
	rsb.content_margin_left = 8
	rsb.content_margin_right = 8
	rsb.content_margin_top = 6
	rsb.content_margin_bottom = 6
	_report_zone.add_theme_stylebox_override("panel", rsb)
	_report_zone.token_dropped.connect(func(_d: Dictionary): _handle_choice("report"))
	var rvb := VBoxContainer.new()
	rvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rl1 := Label.new()
	rl1.text = "舉報盒（拖入封存）"
	rl1.add_theme_font_size_override("font_size", 12)
	rl1.add_theme_color_override("font_color", Color(0.72, 0.96, 0.78))
	rl1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rl2 := Label.new()
	rl2.text = "清廉加分 · 對方結仇"
	rl2.add_theme_font_size_override("font_size", 10)
	rl2.add_theme_color_override("font_color", Color(0.68, 0.78, 0.70))
	rl2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rvb.add_child(rl1)
	rvb.add_child(rl2)
	_report_zone.add_child(rvb)
	hb.add_child(_report_zone)


func present_bribe(item_data: Dictionary, lang: String) -> void:
	_item_data = item_data.duplicate(true)
	_lang = lang
	_resolved = false
	var label_dict: Dictionary = item_data.get("label", {}) as Dictionary
	var flavor_dict: Dictionary = item_data.get("flavor", {}) as Dictionary
	var item_label: String = str(label_dict.get(lang, label_dict.get("zh_tw", "神秘包裹")))
	var flavor: String = str(flavor_dict.get(lang, flavor_dict.get("zh_tw", "")))
	_note_lbl.text = "%s — %s" % [item_label, flavor]

	for ch in _token_slot.get_children():
		ch.queue_free()

	var col_arr: Array = item_data.get("color", [0.40, 0.28, 0.16]) as Array
	var acc_arr: Array = item_data.get("accent", [0.88, 0.72, 0.34]) as Array
	var token := DraggableTokenScript.new()
	token.setup(
		"bribe",
		"[拖曳] %s" % item_label,
		Color(float(col_arr[0]), float(col_arr[1]), float(col_arr[2])),
		Color(float(acc_arr[0]), float(acc_arr[1]), float(acc_arr[2])),
		Color(0.98, 0.95, 0.88),
		{"bribe_id": str(item_data.get("id", ""))}
	)
	_token_slot.add_child(token)

	# Quick fallback click buttons for accessibility / automated testing
	var acc_b := Button.new()
	acc_b.text = "收進抽屜"
	acc_b.add_theme_font_size_override("font_size", 11)
	acc_b.pressed.connect(func(): _handle_choice("accept"))
	_token_slot.add_child(acc_b)

	var rep_b := Button.new()
	rep_b.text = "投舉報盒"
	rep_b.add_theme_font_size_override("font_size", 11)
	rep_b.pressed.connect(func(): _handle_choice("report"))
	_token_slot.add_child(rep_b)

	visible = true


func _handle_choice(action: String) -> void:
	if _resolved:
		return
	_resolved = true
	visible = false
	bribe_resolved.emit(action, _item_data.duplicate(true))


func dismiss() -> void:
	_resolved = true
	visible = false
