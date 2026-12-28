#!/usr/bin/env bash
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-godot4}"
SEED="${1:-42}"
BOT="${2:-blind_avg}"

"$GODOT_BIN" --headless --path . --script res://core/headless_sim.gd -- --seed="$SEED" --bot="$BOT"
