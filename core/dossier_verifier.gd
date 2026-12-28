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


func apply_coin_fallback(engine: TurnEngine, doc_index: int) -> Dictionary:
	if doc_index < 0 or doc_index >= engine.current_docs.size():
		return {"ok": false, "reason": "invalid_doc"}
	var doc: Dictionary = engine.current_docs[doc_index]
	if bool(doc.get("inspected", false)):
		stamps_unlocked[doc_index] = true
		return {
			"ok": true,
			"already_inspected": true,
			"clean_stamp": str(doc.get("flaw_type", "none")) == "none",
			"revealed_count": 0,
			"ap_remaining": engine.ap_remaining,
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

	var is_clean: bool = pairs.is_empty() and str(doc.get("flaw_type", "none")) == "none"
	if is_clean:
		clean_blue_stamped[doc_index] = true
	stamps_unlocked[doc_index] = true
	unverified_forced_flags[doc_index] = false

	return {
		"ok": true,
		"already_inspected": false,
		"clean_stamp": is_clean,
		"revealed_count": revealed,
		"flaw_type": str(core_res.get("flaw_type", "none")),
		"ap_remaining": int(core_res.get("ap_remaining", engine.ap_remaining)),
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
	"okh": {"zh_tw": "OKH 陸軍司令部", "zh_cn": "OKH 陆军司令部", "en": "OKH Army Command"},
	"luftwaffe_four_year": {"zh_tw": "空軍與四年計劃署", "zh_cn": "空军与四年计划署", "en": "Luftwaffe / Four-Year Plan"},
	"armaments": {"zh_tw": "軍備生產部", "zh_cn": "军备生产部", "en": "Ministry of Armaments"},
}

const INFLATION_TIER_LABELS: Dictionary = {
	"low": {"zh_tw": "平穩期（低通膨）", "zh_cn": "平稳期（低通胀）", "en": "Stable (Low Inflation)"},
	"mid": {"zh_tw": "壓力期（中通膨）", "zh_cn": "压力期（中通胀）", "en": "Strained (Mid Inflation)"},
	"high": {"zh_tw": "危機期（高通膨）", "zh_cn": "危机期（高通胀）", "en": "Crisis (High Inflation)"},
}

const FLAW_LABELS: Dictionary = {
	"none": {"zh_tw": "查無異常", "zh_cn": "查无异常", "en": "Clean"},
	"static_inflated": {"zh_tw": "靜止防區虛報", "zh_cn": "静止防区虚报", "en": "Static Front Overclaim"},
	"duplicate_claim": {"zh_tw": "重複請領", "zh_cn": "重复请领", "en": "Duplicate Claim"},
	"overdesign": {"zh_tw": "超額設計", "zh_cn": "超额设计", "en": "Overdesign"},
	"black_market": {"zh_tw": "黑市免審套利", "zh_cn": "黑市免审套利", "en": "Black-Market Waiver"},
}

const POOL_SHORT_LABELS: Dictionary = {
	"budget": {"zh_tw": "預算", "zh_cn": "预算", "en": "Budget"},
	"fuel": {"zh_tw": "燃油", "zh_cn": "燃油", "en": "Fuel"},
	"ammo": {"zh_tw": "彈藥", "zh_cn": "弹药", "en": "Ammo"},
	"pu": {"zh_tw": "產能", "zh_cn": "产能", "en": "Prod."},
	"tu": {"zh_tw": "運力", "zh_cn": "运力", "en": "Trans."},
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
	return _pick_lang(INFLATION_TIER_LABELS, tier_id, lang, "一般檔位" if lang != "en" else "Standard")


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
	return out


func get_inflated_doc_request(engine: TurnEngine, doc: Dictionary) -> Dictionary:
	var base_req: Dictionary = DashTypes.clone_flow(doc.get("request", {}))
	base_req["budget"] = engine.ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
	return base_req


func get_doc_field_display_map(engine: TurnEngine, doc: Dictionary, lang: String = "zh_tw") -> Dictionary:
	var req: Dictionary = get_inflated_doc_request(engine, doc)
	var b: int = int(req.get("budget", 0))
	var demand_str: String = format_demand_human(req, lang)
	var waive_req: bool = bool(doc.get("waive_audit_requested", false))
	var cash_only: bool = bool(doc.get("cash_only", false))
	var waive_str: String = ("申請免審（需特別核對）" if waive_req else "無免審戳記") if lang != "en" else ("Waiver Requested" if waive_req else "No Waiver Stamp")
	if lang == "zh_cn":
		waive_str = "申请免审（需特别核对）" if waive_req else "无免审戳记"
	var cash_tag: String = ("（僅限正規現金）" if lang == "zh_tw" else ("（仅限正规现金）" if lang == "zh_cn" else " (Cash Only)")) if cash_only else ""
	var unit_price_str: String = ("每批 %d 百萬馬克%s" % [b, cash_tag]) if lang != "en" else ("%d M-RM / batch%s" % [b, cash_tag])
	var sig_pending: String = "待蓋章歸檔" if lang == "zh_tw" else ("待盖章归档" if lang == "zh_cn" else "Pending Stamp")
	return {
		"main.doc_no": str(doc.get("doc_id", "")),
		"main.date": str(doc.get("ym", "")),
		"main.unit": get_faction_label(str(doc.get("faction_id", "")), lang),
		"main.station": get_theater_label(str(doc.get("theater", "east_center")), lang),
		"main.demand": demand_str,
		"main.unit_price": unit_price_str,
		"main.signature": sig_pending,
		"main.waive_stamp": waive_str,
	}


func format_attachment_field_display(_doc: Dictionary, field_spec: Dictionary, lang: String = "zh_tw") -> String:
	var raw_val: String = str(field_spec.get("display_val", ""))
	return localize_raw_tokens(raw_val, lang)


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
		var summary_str: String = "B:%d F:%d A:%d PU:%d TU:%d" % [
			int(cand["budget"]), int(cand["fuel"]), int(cand["ammo"]), int(cand["pu"]), int(cand["tu"])
		]
		out.append({
			"quota_pct": qv,
			"disabled": not gaps.is_empty(),
			"gap_text": " ".join(gaps),
			"summary_text": summary_str,
		})
	return out
