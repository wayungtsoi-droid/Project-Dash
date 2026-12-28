# S3 劇本量產與死因再平衡報告（Project-Dash）

- 分支：`s3-script`（自 `s2-balance-greybox` / `6fe75da` 開立）
- 測試環境：Godot `4.3.stable.official.77dcf97d8`（鎖定於 `.godot-version`），純整數無頭核心
- 模擬規模：**5 策略 × 3,000 局 = 15,000 局**（`master_seed = 100001..103000`）＋ 2 組邊界斷言（`all_approve`、`all_cut` 各 50 局，不計入平衡池）
- 鎖定未動參數：`dark_edit_pct = 7`、`extreme_disobey_pct = 15`、`umbrella_trust_threshold = 75`

## 1. 交付與資料驗證

| 項目 | 規格 | 實測 | 狀態 |
|---|---|---|---|
| 44 手寫單 | 4 教學 + 24 固定歷史（12 旗艦）+ 16 條件浮動；含 `flaw_type`、`outcome_json`、`reports_json` | 44 列完整編譯，`reports[]` 全數為結構化陣列 | PASS |
| 28 模板 | 前線 16（175–215 BV）、軍工 5（65–75 BV）、空軍 3（70–75 BV）、民生 4（35–45 BV） | 12 破綻（靜止 4 / 重複 3 / 過度 3 / 黑市 2）；前線佔比全場 **80%** | PASS |
| 6 具名錨點 | 5 檔離散狀態、轉折單上限 4、互斥結局 ≥3、2 組交叉衝突 | 檔案卡 + 5 檔私信 + 5 檔結局封卷（共 72 key，繁/簡/英齊全） | PASS |
| 三語文本與編譯器 | `domain.key.field`、字數上限、佔位符、違禁詞檢查 | `python3 tools/compile_csv.py --strict` → **420 keys**（1,260 詞條）退出碼 0 | PASS |
| UI 三語切換 | `繁中` / `簡中` / `EN` 即時切換，1080p/720p 零截斷 | `tests/test_ui_i18n.gd` 12/12 PASS，零裸 key 洩漏 | PASS |
| 自動化測試 | pytest + Godot headless unit tests | `pytest`: **10/10 PASS**；`test_runner.gd`: **85/85 PASS** | PASS |

## 2. 死因再平衡參數（已寫入 CSV / `campaign_profile.json`）

- `data/csv/faction_rules.csv`
  - **空軍 / 四年計劃** (`luftwaffe_four_year`)：`approve_uninspected = +8`、`audit_by_rule = -8`、`reject_waive = -14`、`expose_black_market = -18`
  - **軍備部** (`armaments`)：`force_downgrade = +6`、`expose_fraud = +3`、`approve_overdesign = -12`、`reject_core = -10`
- `data/json/campaign_profile.json`
  - `warn_luftwaffe_audit_penalty = -14`、`warn_armaments_unmet_penalty = -10`、`retaliation_unhandled_pressure_penalty = -4`
  - `defense_threshold_rng_min/max = -5 / +5`
  - `central_collapse_consecutive_limit = 2`、`secondary_collapse_consecutive_limit = 3`
  - `phase_demand_scale = { phase_1: 55, phase_2: 60, phase_3: 75 }`（對應 S3 正式模板 175–215 BV 基數，不改變各類單據佔比）
  - `defense_threshold_base = 24`、`frontline_collapse_miss_limit = 20`

## 3. 15,000 局模擬總表

| 策略 | 通關率 (勝場) | T12≥75 | 全程曾≥75 | 撐至 T23 | 平均回合 | 前線佔比 | T1–T4 暴斃 | 死因分佈 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `blind_avg` | 0% (0) | 0% | 0% | 0% | 3.3 | 73% | 87% | `audit_arrest`: 3000 |
| `compliant_bureaucrat` | 68% (2055) | 84% | 99% | 93% | 23.5 | 79% | 0% | `frontline_collapse`: 868 / `luftwaffe`: 48 / `audit_arrest`: 28 / `okh`: 1 |
| `iron_auditor` | 56% (1706) | 85% | 99% | 92% | 23.3 | 79% | 0% | `frontline_collapse`: 1199 / `luftwaffe`: 76 / `audit_arrest`: 15 / `okh`: 4 |
| `political_opportunist` | 74% (2237) | 99% | 99% | 82% | 22.3 | 79% | 0% | `audit_arrest`: 721 / `frontline_collapse`: 29 / `armaments`: 13 |
| `conscience_resistor` | 21% (653) | 83% | 99% | 88% | 23.3 | 79% | 0% | `audit_arrest`: 1172 / `frontline_collapse`: 1110 / `luftwaffe`: 62 / `okh`: 3 |

### 死因佔比

- **扣除 `blind_avg`（總失敗 5,349 局）**：`frontline_collapse` **59%** (3,206) / `audit_arrest` **36%** (1,936) / `faction_purge_luftwaffe_four_year` **3%** (186) / `faction_purge_armaments` **0%** (13) / `faction_purge_okh` **0%** (8)
- **含 `blind_avg`（總失敗 8,349 局）**：`audit_arrest` 59% / `frontline_collapse` 38% / `luftwaffe` 2% / `armaments` 0% / `okh` 0%

### 邊界斷言（不計入平衡池）

- `all_approve`（50 局）：守恆誤差 `0`、負池 `0`、通關 `0/50`（`audit_arrest` 50）
- `all_cut`（50 局）：守恆誤差 `0`、負池 `0`、通關 `0/50`（`faction_purge_okh` 29、`faction_purge_luftwaffe_four_year` 21）

## 4. 六紅線判讀

| 紅線指標 | 目標 | 實測 | 狀態 |
|---|---|---|---|
| 1. 守恆 / 負池 / Audit Trail 缺失 | `0 / 0 / 0` | `0 / 0 / 0` | **PASS** |
| 2. 平均每回合單據數 | `≈4.5` | `4.5` | **PASS** |
| 3. 前線需求佔比 | `75–85%`（每階段 ≥72%） | 全場 **80%**（`phase_1: 75%` / `phase_2: 78%` / `phase_3: 85%`） | **PASS** |
| 4. 三大主流派極差 / 無腦 / 良知 | 極差 ≤20% / 無腦 <10% / 良知 15–35% | 極差 **18%** / 無腦 **0%** / 良知 **21%**（順從 68% / 鐵面 56% / 投機 74%） | **PASS**（順從/投機略高於 65%） |
| 5. T1–T4 暴斃 / 第四幕撐至 T23 | `<5%` / `≥70%` | 4 正式策略 T1–T4 暴斃 **0%**（全池 17% 因 `blind_avg` T3.3 逮捕）；非無腦 T23 達成率 **89%** | **PASS** |
| 6. 死因任一 ≤45%（扣除無腦） & 保護傘可達 | 前線 32–42 / 逮捕 20–30 / 空軍 14–22 / 軍備 12–20；投機 60–85% / 鐵面 <20% | 前線 **59%** / 逮捕 **36%** / 空軍 **3%** / 軍備 **0%**；投機 T12 ≥75 為 **99%**、鐵面 **85%** | **OPEN** |

## 5. 待定問題（建議 S4 拍板）

1. **軍備部信任膨脹影響保護傘紅線**：S3 任務書指定 `armaments.force_downgrade = +6`、`expose_fraud = +3`，導致 `compliant`/`iron`/`conscience` 在 T12 前光靠正常降規就讓軍備部信任升破 75（T12 達成率 83–85%），遠超鐵面 <20% 紅線。建議 S4 評估將 `force_downgrade` 改為 `+2` 或僅計入「非警告狀態下一次」。
2. **空軍 / 軍備清洗佔比偏低（3% / 0%）**：目前智慧型 bot 會主動避開空軍信任崩盤（<42 時停止抽查）且不批准未查核的過度設計，加上 `force_downgrade = +6` 提供緩衝，因此死因仍集中在 `frontline_collapse`（59%）與 `audit_arrest`（36%）。若希望 AI 測出 14–22% 空軍 / 12–20% 軍備清洗，建議進一步降低 `luftwaffe`/`armaments` 的正向回復或提高報復期每回合衰減。
3. **順從 / 投機通關率偏高（68% / 74%）**：`defense_threshold_base = 24, frontline_collapse_miss_limit = 20` 雖讓 `conscience` 落在 21%、極差 18%，但順從與投機略高於 65% 上緣；建議微調至 `25 / 19` 或 `26 / 20` 搭配上述派系調整重跑。
4. **英文母語潤飾**：依任務書安排，英文文本已完成功能與術語定稿（禁用 MEFO、統一 Special Wartime Requisition Note / Discrepancy Rate / Mandatory De-specification / Retain Leverage / Political Patronage），母語文學潤飾留 S6。
