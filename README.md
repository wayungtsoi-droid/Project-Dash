# Project-Dash（《二戰德軍後勤部門主管》）— S1 無頭核心與資料管線

Godot 4（Compatibility 渲染器）純 2D 桌面審計遊戲的 S1 骨架實作。規格以 [`docs/PLAN_v1.1.md`](docs/PLAN_v1.1.md) 為準，未定數值列於 [`docs/OPEN_QUESTIONS.md`](docs/OPEN_QUESTIONS.md)。

## 目錄結構

- `core/`：純整數、`RefCounted` 無頭核心（無 UI 引用、無回合魔術數字）
  - `types.gd`（M0 預留接口：`CalendarConfig`、`RunContext.modifiers`、雙層 `audit_log`、`reports[]`）
  - `deterministic_rng.gd`（64-bit SplitMix64 子生成器：`doc` / `bombing` / `threshold`）
  - `ledger.gd`（五池純整數守恆、期票到期表、通膨離散階梯、強制展期）
  - `turn_engine.gd`（日曆驅動 4 階段、固定 4 槽＋浮動第 5 槽、2 AP、四檔核減）
  - `doc_generator.gd`（44 手寫排程＋28 模板四維防重複）
  - `faction_audit.gd`（三派系信任聚合、偏差率與階梯、黑料上限 3、保護傘、替罪羊）
  - `delayed_queue.gd`（定時／累積閾值／骨牌三觸發、三級後果、`reports[]`）
  - `anchor_tracker.gd`（6 具名錨點、5 檔離散狀態、轉折單號、`reports[]`）
  - `save_manager.gd`（JSON 存檔、回合快照、canonical JSON SHA-256 checksum、`schema_version` 檢查）
  - `headless_sim.gd`（無頭模擬器入口＋5 策略 bot 介面，S1 實作 `blind_avg`）
- `data/csv/`：6 張主資料表（`campaign_calendar`, `resource_curves`, `doc_templates`, `handwritten_orders`, `faction_rules`, `anchors`）
- `data/json/`：編譯輸出 JSON 與 `campaign_profile.json`
- `tools/`：`compile_csv.py`、`run_tests.sh`、`run_headless.sh`
- `tests/`：`test_runner.gd`、`test_csv_validator.py`
- `ui/`、`assets/`：S1 預留空目錄

## 常用指令

```bash
# 編譯與嚴格檢查 6 張 CSV -> JSON
python3 tools/compile_csv.py

# 執行全部測試（CSV 檢查 + pytest + Godot headless）
GODOT_BIN=godot4 bash tools/run_tests.sh

# 執行無頭模擬器（固定種子）
GODOT_BIN=godot4 bash tools/run_headless.sh 42 blind_avg
```
