extends SceneTree

## S3.7 P0 Experience-Layer Verification & Screenshot Capture Script
## Verifies:
##   - Document-based applicant presence (clipped ID photo + handwritten note + unit seal; NO face-to-face window)
##   - P0-1 tactile FX: discrepancy circle/tag/strike-through, color-coded stamps, brass streak counter & badges (3/5/8)
##   - P0-3: live telegram strip, delayed consequence callback (T1->T2 chain with slip thumbnail), rotary phone interrupt, bribe parcel mat
## Run headless: godot4 --headless --path . --script res://tests/test_s37_fun.gd
## Capture PNGs: xvfb-run -a godot4 --path . --resolution 1600x900 --script res://tests/test_s37_fun.gd -- --screenshots=<dir>

var _passed: int = 0
var _failed: int = 0
var _shot_dir: String = ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshots="):
			_shot_dir = arg.substr("--screenshots=".length())
	call_deferred("_run_all")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % msg)
	else:
		_failed += 1
		printerr("[FAIL] %s" % msg)


func _save_shot(filename: String) -> void:
	if _shot_dir == "":
		return
	for _i in range(4):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img != null:
		var path: String = _shot_dir.path_join(filename)
		img.save_png(path)
		print("[SHOT] saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])


func _run_all() -> void:
	var packed: PackedScene = load("res://ui/main_greybox.tscn") as PackedScene
	_assert(packed != null, "main_greybox.tscn loads cleanly")
	if packed == null:
		quit(1)
		return

	var ui := packed.instantiate()
	root.add_child(ui)
	for _i in range(4):
		await process_frame

	# 1. Data table loaded
	var pdata: Dictionary = ui._desk_events.data
	_assert((pdata.get("archetypes", {}) as Dictionary).size() == 4, "presenters.json has 4 archetypes")
	_assert((pdata.get("phone_events", []) as Array).size() >= 2, "presenters.json has phone_events")
	_assert((pdata.get("bribe_items", []) as Array).size() == 4, "presenters.json has 4 bribe items")

	# 2. Enter Turn 1 audit desk -> verify document-based ApplicantLetterCard
	ui._appointment_done = true
	ui._ui_mode = "audit"
	ui._refresh_all()
	for _i in range(4):
		await process_frame
	if ui._applicant_letter != null:
		ui._applicant_letter.reveal_immediately()
	_assert(ui._applicant_letter != null and ui._applicant_letter.visible, "ApplicantLetterCard visible on audit desk")
	_assert(ui._streak_lbl != null and ui._streak_lbl.text.contains("00"), "Brass streak counter initializes to 00")
	await _save_shot("s37_applicant_letter.png")

	# 3. Trigger discrepancy caught FX (circle + accusation tag + strike-through + urgent wire)
	ui._on_dossier_coin_dropped({"kind": "ap_coin"})
	for _i in range(6):
		await process_frame
	if ui._applicant_letter != null:
		ui._applicant_letter.reveal_immediately()
	_assert(ui._fx_overlay != null and ui._fx_overlay._tags.size() >= 1, "Discrepancy spawns floating accusation tag")
	_assert(ui._fx_overlay != null and ui._fx_overlay._circles.size() == 2, "Discrepancy spawns TWO red circles (main + evidence)")
	var c0_tgt: Control = ui._fx_overlay._circles[0].get("target", null) as Control
	var c1_tgt: Control = ui._fx_overlay._circles[1].get("target", null) as Control
	_assert(c0_tgt != null and c0_tgt == ui._field_registry.get("main.demand", null), "Circle 0 locked onto main.demand (60 千噸)")
	_assert(c1_tgt != null and c1_tgt == ui._field_registry.get("wire.fuel_demand", null), "Circle 1 locked onto wire.fuel_demand (上限 30 千噸)")
	await _save_shot("s37_discrepancy_tag.png")
	if ui._fx_overlay != null:
		ui._fx_overlay.clear_all()

	# 4. Streak counter & badges (3/5/8)
	var b3: Dictionary = ui._desk_events.record_accuracy(true)
	b3 = ui._desk_events.record_accuracy(true)
	b3 = ui._desk_events.record_accuracy(true)
	_assert(str(b3.get("new_badge", "")) == "零誤差算盤", "Streak 3 unlocks 零誤差算盤 badge")
	ui._desk_events.record_accuracy(false)
	_assert(ui._desk_events.streak == 0, "Inaccuracy resets brass streak counter to 0")
	ui._refresh_streak_ui()

	# 5. Physical Bribery Parcel Mat (switch to T1 doc 1 where bribe is guaranteed)
	ui._selected_doc_idx = 1
	ui._select_default_attachment_for_doc()
	ui._refresh_all()
	for _i in range(3):
		await process_frame
	ui._maybe_offer_bribe_for_current_doc(true)
	for _i in range(4):
		await process_frame
	_assert(ui._bribe_mat != null and ui._bribe_mat.visible, "Physical bribe parcel mat appears with drop zones")
	await _save_shot("s37_bribe_parcel.png")
	ui._on_bribe_resolved("report", ui._desk_events.pick_bribe_item(ui._engine, 1))
	for _i in range(2):
		await process_frame
	_assert(ui._bribe_mat == null or not ui._bribe_mat.visible, "Bribe parcel dismissed after resolving")

	# 6. Rotary Phone Interrupt overlay
	var ev_data: Dictionary = ui._desk_events.pick_phone_event(ui._engine)
	ui._phone_panel.start_ring(ev_data, "zh_tw")
	ui._phone_panel._on_answer_clicked()
	for _i in range(4):
		await process_frame
	_assert(ui._phone_panel.visible, "Rotary phone interrupt overlay visible with choices")
	await _save_shot("s37_phone_interrupt.png")
	ui._phone_panel.force_dismiss()

	# 7. Delayed Consequence Callback (T1 -> T2 full demo chain with thumbnail & back-link)
	var demo_rec: Dictionary = ui._consequences.register_disposition(
		1, 0, "BATCH-114", "第114步兵團", "east_center", 0, false, true, "駁回追回", Color(0.58, 0.14, 0.14), 100001
	)
	_assert(int(demo_rec.get("due_turn", 0)) == 2, "T1 doc 0 consequence scheduled for T2")
	var due_t2: Array[Dictionary] = ui._consequences.collect_due_callbacks(2)
	_assert(due_t2.size() == 1, "T2 collects delayed consequence callback")
	_assert(str((due_t2[0]["report"] as Dictionary).get("link_line", "")).contains("第1回合"), "Callback links back to exact turn & batch")
	_assert(ui._consequences.is_theater_stricken("east_center"), "Wrong rejection marks unit theater stricken")
	ui._pending_tg_delay = 0.0
	ui._pending_tg_text = ""
	ui._show_callback_card(due_t2[0])
	for _i in range(4):
		await process_frame
	_assert(ui._live_tg_panel.visible and ui._tg_thumb_canvas.visible, "Callback telegram card displays slip thumbnail")
	await _save_shot("s37_telegram_callback.png")

	ui.queue_free()
	await process_frame
	print("S37_FUN_SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
