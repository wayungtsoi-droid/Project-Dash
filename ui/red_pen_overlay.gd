class_name RedPenOverlay
extends Control

## Draws crimson ink circles & connecting lines between linked InspectableField nodes.
## Wrong links fade to gray. Completely non-blocking (MOUSE_FILTER_IGNORE).

var _segments: Array[Dictionary] = []  # {a: Vector2, b: Vector2, valid: bool}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func set_segments(segments: Array[Dictionary]) -> void:
	_segments = segments
	queue_redraw()


func clear_segments() -> void:
	_segments.clear()
	queue_redraw()


func _draw() -> void:
	for seg in _segments:
		var p_a: Vector2 = seg["a"] - global_position
		var p_b: Vector2 = seg["b"] - global_position
		var is_valid: bool = bool(seg.get("valid", false))
		var ink_col: Color = Color(0.76, 0.13, 0.13, 0.88) if is_valid else Color(0.45, 0.45, 0.45, 0.55)
		var lw: float = 3.0 if is_valid else 2.0
		draw_line(p_a, p_b, ink_col, lw, true)
		draw_arc(p_a, 14.0, 0.0, TAU, 24, ink_col, lw, true)
		draw_arc(p_b, 14.0, 0.0, TAU, 24, ink_col, lw, true)
