extends SceneTree

## Batch balance simulator & 6-cell grid scan runner for Project-Dash (S2-A).
## Runs:
##   - 5 formal bots x N seeds (default 500, master_seed 100001..100500) = 2,500 games/cell
##   - 2 edge assertion bots (all_approve, all_cut) x 50 seeds (excluded from balance pool)
## Usage:
##   godot4 --headless --script res://tools/run_balance_grid.gd -- --seeds=500 --grid=1

const SimScript := preload("res://core/headless_sim.gd")


func _init() -> void:
	var n_seeds: int = 500
	var run_grid: bool = false
	var start_seed: int = 100001
	var smoke_only: bool = false

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			n_seeds = int(arg.substr(8))
		elif arg == "--grid=1":
			run_grid = true
		elif arg == "--smoke=1":
			smoke_only = true
			n_seeds = 100

	var bundle: Dictionary = SimScript.load_default_bundle()
	var results: Dictionary = {"smoke_only": smoke_only, "seeds_per_bot": n_seeds, "start_seed": start_seed}

	if smoke_only:
		results["baseline"] = _run_cell(bundle, start_seed, n_seeds, {})
	elif run_grid:
		var grid_out: Array[Dictionary] = []
		for dark_pct in [7, 8, 9]:
			for umb_thr in [75, 70]:
				var override: Dictionary = {
					"dark_edit_pct": dark_pct,
					"umbrella_trust_threshold": umb_thr,
				}
				var cell: Dictionary = _run_cell(bundle, start_seed, n_seeds, override)
				cell["dark_edit_pct"] = dark_pct
				cell["umbrella_trust_threshold"] = umb_thr
				grid_out.append(cell)
		results["grid"] = grid_out
		results["edge_assertions"] = _run_edge_assertions(bundle, start_seed, 50)
	else:
		results["baseline"] = _run_cell(bundle, start_seed, n_seeds, {})
		results["edge_assertions"] = _run_edge_assertions(bundle, start_seed, 50)

	print(JSON.stringify(results, "  "))
	var ok: bool = true
	if results.has("baseline"):
		var b: Dictionary = results["baseline"]
		ok = int(b["conservation_errors"]) == 0 and int(b["negative_pool_events"]) == 0 and int(b["audit_trail_missing"]) == 0
	elif results.has("grid"):
		for c in results["grid"]:
			if int(c["conservation_errors"]) != 0 or int(c["negative_pool_events"]) != 0 or int(c["audit_trail_missing"]) != 0:
				ok = false
	quit(0 if ok else 1)


func _run_edge_assertions(bundle: Dictionary, start_seed: int, n_edge: int) -> Dictionary:
	var out: Dictionary = {}
	for bot in SimScript.EDGE_BOT_NAMES:
		var wins: int = 0
		var cons_err: int = 0
		var neg_err: int = 0
		var endings: Dictionary = {}
		for i in range(n_edge):
			var r: Dictionary = SimScript.run_simulation(start_seed + i, bot, {}, bundle)
			var er: String = str(r.get("ending_reason", ""))
			if er == "completed_campaign":
				wins += 1
			endings[er] = int(endings.get(er, 0)) + 1
			cons_err += int(r.get("conservation_errors", 0))
			neg_err += int(r.get("negative_pool_events", 0))
		out[bot] = {
			"games": n_edge,
			"pass_count": wins,
			"conservation_errors": cons_err,
			"negative_pool_events": neg_err,
			"endings": endings,
		}
	return out


func _run_cell(bundle: Dictionary, start_seed: int, n_seeds: int, override: Dictionary) -> Dictionary:
	var total_games: int = 0
	var cons_errors: int = 0
	var neg_events: int = 0
	var audit_missing: int = 0
	var bot_stats: Dictionary = {}
	var death_counts: Dictionary = {}
	var death_counts_excl_blind: Dictionary = {}
	var total_docs_sum: int = 0
	var total_turns_sum: int = 0
	var early_deaths_t1_t4: int = 0
	var max_turn_seen: int = 0
	var agg_phase_front: Dictionary = {"phase_1": 0, "phase_2": 0, "phase_3": 0}
	var agg_phase_total: Dictionary = {"phase_1": 0, "phase_2": 0, "phase_3": 0}
	var agg_t23_nonblind: int = 0
	var agg_games_nonblind: int = 0

	for bot in SimScript.BOT_NAMES:
		var wins: int = 0
		var t12_umb: int = 0
		var umb_ever: int = 0
		var t23_cnt: int = 0
		var b_deaths: Dictionary = {}
		var b_audit: Dictionary = {"pass": 0, "reprimand": 0, "investigation": 0, "arrest": 0}
		var b_anchors: Dictionary = {"stable": 0, "strained": 0, "critical": 0, "lost": 0, "survived": 0}
		var b_turns_sum: int = 0
		var b_docs_sum: int = 0
		var b_frontline_pct_sum: int = 0
		var b_early_death: int = 0
		var umb_thr: int = int(override.get("umbrella_trust_threshold", int((bundle["profile"]["modifiers"] as Dictionary).get("umbrella_trust_threshold", 75))))

		for i in range(n_seeds):
			var r: Dictionary = SimScript.run_simulation(start_seed + i, bot, override, bundle)
			total_games += 1
			cons_errors += int(r.get("conservation_errors", 0))
			neg_events += int(r.get("negative_pool_events", 0))
			if not bool(r.get("audit_trail_complete", false)):
				audit_missing += 1
			var turns: int = int(r.get("turns_played", 0))
			b_turns_sum += turns
			total_turns_sum += turns
			if turns > max_turn_seen:
				max_turn_seen = turns
			var d_cnt: int = int(r.get("total_docs", 0))
			b_docs_sum += d_cnt
			total_docs_sum += d_cnt
			b_frontline_pct_sum += int(r.get("frontline_share_pct", 0))
			var pf: Dictionary = r.get("phase_frontline_bv", {}) as Dictionary
			var pt: Dictionary = r.get("phase_total_bv", {}) as Dictionary
			for pk in ["phase_1", "phase_2", "phase_3"]:
				agg_phase_front[pk] = int(agg_phase_front[pk]) + int(pf.get(pk, 0))
				agg_phase_total[pk] = int(agg_phase_total[pk]) + int(pt.get(pk, 0))

			if bool(r.get("reached_t23", false)):
				t23_cnt += 1
				if bot != "blind_avg":
					agg_t23_nonblind += 1
			if bot != "blind_avg":
				agg_games_nonblind += 1

			var er: String = str(r.get("ending_reason", ""))
			if er == "completed_campaign":
				wins += 1
			else:
				b_deaths[er] = int(b_deaths.get(er, 0)) + 1
				death_counts[er] = int(death_counts.get(er, 0)) + 1
				if bot != "blind_avg":
					death_counts_excl_blind[er] = int(death_counts_excl_blind.get(er, 0)) + 1
				if turns <= 4:
					b_early_death += 1
					early_deaths_t1_t4 += 1

			if int(r.get("max_trust_before_t12", 0)) >= umb_thr:
				t12_umb += 1
			if bool(r.get("reached_umbrella", false)):
				umb_ever += 1

			var ag: Dictionary = r.get("audit_grades", {}) as Dictionary
			for gk in b_audit.keys():
				b_audit[gk] = int(b_audit[gk]) + int(ag.get(gk, 0))
			var ae: Dictionary = r.get("anchor_endings", {}) as Dictionary
			for ak in b_anchors.keys():
				b_anchors[ak] = int(b_anchors[ak]) + int(ae.get(ak, 0))

		bot_stats[bot] = {
			"games": n_seeds,
			"pass_rate_pct": (wins * 100) / n_seeds,
			"wins": wins,
			"t12_ge_umbrella_pct": (t12_umb * 100) / n_seeds,
			"ever_umbrella_pct": (umb_ever * 100) / n_seeds,
			"reached_t23_pct": (t23_cnt * 100) / n_seeds,
			"avg_turns_x10": (b_turns_sum * 10) / n_seeds,
			"avg_docs_x10": (b_docs_sum * 10) / maxi(1, b_turns_sum),
			"avg_frontline_share_pct": b_frontline_pct_sum / n_seeds,
			"early_death_t1_t4_pct": (b_early_death * 100) / n_seeds,
			"deaths": b_deaths,
			"audit_grades": b_audit,
			"anchor_endings": b_anchors,
		}

	var p_comp: int = int(bot_stats["compliant_bureaucrat"]["pass_rate_pct"])
	var p_iron: int = int(bot_stats["iron_auditor"]["pass_rate_pct"])
	var p_oppo: int = int(bot_stats["political_opportunist"]["pass_rate_pct"])
	var spread: int = maxi(p_comp, maxi(p_iron, p_oppo)) - mini(p_comp, mini(p_iron, p_oppo))

	var death_pcts: Dictionary = {}
	var total_deaths: int = 0
	for dk in death_counts.keys():
		total_deaths += int(death_counts[dk])
	for dk in death_counts.keys():
		death_pcts[dk] = (int(death_counts[dk]) * 100) / maxi(1, total_deaths)

	var death_pcts_excl_blind: Dictionary = {}
	var total_deaths_excl_blind: int = 0
	for dk in death_counts_excl_blind.keys():
		total_deaths_excl_blind += int(death_counts_excl_blind[dk])
	for dk in death_counts_excl_blind.keys():
		death_pcts_excl_blind[dk] = (int(death_counts_excl_blind[dk]) * 100) / maxi(1, total_deaths_excl_blind)

	var phase_front_pct: Dictionary = {}
	var total_f_bv: int = 0
	var total_all_bv: int = 0
	for pk in ["phase_1", "phase_2", "phase_3"]:
		var fv: int = int(agg_phase_front[pk])
		var tv: int = int(agg_phase_total[pk])
		phase_front_pct[pk] = ((fv * 100) / tv) if tv > 0 else 0
		total_f_bv += fv
		total_all_bv += tv

	return {
		"total_games": total_games,
		"conservation_errors": cons_errors,
		"negative_pool_events": neg_events,
		"audit_trail_missing": audit_missing,
		"avg_docs_per_turn_x10": (total_docs_sum * 10) / maxi(1, total_turns_sum),
		"frontline_share_overall_pct": ((total_f_bv * 100) / total_all_bv) if total_all_bv > 0 else 0,
		"phase_frontline_share_pct": phase_front_pct,
		"reached_t23_nonblind_pct": (agg_t23_nonblind * 100) / maxi(1, agg_games_nonblind),
		"early_death_t1_t4_pct": (early_deaths_t1_t4 * 100) / maxi(1, total_games),
		"max_turn_seen": max_turn_seen,
		"main_3_spread_pct": spread,
		"death_counts": death_counts,
		"death_share_pct": death_pcts,
		"death_counts_excl_blind": death_counts_excl_blind,
		"death_share_excl_blind_pct": death_pcts_excl_blind,
		"bots": bot_stats,
	}
