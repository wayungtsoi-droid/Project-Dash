class_name ApplicantLetterCard
extends PanelContainer

## S3.7 Revised Document-Based Applicant Presence (NO face-to-face window!).
## Applicants are on the front line; their personality arrives via:
##   - Clipped monochrome ID photo thumbnail + paperclip attached to the dossier
##   - Handwritten field note with ink/coffee/mud stain marks, unit seal & signature
##   - Urgent telegram / frontline long-distance call / wax-sealed dispatch on discrepancy or pressure
##   - Callback / follow-up letter reaction after stamping (1.2s hold)

signal line_ticked(pitch_mult: float)
signal pressure_slammed()

var _presenter_id: String = "quartermaster"
var _archetype: Dictionary = {}
var _expression: String = "neutral"  # neutral | nervous | pleading | angry | smug | crushed
var _stage_label: String = "前線親筆附信"
var _sender_label: String = "基層軍需官"
var _unit_stamp_text: String = "野戰補給處"
var _full_line: String = ""
var _shown_chars: int = 0
var _type_timer: float = 0.0
var _shake_time: float = 0.0
var _shake_amp: float = 0.0
var _is_wax_seal: bool = false
var _is_urgent_wire: bool = false

var _photo_canvas: Control
var _channel_lbl: Label
var _sender_lbl: Label
var _note_lbl: Label
var _seal_badge: PanelContainer
var _seal_lbl: Label
var _stain_overlay: Control
var _base_pos_x: float = 0.0
var _has_base_pos: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(0, 108)
	_build_ui()
	set_process(true)


func _build_ui() -> void:
	_apply_card_style()
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	add_child(hb)

	# Clipped monochrome ID photo thumbnail (paperclipped onto the dossier corner)
	_photo_canvas = Control.new()
	_photo_canvas.custom_minimum_size = Vector2(76, 86)
	_photo_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_photo_canvas.draw.connect(_draw_id_photo)
	hb.add_child(_photo_canvas)

	# Handwritten note / urgent wire body
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 3)
	hb.add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 8)
	vb.add_child(top_hb)

	_channel_lbl = Label.new()
	_channel_lbl.text = _stage_label
	_channel_lbl.add_theme_font_size_override("font_size", 11)
	_channel_lbl.add_theme_color_override("font_color", Color(0.56, 0.16, 0.14))
	top_hb.add_child(_channel_lbl)

	_sender_lbl = Label.new()
	_sender_lbl.text = _sender_label
	_sender_lbl.add_theme_font_size_override("font_size", 12)
	_sender_lbl.add_theme_color_override("font_color", Color(0.24, 0.19, 0.14))
	top_hb.add_child(_sender_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(sp)

	_seal_badge = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.68, 0.16, 0.14, 0.16)
	sb.border_color = Color(0.68, 0.16, 0.14, 0.78)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	_seal_badge.add_theme_stylebox_override("panel", sb)
	_seal_lbl = Label.new()
	_seal_lbl.text = _unit_stamp_text
	_seal_lbl.add_theme_font_size_override("font_size", 10)
	_seal_lbl.add_theme_color_override("font_color", Color(0.66, 0.14, 0.12))
	_seal_badge.add_child(_seal_lbl)
	top_hb.add_child(_seal_badge)

	_note_lbl = Label.new()
	_note_lbl.text = ""
	_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_note_lbl.add_theme_font_size_override("font_size", 14)
	_note_lbl.add_theme_color_override("font_color", Color(0.14, 0.11, 0.08))
	vb.add_child(_note_lbl)

	_stain_overlay = Control.new()
	_stain_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stain_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stain_overlay.draw.connect(_draw_stains)
	add_child(_stain_overlay)


func _apply_card_style() -> void:
	var sb := StyleBoxFlat.new()
	if _is_wax_seal:
		sb.bg_color = Color(0.95, 0.90, 0.80)
		sb.border_color = Color(0.66, 0.12, 0.12)
		sb.set_border_width_all(2)
	elif _is_urgent_wire:
		sb.bg_color = Color(0.97, 0.93, 0.78)
		sb.border_color = Color(0.76, 0.42, 0.14)
		sb.set_border_width_all(2)
	else:
		sb.bg_color = Color(0.95, 0.92, 0.84)
		sb.border_color = Color(0.58, 0.50, 0.36)
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	add_theme_stylebox_override("panel", sb)


func show_dispatch(
	presenter_id: String,
	archetype: Dictionary,
	sender_label: String,
	line_text: String,
	expression: String,
	stage_kind: String,
	unit_stamp: String = ""
) -> void:
	var prev_expr: String = _expression
	_presenter_id = presenter_id
	_archetype = archetype
	_sender_label = sender_label
	_expression = expression
	_is_wax_seal = (stage_kind == "pressure" and presenter_id == "faction_liaison")
	_is_urgent_wire = (stage_kind == "caught" or stage_kind == "pressure")

	match stage_kind:
		"enter":
			_stage_label = "前線親筆附信 · 夾附卷宗"
		"caught":
			_stage_label = "加急電報 · 前線長途來電"
		"pressure":
			_stage_label = "上級電話 · 火漆密令" if _is_wax_seal else "傳令兵加急件 · 施壓電報"
		"clean":
			_stage_label = "後勤查驗附註 · 簽章確認"
		"resolved":
			_stage_label = "前線回電 · 後續來信"
		_:
			_stage_label = "卷宗附信"

	if unit_stamp != "":
		_unit_stamp_text = unit_stamp
	else:
		match presenter_id:
			"quartermaster": _unit_stamp_text = "野戰補給印"
			"wounded_rep": _unit_stamp_text = "野戰醫院章"
			"factory_mgr": _unit_stamp_text = "兵工廠財務章"
			"faction_liaison": _unit_stamp_text = "火漆密令印"
			_: _unit_stamp_text = "部隊印章"

	_full_line = "「%s」" % line_text
	_shown_chars = 0
	_type_timer = 0.0
	if _channel_lbl != null:
		_channel_lbl.text = _stage_label
		_channel_lbl.add_theme_color_override("font_color", Color(0.72, 0.14, 0.12) if (_is_urgent_wire or _is_wax_seal) else Color(0.46, 0.34, 0.20))
	if _sender_lbl != null:
		_sender_lbl.text = "— %s" % _sender_label
	if _seal_lbl != null:
		_seal_lbl.text = _unit_stamp_text
	if _note_lbl != null:
		_note_lbl.text = ""

	_apply_card_style()
	if _photo_canvas != null:
		_photo_canvas.queue_redraw()
	if _stain_overlay != null:
		_stain_overlay.queue_redraw()

	if prev_expr != expression:
		_shake_time = 0.24
		_shake_amp = 4.0
	if stage_kind == "pressure":
		_shake_time = 0.32
		_shake_amp = 5.0
		pressure_slammed.emit()


func reveal_immediately() -> void:
	_shown_chars = _full_line.length()
	if _note_lbl != null:
		_note_lbl.text = _full_line


func _process(delta: float) -> void:
	# Typewriter reveal of handwritten note / wire text
	if _note_lbl != null and _shown_chars < _full_line.length():
		_type_timer += delta
		if _type_timer >= 0.022:
			_type_timer = 0.0
			_shown_chars += 1
			_note_lbl.text = _full_line.substr(0, _shown_chars)
			if _shown_chars % 2 == 0:
				var pitch: float = float(_archetype.get("pitch", 1.0))
				line_ticked.emit(pitch)

	# 4px shake on expression change or pressure dispatch
	if _shake_time > 0.0:
		if not _has_base_pos:
			_base_pos_x = position.x
			_has_base_pos = true
		_shake_time = maxf(0.0, _shake_time - delta)
		var ox: float = sin(_shake_time * 68.0) * _shake_amp * (_shake_time / 0.28)
		position.x = _base_pos_x + ox
		if _shake_time <= 0.0:
			position.x = _base_pos_x
			_has_base_pos = false


func _draw_stains() -> void:
	# Subtle coffee/ink/mud stain blotches for authentic wartime field notes
	var c := _stain_overlay
	c.draw_circle(Vector2(c.size.x - 42.0, c.size.y - 18.0), 15.0, Color(0.46, 0.32, 0.16, 0.09))
	c.draw_circle(Vector2(c.size.x - 28.0, c.size.y - 12.0), 8.0, Color(0.42, 0.26, 0.12, 0.07))
	if _is_wax_seal:
		# Drawn red wax seal blob at right edge
		var wp := Vector2(c.size.x - 24.0, 26.0)
		c.draw_circle(wp, 12.0, Color(0.68, 0.12, 0.10, 0.88))
		c.draw_circle(wp, 8.5, Color(0.82, 0.20, 0.16, 0.80))
		c.draw_arc(wp, 6.0, 0.0, TAU, 16, Color(0.48, 0.08, 0.06, 0.90), 1.4, true)
	elif _is_urgent_wire:
		# Telegraph ink smudge near top-right corner
		c.draw_circle(Vector2(c.size.x - 56.0, 14.0), 6.0, Color(0.22, 0.18, 0.16, 0.10))


func _draw_id_photo() -> void:
	var c := _photo_canvas
	var w: float = c.size.x
	var h: float = c.size.y
	# Slightly tilted monochrome paper photo frame
	var bg := Rect2(4, 6, w - 8, h - 10)
	c.draw_rect(bg, Color(0.88, 0.85, 0.78))
	c.draw_rect(bg, Color(0.36, 0.32, 0.26), false, 1.5)
	var inner := Rect2(8, 10, w - 16, h - 22)
	c.draw_rect(inner, Color(0.30, 0.29, 0.27))

	var uniform_arr: Array = _archetype.get("uniform_color", [0.30, 0.34, 0.28]) as Array
	var accent_arr: Array = _archetype.get("accent_color", [0.74, 0.66, 0.42]) as Array
	var uni_col := Color(float(uniform_arr[0]), float(uniform_arr[1]), float(uniform_arr[2])).lerp(Color(0.55, 0.53, 0.48), 0.38)
	var acc_col := Color(float(accent_arr[0]), float(accent_arr[1]), float(accent_arr[2])).lerp(Color(0.76, 0.74, 0.68), 0.25)
	var skin_col := Color(0.78, 0.74, 0.68)  # Monochrome sepia portrait tone

	var cx: float = w * 0.5
	# Shoulders & uniform collar
	c.draw_rect(Rect2(cx - 21, 48, 42, 24), uni_col)
	c.draw_line(Vector2(cx - 10, 48), Vector2(cx, 58), acc_col, 2.0, true)
	c.draw_line(Vector2(cx + 10, 48), Vector2(cx, 58), acc_col, 2.0, true)

	# Head silhouette
	c.draw_circle(Vector2(cx, 33), 13.0, skin_col)

	# Archetype headgear / insignia
	match _presenter_id:
		"quartermaster":
			c.draw_rect(Rect2(cx - 14, 17, 28, 7), uni_col.darkened(0.25))
			c.draw_line(Vector2(cx - 15, 24), Vector2(cx + 15, 24), Color(0.18, 0.16, 0.14), 2.0, true)
		"wounded_rep":
			# Head bandage strip
			c.draw_rect(Rect2(cx - 13, 21, 26, 5), Color(0.92, 0.90, 0.86))
		"factory_mgr":
			# Wire-frame glasses
			c.draw_arc(Vector2(cx - 5, 32), 4.0, 0.0, TAU, 12, Color(0.20, 0.18, 0.16), 1.2, true)
			c.draw_arc(Vector2(cx + 5, 32), 4.0, 0.0, TAU, 12, Color(0.20, 0.18, 0.16), 1.2, true)
			c.draw_line(Vector2(cx - 1, 32), Vector2(cx + 1, 32), Color(0.20, 0.18, 0.16), 1.2, true)
		"faction_liaison":
			# Tall peaked officer cap
			c.draw_rect(Rect2(cx - 15, 14, 30, 8), Color(0.18, 0.17, 0.18))
			c.draw_line(Vector2(cx - 16, 22), Vector2(cx + 16, 22), acc_col, 2.0, true)

	# Eyebrow / eye / mouth expression geometry
	var ink := Color(0.16, 0.14, 0.12)
	c.draw_circle(Vector2(cx - 4.5, 32), 1.5, ink)
	c.draw_circle(Vector2(cx + 4.5, 32), 1.5, ink)
	match _expression:
		"nervous":
			c.draw_line(Vector2(cx - 8, 28), Vector2(cx - 2, 26.5), ink, 1.4, true)
			c.draw_line(Vector2(cx + 2, 26.5), Vector2(cx + 8, 28), ink, 1.4, true)
			c.draw_line(Vector2(cx - 5, 40), Vector2(cx + 5, 39), ink, 1.4, true)
			# Sweat drop
			c.draw_circle(Vector2(cx + 12, 29), 2.4, Color(0.68, 0.80, 0.90))
		"pleading":
			c.draw_line(Vector2(cx - 8, 28.5), Vector2(cx - 2, 26), ink, 1.4, true)
			c.draw_line(Vector2(cx + 2, 26), Vector2(cx + 8, 28.5), ink, 1.4, true)
			c.draw_arc(Vector2(cx, 43), 5.0, PI + 0.3, TAU - 0.3, 10, ink, 1.4, true)
		"angry":
			c.draw_line(Vector2(cx - 8, 26), Vector2(cx - 2, 29), ink, 1.6, true)
			c.draw_line(Vector2(cx + 2, 29), Vector2(cx + 8, 26), ink, 1.6, true)
			c.draw_line(Vector2(cx - 5, 40.5), Vector2(cx + 5, 40.5), ink, 1.8, true)
		"smug":
			c.draw_line(Vector2(cx - 8, 28), Vector2(cx - 2, 28), ink, 1.4, true)
			c.draw_line(Vector2(cx + 2, 27), Vector2(cx + 8, 26.5), ink, 1.4, true)
			c.draw_line(Vector2(cx - 4, 40), Vector2(cx + 5, 38.5), ink, 1.4, true)
		"crushed":
			c.draw_line(Vector2(cx - 8, 29), Vector2(cx - 2, 27), ink, 1.4, true)
			c.draw_line(Vector2(cx + 2, 27), Vector2(cx + 8, 29), ink, 1.4, true)
			c.draw_arc(Vector2(cx, 43), 4.5, PI + 0.4, TAU - 0.4, 10, ink, 1.4, true)
		_:
			c.draw_line(Vector2(cx - 8, 28), Vector2(cx - 2, 28), ink, 1.3, true)
			c.draw_line(Vector2(cx + 2, 28), Vector2(cx + 8, 28), ink, 1.3, true)
			c.draw_line(Vector2(cx - 4, 39.5), Vector2(cx + 4, 39.5), ink, 1.3, true)

	# Metallic paperclip holding the ID photo to the dossier
	c.draw_line(Vector2(14, 2), Vector2(14, 20), Color(0.76, 0.78, 0.80), 2.0, true)
	c.draw_arc(Vector2(17.5, 20), 3.5, 0.0, PI, 8, Color(0.76, 0.78, 0.80), 2.0, true)
	c.draw_line(Vector2(21, 20), Vector2(21, 6), Color(0.76, 0.78, 0.80), 2.0, true)
