class_name DocGenerator
extends RefCounted

## Generates each turn's dossier: fixed 4 slots + floating 5th slot.
## Draws from 44 handwritten orders (scheduled by ym) + 28 templates with 4D anti-repeat
## (theater x season x flaw_type x inflation_tier, cooldown turns injected via RunContext.modifiers).

var _ctx: DashTypes.RunContext
var _rng: DeterministicRng
var _handwritten: Array[Dictionary] = []
var _templates: Array[Dictionary] = []
var _template_last_turn: Dictionary = {}
var _template_last_theater: Dictionary = {}
var _template_last_flaw: Dictionary = {}
var _issued_order_ids: Dictionary = {}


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


func generate_turn_docs(turn_index: int, inflation_pct: int) -> Array[Dictionary]:
	var ym: String = _ctx.calendar.get_ym(turn_index)
	var season: String = _ctx.calendar.get_season(turn_index)
	var docs: Array[Dictionary] = []
	var seq: int = 1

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
		docs.append(_wrap_handwritten(tut, turn_index, ym, seq))
		seq += 1

	for _i in range(frontline_needed):
		var tpl_f: Dictionary = _pick_template("frontline_supply", turn_index, season, inflation_pct, false)
		docs.append(_wrap_template(tpl_f, turn_index, ym, seq))
		seq += 1

	for _j in range(industry_needed):
		var tpl_i: Dictionary = _pick_template("industry_procurement", turn_index, season, inflation_pct, false)
		docs.append(_wrap_template(tpl_i, turn_index, ym, seq))
		seq += 1

	if not fixed_hw.is_empty():
		docs.append(_wrap_handwritten(fixed_hw, turn_index, ym, seq))
		seq += 1
	else:
		var tpl_d: Dictionary = _pick_template("faction_directive", turn_index, season, inflation_pct, false)
		docs.append(_wrap_template(tpl_d, turn_index, ym, seq))
		seq += 1

	# Floating 5th slot (~50% chance using deterministic doc sub-generator)
	var float_chance: int = _ctx.get_mod_int("floating_slot_chance_pct", 50)
	if _rng.next_range("doc", 0, 99) < float_chance:
		var cond_hw: Dictionary = _find_handwritten(ym, "conditional")
		if not cond_hw.is_empty():
			docs.append(_wrap_handwritten(cond_hw, turn_index, ym, seq))
		else:
			var tpl_float: Dictionary = _pick_template("civilian_project", turn_index, season, inflation_pct, true)
			docs.append(_wrap_template(tpl_float, turn_index, ym, seq))

	return docs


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
			# Require switching theater & flaw status on repeat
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


func _wrap_handwritten(hw: Dictionary, turn_index: int, ym: String, seq: int) -> Dictionary:
	return {
		"doc_id": "DOC-%s-%02d" % [ym.replace("-", ""), seq],
		"source_id": str(hw.get("order_id", "")),
		"source_kind": "handwritten",
		"turn_index": turn_index,
		"ym": ym,
		"doc_type": str(hw.get("doc_type", "faction_directive")),
		"faction_id": str(hw.get("faction_id", "okh")),
		"anchor_id": str(hw.get("anchor_id", "none")),
		"flaw_type": "none",
		"is_event_only": bool(hw.get("is_event_only", false)),
		"is_extreme_order": bool(hw.get("is_extreme_order", false)),
		"request": DashTypes.clone_flow(hw.get("request", {})),
		"text_key": str(hw.get("text_key", "")),
		"inspected": false,
	}


func _wrap_template(tpl: Dictionary, turn_index: int, ym: String, seq: int) -> Dictionary:
	return {
		"doc_id": "DOC-%s-%02d" % [ym.replace("-", ""), seq],
		"source_id": str(tpl.get("template_id", "")),
		"source_kind": "template",
		"turn_index": turn_index,
		"ym": ym,
		"doc_type": str(tpl.get("doc_type", "frontline_supply")),
		"faction_id": str(tpl.get("faction_id", "okh")),
		"anchor_id": str(tpl.get("anchor_id", "none")),
		"flaw_type": str(tpl.get("flaw_type", "none")),
		"is_event_only": false,
		"is_extreme_order": false,
		"request": DashTypes.clone_flow(tpl.get("request", {})),
		"text_key": str(tpl.get("text_key", "")),
		"inspected": false,
	}


func to_dict() -> Dictionary:
	return {
		"template_last_turn": _template_last_turn.duplicate(true),
		"template_last_theater": _template_last_theater.duplicate(true),
		"template_last_flaw": _template_last_flaw.duplicate(true),
		"issued_order_ids": _issued_order_ids.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	_template_last_turn = (data.get("template_last_turn", {}) as Dictionary).duplicate(true)
	_template_last_theater = (data.get("template_last_theater", {}) as Dictionary).duplicate(true)
	_template_last_flaw = (data.get("template_last_flaw", {}) as Dictionary).duplicate(true)
	_issued_order_ids = (data.get("issued_order_ids", {}) as Dictionary).duplicate(true)
