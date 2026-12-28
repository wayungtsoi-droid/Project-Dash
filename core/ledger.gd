class_name LedgerSystem
extends RefCounted

## Pure-integer 5-pool ledger with dual-layer actual/reported accounting,
## wartime promissory notes, discrete inflation ladder, forced rollover,
## seasonal TU penalties, multiplicative bombing cap, and cash-only enforcement.
## Strictly forbids floating-point accounting and negative balances.

var _ctx: DashTypes.RunContext
var _pool_defs: Dictionary = {}
var balances: Dictionary = {}
var notes: Array[Dictionary] = []  # {note_id, issued_turn, due_turn, principal, repayment, rolled_over_count}
var _next_note_seq: int = 1
var bombing_cuts_pct: Dictionary = {"pu": 0, "tu": 0}
var pending_retaliation_cuts_pct: Dictionary = {"fuel": 0, "pu": 0}
var notes_issued_this_turn: int = 0
var rollover_count_this_period: int = 0
var supplier_refusal_active: bool = false
var regular_cash_available: int = 0
var last_conservation_error: int = 0
var last_turn_opening: Dictionary = {}
var last_turn_inflows: Dictionary = {}
var last_turn_allocated: Dictionary = {}


func setup(ctx: DashTypes.RunContext, resource_curves_dict: Dictionary) -> void:
	_ctx = ctx
	_pool_defs = (resource_curves_dict.get("pools", {}) as Dictionary).duplicate(true)
	balances = DashTypes.make_empty_flow()
	for pool_id in DashTypes.POOL_KEYS:
		var def: Dictionary = _pool_defs.get(pool_id, {})
		balances[pool_id] = int(def.get("initial_stock", 0))
	notes.clear()
	_next_note_seq = 1
	bombing_cuts_pct = {"pu": 0, "tu": 0}
	pending_retaliation_cuts_pct = {"fuel": 0, "pu": 0}
	notes_issued_this_turn = 0
	rollover_count_this_period = 0
	supplier_refusal_active = false
	regular_cash_available = int(balances.get("budget", 0))
	last_conservation_error = 0
	last_turn_opening = DashTypes.clone_flow(balances)
	last_turn_inflows = DashTypes.make_empty_flow()
	last_turn_allocated = DashTypes.make_empty_flow()


func get_balance(pool_id: String) -> int:
	return int(balances.get(pool_id, 0))


func get_all_balances() -> Dictionary:
	return DashTypes.clone_flow(balances)


func get_outstanding_notes_principal() -> int:
	var total: int = 0
	for n in notes:
		total += int(n.get("principal", 0))
	return total


func get_inflation_info() -> Dictionary:
	var outstanding: int = get_outstanding_notes_principal()
	var ladder: Array = _ctx.get_inflation_ladder()
	for tier in ladder:
		var t: Dictionary = tier as Dictionary
		if outstanding <= int(t.get("max_outstanding", 0)):
			return {
				"outstanding": outstanding,
				"pct": int(t.get("pct", 0)),
				"refusal": bool(t.get("refusal", false)),
			}
	return {"outstanding": outstanding, "pct": 0, "refusal": false}


func apply_inflation_to_budget(base_budget_cost: int) -> int:
	var info: Dictionary = get_inflation_info()
	var pct: int = int(info.get("pct", 0))
	if pct <= 0 or base_budget_cost <= 0:
		return base_budget_cost
	return (base_budget_cost * (100 + pct)) / 100


func begin_turn(turn_index: int) -> Dictionary:
	notes_issued_this_turn = 0
	var phase_id: String = _ctx.calendar.get_phase_id(turn_index)
	var season_tu_cut: int = _ctx.calendar.get_east_tu_penalty_pct(turn_index) + _ctx.calendar.get_winter_tu_penalty_pct(turn_index)
	if season_tu_cut > 100:
		season_tu_cut = 100
	var inflows: Dictionary = DashTypes.make_empty_flow()
	var opening_snapshot: Dictionary = DashTypes.make_empty_flow()
	var matured_repaid: int = 0
	var rollovers_this_turn: int = 0
	var opening_budget_before_inflow: int = int(balances.get("budget", 0))

	for pool_id in DashTypes.POOL_KEYS:
		var def: Dictionary = _pool_defs.get(pool_id, {})
		var carry_over: bool = bool(def.get("carry_over", false))
		var inflow_map: Dictionary = def.get("inflow_by_phase", {})
		var base_inflow: int = int(inflow_map.get(phase_id, 0))
		var net_inflow: int = base_inflow

		# Rule #2 + #3: Season TU cut multiplied with cumulative bombing cut (additive cap 65%)
		if pool_id == "tu" and season_tu_cut > 0:
			net_inflow = (net_inflow * (100 - season_tu_cut)) / 100
		if bombing_cuts_pct.has(pool_id):
			var b_cut: int = int(bombing_cuts_pct[pool_id])
			if b_cut > 0:
				net_inflow = (net_inflow * (100 - b_cut)) / 100
		# Rule #8: Retaliation cut (non-stacking across turns, applied per turn)
		if pending_retaliation_cuts_pct.has(pool_id):
			var r_cut: int = int(pending_retaliation_cuts_pct[pool_id])
			if r_cut > 0:
				net_inflow = (net_inflow * (100 - r_cut)) / 100
		if net_inflow < 0:
			net_inflow = 0
		inflows[pool_id] = net_inflow

		var opening: int = int(balances.get(pool_id, 0)) if carry_over else 0
		opening_snapshot[pool_id] = opening
		balances[pool_id] = opening + net_inflow

	# Clear one-turn retaliation cuts after applying
	pending_retaliation_cuts_pct = {"fuel": 0, "pu": 0}

	# Rule #4: Process maturing war notes sorted by (due_turn, note_id)
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: int = int(a.get("due_turn", 0))
		var db: int = int(b.get("due_turn", 0))
		if da != db:
			return da < db
		return str(a.get("note_id", "")) < str(b.get("note_id", ""))
	)
	var rollover_delay: int = _ctx.get_mod_int("note_rollover_delay_turns", 2)
	var rollover_repay: int = _ctx.get_mod_int("note_rollover_repayment", 26)
	var remaining_notes: Array[Dictionary] = []
	for note in notes:
		var due_turn: int = int(note.get("due_turn", 0))
		if due_turn <= turn_index:
			var repayment: int = int(note.get("repayment", 0))
			var cash: int = int(balances.get("budget", 0))
			if cash >= repayment:
				balances["budget"] = cash - repayment
				matured_repaid += repayment
			else:
				# Forced rollover: principal stays 20, due_turn moves to T+2, repayment becomes 26
				var updated_note: Dictionary = note.duplicate(true)
				updated_note["due_turn"] = turn_index + rollover_delay
				updated_note["repayment"] = rollover_repay
				updated_note["rolled_over_count"] = int(updated_note.get("rolled_over_count", 0)) + 1
				remaining_notes.append(updated_note)
				rollovers_this_turn += 1
				rollover_count_this_period += 1
		else:
			remaining_notes.append(note)
	notes = remaining_notes

	# Rule #5: Track cash available excluding any new notes issued later this turn
	regular_cash_available = maxi(0, opening_budget_before_inflow + int(inflows.get("budget", 0)) - matured_repaid)
	last_turn_opening = opening_snapshot
	last_turn_inflows = DashTypes.clone_flow(inflows)
	last_turn_allocated = DashTypes.make_empty_flow()

	var infl: Dictionary = get_inflation_info()
	supplier_refusal_active = bool(infl.get("refusal", false))

	return {
		"inflows": inflows,
		"matured_repaid": matured_repaid,
		"rollovers": rollovers_this_turn,
		"inflation_pct": int(infl.get("pct", 0)),
		"supplier_refusal": supplier_refusal_active,
		"regular_cash_available": regular_cash_available,
		"season_tu_cut_pct": season_tu_cut,
	}


func issue_war_note(turn_index: int, note_banned: bool = false) -> Dictionary:
	if note_banned:
		return {"ok": false, "reason": "notes_banned_by_audit"}
	var face: int = _ctx.get_mod_int("note_face_value", 20)
	var cap: int = _ctx.get_mod_int("note_cap_per_turn", 40)
	var repayment: int = _ctx.get_mod_int("note_repayment", 22)
	if (notes_issued_this_turn + 1) * face > cap:
		return {"ok": false, "reason": "turn_note_cap_reached"}
	var note_id: String = "NOTE-%03d" % _next_note_seq
	_next_note_seq += 1
	var entry: Dictionary = {
		"note_id": note_id,
		"issued_turn": turn_index,
		"due_turn": turn_index + _ctx.calendar.note_maturity_turns,
		"principal": face,
		"repayment": repayment,
		"rolled_over_count": 0,
	}
	notes.append(entry)
	notes_issued_this_turn += 1
	balances["budget"] = int(balances.get("budget", 0)) + face
	var infl: Dictionary = get_inflation_info()
	supplier_refusal_active = bool(infl.get("refusal", false))
	return {"ok": true, "note": entry, "inflation_pct": int(infl.get("pct", 0))}


func can_afford(flow: Dictionary, cash_only: bool = false) -> bool:
	for pool_id in DashTypes.POOL_KEYS:
		var cost: int = int(flow.get(pool_id, 0))
		if cost < 0:
			return false
		if int(balances.get(pool_id, 0)) < cost:
			return false
		if cash_only and pool_id == "budget" and regular_cash_available < cost:
			return false
	return true


func try_deduct(actual_flow: Dictionary, cash_only: bool = false) -> bool:
	if not can_afford(actual_flow, cash_only):
		return false
	var before_sum: int = DashTypes.flow_book_value(balances)
	var cost_sum: int = DashTypes.flow_book_value(actual_flow)
	for pool_id in DashTypes.POOL_KEYS:
		var cost: int = int(actual_flow.get(pool_id, 0))
		balances[pool_id] = int(balances.get(pool_id, 0)) - cost
		last_turn_allocated[pool_id] = int(last_turn_allocated.get(pool_id, 0)) + cost
	var budget_cost: int = int(actual_flow.get("budget", 0))
	if budget_cost > 0:
		regular_cash_available = maxi(0, regular_cash_available - budget_cost)
	var after_sum: int = DashTypes.flow_book_value(balances)
	last_conservation_error = (before_sum - cost_sum) - after_sum
	return last_conservation_error == 0


func apply_retaliation_cut(pool_id: String, pct: int) -> void:
	# Rule #8: Same faction does NOT stack across turns; clamp to 0..100
	if pending_retaliation_cuts_pct.has(pool_id):
		pending_retaliation_cuts_pct[pool_id] = clampi(pct, 0, 100)


func apply_bombing_reduction(pool_id: String, pct: int) -> void:
	# Rule #3: Additive cap configured by bombing_cap_pct (default 65%)
	if bombing_cuts_pct.has(pool_id):
		var cap: int = _ctx.get_mod_int("bombing_cap_pct", 65)
		bombing_cuts_pct[pool_id] = clampi(int(bombing_cuts_pct[pool_id]) + pct, 0, cap)


func consume_rollover_count_for_audit() -> int:
	var c: int = rollover_count_this_period
	rollover_count_this_period = 0
	return c


func end_turn_flush_non_carryover() -> void:
	for pool_id in DashTypes.POOL_KEYS:
		var def: Dictionary = _pool_defs.get(pool_id, {})
		var carry_over: bool = bool(def.get("carry_over", false))
		if not carry_over:
			balances[pool_id] = 0


func to_dict() -> Dictionary:
	return {
		"balances": DashTypes.clone_flow(balances),
		"notes": notes.duplicate(true),
		"next_note_seq": _next_note_seq,
		"bombing_cuts_pct": bombing_cuts_pct.duplicate(true),
		"pending_retaliation_cuts_pct": pending_retaliation_cuts_pct.duplicate(true),
		"notes_issued_this_turn": notes_issued_this_turn,
		"rollover_count_this_period": rollover_count_this_period,
		"supplier_refusal_active": supplier_refusal_active,
		"regular_cash_available": regular_cash_available,
	}


func from_dict(data: Dictionary) -> void:
	balances = DashTypes.clone_flow(data.get("balances", {}))
	notes.clear()
	for n in data.get("notes", []):
		notes.append((n as Dictionary).duplicate(true))
	_next_note_seq = int(data.get("next_note_seq", 1))
	bombing_cuts_pct = (data.get("bombing_cuts_pct", {"pu": 0, "tu": 0}) as Dictionary).duplicate(true)
	pending_retaliation_cuts_pct = (data.get("pending_retaliation_cuts_pct", {"fuel": 0, "pu": 0}) as Dictionary).duplicate(true)
	notes_issued_this_turn = int(data.get("notes_issued_this_turn", 0))
	rollover_count_this_period = int(data.get("rollover_count_this_period", 0))
	supplier_refusal_active = bool(data.get("supplier_refusal_active", false))
	regular_cash_available = int(data.get("regular_cash_available", int(balances.get("budget", 0))))
