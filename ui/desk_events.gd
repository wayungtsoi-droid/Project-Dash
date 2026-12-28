class_name DeskEventsController
extends RefCounted

## Experience-layer event controller for S3.7:
##   - Loads data/presenters.json (4 archetypes x 3-stage trilingual lines, telegram templates, phone events, bribe items)
##   - Deterministic RNG seeded from campaign master_seed + turn + doc_idx
##   - Brass mechanical streak counter & unlocked paper commendation badges (3/5/8)
##   - apply_delta() adapter strictly calling existing public core APIs (core/ remains 100% frozen)

const ARCHETYPE_IDS: Array[String] = ["quartermaster", "wounded_rep", "factory_mgr", "faction_liaison"]

var data: Dictionary = {}
var streak: int = 0
var best_streak: int = 0
var unlocked_badges: Array[String] = []
var phone_triggered_turn: int = -1
var bribe_offered_keys: Dictionary = {}  # "turn:doc_idx" -> bool
var _rng := RandomNumberGenerator.new()


func load_data(path: String = "res://data/presenters.json") -> void:
	data = DashTypes.load_json_dict(path)


func _seed_for(engine: TurnEngine, salt: int) -> void:
	var base: int = engine.ctx.master_seed if (engine != null and engine.ctx != null) else 42
	var t: int = engine.current_turn if engine != null else 1
	_rng.seed = base * 31 + t * 97 + salt * 13


func get_presenter_id(engine: TurnEngine, doc_idx: int) -> String:
	if engine != null and engine.current_turn == 1:
		if doc_idx == 0:
			return "quartermaster"
		if doc_idx == 1:
			return "factory_mgr"
		if doc_idx == 2:
			return "wounded_rep"
	_seed_for(engine, doc_idx + 17)
	return ARCHETYPE_IDS[_rng.randi_range(0, ARCHETYPE_IDS.size() - 1)]


func get_archetype(presenter_id: String) -> Dictionary:
	var archs: Dictionary = data.get("archetypes", {}) as Dictionary
	if archs.has(presenter_id):
		return archs[presenter_id] as Dictionary
	return archs.get("quartermaster", {}) as Dictionary


func get_presenter_label(presenter_id: String, lang: String) -> String:
	var arch: Dictionary = get_archetype(presenter_id)
	return _pick_lang(arch.get("label", {}) as Dictionary, lang, presenter_id)


func get_presenter_pitch(presenter_id: String) -> float:
	var arch: Dictionary = get_archetype(presenter_id)
	return float(arch.get("pitch", 1.0))


func get_presenter_line(presenter_id: String, stage: String, lang: String) -> String:
	var arch: Dictionary = get_archetype(presenter_id)
	var lines: Dictionary = arch.get("lines", {}) as Dictionary
	return _pick_lang(lines.get(stage, {}) as Dictionary, lang, "")


func build_accusation_tag(category: String, clue: Dictionary, lang: String) -> Dictionary:
	var base_label: String = DossierVerifier.get_flaw_label(category, lang)
	var replacement: String = ""
	var tag: String = base_label
	match category:
		"overdesign":
			var req_f: int = int(clue.get("fuel_req", 0))
			var cap_f: int = int(clue.get("fuel_cap", 0))
			if req_f > cap_f and cap_f > 0:
				tag = "%s +%d" % [base_label, req_f - cap_f]
				replacement = "→ %d" % cap_f
		"static_inflated", "black_market":
			var req_p: int = int(clue.get("price_req", 0))
			var cap_p: int = int(clue.get("price_cap", 0))
			if req_p > cap_p and cap_p > 0:
				var pct: int = int(round(float(req_p - cap_p) * 100.0 / float(cap_p)))
				tag = "%s +%d%%" % [base_label, pct]
				replacement = "→ %d" % cap_p
		"duplicate_claim":
			tag = "%s" % base_label
			replacement = "→ 0"
		"ghost_unit":
			tag = "%s" % base_label
			replacement = "→ 駁回"
	return {"tag": tag, "replacement": replacement}


func record_accuracy(accurate: bool) -> Dictionary:
	var new_badge: String = ""
	if accurate:
		streak += 1
		if streak > best_streak:
			best_streak = streak
		var badge_map: Dictionary = {
			3: "零誤差算盤",
			5: "模範螺絲釘",
			8: "帝國鐵面審計官",
		}
		if badge_map.has(streak):
			var bname: String = str(badge_map[streak])
			if not unlocked_badges.has(bname):
				unlocked_badges.append(bname)
				new_badge = bname
	else:
		streak = 0
	return {"streak": streak, "new_badge": new_badge}


func build_telegram(key: String, engine: TurnEngine, lang: String, doc_idx: int = 0) -> String:
	var tpls: Dictionary = data.get("telegram_templates", {}) as Dictionary
	if not tpls.has(key):
		return ""
	var entry: Variant = tpls[key]
	var txt: String = ""
	if typeof(entry) == TYPE_ARRAY:
		var arr: Array = entry as Array
		if arr.is_empty():
			return ""
		_seed_for(engine, doc_idx + 101)
		txt = _pick_lang(arr[_rng.randi_range(0, arr.size() - 1)] as Dictionary, lang, "")
	elif typeof(entry) == TYPE_DICTIONARY:
		txt = _pick_lang(entry as Dictionary, lang, "")
	if txt.contains("%d"):
		var unit_num: int = 4 + ((engine.current_turn * 3 + doc_idx * 2) % 15) if engine != null else 9
		txt = txt % unit_num
	return txt


func build_deputy_comment(engine: TurnEngine, lang: String) -> String:
	var arr: Array = data.get("deputy_comments", []) as Array
	if arr.is_empty():
		return ""
	_seed_for(engine, 211)
	return _pick_lang(arr[_rng.randi_range(0, arr.size() - 1)] as Dictionary, lang, "")


func should_trigger_phone(engine: TurnEngine, archived_count: int) -> bool:
	if engine == null or archived_count != 1:
		return false
	if phone_triggered_turn == engine.current_turn:
		return false
	# 70% deterministic chance after completing the 1st order of each turn
	_seed_for(engine, 307)
	return _rng.randi_range(1, 100) <= 70


func pick_phone_event(engine: TurnEngine) -> Dictionary:
	var evs: Array = data.get("phone_events", []) as Array
	if evs.is_empty():
		return {}
	phone_triggered_turn = engine.current_turn if engine != null else -1
	_seed_for(engine, 409)
	return (evs[_rng.randi_range(0, evs.size() - 1)] as Dictionary).duplicate(true)


func should_offer_bribe(engine: TurnEngine, doc_idx: int, has_flaw: bool) -> bool:
	if engine == null or not has_flaw:
		return false
	var key: String = "%d:%d" % [engine.current_turn, doc_idx]
	if bribe_offered_keys.has(key):
		return false
	# Guarantee on T1 doc 1 so players reliably encounter bribery early; 55% otherwise
	if engine.current_turn == 1 and doc_idx == 1:
		bribe_offered_keys[key] = true
		return true
	_seed_for(engine, doc_idx + 503)
	var hit: bool = _rng.randi_range(1, 100) <= 55
	bribe_offered_keys[key] = true
	return hit


func pick_bribe_item(engine: TurnEngine, doc_idx: int) -> Dictionary:
	var items: Array = data.get("bribe_items", []) as Array
	if items.is_empty():
		return {}
	_seed_for(engine, doc_idx + 607)
	return (items[_rng.randi_range(0, items.size() - 1)] as Dictionary).duplicate(true)


func apply_delta(engine: TurnEngine, delta: Dictionary) -> void:
	## Strictly delegates to existing public core APIs; NEVER modifies core/ or duplicates ledger math.
	if engine == null or engine.factions == null:
		return
	var despair: bool = engine.ctx.calendar.is_despair_mode(engine.current_turn)
	var trust_map: Dictionary = delta.get("trust", {}) as Dictionary
	for fid in trust_map.keys():
		var dv: int = int(trust_map[fid])
		if dv != 0:
			engine.factions.apply_trust_delta(str(fid), dv, despair)
	var dev_pct: int = int(delta.get("deviation_pct", 0))
	if dev_pct > 0:
		engine.factions.add_extra_deviation_pct(dev_pct)
	if bool(delta.get("add_commendation", false)):
		engine.factions.add_commendation()
	var bm_fid: String = str(delta.get("add_blackmail", ""))
	if bm_fid != "":
		engine.factions.add_blackmail(bm_fid)


func _pick_lang(entry: Dictionary, lang: String, fallback: String) -> String:
	if entry.has(lang):
		return str(entry[lang])
	if entry.has("zh_tw"):
		return str(entry["zh_tw"])
	return fallback
