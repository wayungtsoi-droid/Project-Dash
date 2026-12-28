class_name DeskFxOverlay
extends Control

## Non-blocking visual juice layer for S3.7 tactile feedback:
##   - Hand-drawn crimson circle animation around caught discrepancies
##   - Floating accusation tag (e.g. [單價灌水 +100%])
##   - Left-to-right red pen strike-through + handwritten replacement number
##   - Color-coded stamp imprint + ink splatter burst (±3° random tilt)

var _circles: Array[Dictionary] = []     # {center: Vector2, rx: float, ry: float, progress: float, life: float, max_life: float}
var _tags: Array[Dictionary] = []        # {pos: Vector2, text: String, color: Color, life: float, max_life: float}
var _strikes: Array[Dictionary] = []     # {a: Vector2, b: Vector2, replacement: String, progress: float, life: float, max_life: float}
var _splatters: Array[Dictionary] = []   # {pos: Vector2, vel: Vector2, r: float, color: Color, life: float, max_life: float}
var _imprints: Array[Dictionary] = []    # {pos: Vector2, text: String, color: Color, rot: float, scale: float, life: float, max_life: float}
var _flash_alpha: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(true)


func clear_all() -> void:
	_circles.clear()
	_tags.clear()
	_strikes.clear()
	_splatters.clear()
	_imprints.clear()
	_flash_alpha = 0.0
	queue_redraw()


func spawn_discrepancy_fx(global_pos: Vector2, tag_text: String, strike_size: Vector2 = Vector2(120, 26), replacement_text: String = "") -> void:
	var local_p: Vector2 = global_pos - global_position
	_circles.append({
		"center": local_p,
		"rx": maxf(46.0, strike_size.x * 0.56),
		"ry": maxf(20.0, strike_size.y * 0.65),
		"progress": 0.0,
		"life": 0.0,
		"max_life": 3.4,
	})
	_tags.append({
		"pos": local_p + Vector2(-42.0, -34.0),
		"text": "[%s]" % tag_text,
		"color": Color(0.76, 0.12, 0.10),
		"life": 0.0,
		"max_life": 3.6,
	})
	if replacement_text != "":
		var half_w: float = maxf(34.0, strike_size.x * 0.36)
		_strikes.append({
			"a": local_p + Vector2(-half_w, 4.0),
			"b": local_p + Vector2(half_w, -2.0),
			"replacement": replacement_text,
			"progress": 0.0,
			"life": 0.0,
			"max_life": 3.4,
		})
	_flash_alpha = 0.16
	queue_redraw()


func spawn_stamp_fx(global_pos: Vector2, label_text: String, stamp_color: Color, tilt_deg: float) -> void:
	var local_p: Vector2 = global_pos - global_position
	_imprints.append({
		"pos": local_p,
		"text": label_text,
		"color": stamp_color,
		"rot": deg_to_rad(clampf(tilt_deg, -3.5, 3.5)),
		"scale": 1.32,
		"life": 0.0,
		"max_life": 1.45,
	})
	for _i in range(18):
		var ang: float = _rng.randf_range(0.0, TAU)
		var spd: float = _rng.randf_range(45.0, 185.0)
		_splatters.append({
			"pos": local_p + Vector2(_rng.randf_range(-16, 16), _rng.randf_range(-10, 10)),
			"vel": Vector2(cos(ang), sin(ang)) * spd,
			"r": _rng.randf_range(2.2, 5.4),
			"color": stamp_color,
			"life": 0.0,
			"max_life": _rng.randf_range(0.32, 0.58),
		})
	queue_redraw()


func _process(delta: float) -> void:
	var dirty: bool = false
	if _flash_alpha > 0.0:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 1.4)
		dirty = true

	var i: int = _circles.size() - 1
	while i >= 0:
		var c: Dictionary = _circles[i]
		c["life"] = float(c["life"]) + delta
		c["progress"] = minf(1.0, float(c["progress"]) + delta * 3.8)
		if float(c["life"]) >= float(c["max_life"]):
			_circles.remove_at(i)
		dirty = true
		i -= 1

	i = _tags.size() - 1
	while i >= 0:
		var t: Dictionary = _tags[i]
		t["life"] = float(t["life"]) + delta
		var p: Vector2 = t["pos"] as Vector2
		if float(t["life"]) < 0.35:
			t["pos"] = p + Vector2(0.0, -34.0 * delta)
		if float(t["life"]) >= float(t["max_life"]):
			_tags.remove_at(i)
		dirty = true
		i -= 1

	i = _strikes.size() - 1
	while i >= 0:
		var st: Dictionary = _strikes[i]
		st["life"] = float(st["life"]) + delta
		st["progress"] = minf(1.0, float(st["progress"]) + delta * 3.0)
		if float(st["life"]) >= float(st["max_life"]):
			_strikes.remove_at(i)
		dirty = true
		i -= 1

	i = _splatters.size() - 1
	while i >= 0:
		var sp: Dictionary = _splatters[i]
		sp["life"] = float(sp["life"]) + delta
		sp["pos"] = (sp["pos"] as Vector2) + (sp["vel"] as Vector2) * delta
		sp["vel"] = (sp["vel"] as Vector2) * maxf(0.0, 1.0 - delta * 5.0)
		if float(sp["life"]) >= float(sp["max_life"]):
			_splatters.remove_at(i)
		dirty = true
		i -= 1

	i = _imprints.size() - 1
	while i >= 0:
		var im: Dictionary = _imprints[i]
		im["life"] = float(im["life"]) + delta
		im["scale"] = lerpf(float(im["scale"]), 1.0, minf(1.0, delta * 18.0))
		if float(im["life"]) >= float(im["max_life"]):
			_imprints.remove_at(i)
		dirty = true
		i -= 1

	if dirty:
		queue_redraw()


func _draw() -> void:
	if _flash_alpha > 0.005:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.95, 0.25, 0.18, _flash_alpha))

	var font: Font = ThemeDB.fallback_font

	# Hand-drawn crimson circles
	for c in _circles:
		var alpha: float = clampf((float(c["max_life"]) - float(c["life"])) / 0.65, 0.0, 1.0)
		var prog: float = float(c["progress"])
		var center: Vector2 = c["center"] as Vector2
		var rx: float = float(c["rx"])
		var ry: float = float(c["ry"])
		var steps: int = 28
		var drawn: int = maxi(2, int(steps * prog))
		var pts := PackedVector2Array()
		for s in range(drawn + 1):
			var ang: float = (float(s) / float(steps)) * TAU * 1.06 - 0.35
			var wobble: float = 1.0 + 0.06 * sin(ang * 3.7)
			pts.append(center + Vector2(cos(ang) * rx * wobble, sin(ang) * ry * wobble))
		draw_polyline(pts, Color(0.82, 0.10, 0.10, 0.92 * alpha), 3.4, true)

	# Red pen left-to-right strike-through + handwritten replacement number
	for st in _strikes:
		var alpha: float = clampf((float(st["max_life"]) - float(st["life"])) / 0.65, 0.0, 1.0)
		var a: Vector2 = st["a"] as Vector2
		var b: Vector2 = st["b"] as Vector2
		var cur_b: Vector2 = a.lerp(b, float(st["progress"]))
		draw_line(a, cur_b, Color(0.82, 0.08, 0.08, 0.95 * alpha), 3.5, true)
		if float(st["progress"]) > 0.65 and font != null:
			var rep_txt: String = str(st["replacement"])
			var rep_pos: Vector2 = b + Vector2(8.0, 6.0)
			draw_rect(Rect2(rep_pos + Vector2(-4, -15), Vector2(maxf(44.0, rep_txt.length() * 11.0), 21.0)), Color(1.0, 0.96, 0.88, 0.92 * alpha))
			draw_string(font, rep_pos, rep_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.76, 0.08, 0.08, alpha))

	# Floating accusation tags
	if font != null:
		for t in _tags:
			var alpha: float = clampf((float(t["max_life"]) - float(t["life"])) / 0.65, 0.0, 1.0)
			var pos: Vector2 = t["pos"] as Vector2
			var txt: String = str(t["text"])
			var box_w: float = maxf(116.0, float(txt.length()) * 13.5 + 16.0)
			var rect := Rect2(pos + Vector2(-6.0, -19.0), Vector2(box_w, 26.0))
			draw_rect(rect, Color(0.99, 0.94, 0.86, 0.96 * alpha))
			draw_rect(rect, Color(0.78, 0.12, 0.10, alpha), false, 2.0)
			draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.76, 0.10, 0.08, alpha))

	# Ink splatter burst
	for sp in _splatters:
		var alpha: float = clampf(1.0 - float(sp["life"]) / float(sp["max_life"]), 0.0, 1.0)
		var col: Color = sp["color"] as Color
		col.a = alpha * 0.85
		draw_circle(sp["pos"] as Vector2, float(sp["r"]) * (0.6 + 0.4 * alpha), col)

	# Stamp imprint marks
	if font != null:
		for im in _imprints:
			var alpha: float = clampf((float(im["max_life"]) - float(im["life"])) / 0.45, 0.0, 1.0)
			var col: Color = im["color"] as Color
			col.a = alpha * 0.92
			draw_set_transform(im["pos"] as Vector2, float(im["rot"]), Vector2(float(im["scale"]), float(im["scale"])))
			var r := Rect2(Vector2(-78, -24), Vector2(156, 48))
			draw_rect(r, Color(col.r, col.g, col.b, alpha * 0.14))
			draw_rect(r, col, false, 4.0)
			draw_rect(r.grow(-5.0), col, false, 1.5)
			draw_string(font, Vector2(-68, 7), str(im["text"]), HORIZONTAL_ALIGNMENT_CENTER, 136, 20, col)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
