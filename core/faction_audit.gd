class_name FactionAuditSystem
extends RefCounted

## Manages the 3 factions (OKH, Luftwaffe/Four-Year Plan, Armaments) and the Audit Office referee.
## Implements S2 rules: #1 secret file dark-edit totals, #6 despair mode OKH Q60=0 & truncation,
## #7 warning states (30-40), #8 non-stacking retaliation (15-29), #9 fraud delivery rules,
## #13 commendation cap 3 / max 2 per audit / cancel retaliation.

var _ctx: DashTypes.RunContext
var _rules: Dictionary = {}
var trust: Dictionary = {}
var purge_streak: Dictionary = {}
var blackmail_tokens: Dictionary = {}  # faction_id -> int, total capped by modifiers.blackmail_cap
var commendation_tokens: int = 0
var note_ban_turns_remaining: int = 0
var under_investigation: bool = false
var last_deviation_pct: int = 0
var last_audit_grade: String = "none"

# S2 Rule #1: cumulative secret file totals across the whole campaign
var secret_file_dark_edit_total: int = 0
var secret_file_extreme_disobey_total: int = 0

# S2 Rule #7 & #8: per-faction active warning/retaliation flags
var active_warnings: Dictionary = {"okh": false, "luftwaffe_four_year": false, "armaments": false}
var okh_retaliation_active: bool = false

# Rolling window accumulators (cleared at each audit interval)
var _window_missed_fraud_val: int = 0
var _window_waived_uninspected_val: int = 0
var _window_allocated_val: int = 0
var _window_dark_edit_count: int = 0
var _window_extreme_disobey_count: int = 0
var _window_extra_deviation_pct: int = 0


func setup(ctx: DashTypes.RunContext, faction_rules_dict: Dictionary) -> void:
	_ctx = ctx
	_rules = (faction_rules_dict.get("factions", {}) as Dictionary).duplicate(true)
	trust.clear()
	purge_streak.clear()
	blackmail_tokens.clear()
	var trust_init: int = _ctx.get_mod_int("trust_init", 55)
	for fid in DashTypes.FACTION_KEYS:
		trust[fid] = trust_init
		purge_streak[fid] = 0
		blackmail_tokens[fid] = 0
	commendation_tokens = 0
	note_ban_turns_remaining = 0
	under_investigation = false
	last_deviation_pct = 0
	last_audit_grade = "none"
	secret_file_dark_edit_total = 0
	secret_file_extreme_disobey_total = 0
	active_warnings = {"okh": false, "luftwaffe_four_year": false, "armaments": false}
	okh_retaliation_active = false
	_reset_audit_window()


func _reset_audit_window() -> void:
	_window_missed_fraud_val = 0
	_window_waived_uninspected_val = 0
	_window_allocated_val = 0
	_window_dark_edit_count = 0
	_window_extreme_disobey_count = 0
	_window_extra_deviation_pct = 0


func get_trust(faction_id: String) -> int:
	return int(trust.get(faction_id, 0))


func get_total_blackmail() -> int:
	var total: int = 0
	for fid in DashTypes.FACTION_KEYS:
		total += int(blackmail_tokens.get(fid, 0))
	return total


func add_blackmail(faction_id: String) -> bool:
	var cap: int = _ctx.get_mod_int("blackmail_cap", 3)
	if get_total_blackmail() >= cap:
		return false
	if not blackmail_tokens.has(faction_id):
		return false
	blackmail_tokens[faction_id] = int(blackmail_tokens[faction_id]) + 1
	return true


func spend_blackmail(faction_id: String) -> bool:
	if int(blackmail_tokens.get(faction_id, 0)) <= 0:
		return false
	blackmail_tokens[faction_id] = int(blackmail_tokens[faction_id]) - 1
	var cost: int = _ctx.get_mod_int("blackmail_trust_cost", 8)
	apply_trust_delta(faction_id, -cost, false)
	return true


func add_commendation() -> bool:
	var cap: int = _ctx.get_mod_int("commendation_cap", 3)
	if commendation_tokens >= cap:
		return false
	commendation_tokens += 1
	return true


func spend_commendation_for_retaliation() -> bool:
	if commendation_tokens <= 0:
		return false
	commendation_tokens -= 1
	return true


func can_use_umbrella(faction_id: String) -> bool:
	var threshold: int = _ctx.get_mod_int("umbrella_trust_threshold", 75)
	return get_trust(faction_id) >= threshold


func use_umbrella(faction_id: String) -> bool:
	if not can_use_umbrella(faction_id):
		return false
	var cost: int = _ctx.get_mod_int("umbrella_trust_cost", 20)
	apply_trust_delta(faction_id, -cost, false)
	under_investigation = false
	return true


func use_scapegoat() -> int:
	var red: int = _ctx.get_mod_int("scapegoat_dev_reduction", 10)
	_window_extra_deviation_pct -= red
	return red


func apply_trust_delta(faction_id: String, raw_delta: int, despair_mode: bool) -> int:
	if not trust.has(faction_id):
		return 0
	var delta: int = raw_delta
	if despair_mode and delta < 0:
		var div: int = _ctx.get_mod_int("despair_trust_penalty_divisor", 2)
		if div > 1:
			# Rule #6: GDScript integer division truncates toward zero (-5 / 2 == -2)
			delta = delta / div
	var t_min: int = _ctx.get_mod_int("trust_min", 0)
	var t_max: int = _ctx.get_mod_int("trust_max", 100)
	var updated: int = clampi(int(trust[faction_id]) + delta, t_min, t_max)
	trust[faction_id] = updated
	return updated


func get_fraud_delivery_rule(flaw_type: String) -> Dictionary:
	var rules_map: Dictionary = _ctx.get_mod_dict("fraud_delivery_rules")
	if rules_map.has(flaw_type):
		return rules_map[flaw_type] as Dictionary
	return {"effective_delivery_pct": 100, "deviation_pct": 0}


func record_audit_entry_for_deviation(
	audit_entry: Dictionary,
	is_missed_fraud: bool,
	flaw_type: String = "none"
) -> void:
	# Always reads reported_flow (dual-layer M0 interface #2)
	var reported: Dictionary = audit_entry.get("reported_flow", {})
	var book_val: int = DashTypes.flow_book_value(reported)
	_window_allocated_val += book_val
	var tag: String = str(audit_entry.get("falsify_tag", "none"))
	if tag == "dark_edit":
		_window_dark_edit_count += 1
		secret_file_dark_edit_total += 1
	elif tag == "extreme_disobey":
		_window_extreme_disobey_count += 1
		secret_file_extreme_disobey_total += 1
	elif tag == "waived_fraud":
		_window_waived_uninspected_val += book_val
	if is_missed_fraud:
		var f_rule: Dictionary = get_fraud_delivery_rule(flaw_type)
		var dev_share_pct: int = int(f_rule.get("deviation_pct", 100))
		_window_missed_fraud_val += (book_val * dev_share_pct) / 100


func add_extra_deviation_pct(pct: int) -> void:
	_window_extra_deviation_pct += pct


func get_warning_flags() -> Dictionary:
	return active_warnings.duplicate(true)


func settle_turn_factions(
	okh_frontline_records: Array,
	action_events: Array,
	despair_mode: bool,
	cancel_retaliation_with_commendation: bool = false
) -> Dictionary:
	var deltas: Dictionary = {}
	for fid in DashTypes.FACTION_KEYS:
		deltas[fid] = 0

	# OKH: weighted average quota by book-value equivalent (Plan 5.1)
	var okh_rule: Dictionary = _rules.get("okh", {})
	var okh_quota_deltas: Dictionary = okh_rule.get("quota_deltas", {})
	var weight_sum: int = 0
	var weighted_delta_sum: int = 0
	for rec in okh_frontline_records:
		var r: Dictionary = rec as Dictionary
		var w: int = int(r.get("book_value", 0))
		if w <= 0:
			continue
		var q_int: int = int(r.get("quota_pct", 0))
		var q_key: String = str(q_int)
		var q_delta: int = int(okh_quota_deltas.get(q_key, 0))
		# Rule #6: Despair mode overrides OKH 60% delta to okh_despair_q60_delta (default 0)
		if despair_mode and q_int == 60:
			q_delta = _ctx.get_mod_int("okh_despair_q60_delta", 0)
		weight_sum += w
		weighted_delta_sum += w * q_delta
	if weight_sum > 0:
		var okh_turn_delta: int = weighted_delta_sum / weight_sum
		deltas["okh"] = int(deltas["okh"]) + okh_turn_delta

	# Action-based factions & immediate event penalties (supports raw_delta for warning penalties)
	for ev in action_events:
		var e: Dictionary = ev as Dictionary
		var fid: String = str(e.get("faction_id", ""))
		if not _rules.has(fid):
			continue
		if e.has("raw_delta"):
			deltas[fid] = int(deltas[fid]) + int(e.get("raw_delta", 0))
			continue
		var action_key: String = str(e.get("action_key", ""))
		var f_rule: Dictionary = _rules[fid] as Dictionary
		var a_map: Dictionary = f_rule.get("action_deltas", {})
		var d: int = int(a_map.get(action_key, 0))
		deltas[fid] = int(deltas[fid]) + d

	var retaliation_cuts: Array[Dictionary] = []
	var purge_triggered: String = ""
	var new_warnings: Dictionary = {"okh": false, "luftwaffe_four_year": false, "armaments": false}
	okh_retaliation_active = false

	for fid in DashTypes.FACTION_KEYS:
		var d_val: int = int(deltas[fid])
		if d_val != 0:
			apply_trust_delta(fid, d_val, despair_mode)
		var f_rule: Dictionary = _rules.get(fid, {})
		var cur_trust: int = int(trust[fid])
		var warn_min: int = int(f_rule.get("warn_min", 30))
		var warn_max: int = int(f_rule.get("warn_max", 40))
		var purge_below: int = int(f_rule.get("purge_below", 15))
		var purge_turns: int = int(f_rule.get("purge_consecutive_turns", 2))
		var ret_min: int = int(f_rule.get("retaliate_min", 15))
		var ret_max: int = int(f_rule.get("retaliate_max", 29))

		if cur_trust >= warn_min and cur_trust <= warn_max:
			new_warnings[fid] = true

		if cur_trust < purge_below:
			purge_streak[fid] = int(purge_streak[fid]) + 1
			if int(purge_streak[fid]) >= purge_turns and purge_triggered == "":
				purge_triggered = fid
		else:
			purge_streak[fid] = 0

		if cur_trust >= ret_min and cur_trust <= ret_max:
			if cancel_retaliation_with_commendation and spend_commendation_for_retaliation():
				pass
			else:
				var r_pool: String = str(f_rule.get("retaliation_pool", "intel"))
				var r_cut: int = int(f_rule.get("retaliation_cut_pct", 0))
				if r_pool == "intel":
					okh_retaliation_active = true
				elif r_cut > 0:
					retaliation_cuts.append({"faction_id": fid, "pool": r_pool, "cut_pct": r_cut})

	active_warnings = new_warnings

	if note_ban_turns_remaining > 0:
		note_ban_turns_remaining -= 1

	return {
		"deltas": deltas,
		"trust": trust.duplicate(true),
		"warnings": active_warnings.duplicate(true),
		"okh_retaliation_active": okh_retaliation_active,
		"retaliation_cuts": retaliation_cuts,
		"purge_faction": purge_triggered,
	}


func preview_deviation_pct() -> int:
	var numerator: int = _window_missed_fraud_val + _window_waived_uninspected_val
	var base_pct: int = 0
	if _window_allocated_val > 0:
		base_pct = (numerator * 100) / _window_allocated_val
	var dark_pct: int = _ctx.get_mod_int("dark_edit_pct", 7)
	var extreme_pct: int = _ctx.get_mod_int("extreme_disobey_pct", 15)
	var total: int = base_pct + (_window_dark_edit_count * dark_pct) + (_window_extreme_disobey_count * extreme_pct) + _window_extra_deviation_pct
	if total < 0:
		return 0
	return total


func run_periodic_audit(rollover_count: int, commendations_to_spend: int = 0) -> Dictionary:
	if rollover_count > 0:
		var roll_dev: int = _ctx.get_mod_int("note_rollover_dev_pct", 5)
		_window_extra_deviation_pct += rollover_count * roll_dev

	var raw_dev_pct: int = preview_deviation_pct()

	# Rule #13: Spend up to commendation_max_per_audit (2) commendations (<=6% reduction)
	var max_use: int = _ctx.get_mod_int("commendation_max_per_audit", 2)
	var comm_red_each: int = _ctx.get_mod_int("commendation_dev_reduction", 3)
	var used_comm: int = mini(mini(commendations_to_spend, max_use), commendation_tokens)
	commendation_tokens -= used_comm
	var dev_pct: int = maxi(0, raw_dev_pct - used_comm * comm_red_each)

	last_deviation_pct = dev_pct

	var pass_max: int = _ctx.get_mod_int("audit_pass_max_pct", 5)
	var rep_max: int = _ctx.get_mod_int("audit_reprimand_max_pct", 12)
	var inv_max: int = _ctx.get_mod_int("audit_investigation_max_pct", 20)
	var ban_turns: int = _ctx.get_mod_int("audit_ban_notes_turns", 3)

	var grade: String = "pass"
	var arrest: bool = false

	if dev_pct <= pass_max:
		grade = "pass"
		add_commendation()
		under_investigation = false
	elif dev_pct <= rep_max:
		grade = "reprimand"
		under_investigation = false
	elif dev_pct <= inv_max:
		if under_investigation:
			grade = "arrest"
			arrest = true
		else:
			grade = "investigation"
			under_investigation = true
			note_ban_turns_remaining = ban_turns
	else:
		grade = "arrest"
		arrest = true

	last_audit_grade = grade
	_reset_audit_window()

	return {
		"raw_deviation_pct": raw_dev_pct,
		"deviation_pct": dev_pct,
		"commendations_used": used_comm,
		"grade": grade,
		"arrest": arrest,
		"commendation_tokens": commendation_tokens,
		"note_ban_turns_remaining": note_ban_turns_remaining,
	}


func get_trust_snapshot() -> Dictionary:
	return trust.duplicate(true)


func to_dict() -> Dictionary:
	return {
		"trust": trust.duplicate(true),
		"purge_streak": purge_streak.duplicate(true),
		"blackmail_tokens": blackmail_tokens.duplicate(true),
		"commendation_tokens": commendation_tokens,
		"note_ban_turns_remaining": note_ban_turns_remaining,
		"under_investigation": under_investigation,
		"last_deviation_pct": last_deviation_pct,
		"last_audit_grade": last_audit_grade,
		"secret_file_dark_edit_total": secret_file_dark_edit_total,
		"secret_file_extreme_disobey_total": secret_file_extreme_disobey_total,
		"active_warnings": active_warnings.duplicate(true),
		"okh_retaliation_active": okh_retaliation_active,
		"window_missed_fraud_val": _window_missed_fraud_val,
		"window_waived_uninspected_val": _window_waived_uninspected_val,
		"window_allocated_val": _window_allocated_val,
		"window_dark_edit_count": _window_dark_edit_count,
		"window_extreme_disobey_count": _window_extreme_disobey_count,
		"window_extra_deviation_pct": _window_extra_deviation_pct,
	}


func from_dict(data: Dictionary) -> void:
	trust = (data.get("trust", {}) as Dictionary).duplicate(true)
	purge_streak = (data.get("purge_streak", {}) as Dictionary).duplicate(true)
	blackmail_tokens = (data.get("blackmail_tokens", {}) as Dictionary).duplicate(true)
	commendation_tokens = int(data.get("commendation_tokens", 0))
	note_ban_turns_remaining = int(data.get("note_ban_turns_remaining", 0))
	under_investigation = bool(data.get("under_investigation", false))
	last_deviation_pct = int(data.get("last_deviation_pct", 0))
	last_audit_grade = str(data.get("last_audit_grade", "none"))
	secret_file_dark_edit_total = int(data.get("secret_file_dark_edit_total", 0))
	secret_file_extreme_disobey_total = int(data.get("secret_file_extreme_disobey_total", 0))
	active_warnings = (data.get("active_warnings", {"okh": false, "luftwaffe_four_year": false, "armaments": false}) as Dictionary).duplicate(true)
	okh_retaliation_active = bool(data.get("okh_retaliation_active", false))
	_window_missed_fraud_val = int(data.get("window_missed_fraud_val", 0))
	_window_waived_uninspected_val = int(data.get("window_waived_uninspected_val", 0))
	_window_allocated_val = int(data.get("window_allocated_val", 0))
	_window_dark_edit_count = int(data.get("window_dark_edit_count", 0))
	_window_extreme_disobey_count = int(data.get("window_extreme_disobey_count", 0))
	_window_extra_deviation_pct = int(data.get("window_extra_deviation_pct", 0))
