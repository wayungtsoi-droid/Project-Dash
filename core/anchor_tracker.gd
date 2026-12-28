class_name AnchorTracker
extends RefCounted

## Tracks the 6 named anchors across 5 discrete states (no HP bars in UI),
## hidden stress_score, escape_flag, up to 4 turning-point doc IDs, and reports[].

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
			"stress_score": 0,
			"locked_lost": false,
			"escape_flag": false,
			"turning_points": [],
			"reports": [],
			"ending_id": "",
		}


func get_state(anchor_id: String) -> String:
	if not states.has(anchor_id):
		return ""
	return str((states[anchor_id] as Dictionary).get("state", "stable"))


func get_stress_score(anchor_id: String) -> int:
	if not states.has(anchor_id):
		return 0
	return int((states[anchor_id] as Dictionary).get("stress_score", 0))


func apply_order_outcome(
	anchor_id: String,
	quota_pct: int,
	doc_id: String,
	cross_divert: bool,
	is_rescue: bool,
	escape_eligible: bool,
	is_dark_edit: bool,
	ctx: DashTypes.RunContext,
	reports: Array
) -> String:
	if not states.has(anchor_id):
		return ""
	var entry: Dictionary = states[anchor_id] as Dictionary
	if bool(entry.get("locked_lost", false)):
		return "lost"

	var delta: int = 0
	if cross_divert or quota_pct <= 30:
		delta = ctx.get_mod_int("anchor_stress_low_quota_delta", 2)
	elif quota_pct <= 60:
		delta = ctx.get_mod_int("anchor_stress_mid_quota_delta", 1)
	elif quota_pct >= 100 or is_rescue:
		delta = ctx.get_mod_int("anchor_stress_full_quota_delta", -1)

	var new_score: int = maxi(0, int(entry.get("stress_score", 0)) + delta)
	entry["stress_score"] = new_score

	var strained_min: int = ctx.get_mod_int("anchor_strained_min", 2)
	var critical_min: int = ctx.get_mod_int("anchor_critical_min", 4)
	var lost_min: int = ctx.get_mod_int("anchor_lost_min", 6)

	var old_state: String = str(entry.get("state", "stable"))
	var new_state: String = "stable"
	if new_score >= lost_min:
		new_state = "lost"
		entry["locked_lost"] = true
	elif new_score >= critical_min:
		new_state = "critical"
	elif new_score >= strained_min:
		new_state = "strained"

	if escape_eligible and is_dark_edit and not bool(entry.get("locked_lost", false)):
		entry["escape_flag"] = true
		new_state = "survived"

	if new_state != old_state:
		record_turning_point(anchor_id, new_state, doc_id, reports)
	else:
		entry["state"] = new_state
	return new_state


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
	if new_state == "lost":
		entry["locked_lost"] = true
	var tps: Array = entry["turning_points"]
	if tps.size() < max_tp and doc_id != "":
		tps.append(doc_id)
	var reps: Array = entry["reports"]
	for r in reports:
		reps.append((r as Dictionary).duplicate(true))
	return true


func finalize_endings() -> Dictionary:
	var summary: Dictionary = {"stable": 0, "strained": 0, "critical": 0, "lost": 0, "survived": 0}
	for aid in states.keys():
		var e: Dictionary = states[aid] as Dictionary
		var st: String = str(e.get("state", "stable"))
		if bool(e.get("escape_flag", false)) and not bool(e.get("locked_lost", false)):
			st = "survived"
			e["state"] = "survived"
		e["ending_id"] = "%s_%s" % [aid, st]
		summary[st] = int(summary.get(st, 0)) + 1
	return summary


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
