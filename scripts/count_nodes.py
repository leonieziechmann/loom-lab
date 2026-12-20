#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [benchmark]
#  Section : Abschnitt 5.1, Abschnitt 7.2, Anhang D.4/D.5
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Zählt besuchte Knoten (N, G_ind, T_fold, T_rm) je Testdokument über node_count/setup.typ.

Usage: python3 scripts/count_nodes.py [--tests 01_showcase ...] [--json out.json]
"""
import argparse
import io
import json
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results" / "node-counts"
DEFAULT_TESTS = [
    "01_showcase", "02_static_pruning", "03_dense_motifs", "04_deep_nesting", "05_invoice_pro",
    "06_generator", "07_realistic_generator", "08_fixpoint_relaxation", "09_fixpoint_dag",
    "10_fixpoint_complex_layout", "11_local_fixpoint",
]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--tests", nargs="+", default=DEFAULT_TESTS)
    ap.add_argument("--typst", default=shutil.which("typst"))
    ap.add_argument("--json", metavar="FILE")
    args = ap.parse_args()
    if not args.typst:
        sys.exit("error: typst not found (add it to PATH or pass --typst)")

    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        skip = ("./results", "./.git", "./.direnv", "./experiments")
        tar.add(ROOT, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
    buf.seek(0)
    with tarfile.open(fileobj=buf) as tar:
        tar.extractall(OUT, filter="fully_trusted")
    ae = OUT / "active_engine.typ"
    ae.write_text(re.sub(r"engines/[A-Za-z0-9-]+/setup\.typ", "scripts/node_count/setup.typ",
                         ae.read_text(encoding="utf-8")), encoding="utf-8")

    results = {}
    print(f"{'test':<28} {'N':>8} {'motifs':>7} {'G_ind':>7} {'T_fold':>7} {'T_rm':>7} {'N/G_ind':>8}")
    for test in args.tests:
        main_typ = OUT / "tests" / test / "main.typ"
        q = subprocess.run([args.typst, "eval", "--root", str(OUT), "--ignore-system-fonts", "--in", str(main_typ),
                            "query(<node-counts>).map(m => m.value)", "--format", "json"],
                           capture_output=True, text=True)
        if q.returncode != 0:
            print(f"{test:<28} ERROR: {q.stderr.strip().splitlines()[0] if q.stderr.strip() else q.returncode}")
            continue
        vals = json.loads(q.stdout)
        if not vals:
            print(f"{test:<28} no weave call found")
            continue
        c = {k: sum(v[k] for v in vals) for k in vals[0]}
        c["weaves"] = len(vals)
        results[test] = c
        ratio = c["nodes"] / c["induced"] if c["induced"] else float("inf")
        print(f"{test:<28} {c['nodes']:8d} {c['motifs']:7d} {c['induced']:7d} {c['skeleton']:7d} "
              f"{c['skeleton-demand']:7d} {ratio:8.1f}", flush=True)
    shutil.rmtree(OUT, ignore_errors=True)
    if args.json:
        Path(args.json).write_text(json.dumps(results, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
