extends SceneTree

## Headless simulator CLI entry point for Project-Dash (S1).
## Usage:
##   godot4 --headless --script res://core/headless_sim.gd -- --seed=12345 --bot=blind_avg
##
## Defines the 5 baseline bot strategy interfaces from Plan Ch. 11:
##   - blind_avg (implemented in S1: no inspection, stamps 60% on all docs)
##   - compliant_bureaucrat (S2 stub)
##   - iron_auditor (S2 stub)
##   - political_opportunist (S2 stub)
##   - conscience_resistor (S2 stub)

const BOT_NAMES: Array[String] = [
	"blind_avg",
	"compliant_bureaucrat",
	"iron_auditor",
	"political_opportunist",
	"conscience_resistor",
]


func _init() -> void:
	var seed_val: int = 42
	var bot_name: String = "blind_avg"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed_val = int(arg.substr(7))
		elif arg.begins_with("--bot="):
			bot_name = arg.substr(6)

	var result: Dictionary = run_simulation(seed_val, bot_name)
	print(JSON.stringify(result, "  "))
	quit(0 if bool(result.get("ok", false)) else 1)


static func decide_for_bot(bot_name: String, engine: TurnEngine, docs: Array[Dictionary]) -> Array[Dictionary]:
	# S1 implements blind_avg; other 4 strategies are reserved interfaces for S2.
	var decisions: Array[Dictionary] = []
	match bot_name:
		"blind_avg", _:
			for _d in docs:
				decisions.append({"quota_pct": 60, "falsify_tag": "none"})
	# Unused parameter guard for GDScript
	if engine == null:
		return decisions
	return decisions


static func run_simulation(seed_val: int, bot_name: String) -> Dictionary:
	if not BOT_NAMES.has(bot_name):
		return {"ok": false, "error": "unknown bot: %s" % bot_name}

	var profile_dict: Dictionary = DashTypes.load_json_dict("res://data/json/campaign_profile.json")
	var cal_dict: Dictionary = DashTypes.load_json_dict("res://data/json/campaign_calendar.json")
	var curves_dict: Dictionary = DashTypes.load_json_dict("res://data/json/resource_curves.json")
	var factions_dict: Dictionary = DashTypes.load_json_dict("res://data/json/faction_rules.json")
	var anchors_dict: Dictionary = DashTypes.load_json_dict("res://data/json/anchors.json")
	var hw_dict: Dictionary = DashTypes.load_json_dict("res://data/json/handwritten_orders.json")
	var tpl_dict: Dictionary = DashTypes.load_json_dict("res://data/json/doc_templates.json")

	var ctx := DashTypes.RunContext.new()
	ctx.load_profile(profile_dict, cal_dict, seed_val)

	var engine := TurnEngine.new()
	engine.setup(ctx, curves_dict, factions_dict, anchors_dict, hw_dict, tpl_dict)

	var history: Array[Dictionary] = []
	var safety_limit: int = ctx.calendar.total_turns + 1
	for _step in range(safety_limit):
		if engine.campaign_finished:
			break
		var turn_start: Dictionary = engine.begin_turn()
		var docs: Array[Dictionary] = turn_start.get("docs", [])
		var decisions: Array[Dictionary] = decide_for_bot(bot_name, engine, docs)
		var turn_end: Dictionary = engine.stamp_and_settle_turn(decisions)
		history.append({
			"turn": int(turn_end.get("turn", 0)),
			"ym": str(turn_end.get("ym", "")),
			"doc_count": int(turn_end.get("doc_count", 0)),
			"balances": turn_end.get("balances", {}),
			"trust": turn_end.get("trust", {}),
			"deviation_pct": int(turn_end.get("deviation_pct", 0)),
			"audit_grade": str((turn_end.get("audit_result", {}) as Dictionary).get("grade", "")),
		})

	return {
		"ok": true,
		"seed": seed_val,
		"bot": bot_name,
		"turns_played": history.size(),
		"ending_reason": engine.ending_reason,
		"history": history,
	}
