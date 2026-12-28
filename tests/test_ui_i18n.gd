extends SceneTree

## Headless verification for trilingual UI switching (zh_tw / zh_cn / en)
## and 1920x1080 / 1280x720 layout bounds with zero raw key leakage.

func _init() -> void:
	var packed: PackedScene = load("res://ui/main_greybox.tscn")
	if packed == null:
		printerr("[FAIL] could not load main_greybox.tscn")
		quit(1)
		return
	var ui: Control = packed.instantiate() as Control
	root.add_child(ui)

	var failed: int = 0
	var passed: int = 0

	for sz in [Vector2(1920, 1080), Vector2(1280, 720)]:
		ui.size = sz
		for lang in ["zh_tw", "zh_cn", "en"]:
			ui.call("set_language", lang)
			var bad_keys: Array[String] = []
			_check_node_texts(ui, bad_keys)
			if bad_keys.is_empty():
				passed += 1
				print("[PASS] %dx%d lang=%s zero raw key leaks" % [int(sz.x), int(sz.y), lang])
			else:
				failed += 1
				printerr("[FAIL] %dx%d lang=%s leaked keys: %s" % [int(sz.x), int(sz.y), lang, ", ".join(bad_keys)])
			# Check panel widths do not overflow viewport
			if ui.size.x > sz.x + 1.0 or ui.size.y > sz.y + 1.0:
				failed += 1
				printerr("[FAIL] %dx%d lang=%s root overflow: %s" % [int(sz.x), int(sz.y), lang, str(ui.size)])
			else:
				passed += 1
				print("[PASS] %dx%d lang=%s root bounds fit" % [int(sz.x), int(sz.y), lang])

	ui.queue_free()
	print("UI_I18N_SUMMARY: passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _check_node_texts(node: Node, bad_keys: Array[String]) -> void:
	if node is Label:
		var t: String = (node as Label).text
		if t.begins_with("ui.") or t.begins_with("doc.") or t.begins_with("anc.") or t.begins_with("clue.") or t.begins_with("rpt."):
			bad_keys.append(t)
	elif node is Button:
		var bt: String = (node as Button).text
		if bt.begins_with("ui.") or bt.begins_with("doc.") or bt.begins_with("anc."):
			bad_keys.append(bt)
	for ch in node.get_children():
		_check_node_texts(ch, bad_keys)
