class_name RotaryPhonePanel
extends PanelContainer

## S3.7 Rotary Telephone Interrupt Overlay.
## Shakes and rings after completing the 1st order of a turn (70% deterministic chance).
## Player gets 15 seconds to pick between 2-3 wartime dilemmas; timeout defaults to High Command priority.

signal call_resolved(option_data: Dictionary, timed_out: bool)
signal phone_rang()

var _active: bool = false
var _answered: bool = false
var _time_left: float = 15.0
var _event_data: Dictionary = {}
var _lang: String = "zh_tw"
var _ring_accum: float = 0.0
var _base_pos: Vector2 = Vector2.ZERO
var _has_base_pos: bool = false

var _hdr_lbl: Label
var _body_lbl: Label
var _timer_lbl: Label
var _timer_bar: ProgressBar
var _options_box: VBoxContainer
var _answer_btn: Button
var _dial_icon: Control


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	custom_minimum_size = Vector2(410, 220)
	position = Vector2(-430, 86)
	_build_ui()
	set_process(true)


func _build_ui() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.14, 0.12, 0.11, 0.97)
	sb.border_color = Color(0.86, 0.62, 0.22)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	vb.add_child(hdr)

	_dial_icon = Control.new()
	_dial_icon.custom_minimum_size = Vector2(42, 42)
	_dial_icon.draw.connect(_draw_rotary_phone)
	hdr.add_child(_dial_icon)

	var hvb := VBoxContainer.new()
	hvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hdr_lbl = Label.new()
	_hdr_lbl.text = "來電：軍部轉盤電話"
	_hdr_lbl.add_theme_font_size_override("font_size", 15)
	_hdr_lbl.add_theme_color_override("font_color", Color(0.96, 0.78, 0.34))
	hvb.add_child(_hdr_lbl)

	_timer_lbl = Label.new()
	_timer_lbl.text = "剩餘 15 秒（逾時默認軍令部優先）"
	_timer_lbl.add_theme_font_size_override("font_size", 11)
	_timer_lbl.add_theme_color_override("font_color", Color(0.86, 0.56, 0.38))
	hvb.add_child(_timer_lbl)
	hdr.add_child(hvb)

	_timer_bar = ProgressBar.new()
	_timer_bar.min_value = 0.0
	_timer_bar.max_value = 15.0
	_timer_bar.value = 15.0
	_timer_bar.show_percentage = false
	_timer_bar.custom_minimum_size = Vector2(0, 8)
	vb.add_child(_timer_bar)

	_body_lbl = Label.new()
	_body_lbl.text = ""
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.add_theme_font_size_override("font_size", 13)
	_body_lbl.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
	vb.add_child(_body_lbl)

	_answer_btn = Button.new()
	_answer_btn.text = "接起聽筒（限時 15 秒）"
	_answer_btn.add_theme_font_size_override("font_size", 13)
	_answer_btn.pressed.connect(_on_answer_clicked)
	vb.add_child(_answer_btn)

	_options_box = VBoxContainer.new()
	_options_box.add_theme_constant_override("separation", 6)
	_options_box.visible = false
	vb.add_child(_options_box)


func start_ring(event_data: Dictionary, lang: String) -> void:
	_event_data = event_data.duplicate(true)
	_lang = lang
	_active = true
	_answered = false
	_time_left = 15.0
	_ring_accum = 0.0
	var title_d: Dictionary = event_data.get("title", {}) as Dictionary
	var body_d: Dictionary = event_data.get("body", {}) as Dictionary
	_hdr_lbl.text = str(title_d.get(lang, title_d.get("zh_tw", "緊急來電")))
	_body_lbl.text = "（銅鈴響起——長途電話接線中…）"
	_body_lbl.set_meta("real_body", str(body_d.get(lang, body_d.get("zh_tw", ""))))
	_answer_btn.visible = true
	_options_box.visible = false
	_timer_bar.value = 15.0
	_timer_lbl.text = "剩餘 15 秒（逾時默認軍令部優先）"

	for ch in _options_box.get_children():
		ch.queue_free()
	var opts: Array = event_data.get("options", []) as Array
	for opt in opts:
		var od: Dictionary = opt as Dictionary
		var b := Button.new()
		var ld: Dictionary = od.get("label", {}) as Dictionary
		b.text = str(ld.get(lang, ld.get("zh_tw", "決定")))
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func(): _resolve_option(od, false))
		_options_box.add_child(b)

	if get_viewport() != null:
		position = Vector2(get_viewport().get_visible_rect().size.x - 432.0, 86.0)
	_base_pos = position
	_has_base_pos = true
	visible = true
	phone_rang.emit()


func _on_answer_clicked() -> void:
	if not _active or _answered:
		return
	_answered = true
	_answer_btn.visible = false
	_body_lbl.text = str(_body_lbl.get_meta("real_body", ""))
	_options_box.visible = true
	if _has_base_pos:
		position = _base_pos


func _resolve_option(opt: Dictionary, timed_out: bool) -> void:
	if not _active:
		return
	_active = false
	visible = false
	if _has_base_pos:
		position = _base_pos
	call_resolved.emit(opt.duplicate(true), timed_out)


func _process(delta: float) -> void:
	if not _active:
		return
	_time_left = maxf(0.0, _time_left - delta)
	_timer_bar.value = _time_left
	_timer_lbl.text = "剩餘 %d 秒（逾時默認軍令部優先）" % ceili(_time_left)

	if not _answered:
		_ring_accum += delta
		if _ring_accum >= 2.2:
			_ring_accum = 0.0
			phone_rang.emit()
		if _has_base_pos:
			position = _base_pos + Vector2(sin(_time_left * 55.0) * 3.5, cos(_time_left * 42.0) * 1.5)

	if _time_left <= 0.0:
		var opts: Array = _event_data.get("options", []) as Array
		var def_idx: int = clampi(int(_event_data.get("default_option", 0)), 0, maxi(0, opts.size() - 1))
		var def_opt: Dictionary = opts[def_idx] as Dictionary if not opts.is_empty() else {}
		_resolve_option(def_opt, true)


func _draw_rotary_phone() -> void:
	var c := _dial_icon
	var cx: float = c.size.x * 0.5
	# Receiver bar
	c.draw_rect(Rect2(cx - 18, 6, 36, 8), Color(0.18, 0.16, 0.15))
	c.draw_circle(Vector2(cx - 15, 11), 5.0, Color(0.12, 0.11, 0.10))
	c.draw_circle(Vector2(cx + 15, 11), 5.0, Color(0.12, 0.11, 0.10))
	# Body
	c.draw_rect(Rect2(cx - 14, 15, 28, 21), Color(0.22, 0.20, 0.18))
	# Brass rotary dial
	c.draw_circle(Vector2(cx, 26), 9.0, Color(0.84, 0.68, 0.30))
	c.draw_circle(Vector2(cx, 26), 4.0, Color(0.22, 0.20, 0.18))
	for i in range(6):
		var a: float = float(i) * TAU / 6.0
		c.draw_circle(Vector2(cx + cos(a) * 6.5, 26 + sin(a) * 6.5), 1.4, Color(0.16, 0.14, 0.12))


func force_dismiss() -> void:
	_active = false
	visible = false
