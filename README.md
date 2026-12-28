# Project-Dash（《二戰德軍後勤部門主管》）— S2 平衡模擬與灰盒 UI

Godot 4.3-stable（Compatibility 渲染器，鎖定於 `.godot-version`）純 2D 桌面審計遊戲。規格以 [`docs/PLAN_v1.1.md`](docs/PLAN_v1.1.md) 為準，平衡數據與判讀報告見 `docs/S2_BALANCE_REPORT.md`。

## 目錄結構

- `core/`：純整數、`RefCounted` 無頭核心（補齊 `OPEN_QUESTIONS` 15 項裁決規則）
- `data/csv/`、`data/json/`：6 張主資料表、`campaign_profile.json`、`compile_csv.py` 編譯輸出
- `ui/`：`main_greybox.tscn` + `main_greybox.gd`（1920×1080 原生 Control 灰盒三欄 UI）
- `tools/`：`compile_csv.py`、`run_tests.sh`、`run_headless.sh`、`run_balance_grid.gd`
- `tests/`：`test_runner.gd`（82 項斷言含 15 項 S2 邊界案例）、`test_csv_validator.py`
- `.github/workflows/ci.yml`：PR 自動檢查（CSV + pytest + Godot headless + 灰盒載入 + 500 局煙霧）與手動 `workflow_dispatch`（2,500 / 15,000 局）

## 常用指令

```bash
# 編譯與嚴格檢查 6 張 CSV -> JSON
python3 tools/compile_csv.py

# 執行全部測試（CSV 檢查 + pytest + Godot headless 82 項）
GODOT_BIN=godot4 bash tools/run_tests.sh

# 執行單場無頭模擬（固定種子）
GODOT_BIN=godot4 bash tools/run_headless.sh 100001 political_opportunist

# 執行 6 組網格掃描（每組 2,500 局，共 15,000 局 + 邊界斷言）
godot4 --headless --path . --script res://tools/run_balance_grid.gd -- --seeds=500 --grid=1

# 啟動灰盒三欄 UI（需本機 Godot 4.3-stable GUI）
godot4 --path . res://ui/main_greybox.tscn
```
