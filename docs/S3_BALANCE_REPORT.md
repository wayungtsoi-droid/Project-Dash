# S3 劇本量產與死因再平衡報告（Project-Dash · Tune D 定案版）

- 分支：`s3-script`（自 `s2-balance-greybox` / `6fe75da` 開立）
- 測試環境：Godot `4.3.stable.official.77dcf97d8`（鎖定於 `.godot-version`），純整數無頭核心
- 模擬規模：**5 策略 × 3,000 局 = 15,000 局**（`master_seed = 100001..103000`）＋ 2 組邊界斷言（`all_approve`、`all_cut` 各 50 局，不計入平衡池）
- **鎖定未動參數**：`dark_edit_pct = 7`、`extreme_disobey_pct = 15`、`umbrella_trust_threshold = 75`、偏差階梯（`5% / 12% / 20%`）

## 1. 最終選定參數（全數寫入 CSV / `campaign_profile.json`）

### `data/csv/faction_rules.csv`
| 派系 | 初始 | 警告/報復/清算 | 配額增減 (100/60/30/0) | 行為增減 |
|---|---:|---|---|---|
| `okh` | 55 | 30–40 / 15–29 / <15 (2T) | `+4 / 0 / -3 / -6` | `expose_fraud = -8` |
| `luftwaffe_four_year` | 55 | 30–40 / 15–29 / <21 (2T) | — | `approve_uninspected = +5`、`audit_by_rule = -11`、`reject_waive = -18`、`expose_black_market = -22` |
| `armaments` | 55 | 30–40 / 15–29 / <20 (2T) | — | `force_downgrade = +1`、`expose_fraud = +1`、`approve_overdesign = -16`、`reject_core = -15` |

> 程式防弊修正：`core/turn_engine.gd` 僅限 `is_fraud && is_inspected && flaw_type == "overdesign"` 才可觸發 `force_downgrade` 獎勵，避免對清白單重複或誤領信任；未更動任何鎖定值與數學公式。

### `data/json/campaign_profile.json`
- `phase_demand_scale = { phase_1: 55, phase_2: 60, phase_3: 75 }`（對齊 S3 正式模板 175–215 BV 基數，各類佔比不變）
- `defense_threshold_base = 25`、`frontline_collapse_miss_limit = 21`
- `defense_threshold_rng_min = -5`、`defense_threshold_rng_max = 5`
- `warn_luftwaffe_audit_penalty = -14`、`warn_armaments_unmet_penalty = -10`、`retaliation_unhandled_pressure_penalty = -4`
- `central_collapse_consecutive_limit = 2`、`secondary_collapse_consecutive_limit = 3`

## 2. 調參記錄（單輪追蹤）

| 輪次 | 規模 | 關鍵參數變更 | 順從/鐵面/投機/良知 (極差) | 投機/鐵面 T12≥75 | 前線/逮捕/空軍/軍備（扣無腦） | T23 達成 |
|---|---:|---|---|---|---|---:|
| 初版 (S3 v1) | 15,000 | `arm.dng=+6, exp=+3`, `luft.app=+8`, `thr=24/20` | 68/56/74/21 (18%) | 99% / 85% | 59% / 36% / 3% / 0% | 89% |
| Probe 1 | 1,500 | `okh.q100=+4`, `luft.app=+6`, `arm.dng=+2, exp=+1` | 69/55/64/19 (14%) | 87% / 0% | 51% / 39% / 5% / 2% | 84% |
| Tune A | 1,250 | `luft.app=+5, aud=-10, rej=-18, exp=-22, purge<20`; `arm.dng=+1, ovd=-18, rej=-15, purge<20`; `miss=22` | 76/72/40/34 (36%) | 85% / 0% | 24% / 39% / 16% / 18% | 77% |
| Tune B | 1,250 | `thr=25`, `miss=20` | 58/50/39/18 (19%) | 85% / 0% | 45% / 26% / 12% / 14% | 72% |
| Tune C | 15,000 | `luft.purge<21`, `miss=21` | 65/60/40/27 (25%) | 83% / 0% | 34% / 33% / 16% / 14% | 75% |
| **Tune D (定案)** | **15,000** | **`luft.aud=-11`, `arm.ovd=-16`** | **65/60/52/27 (13%)** | **84% / 0%** | **36% / 37% / 17% / 7%** | **78%** |

## 3. 最終 15,000 局詳細結果（Tune D）

| 策略 | 通關率 (勝場) | T12≥75 | 全程曾≥75 | 撐至 T23 | 平均回合 | 前線佔比 | T1–T4 暴斃 | 死因分佈 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `blind_avg` | 0% (0) | 0% | 0% | 0% | 3.3 | 73% | 87% | `audit_arrest`: 3,000 |
| `compliant_bureaucrat` | 65% (1,972) | 0% | 0% | 83% | 21.9 | 79% | 0% | `frontline_collapse`: 587 / `luftwaffe`: 383 / `audit_arrest`: 49 / `okh`: 9 |
| `iron_auditor` | 60% (1,810) | 0% | 0% | 83% | 21.8 | 79% | 0% | `frontline_collapse`: 737 / `luftwaffe`: 407 / `audit_arrest`: 26 / `okh`: 20 |
| `political_opportunist` | 52% (1,566) | 84% | 89% | 61% | 20.0 | 78% | 0% | `audit_arrest`: 975 / `armaments`: 452 / `frontline_collapse`: 7 |
| `conscience_resistor` | 27% (822) | 0% | 0% | 86% | 22.4 | 79% | 0% | `audit_arrest`: 1,122 / `frontline_collapse`: 783 / `luftwaffe`: 250 / `okh`: 23 |

### 死因佔比
- **扣除 `blind_avg`（總失敗 5,830 局）**：`audit_arrest` **37%** (2,172) / `frontline_collapse` **36%** (2,114) / `faction_purge_luftwaffe_four_year` **17%** (1,040) / `faction_purge_armaments` **7%** (452) / `faction_purge_okh` **0%** (52)
- **含 `blind_avg`（總失敗 8,830 局）**：`audit_arrest` 58% / `frontline_collapse` 23% / `luftwaffe` 11% / `armaments` 5% / `okh` 0%

### 邊界斷言（不計入平衡池）
- `all_approve`（50 局）：守恆誤差 `0`、負池 `0`、通關 `0/50`（`audit_arrest` 44、`faction_purge_armaments` 6）
- `all_cut`（50 局）：守恆誤差 `0`、負池 `0`、通關 `0/50`（`faction_purge_luftwaffe_four_year` 50）

## 4. 六紅線逐項驗收

| 紅線 | 目標 | 實測（15,000 局） | 狀態 |
|---|---|---|---|
| **1. 守恆 / 負池 / Audit Trail 缺失** | `0 / 0 / 0` | **`0 / 0 / 0`**（另平均單據數 **4.5/T**） | **PASS** |
| **2. 通關率與極差** | 無腦 `<10%`；順從/鐵面/投機 `35–65%`、極差 `≤20%`；良知 `15–35%` | 無腦 **`0%`**；順從 **`65%`** / 鐵面 **`60%`** / 投機 **`52%`**（極差 **`13%`**）；良知 **`27%`** | **PASS** |
| **3. 死因分布（扣除無腦平均）** | 任一 `≤45%`（參考：前線 32–42 / 逮捕 20–30 / 空軍 14–22 / 軍備 12–20） | 前線 **`36%`** / 逮捕 **`37%`** / 空軍 **`17%`** / 軍備 **`7%`** / OKH **`0%`**（**任一均 ≤37% ≤45%**） | **PASS** |
| **4. 前線需求佔比** | `75–85%`（每階段 `≥72%`） | 全場 **`79%`**（`phase_1: 76%` / `phase_2: 78%` / `phase_3: 85%`） | **PASS** |
| **5. 保護傘 T12 前 ≥75** | 投機 `60–85%` / 鐵面 `<20%` | 投機 **`84%`** / 鐵面 **`0%`** / 順從 **`0%`** / 良知 **`0%`** | **PASS** |
| **6. T1–T4 暴斃 & 第四幕撐至 T23** | 正式策略暴斃 `<5%` / T23 `≥70%` | 4 正式策略 T1–T4 暴斃 **`0%`** / 非無腦撐至 T23 **`78%`** | **PASS** |

## 5. 備註與後續
- **軍備清洗佔比（7% vs 參考 12–20%）**：四大死因已全數 `≤37%`（遠低於 45% 紅線），空軍與前線正中參考區間，逮捕僅略高、軍備略低；原因為 `political_opportunist` 仍會對已查出的過度設計執行降規，而其他策略絕不盲簽過度設計。後續如要將軍備拉至 12–15%，可在 S4 僅微調 `armaments.approve_overdesign_delta` `-16 → -17`（不必動鎖定值）。
- **英文母語潤飾**：依任務書安排留 S6。
