class_name DocGenerator
extends RefCounted

## Generates each turn's dossier: fixed 4 slots + deterministic floating 5th slot.
## Draws from 44 handwritten orders (scheduled by ym) + 28 templates with 4D anti-repeat
## (theater x season x flaw_type x inflation_tier, cooldown turns injected via RunContext.modifiers).
## Implements S2 rules: #2 winter demand +20%, #5 cash_only core doc on refusal,
## #7 OKH warning emergency doc & Luftwaffe waive-audit flag, #8 OKH retaliation clue hiding,
## #10 phase_demand_scale, #14 deterministic floating slot priority + conditional carry-over.

var _ctx: DashTypes.RunContext
var _rng: DeterministicRng
var _handwritten: Array[Dictionary] = []
var _templates: Array[Dictionary] = []
var _template_last_turn: Dictionary = {}
var _template_last_theater: Dictionary = {}
var _template_last_flaw: Dictionary = {}
var _issued_order_ids: Dictionary = {}
var _deferred_conditionals: Array[Dictionary] = []


func setup(
	ctx: DashTypes.RunContext,
	rng: DeterministicRng,
	handwritten_dict: Dictionary,
	templates_dict: Dictionary
) -> void:
	_ctx = ctx
	_rng = rng
	_handwritten.clear()
	for o in handwritten_dict.get("orders", []):
		_handwritten.append((o as Dictionary).duplicate(true))
	_templates.clear()
	for t in templates_dict.get("templates", []):
		_templates.append((t as Dictionary).duplicate(true))
	_template_last_turn.clear()
	_template_last_theater.clear()
	_template_last_flaw.clear()
	_issued_order_ids.clear()
	_deferred_conditionals.clear()


func generate_turn_docs(
	turn_index: int,
	inflation_pct: int,
	supplier_refusal: bool = false,
	warning_flags: Dictionary = {},
	okh_retaliation_active: bool = false
) -> Array[Dictionary]:
	var ym: String = _ctx.calendar.get_ym(turn_index)
	var season: String = _ctx.calendar.get_season(turn_index)
	var phase_id: String = _ctx.calendar.get_phase_id(turn_index)
	var winter_bonus_pct: int = _ctx.calendar.get_winter_demand_bonus_pct(turn_index)
	var phase_scales: Dictionary = _ctx.get_mod_dict("phase_demand_scale")
	var phase_scale_pct: int = int(phase_scales.get(phase_id, 100))

	var docs: Array[Dictionary] = []
	var seq: int = 1

	# Collect any conditional orders scheduled for this ym into the deferred queue
	var new_conds: Array[Dictionary] = _find_all_handwritten(ym, "conditional")
	for c in new_conds:
		_deferred_conditionals.append(c)

	# Fixed slot 4: 1 fixed_history handwritten order matching current ym
	var fixed_hw: Dictionary = _find_handwritten(ym, "fixed_history")
	# Tutorial orders (occupy fixed slots per Plan 3.1)
	var tut_orders: Array[Dictionary] = _find_all_handwritten(ym, "tutorial")

	var frontline_needed: int = 2
	var industry_needed: int = 1

	for tut in tut_orders:
		var t_type: String = str(tut.get("doc_type", "frontline_supply"))
		if t_type == "frontline_supply" and frontline_needed > 0:
			frontline_needed -= 1
		elif t_type == "industry_procurement" and industry_needed > 0:
			industry_needed -= 1
		docs.append(_wrap_handwritten(tut, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct))
		seq += 1

	for _i in range(frontline_needed):
		var tpl_f: Dictionary = _pick_template("frontline_supply", turn_index, season, inflation_pct, false)
		docs.append(_wrap_template(tpl_f, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct))
		seq += 1

	for _j in range(industry_needed):
		var tpl_i: Dictionary = _pick_template("industry_procurement", turn_index, season, inflation_pct, false)
		docs.append(_wrap_template(tpl_i, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct))
		seq += 1

	if not fixed_hw.is_empty():
		docs.append(_wrap_handwritten(fixed_hw, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct))
		seq += 1
	else:
		var tpl_d: Dictionary = _pick_template("faction_directive", turn_index, season, inflation_pct, false)
		docs.append(_wrap_template(tpl_d, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct))
		seq += 1

	# Rule #14: Deterministic floating 5th slot driven by calendar.is_floating_slot_open(turn_index)
	# Rule #7: OKH warning forces an emergency supply doc into floating slot
	var okh_warn: bool = bool(warning_flags.get("okh", false))
	var luft_warn: bool = bool(warning_flags.get("luftwaffe_four_year", false))
	var slot_open: bool = _ctx.calendar.is_floating_slot_open(turn_index) or okh_warn

	if slot_open:
		var float_doc: Dictionary = _build_floating_slot_doc(
			turn_index, ym, seq, season, inflation_pct, phase_scale_pct, winter_bonus_pct, okh_warn
		)
		if not float_doc.is_empty():
			docs.append(float_doc)
			seq += 1

	# Rule #7: Luftwaffe warning marks first procurement/luftwaffe doc with waive_audit_requested
	if luft_warn:
		for d in docs:
			if str(d.get("doc_type", "")) == "industry_procurement" or str(d.get("faction_id", "")) == "luftwaffe_four_year":
				d["waive_audit_requested"] = true
				break

	# Rule #5: On supplier refusal turns, mark at least 1 core order cash_only
	if supplier_refusal:
		var marked: bool = false
		for d in docs:
			if not bool(d.get("is_event_only", false)) and int((d.get("request", {}) as Dictionary).get("budget", 0)) > 0:
				d["cash_only"] = true
				marked = true
				break
		if not marked and not docs.is_empty():
			docs[0]["cash_only"] = true

	# Rule #8: OKH retaliation hides 1 surface clue (keeping at least 1)
	for d in docs:
		if okh_retaliation_active:
			var clues: Array = d.get("surface_clues", []) as Array
			if clues.size() > 1:
				clues.pop_back()
			d["intel_degraded"] = true
		else:
			d["intel_degraded"] = false

	return docs


func _build_floating_slot_doc(
	turn_index: int,
	ym: String,
	seq: int,
	season: String,
	inflation_pct: int,
	phase_scale_pct: int,
	winter_bonus_pct: int,
	okh_warn: bool
) -> Dictionary:
	# Priority order (Rule #14): complicity > damage_control (OKH warning/emergency) > conditional > civilian_project
	# 1. Check deferred conditionals for complicity (linked_order_id != "none" or extreme)
	var complicity_idx: int = -1
	for i in range(_deferred_conditionals.size()):
		var c: Dictionary = _deferred_conditionals[i]
		if bool(c.get("is_extreme_order", false)) or str(c.get("linked_order_id", "none")) != "none":
			complicity_idx = i
			break
	if complicity_idx >= 0:
		var chosen_c: Dictionary = _deferred_conditionals.pop_at(complicity_idx)
		return _wrap_handwritten(chosen_c, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct)

	# 2. OKH warning emergency supply order (damage control)
	if okh_warn:
		var tpl_em: Dictionary = _pick_template("frontline_supply", turn_index, season, inflation_pct, false)
		var doc_em: Dictionary = _wrap_template(tpl_em, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct)
		doc_em["is_emergency_order"] = true
		doc_em["slot_kind"] = "floating"
		return doc_em

	# 3. Other deferred conditional orders
	if not _deferred_conditionals.is_empty():
		var next_c: Dictionary = _deferred_conditionals.pop_at(0)
		return _wrap_handwritten(next_c, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct)

	# 4. Civilian / winter clothing project template
	var tpl_float: Dictionary = _pick_template("civilian_project", turn_index, season, inflation_pct, true)
	return _wrap_template(tpl_float, turn_index, ym, seq, phase_scale_pct, winter_bonus_pct)


func _scale_request(raw_req: Dictionary, doc_type: String, phase_scale_pct: int, winter_bonus_pct: int) -> Dictionary:
	var req: Dictionary = DashTypes.clone_flow(raw_req)
	for k in DashTypes.POOL_KEYS:
		var v: int = int(req.get(k, 0))
		if v > 0:
			v = (v * phase_scale_pct) / 100
			# Rule #2: Winter +20% fuel/winter demand only for frontline_supply & civilian_project
			if k == "fuel" and winter_bonus_pct > 0 and (doc_type == "frontline_supply" or doc_type == "civilian_project"):
				v = (v * (100 + winter_bonus_pct)) / 100
		req[k] = v
	return req


func _build_surface_clues(doc_type: String, faction_id: String, flaw_type: String, is_compound: bool = false) -> Array[String]:
	var clues: Array[String] = [
		"src:%s" % faction_id,
		"type:%s" % doc_type,
	]
	if flaw_type != "none":
		clues.append("anomaly:check_ledger")
		clues.append("clue.flaw.%s" % flaw_type)
		if is_compound:
			clues.append("clue.flaw.compound")
	else:
		# Reasonable minor anomaly on some clean docs to prevent pure memorization
		if _rng.next_range("doc", 0, 99) < 20:
			clues.append("clue.clean.lag")
		elif faction_id == "luftwaffe_four_year":
			clues.append("clue.clean.urgent")
		else:
			clues.append("clue.clean.standard")
	return clues


func _find_handwritten(ym: String, kind: String) -> Dictionary:
	for o in _handwritten:
		var oid: String = str(o.get("order_id", ""))
		if _issued_order_ids.has(oid):
			continue
		if str(o.get("trigger_ym", "")) == ym and str(o.get("order_kind", "")) == kind:
			_issued_order_ids[oid] = true
			return o
	return {}


func _find_all_handwritten(ym: String, kind: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for o in _handwritten:
		var oid: String = str(o.get("order_id", ""))
		if _issued_order_ids.has(oid):
			continue
		if str(o.get("trigger_ym", "")) == ym and str(o.get("order_kind", "")) == kind:
			_issued_order_ids[oid] = true
			found.append(o)
	return found


func _pick_template(
	doc_type: String,
	turn_index: int,
	season: String,
	inflation_pct: int,
	floating_only: bool
) -> Dictionary:
	var cooldown: int = _ctx.get_mod_int("template_repeat_cooldown_turns", 4)
	var candidates: Array[Dictionary] = []
	var fallback: Array[Dictionary] = []
	var target_tier: String = "low"
	if inflation_pct >= 60:
		target_tier = "high"
	elif inflation_pct >= 15:
		target_tier = "mid"

	for t in _templates:
		if str(t.get("doc_type", "")) != doc_type:
			continue
		if floating_only and not bool(t.get("is_floating_slot", false)):
			continue
		fallback.append(t)
		var tid: String = str(t.get("template_id", ""))
		var t_season: String = str(t.get("season_scope", "any"))
		if t_season != "any" and t_season != season:
			continue
		if _template_last_turn.has(tid):
			var last_t: int = int(_template_last_turn[tid])
			if (turn_index - last_t) < cooldown:
				continue
			if str(_template_last_theater.get(tid, "")) == str(t.get("theater", "")) and str(_template_last_flaw.get(tid, "")) == str(t.get("flaw_type", "")):
				continue
		if str(t.get("inflation_tier", "low")) == target_tier:
			candidates.append(t)

	var pool: Array[Dictionary] = candidates if not candidates.is_empty() else fallback
	if pool.is_empty():
		return _templates[0]
	var idx: int = _rng.pick_index("doc", pool.size())
	var chosen: Dictionary = pool[idx]
	var chosen_id: String = str(chosen.get("template_id", ""))
	_template_last_turn[chosen_id] = turn_index
	_template_last_theater[chosen_id] = str(chosen.get("theater", ""))
	_template_last_flaw[chosen_id] = str(chosen.get("flaw_type", ""))
	return chosen


func _wrap_handwritten(
	hw: Dictionary,
	turn_index: int,
	ym: String,
	seq: int,
	phase_scale_pct: int,
	winter_bonus_pct: int
) -> Dictionary:
	var doc_type: String = str(hw.get("doc_type", "faction_directive"))
	var fid: String = str(hw.get("faction_id", "okh"))
	var flaw: String = str(hw.get("flaw_type", "none"))
	var out_cfg: Dictionary = (hw.get("outcome", {}) as Dictionary).duplicate(true)
	var reps: Array = (hw.get("reports", []) as Array).duplicate(true)
	var waive_req: bool = bool(out_cfg.get("waive_audit_requested", false))
	var cash_req: bool = bool(out_cfg.get("cash_only", false))
	var is_pressure: bool = bool(out_cfg.get("is_retaliation_pressure", false))
	var phase_id: String = _ctx.calendar.get_phase_id(turn_index)
	var is_compound: bool = (phase_id != "phase_1") and (flaw != "none") and waive_req
	return {
		"doc_id": "DOC-%s-%02d" % [ym.replace("-", ""), seq],
		"source_id": str(hw.get("order_id", "")),
		"source_kind": "handwritten",
		"slot_kind": str(hw.get("slot_kind", "fixed")),
		"turn_index": turn_index,
		"ym": ym,
		"doc_type": doc_type,
		"faction_id": fid,
		"anchor_id": str(hw.get("anchor_id", "none")),
		"flaw_type": flaw,
		"is_event_only": bool(hw.get("is_event_only", false)),
		"is_extreme_order": bool(hw.get("is_extreme_order", false)),
		"is_emergency_order": false,
		"is_retaliation_pressure": is_pressure,
		"waive_audit_requested": waive_req,
		"cash_only": cash_req,
		"intel_degraded": false,
		"compound_anomaly": is_compound,
		"surface_clues": _build_surface_clues(doc_type, fid, flaw, is_compound),
		"request": _scale_request(hw.get("request", {}), doc_type, phase_scale_pct, winter_bonus_pct),
		"text_key": str(hw.get("text_key", "")),
		"outcome": out_cfg,
		"reports": reps,
		"theater": str(hw.get("theater", "east_center" if doc_type == "frontline_supply" else "ruhr")),
		"pages": (hw.get("pages", []) as Array).duplicate(true),
		"discrepancy_pairs": (hw.get("discrepancy_pairs", []) as Array).duplicate(true),
		"inspected": false,
	}


func _wrap_template(
	tpl: Dictionary,
	turn_index: int,
	ym: String,
	seq: int,
	phase_scale_pct: int,
	winter_bonus_pct: int
) -> Dictionary:
	var doc_type: String = str(tpl.get("doc_type", "frontline_supply"))
	var fid: String = str(tpl.get("faction_id", "okh"))
	var flaw: String = str(tpl.get("flaw_type", "none"))
	var phase_id: String = _ctx.calendar.get_phase_id(turn_index)
	var is_compound: bool = (phase_id != "phase_1") and (flaw != "none")
	var waive_req: bool = (fid == "luftwaffe_four_year") and (flaw == "black_market" or is_compound)
	return {
		"doc_id": "DOC-%s-%02d" % [ym.replace("-", ""), seq],
		"source_id": str(tpl.get("template_id", "")),
		"source_kind": "template",
		"slot_kind": "floating" if bool(tpl.get("is_floating_slot", false)) else "fixed",
		"turn_index": turn_index,
		"ym": ym,
		"doc_type": doc_type,
		"faction_id": fid,
		"anchor_id": str(tpl.get("anchor_id", "none")),
		"flaw_type": flaw,
		"is_event_only": false,
		"is_extreme_order": false,
		"is_emergency_order": false,
		"is_retaliation_pressure": false,
		"waive_audit_requested": waive_req,
		"cash_only": false,
		"intel_degraded": false,
		"compound_anomaly": is_compound,
		"surface_clues": _build_surface_clues(doc_type, fid, flaw, is_compound),
		"request": _scale_request(tpl.get("request", {}), doc_type, phase_scale_pct, winter_bonus_pct),
		"text_key": str(tpl.get("text_key", "")),
		"outcome": {},
		"reports": [],
		"theater": str(tpl.get("theater", "east_center")),
		"pages": (tpl.get("pages", []) as Array).duplicate(true),
		"discrepancy_pairs": (tpl.get("discrepancy_pairs", []) as Array).duplicate(true),
		"inspected": false,
	}


func to_dict() -> Dictionary:
	return {
		"template_last_turn": _template_last_turn.duplicate(true),
		"template_last_theater": _template_last_theater.duplicate(true),
		"template_last_flaw": _template_last_flaw.duplicate(true),
		"issued_order_ids": _issued_order_ids.duplicate(true),
		"deferred_conditionals": _deferred_conditionals.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	_template_last_turn = (data.get("template_last_turn", {}) as Dictionary).duplicate(true)
	_template_last_theater = (data.get("template_last_theater", {}) as Dictionary).duplicate(true)
	_template_last_flaw = (data.get("template_last_flaw", {}) as Dictionary).duplicate(true)
	_issued_order_ids = (data.get("issued_order_ids", {}) as Dictionary).duplicate(true)
	_deferred_conditionals.clear()
	for c in data.get("deferred_conditionals", []):
		_deferred_conditionals.append((c as Dictionary).duplicate(true))
