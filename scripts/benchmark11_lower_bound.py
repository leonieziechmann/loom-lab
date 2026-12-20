#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [benchmark]
#  Section : Abschnitt 7.3, Anhang D.4
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Berechnet die Auswertungs-Untergrenze für Testdokument 11 (ohne Loom).

Usage: python3 scripts/benchmark11_lower_bound.py [--config key=value] [--typst PATH]
"""
import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SIM = "tests/11_local_fixpoint/min_evaluations.typ"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--config", action="append", default=[], help="generator knob key=value (repeatable)")
    ap.add_argument("--typst", default=shutil.which("typst") or str(Path("~/.local/bin/typst").expanduser()))
    args = ap.parse_args()
    cmd = [args.typst, "eval", "--root", str(ROOT)]
    for kv in args.config:
        cmd += ["--input", kv]
    cmd += ["--in", SIM, "query(<min-evaluations>).first().value"]
    p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if p.returncode != 0:
        sys.exit(p.stderr)
    d = json.loads(p.stdout)
    print(f"{'round':>5} {'global':>7} {'exact':>7}")
    for i, r in enumerate(d["rounds"], 1):
        print(f"{i:>5} {r['all']:>7} {r['inputs']:>7}")
    t = d["total"]
    print(f"{'sum':>5} {t['all']:>7} {t['inputs']:>7}")
    print(f"final values match the generator: {d['matches-expected']}")
    sys.exit(0 if d["matches-expected"] else 1)


if __name__ == "__main__":
    main()
