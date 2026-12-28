class_name TurnEngine
extends RefCounted

## CalendarConfig-driven turn engine implementing the 4-phase loop:
## 1. Briefing (pop delayed consequences), 2. Financing (inflows & war notes),
## 3. Audit & Stamping (2 AP, discrete quota tiers), 4. Settlement (factions, periodic audit, flush).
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


func begin_turn() -> Dictionary:
	if campaign_finished:
		return {"finished": true, "ending_reason": ending_reason}
	ap_remaining = ctx.get_mod_int("base_ap", 2)
	current_phase = DashTypes.TurnPhase.BRIEFING
	var due_events: Array[Dictionary] = delayed_queue.pop_due_events(current_turn)

	current_phase = DashTypes.TurnPhase.FINANCING
	var fin_summary: Dictionary = ledger.begin_turn(current_turn)
	if bool(fin_summary.get("supplier_refusal", false)):
		factions.add_extra_deviation_pct(ctx.get_mod_int("note_refusal_dev_pct", 4))

	current_phase = DashTypes.TurnPhase.AUDIT
	var infl_pct: int = int(fin_summary.get("inflation_pct", 0))
	current_docs = doc_gen.generate_turn_docs(current_turn, infl_pct)

	return {
		"turn": current_turn,
		"ym": ctx.calendar.get_ym(current_turn),
		"phase_id": ctx.calendar.get_phase_id(current_turn),
		"season": ctx.calendar.get_season(current_turn),
		"due_events": due_events,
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


func stamp_and_settle_turn(decisions: Array) -> Dictionary:
	current_phase = DashTypes.TurnPhase.SETTLEMENT
	var despair_mode: bool = ctx.calendar.is_despair_mode(current_turn)
	var okh_records: Array[Dictionary] = []
	var action_events: Array[Dictionary] = []

	for i in range(current_docs.size()):
		var doc: Dictionary = current_docs[i]
		var dec: Dictionary = decisions[i] if i < decisions.size() else {"quota_pct": 60, "falsify_tag": "none"}
		var requested_quota: int = int(dec.get("quota_pct", 60))
		var falsify_tag: String = str(dec.get("falsify_tag", "none"))
		if bool(doc.get("is_extreme_order", false)) and falsify_tag == "dark_edit":
			falsify_tag = "extreme_disobey"

		var is_event_only: bool = bool(doc.get("is_event_only", false))
		var actual_flow: Dictionary = DashTypes.make_empty_flow()
		var applied_quota: int = requested_quota

		if not is_event_only:
			# Downgrade quota tier if insufficient pool balance so balances never go negative
			var base_req: Dictionary = DashTypes.clone_flow(doc.get("request", {}))
			base_req["budget"] = ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
			var tiers: Array = ctx.get_quota_tiers()
			applied_quota = 0
			for tier_val in tiers:
				var q: int = int(tier_val)
				if q > requested_quota:
					continue
				var candidate: Dictionary = DashTypes.scale_flow_pct(base_req, q)
				if ledger.can_afford(candidate):
					applied_quota = q
					actual_flow = candidate
					break
			if not ledger.try_deduct(actual_flow):
				actual_flow = DashTypes.make_empty_flow()
				applied_quota = 0

		# Dual-layer transaction (M0 interface #2): default reported_flow == actual_flow
		var reported_flow: Dictionary = DashTypes.clone_flow(actual_flow)
		var is_fraud: bool = str(doc.get("flaw_type", "none")) != "none"
		var is_missed_fraud: bool = is_fraud and (not bool(doc.get("inspected", false))) and applied_quota > 0
		var event_id: String = "AUD-%05d" % _next_audit_event_seq
		_next_audit_event_seq += 1

		var reports: Array = [
			DashTypes.make_report("bureaucracy", "always", str(doc.get("text_key", ""))),
		]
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
		factions.record_audit_entry_for_deviation(entry, is_missed_fraud)

		if str(doc.get("doc_type", "")) == "frontline_supply":
			okh_records.append({
				"book_value": DashTypes.flow_book_value(doc.get("request", {})),
				"quota_pct": applied_quota,
			})
		if is_fraud and bool(doc.get("inspected", false)) and falsify_tag == "none":
			var fid: String = str(doc.get("faction_id", ""))
			if fid == "luftwaffe_four_year":
				action_events.append({"faction_id": fid, "action_key": "expose_black_market"})
			elif fid == "armaments":
				action_events.append({"faction_id": fid, "action_key": "expose_fraud"})
			factions.add_blackmail(fid)

		# Schedule delayed consequence stub for reduced frontline orders
		if applied_quota < 100 and str(doc.get("anchor_id", "none")) != "none":
			delayed_queue.enqueue_timed(
				str(doc.get("doc_id", "")),
				current_turn,
				1,
				str(doc.get("anchor_id", "")),
				"micro",
				reports
			)

	var faction_summary: Dictionary = factions.settle_turn_factions(okh_records, action_events, despair_mode)
	for cut in faction_summary.get("retaliation_cuts", []):
		var c: Dictionary = cut as Dictionary
		ledger.apply_retaliation_cut(str(c.get("pool", "")), int(c.get("cut_pct", 0)))

	var audit_result: Dictionary = {}
	if ctx.calendar.is_audit_turn(current_turn):
		var rollovers: int = ledger.consume_rollover_count_for_audit()
		audit_result = factions.run_periodic_audit(rollovers)
		if bool(audit_result.get("arrest", false)):
			campaign_finished = true
			ending_reason = "audit_arrest"

	var purge_fid: String = str(faction_summary.get("purge_faction", ""))
	if not campaign_finished and purge_fid != "":
		campaign_finished = true
		ending_reason = "faction_purge_%s" % purge_fid

	ledger.end_turn_flush_non_carryover()

	var summary: Dictionary = {
		"turn": current_turn,
		"ym": ctx.calendar.get_ym(current_turn),
		"balances": ledger.get_all_balances(),
		"trust": factions.get_trust_snapshot(),
		"deviation_pct": factions.preview_deviation_pct() if audit_result.is_empty() else int(audit_result.get("deviation_pct", 0)),
		"audit_result": audit_result,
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
		else:
			current_turn += 1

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
	rng.from_dict(data.get("rng", {}))
	ledger.from_dict(data.get("ledger", {}))
	doc_gen.from_dict(data.get("doc_gen", {}))
	factions.from_dict(data.get("factions", {}))
	delayed_queue.from_dict(data.get("delayed_queue", {}))
	anchors.from_dict(data.get("anchors", {}))
	audit_log.clear()
	for entry in data.get("audit_log", []):
		audit_log.append((entry as Dictionary).duplicate(true))
