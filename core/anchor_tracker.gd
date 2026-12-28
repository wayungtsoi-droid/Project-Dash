class_name AnchorTracker
extends RefCounted

## Tracks the 6 named anchors across 5 discrete states (no HP bars),
## up to 4 turning-point doc IDs, and multi-perspective reports[].

var _defs: Dictionary = {}
var states: Dictionary = {}


func setup(anchors_dict: Dictionary) -> void:
	_defs.clear()
	states.clear()
	var list: Array = anchors_dict.get("anchors", [])
	for item in list:
		var def: Dictionary = item as Dictionary
		var aid: String = str(def.get("anchor_id", ""))
		if aid == "":
			continue
		_defs[aid] = def.duplicate(true)
		states[aid] = {
			"anchor_id": aid,
			"state": str(def.get("initial_state", "stable")),
			"turning_points": [],
			"reports": [],
			"ending_id": "",
		}


func get_state(anchor_id: String) -> String:
	if not states.has(anchor_id):
		return ""
	return str((states[anchor_id] as Dictionary).get("state", "stable"))


func record_turning_point(
	anchor_id: String,
	new_state: String,
	doc_id: String,
	reports: Array
) -> bool:
	if not states.has(anchor_id):
		return false
	if not DashTypes.ANCHOR_STATES.has(new_state):
		return false
	var entry: Dictionary = states[anchor_id] as Dictionary
	var max_tp: int = int((_defs[anchor_id] as Dictionary).get("max_turning_points", 4))
	entry["state"] = new_state
	var tps: Array = entry["turning_points"]
	if tps.size() < max_tp and doc_id != "":
		tps.append(doc_id)
	var reps: Array = entry["reports"]
	for r in reports:
		reps.append((r as Dictionary).duplicate(true))
	return true


func get_reports(anchor_id: String) -> Array:
	if not states.has(anchor_id):
		return []
	return ((states[anchor_id] as Dictionary).get("reports", []) as Array).duplicate(true)


func get_all_states() -> Dictionary:
	return states.duplicate(true)


func to_dict() -> Dictionary:
	return {"states": states.duplicate(true)}


func from_dict(data: Dictionary) -> void:
	states = (data.get("states", {}) as Dictionary).duplicate(true)
