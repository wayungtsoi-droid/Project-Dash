class_name DashTypes
extends RefCounted

## Shared data contracts, pool keys, enums, CalendarConfig, and RunContext (M0 interfaces).
## Strictly pure integer / RefCounted — no UI references, no magic turn numbers.

const POOL_KEYS: Array[String] = ["budget", "fuel", "ammo", "pu", "tu"]
const FACTION_KEYS: Array[String] = ["okh", "luftwaffe_four_year", "armaments"]
const ANCHOR_STATES: Array[String] = ["stable", "strained", "critical", "lost", "survived"]

enum TurnPhase {
	BRIEFING = 0,
	FINANCING = 1,
	AUDIT = 2,
	SETTLEMENT = 3,
}

enum TriggerType {
	TIMED = 0,
	THRESHOLD = 1,
	DOMINO = 2,
}

enum SeverityTier {
	MICRO = 0,
	THEATER = 1,
	SYSTEMIC = 2,
}

enum FalsifyTag {
	NONE = 0,
	DARK_EDIT = 1,
	EXTREME_DISOBEY = 2,
	WAIVED_FRAUD = 3,
}


static func make_empty_flow() -> Dictionary:
	var flow: Dictionary = {}
	for k in POOL_KEYS:
		flow[k] = 0
	return flow


static func clone_flow(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in POOL_KEYS:
		out[k] = int(src.get(k, 0))
	return out


static func scale_flow_pct(base_flow: Dictionary, quota_pct: int) -> Dictionary:
	var out: Dictionary = {}
	for k in POOL_KEYS:
		var v: int = int(base_flow.get(k, 0))
		out[k] = (v * quota_pct) / 100
	return out


static func flow_book_value(flow: Dictionary) -> int:
	# Plan 5.2: 1 kt fuel = 1 kt ammo = 1 PU = 1 TU = 1 M-RM book value
	var total: int = 0
	for k in POOL_KEYS:
		total += int(flow.get(k, 0))
	return total


static func load_json_dict(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DashTypes: failed to open JSON file: %s" % path)
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("DashTypes: invalid JSON dictionary in: %s" % path)
		return {}
	return parsed as Dictionary


static func make_report(perspective: String, unlock_rule: String, text_key: String) -> Dictionary:
	return {
		"perspective": perspective,
		"unlock_rule": unlock_rule,
		"text_key": text_key,
	}


static func make_audit_entry(
	event_id: String,
	source_doc_id: String,
	issued_turn: int,
	trigger_turn: int,
	trigger_type: String,
	target_scope: String,
	decision_stamp: String,
	severity_tier: String,
	actual_flow: Dictionary,
	reported_flow: Dictionary,
	falsify_tag: String = "none",
	resolved_flag: bool = false,
	reports: Array = []
) -> Dictionary:
	return {
		"event_id": event_id,
		"source_doc_id": source_doc_id,
		"issued_turn": issued_turn,
		"trigger_turn": trigger_turn,
		"trigger_type": trigger_type,
		"target_scope": target_scope,
		"decision_stamp": decision_stamp,
		"severity_tier": severity_tier,
		"resolved_flag": resolved_flag,
		"actual_flow": clone_flow(actual_flow),
		"reported_flow": clone_flow(reported_flow),
		"falsify_tag": falsify_tag,
		"reports": reports.duplicate(true),
	}


class CalendarConfig extends RefCounted:
	var months_per_turn: int = 0
	var total_turns: int = 0
	var audit_interval_turns: int = 0
	var note_maturity_turns: int = 0
	var start_ym: String = ""
	var end_ym: String = ""
	var turns: Array[Dictionary] = []

	func load_from_dict(data: Dictionary) -> void:
		months_per_turn = int(data.get("months_per_turn", 0))
		total_turns = int(data.get("total_turns", 0))
		audit_interval_turns = int(data.get("audit_interval_turns", 0))
		note_maturity_turns = int(data.get("note_maturity_turns", 0))
		start_ym = str(data.get("start_ym", ""))
		end_ym = str(data.get("end_ym", ""))
		turns.clear()
		var raw_turns: Array = data.get("turns", [])
		for entry in raw_turns:
			turns.append((entry as Dictionary).duplicate(true))

	func get_turn(turn_index: int) -> Dictionary:
		var idx: int = turn_index - 1
		if idx < 0 or idx >= turns.size():
			return {}
		return turns[idx]

	func get_ym(turn_index: int) -> String:
		return str(get_turn(turn_index).get("ym", ""))

	func get_phase_id(turn_index: int) -> String:
		return str(get_turn(turn_index).get("phase_id", ""))

	func get_act_id(turn_index: int) -> String:
		return str(get_turn(turn_index).get("act_id", ""))

	func get_season(turn_index: int) -> String:
		return str(get_turn(turn_index).get("season", ""))

	func is_audit_turn(turn_index: int) -> bool:
		return bool(get_turn(turn_index).get("is_audit_turn", false))

	func is_despair_mode(turn_index: int) -> bool:
		return bool(get_turn(turn_index).get("despair_mode", false))

	func is_bombing_active(turn_index: int) -> bool:
		return bool(get_turn(turn_index).get("bombing_active", false))

	func get_east_tu_penalty_pct(turn_index: int) -> int:
		return int(get_turn(turn_index).get("east_tu_penalty_pct", 0))

	func get_winter_tu_penalty_pct(turn_index: int) -> int:
		return int(get_turn(turn_index).get("winter_tu_penalty_pct", 0))

	func get_winter_demand_bonus_pct(turn_index: int) -> int:
		return int(get_turn(turn_index).get("winter_demand_bonus_pct", 0))

	func is_floating_slot_open(turn_index: int) -> bool:
		return bool(get_turn(turn_index).get("floating_slot_open", false))

	func is_escape_eligible(turn_index: int) -> bool:
		return bool(get_turn(turn_index).get("escape_eligible", false))

	func get_intensity_mod(turn_index: int) -> int:
		return int(get_turn(turn_index).get("intensity_mod", 0))


class RunContext extends RefCounted:
	var schema_version: int = 1
	var profile_id: String = ""
	var master_seed: int = 0
	var modifiers: Dictionary = {}
	var calendar: CalendarConfig = null

	func load_profile(profile_dict: Dictionary, calendar_dict: Dictionary, seed_val: int) -> void:
		schema_version = int(profile_dict.get("schema_version", 1))
		profile_id = str(profile_dict.get("profile_id", "default"))
		master_seed = seed_val
		modifiers = (profile_dict.get("modifiers", {}) as Dictionary).duplicate(true)
		calendar = CalendarConfig.new()
		calendar.load_from_dict(calendar_dict)

	func get_mod_int(key: String, default_val: int = 0) -> int:
		return int(modifiers.get(key, default_val))

	func get_mod_dict(key: String) -> Dictionary:
		var v: Variant = modifiers.get(key, {})
		return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

	func get_mod_array(key: String) -> Array:
		var v: Variant = modifiers.get(key, [])
		return v as Array if typeof(v) == TYPE_ARRAY else []

	func get_inflation_ladder() -> Array:
		return modifiers.get("inflation_ladder", []) as Array

	func get_quota_tiers() -> Array:
		return modifiers.get("quota_tiers", []) as Array
