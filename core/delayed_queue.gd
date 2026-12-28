class_name DelayedConsequenceQueue
extends RefCounted

## Three-trigger delayed consequence queue (timed T+1/T+2, threshold, domino)
## with three severity tiers (micro / theater / systemic) and multi-perspective reports[].

var pending_events: Array[Dictionary] = []
var resolved_events: Array[Dictionary] = []
var theater_below_streak: Dictionary = {}
var _next_seq: int = 1


func reset() -> void:
	pending_events.clear()
	resolved_events.clear()
	theater_below_streak.clear()
	_next_seq = 1


func enqueue_timed(
	source_doc_id: String,
	issued_turn: int,
	delay_turns: int,
	target_scope: String,
	severity_tier: String,
	reports: Array
) -> Dictionary:
	var event_id: String = "EVT-%04d" % _next_seq
	_next_seq += 1
	var evt: Dictionary = {
		"event_id": event_id,
		"source_doc_id": source_doc_id,
		"issued_turn": issued_turn,
		"trigger_turn": issued_turn + delay_turns,
		"trigger_type": "timed",
		"target_scope": target_scope,
		"severity_tier": severity_tier,
		"resolved_flag": false,
		"reports": reports.duplicate(true),
	}
	pending_events.append(evt)
	return evt


func record_theater_check(
	theater_id: String,
	is_below_threshold: bool,
	source_doc_id: String,
	issued_turn: int,
	reports: Array
) -> Dictionary:
	var prev: int = int(theater_below_streak.get(theater_id, 0))
	var streak: int = prev + 1 if is_below_threshold else 0
	theater_below_streak[theater_id] = streak
	if streak >= 2:
		theater_below_streak[theater_id] = 0
		var event_id: String = "EVT-%04d" % _next_seq
		_next_seq += 1
		var evt: Dictionary = {
			"event_id": event_id,
			"source_doc_id": source_doc_id,
			"issued_turn": issued_turn,
			"trigger_turn": issued_turn + 1,
			"trigger_type": "threshold",
			"target_scope": theater_id,
			"severity_tier": "theater",
			"resolved_flag": false,
			"reports": reports.duplicate(true),
		}
		pending_events.append(evt)
		return evt
	return {}


func enqueue_domino(
	source_doc_id: String,
	issued_turn: int,
	target_scope: String,
	reports: Array
) -> Dictionary:
	var event_id: String = "EVT-%04d" % _next_seq
	_next_seq += 1
	var evt: Dictionary = {
		"event_id": event_id,
		"source_doc_id": source_doc_id,
		"issued_turn": issued_turn,
		"trigger_turn": issued_turn + 1,
		"trigger_type": "domino",
		"target_scope": target_scope,
		"severity_tier": "systemic",
		"resolved_flag": false,
		"reports": reports.duplicate(true),
	}
	pending_events.append(evt)
	return evt


func pop_due_events(current_turn: int) -> Array[Dictionary]:
	var due: Array[Dictionary] = []
	var keep: Array[Dictionary] = []
	for evt in pending_events:
		if int(evt.get("trigger_turn", 0)) <= current_turn:
			var resolved: Dictionary = evt.duplicate(true)
			resolved["resolved_flag"] = true
			resolved_events.append(resolved)
			due.append(resolved)
		else:
			keep.append(evt)
	pending_events = keep
	return due


func to_dict() -> Dictionary:
	return {
		"pending_events": pending_events.duplicate(true),
		"resolved_events": resolved_events.duplicate(true),
		"theater_below_streak": theater_below_streak.duplicate(true),
		"next_seq": _next_seq,
	}


func from_dict(data: Dictionary) -> void:
	pending_events.clear()
	for e in data.get("pending_events", []):
		pending_events.append((e as Dictionary).duplicate(true))
	resolved_events.clear()
	for e in data.get("resolved_events", []):
		resolved_events.append((e as Dictionary).duplicate(true))
	theater_below_streak = (data.get("theater_below_streak", {}) as Dictionary).duplicate(true)
	_next_seq = int(data.get("next_seq", 1))
