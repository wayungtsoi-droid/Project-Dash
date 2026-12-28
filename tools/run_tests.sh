#!/usr/bin/env bash
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-godot4}"

echo "==> 1. Compiling & validating CSV -> JSON"
python3 tools/compile_csv.py

echo "==> 2. Running CSV validator pytest suite"
pytest -q tests/test_csv_validator.py

echo "==> 3. Running Godot headless core test suite"
"$GODOT_BIN" --headless --path . --script res://tests/test_runner.gd
