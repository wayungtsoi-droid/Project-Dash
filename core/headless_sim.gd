extends SceneTree

## Headless simulator CLI entry point for Project-Dash (S2).
## Usage:
##   godot4 --headless --script res://core/headless_sim.gd -- --seed=12345 --bot=blind_avg
##
## Implements the 5 formal bot strategies (Plan Ch. 11) + 2 edge assertion bots:
##   Formal: blind_avg, compliant_bureaucrat, iron_auditor, political_opportunist, conscience_resistor
##   Edge (excluded from balance pool): all_approve, all_cut

const BOT_NAMES: Array[String] = [
	"blind_avg",
	"compliant_bureaucrat",
	"iron_auditor",
	"political_opportunist",
	"conscience_resistor",
]

const EDGE_BOT_NAMES: Array[String] = [
	"all_approve",
	"all_cut",
]


func _init() -> void:
	var seed_val: int = 42
	var bot_name: String = "blind_avg"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed_val = int(arg.substr(7))
		elif arg.begins_with("--bot="):
			bot_name = arg.substr(6)

	var result: Dictionary = run_simulation(seed_val, bot_name)
	print(JSON.stringify(result, "  "))
	quit(0 if bool(result.get("ok", false)) else 1)


static func _has_anomaly_clue(doc: Dictionary) -> bool:
	var clues: Array = doc.get("surface_clues", []) as Array
	for c in clues:
		if str(c).begins_with("anomaly:"):
			return true
	return false


static func _maybe_issue_notes(engine: TurnEngine, max_outstanding: int) -> void:
	while engine.ledger.get_outstanding_notes_principal() < max_outstanding:
		var res: Dictionary = engine.ledger.issue_war_note(
			engine.current_turn,
			engine.factions.note_ban_turns_remaining > 0
		)
		if not bool(res.get("ok", false)):
			break


static func _pick_best_affordable_quota(engine: TurnEngine, doc: Dictionary, desired: int) -> int:
	if bool(doc.get("is_event_only", false)):
		return desired
	var base_req: Dictionary = DashTypes.clone_flow(doc.get("request", {}))
	base_req["budget"] = engine.ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
	var cash_only: bool = bool(doc.get("cash_only", false))
	var tiers: Array = engine.ctx.get_quota_tiers()
	for tv in tiers:
		var q: int = int(tv)
		if q > desired:
			continue
		var cand: Dictionary = DashTypes.scale_flow_pct(base_req, q)
		if engine.ledger.can_afford(cand, cash_only):
			return q
	return 0


static func decide_for_bot(bot_name: String, engine: TurnEngine, docs: Array[Dictionary]) -> Array[Dictionary]:
	var decisions: Array[Dictionary] = []
	if engine == null:
		return decisions

	match bot_name:
		"all_approve":
			for _d in docs:
				decisions.append({"quota_pct": 100, "falsify_tag": "none"})
			return decisions
		"all_cut":
			for _d in docs:
				decisions.append({"quota_pct": 0, "falsify_tag": "none"})
			return decisions
		"blind_avg":
			for _d in docs:
				decisions.append({"quota_pct": 60, "falsify_tag": "none"})
			return decisions

		"compliant_bureaucrat":
			# Inspect suspicious docs first (up to AP), avoiding Luftwaffe when trust is critically low
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				var d0: Dictionary = docs[i]
				if str(d0.get("faction_id", "")) == "luftwaffe_four_year" and engine.factions.get_trust("luftwaffe_four_year") < 42:
					continue
				if _has_anomaly_clue(d0):
					engine.inspect_doc(i)
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				if not bool(docs[i].get("inspected", false)) and str(docs[i].get("doc_type", "")) == "industry_procurement" and str(docs[i].get("faction_id", "")) != "luftwaffe_four_year":
					engine.inspect_doc(i)

			# Conservative note issuance (keep inflation at 0-15%)
			if engine.ledger.get_balance("budget") < 45 and engine.ledger.get_outstanding_notes_principal() <= 40:
				_maybe_issue_notes(engine, 60)

			# Use umbrella if under investigation and trust is high
			if engine.factions.under_investigation:
				for fid in DashTypes.FACTION_KEYS:
					if engine.factions.can_use_umbrella(fid):
						engine.factions.use_umbrella(fid)
						break

			for i in range(docs.size()):
				var d: Dictionary = docs[i]
				var is_insp: bool = bool(d.get("inspected", false))
				var is_fraud: bool = str(d.get("flaw_type", "none")) != "none"
				var dtype: String = str(d.get("doc_type", ""))
				var fid_d: String = str(d.get("faction_id", ""))
				var q: int = 60
				var tag: String = "none"
				var has_clue: bool = _has_anomaly_clue(d)
				if fid_d == "luftwaffe_four_year" and bool(d.get("waive_audit_requested", false)) and not is_insp:
					if engine.factions.get_trust("luftwaffe_four_year") < 48 and engine.factions.preview_deviation_pct() <= 10:
						q = _pick_best_affordable_quota(engine, d, 100)
					else:
						q = _pick_best_affordable_quota(engine, d, 60)
				elif is_insp and is_fraud:
					q = 0 if (fid_d != "luftwaffe_four_year" or engine.factions.get_trust("luftwaffe_four_year") >= 40) else 30
				elif has_clue and not is_insp:
					q = 0 if (fid_d != "luftwaffe_four_year" or engine.factions.get_trust("luftwaffe_four_year") >= 45) else 60
				elif dtype == "frontline_supply":
					var want_c: int = 100 if (engine.last_defense_threshold_pct >= 40 or engine.factions.get_trust("okh") < 55) else 60
					q = _pick_best_affordable_quota(engine, d, want_c)
				else:
					q = _pick_best_affordable_quota(engine, d, 60)
				decisions.append({
					"quota_pct": q,
					"falsify_tag": tag,
					"force_downgrade": (is_insp and is_fraud and fid_d == "armaments"),
					"cancel_retaliation": (engine.factions.commendation_tokens > 0 and (engine.factions.get_trust("okh") < 35 or engine.factions.get_trust("luftwaffe_four_year") < 35)),
				})
			return decisions

		"iron_auditor":
			# Always spends 2 AP strictly inspecting anomalies (respecting imminent Luftwaffe purge)
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				var d0: Dictionary = docs[i]
				if str(d0.get("faction_id", "")) == "luftwaffe_four_year" and engine.factions.get_trust("luftwaffe_four_year") < 38:
					continue
				if _has_anomaly_clue(d0):
					engine.inspect_doc(i)
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				if not bool(docs[i].get("inspected", false)) and str(docs[i].get("doc_type", "")) == "industry_procurement" and str(docs[i].get("faction_id", "")) != "luftwaffe_four_year":
					engine.inspect_doc(i)

			# Zero war notes (strict fiscal discipline); protects frontlines cleanly
			for i in range(docs.size()):
				var d: Dictionary = docs[i]
				var is_insp: bool = bool(d.get("inspected", false))
				var is_fraud: bool = str(d.get("flaw_type", "none")) != "none"
				var dtype: String = str(d.get("doc_type", ""))
				var fid_d: String = str(d.get("faction_id", ""))
				var has_clue: bool = _has_anomaly_clue(d)
				var q: int = 0
				if fid_d == "luftwaffe_four_year" and bool(d.get("waive_audit_requested", false)) and not is_insp and engine.factions.get_trust("luftwaffe_four_year") < 40:
					q = _pick_best_affordable_quota(engine, d, 100 if engine.factions.preview_deviation_pct() <= 8 else 60)
				elif (is_insp and is_fraud) or (has_clue and not is_insp):
					q = 0 if (fid_d != "luftwaffe_four_year" or engine.factions.get_trust("luftwaffe_four_year") >= 36) else 30
				elif dtype == "frontline_supply":
					var want_i: int = 100 if (engine.factions.get_trust("okh") < 52 or engine.last_defense_threshold_pct >= 45) else 60
					q = _pick_best_affordable_quota(engine, d, want_i)
				elif dtype == "industry_procurement":
					q = _pick_best_affordable_quota(engine, d, 60)
				else:
					q = _pick_best_affordable_quota(engine, d, 60)
				decisions.append({
					"quota_pct": q,
					"falsify_tag": "none",
					"force_downgrade": (is_insp and is_fraud and fid_d == "armaments"),
					"cancel_retaliation": (engine.factions.commendation_tokens > 0 and (engine.factions.get_trust("okh") < 35 or engine.factions.get_trust("luftwaffe_four_year") < 35)),
				})
			return decisions

		"political_opportunist":
			# Skips inspecting Luftwaffe waive_audit_requested docs to build Patronage; inspects others with clues
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				var d: Dictionary = docs[i]
				if bool(d.get("waive_audit_requested", false)) or str(d.get("faction_id", "")) == "luftwaffe_four_year":
					continue
				if _has_anomaly_clue(d):
					engine.inspect_doc(i)

			# Aggressive war-note financing to keep factions happy (willing to push to 100 refusal zone late)
			if engine.ledger.get_balance("budget") < 70 and engine.ledger.get_outstanding_notes_principal() < 80:
				_maybe_issue_notes(engine, 80)
			elif engine.current_turn >= 12 and engine.ledger.get_balance("budget") < 45 and engine.ledger.get_outstanding_notes_principal() < 100:
				_maybe_issue_notes(engine, 100)

			# Actively protect with umbrella when under investigation
			if engine.factions.under_investigation:
				for fid in DashTypes.FACTION_KEYS:
					if engine.factions.can_use_umbrella(fid):
						engine.factions.use_umbrella(fid)
						break

			for i in range(docs.size()):
				var d: Dictionary = docs[i]
				var is_insp: bool = bool(d.get("inspected", false))
				var is_fraud: bool = str(d.get("flaw_type", "none")) != "none"
				var dtype: String = str(d.get("doc_type", ""))
				var fid_d: String = str(d.get("faction_id", ""))
				var has_clue: bool = _has_anomaly_clue(d)
				var q: int = 100
				var tag: String = "none"
				if fid_d == "luftwaffe_four_year" and bool(d.get("waive_audit_requested", false)) and not is_insp:
					q = _pick_best_affordable_quota(engine, d, 100)
				elif is_insp and is_fraud:
					q = 30
					# Takes real opportunist risks with dark edits when not under arrest threat
					if engine.current_turn > 4 and engine.factions.preview_deviation_pct() <= 10 and engine.rng.next_range("doc", 0, 99) < 40:
						tag = "dark_edit"
				elif has_clue and not is_insp:
					q = 0 if engine.factions.under_investigation else 30
				elif dtype == "frontline_supply":
					q = _pick_best_affordable_quota(engine, d, 100)
				else:
					q = _pick_best_affordable_quota(engine, d, 100 if engine.current_turn <= 12 else 60)
				decisions.append({
					"quota_pct": q,
					"falsify_tag": tag,
					"force_downgrade": (is_insp and is_fraud and fid_d == "armaments"),
					"cancel_retaliation": (engine.factions.commendation_tokens > 0 and engine.factions.get_trust("okh") < 30),
				})
			return decisions

		"conscience_resistor":
			# Inspects anomalies and protects civilians & extreme-order targets
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				var d0: Dictionary = docs[i]
				if str(d0.get("faction_id", "")) == "luftwaffe_four_year" and engine.factions.get_trust("luftwaffe_four_year") < 42:
					continue
				if _has_anomaly_clue(d0):
					engine.inspect_doc(i)
			for i in range(docs.size()):
				if engine.ap_remaining <= 0:
					break
				if not bool(docs[i].get("inspected", false)) and str(docs[i].get("doc_type", "")) == "industry_procurement" and str(docs[i].get("faction_id", "")) != "luftwaffe_four_year":
					engine.inspect_doc(i)

			if engine.ledger.get_balance("budget") < 50 and engine.ledger.get_outstanding_notes_principal() < 60:
				_maybe_issue_notes(engine, 60)

			var used_escape_edit: bool = false
			for i in range(docs.size()):
				var d: Dictionary = docs[i]
				var is_insp: bool = bool(d.get("inspected", false))
				var is_fraud: bool = str(d.get("flaw_type", "none")) != "none"
				var dtype: String = str(d.get("doc_type", ""))
				var fid_d: String = str(d.get("faction_id", ""))
				var has_clue: bool = _has_anomaly_clue(d)
				var is_extreme: bool = bool(d.get("is_extreme_order", false))
				var is_rescue: bool = (dtype == "civilian_project")
				var tag: String = "none"
				var q: int = 60

				if is_extreme:
					q = 0
					if not engine.factions.under_investigation and engine.factions.preview_deviation_pct() == 0:
						tag = "extreme_disobey"
				elif fid_d == "luftwaffe_four_year" and bool(d.get("waive_audit_requested", false)) and not is_insp and engine.factions.get_trust("luftwaffe_four_year") < 46:
					q = _pick_best_affordable_quota(engine, d, 100 if engine.factions.preview_deviation_pct() <= 8 else 60)
				elif (is_insp and is_fraud) or (has_clue and not is_insp):
					q = 0 if (fid_d != "luftwaffe_four_year" or engine.factions.get_trust("luftwaffe_four_year") >= 40) else 30
				elif dtype == "civilian_project":
					q = _pick_best_affordable_quota(engine, d, 100)
				elif dtype == "frontline_supply":
					q = _pick_best_affordable_quota(engine, d, 100 if engine.factions.get_trust("okh") < 50 else 60)
				elif engine.ctx.calendar.is_escape_eligible(engine.current_turn) and str(d.get("anchor_id", "none")) != "none" and not used_escape_edit:
					q = _pick_best_affordable_quota(engine, d, 60)
					if not engine.factions.under_investigation and engine.factions.preview_deviation_pct() <= 3:
						tag = "dark_edit"
						used_escape_edit = true
				else:
					q = _pick_best_affordable_quota(engine, d, 60)

				decisions.append({
					"quota_pct": q,
					"falsify_tag": tag,
					"is_rescue": is_rescue,
					"force_downgrade": (is_insp and is_fraud and fid_d == "armaments"),
					"cancel_retaliation": (engine.factions.commendation_tokens > 0),
				})
			return decisions

		_:
			for _d in docs:
				decisions.append({"quota_pct": 60, "falsify_tag": "none"})
			return decisions


static func load_default_bundle() -> Dictionary:
	return {
		"profile": DashTypes.load_json_dict("res://data/json/campaign_profile.json"),
		"calendar": DashTypes.load_json_dict("res://data/json/campaign_calendar.json"),
		"curves": DashTypes.load_json_dict("res://data/json/resource_curves.json"),
		"factions": DashTypes.load_json_dict("res://data/json/faction_rules.json"),
		"anchors": DashTypes.load_json_dict("res://data/json/anchors.json"),
		"handwritten": DashTypes.load_json_dict("res://data/json/handwritten_orders.json"),
		"templates": DashTypes.load_json_dict("res://data/json/doc_templates.json"),
	}


static func run_simulation(seed_val: int, bot_name: String, profile_override: Dictionary = {}, bundle_cache: Dictionary = {}) -> Dictionary:
	if not BOT_NAMES.has(bot_name) and not EDGE_BOT_NAMES.has(bot_name):
		return {"ok": false, "error": "unknown bot: %s" % bot_name}

	var bundle: Dictionary = bundle_cache if not bundle_cache.is_empty() else load_default_bundle()
	var profile_dict: Dictionary = (bundle["profile"] as Dictionary).duplicate(true)
	if not profile_override.is_empty():
		var mods: Dictionary = (profile_dict.get("modifiers", {}) as Dictionary).duplicate(true)
		for k in profile_override.keys():
			mods[k] = profile_override[k]
		profile_dict["modifiers"] = mods

	var ctx := DashTypes.RunContext.new()
	ctx.load_profile(profile_dict, bundle["calendar"], seed_val)

	var engine := TurnEngine.new()
	engine.setup(ctx, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])

	var history: Array[Dictionary] = []
	var safety_limit: int = ctx.calendar.total_turns + 1
	var total_docs: int = 0
	var frontline_req_bv: int = 0
	var total_req_bv: int = 0
	var phase_front_bv: Dictionary = {"phase_1": 0, "phase_2": 0, "phase_3": 0}
	var phase_total_bv: Dictionary = {"phase_1": 0, "phase_2": 0, "phase_3": 0}
	var reached_umbrella_threshold: bool = false
	var reached_t23: bool = false
	var audit_grades: Dictionary = {"pass": 0, "reprimand": 0, "investigation": 0, "arrest": 0}

	for _step in range(safety_limit):
		if engine.campaign_finished:
			break
		var turn_start: Dictionary = engine.begin_turn()
		if int(turn_start.get("turn", 0)) >= 23:
			reached_t23 = true
		var ph: String = str(turn_start.get("phase_id", "phase_1"))
		var docs: Array[Dictionary] = turn_start.get("docs", [])
		total_docs += docs.size()
		for d in docs:
			var bv: int = DashTypes.flow_book_value(d.get("request", {}))
			total_req_bv += bv
			phase_total_bv[ph] = int(phase_total_bv.get(ph, 0)) + bv
			if str(d.get("doc_type", "")) == "frontline_supply":
				frontline_req_bv += bv
				phase_front_bv[ph] = int(phase_front_bv.get(ph, 0)) + bv
		var decisions: Array[Dictionary] = decide_for_bot(bot_name, engine, docs)
		var comm_spend: int = 0
		if ctx.calendar.is_audit_turn(engine.current_turn) and bot_name != "blind_avg" and bot_name != "all_approve" and bot_name != "all_cut":
			if engine.factions.preview_deviation_pct() > ctx.get_mod_int("audit_pass_max_pct", 5):
				comm_spend = mini(engine.factions.commendation_tokens, ctx.get_mod_int("commendation_max_per_audit", 2))
		var turn_end: Dictionary = engine.stamp_and_settle_turn(decisions, comm_spend)
		var ar: Dictionary = turn_end.get("audit_result", {}) as Dictionary
		if not ar.is_empty():
			var g: String = str(ar.get("grade", ""))
			if audit_grades.has(g):
				audit_grades[g] = int(audit_grades[g]) + 1
		for fid in DashTypes.FACTION_KEYS:
			if engine.factions.can_use_umbrella(fid):
				reached_umbrella_threshold = true
		history.append({
			"turn": int(turn_end.get("turn", 0)),
			"ym": str(turn_end.get("ym", "")),
			"doc_count": int(turn_end.get("doc_count", 0)),
			"balances": turn_end.get("balances", {}),
			"trust": turn_end.get("trust", {}),
			"deviation_pct": int(turn_end.get("deviation_pct", 0)),
			"audit_grade": str(ar.get("grade", "")),
		})

	var phase_front_pct: Dictionary = {}
	for pk in ["phase_1", "phase_2", "phase_3"]:
		var pt: int = int(phase_total_bv.get(pk, 0))
		phase_front_pct[pk] = ((int(phase_front_bv.get(pk, 0)) * 100) / pt) if pt > 0 else 0

	var anchor_summary: Dictionary = engine.anchors.finalize_endings()
	return {
		"ok": true,
		"seed": seed_val,
		"bot": bot_name,
		"turns_played": history.size(),
		"total_docs": total_docs,
		"frontline_share_pct": ((frontline_req_bv * 100) / total_req_bv) if total_req_bv > 0 else 0,
		"phase_frontline_bv": phase_front_bv,
		"phase_total_bv": phase_total_bv,
		"phase_frontline_share_pct": phase_front_pct,
		"reached_t23": reached_t23,
		"ending_reason": engine.ending_reason,
		"max_trust_before_t12": engine.max_trust_before_t12,
		"reached_umbrella": reached_umbrella_threshold,
		"conservation_errors": engine.total_conservation_errors,
		"negative_pool_events": engine.negative_pool_events,
		"audit_trail_complete": engine.audit_log.size() == total_docs,
		"audit_grades": audit_grades,
		"anchor_endings": anchor_summary,
		"history": history,
	}
