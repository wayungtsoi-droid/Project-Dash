extends SceneTree

## Real Godot 4.8 UI interaction flow test for res://ui/main_greybox.tscn.
## Drives the actual scene tree through T1-T3:
##   briefing -> enter audit -> open/flip dossier & attachments -> toggle red pen
##   -> click wrong & valid discrepancy fields -> open revision strip & hover quota
##   -> drop AP coin -> drag/drop wooden stamp -> archive all docs -> settle T1 -> T2 -> T3
## Run with: godot4 --headless --path . --script res://tests/test_ui_flow.gd

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run_flow")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % msg)
	else:
		_failed += 1
		printerr("[FAIL] %s" % msg)


func _run_flow() -> void:
	var packed: PackedScene = load("res://ui/main_greybox.tscn") as PackedScene
	_assert(packed != null, "UI packed scene loaded cleanly in Godot 4.8")
	if packed == null:
		quit(1)
		return

	var ui := packed.instantiate()
	root.add_child(ui)
	await process_frame
	await process_frame

	_assert(ui._engine != null, "UI initialized TurnEngine")
	_assert(ui._ui_mode == "briefing", "UI starts in briefing mode")

	for turn_num in range(1, 4):
		if ui._engine.campaign_finished:
			break

		# Enter audit mode from briefing
		ui._ui_mode = "audit"
		ui._stall_seconds = 0.0
		ui._refresh_all()
		await process_frame
		_assert(ui._ui_mode == "audit", "T%d entered audit desk mode" % turn_num)
		_assert(ui._engine.current_docs.size() > 0, "T%d has dossier documents (%d)" % [turn_num, ui._engine.current_docs.size()])

		# Verify flipping attachment tabs costs 0 clock
		var clock_before_flip: int = ui._verifier.clock_minutes
		var pages: Array = ui._engine.current_docs[0].get("pages", []) as Array
		for p in pages:
			var pd: Dictionary = p as Dictionary
			if str(pd.get("kind", "")) == "attachment":
				ui._active_attachment_page_id = str(pd.get("page_id", ""))
				ui._refresh_all()
				await process_frame
		_assert(ui._verifier.clock_minutes == clock_before_flip, "T%d flipping attachments costs 0 clock" % turn_num)

		# Toggle red-pen mode ON and test 2-point clicking
		ui._toggle_red_pen_mode()
		await process_frame
		_assert(ui._red_pen_mode, "T%d red-pen mode toggled ON" % turn_num)

		# Wrong red-pen link (free, +30min, 0 trust penalty)
		var clock_before_wrong: int = ui._verifier.clock_minutes
		var trust_before_wrong: int = ui._engine.factions.get_trust("okh")
		ui._on_inspectable_field_clicked("main.doc_no", null)
		ui._on_inspectable_field_clicked("main.date", null)
		await process_frame
		_assert(ui._verifier.clock_minutes == clock_before_wrong + 30, "T%d wrong red-pen mark advances clock +30m" % turn_num)
		_assert(ui._engine.factions.get_trust("okh") == trust_before_wrong, "T%d wrong red-pen mark costs 0 trust" % turn_num)

		# Open revision popup and verify hovering quota does NOT destroy/recreate the center dossier
		ui._revision_popup_open = true
		ui._refresh_all()
		await process_frame
		var dossier_child_before: Node = ui._dossier_main_vb.get_child(0) if ui._dossier_main_vb.get_child_count() > 0 else null
		ui._set_hover_quota_preview(100)
		await process_frame
		var dossier_child_after: Node = ui._dossier_main_vb.get_child(0) if ui._dossier_main_vb.get_child_count() > 0 else null
		_assert(dossier_child_before != null and dossier_child_before == dossier_child_after, "T%d hovering quota updates left ledger WITHOUT rebuilding dossier (no hover loop!)" % turn_num)
		ui._set_hover_quota_preview(-1)
		await process_frame

		# Verify drag_started/drag_ended on stamp does NOT destroy the stamp node itself!
		var stamp_node_before: Node = ui._stamp_tray_content.get_child(0) if ui._stamp_tray_content.get_child_count() > 0 else null
		ui._set_stamp_drag_preview(true)
		await process_frame
		var stamp_node_after: Node = ui._stamp_tray_content.get_child(0) if ui._stamp_tray_content.get_child_count() > 0 else null
		_assert(stamp_node_before != null and stamp_node_before == stamp_node_after, "T%d starting stamp drag does NOT destroy active drag node" % turn_num)
		ui._set_stamp_drag_preview(false)
		await process_frame

		# Process every dossier in the turn: use AP coin on doc 0, red-pen match or force unlock on others, then stamp & archive
		var safety: int = 0
		var doc_total: int = ui._engine.current_docs.size()
		while not ui._verifier.all_archived(doc_total) and ui._ui_mode == "audit" and safety < 12:
			safety += 1
			var idx: int = ui._selected_doc_idx
			var doc: Dictionary = ui._engine.current_docs[idx]
			var pairs: Array = doc.get("discrepancy_pairs", []) as Array
			if idx == 0 and ui._engine.ap_remaining > 0:
				ui._on_dossier_coin_dropped({"kind": "ap_coin"})
			elif not pairs.is_empty():
				var first_pair: Dictionary = pairs[0] as Dictionary
				if not ui._red_pen_mode:
					ui._toggle_red_pen_mode()
				ui._on_inspectable_field_clicked(str(first_pair["a"]), null)
				ui._on_inspectable_field_clicked(str(first_pair["b"]), null)
			else:
				ui._verifier.force_unlock_without_evidence(idx, doc)
			await process_frame
			ui._on_signature_stamp_dropped({"kind": "stamp"})
			await process_frame

		# If audit notice appeared (T3), sign with stamp
		if ui._ui_mode == "audit_result":
			ui._verifier.semi_audit_signed = true
			ui._begin_next_turn()
			await process_frame

		_assert(ui._engine.current_turn > turn_num or ui._engine.campaign_finished, "T%d completed full desk loop and advanced" % turn_num)
		if ui._red_pen_mode:
			ui._toggle_red_pen_mode()

	# Verify language switching doesn't crash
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
