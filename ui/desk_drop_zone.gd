class_name DeskDropZone
extends PanelContainer

## Generic drop target for S3.5 physical desk interactions:
##   - Dossier accepts "ap_coin" (deep-audit fallback)
##   - Signature box accepts "stamp" (disposition stamp & archive)
##   - Audit / Faction panel accepts "blackmail" (blackmail offset token)

signal token_dropped(data: Dictionary)

var accepted_kinds: Array[String] = []
var zone_enabled: bool = true


func setup(p_accepted: Array[String]) -> void:
	accepted_kinds = p_accepted.duplicate()
	mouse_filter = Control.MOUSE_FILTER_PASS


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not zone_enabled:
		return false
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = data as Dictionary
	var kind: String = str(d.get("kind", ""))
	return accepted_kinds.has(kind)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if typeof(data) == TYPE_DICTIONARY:
		token_dropped.emit((data as Dictionary).duplicate(true))
