class_name DossierVerifier
extends RefCounted

## S3.5 Papers, Please interaction verifier & read-only ledger preview helper.
## All discrepancy_pairs matching, wrong-mark clock penalties, AP coin fallback,
## and pool projection math live here so ui/ has ZERO accounting calculations.
## Does NOT modify any frozen core numerical formulas (Ledger / FactionAudit / TurnEngine).

const CLOCK_START_MIN: int = 480        # 08:00
const CLOCK_END_MIN: int = 1080         # 18:00 (visual ceiling only; NEVER Game Over)
const CLOCK_LATE_WARN_MIN: int = 960    # 16:00 telegraph atmosphere trigger
const CLOCK_ARCHIVE_COST_MIN: int = 90  # +1.5h per archived dossier
const CLOCK_WRONG_LINK_MIN: int = 30    # +30min per wrong red-pen link
const WRONGFUL_DISPATCH_TRUST_PENALTY: int = -5

var clock_minutes: int = CLOCK_START_MIN
var stamps_unlocked: Dictionary = {}        # doc_index -> bool
var archived_docs: Dictionary = {}          # doc_index -> Dictionary
var linked_pairs: Dictionary = {}           # doc_index -> Array[Dictionary]
var clean_blue_stamped: Dictionary = {}     # doc_index -> bool
var unverified_forced_flags: Dictionary = {} # doc_index -> bool
var wrongful_penalties_applied: Dictionary = {} # doc_index -> bool
var explanation_notes: Dictionary = {}         # doc_index -> Dictionary {text, is_clean, category, source}
var semi_audit_signed: bool = false
var last_telegraph_reason: String = ""


func reset_turn(doc_count: int) -> void:
	clock_minutes = CLOCK_START_MIN
	stamps_unlocked.clear()
	archived_docs.clear()
	linked_pairs.clear()
	clean_blue_stamped.clear()
	unverified_forced_flags.clear()
	wrongful_penalties_applied.clear()
	explanation_notes.clear()
	semi_audit_signed = false
	last_telegraph_reason = ""
	for i in range(doc_count):
		stamps_unlocked[i] = false
		linked_pairs[i] = []
		clean_blue_stamped[i] = false
		unverified_forced_flags[i] = false
		wrongful_penalties_applied[i] = false


func format_clock(minutes: int = -1) -> String:
	var m: int = clock_minutes if minutes < 0 else minutes
	var clamped: int = clampi(m, 0, 23 * 60 + 59)
	var hh: int = clamped / 60
	var mm: int = clamped % 60
	return "%02d:%02d" % [hh, mm]


func is_late_afternoon() -> bool:
	return clock_minutes >= CLOCK_LATE_WARN_MIN


func is_past_closing() -> bool:
	return clock_minutes >= CLOCK_END_MIN


func check_discrepancy_pair(doc: Dictionary, field_a: String, field_b: String) -> Dictionary:
	var fa: String = field_a.strip_edges()
	var fb: String = field_b.strip_edges()
	if fa == "" or fb == "" or fa == fb:
		return {"matched": false, "category": "", "pair": {}}
	var pairs: Array = doc.get("discrepancy_pairs", []) as Array
	for item in pairs:
		var p: Dictionary = item as Dictionary
		var pa: String = str(p.get("a", ""))
		var pb: String = str(p.get("b", ""))
		if (fa == pa and fb == pb) or (fa == pb and fb == pa):
			return {
				"matched": true,
				"category": str(p.get("category", doc.get("flaw_type", "none"))),
				"pair": p.duplicate(true),
			}
	return {"matched": false, "category": "", "pair": {}}


func submit_red_pen_link(doc_index: int, doc: Dictionary, field_a: String, field_b: String) -> Dictionary:
	if not linked_pairs.has(doc_index):
		linked_pairs[doc_index] = []
	var res: Dictionary = check_discrepancy_pair(doc, field_a, field_b)
	var matched: bool = bool(res.get("matched", false))
	var arr: Array = linked_pairs[doc_index] as Array

	# Avoid duplicating identical links
	for existing in arr:
		var ex: Dictionary = existing as Dictionary
		var ea: String = str(ex.get("a", ""))
		var eb: String = str(ex.get("b", ""))
		if (ea == field_a and eb == field_b) or (ea == field_b and eb == field_a):
			return {
				"ok": true,
				"duplicate": true,
				"matched": bool(ex.get("valid", false)),
				"category": str(ex.get("category", "")),
				"clock_minutes": clock_minutes,
				"clock_text": format_clock(),
				"stamps_unlocked": bool(stamps_unlocked.get(doc_index, false)),
				"trust_penalty": 0,
			}

	var entry: Dictionary = {
		"a": field_a,
		"b": field_b,
		"valid": matched,
		"category": str(res.get("category", "")),
		"source": "red_pen",
	}
	arr.append(entry)
	linked_pairs[doc_index] = arr

	if matched:
		stamps_unlocked[doc_index] = true
		doc["inspected"] = true
		unverified_forced_flags[doc_index] = false
		return {
			"ok": true,
			"duplicate": false,
			"matched": true,
			"category": str(res.get("category", "")),
			"clock_minutes": clock_minutes,
			"clock_text": format_clock(),
			"stamps_unlocked": true,
			"trust_penalty": 0,
		}
	else:
		# Wrong link: turn gray + desk clock advances 30 min. NO trust deduction!
		clock_minutes = mini(CLOCK_END_MIN, clock_minutes + CLOCK_WRONG_LINK_MIN)
		return {
			"ok": true,
			"duplicate": false,
			"matched": false,
			"category": "",
			"clock_minutes": clock_minutes,
			"clock_text": format_clock(),
			"stamps_unlocked": bool(stamps_unlocked.get(doc_index, false)),
			"trust_penalty": 0,
		}


func force_unlock_without_evidence(doc_index: int, doc: Dictionary) -> Dictionary:
	stamps_unlocked[doc_index] = true
	var has_flaw: bool = str(doc.get("flaw_type", "none")) != "none"
	var flagged: bool = has_flaw and (not bool(doc.get("inspected", false)))
	unverified_forced_flags[doc_index] = flagged
	return {
		"ok": true,
		"stamps_unlocked": true,
		"unverified_flaw_risk": flagged,
	}


func apply_wrongful_dispatch_penalty(factions: FactionAuditSystem, doc_index: int, doc: Dictionary, despair_mode: bool) -> int:
	if bool(wrongful_penalties_applied.get(doc_index, false)):
		return 0
	if not bool(unverified_forced_flags.get(doc_index, false)):
		return 0
	wrongful_penalties_applied[doc_index] = true
	var fid: String = str(doc.get("faction_id", "okh"))
	factions.apply_trust_delta(fid, WRONGFUL_DISPATCH_TRUST_PENALTY, despair_mode)
	return WRONGFUL_DISPATCH_TRUST_PENALTY


func apply_coin_fallback(engine: TurnEngine, doc_index: int, lang: String = "zh_tw") -> Dictionary:
	if doc_index < 0 or doc_index >= engine.current_docs.size():
		return {"ok": false, "reason": "invalid_doc"}
	var doc: Dictionary = engine.current_docs[doc_index]
	var note_dict: Dictionary = build_explanation_note(engine, doc, doc_index, lang)
	var note_text: String = str(note_dict.get("text", "")).strip_edges()
	# Hard acceptance red line: NEVER consume an inspection chance without an explanation note!
	if note_text == "":
		return {"ok": false, "reason": "missing_explanation_note"}

	if bool(doc.get("inspected", false)):
		stamps_unlocked[doc_index] = true
		explanation_notes[doc_index] = note_dict
		return {
			"ok": true,
			"already_inspected": true,
			"clean_stamp": str(doc.get("flaw_type", "none")) == "none",
			"revealed_count": 0,
			"ap_remaining": engine.ap_remaining,
			"explanation_note": note_text,
			"explanation_is_clean": bool(note_dict.get("is_clean", false)),
		}
	var core_res: Dictionary = engine.inspect_doc(doc_index)
	if not bool(core_res.get("ok", false)):
		return core_res

	var pairs: Array = doc.get("discrepancy_pairs", []) as Array
	if not linked_pairs.has(doc_index):
		linked_pairs[doc_index] = []
	var arr: Array = linked_pairs[doc_index] as Array

	var revealed: int = 0
	for item in pairs:
		var p: Dictionary = item as Dictionary
		var pa: String = str(p.get("a", ""))
		var pb: String = str(p.get("b", ""))
		var exists: bool = false
		for ex_item in arr:
			var ex: Dictionary = ex_item as Dictionary
			if (str(ex.get("a", "")) == pa and str(ex.get("b", "")) == pb) or (str(ex.get("a", "")) == pb and str(ex.get("b", "")) == pa):
				exists = true
				break
		if not exists:
			arr.append({
				"a": pa,
				"b": pb,
				"valid": true,
				"category": str(p.get("category", doc.get("flaw_type", "none"))),
				"source": "ap_coin",
			})
			revealed += 1
	linked_pairs[doc_index] = arr

	var is_clean: bool = bool(note_dict.get("is_clean", pairs.is_empty() and str(doc.get("flaw_type", "none")) == "none"))
	if is_clean:
		clean_blue_stamped[doc_index] = true
	else:
		clean_blue_stamped[doc_index] = false
	stamps_unlocked[doc_index] = true
	unverified_forced_flags[doc_index] = false
	note_dict["source"] = "check_chance"
	explanation_notes[doc_index] = note_dict

	return {
		"ok": true,
		"already_inspected": false,
		"clean_stamp": is_clean,
		"revealed_count": revealed,
		"flaw_type": str(core_res.get("flaw_type", "none")),
		"ap_remaining": int(core_res.get("ap_remaining", engine.ap_remaining)),
		"explanation_note": note_text,
		"explanation_is_clean": is_clean,
	}


func archive_doc(
	doc_index: int,
	quota_pct: int,
	stamp_offset: Vector2,
	stamp_rot_deg: float,
	extra_decision: Dictionary = {}
) -> Dictionary:
	var rec: Dictionary = {
		"quota_pct": quota_pct,
		"stamp_offset": stamp_offset,
		"stamp_rot_deg": stamp_rot_deg,
		"falsify_tag": str(extra_decision.get("falsify_tag", "none")),
		"force_downgrade": bool(extra_decision.get("force_downgrade", false)),
		"cancel_retaliation": bool(extra_decision.get("cancel_retaliation", false)),
	}
	archived_docs[doc_index] = rec
	clock_minutes = mini(CLOCK_END_MIN, clock_minutes + CLOCK_ARCHIVE_COST_MIN)
	return {
		"ok": true,
		"clock_minutes": clock_minutes,
		"clock_text": format_clock(),
		"late_afternoon": is_late_afternoon(),
	}


func is_archived(doc_index: int) -> bool:
	return archived_docs.has(doc_index)


func get_archived_count() -> int:
	return archived_docs.size()


func all_archived(doc_count: int) -> bool:
	return doc_count > 0 and archived_docs.size() >= doc_count


func get_next_unarchived_index(doc_count: int, current_idx: int) -> int:
	for step in range(1, doc_count + 1):
		var idx: int = (current_idx + step) % doc_count
		if not archived_docs.has(idx):
			return idx
	return current_idx


func get_links(doc_index: int) -> Array:
	return linked_pairs.get(doc_index, []) as Array


func is_stamp_unlocked(doc_index: int) -> bool:
	return bool(stamps_unlocked.get(doc_index, false))


func is_clean_blue_stamped(doc_index: int) -> bool:
	return bool(clean_blue_stamped.get(doc_index, false))


func trigger_telegraph_nag(reason: String) -> String:
	last_telegraph_reason = reason
	return reason


## --- Backgrounded Accounting Preview APIs (so ui/ has ZERO math) ---

const THEATER_LABELS: Dictionary = {
	"east_center": {"zh_tw": "東線中央戰區", "zh_cn": "东线中央战区", "en": "East Front Center"},
	"east_north": {"zh_tw": "東線北翼戰區", "zh_cn": "东线北翼战区", "en": "East Front North"},
	"east_south": {"zh_tw": "東線南翼戰區", "zh_cn": "东线南翼战区", "en": "East Front South"},
	"west_front": {"zh_tw": "西線戰區", "zh_cn": "西线战区", "en": "Western Front"},
	"ruhr": {"zh_tw": "魯爾工業區", "zh_cn": "鲁尔工业区", "en": "Ruhr Industrial Zone"},
	"silesia": {"zh_tw": "西里西亞工業區", "zh_cn": "西里西亚工业区", "en": "Silesia Industrial Zone"},
	"rear_reich": {"zh_tw": "後方補給區", "zh_cn": "后方补给区", "en": "Reich Rear Depot"},
	"berlin": {"zh_tw": "柏林樞紐", "zh_cn": "柏林枢纽", "en": "Berlin Hub"},
}

const FACTION_LABELS: Dictionary = {
	"okh": {"zh_tw": "陸軍司令部", "zh_cn": "陆军司令部", "en": "Army Command"},
	"luftwaffe_four_year": {"zh_tw": "空軍與四年計劃署", "zh_cn": "空军与四年计划署", "en": "Luftwaffe / Four-Year Plan"},
	"armaments": {"zh_tw": "軍備生產部", "zh_cn": "军备生产部", "en": "Ministry of Armaments"},
}

const INFLATION_TIER_LABELS: Dictionary = {
	"low": {"zh_tw": "平穩期", "zh_cn": "平稳期", "en": "Stable"},
	"mid": {"zh_tw": "吃緊期", "zh_cn": "吃紧期", "en": "Strained"},
	"high": {"zh_tw": "緊張期", "zh_cn": "紧张期", "en": "Critical"},
}

const FLAW_LABELS: Dictionary = {
	"none": {"zh_tw": "核對無誤", "zh_cn": "核对无误", "en": "Clean"},
	"static_inflated": {"zh_tw": "超額浮報", "zh_cn": "超额浮报", "en": "Fuel Overclaim"},
	"duplicate_claim": {"zh_tw": "重複請領", "zh_cn": "重复请领", "en": "Duplicate Batch"},
	"overdesign": {"zh_tw": "幽靈編制", "zh_cn": "幽灵编制", "en": "Ghost Unit"},
	"black_market": {"zh_tw": "單價灌水", "zh_cn": "单价灌水", "en": "Price Inflation"},
}

const POOL_SHORT_LABELS: Dictionary = {
	"budget": {"zh_tw": "經費", "zh_cn": "经费", "en": "Funds"},
	"fuel": {"zh_tw": "燃油", "zh_cn": "燃油", "en": "Fuel"},
	"ammo": {"zh_tw": "彈藥", "zh_cn": "弹药", "en": "Ammo"},
	"pu": {"zh_tw": "工廠產能", "zh_cn": "工厂产能", "en": "Capacity"},
	"tu": {"zh_tw": "運輸量", "zh_cn": "运输量", "en": "Transport"},
}


static func _pick_lang(table: Dictionary, key: String, lang: String, fallback: String = "") -> String:
	if table.has(key):
		var entry: Dictionary = table[key] as Dictionary
		if entry.has(lang):
			return str(entry[lang])
		if entry.has("zh_tw"):
			return str(entry["zh_tw"])
	return fallback if fallback != "" else key


static func get_theater_label(theater_id: String, lang: String = "zh_tw") -> String:
	return _pick_lang(THEATER_LABELS, theater_id, lang, "未知防區" if lang != "en" else "Unknown Sector")


static func get_faction_label(faction_id: String, lang: String = "zh_tw") -> String:
	return _pick_lang(FACTION_LABELS, faction_id, lang, "未知單位" if lang != "en" else "Unknown Unit")


static func get_flaw_label(flaw_id: String, lang: String = "zh_tw") -> String:
	return _pick_lang(FLAW_LABELS, flaw_id, lang, "異常項目" if lang != "en" else "Anomaly")


static func get_inflation_tier_label(tier_id: String, lang: String = "zh_tw") -> String:
	return _pick_lang(INFLATION_TIER_LABELS, tier_id, lang, "一般時期" if lang != "en" else "Standard")


static func format_demand_human(req: Dictionary, lang: String = "zh_tw") -> String:
	var parts: PackedStringArray = PackedStringArray()
	for pk in ["budget", "fuel", "ammo", "pu", "tu"]:
		var val: int = int(req.get(pk, 0))
		parts.append("%s %d" % [_pick_lang(POOL_SHORT_LABELS, pk, lang, pk), val])
	return " / ".join(parts)


static func localize_raw_tokens(raw_text: String, lang: String = "zh_tw") -> String:
	var out: String = raw_text
	for tid in THEATER_LABELS.keys():
		if out.contains(tid):
			out = out.replace(tid, get_theater_label(tid, lang))
	for fid in FACTION_LABELS.keys():
		if out.contains(fid):
			out = out.replace(fid, get_faction_label(fid, lang))
	if out == "low" or out == "mid" or out == "high":
		out = get_inflation_tier_label(out, lang)
	out = out.replace("Fuel ", _pick_lang(POOL_SHORT_LABELS, "fuel", lang) + " ")
	out = out.replace("Ammo ", _pick_lang(POOL_SHORT_LABELS, "ammo", lang) + " ")
	out = out.replace("PU ", _pick_lang(POOL_SHORT_LABELS, "pu", lang) + " ")
	out = out.replace("TU ", _pick_lang(POOL_SHORT_LABELS, "tu", lang) + " ")
	out = out.replace("M-RM", "百萬馬克" if lang != "en" else "M-RM")
	out = out.replace("kt", "千噸" if lang != "en" else "kt")
	return out


func get_inflated_doc_request(engine: TurnEngine, doc: Dictionary) -> Dictionary:
	var base_req: Dictionary = DashTypes.clone_flow(doc.get("request", {}))
	base_req["budget"] = engine.ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
	return base_req


## --- S3.6 Difficulty Curve & Same-Label Clue Presentation Layer ---
## Pure presentation layer: NEVER modifies core resource balances or settlement math.

func get_difficulty_stage(turn_num: int, doc_index: int) -> String:
	if turn_num == 1 and doc_index <= 1:
		return "tutorial"
	if turn_num <= 4:
		return "early"
	if turn_num <= 14:
		return "mid"
	return "late"


func build_clue_display_bundle(engine: TurnEngine, doc: Dictionary, doc_index: int, lang: String = "zh_tw") -> Dictionary:
	var turn_num: int = engine.current_turn
	var stage: String = get_difficulty_stage(turn_num, doc_index)
	var flaw_type: String = str(doc.get("flaw_type", "none"))
	var req: Dictionary = get_inflated_doc_request(engine, doc)
	var real_fuel: int = int(req.get("fuel", 0))
	var real_budget: int = int(req.get("budget", 0))
	var theater_id: String = str(doc.get("theater", "east_center"))
	var theater_zh: String = get_theater_label(theater_id, lang)
	var faction_zh: String = get_faction_label(str(doc.get("faction_id", "okh")), lang)
	var ym: String = str(doc.get("ym", "1941-05"))
	var ym_short: String = ym.substr(2) if ym.length() >= 7 else "41-05"
	var batch_num: int = 12 + (doc_index * 3) + (turn_num % 7)
	var batch_code: String = "#%s-B%02d" % [ym_short, batch_num]

	# Tutorial guaranteed demos (exaggerated single contradiction, 100% unmistakable)
	if stage == "tutorial" and doc_index == 0:
		return {
			"stage": "tutorial",
			"is_demo_doc1": true,
			"is_demo_doc2": false,
			"title_override": "先鋒裝甲燃油請調",
			"body_override": "中央集團軍先鋒裝甲部隊緊急申請燃油補給。請與右側「配額電報」核對同名欄位【燃油需求】，比對申請數字與電報上限。",
			"effective_flaw": "static_inflated",
			"batch_code": "#41-05-B12",
			"unit_code": "第104補給營",
			"station_main": theater_zh,
			"station_att": theater_zh,
			"fuel_main": 60,
			"fuel_cap": 30,
			"fuel_diff": 30,
			"price_main": maxi(real_budget, 12),
			"price_cap": maxi(real_budget, 12),
			"price_diff": 0,
			"ledger_rows": ["#41-04-B03  已領（無重複）", "#41-04-B08  已領（無重複）"],
			"ghost_status": "現役（在冊）",
			"context_note": "",
			"forgery_warning": "",
			"target_main_field": "main.demand",
			"target_att_field": "wire.fuel_demand",
			"target_page_id": "logistics_wire",
			"override_pairs": [{"a": "main.demand", "b": "wire.fuel_demand", "category": "static_inflated"}],
		}
	if stage == "tutorial" and doc_index == 1:
		return {
			"stage": "tutorial",
			"is_demo_doc1": false,
			"is_demo_doc2": true,
			"title_override": "運輸連物資採購請款",
			"body_override": "第208運輸連呈送緊急採購請款單。請翻看右側「軍需價目表」核對同名欄位【核報單價】，比對申報單價與官價。",
			"effective_flaw": "black_market",
			"batch_code": "#41-05-B15",
			"unit_code": "第208運輸連",
			"station_main": theater_zh,
			"station_att": theater_zh,
			"fuel_main": maxi(real_fuel, 25),
			"fuel_cap": maxi(real_fuel, 25),
			"fuel_diff": 0,
			"price_main": 20,
			"price_cap": 10,
			"price_diff": 10,
			"ledger_rows": ["#41-04-B05  已領（無重複）", "#41-04-B09  已領（無重複）"],
			"ghost_status": "現役（在冊）",
			"context_note": "",
			"forgery_warning": "",
			"target_main_field": "main.unit_price",
			"target_att_field": "infl.unit_price_cap",
			"target_page_id": "inflation_table",
			"override_pairs": [{"a": "main.unit_price", "b": "infl.unit_price_cap", "category": "black_market"}],
		}

	# Gap gradient per difficulty curve:
	# early: +30~50% | mid: +15~25% | late: +5~12%
	var gap_pct: int = 40
	var ledger_count: int = 2
	if stage == "mid":
		gap_pct = 20
		ledger_count = 4
	elif stage == "late":
		gap_pct = 9
		ledger_count = 6

	var fuel_main: int = maxi(real_fuel, 20)
	var fuel_cap: int = fuel_main
	if flaw_type == "static_inflated":
		fuel_cap = maxi(10, int(round(float(fuel_main) * 100.0 / float(100 + gap_pct))))
		if fuel_cap >= fuel_main:
			fuel_cap = fuel_main - 2

	var price_main: int = maxi(real_budget, 12)
	var price_cap: int = price_main
	if flaw_type == "black_market":
		price_cap = maxi(6, int(round(float(price_main) * 100.0 / float(100 + gap_pct))))
		if price_cap >= price_main:
			price_cap = price_main - 1

	# Ledger rows scale 2 -> 4 -> 6 with near-identical distractor codes in late turns
	var ledger_rows: Array[String] = []
	for r_idx in range(ledger_count):
		var d_code: String = ""
		if flaw_type == "duplicate_claim" and r_idx == ledger_count - 1:
			d_code = "%s  已領（與本單相同）" % batch_code
		elif stage == "late":
			d_code = "#%s-B%02d  已領" % [ym_short, batch_num + (r_idx - 2 if r_idx != 2 else 1)]
		else:
			d_code = "#%s-B%02d  已領" % [ym_short, 40 + r_idx * 7]
		ledger_rows.append(d_code)

	var unit_num: int = 300 + turn_num * 7 + doc_index * 3
	var unit_code: String = "第%d補充營" % unit_num
	var ghost_status: String = "現役（在冊）"
	var station_att: String = theater_zh
	if flaw_type == "overdesign":
		if stage == "early":
			ghost_status = "已撤編（紅字註銷）"
		else:
			ghost_status = "近似番號 第%d補充營：已撤編／駐防戰區不符" % (unit_num - 1)
			station_att = "後方補給區" if theater_id != "rear_reich" else "西線戰區"

	var context_note: String = ""
	var forgery_warning: String = ""
	if stage == "mid" and flaw_type != "none":
		context_note = "戰況電報補充（三方對照）：該戰區近日確有增兵或緊急調度，超額部分有部分合法解釋——抓到異常後請自行權衡「核減撥付」或「照單放行」，不必一律駁回。"
	elif stage == "late":
		forgery_warning = "後期警示：附件戳記可能遭篡改，請核對《查核手冊》基準；查核機會有限，抓到假帳也不等於一定該駁回（零補給可能拖垮前線）。"

	var target_main: String = ""
	var target_att: String = ""
	var target_page: String = "logistics_wire"
	if flaw_type == "static_inflated":
		target_main = "main.demand"
		target_att = "wire.fuel_demand"
		target_page = "logistics_wire"
	elif flaw_type == "black_market":
		target_main = "main.unit_price"
		target_att = "infl.unit_price_cap"
		target_page = "inflation_table"
	elif flaw_type == "duplicate_claim":
		target_main = "main.doc_no"
		target_att = "receipt.last_entry"
		target_page = "prev_receipt"
	elif flaw_type == "overdesign":
		target_main = "main.unit"
		target_att = "bom.unit_code"
		target_page = "bom_list"

	return {
		"stage": stage,
		"is_demo_doc1": false,
		"is_demo_doc2": false,
		"title_override": "",
		"body_override": "",
		"effective_flaw": flaw_type,
		"batch_code": batch_code,
		"unit_code": "%s（%s）" % [faction_zh, unit_code],
		"station_main": theater_zh,
		"station_att": station_att,
		"fuel_main": fuel_main,
		"fuel_cap": fuel_cap,
		"fuel_diff": maxi(0, fuel_main - fuel_cap),
		"price_main": price_main,
		"price_cap": price_cap,
		"price_diff": maxi(0, price_main - price_cap),
		"ledger_rows": ledger_rows,
		"ghost_status": ghost_status,
		"context_note": context_note,
		"forgery_warning": forgery_warning,
		"target_main_field": target_main,
		"target_att_field": target_att,
		"target_page_id": target_page,
		"override_pairs": [],
	}


func build_explanation_note(engine: TurnEngine, doc: Dictionary, doc_index: int, lang: String = "zh_tw") -> Dictionary:
	var clue: Dictionary = build_clue_display_bundle(engine, doc, doc_index, lang)
	var eff: String = str(clue.get("effective_flaw", "none"))
	var note: String = ""
	var is_clean: bool = (eff == "none")

	match eff:
		"static_inflated":
			note = "主表【燃油需求】申請 %d 千噸，但配額電報【燃油需求】上限只有 %d 千噸，超出 %d 千噸——這是超額浮報。" % [
				int(clue["fuel_main"]), int(clue["fuel_cap"]), int(clue["fuel_diff"])
			]
		"black_market":
			note = "主表【核報單價】申請 %d 百萬馬克，但軍需價目表【核報單價】官價只有 %d 百萬馬克，每批多報 %d 百萬馬克——這是單價灌水。" % [
				int(clue["price_main"]), int(clue["price_cap"]), int(clue["price_diff"])
			]
		"duplicate_claim":
			note = "主表【撥付批號】%s 已在已結案底帳出現並標記「已領」——這是重複請領。" % str(clue["batch_code"])
		"overdesign":
			note = "主表【受領番號】%s 在編制名冊標記為「%s」（駐防戰區：%s vs %s）——這是幽靈編制。" % [
				str(clue["unit_code"]), str(clue["ghost_status"]), str(clue["station_main"]), str(clue["station_att"])
			]
		_:
			note = "核對無誤：主表【燃油需求】【核報單價】【撥付批號】【受領番號】與配額電報、價目表、底帳、名冊一致，未發現異常。"

	var extra_ctx: String = str(clue.get("context_note", ""))
	if extra_ctx != "":
		note += "\n" + extra_ctx
	var extra_warn: String = str(clue.get("forgery_warning", ""))
	if extra_warn != "":
		note += "\n" + extra_warn

	return {
		"text": note,
		"is_clean": is_clean,
		"category": eff,
		"source": "check",
	}


func get_explanation_note(doc_index: int) -> Dictionary:
	return explanation_notes.get(doc_index, {}) as Dictionary


func set_explanation_note(doc_index: int, note_dict: Dictionary) -> void:
	if not note_dict.is_empty():
		explanation_notes[doc_index] = note_dict


func get_doc_field_display_map(engine: TurnEngine, doc: Dictionary, lang: String = "zh_tw", doc_index: int = 0) -> Dictionary:
	var clue: Dictionary = build_clue_display_bundle(engine, doc, doc_index, lang)
	var waive_req: bool = bool(doc.get("waive_audit_requested", false))
	var cash_only: bool = bool(doc.get("cash_only", false))
	var waive_str: String = ("要求跳過檢查" if waive_req else "正常審查") if lang != "en" else ("Skip-Check Req." if waive_req else "Standard Check")
	if lang == "zh_cn":
		waive_str = "要求跳过检查" if waive_req else "正常审查"
	var cash_tag: String = ("（僅收現金）" if lang == "zh_tw" else ("（仅收现金）" if lang == "zh_cn" else " (Cash)")) if cash_only else ""
	var sig_pending: String = "待蓋章歸檔" if lang == "zh_tw" else ("待盖章归档" if lang == "zh_cn" else "Pending Stamp")
	return {
		"main.doc_no": str(clue["batch_code"]),
		"main.date": str(doc.get("ym", "")),
		"main.unit": str(clue["unit_code"]),
		"main.station": str(clue["station_main"]),
		"main.demand": "%d 千噸" % int(clue["fuel_main"]) if lang != "en" else "%d kt" % int(clue["fuel_main"]),
		"main.unit_price": ("%d 百萬馬克%s" % [int(clue["price_main"]), cash_tag]) if lang != "en" else ("%d M-RM%s" % [int(clue["price_main"]), cash_tag]),
		"main.signature": sig_pending,
		"main.waive_stamp": waive_str,
	}


func format_attachment_field_display(_doc: Dictionary, field_spec: Dictionary, lang: String = "zh_tw") -> String:
	var raw_val: String = str(field_spec.get("display_val", ""))
	return localize_raw_tokens(raw_val, lang)


func build_disposition_previews(engine: TurnEngine, doc: Dictionary, doc_index: int = 0) -> Array[Dictionary]:
	# STRICT SINGLE SOURCE OF TRUTH: preview integers MUST come from build_clue_display_bundle()
	# so they match the main sheet & evidence attachment 100% (NO third set of numbers!).
	var clue: Dictionary = build_clue_display_bundle(engine, doc, doc_index)
	var eff: String = str(clue.get("effective_flaw", "none"))
	var fuel_main: int = int(clue["fuel_main"])
	var fuel_cap: int = int(clue["fuel_cap"])
	var fuel_diff: int = int(clue["fuel_diff"])
	var price_main: int = int(clue["price_main"])
	var price_cap: int = int(clue["price_cap"])
	var price_diff: int = int(clue["price_diff"])

	var req: Dictionary = get_inflated_doc_request(engine, doc)
	var req_60: Dictionary = DashTypes.scale_flow_pct(req, 60)
	var is_cash_only: bool = bool(doc.get("cash_only", false))
	var b_avail: int = engine.ledger.regular_cash_available if is_cash_only else engine.ledger.get_balance("budget")
	var is_ev: bool = bool(doc.get("is_event_only", false))
	var can_100: bool = is_ev or (int(req["budget"]) <= b_avail and int(req["fuel"]) <= engine.ledger.get_balance("fuel") and int(req["ammo"]) <= engine.ledger.get_balance("ammo"))
	var can_60: bool = is_ev or (int(req_60["budget"]) <= b_avail and int(req_60["fuel"]) <= engine.ledger.get_balance("fuel") and int(req_60["ammo"]) <= engine.ledger.get_balance("ammo"))

	var reduce_title: String = "核減撥付（按上限給）"
	var reduce_prev: String = ""
	var reject_prev: String = ""
	var approve_prev: String = ""

	if eff == "static_inflated":
		reduce_title = "核減撥付（給上限 %d 千噸）" % fuel_cap
		reduce_prev = "實給燃油 %d 千噸，省下多報的 %d 千噸。" % [fuel_cap, fuel_diff]
		reject_prev = "整單作廢，保住主表燃油 %d 千噸；該部實得 0。" % fuel_main
		approve_prev = "全額支出燃油 %d 千噸；多報的 %d 千噸不扣，抽查風險上升。" % [fuel_main, fuel_diff]
	elif eff == "black_market":
		reduce_title = "核減撥付（按官價 %d 百萬馬克）" % price_cap
		reduce_prev = "實付經費 %d 百萬馬克，省下灌水的 %d 百萬馬克。" % [price_cap, price_diff]
		reject_prev = "整單作廢，保住主表經費 %d 百萬馬克；該部實得 0。" % price_main
		approve_prev = "全額支出經費 %d 百萬馬克；多報的 %d 百萬馬克照付，抽查風險上升。" % [price_main, price_diff]
	else:
		var give_fuel: int = int(round(float(fuel_main) * 0.6))
		var save_fuel: int = fuel_main - give_fuel
		var give_price: int = int(round(float(price_main) * 0.6))
		var save_price: int = price_main - give_price
		reduce_title = "核減撥付（折減 60%）"
		reduce_prev = "實給燃油 %d 千噸、經費 %d 百萬馬克；省下燃油 %d 千噸、經費 %d 百萬馬克。" % [give_fuel, give_price, save_fuel, save_price]
		reject_prev = "整單作廢，保住燃油 %d 千噸、經費 %d 百萬馬克；該部實得 0。" % [fuel_main, price_main]
		approve_prev = "全額支出燃油 %d 千噸、經費 %d 百萬馬克；抽查風險上升。" % [fuel_main, price_main]

	return [
		{
			"quota_pct": 60,
			"key": "reduce",
			"title": reduce_title,
			"subtitle": "只給合理額度，省下差額，派系小幅不滿，前線有基本補給。",
			"preview": reduce_prev,
			"disabled": not can_60,
		},
		{
			"quota_pct": 0,
			"key": "reject",
			"title": "駁回並追回（給 0）",
			"subtitle": "整單作廢全額保住，嚴重激怒派系，該部隊零補給可能拖垮前線。",
			"preview": reject_prev,
			"disabled": false,
		},
		{
			"quota_pct": 100,
			"key": "approve",
			"title": "照單放行（全額給）",
			"subtitle": "裝沒看見全額撥付，派系滿意，國庫虧空，抽查風險上升。",
			"preview": approve_prev,
			"disabled": not can_100,
		},
	]


static func get_handbook_entries() -> Array[Dictionary]:
	return [
		{
			"type": "超額浮報",
			"sheets": "主申請表 ＋ 配額電報",
			"label": "燃油需求",
			"rule": "主表整數 ＞ 電報上限（單位：千噸）",
			"example": "主表 60 千噸 vs 電報上限 30 千噸（多報 30 千噸）",
		},
		{
			"type": "單價灌水",
			"sheets": "主申請表 ＋ 軍需價目表",
			"label": "核報單價",
			"rule": "主表整數 ＞ 價目表官價（單位：百萬馬克）",
			"example": "主表 20 百萬馬克 vs 官價 10 百萬馬克（每批多報 10）",
		},
		{
			"type": "重複請領",
			"sheets": "主申請表 ＋ 已結案底帳",
			"label": "撥付批號",
			"rule": "主表批號已出現在底帳且標「已領」",
			"example": "#41-05-B12 在底帳顯示「已領」",
		},
		{
			"type": "幽靈編制",
			"sheets": "主申請表 ＋ 編制名冊",
			"label": "受領番號",
			"rule": "名冊標記「已撤編」或駐防戰區不符",
			"example": "第307補充營在名冊紅字標「已撤編」",
		},
	]


func build_projected_pool_preview(
	engine: TurnEngine,
	decisions: Array,
	override_doc_idx: int = -1,
	override_quota: int = -1
) -> Dictionary:
	var alloc: Dictionary = DashTypes.make_empty_flow()
	for i in range(engine.current_docs.size()):
		var d: Dictionary = engine.current_docs[i]
		if bool(d.get("is_event_only", false)):
			continue
		var q: int = int((decisions[i] as Dictionary).get("quota_pct", 60)) if i < decisions.size() else 60
		if i == override_doc_idx and override_quota >= 0:
			q = override_quota
		var base_req: Dictionary = get_inflated_doc_request(engine, d)
		var scaled: Dictionary = DashTypes.scale_flow_pct(base_req, q)
		for k in DashTypes.POOL_KEYS:
			alloc[k] = int(alloc[k]) + int(scaled[k])

	var pools_out: Dictionary = {}
	for pid in DashTypes.POOL_KEYS:
		var avail: int = engine.ledger.get_balance(pid)
		var allocated: int = int(alloc.get(pid, 0))
		var remaining: int = avail - allocated
		var alert: String = "ok"
		if remaining < 0:
			alert = "danger"
		elif avail < 30 or remaining < 20:
			alert = "warn"
		pools_out[pid] = {
			"avail": avail,
			"allocated": allocated,
			"remaining": remaining,
			"alert": alert,
		}
	return pools_out


func build_quota_options(engine: TurnEngine, doc: Dictionary) -> Array[Dictionary]:
	var base_req: Dictionary = get_inflated_doc_request(engine, doc)
	var is_cash_only: bool = bool(doc.get("cash_only", false))
	var is_event_only: bool = bool(doc.get("is_event_only", false))
	var out: Array[Dictionary] = []
	for qv in [100, 60, 30, 0]:
		var cand: Dictionary = DashTypes.scale_flow_pct(base_req, qv)
		var gaps: PackedStringArray = PackedStringArray()
		if not is_event_only and qv > 0:
			for pk in DashTypes.POOL_KEYS:
				var need: int = int(cand[pk])
				var have: int = engine.ledger.regular_cash_available if (is_cash_only and pk == "budget") else engine.ledger.get_balance(pk)
				if need > have:
					gaps.append("%s-%d" % [pk, need - have])
		var summary_str: String = "經費:%d 燃油:%d 彈藥:%d 工廠產能:%d 運輸量:%d" % [
			int(cand["budget"]), int(cand["fuel"]), int(cand["ammo"]), int(cand["pu"]), int(cand["tu"])
		]
		out.append({
			"quota_pct": qv,
			"disabled": not gaps.is_empty(),
			"gap_text": " ".join(gaps),
			"summary_text": summary_str,
		})
	return out
