extends Control

## Project-Dash S3.5 Papers, Please Physical Desk Greybox UI (1920x1080 native Control).
## Pure placeholder shapes + procedural placeholder thud audio. NO formal art.
## Core numerical formulas are FROZEN; ALL discrepancy matching, clock advances,
## AP coin fallback, and ledger preview math delegate to core/dossier_verifier.gd.
## ZERO accounting math in ui/.

signal order_loaded(doc_idx: int, presenter_id: String)
signal discrepancy_found(doc_idx: int, category: String, tag_text: String)
signal order_resolved(doc_idx: int, quota_pct: int, accurate: bool)

const SimScript := preload("res://core/headless_sim.gd")
const VerifierScript := preload("res://core/dossier_verifier.gd")
const InspectableFieldScript := preload("res://ui/inspectable_field.gd")
const RedPenOverlayScript := preload("res://ui/red_pen_overlay.gd")
const DraggableTokenScript := preload("res://ui/stamp_tool.gd")
const DropZoneScript := preload("res://ui/desk_drop_zone.gd")
const DeskAudioScript := preload("res://ui/desk_audio.gd")
const DeskFxOverlayScript := preload("res://ui/fx_overlay.gd")
const DeskEventsScript := preload("res://ui/desk_events.gd")
const ApplicantLetterScript := preload("res://ui/applicant_letter.gd")
const BribeMatScript := preload("res://ui/bribe_mat.gd")
const RotaryPhoneScript := preload("res://ui/phone_overlay.gd")
const ConsequenceLogScript := preload("res://ui/consequence_log.gd")

const COL_BG := Color(0.11, 0.12, 0.13)
const COL_DESK := Color(0.17, 0.14, 0.11)
const COL_PANEL := Color(0.15, 0.16, 0.18)
const COL_PANEL_ALT := Color(0.20, 0.21, 0.24)
const COL_PAPER := Color(0.93, 0.90, 0.83)
const COL_PAPER_ATTACH := Color(0.89, 0.86, 0.78)
const COL_PAPER_TEXT := Color(0.10, 0.10, 0.10)
const COL_TEXT := Color(0.92, 0.92, 0.90)
const COL_MUTED := Color(0.68, 0.70, 0.72)
const COL_WARN := Color(0.85, 0.65, 0.18)
const COL_DANGER := Color(0.76, 0.22, 0.20)
const COL_INK_RED := Color(0.76, 0.13, 0.13)
const COL_INK_BLUE := Color(0.16, 0.36, 0.66)
const COL_OK := Color(0.26, 0.62, 0.36)
const COL_WOOD := Color(0.36, 0.23, 0.14)
const COL_WOOD_BORDER := Color(0.56, 0.38, 0.22)
const COL_COIN := Color(0.72, 0.50, 0.20)

const THEATER_MAP_NODES: Array[Dictionary] = [
	{"id": "map.ruhr", "theater": "ruhr", "key": "ui.log.ruhr"},
	{"id": "map.berlin", "theater": "berlin", "key": "ui.log.berlin"},
	{"id": "map.east_north", "theater": "east_north", "key": "ui.log.north"},
	{"id": "map.east_center", "theater": "east_center", "key": "ui.log.center"},
	{"id": "map.east_south", "theater": "east_south", "key": "ui.log.south"},
]

var _bundle: Dictionary = {}
var _strings: Dictionary = {}
var _lang: String = "zh_tw"
var _engine: TurnEngine = null
var _verifier: DossierVerifier = VerifierScript.new()
var _save_mgr := SaveManager.new()
var _turn_start_data: Dictionary = {}
var _last_settlement: Dictionary = {}
var _decisions: Array[Dictionary] = []
var _selected_doc_idx: int = 0
var _active_attachment_page_id: String = ""
var _revision_popup_open: bool = false
var _hover_quota: int = -1
var _stamp_dragging: bool = false
var _ui_mode: String = "briefing"  # briefing | audit | audit_result | ending
var _red_pen_mode: bool = false
var _selected_field_a: String = ""
var _status_msg: String = ""
var _seed_counter: int = 100001
var _stall_seconds: float = 0.0
var _rng_fx := RandomNumberGenerator.new()
var _sfx_player: AudioStreamPlayer
var _field_registry: Dictionary = {}  # field_id -> InspectableField

# Top bar nodes
var _top_turn_lbl: Label
var _top_season_lbl: Label
var _top_bomb_lbl: Label
var _top_clock_lbl: Label
var _top_audit_lbl: Label
var _coin_tray: HBoxContainer
var _red_pen_btn: Button
var _btn_new: Button
var _btn_save: Button
var _btn_load: Button

# Left rail nodes
var _pool_header_lbl: Label
var _ledger_rows: Dictionary = {}  # pool_id -> {card, stock_lbl, preview_lbl}
var _note_header_lbl: Label
var _note_info_lbl: Label
var _issue_note_btn: Button
var _log_header_lbl: Label
var _map_fields: Dictionary = {}   # map_field_id -> InspectableField
var _logistics_lbl: Label
var _pending_tray_lbl: Label
var _archived_tray_lbl: Label
var _pending_stack_bar: ColorRect
var _archived_stack_bar: ColorRect
var _telegraph_panel: PanelContainer
var _telegraph_lbl: Label
var _toast_lbl: Label

# Center desk nodes
var _desk_container: Control
var _objective_panel: PanelContainer
var _objective_lbl: Label
var _deputy_note_panel: PanelContainer
var _deputy_note_lbl: Label
var _briefing_panel: PanelContainer
var _compare_panel: PanelContainer
var _compare_hdr_lbl: Label
var _compare_close_btn: Button
var _compare_left_lbl: Label
var _compare_right_lbl: Label
var _dual_pane_box: HBoxContainer
var _dossier_drop: DeskDropZone
var _dossier_main_vb: VBoxContainer
var _attach_panel: PanelContainer
var _attach_vb: VBoxContainer
var _stamp_tray_panel: PanelContainer
var _stamp_tray_content: HBoxContainer
var _ending_panel: PanelContainer
var _red_pen_overlay: RedPenOverlay
var _coin_nodes: Array = []
var _quota_picked_docs: Dictionary = {}  # doc_idx -> bool (for T1-T3 tutorial step advance)
var _appointment_done: bool = false
var _handbook_open: bool = false
var _doc_idle_seconds: float = 0.0
var _doc2_hint_shown: bool = false
var _handbook_btn: Button
var _handbook_panel: PanelContainer
var _explanation_panel: PanelContainer
var _explanation_hdr_lbl: Label
var _explanation_lbl: Label
var _appointment_panel: PanelContainer
var _disp_btn_map: Dictionary = {}

# Right column nodes
var _faction_header_lbl: Label
var _faction_bars: Dictionary = {}
var _blackmail_card: DraggableDeskToken
var _dev_chip_lbl: Label
var _evidence_tabs: TabContainer
var _ev_audit_list: VBoxContainer
var _ev_notes_lbl: Label
var _ev_anchors_lbl: Label
var _ev_sys_lbl: Label

# S3.7 experience-layer nodes & state (core/ strictly frozen)
var _desk_audio: DeskAudio
var _fx_overlay: DeskFxOverlay
var _desk_events: DeskEventsController = DeskEventsScript.new()
var _mute_btn: Button
var _streak_panel: PanelContainer
var _streak_lbl: Label
var _badge_row: HBoxContainer
var _applicant_letter: ApplicantLetterCard
var _bribe_mat: BribeMatPanel
var _phone_panel: RotaryPhonePanel
var _live_tg_panel: PanelContainer
var _live_tg_lbl: Label
var _live_tg_timer: float = 0.0
var _pending_tg_text: String = ""
var _pending_tg_delay: float = 0.0
var _last_loaded_doc_key: String = ""
var _turn_end_banner_lbl: Label
var _turn_end_summary_text: String = ""
var _active_presenter_id: String = "quartermaster"
var _last_stamp_tilt: float = 0.0
var _consequences: ConsequenceCallbackLog = ConsequenceLogScript.new()
var _tg_hdr_lbl: Label
var _tg_link_lbl: Label
var _tg_thumb_canvas: Control
var _active_callback_rec: Dictionary = {}
var _bribe_active_for_doc: int = -1


func _ready() -> void:
	_rng_fx.randomize()
	_bundle = SimScript.load_default_bundle()
	var s_dict: Dictionary = DashTypes.load_json_dict("res://data/json/ui_strings.json")
	_strings = s_dict.get("strings", {}) as Dictionary
	_desk_events.load_data("res://data/presenters.json")
	_desk_audio = DeskAudioScript.new()
	add_child(_desk_audio)
	_init_placeholder_audio()
	_build_shell()
	order_loaded.connect(_on_order_loaded_fx)
	discrepancy_found.connect(_on_discrepancy_found_fx)
	order_resolved.connect(_on_order_resolved_fx)
	_start_new_campaign(_seed_counter)


func _process(delta: float) -> void:
	if _pending_tg_delay > 0.0:
		_pending_tg_delay = maxf(0.0, _pending_tg_delay - delta)
		if _pending_tg_delay <= 0.0 and _pending_tg_text != "":
			_show_live_telegram_now(_pending_tg_text)
			_pending_tg_text = ""
	if _live_tg_timer > 0.0:
		_live_tg_timer = maxf(0.0, _live_tg_timer - delta)
		if _live_tg_timer <= 0.0 and _live_tg_panel != null:
			_live_tg_panel.visible = false
	if _ui_mode != "audit" or _engine == null or _engine.campaign_finished:
		return
	_stall_seconds += delta
	_doc_idle_seconds += delta
	# Tutorial Order #2: gentle hint after 20s idle (no auto-highlight!)
	if _engine.current_turn == 1 and _selected_doc_idx == 1 and (not _doc2_hint_shown) and _doc_idle_seconds >= 20.0:
		_doc2_hint_shown = true
		_update_objective_and_tutorial()
	# Atmospheric telegraph nag when stalled 60-90s or clock >= 16:00 (NEVER Game Over)
	if _stall_seconds >= 75.0 and _verifier.last_telegraph_reason == "":
		_verifier.trigger_telegraph_nag("電報催辦：上級詢問今日申請單處理進度，請儘速蓋章。")
		_update_telegraph_banner()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event
		if ke.pressed and not ke.echo and ke.keycode == KEY_TAB:
			_toggle_handbook()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return
	if _ui_mode == "audit":
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event
			if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
				_toggle_red_pen_mode()
				if get_viewport() != null:
					get_viewport().set_input_as_handled()


func _init_placeholder_audio() -> void:
	_sfx_player = AudioStreamPlayer.new()
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = 11025
	var samples := PackedByteArray()
	var count: int = 900
	samples.resize(count)
	for i in range(count):
		var env: float = 1.0 - (float(i) / float(count))
		var s: float = sin(float(i) * 0.22) * env * env
		samples[i] = clampi(int(s * 95.0), -127, 127)
	stream.data = samples
	_sfx_player.stream = stream
	_sfx_player.volume_db = -8.0
	add_child(_sfx_player)


func _play_stamp_thud() -> void:
	if _sfx_player != null and DisplayServer.get_name() != "headless":
		_sfx_player.play()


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
		for node_info in THEATER_MAP_NODES:
			var mf_id: String = str(node_info["id"])
			if _map_fields.has(mf_id):
				var mf: InspectableField = _map_fields[mf_id] as InspectableField
				mf.set_value_text(_tr(str(node_info["key"])))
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


func _make_style(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, pad: int = 8, radius: int = 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _mk_label(txt: String, sz: int = 14, col: Color = COL_TEXT, autowrap: bool = false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	if autowrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _clear_children(node: Node) -> void:
	if node == null:
		return
	var kids: Array[Node] = node.get_children()
	for ch in kids:
		node.remove_child(ch)
		ch.queue_free()


func _build_shell() -> void:
	var bg := ColorRect.new()
	bg.color = COL_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var outer := VBoxContainer.new()
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)

	# 1. Top Status Bar (72px): Date/Season + 2 AP Copper Coins + Desk Clock + Red Pen toggle
	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 72)
	top_bar.add_theme_stylebox_override("panel", _make_style(Color(0.09, 0.10, 0.11), Color(0.30, 0.28, 0.24), 1, 10, 0))
	outer.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 14)
	top_bar.add_child(top_h)

	_top_turn_lbl = _mk_label("T1 · 1941-05", 19, COL_TEXT)
	_top_season_lbl = _mk_label("早夏", 15, COL_WARN)
	_top_bomb_lbl = _mk_label("轟炸: 無", 14, COL_MUTED)
	_top_audit_lbl = _mk_label("距審計: 2 回合", 14, COL_TEXT)
	top_h.add_child(_top_turn_lbl)
	top_h.add_child(_top_season_lbl)
	top_h.add_child(_top_bomb_lbl)
	top_h.add_child(_top_audit_lbl)

	# Physical AP Copper Coins (draggable onto dossier for deep-audit fallback)
	_coin_tray = HBoxContainer.new()
	_coin_tray.add_theme_constant_override("separation", 6)
	top_h.add_child(_coin_tray)

	# Physical Desk Clock (08:00 - 18:00; archive +1.5h, wrong link +30min; NO Game Over)
	var clock_box := PanelContainer.new()
	clock_box.add_theme_stylebox_override("panel", _make_style(Color(0.18, 0.15, 0.12), COL_WARN, 1, 6, 4))
	_top_clock_lbl = _mk_label("座鐘 08:00", 16, COL_WARN)
	clock_box.add_child(_top_clock_lbl)
	top_h.add_child(clock_box)

	# Free Red-Pen Marking Mode Toggle (also Right-Click)
	_red_pen_btn = Button.new()
	_red_pen_btn.text = "紅筆標記 [關]"
	_red_pen_btn.toggle_mode = true
	_red_pen_btn.add_theme_font_size_override("font_size", 14)
	_red_pen_btn.pressed.connect(_toggle_red_pen_mode)
	top_h.add_child(_red_pen_btn)

	# Persistent Inspection Handbook toggle (also Tab key)
	_handbook_btn = Button.new()
	_handbook_btn.text = "查核手冊（Tab）"
	_handbook_btn.add_theme_font_size_override("font_size", 14)
	_handbook_btn.pressed.connect(_toggle_handbook)
	top_h.add_child(_handbook_btn)

	# S3.7 Brass mechanical streak counter + paper badges + mute button
	_streak_panel = PanelContainer.new()
	_streak_panel.add_theme_stylebox_override("panel", _make_style(Color(0.28, 0.21, 0.10), Color(0.84, 0.64, 0.24), 2, 6, 4))
	_streak_lbl = _mk_label("連準 00", 14, Color(0.98, 0.84, 0.44))
	_streak_panel.add_child(_streak_lbl)
	top_h.add_child(_streak_panel)

	_badge_row = HBoxContainer.new()
	_badge_row.add_theme_constant_override("separation", 4)
	top_h.add_child(_badge_row)

	_mute_btn = Button.new()
	_mute_btn.text = "音效 [開]"
	_mute_btn.toggle_mode = true
	_mute_btn.add_theme_font_size_override("font_size", 13)
	_mute_btn.pressed.connect(func():
		if _desk_audio != null:
			var is_m: bool = _desk_audio.toggle_muted()
			_mute_btn.text = "音效 [靜音]" if is_m else "音效 [開]"
			_mute_btn.button_pressed = is_m
	)
	top_h.add_child(_mute_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(spacer)

	var lang_hb := HBoxContainer.new()
	lang_hb.add_theme_constant_override("separation", 4)
	for pair in [["ui.lang.zh_tw", "zh_tw"], ["ui.lang.zh_cn", "zh_cn"], ["ui.lang.en", "en"]]:
		var b := Button.new()
		b.text = _tr(pair[0])
		b.add_theme_font_size_override("font_size", 13)
		var lc: String = pair[1]
		b.pressed.connect(func(): set_language(lc))
		lang_hb.add_child(b)
	top_h.add_child(lang_hb)

	_btn_new = Button.new()
	_btn_new.text = _tr("ui.btn.new_game")
	_btn_new.add_theme_font_size_override("font_size", 13)
	_btn_new.pressed.connect(func():
		_seed_counter += 1
		_start_new_campaign(_seed_counter)
	)
	top_h.add_child(_btn_new)

	_btn_save = Button.new()
	_btn_save.text = _tr("ui.btn.save")
	_btn_save.add_theme_font_size_override("font_size", 13)
	_btn_save.pressed.connect(_on_save_clicked)
	top_h.add_child(_btn_save)

	_btn_load = Button.new()
	_btn_load.text = _tr("ui.btn.load")
	_btn_load.add_theme_font_size_override("font_size", 13)
	_btn_load.pressed.connect(_on_load_clicked)
	top_h.add_child(_btn_load)

	# 2. Main 3-column Desk Layout (360 / 1120 / 440 stretch weight)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	outer.add_child(body)

	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 360.0
	left.add_theme_stylebox_override("panel", _make_style(COL_PANEL, Color(0.28, 0.27, 0.24), 1, 8))
	body.add_child(left)
	_build_left_rail(left)

	var center := PanelContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_stretch_ratio = 1120.0
	center.add_theme_stylebox_override("panel", _make_style(COL_DESK, COL_WOOD_BORDER, 2, 10))
	body.add_child(center)
	_build_center_desk(center)

	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 440.0
	right.add_theme_stylebox_override("panel", _make_style(COL_PANEL, Color(0.28, 0.27, 0.24), 1, 8))
	body.add_child(right)
	_build_right_column(right)

	# Overlay layer for red-pen ink circles & lines across main dossier, attachments, and map
	_red_pen_overlay = RedPenOverlayScript.new()
	add_child(_red_pen_overlay)

	# S3.7 Non-blocking visual juice overlay (red circles, accusation tags, strike-throughs, ink splatters, stamp imprints)
	_fx_overlay = DeskFxOverlayScript.new()
	add_child(_fx_overlay)

	# S3.7 Live Telegram Paper Strip & Delayed Consequence Callback Card (click to tear off, never blocks play)
	_live_tg_panel = PanelContainer.new()
	_live_tg_panel.visible = false
	_live_tg_panel.custom_minimum_size = Vector2(460, 0)
	_live_tg_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_live_tg_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_live_tg_panel.add_theme_stylebox_override("panel", _make_style(Color(0.96, 0.91, 0.72), Color(0.56, 0.42, 0.20), 2, 10, 2))
	var tg_hb := HBoxContainer.new()
	tg_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tg_hb.add_theme_constant_override("separation", 10)
	_tg_thumb_canvas = Control.new()
	_tg_thumb_canvas.custom_minimum_size = Vector2(68, 82)
	_tg_thumb_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tg_thumb_canvas.draw.connect(_draw_callback_thumbnail)
	tg_hb.add_child(_tg_thumb_canvas)
	var tg_vb := VBoxContainer.new()
	tg_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tg_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tg_vb.add_theme_constant_override("separation", 2)
	_tg_hdr_lbl = _mk_label("電報急條（點擊撕下）", 11, Color(0.58, 0.16, 0.12))
	_tg_hdr_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tg_link_lbl = _mk_label("", 11, Color(0.32, 0.22, 0.12), true)
	_tg_link_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_live_tg_lbl = _mk_label("", 13, Color(0.14, 0.11, 0.08), true)
	_live_tg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tg_vb.add_child(_tg_hdr_lbl)
	tg_vb.add_child(_tg_link_lbl)
	tg_vb.add_child(_live_tg_lbl)
	tg_hb.add_child(tg_vb)
	_live_tg_panel.add_child(tg_hb)
	_live_tg_panel.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_live_tg_panel.visible = false
			_live_tg_timer = 0.0
	)
	add_child(_live_tg_panel)

	# S3.7 Rotary Telephone Interrupt Overlay
	_phone_panel = RotaryPhoneScript.new()
	_phone_panel.phone_rang.connect(func():
		if _desk_audio != null:
			_desk_audio.play_phone_ring()
	)
	_phone_panel.call_resolved.connect(_on_phone_call_resolved)
	add_child(_phone_panel)

	# Persistent Inspection Handbook Overlay (toggled by Tab or top button)
	_build_handbook_overlay()
	# Opening Appointment Letter Overlay (shown before Turn 1 starts)
	_build_appointment_overlay()


func _build_left_rail(parent: PanelContainer) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	parent.add_child(vb)

	# Backgrounded 5-pool ledger cards (only show stock + alert normally; preview on hover/drag)
	_pool_header_lbl = _mk_label(_tr("ui.pool.header"), 14, COL_WARN, true)
	vb.add_child(_pool_header_lbl)
	var ledger_box := VBoxContainer.new()
	ledger_box.add_theme_constant_override("separation", 4)
	vb.add_child(ledger_box)

	for pid in DashTypes.POOL_KEYS:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, Color(0.32, 0.35, 0.38), 1, 6))
		var cvb := VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 2)
		card.add_child(cvb)
		var stock_lbl := _mk_label("%s: —" % _tr("ui.pool.%s" % pid), 13, COL_TEXT, true)
		var preview_lbl := _mk_label("", 12, Color(0.84, 0.78, 0.56), true)
		preview_lbl.visible = false
		cvb.add_child(stock_lbl)
		cvb.add_child(preview_lbl)
		ledger_box.add_child(card)
		_ledger_rows[pid] = {"card": card, "stock_lbl": stock_lbl, "preview_lbl": preview_lbl}

	# War Notes card
	var note_card := PanelContainer.new()
	note_card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, COL_WARN, 1, 6))
	var nvb := VBoxContainer.new()
	nvb.add_theme_constant_override("separation", 4)
	note_card.add_child(nvb)
	_note_header_lbl = _mk_label(_tr("ui.note.header"), 13, COL_WARN, true)
	nvb.add_child(_note_header_lbl)
	_note_info_lbl = _mk_label("", 12, COL_TEXT, true)
	nvb.add_child(_note_info_lbl)
	_issue_note_btn = Button.new()
	_issue_note_btn.text = _tr("ui.btn.issue_note")
	_issue_note_btn.add_theme_font_size_override("font_size", 12)
	_issue_note_btn.pressed.connect(_on_issue_note_clicked)
	nvb.add_child(_issue_note_btn)
	vb.add_child(note_card)

	# Logistics Map with clickable InspectableField theater nodes
	var log_card := PanelContainer.new()
	log_card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, Color(0.32, 0.35, 0.38), 1, 6))
	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 4)
	log_card.add_child(lvb)
	_log_header_lbl = _mk_label(_tr("ui.log.header"), 13, COL_TEXT, true)
	lvb.add_child(_log_header_lbl)
	_map_fields.clear()
	for node_info in THEATER_MAP_NODES:
		var mf := InspectableFieldScript.new()
		var mf_id: String = str(node_info["id"])
		mf.setup(mf_id, "前線倉庫存量", _tr(str(node_info["key"])), false)
		mf.field_clicked.connect(_on_inspectable_field_clicked)
		lvb.add_child(mf)
		_map_fields[mf_id] = mf
	_logistics_lbl = _mk_label("", 12, COL_MUTED, true)
	lvb.add_child(_logistics_lbl)
	vb.add_child(log_card)

	# Physical Wooden Trays (Pending & Archived stack thickness)
	var tray_card := PanelContainer.new()
	tray_card.add_theme_stylebox_override("panel", _make_style(COL_WOOD, COL_WOOD_BORDER, 2, 6))
	var tvb := VBoxContainer.new()
	tvb.add_theme_constant_override("separation", 4)
	tray_card.add_child(tvb)
	_pending_tray_lbl = _mk_label("待辦木盤：0 份", 12, COL_PAPER)
	_pending_stack_bar = ColorRect.new()
	_pending_stack_bar.color = COL_PAPER
	_pending_stack_bar.custom_minimum_size = Vector2(0, 12)
	_archived_tray_lbl = _mk_label("已歸檔木盤：0 份", 12, COL_PAPER)
	_archived_stack_bar = ColorRect.new()
	_archived_stack_bar.color = Color(0.76, 0.72, 0.64)
	_archived_stack_bar.custom_minimum_size = Vector2(0, 4)
	tvb.add_child(_pending_tray_lbl)
	tvb.add_child(_pending_stack_bar)
	tvb.add_child(_archived_tray_lbl)
	tvb.add_child(_archived_stack_bar)
	vb.add_child(tray_card)

	# Atmospheric Telegraph Nag banner (NEVER Game Over)
	_telegraph_panel = PanelContainer.new()
	_telegraph_panel.visible = false
	_telegraph_panel.add_theme_stylebox_override("panel", _make_style(Color(0.28, 0.16, 0.14), COL_WARN, 1, 6))
	_telegraph_lbl = _mk_label("", 12, COL_WARN, true)
	_telegraph_panel.add_child(_telegraph_lbl)
	vb.add_child(_telegraph_panel)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sp)

	_toast_lbl = _mk_label("", 13, COL_OK, true)
	vb.add_child(_toast_lbl)


func _build_center_desk(parent: PanelContainer) -> void:
	_desk_container = VBoxContainer.new()
	(_desk_container as VBoxContainer).add_theme_constant_override("separation", 8)
	parent.add_child(_desk_container)

	_briefing_panel = PanelContainer.new()
	_briefing_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_briefing_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER, Color(0.35, 0.30, 0.22), 2, 14))
	_desk_container.add_child(_briefing_panel)

	_compare_panel = PanelContainer.new()
	_compare_panel.visible = false
	_compare_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER_ATTACH, COL_WARN, 2, 10))
	var cvb := VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 4)
	_compare_panel.add_child(cvb)
	var chb := HBoxContainer.new()
	_compare_hdr_lbl = _mk_label(_tr("ui.cmp.header"), 15, COL_PAPER_TEXT)
	chb.add_child(_compare_hdr_lbl)
	var csp := Control.new()
	csp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chb.add_child(csp)
	_compare_close_btn = Button.new()
	_compare_close_btn.text = _tr("ui.btn.close_compare")
	_compare_close_btn.add_theme_font_size_override("font_size", 12)
	_compare_close_btn.pressed.connect(func(): _compare_panel.visible = false)
	chb.add_child(_compare_close_btn)
	cvb.add_child(chb)
	var lr := HBoxContainer.new()
	lr.add_theme_constant_override("separation", 12)
	_compare_left_lbl = _mk_label("", 13, COL_PAPER_TEXT, true)
	_compare_left_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compare_right_lbl = _mk_label("", 13, COL_PAPER_TEXT, true)
	_compare_right_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lr.add_child(_compare_left_lbl)
	lr.add_child(_compare_right_lbl)
	cvb.add_child(lr)
	_desk_container.add_child(_compare_panel)

	# Top Objective Banner (always visible in audit mode)
	_objective_panel = PanelContainer.new()
	_objective_panel.visible = false
	_objective_panel.add_theme_stylebox_override("panel", _make_style(Color(0.14, 0.22, 0.28), Color(0.42, 0.68, 0.85), 2, 8, 4))
	_objective_lbl = _mk_label("", 15, Color(0.95, 0.97, 1.0), true)
	_objective_panel.add_child(_objective_lbl)
	_desk_container.add_child(_objective_panel)

	# T1-T3 Deputy Tutorial Sticky Note (step-by-step, advances only when each action is completed)
	_deputy_note_panel = PanelContainer.new()
	_deputy_note_panel.visible = false
	_deputy_note_panel.add_theme_stylebox_override("panel", _make_style(Color(0.99, 0.94, 0.72), Color(0.76, 0.56, 0.16), 2, 8, 4))
	_deputy_note_lbl = _mk_label("", 14, Color(0.16, 0.12, 0.05), true)
	_deputy_note_panel.add_child(_deputy_note_lbl)
	_desk_container.add_child(_deputy_note_panel)

	# Persistent Plain-Language Inspection Explanation Note (stays visible until archived)
	_explanation_panel = PanelContainer.new()
	_explanation_panel.visible = false
	_explanation_panel.add_theme_stylebox_override("panel", _make_style(Color(0.99, 0.92, 0.90), COL_INK_RED, 2, 8, 4))
	var exp_vb := VBoxContainer.new()
	exp_vb.add_theme_constant_override("separation", 2)
	_explanation_hdr_lbl = _mk_label("查核解釋便條", 13, COL_INK_RED)
	_explanation_lbl = _mk_label("", 14, Color(0.14, 0.10, 0.08), true)
	exp_vb.add_child(_explanation_hdr_lbl)
	exp_vb.add_child(_explanation_lbl)
	_explanation_panel.add_child(exp_vb)
	_desk_container.add_child(_explanation_panel)

	# S3.7 Document-Based Applicant Presence (ID photo + handwritten note + unit seal; NO face-to-face window)
	_applicant_letter = ApplicantLetterScript.new()
	_applicant_letter.visible = false
	_applicant_letter.line_ticked.connect(func(pitch: float):
		if _desk_audio != null:
			_desk_audio.play_typewriter_tick(pitch)
	)
	_applicant_letter.pressure_slammed.connect(func():
		if _desk_audio != null:
			_desk_audio.play_table_slam()
	)
	_desk_container.add_child(_applicant_letter)

	# Lightweight Turn-End 1-sentence Telegram + Deputy Comment strip (no big blocking table)
	_turn_end_banner_lbl = _mk_label("", 12, Color(0.95, 0.86, 0.54), true)
	_turn_end_banner_lbl.visible = false
	_desk_container.add_child(_turn_end_banner_lbl)

	# Dual-Pane Physical Desk: Left = Main DossierFolder | Right = Pulled Attachment Side-by-Side
	_dual_pane_box = HBoxContainer.new()
	_dual_pane_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dual_pane_box.add_theme_constant_override("separation", 12)
	_desk_container.add_child(_dual_pane_box)

	_dossier_drop = DropZoneScript.new()
	_dossier_drop.setup(["ap_coin"])
	_dossier_drop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dossier_drop.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_drop.size_flags_stretch_ratio = 1.18
	_dossier_drop.custom_minimum_size = Vector2(460, 0)
	_dossier_drop.add_theme_stylebox_override("panel", _make_style(COL_PAPER, Color(0.36, 0.30, 0.22), 2, 12))
	_dossier_drop.token_dropped.connect(_on_dossier_coin_dropped)
	_dual_pane_box.add_child(_dossier_drop)

	_dossier_main_vb = VBoxContainer.new()
	_dossier_main_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dossier_main_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_main_vb.add_theme_constant_override("separation", 6)
	_dossier_drop.add_child(_dossier_main_vb)

	_attach_panel = PanelContainer.new()
	_attach_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_attach_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_attach_panel.size_flags_stretch_ratio = 0.82
	_attach_panel.custom_minimum_size = Vector2(360, 0)
	_attach_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER_ATTACH, Color(0.45, 0.39, 0.29), 2, 12))
	_dual_pane_box.add_child(_attach_panel)

	_attach_vb = VBoxContainer.new()
	_attach_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_attach_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_attach_vb.add_theme_constant_override("separation", 6)
	_attach_panel.add_child(_attach_vb)

	# S3.7 Physical Bribery Parcel Mat (mail parcel / courier delivery -> Private Drawer or Report Box)
	_bribe_mat = BribeMatScript.new()
	_bribe_mat.bribe_resolved.connect(_on_bribe_resolved)
	_desk_container.add_child(_bribe_mat)

	# Slide-out Disposition Stamp Tray (wooden stamp handle + contextual clips)
	_stamp_tray_panel = PanelContainer.new()
	_stamp_tray_panel.custom_minimum_size = Vector2(0, 68)
	_stamp_tray_panel.add_theme_stylebox_override("panel", _make_style(COL_WOOD, COL_WOOD_BORDER, 2, 8))
	_stamp_tray_content = HBoxContainer.new()
	_stamp_tray_content.add_theme_constant_override("separation", 10)
	_stamp_tray_panel.add_child(_stamp_tray_content)
	_desk_container.add_child(_stamp_tray_panel)

	_ending_panel = PanelContainer.new()
	_ending_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ending_panel.visible = false
	_ending_panel.add_theme_stylebox_override("panel", _make_style(COL_PAPER, COL_DANGER, 3, 18))
	_desk_container.add_child(_ending_panel)


func _build_right_column(parent: PanelContainer) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	parent.add_child(vb)

	_faction_header_lbl = _mk_label(_tr("ui.faction.header"), 14, COL_WARN, true)
	vb.add_child(_faction_header_lbl)
	vb.add_child(_mk_label("信任≥75 可用「政治保護傘」壓下抽查；＜30 會報復；＜15 會被撤職。", 10, COL_MUTED, true))
	for fid in DashTypes.FACTION_KEYS:
		var fdrop := DropZoneScript.new()
		fdrop.setup(["blackmail"])
		fdrop.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, Color(0.32, 0.35, 0.38), 1, 6))
		var target_fid: String = fid
		fdrop.token_dropped.connect(func(_d: Dictionary):
			if _engine.factions.spend_blackmail(target_fid):
				_status_msg = "已動用黑料抵銷／施壓 %s" % _tr("ui.faction.%s" % target_fid)
				_refresh_all()
		)
		var fvb := VBoxContainer.new()
		fvb.add_theme_constant_override("separation", 3)
		fdrop.add_child(fvb)
		var hdr := HBoxContainer.new()
		var flbl := _mk_label(_tr("ui.faction.%s" % fid), 13, COL_TEXT)
		flbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var badge := _mk_label(_tr("ui.dev.ok"), 13, COL_MUTED)
		hdr.add_child(flbl)
		hdr.add_child(badge)
		fvb.add_child(hdr)

		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = 100
		bar.custom_minimum_size = Vector2(0, 16)
		bar.show_percentage = false
		fvb.add_child(bar)

		var tick_lbl := _mk_label(_tr("ui.faction.scale"), 11, COL_MUTED)
		fvb.add_child(tick_lbl)

		var umb_btn := Button.new()
		umb_btn.text = _tr("ui.btn.umbrella")
		umb_btn.tooltip_text = "當信任度達 75 且正被調查時，花 20 信任度請這一方出面壓下審查。"
		umb_btn.add_theme_font_size_override("font_size", 12)
		umb_btn.pressed.connect(func():
			if _engine.factions.use_umbrella(target_fid):
				_status_msg = _tr("ui.msg.umbrella_ok") % _tr("ui.faction.%s" % target_fid)
				_refresh_all()
		)
		fvb.add_child(umb_btn)
		vb.add_child(fdrop)
		_faction_bars[fid] = {"bar": bar, "lbl": flbl, "badge": badge, "tick_lbl": tick_lbl, "umb_btn": umb_btn}

	# Draggable Blackmail Folder
	_blackmail_card = DraggableTokenScript.new()
	_blackmail_card.setup("blackmail", "黑料夾 (0) — 可拖出抵銷", Color(0.24, 0.16, 0.16), COL_DANGER, COL_TEXT)
	_blackmail_card.tooltip_text = "查假帳抓到的把柄，可拖到上方某一方身上抵銷不滿、避免報復。"
	vb.add_child(_blackmail_card)
	vb.add_child(_mk_label("黑料夾：查假帳抓到的把柄，拖到某一方身上可壓下報復。", 10, COL_MUTED, true))

	var dev_card := PanelContainer.new()
	dev_card.add_theme_stylebox_override("panel", _make_style(COL_PANEL_ALT, COL_DANGER, 1, 6))
	var dev_vb := VBoxContainer.new()
	dev_vb.add_theme_constant_override("separation", 2)
	_dev_chip_lbl = _mk_label("", 12, COL_TEXT, true)
	dev_vb.add_child(_dev_chip_lbl)
	dev_vb.add_child(_mk_label("偏差率：做假或放水累積的破綻比例，太高會被逮捕。", 10, COL_MUTED, true))
	dev_card.add_child(dev_vb)
	vb.add_child(dev_card)

	# Evidence Drawer (pull-out history, war notes, anchors, system)
	_evidence_tabs = TabContainer.new()
	_evidence_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_evidence_tabs.add_theme_font_size_override("font_size", 12)
	vb.add_child(_evidence_tabs)

	var t_audit_scroll := ScrollContainer.new()
	t_audit_scroll.name = _tr("ui.tab.audit")
	_ev_audit_list = VBoxContainer.new()
	_ev_audit_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_audit_scroll.add_child(_ev_audit_list)
	_evidence_tabs.add_child(t_audit_scroll)

	var t_notes_scroll := ScrollContainer.new()
	t_notes_scroll.name = _tr("ui.tab.notes")
	_ev_notes_lbl = _mk_label("", 12, COL_TEXT, true)
	_ev_notes_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_notes_scroll.add_child(_ev_notes_lbl)
	_evidence_tabs.add_child(t_notes_scroll)

	var t_anc_scroll := ScrollContainer.new()
	t_anc_scroll.name = _tr("ui.tab.anchors")
	var anc_vb := VBoxContainer.new()
	anc_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	anc_vb.add_theme_constant_override("separation", 4)
	anc_vb.add_child(_mk_label("關鍵人物處境：記錄前線與後方幾位受你批示影響的人。", 10, COL_MUTED, true))
	_ev_anchors_lbl = _mk_label("", 12, COL_TEXT, true)
	_ev_anchors_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	anc_vb.add_child(_ev_anchors_lbl)
	t_anc_scroll.add_child(anc_vb)
	_evidence_tabs.add_child(t_anc_scroll)

	var t_sys_scroll := ScrollContainer.new()
	t_sys_scroll.name = _tr("ui.tab.system")
	_ev_sys_lbl = _mk_label("", 12, COL_TEXT, true)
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
	_appointment_done = false
	_handbook_open = false
	_doc2_hint_shown = false
	_desk_events.streak = 0
	_desk_events.best_streak = 0
	_desk_events.unlocked_badges.clear()
	_desk_events.phone_triggered_turn = -1
	_desk_events.bribe_offered_keys.clear()
	_consequences.reset()
	_bribe_active_for_doc = -1
	_last_loaded_doc_key = ""
	_turn_end_summary_text = ""
	_active_callback_rec = {}
	if _fx_overlay != null:
		_fx_overlay.clear_all()
	if _phone_panel != null:
		_phone_panel.force_dismiss()
	if _bribe_mat != null:
		_bribe_mat.dismiss()
	if _live_tg_panel != null:
		_live_tg_panel.visible = false
	_refresh_streak_ui()
	_begin_next_turn()
	_ui_mode = "appointment"
	_refresh_all()


func _begin_next_turn() -> void:
	_turn_start_data = _engine.begin_turn()
	_decisions.clear()
	for _d in _engine.current_docs:
		_decisions.append({"quota_pct": 60, "falsify_tag": "none", "force_downgrade": false, "cancel_retaliation": false})
	_verifier.reset_turn(_engine.current_docs.size())
	_quota_picked_docs.clear()
	_selected_doc_idx = 0
	_bribe_active_for_doc = -1
	_last_loaded_doc_key = ""
	_select_default_attachment_for_doc()
	_revision_popup_open = false
	_hover_quota = -1
	_stamp_dragging = false
	_selected_field_a = ""
	_stall_seconds = 0.0
	_doc_idle_seconds = 0.0
	_ui_mode = "briefing"
	_status_msg = _tr("ui.msg.turn_started")
	if _bribe_mat != null:
		_bribe_mat.dismiss()
	if _phone_panel != null:
		_phone_panel.force_dismiss()
	# Collect delayed consequence callbacks scheduled for this turn
	var due_cbs: Array[Dictionary] = _consequences.collect_due_callbacks(_engine.current_turn)
	if not due_cbs.is_empty():
		_show_callback_card(due_cbs[due_cbs.size() - 1])
	_refresh_all()


func _select_default_attachment_for_doc() -> void:
	_active_attachment_page_id = ""
	if _engine == null or _selected_doc_idx >= _engine.current_docs.size():
		return
	var pages: Array = _engine.current_docs[_selected_doc_idx].get("pages", []) as Array
	for p in pages:
		var pd: Dictionary = p as Dictionary
		if str(pd.get("kind", "")) == "attachment":
			_active_attachment_page_id = str(pd.get("page_id", ""))
			return


func _toggle_red_pen_mode() -> void:
	_red_pen_mode = not _red_pen_mode
	_selected_field_a = ""
	if _red_pen_btn != null:
		_red_pen_btn.button_pressed = _red_pen_mode
		_red_pen_btn.text = "紅筆標記 [開]" if _red_pen_mode else "紅筆標記 [關]"
	_status_msg = "紅筆模式已開啟：先點主表可疑欄位，再點右側證據或左側前線倉庫存量連線（免費）" if _red_pen_mode else "已退出紅筆模式"
	if _toast_lbl != null:
		_toast_lbl.text = _status_msg
	_refresh_field_highlights()
	_update_objective_and_tutorial()


func _get_field_human_label(field_id: String) -> String:
	if _field_registry.has(field_id):
		var node: InspectableField = _field_registry[field_id] as InspectableField
		if is_instance_valid(node) and node.label_text != "":
			return node.label_text
	var fallback_map: Dictionary = {
		"main.doc_no": "撥付批號",
		"main.date": "申請日期",
		"main.unit": "受領番號",
		"main.station": "駐防戰區",
		"main.demand": "燃油需求",
		"main.unit_price": "核報單價",
		"main.signature": "簽章欄",
		"main.waive_stamp": "免審註記",
		"wire.fuel_demand": "燃油需求",
		"wire.station": "駐防戰區",
		"wire.static_marker": "駐防戰區",
		"wire.tu_note": "運輸量",
		"receipt.unit": "受領番號",
		"receipt.last_entry": "撥付批號",
		"bom.unit_code": "受領番號",
		"bom.item": "受領番號",
		"bom.pu_cap": "工廠產能",
		"infl.tier": "價格時期",
		"infl.unit_price_cap": "核報單價",
	}
	if fallback_map.has(field_id):
		return str(fallback_map[field_id])
	if field_id.begins_with("map."):
		return DossierVerifier.get_theater_label(field_id.substr(4), _lang)
	return "欄位"


func _on_inspectable_field_clicked(field_id: String, _node_ref: InspectableField) -> void:
	if _ui_mode != "audit" or _engine.current_docs.is_empty():
		return
	_stall_seconds = 0.0
	_doc_idle_seconds = 0.0
	if not _red_pen_mode:
		_status_msg = "提示：右鍵或點上方「紅筆標記」開啟雙點連線查驗（免費）"
		_toast_lbl.text = _status_msg
		return
	if _selected_field_a == "":
		_selected_field_a = field_id
		_status_msg = "已選取「%s」— 請再點右側證據同名欄位完成紅筆連線" % _get_field_human_label(field_id)
		_refresh_field_highlights()
		_toast_lbl.text = _status_msg
		return
	if _selected_field_a == field_id:
		_selected_field_a = ""
		_refresh_field_highlights()
		return

	var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
	var clue: Dictionary = _verifier.build_clue_display_bundle(_engine, doc, _selected_doc_idx, _lang)
	var check_doc: Dictionary = doc
	var override_pairs: Array = clue.get("override_pairs", []) as Array
	if not override_pairs.is_empty():
		check_doc = doc.duplicate(true)
		check_doc["discrepancy_pairs"] = override_pairs
	var res: Dictionary = _verifier.submit_red_pen_link(_selected_doc_idx, check_doc, _selected_field_a, field_id)
	var first_field_id: String = _selected_field_a
	_selected_field_a = ""
	if bool(res.get("matched", false)):
		doc["inspected"] = true
		var note_dict: Dictionary = _verifier.build_explanation_note(_engine, doc, _selected_doc_idx, _lang)
		note_dict["source"] = "red_pen"
		_verifier.set_explanation_note(_selected_doc_idx, note_dict)
		var cat: String = str(res.get("category", ""))
		var cat_zh: String = DossierVerifier.get_flaw_label(cat, _lang)
		var tag_info: Dictionary = _desk_events.build_accusation_tag(cat, clue, _lang)
		_status_msg = "紅筆標記命中！問題：%s——請選擇處置方式並蓋章歸檔" % cat_zh
		if _desk_audio != null:
			_desk_audio.play_hitstop_ping()
			_desk_audio.play_pen_scratch()
		discrepancy_found.emit(_selected_doc_idx, cat, str(tag_info.get("tag", cat_zh)))
		_maybe_offer_bribe_for_current_doc(true)
		call_deferred("_spawn_discrepancy_pair", first_field_id, field_id, str(tag_info.get("tag", cat_zh)), str(tag_info.get("replacement", "")))
	else:
		_status_msg = "這兩欄沒有矛盾，線條轉灰、座鐘前進 +30 分（不扣信任）"
	if _verifier.is_late_afternoon():
		_verifier.trigger_telegraph_nag("電報催辦：時鐘已過 16:00，請加速完成今日申請單歸檔。")
	call_deferred("_refresh_all")


func _on_dossier_coin_dropped(data: Dictionary) -> void:
	if _ui_mode != "audit" or str(data.get("kind", "")) != "ap_coin":
		return
	_stall_seconds = 0.0
	_doc_idle_seconds = 0.0
	var res: Dictionary = _verifier.apply_coin_fallback(_engine, _selected_doc_idx, _lang)
	if not bool(res.get("ok", false)):
		_status_msg = "無法使用查核機會：%s" % str(res.get("reason", ""))
	elif bool(res.get("clean_stamp", false)):
		_status_msg = "查核完成：核對無誤，已蓋「核對無誤」藍章！請看上方解釋便條。"
		_play_stamp_thud()
		_update_applicant_dispatch("clean", "neutral")
	else:
		_status_msg = "查核完成：已圈出矛盾並貼上解釋便條，請看上方說明後選處置！"
		if _desk_audio != null:
			_desk_audio.play_hitstop_ping()
			_desk_audio.play_pen_scratch()
		var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
		var clue: Dictionary = _verifier.build_clue_display_bundle(_engine, doc, _selected_doc_idx, _lang)
		var cat: String = str(doc.get("flaw_type", ""))
		var pair_a: String = ""
		var pair_b: String = ""
		var pairs: Array = clue.get("override_pairs", []) as Array
		if not pairs.is_empty():
			var p0: Dictionary = pairs[0] as Dictionary
			pair_a = str(p0.get("a", p0.get("field_a", "")))
			pair_b = str(p0.get("b", p0.get("field_b", "")))
			if cat == "" or cat == "none":
				cat = str(p0.get("category", "overdesign"))
		else:
			var dpairs: Array = doc.get("discrepancy_pairs", []) as Array
			if not dpairs.is_empty():
				var d0: Dictionary = dpairs[0] as Dictionary
				pair_a = str(d0.get("a", d0.get("field_a", "")))
				pair_b = str(d0.get("b", d0.get("field_b", "")))
		if cat == "" or cat == "none":
			cat = "overdesign"
		if pair_a == "":
			match cat:
				"overdesign":
					pair_a = "main.demand"
					pair_b = "wire.fuel_demand"
				"static_inflated", "black_market":
					pair_a = "main.unit_price"
					pair_b = "infl.unit_price_cap"
				"ghost_unit":
					pair_a = "main.unit"
					pair_b = "bom.unit_code"
				_:
					pair_a = "main.doc_no"
					pair_b = "receipt.last_entry"
		var tag_info: Dictionary = _desk_events.build_accusation_tag(cat, clue, _lang)
		discrepancy_found.emit(_selected_doc_idx, cat, str(tag_info.get("tag", "")))
		_maybe_offer_bribe_for_current_doc(true)
		_refresh_all()
		call_deferred("_spawn_discrepancy_pair", pair_a, pair_b, str(tag_info.get("tag", "")), str(tag_info.get("replacement", "")))
		return
	_refresh_all()


func _on_signature_stamp_dropped(data: Dictionary) -> void:
	if _ui_mode != "audit" or str(data.get("kind", "")) != "stamp":
		return
	_stall_seconds = 0.0
	_stamp_dragging = false
	var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
	if not _verifier.is_stamp_unlocked(_selected_doc_idx):
		_status_msg = "尚未解鎖處置章：請先紅筆舉證、拖入「查核機會」，或按「無證強制解鎖」"
		_toast_lbl.text = _status_msg
		return

	# Wrongful dispatch -5 trust ONLY if player forced unverified flawed doc
	var penalty: int = _verifier.apply_wrongful_dispatch_penalty(
		_engine.factions, _selected_doc_idx, doc, _engine.ctx.calendar.is_despair_mode(_engine.current_turn)
	)

	var dec: Dictionary = _decisions[_selected_doc_idx]
	var qv: int = int(dec.get("quota_pct", 60))
	var offset := Vector2(_rng_fx.randf_range(-3.0, 3.0), _rng_fx.randf_range(-3.0, 3.0))
	var rot_deg: float = _rng_fx.randf_range(-3.0, 3.0)
	_last_stamp_tilt = rot_deg
	_verifier.archive_doc(_selected_doc_idx, qv, offset, rot_deg, dec)
	if _desk_audio != null:
		_desk_audio.play_stamp_thud()
	else:
		_play_stamp_thud()

	# Color-coded stamp slam (1.15x lift -> 0.08s slam -> 3px screen shake -> ink splatter)
	var smeta: Dictionary = _get_disposition_stamp_meta(qv)
	var stamp_col: Color = smeta["color"] as Color
	var stamp_label: String = str(smeta["label"])
	if _fx_overlay != null:
		_fx_overlay.spawn_stamp_fx(_dossier_drop.global_position + _dossier_drop.size * 0.52, stamp_label, stamp_col, rot_deg)
	_dossier_drop.pivot_offset = _dossier_drop.size * 0.5
	var tw := create_tween()
	tw.tween_property(_dossier_drop, "scale", Vector2(0.96, 0.96), 0.08)
	tw.tween_property(_dossier_drop, "scale", Vector2.ONE, 0.09)
	_play_screen_shake(3.0, 0.14)

	# Determine accuracy for brass mechanical streak counter (zero core edits)
	var has_flaw: bool = (str(doc.get("flaw_type", "none")) != "none")
	var accurate: bool = (penalty == 0) and ((has_flaw and qv < 100) or ((not has_flaw) and qv >= 60))
	var streak_res: Dictionary = _desk_events.record_accuracy(accurate)
	if _desk_audio != null and accurate:
		_desk_audio.play_brass_click()
	_refresh_streak_ui()
	var new_badge: String = str(streak_res.get("new_badge", ""))

	# Register delayed consequence callback (1-3 turns later with original slip thumbnail)
	var clue: Dictionary = _verifier.build_clue_display_bundle(_engine, doc, _selected_doc_idx, _lang)
	var batch_code: String = str(clue.get("batch_code", "DOC-%d" % _selected_doc_idx))
	var field_vals: Dictionary = _verifier.get_doc_field_display_map(_engine, doc, _lang, _selected_doc_idx)
	var unit_name: String = str(field_vals.get("main.unit", "前線部隊"))
	var theater_key: String = str(doc.get("theater", "east_center"))
	_consequences.register_disposition(
		_engine.current_turn,
		_selected_doc_idx,
		batch_code,
		unit_name,
		theater_key,
		qv,
		has_flaw,
		not has_flaw,
		stamp_label,
		stamp_col,
		_engine.ctx.master_seed
	)

	order_resolved.emit(_selected_doc_idx, qv, accurate)

	# Live telegram consequence strip (1.5s delay after key disposition)
	var tg_key: String = "approve_clean"
	if has_flaw and qv == 100:
		tg_key = "approve_flaw"
	elif has_flaw and qv == 0:
		tg_key = "reject_flaw"
	elif qv < 100:
		tg_key = "reduce_fuel" if str(doc.get("flaw_type", "")) == "overdesign" else "reduce_price"
	_pending_tg_text = _desk_events.build_telegram(tg_key, _engine, _lang, _selected_doc_idx)
	_pending_tg_delay = 1.5

	if penalty != 0:
		_status_msg = "已歸檔（未舉證錯殺 %d 信任）！座鐘 +1.5h" % penalty
	elif new_badge != "":
		_status_msg = "已蓋「%s」並歸檔！解鎖紙質嘉獎章：【%s】" % [stamp_label, new_badge]
	else:
		_status_msg = "已蓋「%s」並滑入已歸檔木盤！座鐘 +1.5h" % stamp_label

	if _verifier.is_late_afternoon():
		_verifier.trigger_telegraph_nag("電報催辦：時鐘已過 16:00，總部催促結算（無強制結束）。")

	# 70% deterministic rotary phone interrupt after completing the 1st order of the turn
	if _desk_events.should_trigger_phone(_engine, _verifier.get_archived_count()) and _phone_panel != null:
		var ev_data: Dictionary = _desk_events.pick_phone_event(_engine)
		if not ev_data.is_empty():
			_phone_panel.start_ring(ev_data, _lang)

	_revision_popup_open = false
	_hover_quota = -1
	_selected_field_a = ""
	_bribe_active_for_doc = -1
	if _bribe_mat != null:
		_bribe_mat.dismiss()

	if _verifier.all_archived(_engine.current_docs.size()):
		call_deferred("_on_lock_and_settle")
	else:
		_selected_doc_idx = _verifier.get_next_unarchived_index(_engine.current_docs.size(), _selected_doc_idx)
		_select_default_attachment_for_doc()
		call_deferred("_refresh_all")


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
		_verifier.reset_turn(_engine.current_docs.size())
		_status_msg = _tr("ui.msg.loaded")
		_refresh_all()
	else:
		_status_msg = _tr("ui.msg.load_fail") % str(res.get("reason", ""))
		_refresh_all()


func _on_lock_and_settle() -> void:
	var comm_spend: int = 0
	if _engine.ctx.calendar.is_audit_turn(_engine.current_turn):
		if _engine.factions.preview_deviation_pct() > _engine.ctx.get_mod_int("audit_pass_max_pct", 5):
			comm_spend = mini(_engine.factions.commendation_tokens, _engine.ctx.get_mod_int("commendation_max_per_audit", 2))
	var tg_line: String = _desk_events.build_telegram("approve_clean", _engine, _lang, 0)
	var dep_line: String = _desk_events.build_deputy_comment(_engine, _lang)
	_turn_end_summary_text = "%s　%s" % [tg_line, dep_line]
	_last_settlement = _engine.stamp_and_settle_turn(_decisions, comm_spend)
	if bool(_last_settlement.get("campaign_finished", false)):
		_ui_mode = "ending"
	elif not (_last_settlement.get("audit_result", {}) as Dictionary).is_empty():
		_ui_mode = "audit_result"
	else:
		_begin_next_turn()
		return
	_refresh_all()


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
	_top_audit_lbl.text = (_tr("ui.top.audit_in") % next_audit) if next_audit > 0 else _tr("ui.top.audit_due")
	_top_clock_lbl.text = "座鐘 %s" % _verifier.format_clock()

	# Rebuild draggable Check Chance tokens (plain language: 查核機會（剩餘次數）)
	for ch in _coin_tray.get_children():
		ch.queue_free()
	var max_ap: int = _engine.ctx.get_mod_int("base_ap", 2)
	for i in range(max_ap):
		var active: bool = i < _engine.ap_remaining
		var coin := DraggableTokenScript.new()
		coin.setup(
			"ap_coin",
			"查核機會" if active else "已用完",
			COL_COIN if active else Color(0.28, 0.25, 0.22),
			Color(0.95, 0.78, 0.36) if active else Color(0.42, 0.40, 0.36),
			COL_PAPER if active else COL_MUTED
		)
		coin.tooltip_text = "拖曳至申請單上，自動找出矛盾並貼上白話解釋便條（剩餘 %d / %d 次）" % [_engine.ap_remaining, max_ap]
		coin.set_enabled(active and _ui_mode == "audit")
		_coin_tray.add_child(coin)

	# Left rail: backgrounded 5-pool cards (arithmetic ONLY visible during hover/drag!)
	var preview_map: Dictionary = _refresh_ledger_preview_only()

	# War notes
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
	_issue_note_btn.disabled = _engine.campaign_finished or _engine.factions.note_ban_turns_remaining > 0

	# Logistics map node state (respects OKH retaliation hide rule)
	var hide_lights: bool = _engine.factions.okh_retaliation_active
	var tu_rem: int = int((preview_map["tu"] as Dictionary)["remaining"])
	for mf_id in _map_fields.keys():
		var mf: InspectableField = _map_fields[mf_id] as InspectableField
		mf.set_red_pen_active(_red_pen_mode)
		if hide_lights:
			mf.set_highlight_state("wrong")
	_logistics_lbl.text = _tr("ui.log.hidden") if hide_lights else ("運力警戒：%s" % ("吃緊" if tu_rem < 20 else "暢通"))

	# Wooden trays thickness
	var total_docs: int = _engine.current_docs.size()
	var arch_n: int = _verifier.get_archived_count()
	var pend_n: int = maxi(0, total_docs - arch_n)
	_pending_tray_lbl.text = "待辦木盤：%d 份" % pend_n
	_pending_stack_bar.custom_minimum_size = Vector2(0, maxi(4, pend_n * 6))
	_archived_tray_lbl.text = "已歸檔木盤：%d 份" % arch_n
	_archived_stack_bar.custom_minimum_size = Vector2(0, maxi(4, arch_n * 6))

	_update_telegraph_banner()
	_toast_lbl.text = _status_msg

	# Right column: Factions + Blackmail Folder
	for fid in DashTypes.FACTION_KEYS:
		var info: Dictionary = _faction_bars[fid]
		var val: int = _engine.factions.get_trust(fid)
		(info["bar"] as ProgressBar).value = val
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
		(info["umb_btn"] as Button).disabled = not (_engine.factions.can_use_umbrella(fid) and _engine.factions.under_investigation)

	var bm_cnt: int = _engine.factions.get_total_blackmail()
	_blackmail_card.set_label_text("黑料夾 (%d) — 可拖至派系抵銷" % bm_cnt)
	_blackmail_card.set_enabled(bm_cnt > 0)

	_dev_chip_lbl.text = _tr("ui.dev.chip") % [
		_engine.factions.preview_deviation_pct(),
		bm_cnt,
		_engine.factions.commendation_tokens,
		_tr("ui.dev.inv") if _engine.factions.under_investigation else _tr("ui.dev.ok"),
	]

	_refresh_evidence_drawer()
	_refresh_center()


func _set_hover_quota_preview(qv: int) -> void:
	_hover_quota = qv
	_refresh_ledger_preview_only()


func _set_stamp_drag_preview(active: bool) -> void:
	_stamp_dragging = active
	_refresh_ledger_preview_only()


func _refresh_ledger_preview_only() -> Dictionary:
	var show_preview: bool = (_hover_quota >= 0) or _stamp_dragging
	var preview_map: Dictionary = _verifier.build_projected_pool_preview(
		_engine, _decisions, _selected_doc_idx if _hover_quota >= 0 else -1, _hover_quota
	)
	for pid in DashTypes.POOL_KEYS:
		var pinfo: Dictionary = preview_map[pid]
		var alert: String = str(pinfo["alert"])
		var alert_zh: String = "充足" if alert == "ok" else ("警戒" if alert == "warn" else "赤字!")
		var row: Dictionary = _ledger_rows[pid]
		var slbl: Label = row["stock_lbl"]
		var plbl: Label = row["preview_lbl"]
		slbl.text = "%s：%d  [%s]" % [_tr("ui.pool.%s" % pid), int(pinfo["avail"]), alert_zh]
		slbl.add_theme_color_override("font_color", COL_DANGER if alert == "danger" else (COL_WARN if alert == "warn" else COL_TEXT))
		plbl.visible = show_preview
		if show_preview:
			plbl.text = "┄ 預扣 %d  |  鉛筆結餘 %d" % [int(pinfo["allocated"]), int(pinfo["remaining"])]
	return preview_map


func _update_telegraph_banner() -> void:
	if _verifier.last_telegraph_reason != "":
		_telegraph_panel.visible = true
		_telegraph_lbl.text = _verifier.last_telegraph_reason
	else:
		_telegraph_panel.visible = false


func _refresh_evidence_drawer() -> void:
	for ch in _ev_audit_list.get_children():
		ch.queue_free()
	var start_i: int = maxi(0, _engine.audit_log.size() - 20)
	for i in range(_engine.audit_log.size() - 1, start_i - 1, -1):
		var e: Dictionary = _engine.audit_log[i]
		var doc_id: String = str(e.get("source_doc_id", ""))
		var b := Button.new()
		b.text = "T%d %s | %s" % [int(e.get("issued_turn", 0)), doc_id, str(e.get("decision_stamp", ""))]
		b.add_theme_font_size_override("font_size", 11)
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
		a_lines.append("• %s — %s\n  %s" % [
			_tr("anc.%s.role" % aid, aid),
			_tr("ui.anc_state.%s" % st_key, st_key),
			_tr("anc.%s.msg_%s" % [aid, st_key], ""),
		])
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
	if _appointment_panel != null:
		_appointment_panel.visible = (_ui_mode == "appointment")
	if _handbook_panel != null:
		_handbook_panel.visible = _handbook_open
	_briefing_panel.visible = (_ui_mode == "briefing" or _ui_mode == "audit_result")
	_dual_pane_box.visible = (_ui_mode == "audit")
	_stamp_tray_panel.visible = (_ui_mode == "audit" or _ui_mode == "audit_result")
	_ending_panel.visible = (_ui_mode == "ending")
	if _objective_panel != null:
		_objective_panel.visible = (_ui_mode == "audit")
	if _deputy_note_panel != null and _ui_mode != "audit":
		_deputy_note_panel.visible = false
	if _explanation_panel != null and _ui_mode != "audit":
		_explanation_panel.visible = false
	if _applicant_letter != null:
		_applicant_letter.visible = (_ui_mode == "audit" and not _engine.current_docs.is_empty())
	if _bribe_mat != null and (_ui_mode != "audit" or _bribe_active_for_doc != _selected_doc_idx):
		_bribe_mat.visible = false
	if _turn_end_banner_lbl != null:
		_turn_end_banner_lbl.visible = (_ui_mode == "audit" and _turn_end_summary_text != "")
		_turn_end_banner_lbl.text = _turn_end_summary_text

	_field_registry.clear()
	for mf_id in _map_fields.keys():
		_field_registry[mf_id] = _map_fields[mf_id]

	if _ui_mode == "appointment":
		_red_pen_overlay.clear_segments()
	elif _ui_mode == "briefing":
		_red_pen_overlay.clear_segments()
		_build_briefing_content()
	elif _ui_mode == "audit_result":
		_red_pen_overlay.clear_segments()
		_build_audit_result_content()
	elif _ui_mode == "audit":
		_build_dual_pane_dossier()
		_build_stamp_tray()
		_update_objective_and_tutorial()
		if not _engine.current_docs.is_empty():
			var dkey: String = "%d:%d" % [_engine.current_turn, _selected_doc_idx]
			if _last_loaded_doc_key != dkey:
				_last_loaded_doc_key = dkey
				_active_presenter_id = _desk_events.get_presenter_id(_engine, _selected_doc_idx)
				order_loaded.emit(_selected_doc_idx, _active_presenter_id)
		call_deferred("_redraw_red_pen_links")
	elif _ui_mode == "ending":
		_red_pen_overlay.clear_segments()
		_build_ending_content()


func _update_objective_and_tutorial() -> void:
	if _objective_panel == null or _deputy_note_panel == null or _engine == null:
		return
	var total_docs: int = _engine.current_docs.size()
	var arch_n: int = _verifier.get_archived_count()
	_objective_panel.visible = (_ui_mode == "audit")
	_objective_lbl.text = "今天要審 %d 份申請單（已蓋章 %d / %d）— ① 找同名欄位比數字　② 紅筆連兩端（或拖「查核機會」）　③ 選處置並拖印章到簽章欄" % [total_docs, arch_n, total_docs]

	# Persistent plain-language Explanation Note (stays visible until archived)
	if _explanation_panel != null:
		var exp_note: Dictionary = _verifier.get_explanation_note(_selected_doc_idx)
		var exp_txt: String = str(exp_note.get("text", "")).strip_edges()
		if _ui_mode == "audit" and exp_txt != "":
			var is_clean: bool = bool(exp_note.get("is_clean", false))
			_explanation_panel.visible = true
			_explanation_panel.add_theme_stylebox_override("panel", _make_style(
				Color(0.90, 0.95, 0.99) if is_clean else Color(0.99, 0.92, 0.90),
				COL_INK_BLUE if is_clean else COL_INK_RED,
				2, 8, 4
			))
			_explanation_hdr_lbl.text = "查核解釋便條：核對無誤" if is_clean else "查核解釋便條：發現矛盾"
			_explanation_hdr_lbl.add_theme_color_override("font_color", COL_INK_BLUE if is_clean else COL_INK_RED)
			_explanation_lbl.text = exp_txt
		else:
			_explanation_panel.visible = false

	var show_tut: bool = (_ui_mode == "audit" and _engine.current_turn <= 3)
	_deputy_note_panel.visible = show_tut
	if not show_tut or _engine.current_docs.is_empty():
		return

	var unlocked: bool = _verifier.is_stamp_unlocked(_selected_doc_idx)
	var picked_q: bool = bool(_quota_picked_docs.get(_selected_doc_idx, false))

	# Guaranteed Demo Order #1 (T1 doc 0: Fuel 60 vs 30, 3-step guided tutorial)
	if _engine.current_turn == 1 and _selected_doc_idx == 0:
		if not unlocked and not _red_pen_mode:
			_deputy_note_lbl.text = "副手便條（第1單示範 · 1/3 看兩欄）：主表【燃油需求】寫 60 千噸，但右側配額電報【燃油需求】上限只有 30 千噸（閃爍欄位）！請點上方「紅筆標記」或按右鍵。"
		elif not unlocked and _red_pen_mode:
			_deputy_note_lbl.text = "副手便條（第1單示範 · 2/3 紅筆連線）：先點主表閃爍的【燃油需求】60 千噸，再點右側配額電報【燃油需求】上限 30 千噸！"
		elif not picked_q:
			_deputy_note_lbl.text = "副手便條（第1單示範 · 3/3 選核減）：找到了！超額浮報 30 千噸。請點下方「核減撥付」（其餘按鈕暫時反灰），再把底部木柄印章拖到簽章欄。"
		else:
			_deputy_note_lbl.text = "副手便條（第1單示範 · 完成）：已選「核減撥付」！把底部木柄印章拖到主表「簽章欄」放開即可歸檔。"
		return

	# Guided Practice Order #2 (T1 doc 1: Unit price 20 vs 10, NO auto-highlight, 20s idle hint)
	if _engine.current_turn == 1 and _selected_doc_idx == 1:
		if _doc2_hint_shown and not unlocked:
			_deputy_note_lbl.text = "副手小提示（第2單照做）：翻看右側「軍需價目表」分頁，比對同名欄位【核報單價】（20 vs 10 百萬馬克）。也可以拖曳上方「查核機會」自動幫你標出來！"
		elif not unlocked:
			_deputy_note_lbl.text = "副手便條（第2單照做）：這一單換你自己找！一樣先找同名欄位再比數字；需要幫忙可拖曳上方「查核機會」或按 Tab 看《查核手冊》。"
		elif not picked_q:
			_deputy_note_lbl.text = "副手便條（第2單照做）：已經查核完成！請看上方解釋便條，點選下方三種處置之一。"
		else:
			_deputy_note_lbl.text = "副手便條（第2單照做）：已選處置！把底部木柄印章拖到主表「簽章欄」放開歸檔。"
		return

	# General T1-T3 sticky note
	if not unlocked and not _red_pen_mode:
		_deputy_note_lbl.text = "副手便條：先找主表與右側附件的同名欄位比數字；點「紅筆標記」（右鍵）連線，或拖曳「查核機會」自動查核。"
	elif not unlocked and _red_pen_mode:
		_deputy_note_lbl.text = "副手便條：紅筆已開啟！依序點擊主表欄位與右側同名欄位連線。"
	elif not picked_q:
		_deputy_note_lbl.text = "副手便條：處置章已解鎖！請依上方解釋便條與存量狀況，點選「核減撥付 / 駁回並追回 / 照單放行」。"
	else:
		_deputy_note_lbl.text = "副手便條：已批示！把底部托盤的「木柄處置章」拖到主表「簽章欄」放開即可歸檔。"


func _build_briefing_content() -> void:
	for ch in _briefing_panel.get_children():
		ch.queue_free()
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_briefing_panel.add_child(vb)

	vb.add_child(_mk_label(_tr("ui.brief.title") % [_engine.current_turn, _engine.ctx.calendar.get_ym(_engine.current_turn)], 22, COL_PAPER_TEXT))
	vb.add_child(_mk_label("操作提示：左主申請單、右證據並排，找同名欄位比數字；右鍵開紅筆雙點連線（免費）；或拖「查核機會」自動找出矛盾並貼解釋便條；再選核減撥付／駁回並追回／照單放行，把木柄印章拖到簽章欄歸檔。", 13, Color(0.28, 0.24, 0.18), true))

	var due: Array = _turn_start_data.get("due_events", [])
	vb.add_child(_mk_label(_tr("ui.brief.due_hdr") % due.size(), 16, COL_PAPER_TEXT))
	if due.is_empty():
		vb.add_child(_mk_label(_tr("ui.brief.none"), 14, Color(0.35, 0.35, 0.35)))
	else:
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var dvb := VBoxContainer.new()
		dvb.add_theme_constant_override("separation", 6)
		for evt in due:
			var hb := HBoxContainer.new()
			var src_id: String = str(evt.get("source_doc_id", ""))
			var txt := _mk_label("• [%s] %s [當年印痕]" % [str(evt.get("trigger_type", "")), src_id], 13, COL_PAPER_TEXT, true)
			txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(txt)
			var cmp := Button.new()
			cmp.text = _tr("ui.btn.view_source")
			cmp.add_theme_font_size_override("font_size", 12)
			cmp.pressed.connect(func(): _open_audit_comparison(src_id))
			hb.add_child(cmp)
			dvb.add_child(hb)
		scroll.add_child(dvb)
		vb.add_child(scroll)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sp)

	var go_btn := Button.new()
	go_btn.text = _tr("ui.btn.enter_audit")
	go_btn.custom_minimum_size = Vector2(0, 48)
	go_btn.add_theme_font_size_override("font_size", 16)
	go_btn.pressed.connect(func():
		_ui_mode = "audit"
		_stall_seconds = 0.0
		_refresh_all()
	)
	vb.add_child(go_btn)


func _build_dual_pane_dossier() -> void:
	_clear_children(_dossier_main_vb)
	_clear_children(_attach_vb)
	_disp_btn_map.clear()
	if _engine.current_docs.is_empty():
		return

	var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
	var dec: Dictionary = _decisions[_selected_doc_idx]
	var clue: Dictionary = _verifier.build_clue_display_bundle(_engine, doc, _selected_doc_idx, _lang)
	var field_vals: Dictionary = _verifier.get_doc_field_display_map(_engine, doc, _lang, _selected_doc_idx)
	var is_demo_doc1: bool = bool(clue.get("is_demo_doc1", false))

	# Plain-language section title + 1-line purpose subtitle
	_dossier_main_vb.add_child(_mk_label("今天要審的申請單　—　比對右側同名欄位，找出假帳並決定批多少", 12, Color(0.38, 0.30, 0.20), true))

	# Header: doc title + queue position
	var hdr := HBoxContainer.new()
	var tk: String = str(doc.get("text_key", ""))
	var doc_title: String = str(clue.get("title_override", ""))
	if doc_title == "":
		doc_title = _tr("%s.title" % tk, str(doc.get("source_id", "")))
	var title_lbl := _mk_label("%s  |  %s" % [str(clue["batch_code"]), doc_title], 17, COL_PAPER_TEXT, true)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)
	if _verifier.is_clean_blue_stamped(_selected_doc_idx):
		var clean_badge := _mk_label("【核對無誤】", 14, COL_INK_BLUE)
		hdr.add_child(clean_badge)
	var prev_btn := Button.new()
	prev_btn.text = "◀"
	prev_btn.add_theme_font_size_override("font_size", 12)
	prev_btn.pressed.connect(func():
		_selected_doc_idx = (_selected_doc_idx - 1 + _engine.current_docs.size()) % _engine.current_docs.size()
		_select_default_attachment_for_doc()
		_revision_popup_open = false
		_hover_quota = -1
		_selected_field_a = ""
		_doc_idle_seconds = 0.0
		_refresh_all()
	)
	var next_btn := Button.new()
	next_btn.text = "▶"
	next_btn.add_theme_font_size_override("font_size", 12)
	next_btn.pressed.connect(func():
		_selected_doc_idx = (_selected_doc_idx + 1) % _engine.current_docs.size()
		_select_default_attachment_for_doc()
		_revision_popup_open = false
		_hover_quota = -1
		_selected_field_a = ""
		_doc_idle_seconds = 0.0
		_refresh_all()
	)
	hdr.add_child(prev_btn)
	hdr.add_child(next_btn)
	_dossier_main_vb.add_child(hdr)

	var doc_body: String = str(clue.get("body_override", ""))
	if doc_body == "":
		doc_body = _tr("%s.body" % tk, "")
	if doc_body != "":
		_dossier_main_vb.add_child(_mk_label(doc_body, 13, Color(0.24, 0.21, 0.16), true))

	# 8 InspectableField nodes on main sheet (same labels as attachments!)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	var pages: Array = doc.get("pages", []) as Array
	var main_fields: Array = []
	for p in pages:
		if str((p as Dictionary).get("page_id", "")) == "main":
			main_fields = (p as Dictionary).get("fields", []) as Array
			break
	for fspec in main_fields:
		var fs: Dictionary = fspec as Dictionary
		var fid_key: String = str(fs.get("field_id", ""))
		var flbl: String = str(fs.get("label", fid_key))
		var fval: String = str(field_vals.get(fid_key, ""))
		var node := InspectableFieldScript.new()
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		node.setup(fid_key, flbl, fval, true)
		node.set_red_pen_active(_red_pen_mode)
		node.field_clicked.connect(_on_inspectable_field_clicked)
		grid.add_child(node)
		_field_registry[fid_key] = node
	_dossier_main_vb.add_child(grid)

	# Three Plain-Language Disposition Buttons with subtitles & concrete numeric previews
	var cur_q: int = int(dec.get("quota_pct", 60))
	var disp_hdr := _mk_label("決定這單實際批多少（點選下方處置，左側會預覽存量變化）：", 12, Color(0.32, 0.22, 0.14), true)
	_dossier_main_vb.add_child(disp_hdr)

	var disp_row := HBoxContainer.new()
	disp_row.add_theme_constant_override("separation", 6)
	var disp_items: Array[Dictionary] = _verifier.build_disposition_previews(_engine, doc, _selected_doc_idx)
	for di in disp_items:
		var qv: int = int(di["quota_pct"])
		var dkey: String = str(di["key"])
		var is_sel: bool = (cur_q == qv)
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var border_col: Color = COL_INK_RED if is_sel else Color(0.68, 0.62, 0.50)
		var bg_col: Color = Color(1.0, 0.94, 0.88) if is_sel else Color(0.96, 0.93, 0.87)
		card.add_theme_stylebox_override("panel", _make_style(bg_col, border_col, 2 if is_sel else 1, 6, 4))
		var cvb := VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 2)
		var db := Button.new()
		db.text = ("● " if is_sel else "○ ") + str(di["title"])
		db.add_theme_font_size_override("font_size", 12)
		# Tutorial Order #1 demo: keep ONLY 核減撥付 enabled, grey out the other two buttons
		var gated_out: bool = is_demo_doc1 and dkey != "reduce"
		var is_dis: bool = bool(di["disabled"]) or gated_out
		db.disabled = is_dis
		db.add_theme_stylebox_override("normal", _make_style(Color(0.24, 0.34, 0.22) if is_sel else Color(0.86, 0.82, 0.74), Color(0.18, 0.24, 0.16), 1, 5, 3))
		db.add_theme_stylebox_override("disabled", _make_style(Color(0.85, 0.83, 0.78), Color(0.68, 0.65, 0.58), 1, 5, 3))
		db.add_theme_color_override("font_color", COL_PAPER if is_sel else COL_PAPER_TEXT)
		db.add_theme_color_override("font_disabled_color", Color(0.48, 0.46, 0.42))
		db.mouse_entered.connect(func():
			_set_hover_quota_preview(qv)
		)
		db.mouse_exited.connect(func():
			_set_hover_quota_preview(-1)
		)
		db.pressed.connect(func():
			_decisions[_selected_doc_idx]["quota_pct"] = qv
			_quota_picked_docs[_selected_doc_idx] = true
			_hover_quota = -1
			_doc_idle_seconds = 0.0
			call_deferred("_refresh_all")
		)
		cvb.add_child(db)
		var sub_l := _mk_label(str(di["subtitle"]), 10, Color(0.32, 0.28, 0.22), true)
		var prev_l := _mk_label(str(di["preview"]), 10, Color(0.55, 0.18, 0.14) if dkey == "approve" else Color(0.18, 0.36, 0.22), true)
		if gated_out:
			sub_l.modulate = Color(0.65, 0.65, 0.65, 0.65)
			prev_l.modulate = Color(0.65, 0.65, 0.65, 0.65)
		cvb.add_child(sub_l)
		cvb.add_child(prev_l)
		card.add_child(cvb)
		disp_row.add_child(card)
		_disp_btn_map[dkey] = db
	_dossier_main_vb.add_child(disp_row)

	# Attachment Pull-out Tabs (zero clock cost to flip!)
	var att_tabs := HBoxContainer.new()
	att_tabs.add_theme_constant_override("separation", 6)
	att_tabs.add_child(_mk_label("切換證據：", 12, Color(0.32, 0.28, 0.22)))
	var active_att_dict: Dictionary = {}
	for p in pages:
		var pd: Dictionary = p as Dictionary
		if str(pd.get("kind", "")) != "attachment":
			continue
		var pid_tab: String = str(pd.get("page_id", ""))
		if _active_attachment_page_id == "":
			_active_attachment_page_id = pid_tab
		if pid_tab == _active_attachment_page_id:
			active_att_dict = pd
		var tb := Button.new()
		tb.text = str(pd.get("title", pid_tab))
		tb.toggle_mode = true
		tb.button_pressed = (pid_tab == _active_attachment_page_id)
		tb.add_theme_font_size_override("font_size", 12)
		tb.tooltip_text = "切換右側並排對照的證據（翻頁不扣時鐘）"
		tb.pressed.connect(func():
			_active_attachment_page_id = pid_tab
			_stall_seconds = 0.0
			_doc_idle_seconds = 0.0
			call_deferred("_refresh_all")
		)
		att_tabs.add_child(tb)
	_dossier_main_vb.add_child(att_tabs)

	# Signature Drop Zone (drag Wooden-Handle Stamp here to archive!)
	var sig_zone := DropZoneScript.new()
	sig_zone.setup(["stamp"])
	sig_zone.custom_minimum_size = Vector2(0, 50)
	sig_zone.tooltip_text = "查核完畢後，拖曳底部「木柄處置章」至此放開即可歸檔"
	sig_zone.add_theme_stylebox_override("panel", _make_style(
		Color(0.96, 0.92, 0.84),
		COL_INK_RED if _verifier.is_stamp_unlocked(_selected_doc_idx) else Color(0.55, 0.50, 0.42),
		2, 6
	))
	sig_zone.token_dropped.connect(_on_signature_stamp_dropped)
	var sig_lbl := _mk_label(
		"【簽章欄】拖曳下方「木柄處置章」至此放開歸檔（已歸檔：%s）" % ("是" if _verifier.is_archived(_selected_doc_idx) else "否"),
		13, COL_INK_RED if _verifier.is_stamp_unlocked(_selected_doc_idx) else Color(0.42, 0.38, 0.32), true
	)
	sig_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sig_zone.add_child(sig_lbl)
	_dossier_main_vb.add_child(sig_zone)

	# Right Pane: Side-by-Side Same-Label Same-Unit Evidence
	_attach_vb.add_child(_mk_label("對照證據　—　找與左側主表「同名欄位」，同單位整數並排比對", 12, Color(0.32, 0.27, 0.20), true))
	if not active_att_dict.is_empty():
		_attach_vb.add_child(_mk_label(str(active_att_dict.get("title", "")), 16, COL_PAPER_TEXT))
		var afields: Array = active_att_dict.get("fields", []) as Array
		for af in afields:
			var afd: Dictionary = af as Dictionary
			var afid: String = str(afd.get("field_id", ""))
			var localized_val: String = _verifier.format_attachment_field_display(doc, afd, _lang)
			# Override with difficulty-curve-aware integer/same-unit clue values
			if afid == "wire.fuel_demand":
				localized_val = "上限 %d 千噸" % int(clue["fuel_cap"])
			elif afid == "wire.station" or afid == "wire.static_marker":
				localized_val = str(clue["station_att"])
			elif afid == "infl.unit_price_cap":
				localized_val = "官價 %d 百萬馬克" % int(clue["price_cap"])
			elif afid == "receipt.last_entry":
				var lrows: Array = clue.get("ledger_rows", []) as Array
				localized_val = "\n".join(PackedStringArray(lrows)) if not lrows.is_empty() else "無重複紀錄"
			elif afid == "bom.unit_code":
				localized_val = "%s" % str(clue["ghost_status"])
			var anode := InspectableFieldScript.new()
			anode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			anode.setup(afid, str(afd.get("label", afid)), localized_val, true)
			anode.set_red_pen_active(_red_pen_mode)
			anode.field_clicked.connect(_on_inspectable_field_clicked)
			_attach_vb.add_child(anode)
			_field_registry[afid] = anode
	else:
		_attach_vb.add_child(_mk_label("（此申請單無對照證據）", 13, Color(0.45, 0.42, 0.36)))

	# Mid-turn legitimate battlefield explanation / Late-turn forgery warning
	var ctx_note: String = str(clue.get("context_note", ""))
	if ctx_note != "":
		var ctx_box := PanelContainer.new()
		ctx_box.add_theme_stylebox_override("panel", _make_style(Color(0.95, 0.93, 0.80), COL_WARN, 1, 6))
		ctx_box.add_child(_mk_label(ctx_note, 11, Color(0.24, 0.18, 0.08), true))
		_attach_vb.add_child(ctx_box)
	var forg_warn: String = str(clue.get("forgery_warning", ""))
	if forg_warn != "":
		var fw_box := PanelContainer.new()
		fw_box.add_theme_stylebox_override("panel", _make_style(Color(0.98, 0.89, 0.87), COL_INK_RED, 1, 6))
		fw_box.add_child(_mk_label(forg_warn, 11, Color(0.32, 0.10, 0.08), true))
		_attach_vb.add_child(fw_box)

	_attach_vb.add_child(_mk_label("紅筆連線紀錄：", 12, Color(0.35, 0.30, 0.24)))
	var links: Array = _verifier.get_links(_selected_doc_idx)
	if links.is_empty():
		_attach_vb.add_child(_mk_label("尚未連線。按右鍵或上方「紅筆標記」，依序點擊「主表欄位」與「右側同名欄位」。", 12, Color(0.42, 0.38, 0.32), true))
	else:
		for lk in links:
			var lkd: Dictionary = lk as Dictionary
			var ok_l: bool = bool(lkd.get("valid", false))
			var col_l: Color = COL_INK_RED if ok_l else Color(0.45, 0.45, 0.45)
			var tag_l: String = "✓ 矛盾命中" if ok_l else "✗ 無矛盾(灰)"
			_attach_vb.add_child(_mk_label("%s：%s ↔ %s" % [tag_l, _get_field_human_label(str(lkd["a"])), _get_field_human_label(str(lkd["b"]))], 12, col_l, true))

	_refresh_field_highlights()


func _build_stamp_tray() -> void:
	_clear_children(_stamp_tray_content)
	var unlocked: bool = _verifier.is_stamp_unlocked(_selected_doc_idx)
	var dec_sel: Dictionary = _decisions[_selected_doc_idx]
	var qv_sel: int = int(dec_sel.get("quota_pct", 60))
	var smeta: Dictionary = _get_disposition_stamp_meta(qv_sel)
	var stamp_bg: Color = (smeta["color"] as Color) if unlocked else Color(0.30, 0.26, 0.24)
	var stamp_txt: String = ("%s [拖至簽章欄]" % str(smeta["label"])) if unlocked else "處置章已鎖（待舉證）"

	var stamp := DraggableTokenScript.new()
	stamp.setup(
		"stamp",
		stamp_txt,
		stamp_bg,
		Color(0.92, 0.72, 0.42) if unlocked else Color(0.48, 0.44, 0.40),
		COL_PAPER
	)
	stamp.tooltip_text = "拖曳至主卷宗的「簽章欄」放開即可蓋章歸檔"
	stamp.set_enabled(unlocked)
	stamp.drag_started.connect(func(_k: String):
		_set_stamp_drag_preview(true)
		stamp.pivot_offset = stamp.size * 0.5
		var ltw := create_tween()
		ltw.tween_property(stamp, "scale", Vector2(1.15, 1.15), 0.08)
	)
	stamp.drag_ended.connect(func(_k: String):
		_set_stamp_drag_preview(false)
		stamp.scale = Vector2.ONE
	)
	_stamp_tray_content.add_child(stamp)

	if not unlocked:
		var force_btn := Button.new()
		force_btn.text = "無證強制解鎖（誤判 −5 信任）"
		force_btn.add_theme_font_size_override("font_size", 12)
		force_btn.pressed.connect(func():
			var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
			_verifier.force_unlock_without_evidence(_selected_doc_idx, doc)
			_status_msg = "已強制解鎖處置章：若本單含破綻，蓋章歸檔時將觸發錯殺 −5 信任"
			_refresh_all()
		)
		_stamp_tray_content.add_child(force_btn)

	# Contextual paper-clip options preserved
	var dec: Dictionary = _decisions[_selected_doc_idx]
	var dark_cb := CheckButton.new()
	dark_cb.text = "暗改"
	dark_cb.add_theme_font_size_override("font_size", 12)
	dark_cb.button_pressed = str(dec.get("falsify_tag", "none")) != "none"
	dark_cb.toggled.connect(func(on: bool):
		var doc: Dictionary = _engine.current_docs[_selected_doc_idx]
		_decisions[_selected_doc_idx]["falsify_tag"] = ("extreme_disobey" if bool(doc.get("is_extreme_order", false)) else "dark_edit") if on else "none"
	)
	_stamp_tray_content.add_child(dark_cb)

	var down_cb := CheckButton.new()
	down_cb.text = "降規"
	down_cb.add_theme_font_size_override("font_size", 12)
	down_cb.button_pressed = bool(dec.get("force_downgrade", false))
	down_cb.toggled.connect(func(on: bool): _decisions[_selected_doc_idx]["force_downgrade"] = on)
	_stamp_tray_content.add_child(down_cb)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stamp_tray_content.add_child(sp)

	var settle_btn := Button.new()
	settle_btn.text = "提前結算回合"
	settle_btn.add_theme_font_size_override("font_size", 12)
	settle_btn.pressed.connect(_on_lock_and_settle)
	_stamp_tray_content.add_child(settle_btn)


func _refresh_field_highlights() -> void:
	var links: Array = _verifier.get_links(_selected_doc_idx)
	var pulse_doc1: bool = (_engine != null and _engine.current_turn == 1 and _selected_doc_idx == 0 and not _verifier.is_stamp_unlocked(0))
	for fid_key in _field_registry.keys():
		var node: InspectableField = _field_registry[fid_key] as InspectableField
		if not is_instance_valid(node):
			continue
		node.set_red_pen_active(_red_pen_mode)
		var state: String = "normal"
		if fid_key == _selected_field_a:
			state = "selected"
		else:
			for lk in links:
				var lkd: Dictionary = lk as Dictionary
				if str(lkd.get("a", "")) == fid_key or str(lkd.get("b", "")) == fid_key:
					state = "ok" if bool(lkd.get("valid", false)) else "wrong"
					break
		var should_pulse: bool = pulse_doc1 and (fid_key == "main.demand" or fid_key == "wire.fuel_demand")
		node.set_pulse_active(should_pulse)
		node.set_highlight_state(state)
	call_deferred("_redraw_red_pen_links")


func _toggle_handbook() -> void:
	_handbook_open = not _handbook_open
	if _handbook_panel != null:
		_handbook_panel.visible = _handbook_open
	if _handbook_btn != null:
		_handbook_btn.text = "關閉手冊（Tab）" if _handbook_open else "查核手冊（Tab）"


func _build_appointment_overlay() -> void:
	_appointment_panel = PanelContainer.new()
	_appointment_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_appointment_panel.add_theme_stylebox_override("panel", _make_style(Color(0.08, 0.07, 0.06, 0.92), Color(0, 0, 0, 0), 0, 60, 0))
	add_child(_appointment_panel)

	var center_box := CenterContainer.new()
	center_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_appointment_panel.add_child(center_box)

	var paper := PanelContainer.new()
	paper.custom_minimum_size = Vector2(960, 620)
	paper.add_theme_stylebox_override("panel", _make_style(COL_PAPER, COL_INK_RED, 3, 40, 6))
	center_box.add_child(paper)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	paper.add_child(vb)

	vb.add_child(_mk_label("任 命 通 知 書", 34, COL_INK_RED))
	vb.add_child(_mk_label("柏林後勤審計署　·　1941 年 5 月", 16, Color(0.36, 0.30, 0.22)))

	var sep := ColorRect.new()
	sep.color = Color(0.65, 0.56, 0.42)
	sep.custom_minimum_size = Vector2(0, 2)
	vb.add_child(sep)

	vb.add_child(_mk_label("一、你的身分：\n你已被任命為「後勤審計主管」，每天坐在審計桌前，審閱各部隊與軍備部門送上來的補給申請單。", 18, COL_PAPER_TEXT, true))
	vb.add_child(_mk_label("二、你的工作：\n把「主申請表」和右側「對照證據」並排比對同名欄位，找出假帳（超額浮報、單價灌水、重複請領、幽靈編制），決定這筆物資要核減撥付、駁回追回，還是照單放行。", 18, COL_PAPER_TEXT, true))
	vb.add_child(_mk_label("三、必須先知道的事：\n戰爭的大勢不可逆。你無法靠省下幾噸燃油打贏這場戰爭；你只能在有限的經費、油彈、工廠產能與運輸量之間，撐住帳目、前線與各方臉色。", 18, Color(0.38, 0.14, 0.12), true))
	vb.add_child(_mk_label("小提醒：隨時可按鍵盤 Tab 鍵或上方按鈕打開《查核手冊》。不確定哪裡有假帳時，可拖曳「查核機會」自動找出矛盾並貼上白話解釋便條。", 15, Color(0.32, 0.28, 0.22), true))

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sp)

	var start_btn := Button.new()
	start_btn.text = "開始工作"
	start_btn.custom_minimum_size = Vector2(280, 58)
	start_btn.add_theme_font_size_override("font_size", 22)
	start_btn.pressed.connect(func():
		_appointment_done = true
		_ui_mode = "audit"
		_stall_seconds = 0.0
		_doc_idle_seconds = 0.0
		_refresh_all()
	)
	var btn_align := CenterContainer.new()
	btn_align.add_child(start_btn)
	vb.add_child(btn_align)


func _build_handbook_overlay() -> void:
	_handbook_panel = PanelContainer.new()
	_handbook_panel.visible = false
	_handbook_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_handbook_panel.add_theme_stylebox_override("panel", _make_style(Color(0.06, 0.06, 0.08, 0.88), Color(0, 0, 0, 0), 0, 40, 0))
	add_child(_handbook_panel)

	var center_box := CenterContainer.new()
	center_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_handbook_panel.add_child(center_box)

	var paper := PanelContainer.new()
	paper.custom_minimum_size = Vector2(1180, 720)
	paper.add_theme_stylebox_override("panel", _make_style(COL_PAPER, COL_WOOD_BORDER, 3, 28, 6))
	center_box.add_child(paper)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	paper.add_child(vb)

	var hdr := HBoxContainer.new()
	var title_l := _mk_label("查 核 手 冊（四類假帳速查表）", 26, COL_INK_RED)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_l)
	var close_b := Button.new()
	close_b.text = "關閉（Tab）"
	close_b.add_theme_font_size_override("font_size", 15)
	close_b.pressed.connect(_toggle_handbook)
	hdr.add_child(close_b)
	vb.add_child(hdr)

	var mantra := PanelContainer.new()
	mantra.add_theme_stylebox_override("panel", _make_style(Color(0.99, 0.94, 0.72), Color(0.76, 0.56, 0.16), 2, 12, 4))
	mantra.add_child(_mk_label("四步口訣：找同名欄位  →  比數字（同單位整數）  →  紅筆連兩端  →  選處置並蓋章", 18, Color(0.18, 0.12, 0.04)))
	vb.add_child(mantra)

	# Quick reference table (4 forgery types)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	for h_txt in ["假帳類型", "看哪兩張", "核對標籤", "怎麼判定", "白話範例"]:
		var hc := PanelContainer.new()
		hc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hc.add_theme_stylebox_override("panel", _make_style(Color(0.84, 0.78, 0.66), Color(0.45, 0.38, 0.28), 1, 8))
		hc.add_child(_mk_label(h_txt, 14, COL_PAPER_TEXT))
		grid.add_child(hc)

	for row in DossierVerifier.get_handbook_entries():
		for col_key in ["type", "sheets", "label", "rule", "example"]:
			var cell := PanelContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_stylebox_override("panel", _make_style(Color(0.97, 0.95, 0.90), Color(0.66, 0.60, 0.48), 1, 8))
			var col_c: Color = COL_INK_RED if col_key == "type" else COL_PAPER_TEXT
			cell.add_child(_mk_label(str(row[col_key]), 13, col_c, true))
			grid.add_child(cell)
	vb.add_child(grid)

	var curve_box := PanelContainer.new()
	curve_box.add_theme_stylebox_override("panel", _make_style(Color(0.93, 0.89, 0.80), Color(0.50, 0.42, 0.32), 1, 12))
	var cvb := VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 6)
	cvb.add_child(_mk_label("難度與判斷提示（抓到假帳，不等於一定該駁回）：", 16, COL_PAPER_TEXT))
	cvb.add_child(_mk_label("• 教學期（第1單與第2單）：差距誇張（60 vs 30 千噸、20 vs 10 百萬馬克），先熟練流程。", 13, COL_PAPER_TEXT, true))
	cvb.add_child(_mk_label("• 前期：差距收窄至 +30~50%，開始出現清白單與干擾欄位，請仔細核對同名欄位。", 13, COL_PAPER_TEXT, true))
	cvb.add_child(_mk_label("• 中期：差距 +15~25%，可能出現跨三份文件推理與合法解釋（如戰況電報背書的超額申請），由你做判斷。", 13, COL_PAPER_TEXT, true))
	cvb.add_child(_mk_label("• 後期：差距 5~12%、近似批號/番號、附件本身可能遭偽造，查核機會有限；有時為了撐住前線或派系，必須權衡放行或核減。", 13, COL_PAPER_TEXT, true))
	curve_box.add_child(cvb)
	vb.add_child(curve_box)


func _redraw_red_pen_links() -> void:
	if _red_pen_overlay == null:
		return
	var segs: Array[Dictionary] = []
	var links: Array = _verifier.get_links(_selected_doc_idx)
	for lk in links:
		var lkd: Dictionary = lk as Dictionary
		var fa: String = str(lkd.get("a", ""))
		var fb: String = str(lkd.get("b", ""))
		if _field_registry.has(fa) and _field_registry.has(fb):
			var na: InspectableField = _field_registry[fa] as InspectableField
			var nb: InspectableField = _field_registry[fb] as InspectableField
			if is_instance_valid(na) and is_instance_valid(nb) and na.is_visible_in_tree() and nb.is_visible_in_tree():
				segs.append({
					"a": na.get_global_center(),
					"b": nb.get_global_center(),
					"valid": bool(lkd.get("valid", false)),
				})
	_red_pen_overlay.set_segments(segs)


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
	], 15, COL_PAPER_TEXT, true))

	# Semi-annual audit notice requires dragging stamp to acknowledge!
	var sig := DropZoneScript.new()
	sig.setup(["stamp"])
	sig.custom_minimum_size = Vector2(0, 62)
	sig.add_theme_stylebox_override("panel", _make_style(Color(0.96, 0.92, 0.84), COL_INK_RED, 2, 10))
	sig.token_dropped.connect(func(_d: Dictionary):
		_verifier.semi_audit_signed = true
		_play_stamp_thud()
		_begin_next_turn()
	)
	sig.add_child(_mk_label("【半年審計通知單】拖曳下方印章至此親手簽收後進入下回合", 14, COL_INK_RED))
	vb.add_child(sig)

	for ch in _stamp_tray_content.get_children():
		ch.queue_free()
	var sign_stamp := DraggableTokenScript.new()
	sign_stamp.setup("stamp", "木柄簽收章 [拖至通知單]", Color(0.62, 0.16, 0.14), Color(0.92, 0.72, 0.42), COL_PAPER)
	_stamp_tray_content.add_child(sign_stamp)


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
	], 15, COL_PAPER_TEXT, true))

	vb.add_child(_mk_label(_tr("ui.ending.anchors_hdr"), 16, COL_PAPER_TEXT))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var avb := VBoxContainer.new()
	avb.add_theme_constant_override("separation", 6)
	for aid in _engine.anchors.states.keys():
		var st: Dictionary = _engine.anchors.states[aid]
		var st_key: String = str(st.get("state", "stable"))
		avb.add_child(_mk_label("• %s — %s\n  %s" % [
			_tr("anc.%s.role" % aid, aid),
			_tr("ui.anc_state.%s" % st_key, st_key),
			_tr("anc.%s.end_%s" % [aid, st_key], ""),
		], 13, COL_PAPER_TEXT, true))
	scroll.add_child(avb)
	vb.add_child(scroll)

	var restart_btn := Button.new()
	restart_btn.text = _tr("ui.btn.restart")
	restart_btn.custom_minimum_size = Vector2(0, 48)
	restart_btn.add_theme_font_size_override("font_size", 16)
	restart_btn.pressed.connect(func():
		_seed_counter += 1
		_start_new_campaign(_seed_counter)
	)
	vb.add_child(restart_btn)


# ──────────────────────────────────────────────────────────────────────────
# S3.7 Experience-Layer Helpers (core/ strictly frozen, zero UI accounting)
# ──────────────────────────────────────────────────────────────────────────

func _get_disposition_stamp_meta(quota_pct: int) -> Dictionary:
	if quota_pct >= 100:
		return {"label": "照單放行", "color": Color(0.14, 0.42, 0.22)}  # Deep green
	if quota_pct <= 0:
		return {"label": "駁回追回", "color": Color(0.58, 0.14, 0.14)}  # Dark red
	return {"label": "核減撥付", "color": Color(0.14, 0.30, 0.56)}      # Deep blue


func _refresh_streak_ui() -> void:
	if _streak_lbl != null:
		_streak_lbl.text = "連準 %02d" % _desk_events.streak
	if _badge_row != null:
		_clear_children(_badge_row)
		for bname in _desk_events.unlocked_badges:
			var bp := PanelContainer.new()
			bp.add_theme_stylebox_override("panel", _make_style(Color(0.95, 0.90, 0.72), Color(0.68, 0.48, 0.18), 1, 4, 3))
			var bl := _mk_label(str(bname), 11, Color(0.28, 0.18, 0.06))
			bp.add_child(bl)
			_badge_row.add_child(bp)


func _play_screen_shake(amp: float = 3.0, duration: float = 0.14) -> void:
	var orig := position
	var tw := create_tween()
	tw.tween_property(self, "position", orig + Vector2(amp, -amp * 0.5), duration * 0.25)
	tw.tween_property(self, "position", orig + Vector2(-amp, amp * 0.4), duration * 0.25)
	tw.tween_property(self, "position", orig + Vector2(amp * 0.5, 0.0), duration * 0.25)
	tw.tween_property(self, "position", orig, duration * 0.25)


func _spawn_discrepancy_visual(target_field_id: String, tag_text: String, replacement_text: String) -> void:
	if _fx_overlay == null:
		return
	var target_node: Control = null
	var target_pos: Vector2 = _dossier_drop.global_position + _dossier_drop.size * 0.45
	var fsize := Vector2(180, 44)
	if _field_registry.has(target_field_id):
		var fn: InspectableField = _field_registry[target_field_id] as InspectableField
		if is_instance_valid(fn) and fn.is_visible_in_tree():
			target_node = fn
			target_pos = fn.get_global_center()
			fsize = fn.size
	_fx_overlay.spawn_discrepancy_fx(target_pos, tag_text, fsize, replacement_text, target_node)


func _spawn_discrepancy_pair(field_a: String, field_b: String, tag_text: String, replacement_text: String) -> void:
	if _fx_overlay == null:
		return
	if field_a != "" and _field_registry.has(field_a):
		_spawn_discrepancy_visual(field_a, tag_text, replacement_text)
	if field_b != "" and field_b != field_a and _field_registry.has(field_b):
		_spawn_discrepancy_visual(field_b, "", "")


func _update_applicant_dispatch(stage_kind: String, expression: String) -> void:
	if _applicant_letter == null:
		return
	var arch: Dictionary = _desk_events.get_archetype(_active_presenter_id)
	var sender_lbl: String = _desk_events.get_presenter_label(_active_presenter_id, _lang)
	var line_key: String = stage_kind
	var line_txt: String = _desk_events.get_presenter_line(_active_presenter_id, line_key, _lang)
	if line_txt == "":
		line_txt = _desk_events.get_presenter_line(_active_presenter_id, "enter", _lang)
	_applicant_letter.show_dispatch(_active_presenter_id, arch, sender_lbl, line_txt, expression, stage_kind)


func _on_order_loaded_fx(_doc_idx: int, presenter_id: String) -> void:
	_active_presenter_id = presenter_id
	_update_applicant_dispatch("enter", "neutral")
	# Subtle 0.35s dossier slide-in feel without fighting HBoxContainer layout
	if _dual_pane_box != null:
		_dual_pane_box.modulate = Color(1, 1, 1, 0.35)
		var tw := create_tween()
		tw.tween_property(_dual_pane_box, "modulate", Color.WHITE, 0.35)


func _on_discrepancy_found_fx(_doc_idx: int, _category: String, _tag_text: String) -> void:
	if _desk_audio != null:
		_desk_audio.play_frontline_call()
	var stage: String = "pressure" if _active_presenter_id == "faction_liaison" else "caught"
	var expr: String = "angry" if stage == "pressure" else "nervous"
	_update_applicant_dispatch(stage, expr)
	_play_screen_shake(3.0, 0.14)


func _on_order_resolved_fx(_doc_idx: int, quota_pct: int, _accurate: bool) -> void:
	var stage: String = "resolved_approve" if quota_pct >= 100 else ("resolved_reject" if quota_pct <= 0 else "resolved_reduce")
	var expr: String = "smug" if quota_pct >= 100 else ("crushed" if quota_pct <= 0 else "pleading")
	if _applicant_letter != null:
		var arch: Dictionary = _desk_events.get_archetype(_active_presenter_id)
		var sender_lbl: String = _desk_events.get_presenter_label(_active_presenter_id, _lang)
		var line_txt: String = _desk_events.get_presenter_line(_active_presenter_id, stage, _lang)
		_applicant_letter.show_dispatch(_active_presenter_id, arch, sender_lbl, line_txt, expr, "resolved")


func _maybe_offer_bribe_for_current_doc(has_flaw: bool) -> void:
	if _bribe_mat == null or not has_flaw:
		return
	if _desk_events.should_offer_bribe(_engine, _selected_doc_idx, has_flaw):
		var item: Dictionary = _desk_events.pick_bribe_item(_engine, _selected_doc_idx)
		if not item.is_empty():
			_bribe_active_for_doc = _selected_doc_idx
			_bribe_mat.present_bribe(item, _lang)
			if _desk_audio != null:
				_desk_audio.play_bribe_drop()


func _on_bribe_resolved(action: String, item_data: Dictionary) -> void:
	_bribe_active_for_doc = -1
	var item_label_d: Dictionary = item_data.get("label", {}) as Dictionary
	var item_name: String = str(item_label_d.get(_lang, item_label_d.get("zh_tw", "包裹")))
	# Apply outcome via frozen-core apply_delta adapter
	if action == "accept":
		_desk_events.apply_delta(_engine, {"deviation_pct": 2, "trust": {"okh": 2}})
		_status_msg = "已收下「%s」放入私人抽屜（家計緩解 · 暴露風險上升）" % item_name
		_pending_tg_text = _desk_events.build_telegram("bribe_accept", _engine, _lang, _selected_doc_idx)
	else:
		_desk_events.apply_delta(_engine, {"add_commendation": true, "trust": {"okh": -2}})
		_status_msg = "已將「%s」封存投進舉報盒（清廉加分 · 對方結仇）" % item_name
		_pending_tg_text = _desk_events.build_telegram("bribe_report", _engine, _lang, _selected_doc_idx)
	# Brief muted beat pause feel (0.8s telegram delay)
	_pending_tg_delay = 0.8
	_refresh_all()


func _on_phone_call_resolved(option_data: Dictionary, timed_out: bool) -> void:
	var delta: Dictionary = option_data.get("delta", {}) as Dictionary
	if not delta.is_empty():
		_desk_events.apply_delta(_engine, delta)
	var tg_key: String = "phone_ignore" if timed_out else str(option_data.get("telegram_key", "phone_ammo"))
	_show_live_telegram_now(_desk_events.build_telegram(tg_key, _engine, _lang, _selected_doc_idx))
	_status_msg = "來電已逾時（默認軍令部優先）" if timed_out else "已完成緊急電話指示"
	_refresh_all()


func _show_live_telegram_now(msg: String) -> void:
	if _live_tg_panel == null or msg == "":
		return
	_active_callback_rec = {}
	_tg_hdr_lbl.text = "電報急條（點擊撕下）"
	_tg_link_lbl.text = ""
	_tg_link_lbl.visible = false
	_tg_thumb_canvas.visible = false
	_live_tg_lbl.text = msg
	_live_tg_panel.visible = true
	_live_tg_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_live_tg_panel.offset_left = -480.0
	_live_tg_panel.offset_right = -24.0
	_live_tg_panel.offset_top = 86.0
	_live_tg_panel.offset_bottom = 196.0
	_live_tg_timer = 6.5
	if _desk_audio != null:
		_desk_audio.play_telegraph_click()


func _show_callback_card(rec: Dictionary) -> void:
	if _live_tg_panel == null or rec.is_empty():
		return
	_active_callback_rec = rec.duplicate(true)
	var rpt: Dictionary = rec.get("report", {}) as Dictionary
	_tg_hdr_lbl.text = "%s（點擊撕下）" % str(rpt.get("header", "後勤回訪電報"))
	_tg_link_lbl.text = str(rpt.get("link_line", ""))
	_tg_link_lbl.visible = true
	_tg_thumb_canvas.visible = true
	_tg_thumb_canvas.queue_redraw()
	_live_tg_lbl.text = str(rpt.get("body", ""))
	_live_tg_panel.visible = true
	_live_tg_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_live_tg_panel.offset_left = -520.0
	_live_tg_panel.offset_right = -24.0
	_live_tg_panel.offset_top = 86.0
	_live_tg_panel.offset_bottom = 228.0
	_live_tg_timer = 12.0
	if _desk_audio != null:
		_desk_audio.play_telegraph_click()


func _draw_callback_thumbnail() -> void:
	var c := _tg_thumb_canvas
	if c == null or _active_callback_rec.is_empty():
		return
	var r := Rect2(4, 4, c.size.x - 8, c.size.y - 8)
	c.draw_rect(r, Color(0.92, 0.88, 0.78))
	c.draw_rect(r, Color(0.45, 0.36, 0.24), false, 1.5)
	# Mock mini dossier lines
	for i in range(4):
		var yy: float = 18.0 + float(i) * 9.0
		c.draw_line(Vector2(10, yy), Vector2(c.size.x - 12, yy), Color(0.32, 0.28, 0.22, 0.55), 1.5)
	var rpt: Dictionary = _active_callback_rec.get("report", {}) as Dictionary
	if bool(rpt.get("unit_crossed_out", false)):
		c.draw_line(Vector2(10, 14), Vector2(c.size.x - 12, 24), Color(0.76, 0.10, 0.10), 2.4)
		c.draw_line(Vector2(10, 24), Vector2(c.size.x - 12, 14), Color(0.76, 0.10, 0.10), 2.4)
	# Mini stamp seal
	var scol: Color = _active_callback_rec.get("stamp_color", Color(0.58, 0.14, 0.14)) as Color
	var sr := Rect2(12, c.size.y - 28, c.size.x - 24, 16)
	c.draw_rect(sr, Color(scol.r, scol.g, scol.b, 0.18))
	c.draw_rect(sr, scol, false, 1.8)

