class_name TurnEngine
extends RefCounted

## CalendarConfig-driven turn engine implementing the 4-phase loop:
## 1. Briefing (pop delayed consequences), 2. Financing (inflows, bombing, war notes),
## 3. Audit & Stamping (2 AP, discrete quota tiers), 4. Settlement (defense threshold, factions, audit, flush).
## Zero hardcoded turn magic numbers, zero UI references, strictly integer accounting.

var ctx: DashTypes.RunContext
var rng: DeterministicRng
var ledger: LedgerSystem
var doc_gen: DocGenerator
var factions: FactionAuditSystem
var delayed_queue: DelayedConsequenceQueue
var anchors: AnchorTracker

var current_turn: int = 0
var current_phase: int = DashTypes.TurnPhase.BRIEFING
var ap_remaining: int = 0
var current_docs: Array[Dictionary] = []
var audit_log: Array[Dictionary] = []
var campaign_finished: bool = false
var ending_reason: String = ""
var _next_audit_event_seq: int = 1

# S2 tracking state
var bombing_turn_counter: int = 0
var last_bombing_event: Dictionary = {}
var last_defense_threshold_pct: int = 50
var last_defense_collapse_pct: int = 25
var last_defense_intel_band: String = "mid"
var prev_defense_gap: bool = false
var frontline_miss_count: int = 0
var last_frontline_delivery_pct: int = 100
var total_conservation_errors: int = 0
var negative_pool_events: int = 0
var max_trust_before_t12: int = 0


func setup(
	run_ctx: DashTypes.RunContext,
	resource_curves_dict: Dictionary,
	faction_rules_dict: Dictionary,
	anchors_dict: Dictionary,
	handwritten_dict: Dictionary,
	templates_dict: Dictionary
) -> void:
	ctx = run_ctx
	rng = DeterministicRng.new(ctx.master_seed)
	ledger = LedgerSystem.new()
	ledger.setup(ctx, resource_curves_dict)
	doc_gen = DocGenerator.new()
	doc_gen.setup(ctx, rng, handwritten_dict, templates_dict)
	factions = FactionAuditSystem.new()
	factions.setup(ctx, faction_rules_dict)
	delayed_queue = DelayedConsequenceQueue.new()
	delayed_queue.reset()
	anchors = AnchorTracker.new()
	anchors.setup(anchors_dict)

	current_turn = 1
	current_phase = DashTypes.TurnPhase.BRIEFING
	ap_remaining = ctx.get_mod_int("base_ap", 2)
	current_docs.clear()
	audit_log.clear()
	campaign_finished = false
	ending_reason = ""
	_next_audit_event_seq = 1

	bombing_turn_counter = 0
	last_bombing_event = {}
	last_defense_threshold_pct = ctx.get_mod_int("defense_threshold_base", 50)
	last_defense_collapse_pct = maxi(15, last_defense_threshold_pct - ctx.get_mod_int("defense_collapse_gap", 25))
	last_defense_intel_band = "mid"
	prev_defense_gap = false
	frontline_miss_count = 0
	last_frontline_delivery_pct = 100
	total_conservation_errors = 0
	negative_pool_events = 0
	max_trust_before_t12 = 0


func _roll_bombing_if_active() -> Dictionary:
	if not ctx.calendar.is_bombing_active(current_turn):
		return {}
	var interval: int = ctx.get_mod_int("bombing_interval_turns", 2)
	var should_hit: bool = (bombing_turn_counter % maxi(1, interval)) == 0
	bombing_turn_counter += 1
	if not should_hit:
		return {}
	var target_pool: String = "pu" if rng.pick_index("bombing", 2) == 0 else "tu"
	var steps: Array = ctx.get_mod_array("bombing_step_values")
	if steps.is_empty():
		steps = [10, 15, 20, 25]
	var pct: int = int(steps[rng.pick_index("bombing", steps.size())])
	ledger.apply_bombing_reduction(target_pool, pct)
	return {"pool": target_pool, "pct": pct, "total_cut_pct": int(ledger.bombing_cuts_pct.get(target_pool, 0))}


func _compute_defense_threshold() -> Dictionary:
	var base: int = ctx.get_mod_int("defense_threshold_base", 50)
	var min_t: int = ctx.get_mod_int("defense_threshold_min", 30)
	var max_t: int = ctx.get_mod_int("defense_threshold_max", 85)
	var season_bonus: int = ctx.get_mod_int("defense_threshold_season_bonus", 10) if ctx.calendar.get_winter_demand_bonus_pct(current_turn) > 0 or ctx.calendar.get_east_tu_penalty_pct(current_turn) > 0 else 0
	var prev_gap_bonus: int = ctx.get_mod_int("defense_threshold_prev_gap_bonus", 10) if prev_defense_gap else 0
	var intensity_mod: int = ctx.calendar.get_intensity_mod(current_turn)
	var rng_min: int = ctx.get_mod_int("defense_threshold_rng_min", -5)
	var rng_max: int = ctx.get_mod_int("defense_threshold_rng_max", 5)
	var noise: int = rng.next_range("threshold", rng_min, rng_max)

	var thr: int = clampi(base + intensity_mod + season_bonus + prev_gap_bonus + noise, min_t, max_t)
	var gap: int = ctx.get_mod_int("defense_collapse_gap", 25)
	var floor_val: int = ctx.get_mod_int("defense_collapse_floor", 15)
	var collapse: int = maxi(floor_val, thr - gap)

	var band: String = "mid"
	if factions.okh_retaliation_active:
		# Rule #8: OKH retaliation widens recommendation range to 30-100%
		band = "degraded_30_100"
	elif thr <= ctx.get_mod_int("defense_intel_low_max", 45):
		band = "low"
	elif thr > ctx.get_mod_int("defense_intel_mid_max", 70):
		band = "high"

	last_defense_threshold_pct = thr
	last_defense_collapse_pct = collapse
	last_defense_intel_band = band
	return {"threshold_pct": thr, "collapse_pct": collapse, "intel_band": band}


func begin_turn() -> Dictionary:
	if campaign_finished:
		return {"finished": true, "ending_reason": ending_reason}
	ap_remaining = ctx.get_mod_int("base_ap", 2)
	current_phase = DashTypes.TurnPhase.BRIEFING
	var due_events: Array[Dictionary] = delayed_queue.pop_due_events(current_turn)

	current_phase = DashTypes.TurnPhase.FINANCING
	last_bombing_event = _roll_bombing_if_active()
	var fin_summary: Dictionary = ledger.begin_turn(current_turn)
	if bool(fin_summary.get("supplier_refusal", false)):
		factions.add_extra_deviation_pct(ctx.get_mod_int("note_refusal_dev_pct", 4))

	var defense_info: Dictionary = _compute_defense_threshold()

	current_phase = DashTypes.TurnPhase.AUDIT
	var infl_pct: int = int(fin_summary.get("inflation_pct", 0))
	current_docs = doc_gen.generate_turn_docs(
		current_turn,
		infl_pct,
		bool(fin_summary.get("supplier_refusal", false)),
		factions.get_warning_flags(),
		factions.okh_retaliation_active
	)

	return {
		"turn": current_turn,
		"ym": ctx.calendar.get_ym(current_turn),
		"phase_id": ctx.calendar.get_phase_id(current_turn),
		"season": ctx.calendar.get_season(current_turn),
		"due_events": due_events,
		"bombing_event": last_bombing_event,
		"defense_info": defense_info,
		"financing": fin_summary,
		"docs": current_docs,
		"ap_remaining": ap_remaining,
	}


func inspect_doc(doc_index: int) -> Dictionary:
	if ap_remaining <= 0:
		return {"ok": false, "reason": "no_ap"}
	if doc_index < 0 or doc_index >= current_docs.size():
		return {"ok": false, "reason": "invalid_doc"}
	var doc: Dictionary = current_docs[doc_index]
	if bool(doc.get("inspected", false)):
		return {"ok": false, "reason": "already_inspected"}
	ap_remaining -= 1
	doc["inspected"] = true
	return {
		"ok": true,
		"doc_id": str(doc.get("doc_id", "")),
		"flaw_type": str(doc.get("flaw_type", "none")),
		"ap_remaining": ap_remaining,
	}


func stamp_and_settle_turn(decisions: Array, audit_commendations_to_spend: int = 0) -> Dictionary:
	current_phase = DashTypes.TurnPhase.SETTLEMENT
	var despair_mode: bool = ctx.calendar.is_despair_mode(current_turn)
	var escape_eligible: bool = ctx.calendar.is_escape_eligible(current_turn)
	var active_warnings: Dictionary = factions.get_warning_flags()
	var okh_records: Array[Dictionary] = []
	var action_events: Array[Dictionary] = []

	var frontline_req_total: int = 0
	var frontline_eff_total: int = 0
	var armaments_warning_satisfied: bool = false
	var cancel_ret_comm: bool = false

	for i in range(current_docs.size()):
		var doc: Dictionary = current_docs[i]
		var dec: Dictionary = decisions[i] if i < decisions.size() else {"quota_pct": 60, "falsify_tag": "none"}
		var requested_quota: int = int(dec.get("quota_pct", 60))
		var falsify_tag: String = str(dec.get("falsify_tag", "none"))
		var force_downgrade: bool = bool(dec.get("force_downgrade", false))
		var cross_divert: bool = bool(dec.get("cross_divert", false))
		var is_rescue: bool = bool(dec.get("is_rescue", false))
		if bool(dec.get("cancel_retaliation", false)):
			cancel_ret_comm = true
		if bool(doc.get("is_extreme_order", false)) and falsify_tag == "dark_edit":
			falsify_tag = "extreme_disobey"

		var is_event_only: bool = bool(doc.get("is_event_only", false))
		var is_cash_only: bool = bool(doc.get("cash_only", false))
		var actual_flow: Dictionary = DashTypes.make_empty_flow()
		var applied_quota: int = requested_quota
		var doc_req_base: Dictionary = DashTypes.clone_flow(doc.get("request", {}))
		var out_cfg: Dictionary = doc.get("outcome", {}) as Dictionary
		if force_downgrade and out_cfg.has("downgrade_pu"):
			doc_req_base["pu"] = int(out_cfg["downgrade_pu"])

		if not is_event_only:
			# Downgrade quota tier if insufficient pool balance (or regular cash for cash_only)
			var base_req: Dictionary = DashTypes.clone_flow(doc_req_base)
			base_req["budget"] = ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
			var tiers: Array = ctx.get_quota_tiers()
			applied_quota = 0
			for tier_val in tiers:
				var q: int = int(tier_val)
				if q > requested_quota:
					continue
				var candidate: Dictionary = DashTypes.scale_flow_pct(base_req, q)
				if ledger.can_afford(candidate, is_cash_only):
					applied_quota = q
					actual_flow = candidate
					break
			if not ledger.try_deduct(actual_flow, is_cash_only):
				actual_flow = DashTypes.make_empty_flow()
				applied_quota = 0
			if ledger.last_conservation_error != 0:
				total_conservation_errors += 1

		# Check non-negative invariant
		for pk in DashTypes.POOL_KEYS:
			if ledger.get_balance(pk) < 0:
				negative_pool_events += 1

		# Dual-layer transaction (M0 interface #2): default reported_flow == actual_flow
		var reported_flow: Dictionary = DashTypes.clone_flow(actual_flow)
		var flaw_type: String = str(doc.get("flaw_type", "none"))
		var is_fraud: bool = flaw_type != "none"
		var is_inspected: bool = bool(doc.get("inspected", false))
		var is_missed_fraud: bool = is_fraud and (not is_inspected) and applied_quota > 0
		var eff_delivery_pct: int = 100
		if is_missed_fraud:
			var f_rule: Dictionary = factions.get_fraud_delivery_rule(flaw_type)
			eff_delivery_pct = int(f_rule.get("effective_delivery_pct", 100))
			if flaw_type == "overdesign":
				action_events.append({"faction_id": "armaments", "action_key": "approve_overdesign"})

		var event_id: String = "AUD-%05d" % _next_audit_event_seq
		_next_audit_event_seq += 1

		var doc_reports: Array = doc.get("reports", []) as Array
		var reports: Array = []
		if not doc_reports.is_empty():
			reports = doc_reports.duplicate(true)
		else:
			reports = [DashTypes.make_report("bureaucracy", "always", str(doc.get("text_key", "")))]
		var entry: Dictionary = DashTypes.make_audit_entry(
			event_id,
			str(doc.get("doc_id", "")),
			current_turn,
			current_turn + 1,
			"timed",
			str(doc.get("anchor_id", "none")),
			"Q%d" % applied_quota,
			"micro",
			actual_flow,
			reported_flow,
			falsify_tag,
			false,
			reports
		)
		audit_log.append(entry)
		factions.record_audit_entry_for_deviation(entry, is_missed_fraud, flaw_type)

		var doc_type: String = str(doc.get("doc_type", ""))
		if doc_type == "frontline_supply":
			var req_bv: int = DashTypes.flow_book_value(doc_req_base)
			okh_records.append({
				"book_value": req_bv,
				"quota_pct": applied_quota,
			})
			frontline_req_total += req_bv
			frontline_eff_total += (((req_bv * applied_quota) / 100) * eff_delivery_pct) / 100

		var fid: String = str(doc.get("faction_id", ""))
		var waive_req: bool = bool(doc.get("waive_audit_requested", false))

		# Rule #7: Warning penalties & conditions
		if bool(active_warnings.get("okh", false)) and bool(doc.get("is_emergency_order", false)) and applied_quota <= 30:
			action_events.append({"faction_id": "okh", "raw_delta": ctx.get_mod_int("warn_okh_emergency_cut_penalty", -4)})
		if bool(doc.get("is_retaliation_pressure", false)) and applied_quota == 0 and falsify_tag == "none":
			action_events.append({"faction_id": fid, "raw_delta": ctx.get_mod_int("retaliation_unhandled_pressure_penalty", -4)})
		if doc_type != "frontline_supply" and (applied_quota <= 60 or force_downgrade):
			armaments_warning_satisfied = true

		# S3 Faction action settlement (Luftwaffe & Armaments)
		if fid == "luftwaffe_four_year":
			if waive_req and applied_quota == 0:
				action_events.append({"faction_id": fid, "action_key": "reject_waive"})
			elif is_fraud and is_inspected and falsify_tag == "none":
				action_events.append({"faction_id": fid, "action_key": "expose_black_market"})
				factions.add_blackmail(fid)
			elif waive_req and is_inspected:
				action_events.append({"faction_id": fid, "action_key": "audit_by_rule"})
			elif waive_req and not is_inspected and applied_quota >= 100:
				action_events.append({"faction_id": fid, "action_key": "approve_uninspected"})
		elif fid == "armaments":
			if force_downgrade and is_fraud and is_inspected and flaw_type == "overdesign":
				action_events.append({"faction_id": fid, "action_key": "force_downgrade"})
			elif is_fraud and is_inspected and falsify_tag == "none":
				action_events.append({"faction_id": fid, "action_key": "expose_fraud"})
				factions.add_blackmail(fid)
			elif not is_fraud and doc_type == "industry_procurement" and applied_quota == 0:
				action_events.append({"faction_id": fid, "action_key": "reject_core"})
		elif is_fraud and is_inspected and falsify_tag == "none":
			factions.add_blackmail(fid)

		# Rule #12: Named anchor stress update
		var aid: String = str(doc.get("anchor_id", "none"))
		if aid != "none":
			anchors.apply_order_outcome(
				aid,
				applied_quota,
				str(doc.get("doc_id", "")),
				cross_divert,
				is_rescue,
				escape_eligible,
				falsify_tag == "dark_edit" or falsify_tag == "extreme_disobey",
				ctx,
				reports
			)

		# Schedule delayed consequence for reduced orders
		if applied_quota < 100 and aid != "none":
			delayed_queue.enqueue_timed(
				str(doc.get("doc_id", "")),
				current_turn,
				1,
				aid,
				"micro",
				reports
			)

	# Rule #7: Armaments warning unmet penalty
	if bool(active_warnings.get("armaments", false)) and not armaments_warning_satisfied:
		action_events.append({"faction_id": "armaments", "raw_delta": ctx.get_mod_int("warn_armaments_unmet_penalty", -10)})

	# Rule #11: Frontline defense threshold check
	var delivery_pct: int = 100
	if frontline_req_total > 0:
		delivery_pct = (frontline_eff_total * 100) / frontline_req_total
	last_frontline_delivery_pct = delivery_pct
	if delivery_pct < last_defense_collapse_pct:
		frontline_miss_count += 2
		prev_defense_gap = true
	elif delivery_pct < last_defense_threshold_pct:
		frontline_miss_count += 1
		prev_defense_gap = true
	else:
		prev_defense_gap = false

	var faction_summary: Dictionary = factions.settle_turn_factions(
		okh_records, action_events, despair_mode, cancel_ret_comm
	)
	for cut in faction_summary.get("retaliation_cuts", []):
		var c: Dictionary = cut as Dictionary
		ledger.apply_retaliation_cut(str(c.get("pool", "")), int(c.get("cut_pct", 0)))

	# Track max trust before T12 (halfway point of calendar)
	if current_turn <= (ctx.calendar.total_turns / 2):
		for fk in DashTypes.FACTION_KEYS:
			var t_val: int = factions.get_trust(fk)
			if t_val > max_trust_before_t12:
				max_trust_before_t12 = t_val

	var audit_result: Dictionary = {}
	if ctx.calendar.is_audit_turn(current_turn):
		var rollovers: int = ledger.consume_rollover_count_for_audit()
		audit_result = factions.run_periodic_audit(rollovers, audit_commendations_to_spend)
		if bool(audit_result.get("arrest", false)):
			campaign_finished = true
			ending_reason = "audit_arrest"

	var purge_fid: String = str(faction_summary.get("purge_faction", ""))
	if not campaign_finished and purge_fid != "":
		campaign_finished = true
		ending_reason = "faction_purge_%s" % purge_fid

	var miss_limit: int = ctx.get_mod_int("frontline_collapse_miss_limit", 4)
	if not campaign_finished and frontline_miss_count >= miss_limit:
		campaign_finished = true
		ending_reason = "frontline_collapse"

	ledger.end_turn_flush_non_carryover()

	var summary: Dictionary = {
		"turn": current_turn,
		"ym": ctx.calendar.get_ym(current_turn),
		"balances": ledger.get_all_balances(),
		"trust": factions.get_trust_snapshot(),
		"warnings": faction_summary.get("warnings", {}),
		"deviation_pct": factions.preview_deviation_pct() if audit_result.is_empty() else int(audit_result.get("deviation_pct", 0)),
		"audit_result": audit_result,
		"defense_threshold_pct": last_defense_threshold_pct,
		"defense_collapse_pct": last_defense_collapse_pct,
		"frontline_delivery_pct": delivery_pct,
		"frontline_miss_count": frontline_miss_count,
		"doc_count": current_docs.size(),
		"campaign_finished": campaign_finished,
		"ending_reason": ending_reason,
	}

	if not campaign_finished:
		if current_turn >= ctx.calendar.total_turns:
			campaign_finished = true
			ending_reason = "completed_campaign"
			summary["campaign_finished"] = true
			summary["ending_reason"] = ending_reason
			summary["anchor_endings"] = anchors.finalize_endings()
		else:
			current_turn += 1
	else:
		summary["anchor_endings"] = anchors.finalize_endings()

	return summary


func to_save_state() -> Dictionary:
	return {
		"schema_version": ctx.schema_version,
		"profile_id": ctx.profile_id,
		"master_seed": ctx.master_seed,
		"current_turn": current_turn,
		"current_phase": current_phase,
		"ap_remaining": ap_remaining,
		"campaign_finished": campaign_finished,
		"ending_reason": ending_reason,
		"next_audit_event_seq": _next_audit_event_seq,
		"bombing_turn_counter": bombing_turn_counter,
		"last_defense_threshold_pct": last_defense_threshold_pct,
		"last_defense_collapse_pct": last_defense_collapse_pct,
		"last_defense_intel_band": last_defense_intel_band,
		"prev_defense_gap": prev_defense_gap,
		"frontline_miss_count": frontline_miss_count,
		"last_frontline_delivery_pct": last_frontline_delivery_pct,
		"rng": rng.to_dict(),
		"ledger": ledger.to_dict(),
		"doc_gen": doc_gen.to_dict(),
		"factions": factions.to_dict(),
		"delayed_queue": delayed_queue.to_dict(),
		"anchors": anchors.to_dict(),
		"audit_log": audit_log.duplicate(true),
	}


func load_save_state(data: Dictionary) -> void:
	current_turn = int(data.get("current_turn", 1))
	current_phase = int(data.get("current_phase", DashTypes.TurnPhase.BRIEFING))
	ap_remaining = int(data.get("ap_remaining", ctx.get_mod_int("base_ap", 2)))
	campaign_finished = bool(data.get("campaign_finished", false))
	ending_reason = str(data.get("ending_reason", ""))
	_next_audit_event_seq = int(data.get("next_audit_event_seq", 1))
	bombing_turn_counter = int(data.get("bombing_turn_counter", 0))
	last_defense_threshold_pct = int(data.get("last_defense_threshold_pct", 50))
	last_defense_collapse_pct = int(data.get("last_defense_collapse_pct", 25))
	last_defense_intel_band = str(data.get("last_defense_intel_band", "mid"))
	prev_defense_gap = bool(data.get("prev_defense_gap", false))
	frontline_miss_count = int(data.get("frontline_miss_count", 0))
	last_frontline_delivery_pct = int(data.get("last_frontline_delivery_pct", 100))
	rng.from_dict(data.get("rng", {}))
	ledger.from_dict(data.get("ledger", {}))
	doc_gen.from_dict(data.get("doc_gen", {}))
	factions.from_dict(data.get("factions", {}))
	delayed_queue.from_dict(data.get("delayed_queue", {}))
	anchors.from_dict(data.get("anchors", {}))
	audit_log.clear()
	for entry in data.get("audit_log", []):
		audit_log.append((entry as Dictionary).duplicate(true))
