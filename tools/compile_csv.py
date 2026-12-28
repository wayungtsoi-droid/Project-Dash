#!/usr/bin/env python3
"""CSV -> JSON compiler and strict schema validator for Project-Dash (S1).

Validates all 6 master CSV tables:
  - campaign_calendar.csv
  - resource_curves.csv
  - doc_templates.csv
  - handwritten_orders.csv
  - faction_rules.csv
  - anchors.csv

On any validation error, prints file name and 1-indexed CSV line number and exits non-zero.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path
from typing import Any

INT_RE = re.compile(r"^-?\d+$")
YM_RE = re.compile(r"^(\d{4})-(\d{2})$")
INT64_MIN = -(1 << 63)
INT64_MAX = (1 << 63) - 1

VALID_POOLS = {"budget", "fuel", "ammo", "pu", "tu"}
VALID_SEASONS = {
    "early_summer",
    "mid_summer",
    "autumn_mud",
    "early_winter",
    "deep_winter",
    "spring_mud",
}
VALID_ACTS = {"act_1", "act_2", "act_3", "act_4"}
VALID_PHASES = {"phase_1", "phase_2", "phase_3"}
VALID_DOC_TYPES = {
    "frontline_supply",
    "industry_procurement",
    "civilian_project",
    "faction_directive",
}
VALID_FLAW_TYPES = {
    "none",
    "static_inflated",
    "duplicate_claim",
    "overdesign",
    "black_market",
}
VALID_INFLATION_TIERS = {"low", "mid", "high"}
VALID_THEATERS = {
    "east_center",
    "east_north",
    "east_south",
    "west_front",
    "ruhr",
    "silesia",
    "rear_reich",
}
VALID_ORDER_KINDS = {"fixed_history", "tutorial", "conditional"}
VALID_SLOT_KINDS = {"fixed", "floating"}
VALID_AGGREGATION_MODES = {"weighted_quota", "action_based"}
VALID_RETALIATION_POOLS = {"intel", "fuel", "pu", "ammo", "budget", "tu"}
VALID_ANCHOR_STATES = {"stable", "strained", "critical", "lost", "survived"}
VALID_STATUS = {"placeholder", "draft", "locked"}

PLACEHOLDER_RE = re.compile(r"%%|%[sd]|\{\d+\}")
BANNED_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("swastika_symbol", re.compile(r"[卍卐]")),
    ("swastika_word", re.compile(r"\bswastika\b", re.IGNORECASE)),
    ("ss_rune", re.compile(r"\bss\s*rune", re.IGNORECASE)),
    ("sieg_heil", re.compile(r"sieg\s+heil|heil\s+hitler", re.IGNORECASE)),
    ("mefo_zh", re.compile(r"梅福")),
    ("mefo_en", re.compile(r"\bmefo\b", re.IGNORECASE)),
]

LENGTH_LIMITS: dict[str, tuple[int, int]] = {
    "doc_title": (22, 52),
    "doc_body": (110, 320),
    "clue": (28, 70),
    "report": (65, 180),
    "anchor_msg": (140, 400),
    "anchor_end": (180, 500),
}


class ValidationErrorCollector:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def add(self, filename: str, line_no: int | None, message: str) -> None:
        if line_no is None:
            self.errors.append(f"[ERROR] {filename}: {message}")
        else:
            self.errors.append(f"[ERROR] {filename}:line {line_no}: {message}")

    def has_errors(self) -> bool:
        return len(self.errors) > 0


def build_dossier_inspection_data(
    *,
    doc_type: str,
    faction_id: str,
    flaw_type: str,
    theater: str,
    request: dict[str, int],
    waive_audit_requested: bool = False,
    inflation_tier: str = "low",
) -> tuple[list[dict[str, Any]], list[dict[str, str]]]:
    """Generate S3.5 physical dossier pages[] and legal discrepancy_pairs[].

    Pure deterministic schema enrichment (zero core numerical changes).
    Main sheet exposes 8 InspectableField slots with NO system anomaly hints.
    """
    pu_val = int(request.get("pu", 0))
    budget_val = int(request.get("budget", 0))
    fuel_val = int(request.get("fuel", 0))
    ammo_val = int(request.get("ammo", 0))
    tu_val = int(request.get("tu", 0))

    main_fields: list[dict[str, Any]] = [
        {"field_id": "main.doc_no", "label": "單號", "value_ref": "doc_id", "inspectable": True},
        {"field_id": "main.date", "label": "日期", "value_ref": "ym", "inspectable": True},
        {"field_id": "main.unit", "label": "申領單位", "value_ref": "faction_id", "inspectable": True},
        {"field_id": "main.station", "label": "駐地 / 廠區", "value_ref": "theater", "inspectable": True},
        {
            "field_id": "main.demand",
            "label": "申請需求明細",
            "value_ref": "request",
            "inspectable": True,
        },
        {
            "field_id": "main.unit_price",
            "label": "折合單價",
            "value_ref": "unit_price",
            "inspectable": True,
        },
        {"field_id": "main.signature", "label": "簽章欄", "value_ref": "signature", "inspectable": True},
        {
            "field_id": "main.waive_stamp",
            "label": "免審戳記",
            "value_ref": "waive_audit_requested",
            "inspectable": True,
        },
    ]

    pages: list[dict[str, Any]] = [
        {
            "page_id": "main",
            "title": "主申請表",
            "kind": "primary",
            "fields": main_fields,
        }
    ]

    theater_names = {
        "east_center": "東線中央戰區",
        "east_north": "東線北翼戰區",
        "east_south": "東線南翼戰區",
        "west_front": "西線戰區",
        "ruhr": "魯爾工業區",
        "silesia": "西里西亞工業區",
        "rear_reich": "後方補給區",
        "berlin": "柏林樞紐",
    }
    faction_names = {
        "okh": "OKH 陸軍司令部",
        "luftwaffe_four_year": "空軍與四年計劃署",
        "armaments": "軍備生產部",
    }
    infl_names = {
        "low": "平穩期（低通膨）",
        "mid": "壓力期（中通膨）",
        "high": "危機期（高通膨）",
    }
    theater_zh = theater_names.get(theater, "未知防區")
    faction_zh = faction_names.get(faction_id, "未知單位")
    infl_zh = infl_names.get(inflation_tier, "一般檔位")

    # Attach 0-2 evidence pages matched to doc_type & flaw_type
    if doc_type == "frontline_supply":
        wire_status = (
            f"{theater_zh} 靜止整補（無進攻電文）"
            if flaw_type == "static_inflated"
            else f"{theater_zh} 前線接敵／運輸暢通"
        )
        pages.append({
            "page_id": "logistics_wire",
            "title": "物流電報",
            "kind": "attachment",
            "fields": [
                {
                    "field_id": "wire.station",
                    "label": "電報駐地",
                    "display_val": theater_zh,
                    "inspectable": True,
                },
                {
                    "field_id": "wire.static_marker",
                    "label": "防區態勢",
                    "display_val": wire_status,
                    "inspectable": True,
                },
                {
                    "field_id": "wire.tu_note",
                    "label": "運力回報",
                    "display_val": f"登記需求 運力 {tu_val} / 彈藥 {ammo_val}",
                    "inspectable": True,
                },
            ],
        })
        receipt_txt = (
            f"上期同單位已領 燃油 {fuel_val} / 彈藥 {ammo_val}（未銷帳）"
            if flaw_type == "duplicate_claim"
            else f"上期已核銷完畢（基準 燃油 {max(0, fuel_val - 15)}）"
        )
        pages.append({
            "page_id": "prev_receipt",
            "title": "上期回執",
            "kind": "attachment",
            "fields": [
                {
                    "field_id": "receipt.unit",
                    "label": "回執單位",
                    "display_val": faction_zh,
                    "inspectable": True,
                },
                {
                    "field_id": "receipt.last_entry",
                    "label": "上期請領紀錄",
                    "display_val": receipt_txt,
                    "inspectable": True,
                },
            ],
        })
    elif doc_type == "industry_procurement":
        pu_cap = max(5, pu_val - 15) if flaw_type == "overdesign" else max(pu_val, 30)
        pages.append({
            "page_id": "bom_list",
            "title": "物料清單",
            "kind": "attachment",
            "fields": [
                {
                    "field_id": "bom.item",
                    "label": "規範料號",
                    "display_val": f"{theater_zh} 標準工項",
                    "inspectable": True,
                },
                {
                    "field_id": "bom.pu_cap",
                    "label": "手冊產能上限",
                    "display_val": f"產能上限 {pu_cap}" + ("（超額設計疑慮）" if flaw_type == "overdesign" else "（符合標準）"),
                    "inspectable": True,
                },
            ],
        })
        cap_price = max(10, budget_val - 8) if flaw_type == "black_market" else max(budget_val, 20)
        pages.append({
            "page_id": "inflation_table",
            "title": "通膨基準表",
            "kind": "attachment",
            "fields": [
                {
                    "field_id": "infl.tier",
                    "label": "當前檔位",
                    "display_val": infl_zh,
                    "inspectable": True,
                },
                {
                    "field_id": "infl.unit_price_cap",
                    "label": "參考單價上限",
                    "display_val": f"每批 {cap_price} 百萬馬克（禁免審高價）",
                    "inspectable": True,
                },
            ],
        })
    else:
        receipt_txt = (
            f"上期同項已撥付（疑重複申報）"
            if flaw_type == "duplicate_claim"
            else "上期紀錄正常無重複"
        )
        pages.append({
            "page_id": "prev_receipt",
            "title": "上期回執",
            "kind": "attachment",
            "fields": [
                {
                    "field_id": "receipt.last_entry",
                    "label": "上期紀錄",
                    "display_val": receipt_txt,
                    "inspectable": True,
                },
            ],
        })
        cap_price = max(10, budget_val - 8) if flaw_type == "black_market" else max(budget_val, 20)
        if flaw_type == "overdesign":
            pu_cap = max(5, pu_val - 12)
            pages.append({
                "page_id": "bom_list",
                "title": "BOM 清單",
                "kind": "attachment",
                "fields": [
                    {
                        "field_id": "bom.pu_cap",
                        "label": "手冊產能上限",
                        "display_val": f"產能上限 {pu_cap}",
                        "inspectable": True,
                    },
                ],
            })
        elif flaw_type == "static_inflated":
            pages.append({
                "page_id": "logistics_wire",
                "title": "物流電報",
                "kind": "attachment",
                "fields": [
                    {
                        "field_id": "wire.static_marker",
                        "label": "防區態勢",
                        "display_val": f"{theater_zh} 靜止標記",
                        "inspectable": True,
                    },
                ],
            })
        else:
            pages.append({
                "page_id": "inflation_table",
                "title": "通膨基準表",
                "kind": "attachment",
                "fields": [
                    {
                        "field_id": "infl.unit_price_cap",
                        "label": "參考單價上限",
                        "display_val": f"每批 {cap_price} 百萬馬克" + ("（免審核對）" if waive_audit_requested else ""),
                        "inspectable": True,
                    },
                ],
            })

    # Legal discrepancy_pairs[] for the 4 flaw classes
    discrepancy_pairs: list[dict[str, str]] = []
    if flaw_type == "static_inflated":
        discrepancy_pairs.append({"a": "main.station", "b": "wire.static_marker", "category": "static_inflated"})
        discrepancy_pairs.append({"a": "main.station", "b": f"map.{theater}", "category": "static_inflated"})
    elif flaw_type == "duplicate_claim":
        discrepancy_pairs.append({"a": "main.unit", "b": "receipt.last_entry", "category": "duplicate_claim"})
        discrepancy_pairs.append({"a": "main.demand", "b": "receipt.last_entry", "category": "duplicate_claim"})
    elif flaw_type == "overdesign":
        discrepancy_pairs.append({"a": "main.demand", "b": "bom.pu_cap", "category": "overdesign"})
    elif flaw_type == "black_market":
        discrepancy_pairs.append({"a": "main.waive_stamp", "b": "infl.unit_price_cap", "category": "black_market"})
        discrepancy_pairs.append({"a": "main.unit_price", "b": "infl.unit_price_cap", "category": "black_market"})

    return pages, discrepancy_pairs


def parse_int(
    raw: str,
    filename: str,
    line_no: int,
    field: str,
    errs: ValidationErrorCollector,
    min_val: int | None = None,
    max_val: int | None = None,
) -> int:
    val_str = raw.strip()
    if not INT_RE.match(val_str):
        errs.add(filename, line_no, f"field '{field}' must be an integer, got {raw!r}")
        return 0
    val = int(val_str)
    if val < INT64_MIN or val > INT64_MAX:
        errs.add(filename, line_no, f"field '{field}' overflows 64-bit integer: {val}")
        return 0
    if min_val is not None and val < min_val:
        errs.add(filename, line_no, f"field '{field}' must be >= {min_val}, got {val}")
    if max_val is not None and val > max_val:
        errs.add(filename, line_no, f"field '{field}' must be <= {max_val}, got {val}")
    return val


def parse_bool_int(
    raw: str,
    filename: str,
    line_no: int,
    field: str,
    errs: ValidationErrorCollector,
) -> bool:
    v = parse_int(raw, filename, line_no, field, errs, 0, 1)
    return v == 1


def parse_enum(
    raw: str,
    allowed: set[str],
    filename: str,
    line_no: int,
    field: str,
    errs: ValidationErrorCollector,
) -> str:
    val = raw.strip()
    if val not in allowed:
        errs.add(
            filename,
            line_no,
            f"field '{field}' invalid enum value {val!r}; allowed={sorted(allowed)}",
        )
    return val


def read_csv_rows(
    path: Path,
    required_cols: list[str],
    errs: ValidationErrorCollector,
) -> list[tuple[int, dict[str, str]]]:
    filename = path.name
    if not path.is_file():
        errs.add(filename, None, f"missing required CSV file: {path}")
        return []
    rows: list[tuple[int, dict[str, str]]] = []
    with path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames is None:
            errs.add(filename, 1, "CSV file is empty or missing header row")
            return []
        missing_cols = [c for c in required_cols if c not in reader.fieldnames]
        if missing_cols:
            errs.add(filename, 1, f"missing required columns: {missing_cols}")
            return []
        for idx, row in enumerate(reader, start=2):
            if None in row or any(row.get(c) is None for c in required_cols):
                errs.add(filename, idx, "row has wrong number of columns")
                continue
            rows.append((idx, row))
    return rows


def check_unique_pk(
    rows: list[tuple[int, dict[str, str]]],
    pk_col: str,
    filename: str,
    errs: ValidationErrorCollector,
) -> None:
    seen: dict[str, int] = {}
    for line_no, row in rows:
        pk = row[pk_col].strip()
        if not pk:
            errs.add(filename, line_no, f"primary key '{pk_col}' cannot be empty")
            continue
        if pk in seen:
            errs.add(
                filename,
                line_no,
                f"duplicate primary key '{pk_col}'={pk!r} (first seen at line {seen[pk]})",
            )
        else:
            seen[pk] = line_no


def add_months(year: int, month: int, delta: int) -> tuple[int, int]:
    total = year * 12 + (month - 1) + delta
    return total // 12, (total % 12) + 1


def compile_and_validate(csv_dir: Path, out_dir: Path, strict: bool = False) -> tuple[bool, list[str]]:
    errs = ValidationErrorCollector()

    # 1. campaign_calendar.csv
    cal_file = "campaign_calendar.csv"
    cal_cols = [
        "turn_index",
        "ym",
        "end_ym",
        "year",
        "start_month",
        "end_month",
        "months_per_turn",
        "season",
        "act_id",
        "phase_id",
        "is_audit_turn",
        "east_tu_penalty_pct",
        "winter_tu_penalty_pct",
        "winter_demand_bonus_pct",
        "bombing_active",
        "despair_mode",
        "floating_slot_open",
        "escape_eligible",
        "intensity_mod",
    ]
    cal_raw = read_csv_rows(csv_dir / cal_file, cal_cols, errs)
    check_unique_pk(cal_raw, "turn_index", cal_file, errs)
    check_unique_pk(cal_raw, "ym", cal_file, errs)
    cal_turns: list[dict[str, Any]] = []
    valid_yms: set[str] = set()
    phase_counts = {"phase_1": 0, "phase_2": 0, "phase_3": 0}
    season_cycle = [
        "early_summer",
        "mid_summer",
        "autumn_mud",
        "early_winter",
        "deep_winter",
        "spring_mud",
    ]

    if len(cal_raw) != 24:
        errs.add(cal_file, None, f"expected 24 turns, got {len(cal_raw)}")

    expected_y, expected_m = 1941, 5
    for idx, (line_no, r) in enumerate(cal_raw):
        turn_index = parse_int(r["turn_index"], cal_file, line_no, "turn_index", errs, 1, 24)
        year = parse_int(r["year"], cal_file, line_no, "year", errs, 1941, 1945)
        start_month = parse_int(r["start_month"], cal_file, line_no, "start_month", errs, 1, 12)
        end_month = parse_int(r["end_month"], cal_file, line_no, "end_month", errs, 1, 12)
        months_per_turn = parse_int(r["months_per_turn"], cal_file, line_no, "months_per_turn", errs, 1, 12)
        ym = r["ym"].strip()
        end_ym = r["end_ym"].strip()
        season = parse_enum(r["season"], VALID_SEASONS, cal_file, line_no, "season", errs)
        act_id = parse_enum(r["act_id"], VALID_ACTS, cal_file, line_no, "act_id", errs)
        phase_id = parse_enum(r["phase_id"], VALID_PHASES, cal_file, line_no, "phase_id", errs)
        is_audit_turn = parse_bool_int(r["is_audit_turn"], cal_file, line_no, "is_audit_turn", errs)
        east_tu_penalty_pct = parse_int(r["east_tu_penalty_pct"], cal_file, line_no, "east_tu_penalty_pct", errs, 0, 100)
        winter_tu_penalty_pct = parse_int(r["winter_tu_penalty_pct"], cal_file, line_no, "winter_tu_penalty_pct", errs, 0, 100)
        winter_demand_bonus_pct = parse_int(r["winter_demand_bonus_pct"], cal_file, line_no, "winter_demand_bonus_pct", errs, 0, 100)
        bombing_active = parse_bool_int(r["bombing_active"], cal_file, line_no, "bombing_active", errs)
        despair_mode = parse_bool_int(r["despair_mode"], cal_file, line_no, "despair_mode", errs)
        floating_slot_open = parse_bool_int(r["floating_slot_open"], cal_file, line_no, "floating_slot_open", errs)
        escape_eligible = parse_bool_int(r["escape_eligible"], cal_file, line_no, "escape_eligible", errs)
        intensity_mod = parse_int(r["intensity_mod"], cal_file, line_no, "intensity_mod", errs, -30, 50)

        if turn_index != idx + 1:
            errs.add(cal_file, line_no, f"expected sequential turn_index {idx + 1}, got {turn_index}")
        if months_per_turn != 2:
            errs.add(cal_file, line_no, f"expected months_per_turn=2 for bi-monthly calendar, got {months_per_turn}")

        exp_ym = f"{expected_y:04d}-{expected_m:02d}"
        end_y, end_m = add_months(expected_y, expected_m, 1)
        exp_end_ym = f"{end_y:04d}-{end_m:02d}"
        if ym != exp_ym or year != expected_y or start_month != expected_m:
            errs.add(cal_file, line_no, f"expected bi-monthly start {exp_ym}, got ym={ym!r} ({year}-{start_month:02d})")
        if end_ym != exp_end_ym or end_month != end_m:
            errs.add(cal_file, line_no, f"expected bi-monthly end {exp_end_ym}, got end_ym={end_ym!r} (end_month={end_month})")
        if season != season_cycle[idx % 6]:
            errs.add(cal_file, line_no, f"expected season {season_cycle[idx % 6]!r}, got {season!r}")
        if is_audit_turn != (turn_index % 3 == 0):
            errs.add(cal_file, line_no, f"is_audit_turn mismatch at turn {turn_index}: expected {turn_index % 3 == 0}")

        if phase_id in phase_counts:
            phase_counts[phase_id] += 1
        valid_yms.add(ym)
        expected_y, expected_m = add_months(expected_y, expected_m, 2)

        cal_turns.append({
            "turn_index": turn_index,
            "ym": ym,
            "end_ym": end_ym,
            "year": year,
            "start_month": start_month,
            "end_month": end_month,
            "months_per_turn": months_per_turn,
            "season": season,
            "act_id": act_id,
            "phase_id": phase_id,
            "is_audit_turn": is_audit_turn,
            "east_tu_penalty_pct": east_tu_penalty_pct,
            "winter_tu_penalty_pct": winter_tu_penalty_pct,
            "winter_demand_bonus_pct": winter_demand_bonus_pct,
            "bombing_active": bombing_active,
            "despair_mode": despair_mode,
            "floating_slot_open": floating_slot_open,
            "escape_eligible": escape_eligible,
            "intensity_mod": intensity_mod,
        })

    if phase_counts != {"phase_1": 10, "phase_2": 6, "phase_3": 8}:
        errs.add(cal_file, None, f"phase coverage must be 10+6+8, got {phase_counts}")
    open_floating_count = sum(1 for t in cal_turns if t["floating_slot_open"])
    if open_floating_count != 12:
        errs.add(cal_file, None, f"expected 12 floating_slot_open turns, got {open_floating_count}")

    # 2. resource_curves.csv
    rc_file = "resource_curves.csv"
    rc_cols = [
        "pool_id",
        "unit",
        "carry_over",
        "initial_stock",
        "phase_1_inflow",
        "phase_2_inflow",
        "phase_3_inflow",
        "notes",
    ]
    rc_raw = read_csv_rows(csv_dir / rc_file, rc_cols, errs)
    check_unique_pk(rc_raw, "pool_id", rc_file, errs)
    if len(rc_raw) != 5:
        errs.add(rc_file, None, f"expected 5 resource pools, got {len(rc_raw)}")
    resource_pools: dict[str, dict[str, Any]] = {}
    for line_no, r in rc_raw:
        pool_id = parse_enum(r["pool_id"], VALID_POOLS, rc_file, line_no, "pool_id", errs)
        carry_over = parse_bool_int(r["carry_over"], rc_file, line_no, "carry_over", errs)
        initial_stock = parse_int(r["initial_stock"], rc_file, line_no, "initial_stock", errs, 0)
        p1 = parse_int(r["phase_1_inflow"], rc_file, line_no, "phase_1_inflow", errs, 0)
        p2 = parse_int(r["phase_2_inflow"], rc_file, line_no, "phase_2_inflow", errs, 0)
        p3 = parse_int(r["phase_3_inflow"], rc_file, line_no, "phase_3_inflow", errs, 0)
        resource_pools[pool_id] = {
            "pool_id": pool_id,
            "unit": r["unit"].strip(),
            "carry_over": carry_over,
            "initial_stock": initial_stock,
            "inflow_by_phase": {
                "phase_1": p1,
                "phase_2": p2,
                "phase_3": p3,
            },
            "notes": r["notes"].strip(),
        }
    if set(resource_pools.keys()) != VALID_POOLS:
        errs.add(rc_file, None, f"resource pools must be exactly {sorted(VALID_POOLS)}, got {sorted(resource_pools.keys())}")

    # 3. faction_rules.csv
    fr_file = "faction_rules.csv"
    fr_cols = [
        "faction_id",
        "aggregation_mode",
        "trust_init",
        "trust_min",
        "trust_max",
        "warn_min",
        "warn_max",
        "retaliate_min",
        "retaliate_max",
        "purge_below",
        "purge_consecutive_turns",
        "quota_100_delta",
        "quota_60_delta",
        "quota_30_delta",
        "quota_0_delta",
        "expose_fraud_delta",
        "approve_uninspected_delta",
        "audit_by_rule_delta",
        "expose_black_market_delta",
        "force_downgrade_delta",
        "approve_overdesign_delta",
        "reject_core_delta",
        "reject_waive_delta",
        "retaliation_pool",
        "retaliation_cut_pct",
    ]
    fr_raw = read_csv_rows(csv_dir / fr_file, fr_cols, errs)
    check_unique_pk(fr_raw, "faction_id", fr_file, errs)
    if len(fr_raw) != 3:
        errs.add(fr_file, None, f"expected 3 factions, got {len(fr_raw)}")
    factions: dict[str, dict[str, Any]] = {}
    for line_no, r in fr_raw:
        fid = r["faction_id"].strip()
        agg = parse_enum(r["aggregation_mode"], VALID_AGGREGATION_MODES, fr_file, line_no, "aggregation_mode", errs)
        ret_pool = parse_enum(r["retaliation_pool"], VALID_RETALIATION_POOLS, fr_file, line_no, "retaliation_pool", errs)
        factions[fid] = {
            "faction_id": fid,
            "aggregation_mode": agg,
            "trust_init": parse_int(r["trust_init"], fr_file, line_no, "trust_init", errs, 0, 100),
            "trust_min": parse_int(r["trust_min"], fr_file, line_no, "trust_min", errs, 0, 100),
            "trust_max": parse_int(r["trust_max"], fr_file, line_no, "trust_max", errs, 0, 100),
            "warn_min": parse_int(r["warn_min"], fr_file, line_no, "warn_min", errs, 0, 100),
            "warn_max": parse_int(r["warn_max"], fr_file, line_no, "warn_max", errs, 0, 100),
            "retaliate_min": parse_int(r["retaliate_min"], fr_file, line_no, "retaliate_min", errs, 0, 100),
            "retaliate_max": parse_int(r["retaliate_max"], fr_file, line_no, "retaliate_max", errs, 0, 100),
            "purge_below": parse_int(r["purge_below"], fr_file, line_no, "purge_below", errs, 0, 100),
            "purge_consecutive_turns": parse_int(r["purge_consecutive_turns"], fr_file, line_no, "purge_consecutive_turns", errs, 1, 10),
            "quota_deltas": {
                "100": parse_int(r["quota_100_delta"], fr_file, line_no, "quota_100_delta", errs, -100, 100),
                "60": parse_int(r["quota_60_delta"], fr_file, line_no, "quota_60_delta", errs, -100, 100),
                "30": parse_int(r["quota_30_delta"], fr_file, line_no, "quota_30_delta", errs, -100, 100),
                "0": parse_int(r["quota_0_delta"], fr_file, line_no, "quota_0_delta", errs, -100, 100),
            },
            "action_deltas": {
                "expose_fraud": parse_int(r["expose_fraud_delta"], fr_file, line_no, "expose_fraud_delta", errs, -100, 100),
                "approve_uninspected": parse_int(r["approve_uninspected_delta"], fr_file, line_no, "approve_uninspected_delta", errs, -100, 100),
                "audit_by_rule": parse_int(r["audit_by_rule_delta"], fr_file, line_no, "audit_by_rule_delta", errs, -100, 100),
                "expose_black_market": parse_int(r["expose_black_market_delta"], fr_file, line_no, "expose_black_market_delta", errs, -100, 100),
                "force_downgrade": parse_int(r["force_downgrade_delta"], fr_file, line_no, "force_downgrade_delta", errs, -100, 100),
                "approve_overdesign": parse_int(r["approve_overdesign_delta"], fr_file, line_no, "approve_overdesign_delta", errs, -100, 100),
                "reject_core": parse_int(r["reject_core_delta"], fr_file, line_no, "reject_core_delta", errs, -100, 100),
                "reject_waive": parse_int(r["reject_waive_delta"], fr_file, line_no, "reject_waive_delta", errs, -100, 100),
            },
            "retaliation_pool": ret_pool,
            "retaliation_cut_pct": parse_int(r["retaliation_cut_pct"], fr_file, line_no, "retaliation_cut_pct", errs, 0, 100),
        }
    valid_factions = set(factions.keys())

    # 4. anchors.csv
    anc_file = "anchors.csv"
    anc_cols = [
        "anchor_id",
        "role_key",
        "primary_doc_scope",
        "initial_state",
        "max_turning_points",
        "ending_count_min",
        "conflict_partner_id",
        "text_key_prefix",
        "status",
    ]
    anc_raw = read_csv_rows(csv_dir / anc_file, anc_cols, errs)
    check_unique_pk(anc_raw, "anchor_id", anc_file, errs)
    if len(anc_raw) != 6:
        errs.add(anc_file, None, f"expected 6 anchors, got {len(anc_raw)}")
    anchors: list[dict[str, Any]] = []
    valid_anchors: set[str] = {r["anchor_id"].strip() for _, r in anc_raw if r["anchor_id"].strip()}
    for line_no, r in anc_raw:
        aid = r["anchor_id"].strip()
        partner = r["conflict_partner_id"].strip()
        if partner != "none" and partner not in valid_anchors:
            errs.add(anc_file, line_no, f"conflict_partner_id {partner!r} not found in anchors")
        anchors.append({
            "anchor_id": aid,
            "role_key": r["role_key"].strip(),
            "primary_doc_scope": r["primary_doc_scope"].strip(),
            "initial_state": parse_enum(r["initial_state"], VALID_ANCHOR_STATES, anc_file, line_no, "initial_state", errs),
            "max_turning_points": parse_int(r["max_turning_points"], anc_file, line_no, "max_turning_points", errs, 1, 10),
            "ending_count_min": parse_int(r["ending_count_min"], anc_file, line_no, "ending_count_min", errs, 1, 10),
            "conflict_partner_id": partner,
            "text_key_prefix": r["text_key_prefix"].strip(),
            "status": parse_enum(r["status"], VALID_STATUS, anc_file, line_no, "status", errs),
        })

    # 5. doc_templates.csv
    tpl_file = "doc_templates.csv"
    tpl_cols = [
        "template_id",
        "doc_type",
        "faction_id",
        "theater",
        "season_scope",
        "flaw_type",
        "inflation_tier",
        "req_budget",
        "req_fuel",
        "req_ammo",
        "req_pu",
        "req_tu",
        "is_floating_slot",
        "anchor_id",
        "text_key",
        "status",
    ]
    tpl_raw = read_csv_rows(csv_dir / tpl_file, tpl_cols, errs)
    check_unique_pk(tpl_raw, "template_id", tpl_file, errs)
    if len(tpl_raw) != 28:
        errs.add(tpl_file, None, f"expected 28 doc templates, got {len(tpl_raw)}")
    templates: list[dict[str, Any]] = []
    valid_season_scope = VALID_SEASONS | {"any"}
    for line_no, r in tpl_raw:
        fid = r["faction_id"].strip()
        if fid not in valid_factions:
            errs.add(tpl_file, line_no, f"faction_id {fid!r} not found in faction_rules.csv")
        aid = r["anchor_id"].strip()
        if aid != "none" and aid not in valid_anchors:
            errs.add(tpl_file, line_no, f"anchor_id {aid!r} not found in anchors.csv")
        t_doc_type = parse_enum(r["doc_type"], VALID_DOC_TYPES, tpl_file, line_no, "doc_type", errs)
        t_theater = parse_enum(r["theater"], VALID_THEATERS, tpl_file, line_no, "theater", errs)
        t_flaw = parse_enum(r["flaw_type"], VALID_FLAW_TYPES, tpl_file, line_no, "flaw_type", errs)
        t_infl = parse_enum(r["inflation_tier"], VALID_INFLATION_TIERS, tpl_file, line_no, "inflation_tier", errs)
        t_req = {
            "budget": parse_int(r["req_budget"], tpl_file, line_no, "req_budget", errs, 0),
            "fuel": parse_int(r["req_fuel"], tpl_file, line_no, "req_fuel", errs, 0),
            "ammo": parse_int(r["req_ammo"], tpl_file, line_no, "req_ammo", errs, 0),
            "pu": parse_int(r["req_pu"], tpl_file, line_no, "req_pu", errs, 0),
            "tu": parse_int(r["req_tu"], tpl_file, line_no, "req_tu", errs, 0),
        }
        t_pages, t_pairs = build_dossier_inspection_data(
            doc_type=t_doc_type,
            faction_id=fid,
            flaw_type=t_flaw,
            theater=t_theater,
            request=t_req,
            waive_audit_requested=(fid == "luftwaffe_four_year" and t_flaw == "black_market"),
            inflation_tier=t_infl,
        )
        templates.append({
            "template_id": r["template_id"].strip(),
            "doc_type": t_doc_type,
            "faction_id": fid,
            "theater": t_theater,
            "season_scope": parse_enum(r["season_scope"], valid_season_scope, tpl_file, line_no, "season_scope", errs),
            "flaw_type": t_flaw,
            "inflation_tier": t_infl,
            "request": t_req,
            "is_floating_slot": parse_bool_int(r["is_floating_slot"], tpl_file, line_no, "is_floating_slot", errs),
            "anchor_id": aid,
            "text_key": r["text_key"].strip(),
            "status": parse_enum(r["status"], VALID_STATUS, tpl_file, line_no, "status", errs),
            "pages": t_pages,
            "discrepancy_pairs": t_pairs,
        })

    # 6. handwritten_orders.csv
    hw_file = "handwritten_orders.csv"
    hw_cols = [
        "order_id",
        "order_kind",
        "trigger_ym",
        "phase_id",
        "act_id",
        "slot_kind",
        "doc_type",
        "faction_id",
        "anchor_id",
        "is_flagship",
        "is_event_only",
        "is_extreme_order",
        "flaw_type",
        "req_budget",
        "req_fuel",
        "req_ammo",
        "req_pu",
        "req_tu",
        "linked_order_id",
        "text_key",
        "outcome_json",
        "reports_json",
        "status",
    ]
    hw_raw = read_csv_rows(csv_dir / hw_file, hw_cols, errs)
    check_unique_pk(hw_raw, "order_id", hw_file, errs)
    if len(hw_raw) != 44:
        errs.add(hw_file, None, f"expected 44 handwritten orders, got {len(hw_raw)}")
    valid_order_ids = {r["order_id"].strip() for _, r in hw_raw if r["order_id"].strip()}
    orders: list[dict[str, Any]] = []
    kind_counts = {"fixed_history": 0, "tutorial": 0, "conditional": 0}
    flagship_count = 0
    referenced_report_keys: set[str] = set()
    for line_no, r in hw_raw:
        kind = parse_enum(r["order_kind"], VALID_ORDER_KINDS, hw_file, line_no, "order_kind", errs)
        if kind in kind_counts:
            kind_counts[kind] += 1
        trigger_ym = r["trigger_ym"].strip()
        if trigger_ym not in valid_yms:
            errs.add(hw_file, line_no, f"trigger_ym {trigger_ym!r} not found in campaign_calendar.csv")
        fid = r["faction_id"].strip()
        if fid not in valid_factions:
            errs.add(hw_file, line_no, f"faction_id {fid!r} not found in faction_rules.csv")
        aid = r["anchor_id"].strip()
        if aid != "none" and aid not in valid_anchors:
            errs.add(hw_file, line_no, f"anchor_id {aid!r} not found in anchors.csv")
        linked = r["linked_order_id"].strip()
        if linked != "none" and linked not in valid_order_ids:
            errs.add(hw_file, line_no, f"linked_order_id {linked!r} not found in handwritten_orders.csv")
        is_flagship = parse_bool_int(r["is_flagship"], hw_file, line_no, "is_flagship", errs)
        if is_flagship:
            flagship_count += 1
        flaw_type = parse_enum(r["flaw_type"], VALID_FLAW_TYPES, hw_file, line_no, "flaw_type", errs)

        outcome_obj: dict[str, Any] = {}
        try:
            parsed_out = json.loads(r["outcome_json"])
            if not isinstance(parsed_out, dict):
                errs.add(hw_file, line_no, "outcome_json must be a JSON object")
            else:
                outcome_obj = parsed_out
        except json.JSONDecodeError as exc:
            errs.add(hw_file, line_no, f"invalid outcome_json: {exc}")

        reports_list: list[dict[str, Any]] = []
        try:
            parsed_rep = json.loads(r["reports_json"])
            if not isinstance(parsed_rep, list):
                errs.add(hw_file, line_no, "reports_json must be a JSON array")
            else:
                for rep_item in parsed_rep:
                    if not isinstance(rep_item, dict) or not all(
                        k in rep_item for k in ("perspective", "unlock_rule", "text_key")
                    ):
                        errs.add(hw_file, line_no, "each reports_json item must be an object with perspective/unlock_rule/text_key")
                    else:
                        reports_list.append(rep_item)
                        referenced_report_keys.add(str(rep_item["text_key"]))
        except json.JSONDecodeError as exc:
            errs.add(hw_file, line_no, f"invalid reports_json: {exc}")

        o_phase = parse_enum(r["phase_id"], VALID_PHASES, hw_file, line_no, "phase_id", errs)
        o_doc_type = parse_enum(r["doc_type"], VALID_DOC_TYPES, hw_file, line_no, "doc_type", errs)
        o_req = {
            "budget": parse_int(r["req_budget"], hw_file, line_no, "req_budget", errs, 0),
            "fuel": parse_int(r["req_fuel"], hw_file, line_no, "req_fuel", errs, 0),
            "ammo": parse_int(r["req_ammo"], hw_file, line_no, "req_ammo", errs, 0),
            "pu": parse_int(r["req_pu"], hw_file, line_no, "req_pu", errs, 0),
            "tu": parse_int(r["req_tu"], hw_file, line_no, "req_tu", errs, 0),
        }
        o_theater = str(outcome_obj.get("theater", "east_center" if o_doc_type == "frontline_supply" else "ruhr"))
        o_infl_tier = "low" if o_phase == "phase_1" else ("mid" if o_phase == "phase_2" else "high")
        o_pages, o_pairs = build_dossier_inspection_data(
            doc_type=o_doc_type,
            faction_id=fid,
            flaw_type=flaw_type,
            theater=o_theater,
            request=o_req,
            waive_audit_requested=bool(outcome_obj.get("waive_audit_requested", False)),
            inflation_tier=o_infl_tier,
        )
        orders.append({
            "order_id": r["order_id"].strip(),
            "order_kind": kind,
            "trigger_ym": trigger_ym,
            "phase_id": o_phase,
            "act_id": parse_enum(r["act_id"], VALID_ACTS, hw_file, line_no, "act_id", errs),
            "slot_kind": parse_enum(r["slot_kind"], VALID_SLOT_KINDS, hw_file, line_no, "slot_kind", errs),
            "doc_type": o_doc_type,
            "faction_id": fid,
            "anchor_id": aid,
            "theater": o_theater,
            "is_flagship": is_flagship,
            "is_event_only": parse_bool_int(r["is_event_only"], hw_file, line_no, "is_event_only", errs),
            "is_extreme_order": parse_bool_int(r["is_extreme_order"], hw_file, line_no, "is_extreme_order", errs),
            "flaw_type": flaw_type,
            "request": o_req,
            "linked_order_id": linked,
            "text_key": r["text_key"].strip(),
            "outcome": outcome_obj,
            "reports": reports_list,
            "status": parse_enum(r["status"], VALID_STATUS, hw_file, line_no, "status", errs),
            "pages": o_pages,
            "discrepancy_pairs": o_pairs,
        })

    if kind_counts != {"fixed_history": 24, "tutorial": 4, "conditional": 16}:
        errs.add(hw_file, None, f"order_kind breakdown must be 24/4/16, got {kind_counts}")
    if flagship_count != 12:
        errs.add(hw_file, None, f"expected 12 flagship orders, got {flagship_count}")

    # 7. ui_strings.csv (trilingual localization + strict compliance/length/placeholder checks)
    str_file = "ui_strings.csv"
    str_cols = ["key", "category", "zh_tw", "zh_cn", "en"]
    str_raw = read_csv_rows(csv_dir / str_file, str_cols, errs)
    check_unique_pk(str_raw, "key", str_file, errs)
    strings_map: dict[str, dict[str, str]] = {}
    for line_no, r in str_raw:
        key = r["key"].strip()
        cat = r["category"].strip()
        zh_tw = r["zh_tw"]
        zh_cn = r["zh_cn"]
        en = r["en"]
        for lang, text in (("zh_tw", zh_tw), ("zh_cn", zh_cn), ("en", en)):
            if not text.strip():
                errs.add(str_file, line_no, f"empty translation for key {key!r} lang={lang}")
            for pat_name, pat in BANNED_PATTERNS:
                if pat.search(text):
                    errs.add(str_file, line_no, f"banned pattern {pat_name!r} in key {key!r} lang={lang}")
        if cat in LENGTH_LIMITS:
            zh_max, en_max = LENGTH_LIMITS[cat]
            if len(zh_tw) > zh_max:
                errs.add(str_file, line_no, f"key {key!r} zh_tw length {len(zh_tw)} > {zh_max}")
            if len(zh_cn) > zh_max:
                errs.add(str_file, line_no, f"key {key!r} zh_cn length {len(zh_cn)} > {zh_max}")
            if len(en) > en_max:
                errs.add(str_file, line_no, f"key {key!r} en length {len(en)} > {en_max}")
        ph_tw = sorted(PLACEHOLDER_RE.findall(zh_tw))
        ph_cn = sorted(PLACEHOLDER_RE.findall(zh_cn))
        ph_en = sorted(PLACEHOLDER_RE.findall(en))
        if ph_tw != ph_cn or ph_tw != ph_en:
            errs.add(
                str_file,
                line_no,
                f"placeholder mismatch for key {key!r}: zh_tw={ph_tw} zh_cn={ph_cn} en={ph_en}",
            )
        strings_map[key] = {"zh_tw": zh_tw, "zh_cn": zh_cn, "en": en}

    if strict:
        # Cross-table key completeness check
        for o in orders:
            tk = o["text_key"]
            if f"{tk}.title" not in strings_map:
                errs.add(str_file, None, f"missing required key '{tk}.title' (from {o['order_id']})")
            if f"{tk}.body" not in strings_map:
                errs.add(str_file, None, f"missing required key '{tk}.body' (from {o['order_id']})")
        for rk in sorted(referenced_report_keys):
            if rk not in strings_map:
                errs.add(str_file, None, f"missing required report key '{rk}'")
        for t in templates:
            tk = t["text_key"]
            if f"{tk}.title" not in strings_map:
                errs.add(str_file, None, f"missing required key '{tk}.title' (from {t['template_id']})")
            if f"{tk}.body" not in strings_map:
                errs.add(str_file, None, f"missing required key '{tk}.body' (from {t['template_id']})")
        for a in anchors:
            pfx = a["text_key_prefix"]
            for suffix in ("role", "profile", "msg_stable", "msg_strained", "msg_critical", "msg_lost", "msg_survived",
                           "end_stable", "end_strained", "end_critical", "end_lost", "end_survived"):
                if f"{pfx}.{suffix}" not in strings_map:
                    errs.add(str_file, None, f"missing required anchor key '{pfx}.{suffix}'")

    if errs.has_errors():
        return False, errs.errors

    out_dir.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Any] = {
        "campaign_calendar.json": {
            "schema_version": 1,
            "months_per_turn": 2,
            "total_turns": len(cal_turns),
            "audit_interval_turns": 3,
            "note_maturity_turns": 3,
            "start_ym": cal_turns[0]["ym"],
            "end_ym": cal_turns[-1]["end_ym"],
            "turns": cal_turns,
        },
        "resource_curves.json": {
            "schema_version": 1,
            "pools": resource_pools,
        },
        "faction_rules.json": {
            "schema_version": 1,
            "factions": factions,
        },
        "anchors.json": {
            "schema_version": 1,
            "anchors": anchors,
        },
        "doc_templates.json": {
            "schema_version": 1,
            "templates": templates,
        },
        "handwritten_orders.json": {
            "schema_version": 1,
            "orders": orders,
        },
        "ui_strings.json": {
            "schema_version": 1,
            "languages": ["zh_tw", "zh_cn", "en"],
            "key_count": len(strings_map),
            "strings": strings_map,
        },
    }
    for name, payload in outputs.items():
        (out_dir / name).write_text(
            json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    return True, [f"[OK] Compiled {len(outputs)} JSON files ({len(strings_map)} trilingual keys) to {out_dir}"]


def main() -> int:
    parser = argparse.ArgumentParser(description="Compile and validate Project-Dash CSV tables to JSON.")
    parser.add_argument("--csv-dir", type=Path, default=Path("data/csv"))
    parser.add_argument("--out-dir", type=Path, default=Path("data/json"))
    parser.add_argument("--strict", action="store_true", help="Enable strict cross-table i18n key checks")
    args = parser.parse_args()

    ok, messages = compile_and_validate(args.csv_dir, args.out_dir, strict=args.strict)
    for msg in messages:
        print(msg, file=sys.stdout if ok else sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
