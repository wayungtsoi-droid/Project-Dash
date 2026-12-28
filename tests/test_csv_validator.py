"""Pytest suite verifying tools/compile_csv.py catches tampered CSVs with line numbers."""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_CSV = ROOT / "data" / "csv"
COMPILER = ROOT / "tools" / "compile_csv.py"


def _copy_csvs(tmp_path: Path) -> Path:
    dst = tmp_path / "csv"
    shutil.copytree(SRC_CSV, dst)
    return dst


def _run_compiler(csv_dir: Path, out_dir: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(COMPILER), "--csv-dir", str(csv_dir), "--out-dir", str(out_dir)],
        capture_output=True,
        text=True,
        check=False,
    )


def test_valid_baseline_compiles(tmp_path: Path) -> None:
    out_dir = tmp_path / "json"
    res = _run_compiler(SRC_CSV, out_dir)
    assert res.returncode == 0, res.stderr
    expected = {
        "campaign_calendar.json",
        "resource_curves.json",
        "doc_templates.json",
        "handwritten_orders.json",
        "faction_rules.json",
        "anchors.json",
        "ui_strings.json",
    }
    assert {p.name for p in out_dir.iterdir()} == expected


def test_strict_mode_passes_baseline(tmp_path: Path) -> None:
    res = subprocess.run(
        [sys.executable, str(COMPILER), "--csv-dir", str(SRC_CSV), "--out-dir", str(tmp_path / "json"), "--strict"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode == 0, res.stderr
    assert "420 trilingual keys" in res.stdout


def test_strict_rejects_banned_symbol_and_mefo(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    p = csv_dir / "ui_strings.csv"
    text = p.read_text(encoding="utf-8").replace("Special Wartime Requisition Note", "MEFO Note", 1)
    p.write_text(text, encoding="utf-8")

    res = subprocess.run(
        [sys.executable, str(COMPILER), "--csv-dir", str(csv_dir), "--out-dir", str(tmp_path / "json"), "--strict"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode != 0
    assert "banned pattern 'mefo_en'" in res.stderr


def test_strict_rejects_placeholder_mismatch(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    p = csv_dir / "ui_strings.csv"
    text = p.read_text(encoding="utf-8").replace("Audit in %dT", "Audit soon", 1)
    p.write_text(text, encoding="utf-8")

    res = subprocess.run(
        [sys.executable, str(COMPILER), "--csv-dir", str(csv_dir), "--out-dir", str(tmp_path / "json"), "--strict"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode != 0
    assert "placeholder mismatch" in res.stderr


def test_strict_rejects_length_overflow(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    p = csv_dir / "ui_strings.csv"
    text = p.read_text(encoding="utf-8").replace("Barbarossa Gauge Conversion", "X" * 60, 1)
    p.write_text(text, encoding="utf-8")

    res = subprocess.run(
        [sys.executable, str(COMPILER), "--csv-dir", str(csv_dir), "--out-dir", str(tmp_path / "json"), "--strict"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode != 0
    assert "en length 60 > 52" in res.stderr


def test_rejects_decimal_in_integer_field(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    p = csv_dir / "resource_curves.csv"
    text = p.read_text(encoding="utf-8").replace("60,100,85,60", "60.5,100,85,60", 1)
    p.write_text(text, encoding="utf-8")

    res = _run_compiler(csv_dir, tmp_path / "json")
    assert res.returncode != 0
    assert "resource_curves.csv:line 2" in res.stderr
    assert "must be an integer" in res.stderr


def test_rejects_duplicate_primary_key(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    p = csv_dir / "doc_templates.csv"
    lines = p.read_text(encoding="utf-8").splitlines()
    lines[2] = lines[2].replace("TPL-02,", "TPL-01,", 1)
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")

    res = _run_compiler(csv_dir, tmp_path / "json")
    assert res.returncode != 0
    assert "doc_templates.csv:line 3" in res.stderr
    assert "duplicate primary key" in res.stderr


def test_rejects_missing_calendar_row(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    p = csv_dir / "campaign_calendar.csv"
    lines = p.read_text(encoding="utf-8").splitlines()
    p.write_text("\n".join(lines[:-1]) + "\n", encoding="utf-8")

    res = _run_compiler(csv_dir, tmp_path / "json")
    assert res.returncode != 0
    assert "expected 24 turns" in res.stderr


def test_rejects_missing_template_and_order_rows(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    tpl = csv_dir / "doc_templates.csv"
    tpl.write_text("\n".join(tpl.read_text(encoding="utf-8").splitlines()[:-1]) + "\n", encoding="utf-8")
    hw = csv_dir / "handwritten_orders.csv"
    hw.write_text("\n".join(hw.read_text(encoding="utf-8").splitlines()[:-1]) + "\n", encoding="utf-8")

    res = _run_compiler(csv_dir, tmp_path / "json")
    assert res.returncode != 0
    assert "expected 28 doc templates" in res.stderr
    assert "expected 44 handwritten orders" in res.stderr


def test_rejects_invalid_enum_and_broken_fk(tmp_path: Path) -> None:
    csv_dir = _copy_csvs(tmp_path)
    hw = csv_dir / "handwritten_orders.csv"
    lines = hw.read_text(encoding="utf-8").splitlines()
    lines[1] = lines[1].replace(",okh,", ",bad_faction,", 1).replace(",rail_station_master,", ",ghost_anchor,", 1)
    hw.write_text("\n".join(lines) + "\n", encoding="utf-8")

    res = _run_compiler(csv_dir, tmp_path / "json")
    assert res.returncode != 0
    assert "handwritten_orders.csv:line 2" in res.stderr
    assert "bad_faction" in res.stderr
    assert "ghost_anchor" in res.stderr


def test_s36_same_label_alignment_100_percent() -> None:
    """Every discrepancy_pairs[] entry across all 28 templates and 44 orders MUST connect fields with identical labels."""
    import json

    checked = 0
    repo_root = Path(__file__).resolve().parent.parent
    for fname, key in [("doc_templates.json", "templates"), ("handwritten_orders.json", "orders")]:
        data = json.loads((repo_root / "data" / "json" / fname).read_text(encoding="utf-8"))
        for doc in data[key]:
            field_labels: dict[str, str] = {}
            for page in doc.get("pages", []):
                for f in page.get("fields", []):
                    field_labels[f["field_id"]] = f["label"]
            for pair in doc.get("discrepancy_pairs", []):
                fa, fb = pair["a"], pair["b"]
                assert fa in field_labels, f"{doc.get('doc_id', doc.get('template_id'))}: missing {fa}"
                assert fb in field_labels, f"{doc.get('doc_id', doc.get('template_id'))}: missing {fb}"
                assert field_labels[fa] == field_labels[fb], (
                    f"Label mismatch on {doc.get('doc_id', doc.get('template_id'))}: "
                    f"{fa}='{field_labels[fa]}' vs {fb}='{field_labels[fb]}'"
                )
                checked += 1
    assert checked > 0

