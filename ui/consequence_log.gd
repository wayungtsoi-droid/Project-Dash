class_name ConsequenceCallbackLog
extends RefCounted

## S3.7 Experience-Layer Delayed Consequence & Regret Callback Registry (core/ remains 100% frozen).
## Records every stamped disposition and brings it back 1-3 turns later as a factual report:
##   - Battle report / casualty names / survivor letter / crossed-out unit designation
##   - Explicit back-link: "第X回合你駁回/核減/放行了 <單位> 的申請（單號 <batch_code>）"
##   - Attached miniature stamped-slip snapshot metadata for visual thumbnail rendering
##   - Strictly NO preaching and NO moral score — facts only.

var entries: Array[Dictionary] = []
var delivered_history: Array[Dictionary] = []
var stricken_units: Dictionary = {}  # theater_key -> unit_name

const CASUALTY_ROSTER: Array[String] = [
	"下士 赫爾曼·貝克",
	"一等兵 瓦爾特·克勞斯",
	"軍醫中尉 漢斯·邁爾",
	"機槍手 弗里德里希·舒爾茨",
	"通訊兵 奧托·魏格納",
	"少尉 卡爾·霍夫曼",
]


func reset() -> void:
	entries.clear()
	delivered_history.clear()
	stricken_units.clear()


func register_disposition(
	turn_issued: int,
	doc_idx: int,
	batch_code: String,
	unit_name: String,
	theater_key: String,
	quota_pct: int,
	had_flaw: bool,
	is_clean_urgent: bool,
	disposition_label: String,
	stamp_color: Color,
	master_seed: int
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = master_seed * 41 + turn_issued * 109 + doc_idx * 19
	# Deterministic delay 1..3 turns (T1 doc 0 always returns on T2 for a guaranteed callback demo chain)
	var delay: int = 1 if (turn_issued == 1 and doc_idx == 0) else rng.randi_range(1, 3)
	var due_turn: int = turn_issued + delay

	var outcome_kind: String = "caught_reduce"
	if quota_pct == 0 and (not had_flaw or is_clean_urgent):
		outcome_kind = "wrong_reject"
	elif quota_pct == 100 and had_flaw:
		outcome_kind = "wrong_approve"
	elif quota_pct == 100 and not had_flaw:
		outcome_kind = "clean_approve"
	elif quota_pct == 0 and had_flaw:
		outcome_kind = "caught_reject"
	else:
		outcome_kind = "caught_reduce"

	var casualty_a: String = CASUALTY_ROSTER[rng.randi_range(0, CASUALTY_ROSTER.size() - 1)]
	var casualty_b: String = CASUALTY_ROSTER[(rng.randi_range(0, CASUALTY_ROSTER.size() - 1) + 1) % CASUALTY_ROSTER.size()]

	var record: Dictionary = {
		"turn_issued": turn_issued,
		"due_turn": due_turn,
		"batch_code": batch_code,
		"unit_name": unit_name,
		"theater": theater_key,
		"quota_pct": quota_pct,
		"had_flaw": had_flaw,
		"outcome_kind": outcome_kind,
		"disposition_label": disposition_label,
		"stamp_color": stamp_color,
		"casualties": [casualty_a, casualty_b],
		"delivered": false,
	}
	record["report"] = _build_factual_report(record)
	entries.append(record)
	return record


func collect_due_callbacks(current_turn: int) -> Array[Dictionary]:
	var due: Array[Dictionary] = []
	for e in entries:
		if not bool(e.get("delivered", false)) and int(e.get("due_turn", 999)) <= current_turn:
			e["delivered"] = true
			if str(e.get("outcome_kind", "")) == "wrong_reject":
				stricken_units[str(e.get("theater", ""))] = str(e.get("unit_name", ""))
			delivered_history.append(e)
			due.append(e)
	return due


func get_latest_delivered() -> Dictionary:
	if delivered_history.is_empty():
		return {}
	return delivered_history[delivered_history.size() - 1]


func is_theater_stricken(theater_key: String) -> bool:
	return stricken_units.has(theater_key)


func _build_factual_report(rec: Dictionary) -> Dictionary:
	var t: int = int(rec["turn_issued"])
	var bc: String = str(rec["batch_code"])
	var unit: String = str(rec["unit_name"])
	var kind: String = str(rec["outcome_kind"])
	var cas: Array = rec["casualties"] as Array
	var disp: String = str(rec["disposition_label"])

	var link_line: String = "第%d回合你「%s」了 %s 的申請（單號 %s）" % [t, disp, unit, bc]
	var header: String = "後勤回訪電報"
	var body: String = ""
	var unit_crossed_out: bool = false

	match kind:
		"wrong_reject":
			header = "戰損通報 · 單位番號劃除"
			body = "該單位未能如期獲得急需補給，夜襲後失去聯繫。陣亡通報列入：%s、%s。作戰地圖已劃除「%s」標記。" % [str(cas[0]), str(cas[1]), unit]
			unit_crossed_out = true
		"wrong_approve":
			header = "督察追責 · 物資流向異常"
			body = "該批物資被轉賣至黑市倉庫，現場查獲原封木箱。抽查處已影印單號 %s 留檔備查。" % bc
		"clean_approve":
			header = "倖存者來信 · 補給抵達"
			body = "「物資趕在天黑前卸完，傷兵喝到熱湯，陣地守住了。替弟兄們記住您簽的這張單子。」"
		"caught_reject":
			header = "憲兵回執 · 虛報攔截"
			body = "虛報單據已封存退回，相關軍需員停職待查；原部隊本週改以鄰近兵站代撥。"
		_:
			header = "前線回報 · 核減後續"
			body = "該單位僅收到核減後額度，夜間巡邏班次減半；虛報差額已攔截留存總庫。"

	return {
		"header": header,
		"link_line": link_line,
		"body": body,
		"unit_crossed_out": unit_crossed_out,
	}
