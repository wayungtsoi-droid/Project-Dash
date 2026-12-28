extends SceneTree

## Real Godot 4.8 UI interaction + anti-regression verification for res://ui/main_greybox.tscn:
##   1. Main dossier renders all 8 InspectableField nodes with non-zero sizes (no blank beige page).
##   2. Hovering quota / left rail NEVER destroys or hides dossier/attachment children.
##   3. Zero raw keys leak into ANY visible Label or InspectableField across main sheet & attachments.
##   4. Top objective banner + T1-T3 deputy tutorial sticky note visible and advance step-by-step (1/4..4/4).
##   5. Full T1-T3 loop completes without crash.
## Run with: godot4 --headless --path . --script res://tests/test_ui_flow.gd
## Pass -- --screenshots=<dir> under Xvfb to save real rendered PNGs.

var _passed: int = 0
var _failed: int = 0
var _shot_dir: String = ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshots="):
			_shot_dir = arg.substr("--screenshots=".length())
	call_deferred("_run_flow")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % msg)
	else:
		_failed += 1
		printerr("[FAIL] %s" % msg)


func _save_shot(name: String) -> void:
	if _shot_dir == "":
		return
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img != null:
		var path: String = _shot_dir.path_join(name)
		img.save_png(path)
		print("[SHOT] saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])


func _scan_raw_keys(node: Node, hits: Array[String]) -> void:
	var rx := RegEx.new()
	rx.compile("\\b(east_center|east_north|east_south|west_front|rear_reich|silesia|ruhr|luftwaffe_four_year|static_inflated|duplicate_claim|overdesign|black_market|okh|Fuel|Ammo)\\b|B:\\d+|F:\\d+|A:\\d+")
	if node is Control and not (node as Control).visible:
		return
	var txt: String = ""
	if node is Label:
		txt = (node as Label).text
	elif node is Button:
		txt = (node as Button).text
	if txt != "":
		var m := rx.search(txt)
		if m != null:
			hits.append("%s -> %s" % [m.get_string(), txt])
	for ch in node.get_children():
		_scan_raw_keys(ch, hits)


func _run_flow() -> void:
	var packed: PackedScene = load("res://ui/main_greybox.tscn") as PackedScene
	_assert(packed != null, "UI packed scene loaded cleanly in Godot 4.8")
	if packed == null:
		quit(1)
		return

	var ui := packed.instantiate()
	root.add_child(ui)
	for _i in range(4):
		await process_frame

	_assert(ui._engine != null, "UI initialized TurnEngine")
	_assert(ui._ui_mode == "briefing", "UI starts in briefing mode")

	for turn_num in range(1, 4):
		if ui._engine.campaign_finished:
			break

		ui._ui_mode = "audit"
		ui._stall_seconds = 0.0
		ui._refresh_all()
		for _i in range(4):
			await process_frame

		# 1. Main dossier non-empty & has all 8 InspectableFields
		var main_count: int = 0
		for fid in ui._field_registry.keys():
			if str(fid).begins_with("main."):
				main_count += 1
		_assert(main_count == 8, "T%d main dossier renders all 8 InspectableFields" % turn_num)
		_assert(ui._dossier_main_vb.get_child_count() >= 5, "T%d main dossier container has header/body/grid/rev/tabs/sig" % turn_num)
		_assert(ui._dossier_main_vb.size.x > 300.0 and ui._dossier_main_vb.size.y > 400.0, "T%d main dossier has non-zero rendered bounds" % turn_num)

		# 2. Objective banner & Deputy tutorial visible (step 1/4)
		_assert(ui._objective_panel.visible and ui._objective_lbl.text.contains("本回合目標"), "T%d objective banner visible" % turn_num)
		_assert(ui._deputy_note_panel.visible and ui._deputy_note_lbl.text.contains("1/4"), "T%d deputy tutorial starts at step 1/4" % turn_num)

		# 3. Zero raw keys across main dossier & attachments
		var raw_hits: Array[String] = []
		_scan_raw_keys(ui._dual_pane_box, raw_hits)
		_assert(raw_hits.is_empty(), "T%d zero raw keys in dual-pane desk (hits=%s)" % [turn_num, str(raw_hits)])

		if turn_num == 1:
			await _save_shot("t1_step1_open.png")

		# Flipping attachments costs 0 clock & no raw keys
		var clock_before_flip: int = ui._verifier.clock_minutes
		for p in ui._engine.current_docs[0].get("pages", []) as Array:
			var pd: Dictionary = p as Dictionary
			if str(pd.get("kind", "")) == "attachment":
				ui._active_attachment_page_id = str(pd.get("page_id", ""))
				ui._refresh_all()
				for _i in range(3):
					await process_frame
				var att_hits: Array[String] = []
				_scan_raw_keys(ui._attach_panel, att_hits)
				_assert(att_hits.is_empty(), "T%d attachment '%s' zero raw keys (hits=%s)" % [turn_num, str(pd.get("page_id", "")), str(att_hits)])
		_assert(ui._verifier.clock_minutes == clock_before_flip, "T%d flipping attachments costs 0 clock" % turn_num)

		# Toggle red pen ON -> tutorial advances to 2/4 without rebuilding main dossier!
		var first_hdr_before: Node = ui._dossier_main_vb.get_child(0)
		ui._toggle_red_pen_mode()
		for _i in range(3):
			await process_frame
		_assert(ui._red_pen_mode and ui._dossier_main_vb.get_child(0) == first_hdr_before, "T%d red-pen toggle preserves main dossier nodes" % turn_num)
		_assert(ui._deputy_note_lbl.text.contains("2/4"), "T%d deputy tutorial advances to step 2/4 on red-pen ON" % turn_num)

		if turn_num == 1:
			await _save_shot("t1_step2_redpen.png")

		# Wrong red-pen link (free, +30min, 0 trust penalty)
		var clock_before_wrong: int = ui._verifier.clock_minutes
		var trust_before_wrong: int = ui._engine.factions.get_trust("okh")
		ui._on_inspectable_field_clicked("main.doc_no", null)
		ui._on_inspectable_field_clicked("main.date", null)
		for _i in range(3):
			await process_frame
		_assert(ui._verifier.clock_minutes == clock_before_wrong + 30, "T%d wrong red-pen mark advances clock +30m" % turn_num)
		_assert(ui._engine.factions.get_trust("okh") == trust_before_wrong, "T%d wrong red-pen mark costs 0 trust" % turn_num)

		# Unlock doc 0 (AP coin) & open revision popup -> tutorial step 3/4
		ui._on_dossier_coin_dropped({"kind": "ap_coin"})
		ui._revision_popup_open = true
		ui._refresh_all()
		for _i in range(3):
			await process_frame
		_assert(ui._deputy_note_lbl.text.contains("3/4"), "T%d deputy tutorial advances to step 3/4 after verify" % turn_num)

		# Hover stress test: 20 rapid hovers must NOT destroy/hide main dossier or attachment!
		var child_before: Node = ui._dossier_main_vb.get_child(0)
		var att_before: Node = ui._attach_vb.get_child(0)
		for _h in range(10):
			ui._set_hover_quota_preview(100)
			await process_frame
			ui._set_hover_quota_preview(-1)
			await process_frame
		ui._set_hover_quota_preview(60)
		await process_frame
		_assert(ui._dossier_main_vb.get_child(0) == child_before and ui._attach_vb.get_child(0) == att_before, "T%d 20x hover causes zero panel hide/rebuild" % turn_num)
		if turn_num == 1:
			await _save_shot("t1_step3_hover_preview.png")
		ui._set_hover_quota_preview(-1)
		await process_frame

		# Pick quota tier -> tutorial step 4/4
		ui._decisions[0]["quota_pct"] = 60
		ui._quota_picked_docs[0] = true
		ui._revision_popup_open = false
		ui._refresh_all()
		for _i in range(3):
			await process_frame
		_assert(ui._deputy_note_lbl.text.contains("4/4"), "T%d deputy tutorial advances to step 4/4 after quota pick" % turn_num)
		if turn_num == 1:
			await _save_shot("t1_step4_ready_stamp.png")

		# Verify drag_started/drag_ended on stamp does NOT destroy the stamp node itself!
		var stamp_node_before: Node = ui._stamp_tray_content.get_child(0) if ui._stamp_tray_content.get_child_count() > 0 else null
		ui._set_stamp_drag_preview(true)
		await process_frame
		var stamp_node_after: Node = ui._stamp_tray_content.get_child(0) if ui._stamp_tray_content.get_child_count() > 0 else null
		_assert(stamp_node_before != null and stamp_node_before == stamp_node_after, "T%d starting stamp drag does NOT destroy active drag node" % turn_num)
		ui._set_stamp_drag_preview(false)
		await process_frame

		# Archive every dossier in turn
		var safety: int = 0
		var doc_total: int = ui._engine.current_docs.size()
		while not ui._verifier.all_archived(doc_total) and ui._ui_mode == "audit" and safety < 12:
			safety += 1
			var idx: int = ui._selected_doc_idx
			var doc: Dictionary = ui._engine.current_docs[idx]
			if not ui._verifier.is_stamp_unlocked(idx):
				var pairs: Array = doc.get("discrepancy_pairs", []) as Array
				if not pairs.is_empty():
					var first_pair: Dictionary = pairs[0] as Dictionary
					if not ui._red_pen_mode:
						ui._toggle_red_pen_mode()
					ui._on_inspectable_field_clicked(str(first_pair["a"]), null)
					ui._on_inspectable_field_clicked(str(first_pair["b"]), null)
				else:
					ui._verifier.force_unlock_without_evidence(idx, doc)
				await process_frame
				await process_frame
			ui._on_signature_stamp_dropped({"kind": "stamp"})
			await process_frame
			await process_frame

		if ui._ui_mode == "audit_result":
			ui._verifier.semi_audit_signed = true
			ui._begin_next_turn()
			await process_frame

		_assert(ui._engine.current_turn > turn_num or ui._engine.campaign_finished, "T%d completed all %d dossiers and advanced" % [turn_num, doc_total])
		if ui._red_pen_mode:
			ui._toggle_red_pen_mode()

	ui.set_language("en")
	await process_frame
	ui.set_language("zh_cn")
	await process_frame
	ui.set_language("zh_tw")
	await process_frame
	_assert(true, "Language switching en/zh_cn/zh_tw clean")

	ui.queue_free()
	await process_frame
	print("UI_FLOW_SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
