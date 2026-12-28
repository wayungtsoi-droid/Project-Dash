extends SceneTree

## Headless test suite for Project-Dash S1 core modules.
## Run with: godot4 --headless --script res://tests/test_runner.gd

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	_run_all()
	print("SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % msg)
	else:
		_failed += 1
		printerr("[FAIL] %s" % msg)


func _load_bundle() -> Dictionary:
	return {
		"profile": DashTypes.load_json_dict("res://data/json/campaign_profile.json"),
		"calendar": DashTypes.load_json_dict("res://data/json/campaign_calendar.json"),
		"curves": DashTypes.load_json_dict("res://data/json/resource_curves.json"),
		"factions": DashTypes.load_json_dict("res://data/json/faction_rules.json"),
		"anchors": DashTypes.load_json_dict("res://data/json/anchors.json"),
		"handwritten": DashTypes.load_json_dict("res://data/json/handwritten_orders.json"),
		"templates": DashTypes.load_json_dict("res://data/json/doc_templates.json"),
	}


func _make_ctx(bundle: Dictionary, seed_val: int) -> DashTypes.RunContext:
	var ctx := DashTypes.RunContext.new()
	ctx.load_profile(bundle["profile"], bundle["calendar"], seed_val)
	return ctx


func _run_all() -> void:
	var bundle: Dictionary = _load_bundle()
	_test_ledger_conservation_and_inflation(bundle)
	_test_ledger_forced_rollover(bundle)
	_test_faction_audit_and_deviation(bundle)
	_test_delayed_queue_and_anchors(bundle)
	_test_determinism_full_campaign(bundle)
	_test_save_load_roundtrip_and_checksum(bundle)
	var s_dict: Dictionary = DashTypes.load_json_dict("res://data/json/ui_strings.json")
	var strs: Dictionary = s_dict.get("strings", {}) as Dictionary
	_assert(strs.size() >= 400, "S3 ui_strings.json loaded >= 400 trilingual keys")
	var hw_list: Array = (bundle["handwritten"] as Dictionary).get("orders", []) as Array
	var reps_ok: bool = hw_list.size() == 44
	for hw in hw_list:
		if not ((hw as Dictionary).get("reports", []) is Array) or ((hw as Dictionary).get("reports", []) as Array).is_empty():
			reps_ok = false
	_assert(reps_ok, "S3 handwritten_orders.json preserves structured reports[] arrays for all 44 orders")
	_test_s2_adjudicated_rules(bundle)
	_test_s35_dossier_gameplay(bundle)


func _test_ledger_conservation_and_inflation(bundle: Dictionary) -> void:
	var ctx: DashTypes.RunContext = _make_ctx(bundle, 1001)
	var ledger := LedgerSystem.new()
	ledger.setup(ctx, bundle["curves"])

	_assert(ledger.get_balance("budget") == 60, "initial budget is 60")
	_assert(ledger.get_balance("fuel") == 80, "initial fuel is 80")
	_assert(ledger.get_balance("ammo") == 100, "initial ammo is 100")
	_assert(ledger.get_balance("pu") == 0, "initial pu is 0")
	_assert(ledger.get_balance("tu") == 0, "initial tu is 0")

	var fin1: Dictionary = ledger.begin_turn(1)
	_assert(int(fin1["inflation_pct"]) == 0, "turn 1 inflation is 0%")
	_assert(ledger.get_balance("budget") == 160, "turn 1 budget = 60 + 100")
	_assert(ledger.get_balance("pu") == 90, "turn 1 pu = 90")
	_assert(ledger.get_balance("tu") == 95, "turn 1 tu = 95")

	var spend: Dictionary = {"budget": 20, "fuel": 10, "ammo": 15, "pu": 25, "tu": 30}
	_assert(ledger.try_deduct(spend), "deduct succeeds with conservation error 0")
	_assert(ledger.last_conservation_error == 0, "conservation error == 0")

	var too_much: Dictionary = {"budget": 9999, "fuel": 0, "ammo": 0, "pu": 0, "tu": 0}
	_assert(not ledger.try_deduct(too_much), "overdraft prevented (non-negative)")
	_assert(ledger.get_balance("budget") == 140, "budget unchanged after rejected overdraft")

	# Non-carryover flush
	ledger.end_turn_flush_non_carryover()
	_assert(ledger.get_balance("pu") == 0, "pu flushed at end of turn")
	_assert(ledger.get_balance("tu") == 0, "tu flushed at end of turn")
	_assert(ledger.get_balance("budget") == 140, "budget carries over")

	# Discrete inflation ladder: 0-40 -> 0%, 60 -> +15%, 80 -> +35%, >=100 -> +60% + refusal
	ledger.begin_turn(2)
	_assert(bool(ledger.issue_war_note(2)["ok"]), "issue note 1 (20)")
	_assert(bool(ledger.issue_war_note(2)["ok"]), "issue note 2 (40)")
	_assert(not bool(ledger.issue_war_note(2)["ok"]), "3rd note same turn blocked by cap 40")
	_assert(int(ledger.get_inflation_info()["pct"]) == 0, "outstanding 40 -> 0% inflation")

	ledger.begin_turn(3)
	ledger.issue_war_note(3)  # 60
	var infl60: Dictionary = ledger.get_inflation_info()
	_assert(int(infl60["pct"]) == 15 and not bool(infl60["refusal"]), "outstanding 60 -> +15% no refusal")
	_assert(ledger.apply_inflation_to_budget(100) == 115, "inflation integer apply 100 -> 115")

	ledger.issue_war_note(3)  # 80
	var infl80: Dictionary = ledger.get_inflation_info()
	_assert(int(infl80["pct"]) == 35 and not bool(infl80["refusal"]), "outstanding 80 -> +35% no refusal")

	ledger.begin_turn(4)
	ledger.issue_war_note(4)  # 100
	var infl100: Dictionary = ledger.get_inflation_info()
	_assert(int(infl100["pct"]) == 60 and bool(infl100["refusal"]), "outstanding 100 -> +60% + refusal")


func _test_ledger_forced_rollover(bundle: Dictionary) -> void:
	var ctx: DashTypes.RunContext = _make_ctx(bundle, 1002)
	var ledger := LedgerSystem.new()
	ledger.setup(ctx, bundle["curves"])
	ledger.begin_turn(1)
	ledger.issue_war_note(1)  # due turn 4, repayment 22
	# Drain budget to 0 before maturity turn
	var cur_cash: int = ledger.get_balance("budget")
	ledger.try_deduct({"budget": cur_cash, "fuel": 0, "ammo": 0, "pu": 0, "tu": 0})
	# Manually set next inflows low by advancing and draining
	ledger.begin_turn(2)
	ledger.try_deduct({"budget": ledger.get_balance("budget"), "fuel": 0, "ammo": 0, "pu": 0, "tu": 0})
	ledger.begin_turn(3)
	ledger.try_deduct({"budget": ledger.get_balance("budget"), "fuel": 0, "ammo": 0, "pu": 0, "tu": 0})
	# Turn 4: disable budget inflow in a copy? Instead test directly via balance check with penalty
	ledger.balances["budget"] = 0
	var pool_def: Dictionary = ledger._pool_defs["budget"]
	pool_def["inflow_by_phase"]["phase_1"] = 0
	var fin4: Dictionary = ledger.begin_turn(4)
	_assert(int(fin4["rollovers"]) == 1, "insufficient cash triggers forced rollover")
	_assert(ledger.get_balance("budget") >= 0, "budget stays >= 0 after forced rollover")
	_assert(ledger.consume_rollover_count_for_audit() == 1, "rollover count queued for audit")


func _test_faction_audit_and_deviation(bundle: Dictionary) -> void:
	var ctx: DashTypes.RunContext = _make_ctx(bundle, 2001)
	var fa := FactionAuditSystem.new()
	fa.setup(ctx, bundle["factions"])

	_assert(fa.get_trust("okh") == 55, "OKH initial trust is 55")
	_assert(fa.add_blackmail("okh"), "blackmail 1 added")
	_assert(fa.add_blackmail("armaments"), "blackmail 2 added")
	_assert(fa.add_blackmail("luftwaffe_four_year"), "blackmail 3 added")
	_assert(not fa.add_blackmail("okh"), "blackmail capped at 3")

	# Deviation formula: 1 dark edit = +7%, 2 = +14% (investigation), 3 = +21% (arrest)
	var clean_flow: Dictionary = {"budget": 100, "fuel": 0, "ammo": 0, "pu": 0, "tu": 0}
	var e1: Dictionary = DashTypes.make_audit_entry("E1", "D1", 1, 2, "timed", "none", "Q100", "micro", clean_flow, clean_flow, "dark_edit")
	fa.record_audit_entry_for_deviation(e1, false)
	_assert(fa.preview_deviation_pct() == 7, "1 dark edit -> 7% deviation")
	var r1: Dictionary = fa.run_periodic_audit(0)
	_assert(str(r1["grade"]) == "reprimand", "7% -> written reprimand")

	var e2: Dictionary = DashTypes.make_audit_entry("E2", "D2", 4, 5, "timed", "none", "Q100", "micro", clean_flow, clean_flow, "dark_edit")
	var e3: Dictionary = DashTypes.make_audit_entry("E3", "D3", 5, 6, "timed", "none", "Q100", "micro", clean_flow, clean_flow, "dark_edit")
	fa.record_audit_entry_for_deviation(e2, false)
	fa.record_audit_entry_for_deviation(e3, false)
	_assert(fa.preview_deviation_pct() == 14, "2 dark edits -> 14% deviation")
	var r2: Dictionary = fa.run_periodic_audit(0)
	_assert(str(r2["grade"]) == "investigation", "14% -> formal investigation")

	var e4: Dictionary = DashTypes.make_audit_entry("E4", "D4", 7, 8, "timed", "none", "Q100", "micro", clean_flow, clean_flow, "extreme_disobey")
	fa.record_audit_entry_for_deviation(e4, false)
	_assert(fa.preview_deviation_pct() == 15, "1 extreme disobey -> 15% deviation")
	var r3: Dictionary = fa.run_periodic_audit(0)
	_assert(bool(r3["arrest"]), "second consecutive >12% triggers arrest")


func _test_delayed_queue_and_anchors(bundle: Dictionary) -> void:
	var dq := DelayedConsequenceQueue.new()
	dq.reset()
	var reports: Array = [
		DashTypes.make_report("bureaucracy", "always", "TXT_REP_BUR"),
		DashTypes.make_report("victim", "after_reveal", "TXT_REP_VIC"),
	]
	dq.enqueue_timed("DOC-1", 1, 2, "lt_east_front", "micro", reports)
	dq.record_theater_check("east_center", true, "DOC-2", 1, reports)
	var th_evt: Dictionary = dq.record_theater_check("east_center", true, "DOC-3", 2, reports)
	_assert(not th_evt.is_empty(), "threshold triggers after 2 consecutive turns below")
	dq.enqueue_domino("DOC-4", 2, "caucasus", reports)

	var due_t3: Array[Dictionary] = dq.pop_due_events(3)
	_assert(due_t3.size() == 3, "timed, threshold, and domino events pop by turn 3")
	_assert((due_t3[0]["reports"] as Array).size() == 2, "reports[] preserves multiple perspectives")

	var at := AnchorTracker.new()
	at.setup(bundle["anchors"])
	_assert(at.get_all_states().size() == 6, "6 named anchors initialized")
	_assert(at.record_turning_point("lt_east_front", "strained", "DOC-1", reports), "anchor state updated")
	_assert(at.get_state("lt_east_front") == "strained", "anchor discrete state readable")
	_assert(at.get_reports("lt_east_front").size() == 2, "anchor reports[] stored")


func _run_clean_campaign(bundle: Dictionary, seed_val: int) -> Dictionary:
	var ctx: DashTypes.RunContext = _make_ctx(bundle, seed_val)
	var eng := TurnEngine.new()
	eng.setup(ctx, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])
	var history: Array[Dictionary] = []
	for _i in range(ctx.calendar.total_turns + 1):
		if eng.campaign_finished:
			break
		var start: Dictionary = eng.begin_turn()
		var docs: Array[Dictionary] = start.get("docs", [])
		var decs: Array[Dictionary] = []
		for idx in range(docs.size()):
			var d: Dictionary = docs[idx]
			if eng.ap_remaining > 0 and str(d.get("flaw_type", "none")) != "none":
				eng.inspect_doc(idx)
			var q: int = 0 if str(d.get("flaw_type", "none")) != "none" else 100
			decs.append({"quota_pct": q, "falsify_tag": "none"})
		var end_s: Dictionary = eng.stamp_and_settle_turn(decs)
		history.append({
			"turn": int(end_s["turn"]),
			"balances": end_s["balances"],
			"trust": end_s["trust"],
			"deviation_pct": int(end_s["deviation_pct"]),
		})
	return {
		"turns_played": history.size(),
		"ending_reason": eng.ending_reason,
		"history": history,
	}


func _test_determinism_full_campaign(bundle: Dictionary) -> void:
	var sim_script := preload("res://core/headless_sim.gd")
	var blind1: Dictionary = sim_script.run_simulation(987654321, "blind_avg")
	var blind2: Dictionary = sim_script.run_simulation(987654321, "blind_avg")
	_assert(bool(blind1.get("ok", false)), "headless blind_avg simulation succeeded")
	_assert(SaveManager.canonical_json(blind1) == SaveManager.canonical_json(blind2), "blind_avg identical seed reproduces identically")

	var full1: Dictionary = sim_script.run_simulation(100001, "compliant_bureaucrat")
	var full2: Dictionary = sim_script.run_simulation(100001, "compliant_bureaucrat")
	_assert(int(full1["conservation_errors"]) == 0, "compliant_bureaucrat conservation errors == 0")
	_assert(int(full1["negative_pool_events"]) == 0, "compliant_bureaucrat negative pool events == 0")
	_assert(bool(full1["audit_trail_complete"]), "compliant_bureaucrat audit trail complete")
	_assert(SaveManager.canonical_json(full1) == SaveManager.canonical_json(full2), "identical seed produces identical campaign")

	var all_nonneg: bool = true
	for row in full1["history"]:
		var bals: Dictionary = (row as Dictionary).get("balances", {})
		for k in DashTypes.POOL_KEYS:
			if int(bals.get(k, -1)) < 0:
				all_nonneg = false
	_assert(all_nonneg, "all 5 pools stay >= 0 across campaign turns")


func _test_save_load_roundtrip_and_checksum(bundle: Dictionary) -> void:
	var ctx1: DashTypes.RunContext = _make_ctx(bundle, 55555)
	var eng1 := TurnEngine.new()
	eng1.setup(ctx1, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])

	for _t in range(4):
		if eng1.campaign_finished:
			break
		var start: Dictionary = eng1.begin_turn()
		if bool(start.get("finished", false)):
			break
		var docs: Array[Dictionary] = start.get("docs", [])
		var decs: Array[Dictionary] = []
		for _d in docs:
			decs.append({"quota_pct": 60, "falsify_tag": "none"})
		eng1.stamp_and_settle_turn(decs)

	eng1.anchors.record_turning_point("deputy_auditor", "strained", "DOC-TEST", [
		DashTypes.make_report("deputy", "always", "TXT_DEP_1"),
	])

	var state_before: Dictionary = eng1.to_save_state()
	var sm := SaveManager.new()
	var save_path: String = "user://s1_roundtrip_test.json"
	var res_save: Dictionary = sm.save_to_file(save_path, state_before)
	_assert(bool(res_save.get("ok", false)), "save_to_file succeeded")

	var res_load: Dictionary = sm.load_from_file(save_path)
	_assert(bool(res_load.get("ok", false)), "load_from_file verified checksum and schema_version")

	var ctx2: DashTypes.RunContext = _make_ctx(bundle, 0)
	var eng2 := TurnEngine.new()
	eng2.setup(ctx2, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])
	eng2.load_save_state(res_load.get("state", {}))

	_assert(SaveManager.canonical_json(eng2.audit_log) == SaveManager.canonical_json(eng1.audit_log), "audit_log restored identically")
	_assert(SaveManager.canonical_json(eng2.delayed_queue.to_dict()) == SaveManager.canonical_json(eng1.delayed_queue.to_dict()), "delayed_queue restored identically")
	_assert(SaveManager.canonical_json(eng2.anchors.to_dict()) == SaveManager.canonical_json(eng1.anchors.to_dict()), "anchors + reports[] restored identically")
	_assert(SaveManager.canonical_json(eng2.rng.to_dict()) == SaveManager.canonical_json(eng1.rng.to_dict()), "RNG state restored identically")
	_assert(SaveManager.canonical_json(eng2.ledger.to_dict()) == SaveManager.canonical_json(eng1.ledger.to_dict()), "ledger state restored identically")

	# Tamper test: modify file content and ensure checksum rejects it
	var rf := FileAccess.open(save_path, FileAccess.READ)
	var raw_text: String = rf.get_as_text()
	rf.close()
	var tampered_path: String = "user://s1_tampered_test.json"
	var wf := FileAccess.open(tampered_path, FileAccess.WRITE)
	wf.store_string(raw_text.replace("\"master_seed\": 55555", "\"master_seed\": 99999"))
	wf.close()
	var res_tampered: Dictionary = sm.load_from_file(tampered_path)
	_assert(not bool(res_tampered.get("ok", false)) and str(res_tampered.get("reason", "")) == "checksum_mismatch", "tampered save rejected by checksum")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tampered_path))


func _test_s2_adjudicated_rules(bundle: Dictionary) -> void:
	var ctx: DashTypes.RunContext = _make_ctx(bundle, 77777)

	# #1 Secret file dark-edit totals persist across audit window reset
	var fa := FactionAuditSystem.new()
	fa.setup(ctx, bundle["factions"])
	var dummy_entry := DashTypes.make_audit_entry("AUD-1", "DOC-1", 1, 2, "timed", "none", "Q60", "micro", {"budget": 10}, {"budget": 10}, "dark_edit")
	fa.record_audit_entry_for_deviation(dummy_entry, false, "none")
	fa.run_periodic_audit(0)
	_assert(fa.secret_file_dark_edit_total == 1, "S2#1 secret file persists dark edit total after audit reset")

	# #2 Season TU penalty & #3 Bombing multiplicative + cap 65%
	var ld := LedgerSystem.new()
	ld.setup(ctx, bundle["curves"])
	ld.apply_bombing_reduction("tu", 40)
	ld.apply_bombing_reduction("tu", 40)
	_assert(int(ld.bombing_cuts_pct["tu"]) == 65, "S2#3 bombing reduction caps additively at 65%")
	var fin_t3: Dictionary = ld.begin_turn(3)  # autumn_mud: east_tu_penalty_pct = 25
	var expected_tu: int = ((95 * 75) / 100 * 35) / 100
	_assert(int((fin_t3["inflows"] as Dictionary)["tu"]) == expected_tu, "S2#2+#3 season TU cut multiplies with bombing cut (floor)")

	# #4 Note rollover delay T+2 and repayment 26, principal stays 20
	var ld2 := LedgerSystem.new()
	ld2.setup(ctx, bundle["curves"])
	ld2.balances["budget"] = 0
	ld2.notes.append({"note_id": "NOTE-001", "issued_turn": 1, "due_turn": 2, "principal": 20, "repayment": 22, "rolled_over_count": 0})
	ld2.notes.append({"note_id": "NOTE-002", "issued_turn": 1, "due_turn": 2, "principal": 20, "repayment": 22, "rolled_over_count": 0})
	ld2._pool_defs["budget"]["inflow_by_phase"]["phase_1"] = 0
	var fin_r: Dictionary = ld2.begin_turn(2)
	_assert(int(fin_r["rollovers"]) == 2, "S2#4 forced rollover triggers for both maturing notes")
	_assert(int(ld2.notes[0]["due_turn"]) == 4 and int(ld2.notes[0]["repayment"]) == 26 and int(ld2.notes[0]["principal"]) == 20, "S2#4 rolled-over note moves to T+2 with repayment 26 and principal 20")

	# #5 Cash-only check blocks using newly issued war note
	ld2.balances["budget"] = 10
	ld2.regular_cash_available = 10
	ld2.issue_war_note(2, false)
	_assert(ld2.can_afford({"budget": 20}, false), "S2#5 normal order can use war note cash")
	_assert(not ld2.can_afford({"budget": 20}, true), "S2#5 cash_only order cannot use newly issued war note cash")

	# #6 Despair mode truncates toward zero (-5 / 2 == -2)
	var fa_d := FactionAuditSystem.new()
	fa_d.setup(ctx, bundle["factions"])
	var after_t: int = fa_d.apply_trust_delta("okh", -5, true)
	_assert(after_t == 53, "S2#6 despair mode truncates -5/2 to -2 (55 -> 53)")

	# #7 Warning band 30-40 sets active_warnings flag
	fa_d.trust["okh"] = 35
	var fs_w: Dictionary = fa_d.settle_turn_factions([], [], false)
	_assert(bool((fs_w["warnings"] as Dictionary).get("okh", false)), "S2#7 OKH trust 35 activates warning flag")

	# #8 Retaliation cut replaces (does not stack across turns)
	ld2.apply_retaliation_cut("fuel", 15)
	ld2.apply_retaliation_cut("fuel", 15)
	_assert(int(ld2.pending_retaliation_cuts_pct["fuel"]) == 15, "S2#8 retaliation cut does not stack")

	# #9 Fraud delivery rules
	var r_static: Dictionary = fa_d.get_fraud_delivery_rule("static_inflated")
	var r_over: Dictionary = fa_d.get_fraud_delivery_rule("overdesign")
	var r_bm: Dictionary = fa_d.get_fraud_delivery_rule("black_market")
	_assert(int(r_static["effective_delivery_pct"]) == 0 and int(r_static["deviation_pct"]) == 100, "S2#9 static_inflated is 0% delivery / 100% deviation")
	_assert(int(r_over["effective_delivery_pct"]) == 50 and int(r_over["deviation_pct"]) == 0, "S2#9 overdesign is 50% delivery / 0% deviation")
	_assert(int(r_bm["effective_delivery_pct"]) == 50 and int(r_bm["deviation_pct"]) == 50, "S2#9 black_market is 50% delivery / 50% deviation")

	# #10 phase_demand_scale floor scaling configured
	var pds: Dictionary = ctx.get_mod_dict("phase_demand_scale")
	_assert(pds.has("phase_1") and pds.has("phase_2") and pds.has("phase_3"), "S2#10 phase_demand_scale covers all 3 phases")

	# #11 Defense threshold collapse line floor
	var eng_t := TurnEngine.new()
	eng_t.setup(ctx, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])
	var start_t1: Dictionary = eng_t.begin_turn()
	var def_t1: Dictionary = start_t1.get("defense_info", {})
	_assert(int(def_t1.get("collapse_pct", 0)) >= 15, "S2#11 defense collapse line >= floor 15")

	# #12 Anchor hidden stress_score transitions and lost lock
	var at := AnchorTracker.new()
	at.setup(bundle["anchors"])
	at.apply_order_outcome("lt_east_front", 30, "D1", false, false, false, false, ctx, [])
	_assert(at.get_state("lt_east_front") == "strained", "S2#12 stress 2 -> strained")
	at.apply_order_outcome("lt_east_front", 30, "D2", false, false, false, false, ctx, [])
	_assert(at.get_state("lt_east_front") == "critical", "S2#12 stress 4 -> critical")
	at.apply_order_outcome("lt_east_front", 30, "D3", false, false, false, false, ctx, [])
	_assert(at.get_state("lt_east_front") == "lost", "S2#12 stress 6 -> lost & locked")
	at.apply_order_outcome("lt_east_front", 100, "D4", false, true, true, true, ctx, [])
	_assert(at.get_state("lt_east_front") == "lost", "S2#12 lost anchor stays locked")

	# #13 Commendation cap 3, max 2 used per audit
	var fa_c := FactionAuditSystem.new()
	fa_c.setup(ctx, bundle["factions"])
	fa_c.add_commendation()
	fa_c.add_commendation()
	fa_c.add_commendation()
	var fourth_ok: bool = fa_c.add_commendation()
	_assert(not fourth_ok and fa_c.commendation_tokens == 3, "S2#13 commendation capped at 3")
	fa_c.add_extra_deviation_pct(10)
	var ar_c: Dictionary = fa_c.run_periodic_audit(0, 3)
	_assert(int(ar_c["commendations_used"]) == 2 and int(ar_c["deviation_pct"]) == 4, "S2#13 audit uses max 2 commendations (-6%)")

	# #14 Deterministic floating slot: T1-T2 closed, 12 open turns in T3-T24
	var open_cnt: int = 0
	for ti in range(1, 25):
		if ctx.calendar.is_floating_slot_open(ti):
			open_cnt += 1
	_assert(not ctx.calendar.is_floating_slot_open(1) and not ctx.calendar.is_floating_slot_open(2) and open_cnt == 12, "S2#14 floating slot closed T1-T2 and open exactly 12 turns")

	# #15 Determinism across identical seed with new S2 bots
	var sim_s := preload("res://core/headless_sim.gd")
	var r1: Dictionary = sim_s.run_simulation(100001, "political_opportunist")
	var r2: Dictionary = sim_s.run_simulation(100001, "political_opportunist")
	_assert(SaveManager.canonical_json(r1) == SaveManager.canonical_json(r2), "S2#15 political_opportunist reproduces bit-for-bit identically")


func _test_s35_dossier_gameplay(bundle: Dictionary) -> void:
	# 1. Verify doc_templates.json & handwritten_orders.json carry pages[] and discrepancy_pairs[]
	var tpl_list: Array = (bundle["templates"] as Dictionary).get("templates", []) as Array
	var hw_list: Array = (bundle["handwritten"] as Dictionary).get("orders", []) as Array
	var seen_cats: Dictionary = {}
	var all_have_pages: bool = true
	for t in tpl_list:
		var td: Dictionary = t as Dictionary
		if ((td.get("pages", []) as Array).size() < 2):
			all_have_pages = false
		for p in td.get("discrepancy_pairs", []) as Array:
			seen_cats[str((p as Dictionary).get("category", ""))] = true
	for h in hw_list:
		var hd: Dictionary = h as Dictionary
		if ((hd.get("pages", []) as Array).size() < 2):
			all_have_pages = false
		for p in hd.get("discrepancy_pairs", []) as Array:
			seen_cats[str((p as Dictionary).get("category", ""))] = true
	_assert(all_have_pages, "S3.5 all 28 templates and 44 orders carry pages[] (>=2 pages)")
	var all_four: bool = seen_cats.has("static_inflated") and seen_cats.has("duplicate_claim") and seen_cats.has("overdesign") and seen_cats.has("black_market")
	_assert(all_four, "S3.5 discrepancy_pairs[] covers all 4 flaw classes")

	# 2. Setup TurnEngine + DossierVerifier
	var ctx: DashTypes.RunContext = _make_ctx(bundle, 100001)
	var eng := TurnEngine.new()
	eng.setup(ctx, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])
	eng.begin_turn()
	var ver := DossierVerifier.new()
	ver.reset_turn(eng.current_docs.size())

	# 3. Wrong red-pen link: free (0 AP, 0 trust penalty), gray mark, desk clock +30min
	var trust_before: int = eng.factions.get_trust("okh")
	var ap_before: int = eng.ap_remaining
	var wrong_res: Dictionary = ver.submit_red_pen_link(0, eng.current_docs[0], "main.doc_no", "main.date")
	_assert(not bool(wrong_res["matched"]), "S3.5 wrong red-pen link rejected as mismatch")
	_assert(int(wrong_res["clock_minutes"]) == 510, "S3.5 wrong red-pen link advances clock +30min (08:30)")
	_assert(eng.ap_remaining == ap_before and eng.factions.get_trust("okh") == trust_before, "S3.5 wrong red-pen link costs 0 AP and 0 trust")
	_assert(not ver.is_stamp_unlocked(0), "S3.5 wrong red-pen link does not unlock disposition stamp")

	# 4. Correct order-independent discrepancy_pairs match unlocks stamp tray
	var mock_flawed: Dictionary = {
		"doc_id": "TEST-FLAW",
		"faction_id": "okh",
		"flaw_type": "overdesign",
		"inspected": false,
		"request": {"budget": 10, "fuel": 0, "ammo": 0, "pu": 40, "tu": 0},
		"discrepancy_pairs": [{"a": "main.demand", "b": "bom.pu_cap", "category": "overdesign"}],
	}
	var ok_res: Dictionary = ver.submit_red_pen_link(1, mock_flawed, "bom.pu_cap", "main.demand")
	_assert(bool(ok_res["matched"]) and bool(ok_res["stamps_unlocked"]), "S3.5 order-independent red-pen match unlocks stamp tray")
	_assert(bool(mock_flawed["inspected"]), "S3.5 matched red-pen link marks doc inspected")

	# 5. AP coin fallback on flawed doc reveals all pairs & spends 1 AP; on clean doc stamps blue clean stamp
	var flawed_idx: int = -1
	var clean_idx: int = -1
	for i in range(eng.current_docs.size()):
		if i <= 1 and eng.current_turn == 1:
			continue
		if str(eng.current_docs[i].get("flaw_type", "none")) != "none" and flawed_idx < 0:
			flawed_idx = i
		elif str(eng.current_docs[i].get("flaw_type", "none")) == "none" and clean_idx < 0:
			clean_idx = i
	if clean_idx >= 0:
		var coin_clean: Dictionary = ver.apply_coin_fallback(eng, clean_idx)
		_assert(bool(coin_clean["ok"]) and bool(coin_clean["clean_stamp"]), "S3.5 AP coin on clean doc applies blue clean stamp")
		_assert(ver.is_clean_blue_stamped(clean_idx) and ver.is_stamp_unlocked(clean_idx), "S3.5 clean doc unlocked & blue-stamped")
	if flawed_idx >= 0:
		var coin_flaw: Dictionary = ver.apply_coin_fallback(eng, flawed_idx)
		_assert(bool(coin_flaw["ok"]) and int(coin_flaw["revealed_count"]) >= 1, "S3.5 AP coin on flawed doc circles all discrepancies")
		_assert(ver.is_stamp_unlocked(flawed_idx), "S3.5 AP coin fallback unlocks stamp tray")

	# 6. Unverified forced handoff on flawed doc applies -5 trust penalty (only when forced)
	var mock_forced: Dictionary = {
		"doc_id": "TEST-FORCE",
		"faction_id": "armaments",
		"flaw_type": "black_market",
		"inspected": false,
	}
	var t_arm_before: int = eng.factions.get_trust("armaments")
	ver.force_unlock_without_evidence(9, mock_forced)
	var pen: int = ver.apply_wrongful_dispatch_penalty(eng.factions, 9, mock_forced, false)
	_assert(pen == -5 and eng.factions.get_trust("armaments") == t_arm_before - 5, "S3.5 forced unverified flawed handoff applies -5 trust")

	# 7. Archive advances clock +90min (+1.5h) and >= 16:00 triggers telegraph flag without Game Over
	ver.reset_turn(4)
	for i in range(4):
		ver.archive_doc(i, 60, Vector2.ZERO, 0.0)
	_assert(ver.all_archived(4), "S3.5 all_archived true once all turn docs stamped")
	_assert(ver.clock_minutes == 840, "S3.5 4 archived docs advance clock 08:00 -> 14:00 (+6h)")
	ver.archive_doc(4, 60, Vector2.ZERO, 0.0)
	ver.archive_doc(5, 60, Vector2.ZERO, 0.0)
	_assert(ver.is_late_afternoon() and ver.clock_minutes == 1020, "S3.5 clock >= 16:00 triggers late-afternoon telegraph state (17:00)")
	_assert(not eng.campaign_finished, "S3.5 desk clock NEVER triggers Game Over")

	# 8. Backgrounded preview helper returns valid pool & quota option descriptors
	var preview: Dictionary = ver.build_projected_pool_preview(eng, [{"quota_pct": 60}], -1, -1)
	_assert(preview.has("budget") and preview.has("tu"), "S3.5 DossierVerifier provides pool preview for ui/")
	var qopts: Array[Dictionary] = ver.build_quota_options(eng, eng.current_docs[0])
	_assert(qopts.size() == 4, "S3.5 DossierVerifier provides 4 discrete quota options")

	# 9. T1-T3 turn flow runs without deadlocks
	var flow_ok: bool = true
	for turn_step in range(3):
		if eng.campaign_finished:
			break
		var decs: Array = []
		for _d in eng.current_docs:
			decs.append({"quota_pct": 60, "falsify_tag": "none"})
		var res_s: Dictionary = eng.stamp_and_settle_turn(decs, 0)
		if int(res_s.get("doc_count", 0)) <= 0:
			flow_ok = false
		if not eng.campaign_finished and turn_step < 2:
			eng.begin_turn()
	_assert(flow_ok and eng.current_turn >= 3, "S3.5 T1-T3 single-turn flow completes without deadlock")

	# 10. S3.6 Readability & Difficulty Curve assertions
	var eng_s36 := TurnEngine.new()
	eng_s36.setup(_make_ctx(bundle, 100001), bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])
	eng_s36.begin_turn()
	var ver_s36 := DossierVerifier.new()
	ver_s36.reset_turn(eng_s36.current_docs.size())

	# Tutorial Order #1 (60 vs 30) & Order #2 (20 vs 10)
	var c1: Dictionary = ver_s36.build_clue_display_bundle(eng_s36, eng_s36.current_docs[0], 0, "zh_tw")
	_assert(int(c1["fuel_main"]) == 60 and int(c1["fuel_cap"]) == 30 and str(c1["effective_flaw"]) == "static_inflated", "S3.6 demo doc 1 is Fuel 60 vs 30 千噸")
	var c2: Dictionary = ver_s36.build_clue_display_bundle(eng_s36, eng_s36.current_docs[1], 1, "zh_tw")
	_assert(int(c2["price_main"]) == 20 and int(c2["price_cap"]) == 10 and str(c2["effective_flaw"]) == "black_market", "S3.6 demo doc 2 is Unit Price 20 vs 10 百萬馬克")

	# Inspection explanation note guardrail (must be non-empty and concrete)
	var exp1: Dictionary = ver_s36.build_explanation_note(eng_s36, eng_s36.current_docs[0], 0, "zh_tw")
	_assert(str(exp1["text"]).contains("燃油需求") and str(exp1["text"]).contains("60") and str(exp1["text"]).contains("30"), "S3.6 explanation note cites exact label & integers for demo doc 1")
	var coin_res_s36: Dictionary = ver_s36.apply_coin_fallback(eng_s36, 0, "zh_tw")
	_assert(bool(coin_res_s36["ok"]) and str(coin_res_s36.get("explanation_note", "")).length() > 10, "S3.6 apply_coin_fallback returns non-empty plain-language explanation note")

	# Difficulty curve: mid has context_note, late has forgery_warning and 6 ledger rows
	eng_s36.current_turn = 8
	var mid_mock: Dictionary = {"doc_id": "MID", "faction_id": "okh", "flaw_type": "static_inflated", "theater": "east_center", "ym": "1942-05", "request": {"budget": 20, "fuel": 50, "ammo": 20, "pu": 0, "tu": 10}}
	var cmid: Dictionary = ver_s36.build_clue_display_bundle(eng_s36, mid_mock, 0, "zh_tw")
	_assert(str(cmid["stage"]) == "mid" and (cmid["ledger_rows"] as Array).size() == 4 and str(cmid["context_note"]) != "", "S3.6 mid stage has 4 ledger rows and battlefield context note")
	eng_s36.current_turn = 18
	var late_mock: Dictionary = {"doc_id": "LATE", "faction_id": "okh", "flaw_type": "duplicate_claim", "theater": "east_north", "ym": "1944-05", "request": {"budget": 30, "fuel": 40, "ammo": 20, "pu": 0, "tu": 10}}
	var clate: Dictionary = ver_s36.build_clue_display_bundle(eng_s36, late_mock, 0, "zh_tw")
	_assert(str(clate["stage"]) == "late" and (clate["ledger_rows"] as Array).size() == 6 and str(clate["forgery_warning"]) != "", "S3.6 late stage has 6 ledger rows and forgery warning")

	# Disposition previews return 3 plain-language entries with exact same numbers as main/evidence
	eng_s36.current_turn = 1
	var dpreviews: Array[Dictionary] = ver_s36.build_disposition_previews(eng_s36, eng_s36.current_docs[0], 0)
	_assert(dpreviews.size() == 3 and str(dpreviews[0]["title"]).contains("核減撥付") and str(dpreviews[1]["title"]).contains("駁回並追回") and str(dpreviews[2]["title"]).contains("照單放行"), "S3.6 disposition previews provide 3 plain-language actions")
	_assert(str(dpreviews[0]["title"]).contains("30 千噸") and str(dpreviews[0]["preview"]).contains("省下多報的 30 千噸"), "S3.6 demo doc 1 reduce preview matches cap 30 and saved 30 (no third set)")
	_assert(str(dpreviews[1]["preview"]).contains("60 千噸") and str(dpreviews[2]["preview"]).contains("60 千噸"), "S3.6 demo doc 1 reject/approve previews match main 60 千噸")
	_assert(str(c1["title_override"]).contains("燃油") and str(c1["body_override"]).contains("燃油"), "S3.6 demo doc 1 title and body match Fuel request")
	_assert(DossierVerifier.get_handbook_entries().size() == 4, "S3.6 handbook covers all 4 forgery types")



