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

	var full1: Dictionary = _run_clean_campaign(bundle, 987654321)
	var full2: Dictionary = _run_clean_campaign(bundle, 987654321)
	_assert(int(full1["turns_played"]) == 24, "clean inspector campaign ran full 24 turns")
	_assert(str(full1["ending_reason"]) == "completed_campaign", "clean inspector campaign completed normally")
	_assert(SaveManager.canonical_json(full1) == SaveManager.canonical_json(full2), "identical seed produces identical 24-turn campaign")

	var all_nonneg: bool = true
	for row in full1["history"]:
		var bals: Dictionary = (row as Dictionary).get("balances", {})
		for k in DashTypes.POOL_KEYS:
			if int(bals.get(k, -1)) < 0:
				all_nonneg = false
	_assert(all_nonneg, "all 5 pools stay >= 0 across all 24 turns")


func _test_save_load_roundtrip_and_checksum(bundle: Dictionary) -> void:
	var ctx1: DashTypes.RunContext = _make_ctx(bundle, 55555)
	var eng1 := TurnEngine.new()
	eng1.setup(ctx1, bundle["curves"], bundle["factions"], bundle["anchors"], bundle["handwritten"], bundle["templates"])

	for _t in range(4):
		var start: Dictionary = eng1.begin_turn()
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
	wf.store_string(raw_text.replace("\"current_turn\": 5", "\"current_turn\": 6"))
	wf.close()
	var res_tampered: Dictionary = sm.load_from_file(tampered_path)
	_assert(not bool(res_tampered.get("ok", false)) and str(res_tampered.get("reason", "")) == "checksum_mismatch", "tampered save rejected by checksum")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tampered_path))
