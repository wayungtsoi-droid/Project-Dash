# Project-Dash（《二戰德軍後勤部門主管》）— S3.5 玩法重構灰盒（Papers, Please 式查驗）

Godot 4.8-stable（Compatibility 渲染器，鎖定於 `.godot-version`）純 2D 桌面審計遊戲。規格以 [`docs/PLAN_v1.1.md`](docs/PLAN_v1.1.md) 為準，平衡數據與判讀報告見 `docs/S3_BALANCE_REPORT.md`。

## S3.5 操作說明（灰盒互動層）

- **啟動灰盒桌面**：`godot4 --path . res://ui/main_greybox.tscn`（需本機 Godot 4.8-stable GUI）
- **雙頁卷宗並排**：左側為主申請表（8 欄 `InspectableField`，無系統異常提示燈號），點下方附件頁籤（`物流電報` / `上期回執` / `BOM 清單` / `通膨基準表`）即可抽出至右側並排對照；翻頁不扣時鐘。
- **紅筆標記（免費，0 AP / 0 信任懲罰）**：按 **滑鼠右鍵** 或點擊上方 **「紅筆標記」** 按鈕開啟標記模式；先點主表可疑欄位，再點證據欄位（附件或左側物流節點）完成自動紅圈連線。
  - 標對：解鎖下方木柄處置章托盤。
  - 標錯：連線轉灰、桌面座鐘前進 **+30 分鐘**（不扣信任）。
- **AP 銅幣兜底查核（2 枚 / 回合）**：從上方狀態條拖曳 **「AP 銅幣」** 壓到卷宗上，消耗 1 AP 呼叫 core `inspect_doc()`，系統紅筆圈出全部破綻；若本卷宗清白，則自動蓋上 **「查無異常」** 藍章並解鎖處置章。
- **紙面劃改核減**：點擊卷宗上的 **「核准實撥」** 欄位展開四檔圈選條（懸停時左側五池帳目卡會顯示虛線預扣與鉛筆字結餘）；選擇檔位後以紅筆劃掉原數字並寫入批示整數。
- **拖曳木柄處置章歸檔**：將托盤內的 **「木柄處置章」** 拖至卷宗 **簽章欄** 放開，觸發縮放微震、隨機偏移/傾角與佔位音效後滑入已歸檔木盤（座鐘 **+1.5 小時**）。
  - 若在未舉證下選擇 **「無證強制解鎖」** 並強行移送含破綻卷宗，將觸發錯殺 **−5 信任**。
  - 座鐘過 **16:00** 或操作停滯約 75 秒會觸發電報催辦（**純氛圍，絕不強制 Game Over**）。
- **半年審計通知單**：結算審計回合時，需親手將 **「木柄簽收章」** 拖曳至審計通知單簽收後進入下回合。
- **黑料夾**：右側有可用黑料時，可拖曳至任一派系卡片抵銷／施壓。

## 目錄結構

- `core/`：純整數、`RefCounted` 無頭核心（S3.5 凍結數值公式不動）；新增 `core/dossier_verifier.gd` 統一處理 `discrepancy_pairs[]` 判定、座鐘推進、AP 銅幣兜底與背景化帳務預覽（`ui/` 零帳務計算）。
- `data/csv/`、`data/json/`：主資料表與 `compile_csv.py` 編譯輸出（`doc_templates.json` 與 `handwritten_orders.json` 已加入 `pages[]` 與 `discrepancy_pairs[]`）。
- `ui/`：`main_greybox.tscn`、`main_greybox.gd`（Papers, Please 實體桌面）、`inspectable_field.gd`、`red_pen_overlay.gd`、`stamp_tool.gd`、`desk_drop_zone.gd`。
- `tools/`：`compile_csv.py`、`run_tests.sh`、`run_headless.sh`、`run_balance_grid.gd`。
- `tests/`：`test_runner.gd`（含 S3.5 查驗與歸檔流程自動化測試）、`test_csv_validator.py`。
- `.github/workflows/ci.yml`：PR 自動檢查（CSV `--strict` + pytest + Godot headless + 灰盒載入 + 500 局煙霧）與手動 `workflow_dispatch`（2,500 / 15,000 局）。

## 常用指令

```bash
# 編譯與嚴格檢查 CSV -> JSON（含 pages[] 與 discrepancy_pairs[]）
python3 tools/compile_csv.py --strict

# 執行全部測試（CSV 檢查 + pytest + Godot headless）
GODOT_BIN=godot4 bash tools/run_tests.sh

# 驗證灰盒桌面場景載入
godot4 --headless --path . --quit res://ui/main_greybox.tscn

# 執行 500 局守恆煙霧模擬
godot4 --headless --path . --script res://tools/run_balance_grid.gd -- --smoke=1

# 執行單場無頭模擬（固定種子）
GODOT_BIN=godot4 bash tools/run_headless.sh 100001 political_opportunist

# 啟動灰盒桌面 UI（需本機 Godot 4.8-stable GUI）
godot4 --path . res://ui/main_greybox.tscn
```
