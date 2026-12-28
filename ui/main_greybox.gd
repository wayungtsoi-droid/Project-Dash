extends Control

## Project-Dash S2-B Greybox 3-Column UI (1920x1080 native Control, zero art/audio plugins).
## Top bar: 72px | Left: 480px | Center: 920px | Right: 520px
## Full playable loop:
##   Morning Briefing (Audit Trail left-right comparison) -> Financing/Notes -> AP Inspect
##   -> 4-tier Dual-Coded Stamping -> Contextual Actions -> Lock & Settle -> Periodic Audit -> Ending.
## Strictly NO score/grade at ending, NO anchor HP bars.

const SimScript := preload("res://core/headless_sim.gd")

const COL_BG := Color(0.11, 0.12, 0.13)
const COL_PANEL := Color(0.16, 0.17, 0.19)
const COL_PANEL_ALT := Color(0.20, 0.21, 0.24)
const COL_PAPER := Color(0.93, 0.90, 0.83)
const COL_PAPER_TEXT := Color(0.10, 0.10, 0.10)
const COL_TEXT := Color(0.92, 0.92, 0.90)
const COL_MUTED := Color(0.68, 0.70, 0.72)
const COL_ACCENT := Color(0.24, 0.45, 0.62)
const COL_WARN := Color(0.85, 0.65, 0.18)
const COL_DANGER := Color(0.76, 0.25, 0.22)
const COL_OK := Color(0.26, 0.62, 0.36)

const POOL_LABELS: Dictionary = {
	"budget": "預算 (M-RM)",
	"fuel": "燃油 (kt)",
	"ammo": "彈藥 (kt)",
	"pu": "產能 (PU)",
	"tu": "運力 (TU)",
}

const FACTION_LABELS: Dictionary = {
	"okh": "OKH 陸軍",
	"luftwaffe_four_year": "空軍 / 四年計劃",
	"armaments": "軍備部",
}

const SEASON_LABELS: Dictionary = {
	"early_summer": "早夏",
	"mid_summer": "盛夏",
	"autumn_mud": "秋泥 (-25%運力)",
	"early_winter": "初冬 (-15%運力 / +20%燃油)",
	"deep_winter": "隆冬 (-15%運力 / +20%燃油)",
	"spring_mud": "春泥 (-25%運力)",
}

const ANCHOR_LABELS: Dictionary = {
	"lt_east_front": "東線中尉",
	"chief_engineer_ruhr": "魯爾總工程師",
	"rail_station_master": "鐵路站長",
	"deputy_auditor": "副審計官",
	"power_plant_director": "電廠廠長",
	"protagonist_dossier": "本人檔案",
}

const ANCHOR_STATE_ZH: Dictionary = {
	"stable": "穩定",
	"strained": "承壓",
	"critical": "危殆",
	"lost": "崩潰鎖定",
	"survived": "倖存脫離",
}

const DOC_TYPE_ZH: Dictionary = {
	"frontline_supply": "前線補給",
	"industry_procurement": "工業採購",
	"civilian_project": "民生冬衣",
	"faction_directive": "派系指令",
}

const ENDING_ZH: Dictionary = {
	"completed_campaign": "撐過 1945 年 4 月（完成戰役）",
	"audit_arrest": "遭審計局逮捕",
	"frontline_collapse": "東線後勤全面崩潰",
	"faction_purge_okh": "遭 OKH 陸軍清洗",
	"faction_purge_luftwaffe_four_year": "遭空軍/四年計劃清洗",
	"faction_purge_armaments": "遭軍備部清洗",
}

var _bundle: Dictionary = {}
var _strings: Dictionary = {}
var _lang: String = "zh_tw"
var _engine: TurnEngine = null
var _save_mgr := SaveManager.new()
var _turn_start_data: Dictionary = {}
var _last_settlement: Dictionary = {}
var _decisions: Array[Dictionary] = []
var _selected_doc_idx: int = 0
var _hover_quota: int = -1
var _ui_mode: String = "briefing"  # briefing | audit | audit_result | ending
var _compare_doc_id: String = ""
var _seed_counter: int = 100001
var _status_msg: String = ""

# Node refs
var _top_turn_lbl: Label
var _top_season_lbl: Label
var _top_bomb_lbl: Label
var _top_ap_lbl: Label
var _top_audit_lbl: Label
var _btn_new: Button
var _btn_save: Button
var _btn_load: Button

var _pool_header_lbl: Label
var _ledger_rows: Dictionary = {}  # pool_id -> Label
var _note_header_lbl: Label
var _note_info_lbl: Label
var _issue_note_btn: Button
var _log_header_lbl: Label
var _hub_labels: Array[Label] = []
var _logistics_lbl: Label
var _hub_lights: Array[ColorRect] = []

var _center_root: VBoxContainer
var _doc_tabs_bar: HBoxContainer
var _paper_panel: PanelContainer
var _briefing_panel: PanelContainer
var _compare_panel: PanelContainer
var _compare_hdr_lbl: Label
var _compare_close_btn: Button
var _compare_left_lbl: Label
var _compare_right_lbl: Label
var _ending_panel: PanelContainer

var _faction_header_lbl: Label
var _faction_bars: Dictionary = {}  # fid -> {bar, lbl, badge, tick_lbl, umb_btn}
var _dev_chip_lbl: Label
var _evidence_tabs: TabContainer
var _ev_audit_list: VBoxContainer
var _ev_notes_lbl: Label
var _ev_anchors_lbl: Label
var _ev_sys_lbl: Label
var _toast_lbl: Label


func _ready() -> void:
	_bundle = SimScript.load_default_bundle()
	var s_dict: Dictionary = DashTypes.load_json_dict("res://data/json/ui_strings.json")
	_strings = s_dict.get("strings", {}) as Dictionary
	_build_shell()
	_start_new_campaign(_seed_counter)


func _tr(key: String, fallback: String = "") -> String:
	if _strings.has(key):
		var entry: Dictionary = _strings[key] as Dictionary
		if entry.has(_lang):
			return str(entry[_lang])
		if entry.has("zh_tw"):
			return str(entry["zh_tw"])
	return fallback if fallback != "" else key


func set_language(lang_code: String) -> void:
	if not ["zh_tw", "zh_cn", "en"].has(lang_code):
		return
	_lang = lang_code
	if _btn_new != null:
		_btn_new.text = _tr("ui.btn.new_game")
		_btn_save.text = _tr("ui.btn.save")
		_btn_load.text = _tr("ui.btn.load")
		_pool_header_lbl.text = _tr("ui.pool.header")
		_note_header_lbl.text = _tr("ui.note.header")
		_issue_note_btn.text = _tr("ui.btn.issue_note")
		_log_header_lbl.text = _tr("ui.log.header")
		_compare_hdr_lbl.text = _tr("ui.cmp.header")
		_compare_close_btn.text = _tr("ui.btn.close_compare")
		_faction_header_lbl.text = _tr("ui.faction.header")
		var hub_keys: Array[String] = ["ui.log.ruhr", "ui.log.berlin", "ui.log.north", "ui.log.center", "ui.log.south"]
		for i in range(mini(_hub_labels.size(), hub_keys.size())):
			_hub_labels[i].text = _tr(hub_keys[i])
		for fid in DashTypes.FACTION_KEYS:
			if _faction_bars.has(fid):
				var fi: Dictionary = _faction_bars[fid]
				(fi["lbl"] as Label).text = _tr("ui.faction.%s" % fid)
				(fi["tick_lbl"] as Label).text = _tr("ui.faction.scale")
				(fi["umb_btn"] as Button).text = _tr("ui.btn.umbrella")
		_evidence_tabs.set_tab_title(0, _tr("ui.tab.audit"))
		_evidence_tabs.set_tab_title(1, _tr("ui.tab.notes"))
		_evidence_tabs.set_tab_title(2, _tr("ui.tab.anchors"))
		_evidence_tabs.set_tab_title(3, _tr("ui.tab.system"))
		_refresh_all()


func _make_style(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, pad: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _mk_label(txt: String, sz: int = 15, col: Color = COL_TEXT, autowrap: bool = false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	if autowrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _build_shell() -> void:
	var bg := ColorRect.new()
	bg.color = COL_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var outer := VBoxContainer.new()
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)

	# 1. Top status bar (72px)
	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 72)
	top_bar.add_theme_stylebox_override("panel", _make_style(Color(0.09, 0.10, 0.11), Color(0.28, 0.30, 0.33), 1, 10))
	outer.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 18)
	top_bar.add_child(top_h)

	_top_turn_lbl = _mk_label("T1 · 1941-05", 20, COL_TEXT)
	_top_season_lbl = _mk_label("早夏", 16, COL_WARN)
	_top_bomb_lbl = _mk_label("轟炸: 無", 15, COL_MUTED)
	_top_ap_lbl = _mk_label("AP: 2/2", 18, COL_OK)
	_top_audit_lbl = _mk_label("距審計: 2 回合", 16, COL_TEXT)

	top_h.add_child(_top_turn_lbl)
	top_h.add_child(_top_season_lbl)
	top_h.add_child(_top_bomb_lbl)
	top_h.add_child(_top_ap_lbl)
	top_h.add_child(_top_audit_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(spacer)

	var lang_hb := HBoxContainer.new()
	lang_hb.add_theme_constant_override("separation", 4)
	var btn_tw := Button.new()
	btn_tw.text = _tr("ui.lang.zh_tw")
	btn_tw.add_theme_font_size_override("font_size", 14)
	btn_tw.pressed.connect(func(): set_language("zh_tw"))
	var btn_cn := Button.new()
	btn_cn.text = _tr("ui.lang.zh_cn")
	btn_cn.add_theme_font_size_override("font_size", 14)
	btn_cn.pressed.connect(func(): set_language("zh_cn"))
	var btn_en := Button.new()
	btn_en.text = _tr("ui.lang.en")
	btn_en.add_theme_font_size_override("font_size", 14)
	btn_en.pressed.connect(func(): set_language("en"))
	lang_hb.add_child(btn_tw)
	lang_hb.add_child(btn_cn)
	lang_hb.add_child(btn_en)
	top_h.add_child(lang_hb)

	_btn_new = Button.new()
	_btn_new.text = _tr("ui.btn.new_game")
	_btn_new.add_theme_font_size_override("font_size", 14)
	_btn_new.pressed.connect(func():
		_seed_counter += 1
		_start_new_campaign(_seed_counter)
	)
	top_h.add_child(_btn_new)

	_btn_save = Button.new()
	_btn_save.text = _tr("ui.btn.save")
	_btn_save.add_theme_font_size_override("font_size", 14)
	_btn_save.pressed.connect(_on_save_clicked)
	top_h.add_child(_btn_save)

	_btn_load = Button.new()
	_btn_load.text = _tr("ui.btn.load")
	_btn_load.add_theme_font_size_override("font_size", 14)
	_btn_load.pressed.connect(_on_load_clicked)
	top_h.add_child(_btn_load)

	# 2. Main 3-column body (480 / 920 / 520 ratio via stretch_ratio)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	outer.add_child(body)

	# LEFT COLUMN (480px weight)
	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 480.0
	left.add_theme_stylebox_override("panel", _make_style(COL_PANEL, Color(0.26, 0.28, 0.31), 1, 10))
	body.add_child(left)
	_build_left_column(left)

	# CENTER COLUMN (920px weight)
	var center := PanelContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_stretch_ratio = 920.0
	center.add_theme_stylebox_override("panel", _make_style(Color(0.14, 0.15, 0.17), Color(0.28, 0.30, 0.33), 1, 10))
	body.add_child(center)
	_build_center_column(center)

	# RIGHT COLUMN (520px weight)
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 520.0
	right.add_theme_stylebox_override("panel", _make_style(COL_PANEL, Color(0.26, 0.28, 0.31), 1, 10))
	body.add_child(right)
	_build_right_column(right)


func _build_left_column(parent: PanelContainer) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	parent.add_child(vb)

	_pool_header_lbl = _mk_label(_tr("ui.pool.header"), 15, COL_WARN, true)
	vb.add_child(_pool_header_lbl)
	var ledger_box := VBoxContainer.new()
	ledger_box.add_theme_constant_override("separation", 6)
	vb.add_child(ledger_box)

	for pid in DashTypes.POOL_KEYS:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, Color(0.32, 0.35, 0.38), 1, 8))
		var lbl := _mk_label("%s: 0" % _tr("ui.pool.%s" % pid), 15, COL_TEXT, true)
		card.add_child(lbl)
		ledger_box.add_child(card)
		_ledger_rows[pid] = lbl

	# War Notes card
	var note_card := PanelContainer.new()
	note_card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, COL_WARN, 1, 8))
	var nvb := VBoxContainer.new()
	nvb.add_theme_constant_override("separation", 6)
	note_card.add_child(nvb)
	_note_header_lbl = _mk_label(_tr("ui.note.header"), 15, COL_WARN, true)
	nvb.add_child(_note_header_lbl)
	_note_info_lbl = _mk_label("", 15, COL_TEXT, true)
	nvb.add_child(_note_info_lbl)
	_issue_note_btn = Button.new()
	_issue_note_btn.text = _tr("ui.btn.issue_note")
	_issue_note_btn.add_theme_font_size_override("font_size", 14)
	_issue_note_btn.pressed.connect(_on_issue_note_clicked)
	nvb.add_child(_issue_note_btn)
	vb.add_child(note_card)

	# Static arterial logistics diagram
	var log_card := PanelContainer.new()
	log_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, Color(0.32, 0.35, 0.38), 1, 8))
	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 8)
	log_card.add_child(lvb)
	_log_header_lbl = _mk_label(_tr("ui.log.header"), 15, COL_TEXT, true)
	lvb.add_child(_log_header_lbl)
	_hub_lights.clear()
	_hub_labels.clear()
	var hub_keys: Array[String] = ["ui.log.ruhr", "ui.log.berlin", "ui.log.north", "ui.log.center", "ui.log.south"]
	for hkey in hub_keys:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		var light := ColorRect.new()
		light.custom_minimum_size = Vector2(18, 18)
		light.color = COL_OK
		hb.add_child(light)
		var hlbl := _mk_label(_tr(hkey), 15, COL_TEXT)
		hb.add_child(hlbl)
		lvb.add_child(hb)
		_hub_lights.append(light)
		_hub_labels.append(hlbl)
	_logistics_lbl = _mk_label("", 15, COL_MUTED, true)
	lvb.add_child(_logistics_lbl)
	vb.add_child(log_card)

	_toast_lbl = _mk_label("", 15, COL_OK, true)
	vb.add_child(_toast_lbl)


func _build_center_column(parent: PanelContainer) -> void:
	_center_root = VBoxContainer.new()
	_center_root.add_theme_constant_override("separation", 8)
	parent.add_child(_center_root)

	_briefing_panel = PanelContainer.new()
	_briefing_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_briefing_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER, Color(0.35, 0.30, 0.22), 2, 14))
	_center_root.add_child(_briefing_panel)

	_compare_panel = PanelContainer.new()
	_compare_panel.visible = false
	_compare_panel.add_theme_stylebox_override("panel", _make_style(Color(0.22, 0.20, 0.16), COL_WARN, 2, 10))
	var cvb := VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 6)
	_compare_panel.add_child(cvb)
	var chb := HBoxContainer.new()
	_compare_hdr_lbl = _mk_label(_tr("ui.cmp.header"), 16, COL_WARN)
	chb.add_child(_compare_hdr_lbl)
	_compare_close_btn = Button.new()
	_compare_close_btn.text = _tr("ui.btn.close_compare")
	_compare_close_btn.add_theme_font_size_override("font_size", 14)
	_compare_close_btn.pressed.connect(func(): _compare_panel.visible = false)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chb.add_child(sp)
	chb.add_child(_compare_close_btn)
	cvb.add_child(chb)
	var lr := HBoxContainer.new()
	lr.add_theme_constant_override("separation", 12)
	_compare_left_lbl = _mk_label("", 15, COL_TEXT, true)
	_compare_left_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compare_right_lbl = _mk_label("", 15, COL_TEXT, true)
	_compare_right_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lr.add_child(_compare_left_lbl)
	lr.add_child(_compare_right_lbl)
	cvb.add_child(lr)
	_center_root.add_child(_compare_panel)

	_doc_tabs_bar = HBoxContainer.new()
	_doc_tabs_bar.add_theme_constant_override("separation", 6)
	_center_root.add_child(_doc_tabs_bar)

	_paper_panel = PanelContainer.new()
	_paper_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_paper_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER, Color(0.32, 0.28, 0.20), 2, 14))
	_center_root.add_child(_paper_panel)

	_ending_panel = PanelContainer.new()
	_ending_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ending_panel.visible = false
	_ending_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER, COL_DANGER, 3, 18))
	_center_root.add_child(_ending_panel)


func _build_right_column(parent: PanelContainer) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	parent.add_child(vb)

	_faction_header_lbl = _mk_label(_tr("ui.faction.header"), 15, COL_WARN, true)
	vb.add_child(_faction_header_lbl)
	for fid in DashTypes.FACTION_KEYS:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, Color(0.32, 0.35, 0.38), 1, 8))
		var fvb := VBoxContainer.new()
		fvb.add_theme_constant_override("separation", 4)
		card.add_child(fvb)
		var hdr := HBoxContainer.new()
		var flbl := _mk_label(_tr("ui.faction.%s" % fid), 15, COL_TEXT)
		flbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var badge := _mk_label(_tr("ui.dev.ok"), 15, COL_MUTED)
		hdr.add_child(flbl)
		hdr.add_child(badge)
		fvb.add_child(hdr)

		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = 100
		bar.custom_minimum_size = Vector2(0, 20)
		bar.show_percentage = false
		fvb.add_child(bar)

		var tick_lbl := _mk_label(_tr("ui.faction.scale"), 12, COL_MUTED)
		fvb.add_child(tick_lbl)

		var umb_btn := Button.new()
		umb_btn.text = _tr("ui.btn.umbrella")
		umb_btn.add_theme_font_size_override("font_size", 14)
		umb_btn.pressed.connect(func():
			if _engine.factions.use_umbrella(fid):
				_status_msg = _tr("ui.msg.umbrella_ok") % _tr("ui.faction.%s" % fid)
				_refresh_all()
		)
		fvb.add_child(umb_btn)
		vb.add_child(card)
		_faction_bars[fid] = {"bar": bar, "lbl": flbl, "badge": badge, "tick_lbl": tick_lbl, "umb_btn": umb_btn}

	# Deviation chip strip
	var dev_card := PanelContainer.new()
	dev_card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, COL_DANGER, 1, 8))
	_dev_chip_lbl = _mk_label("", 15, COL_TEXT, true)
	dev_card.add_child(_dev_chip_lbl)
	vb.add_child(dev_card)

	# 4-tab Evidence Drawer
	_evidence_tabs = TabContainer.new()
	_evidence_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_evidence_tabs.add_theme_font_size_override("font_size", 14)
	vb.add_child(_evidence_tabs)

	var t_audit_scroll := ScrollContainer.new()
	t_audit_scroll.name = _tr("ui.tab.audit")
	_ev_audit_list = VBoxContainer.new()
	_ev_audit_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_audit_scroll.add_child(_ev_audit_list)
	_evidence_tabs.add_child(t_audit_scroll)

	var t_notes_scroll := ScrollContainer.new()
	t_notes_scroll.name = _tr("ui.tab.notes")
	_ev_notes_lbl = _mk_label("", 15, COL_TEXT, true)
	_ev_notes_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_notes_scroll.add_child(_ev_notes_lbl)
	_evidence_tabs.add_child(t_notes_scroll)

	var t_anc_scroll := ScrollContainer.new()
	t_anc_scroll.name = _tr("ui.tab.anchors")
	_ev_anchors_lbl = _mk_label("", 15, COL_TEXT, true)
	_ev_anchors_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_anc_scroll.add_child(_ev_anchors_lbl)
	_evidence_tabs.add_child(t_anc_scroll)

	var t_sys_scroll := ScrollContainer.new()
	t_sys_scroll.name = _tr("ui.tab.system")
	_ev_sys_lbl = _mk_label("", 15, COL_TEXT, true)
	_ev_sys_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_sys_scroll.add_child(_ev_sys_lbl)
	_evidence_tabs.add_child(t_sys_scroll)


func _start_new_campaign(seed_val: int) -> void:
	var ctx := DashTypes.RunContext.new()
	ctx.load_profile(_bundle["profile"], _bundle["calendar"], seed_val)
	_engine = TurnEngine.new()
	_engine.setup(ctx, _bundle["curves"], _bundle["factions"], _bundle["anchors"], _bundle["handwritten"], _bundle["templates"])
	_last_settlement = {}
	_compare_panel.visible = false
	_begin_next_turn()


func _begin_next_turn() -> void:
	_turn_start_data = _engine.begin_turn()
	_decisions.clear()
	for _d in _engine.current_docs:
		_decisions.append({"quota_pct": 60, "falsify_tag": "none", "force_downgrade": false, "cancel_retaliation": false})
	_selected_doc_idx = 0
	_hover_quota = -1
	_ui_mode = "briefing"
	_status_msg = _tr("ui.msg.turn_started")
	_refresh_all()


func _on_issue_note_clicked() -> void:
	if _engine.campaign_finished or _ui_mode == "briefing":
		return
	var res: Dictionary = _engine.ledger.issue_war_note(_engine.current_turn, _engine.factions.note_ban_turns_remaining > 0)
	if bool(res.get("ok", false)):
		_status_msg = _tr("ui.msg.note_ok") % [str(res["note"]["note_id"]), int(res["inflation_pct"])]
	else:
		_status_msg = _tr("ui.msg.note_fail") % str(res.get("reason", ""))
	_refresh_all()


func _on_save_clicked() -> void:
	var res: Dictionary = _save_mgr.save_to_file("user://greybox_save.json", _engine.to_save_state())
	_status_msg = _tr("ui.msg.saved") if bool(res.get("ok", false)) else _tr("ui.msg.save_fail")
	_refresh_all()


func _on_load_clicked() -> void:
	var res: Dictionary = _save_mgr.load_from_file("user://greybox_save.json")
	if bool(res.get("ok", false)):
		_engine.load_save_state(res.get("state", {}))
		_status_msg = _tr("ui.msg.loaded")
		_refresh_all()
	else:
		_status_msg = _tr("ui.msg.load_fail") % str(res.get("reason", ""))
		_refresh_all()


func _get_projected_allocations() -> Dictionary:
	var alloc := DashTypes.make_empty_flow()
	for i in range(_engine.current_docs.size()):
		var d: Dictionary = _engine.current_docs[i]
		if bool(d.get("is_event_only", false)):
			continue
		var q: int = int(_decisions[i]["quota_pct"])
		if i == _selected_doc_idx and _hover_quota >= 0:
			q = _hover_quota
		var base_req := DashTypes.clone_flow(d.get("request", {}))
		base_req["budget"] = _engine.ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
		var scaled := DashTypes.scale_flow_pct(base_req, q)
		for k in DashTypes.POOL_KEYS:
			alloc[k] = int(alloc[k]) + int(scaled[k])
	return alloc


func _refresh_all() -> void:
	var t: int = _engine.current_turn
	var ym: String = _engine.ctx.calendar.get_ym(t)
	var season_key: String = _engine.ctx.calendar.get_season(t)
	var next_audit: int = 0
	for k in range(t, _engine.ctx.calendar.total_turns + 1):
		if _engine.ctx.calendar.is_audit_turn(k):
			next_audit = k - t
			break
	_top_turn_lbl.text = _tr("ui.top.turn") % [t, _engine.ctx.calendar.total_turns, ym]
	_top_season_lbl.text = _tr("ui.season.%s" % season_key, season_key)
	var b_pu: int = int(_engine.ledger.bombing_cuts_pct.get("pu", 0))
	var b_tu: int = int(_engine.ledger.bombing_cuts_pct.get("tu", 0))
	_top_bomb_lbl.text = (_tr("ui.top.bomb_fmt") % [b_pu, b_tu]) if (b_pu > 0 or b_tu > 0) else _tr("ui.top.bomb_none")
	_top_ap_lbl.text = _tr("ui.top.ap") % [_engine.ap_remaining, _engine.ctx.get_mod_int("base_ap", 2)]
	_top_audit_lbl.text = (_tr("ui.top.audit_in") % next_audit) if next_audit > 0 else _tr("ui.top.audit_due")

	# Left: 5 pools
	var proj_alloc: Dictionary = _get_projected_allocations()
	for pid in DashTypes.POOL_KEYS:
		var avail: int = _engine.ledger.get_balance(pid)
		var opening: int = int(_engine.ledger.last_turn_opening.get(pid, 0))
		var allocated: int = int(proj_alloc.get(pid, 0))
		var rem: int = avail - allocated
		var lbl: Label = _ledger_rows[pid]
		lbl.text = _tr("ui.pool.row_fmt") % [_tr("ui.pool.%s" % pid), opening, avail, allocated, rem]
		lbl.add_theme_color_override("font_color", COL_DANGER if rem < 0 else COL_TEXT)

	# Notes
	var infl: Dictionary = _engine.ledger.get_inflation_info()
	var ban_txt: String = (_tr("ui.note.banned") % _engine.factions.note_ban_turns_remaining) if _engine.factions.note_ban_turns_remaining > 0 else ""
	var ref_txt: String = _tr("ui.note.refusal") if bool(infl.get("refusal", false)) else ""
	_note_info_lbl.text = _tr("ui.note.info_fmt") % [
		int(infl.get("outstanding", 0)),
		int(infl.get("pct", 0)),
		ban_txt,
		ref_txt,
		_engine.ledger.regular_cash_available,
	]
	_issue_note_btn.disabled = _engine.campaign_finished or _engine.factions.note_ban_turns_remaining > 0 or (_engine.ledger.notes_issued_this_turn * 20 >= _engine.ctx.get_mod_int("note_cap_per_turn", 40))

	# Logistics lights (hidden if OKH retaliation active!)
	var hide_lights: bool = _engine.factions.okh_retaliation_active
	var tu_rem: int = _engine.ledger.get_balance("tu") - int(proj_alloc.get("tu", 0))
	for light in _hub_lights:
		if hide_lights:
			light.color = Color(0.42, 0.44, 0.46)
		elif tu_rem < 0:
			light.color = COL_DANGER
		elif tu_rem < 20:
			light.color = COL_WARN
		else:
			light.color = COL_OK
	_logistics_lbl.text = _tr("ui.log.hidden") if hide_lights else (_tr("ui.log.balance") % [maxi(0, tu_rem), maxi(0, -tu_rem)])
	_toast_lbl.text = _status_msg

	# Right: Faction bars
	for fid in DashTypes.FACTION_KEYS:
		var info: Dictionary = _faction_bars[fid]
		var val: int = _engine.factions.get_trust(fid)
		var bar: ProgressBar = info["bar"]
		bar.value = val
		var badge: Label = info["badge"]
		if val < 15:
			badge.text = _tr("ui.faction.badge_purge")
			badge.add_theme_color_override("font_color", COL_DANGER)
		elif val <= 29:
			badge.text = _tr("ui.faction.badge_retal")
			badge.add_theme_color_override("font_color", COL_DANGER)
		elif val <= 40:
			badge.text = _tr("ui.faction.badge_warn")
			badge.add_theme_color_override("font_color", COL_WARN)
		elif val >= _engine.ctx.get_mod_int("umbrella_trust_threshold", 75):
			badge.text = _tr("ui.faction.badge_umb")
			badge.add_theme_color_override("font_color", COL_OK)
		else:
			badge.text = _tr("ui.faction.badge_ok") % val
			badge.add_theme_color_override("font_color", COL_TEXT)
		var ub: Button = info["umb_btn"]
		ub.disabled = not (_engine.factions.can_use_umbrella(fid) and _engine.factions.under_investigation)

	_dev_chip_lbl.text = _tr("ui.dev.chip") % [
		_engine.factions.preview_deviation_pct(),
		_engine.factions.get_total_blackmail(),
		_engine.factions.commendation_tokens,
		_tr("ui.dev.inv") if _engine.factions.under_investigation else _tr("ui.dev.ok"),
	]

	_refresh_evidence_drawer()
	_refresh_center()


func _refresh_evidence_drawer() -> void:
	for ch in _ev_audit_list.get_children():
		ch.queue_free()
	var start_i: int = maxi(0, _engine.audit_log.size() - 20)
	for i in range(_engine.audit_log.size() - 1, start_i - 1, -1):
		var e: Dictionary = _engine.audit_log[i]
		var doc_id: String = str(e.get("source_doc_id", ""))
		var b := Button.new()
		b.text = "T%d %s | %s | %s" % [int(e.get("issued_turn", 0)), doc_id, str(e.get("decision_stamp", "")), str(e.get("falsify_tag", "none"))]
		b.add_theme_font_size_override("font_size", 13)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): _open_audit_comparison(doc_id))
		_ev_audit_list.add_child(b)

	var n_lines: PackedStringArray = PackedStringArray()
	for n in _engine.ledger.notes:
		n_lines.append(_tr("ui.note.row_fmt") % [
			str(n["note_id"]), int(n["principal"]), int(n["due_turn"]), int(n["repayment"]), int(n["rolled_over_count"])
		])
	_ev_notes_lbl.text = "\n".join(n_lines) if not n_lines.is_empty() else _tr("ui.note.none")

	var a_lines: PackedStringArray = PackedStringArray()
	for aid in _engine.anchors.states.keys():
		var st: Dictionary = _engine.anchors.states[aid]
		var st_key: String = str(st.get("state", "stable"))
		var tps: Array = st.get("turning_points", [])
		a_lines.append("• %s — %s\n  %s" % [
			_tr("anc.%s.role" % aid, aid),
			_tr("ui.anc_state.%s" % st_key, st_key),
			_tr("anc.%s.msg_%s" % [aid, st_key], ""),
		])
		if not tps.is_empty():
			a_lines.append("  [%s]" % ", ".join(tps))
	_ev_anchors_lbl.text = "\n\n".join(a_lines)

	_ev_sys_lbl.text = "Intel: %s\nMiss: %d / %d\nConsErr: %d | NegPool: %d\nSeed: %d\nLang: %s" % [
		_engine.last_defense_intel_band,
		_engine.frontline_miss_count,
		_engine.ctx.get_mod_int("frontline_collapse_miss_limit", 18),
		_engine.total_conservation_errors,
		_engine.negative_pool_events,
		_engine.ctx.master_seed,
		_lang,
	]


func _open_audit_comparison(doc_id: String) -> void:
	_compare_doc_id = doc_id
	var found: Dictionary = {}
	for e in _engine.audit_log:
		if str(e.get("source_doc_id", "")) == doc_id:
			found = e
			break
	if found.is_empty():
		return
	_compare_left_lbl.text = _tr("ui.cmp.left") % [
		doc_id, int(found.get("issued_turn", 0)), str(found.get("decision_stamp", "")), str(found.get("falsify_tag", "none"))
	]
	var act: Dictionary = found.get("actual_flow", {})
	var rep: Dictionary = found.get("reported_flow", {})
	_compare_right_lbl.text = _tr("ui.cmp.right") % [
		int(act.get("budget", 0)), int(act.get("fuel", 0)), int(act.get("ammo", 0)), int(act.get("pu", 0)), int(act.get("tu", 0)),
		int(rep.get("budget", 0)), int(rep.get("fuel", 0)), int(rep.get("ammo", 0)), int(rep.get("pu", 0)), int(rep.get("tu", 0)),
	]
	_compare_panel.visible = true


func _refresh_center() -> void:
	_briefing_panel.visible = (_ui_mode == "briefing" or _ui_mode == "audit_result")
	_doc_tabs_bar.visible = (_ui_mode == "audit")
	_paper_panel.visible = (_ui_mode == "audit")
	_ending_panel.visible = (_ui_mode == "ending")

	if _ui_mode == "briefing":
		_build_briefing_content()
	elif _ui_mode == "audit_result":
		_build_audit_result_content()
	elif _ui_mode == "audit":
		_build_doc_tabs_and_paper()
	elif _ui_mode == "ending":
		_build_ending_content()


func _build_briefing_content() -> void:
	for ch in _briefing_panel.get_children():
		ch.queue_free()
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_briefing_panel.add_child(vb)

	vb.add_child(_mk_label(_tr("ui.brief.title") % [_engine.current_turn, _engine.ctx.calendar.get_ym(_engine.current_turn)], 22, COL_PAPER_TEXT))
	var fin: Dictionary = _turn_start_data.get("financing", {})
	var roll_n: int = int(fin.get("rollovers", 0))
	var bomb: Dictionary = _turn_start_data.get("bombing_event", {})
	if not bomb.is_empty():
		vb.add_child(_mk_label("⚠ %s -%d%% (sum -%d%%)" % [str(bomb["pool"]).to_upper(), int(bomb["pct"]), int(bomb["total_cut_pct"])], 16, COL_DANGER, true))
	if roll_n > 0:
		vb.add_child(_mk_label("⚠ Rollover: %d (+%d%% Disc.)" % [roll_n, roll_n * 5], 16, COL_DANGER, true))
	if bool(fin.get("supplier_refusal", false)):
		vb.add_child(_mk_label("⚠ %s (+4%% Disc.)" % _tr("ui.flag.cash_only"), 16, COL_DANGER, true))

	var due: Array = _turn_start_data.get("due_events", [])
	vb.add_child(_mk_label(_tr("ui.brief.due_hdr") % due.size(), 17, COL_PAPER_TEXT))
	if due.is_empty():
		vb.add_child(_mk_label(_tr("ui.brief.none"), 15, Color(0.35, 0.35, 0.35)))
	else:
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var dvb := VBoxContainer.new()
		dvb.add_theme_constant_override("separation", 6)
		for evt in due:
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 10)
			var src_id: String = str(evt.get("source_doc_id", ""))
			var tscope: String = str(evt.get("target_scope", ""))
			var rep_arr: Array = evt.get("reports", []) as Array
			var rep_txt: String = ""
			if not rep_arr.is_empty():
				rep_txt = " — " + _tr(str((rep_arr[0] as Dictionary).get("text_key", "")), "")
			var txt := _mk_label("• [%s] %s → %s%s" % [str(evt.get("trigger_type", "")), src_id, _tr("anc.%s.role" % tscope, tscope), rep_txt], 14, COL_PAPER_TEXT, true)
			txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(txt)
			var cmp := Button.new()
			cmp.text = _tr("ui.btn.view_source")
			cmp.add_theme_font_size_override("font_size", 13)
			cmp.pressed.connect(func(): _open_audit_comparison(src_id))
			hb.add_child(cmp)
			dvb.add_child(hb)
		scroll.add_child(dvb)
		vb.add_child(scroll)

	var go_btn := Button.new()
	go_btn.text = _tr("ui.btn.enter_audit")
	go_btn.custom_minimum_size = Vector2(0, 48)
	go_btn.add_theme_font_size_override("font_size", 16)
	go_btn.pressed.connect(func():
		_ui_mode = "audit"
		_refresh_center()
	)
	vb.add_child(go_btn)


func _build_doc_tabs_and_paper() -> void:
	for ch in _doc_tabs_bar.get_children():
		ch.queue_free()
	for i in range(_engine.current_docs.size()):
		var d: Dictionary = _engine.current_docs[i]
		var btn := Button.new()
		var mark: String = "✓" if bool(d.get("inspected", false)) else ""
		btn.text = "#%d %s %s" % [i + 1, _tr("ui.doctype.%s" % str(d.get("doc_type", ""))), mark]
		btn.add_theme_font_size_override("font_size", 14)
		btn.toggle_mode = true
		btn.button_pressed = (i == _selected_doc_idx)
		var idx: int = i
		btn.pressed.connect(func():
			_selected_doc_idx = idx
			_hover_quota = -1
			_refresh_all()
		)
		_doc_tabs_bar.add_child(btn)

	for ch in _paper_panel.get_children():
		ch.queue_free()
	if _engine.current_docs.is_empty():
		return
	var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
	var dec: Dictionary = _decisions[_selected_doc_idx]
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_paper_panel.add_child(vb)

	var flags: PackedStringArray = PackedStringArray()
	if bool(doc.get("cash_only", false)): flags.append(_tr("ui.flag.cash_only"))
	if bool(doc.get("waive_audit_requested", false)): flags.append(_tr("ui.flag.waive_audit"))
	if bool(doc.get("is_emergency_order", false)): flags.append(_tr("ui.flag.emergency"))
	if bool(doc.get("is_extreme_order", false)): flags.append(_tr("ui.flag.extreme"))
	if bool(doc.get("intel_degraded", false)): flags.append(_tr("ui.flag.intel_cut"))
	if bool(doc.get("compound_anomaly", false)): flags.append(_tr("ui.flag.compound"))

	var tk: String = str(doc.get("text_key", ""))
	var doc_title: String = _tr("%s.title" % tk, str(doc.get("source_id", "")))
	var doc_body: String = _tr("%s.body" % tk, "")

	vb.add_child(_mk_label("%s  |  %s  %s" % [str(doc["doc_id"]), doc_title, " ".join(flags)], 19, COL_PAPER_TEXT, true))
	if doc_body != "":
		vb.add_child(_mk_label(doc_body, 15, Color(0.22, 0.20, 0.16), true))

	# 7-column paper table
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	var base_req := DashTypes.clone_flow(doc.get("request", {}))
	base_req["budget"] = _engine.ledger.apply_inflation_to_budget(int(base_req.get("budget", 0)))
	var header_keys: Array[String] = ["ui.col.type", "ui.col.faction", "ui.col.budget", "ui.col.fuel", "ui.col.ammo", "ui.col.pu", "ui.col.tu"]
	for hk in header_keys:
		grid.add_child(_mk_label(_tr(hk), 14, Color(0.28, 0.25, 0.20)))
	var vals: Array[String] = [
		_tr("ui.doctype.%s" % str(doc.get("doc_type", ""))),
		_tr("ui.faction.%s" % str(doc.get("faction_id", ""))),
		str(int(base_req["budget"])),
		str(int(base_req["fuel"])),
		str(int(base_req["ammo"])),
		str(int(base_req["pu"])),
		str(int(base_req["tu"])),
	]
	for v in vals:
		grid.add_child(_mk_label(v, 15, COL_PAPER_TEXT))
	vb.add_child(grid)

	var clues: Array = doc.get("surface_clues", [])
	var clue_texts: PackedStringArray = PackedStringArray()
	for cl in clues:
		var cs: String = str(cl)
		if cs.begins_with("clue."):
			clue_texts.append(_tr(cs, cs))
	var flaw_txt: String = "UNINSPECTED" if not bool(doc.get("inspected", false)) else ("FLAW: %s" % str(doc.get("flaw_type", "none")))
	var aid_doc: String = str(doc.get("anchor_id", "none"))
	var aid_txt: String = _tr("anc.%s.role" % aid_doc, aid_doc) if aid_doc != "none" else "—"
	vb.add_child(_mk_label("%s\n[%s]  |  %s" % [
		" / ".join(clue_texts) if not clue_texts.is_empty() else ", ".join(clues),
		flaw_txt,
		aid_txt,
	], 14, COL_PAPER_TEXT, true))

	# Inspect button
	var inspect_btn := Button.new()
	inspect_btn.text = _tr("ui.btn.inspect") if not bool(doc.get("inspected", false)) else _tr("ui.btn.inspected")
	inspect_btn.add_theme_font_size_override("font_size", 15)
	inspect_btn.disabled = bool(doc.get("inspected", false)) or _engine.ap_remaining <= 0
	inspect_btn.pressed.connect(func():
		var res: Dictionary = _engine.inspect_doc(_selected_doc_idx)
		_status_msg = "INSPECT: %s" % str(res.get("flaw_type", "none")) if bool(res.get("ok", false)) else str(res.get("reason", ""))
		_refresh_all()
	)
	vb.add_child(inspect_btn)

	# Stamp tray (4 dual-coded tiers + shortfall disabling)
	vb.add_child(_mk_label(_tr("ui.stamp.header"), 15, COL_PAPER_TEXT))
	var stamp_row := HBoxContainer.new()
	stamp_row.add_theme_constant_override("separation", 8)
	var tiers_meta: Array[Dictionary] = [
		{"q": 100, "label": _tr("ui.stamp.q100")},
		{"q": 60, "label": _tr("ui.stamp.q60")},
		{"q": 30, "label": _tr("ui.stamp.q30")},
		{"q": 0, "label": _tr("ui.stamp.q0")},
	]
	var is_cash_only: bool = bool(doc.get("cash_only", false))
	var cur_q: int = int(dec["quota_pct"])
	for tm in tiers_meta:
		var qv: int = int(tm["q"])
		var cand: Dictionary = DashTypes.scale_flow_pct(base_req, qv)
		var gap_parts: PackedStringArray = PackedStringArray()
		if not bool(doc.get("is_event_only", false)) and qv > 0:
			for pk in DashTypes.POOL_KEYS:
				var need: int = int(cand[pk])
				var have: int = _engine.ledger.regular_cash_available if (is_cash_only and pk == "budget") else _engine.ledger.get_balance(pk)
				if need > have:
					gap_parts.append("%s-%d" % [pk, need - have])
		var sb := Button.new()
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size = Vector2(0, 50)
		sb.add_theme_font_size_override("font_size", 14)
		sb.toggle_mode = true
		sb.button_pressed = (cur_q == qv)
		if not gap_parts.is_empty():
			sb.text = "%s\n(%s)" % [str(tm["label"]), " ".join(gap_parts)]
			sb.disabled = true
		else:
			sb.text = str(tm["label"])
			sb.mouse_entered.connect(func():
				_hover_quota = qv
				_refresh_all()
			)
			sb.mouse_exited.connect(func():
				_hover_quota = -1
				_refresh_all()
			)
			sb.pressed.connect(func():
				_decisions[_selected_doc_idx]["quota_pct"] = qv
				_refresh_all()
			)
		stamp_row.add_child(sb)
	vb.add_child(stamp_row)

	# Contextual action stamps
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	var dark_cb := CheckButton.new()
	dark_cb.text = _tr("ui.stamp.extreme") if bool(doc.get("is_extreme_order", false)) else (_tr("ui.stamp.dark_edit") % _engine.ctx.get_mod_int("dark_edit_pct", 7))
	dark_cb.add_theme_font_size_override("font_size", 14)
	dark_cb.button_pressed = str(dec.get("falsify_tag", "none")) != "none"
	dark_cb.toggled.connect(func(on: bool):
		_decisions[_selected_doc_idx]["falsify_tag"] = ("extreme_disobey" if bool(doc.get("is_extreme_order", false)) else "dark_edit") if on else "none"
		_refresh_all()
	)
	act_row.add_child(dark_cb)

	var down_cb := CheckButton.new()
	down_cb.text = _tr("ui.stamp.downgrade")
	down_cb.add_theme_font_size_override("font_size", 14)
	down_cb.button_pressed = bool(dec.get("force_downgrade", false))
	down_cb.toggled.connect(func(on: bool): _decisions[_selected_doc_idx]["force_downgrade"] = on)
	act_row.add_child(down_cb)

	var comm_cb := CheckButton.new()
	comm_cb.text = _tr("ui.stamp.comm_cancel")
	comm_cb.add_theme_font_size_override("font_size", 14)
	comm_cb.disabled = _engine.factions.commendation_tokens <= 0
	comm_cb.button_pressed = bool(dec.get("cancel_retaliation", false))
	comm_cb.toggled.connect(func(on: bool): _decisions[_selected_doc_idx]["cancel_retaliation"] = on)
	act_row.add_child(comm_cb)
	vb.add_child(act_row)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sp)

	var lock_btn := Button.new()
	lock_btn.text = _tr("ui.btn.lock_settle") % _engine.current_turn
	lock_btn.custom_minimum_size = Vector2(0, 52)
	lock_btn.add_theme_font_size_override("font_size", 17)
	lock_btn.pressed.connect(_on_lock_and_settle)
	vb.add_child(lock_btn)


func _on_lock_and_settle() -> void:
	var comm_spend: int = 0
	if _engine.ctx.calendar.is_audit_turn(_engine.current_turn):
		if _engine.factions.preview_deviation_pct() > _engine.ctx.get_mod_int("audit_pass_max_pct", 5):
			comm_spend = mini(_engine.factions.commendation_tokens, _engine.ctx.get_mod_int("commendation_max_per_audit", 2))
	_last_settlement = _engine.stamp_and_settle_turn(_decisions, comm_spend)
	if bool(_last_settlement.get("campaign_finished", false)):
		_ui_mode = "ending"
	elif not (_last_settlement.get("audit_result", {}) as Dictionary).is_empty():
		_ui_mode = "audit_result"
	else:
		_begin_next_turn()
		return
	_refresh_all()


func _build_audit_result_content() -> void:
	for ch in _briefing_panel.get_children():
		ch.queue_free()
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_briefing_panel.add_child(vb)
	var ar: Dictionary = _last_settlement.get("audit_result", {})
	vb.add_child(_mk_label(_tr("ui.audit.title") % int(_last_settlement.get("turn", 0)), 22, COL_PAPER_TEXT))
	vb.add_child(_mk_label(_tr("ui.audit.body") % [
		int(ar.get("deviation_pct", 0)),
		int(ar.get("raw_deviation_pct", 0)),
		int(ar.get("commendations_used", 0)),
		str(ar.get("grade", "")).to_upper(),
		int(ar.get("commendation_tokens", 0)),
		int(ar.get("note_ban_turns_remaining", 0)),
	], 16, COL_PAPER_TEXT, true))
	var next_btn := Button.new()
	next_btn.text = _tr("ui.btn.next_turn")
	next_btn.custom_minimum_size = Vector2(0, 50)
	next_btn.add_theme_font_size_override("font_size", 16)
	next_btn.pressed.connect(_begin_next_turn)
	vb.add_child(next_btn)


func _build_ending_content() -> void:
	for ch in _ending_panel.get_children():
		ch.queue_free()
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_ending_panel.add_child(vb)

	# Strictly NO score/rating, NO anchor HP bars
	var er: String = _engine.ending_reason
	vb.add_child(_mk_label(_tr("ui.ending.title"), 24, COL_DANGER))
	vb.add_child(_mk_label(_tr("ui.ending.summary_fmt") % [
		_tr("ui.ending.%s" % er, er),
		_engine.current_turn,
		_engine.ctx.calendar.get_ym(_engine.current_turn),
		_engine.factions.secret_file_dark_edit_total,
		_engine.factions.secret_file_extreme_disobey_total,
	], 16, COL_PAPER_TEXT, true))

	vb.add_child(_mk_label(_tr("ui.ending.anchors_hdr"), 17, COL_PAPER_TEXT))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var avb := VBoxContainer.new()
	avb.add_theme_constant_override("separation", 8)
	for aid in _engine.anchors.states.keys():
		var st: Dictionary = _engine.anchors.states[aid]
		var st_key: String = str(st.get("state", "stable"))
		var tps: Array = st.get("turning_points", [])
		avb.add_child(_mk_label("• %s — %s\n  %s%s" % [
			_tr("anc.%s.role" % aid, aid),
			_tr("ui.anc_state.%s" % st_key, st_key),
			_tr("anc.%s.end_%s" % [aid, st_key], ""),
			(" [" + ", ".join(tps) + "]") if not tps.is_empty() else "",
		], 14, COL_PAPER_TEXT, true))
	scroll.add_child(avb)
	vb.add_child(scroll)

	var restart_btn := Button.new()
	restart_btn.text = _tr("ui.btn.restart")
	restart_btn.custom_minimum_size = Vector2(0, 50)
	restart_btn.add_theme_font_size_override("font_size", 17)
	restart_btn.pressed.connect(func():
		_seed_counter += 1
		_start_new_campaign(_seed_counter)
	)
	vb.add_child(restart_btn)
