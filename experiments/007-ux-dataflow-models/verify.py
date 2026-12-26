#!/usr/bin/env python3
"""Verify all 16 UX prototype scenarios (4 scenarios x 4 models) via real Typst compilation."""

import json
import subprocess
import sys
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
ROOT = EXP_DIR.parent.parent
SCENARIOS_DIR = EXP_DIR / "scenarios"

SCENARIOS = [
    ("s1_exam", "Scenario 1: Exam (P1+P2+P3+P4+P5)"),
    ("s2_project", "Scenario 2: Project + Forward Links + CPM (P2+P3+P6)"),
    ("s3_mix", "Scenario 3: Composition Mix + Anti-Cycle (P1..P6+Q)"),
    ("s4_ledger_budget", "Scenario 4: Ledger Scan + Budget Fixpoint (P3+P4+P5+P7)"),
]
MODELS = ["a", "b", "c", "d"]

EXPECTED = {
    "s1_exam": {
        "total": 50,
        "aufgaben": [
            {"nr": 1, "title": "Sortierverfahren", "points": 20},
            {"nr": 2, "title": "Graphen", "points": 30},
        ],
        "teile": [
            {"label": "1a", "points": 8, "percent": 16.0, "show-sol": False},
            {"label": "1b", "points": 12, "percent": 24.0, "show-sol": False},
            {"label": "2a", "points": 10, "percent": 20.0, "show-sol": True},
            {"label": "2b", "points": 20, "percent": 40.0, "show-sol": True},
        ],
    },
    "s2_project": {
        "duration": 17,
        "subprojects": [
            {"id": "TP-B", "start": 8, "end": 15},
            {"id": "TP-A", "start": 0, "end": 8},
            {"id": "TP-C", "start": 15, "end": 17},
        ],
        "tasks": [
            {"id": "b1", "es": 8, "ef": 12, "slack": 0, "critical": True},
            {"id": "b2", "es": 8, "ef": 10, "slack": 2, "critical": False},
            {"id": "b3", "es": 12, "ef": 15, "slack": 0, "critical": True},
            {"id": "a1", "es": 0, "ef": 3, "slack": 0, "critical": True},
            {"id": "a2", "es": 3, "ef": 8, "slack": 0, "critical": True},
            {"id": "c1", "es": 15, "ef": 17, "slack": 0, "critical": True},
        ],
    },
    "s3_mix": {
        "acros": [
            {"key": "API", "first": True},
            {"key": "SSO", "first": True},
            {"key": "API", "first": False},
            {"key": "SSO", "first": False},
        ],
        "used-acros": ["API", "SSO"],
        "pkg-ends": {"spec": 2, "auth": 6},
        "invoice-gross": 5926.0,
        "payment-goal-gross": 5926.0,
        "cross-nest": {"a2": 11, "b1": 21},
    },
}


def query_result(typ_file: Path):
    cmd = [
        "typst",
        "query",
        "--root",
        str(ROOT),
        "--ignore-system-fonts",
        "--field",
        "value",
        "--one",
        str(typ_file),
        "<result>",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"typst query failed for {typ_file.name}:\n{res.stderr}")
    return json.loads(res.stdout)


def main():
    failures = 0
    results = {}

    for slug, title in SCENARIOS:
        print(f"\n=== {title} ===")
        baseline = None
        results[slug] = {}
        for m in MODELS:
            f = SCENARIOS_DIR / f"{slug}_{m}.typ"
            lines = len(f.read_text(encoding="utf-8").splitlines())
            try:
                val = query_result(f)
                results[slug][m] = {"ok": True, "lines": lines, "value": val}
                if baseline is None:
                    baseline = val
                parity = (val == baseline)
                exp_ok = True
                if slug in EXPECTED:
                    exp_ok = (val == EXPECTED[slug])
                status = "OK" if (parity and exp_ok) else "MISMATCH"
                if status != "OK":
                    failures += 1
                    print(f"  [{status}] Model {m.upper()} ({lines} LOC)")
                    print(f"    got:      {json.dumps(val, ensure_ascii=False)}")
                    if slug in EXPECTED and not exp_ok:
                        print(f"    expected: {json.dumps(EXPECTED[slug], ensure_ascii=False)}")
                else:
                    print(f"  [OK] Model {m.upper()} ({lines:3d} LOC) -> {json.dumps(val, ensure_ascii=False)[:110]}...")
            except Exception as e:
                failures += 1
                results[slug][m] = {"ok": False, "lines": lines, "error": str(e)}
                print(f"  [ERR] Model {m.upper()}: {e}")

    out_path = EXP_DIR / "verify_results.json"
    out_path.write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nSummary: {16 - failures}/16 passed.")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
