#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [probe]
#  Section : Abschnitt 6.4, Anhang D.3
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Bestimmt per Binärsuche die maximale Schachtelungstiefe je Engine und Elementtyp.

Usage: python3 scripts/erweitert/nesting_depth_probe.py [--engines ...] [--kinds ...]
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_ENGINES = ["current-release", "remeasure", "state-tree", "escalating"]

HEAD = """#import "/engines/{engine}/setup.typ": construct-loom
#let loom = construct-loom(<nesting-probe>)
#let managed = loom.motif.managed
#let doc = managed("leaf", measure: (ctx, c) => (1, 1), draw: (ctx, p, v, b) => [L], none)
"""

LOOP = {
    "motif": 'doc = managed("n" + str(i), measure: (ctx, c) => (c.map(x => x.signal).sum(default: 0) + 1, none), '
             'draw: (ctx, p, v, b) => block(b), doc)',
    "sequence": "doc = [x #doc]",
    "strong": "doc = strong(doc)",
    "align": "doc = align(center, doc)",
    "pad": "doc = pad(1pt, doc)",
    "box": "doc = box(doc)",
    "block": "doc = block(doc)",
}


def compiles(typst: str, engine: str, kind: str, n: int) -> tuple[bool, str]:
    if not (ROOT / "engines" / engine / "setup.typ").is_file():
        sys.exit(f"error: unknown engine {engine!r}")
    code = (HEAD.format(engine=engine)
            + f"#for i in range({n}) {{ {LOOP[kind]} }}\n#(loom.weave)(max-passes: 3, doc)\n")
    proc = subprocess.run([typst, "compile", "-f", "pdf", "--root", str(ROOT), "--ignore-system-fonts",
                           "--creation-timestamp", "1700000000", "-", "/dev/null"],
                          input=code.encode(), capture_output=True)
    err = next((l for l in proc.stderr.decode().splitlines() if l.startswith("error")), "")
    return proc.returncode == 0, err


def largest(typst: str, engine: str, kind: str, hi: int) -> tuple[int, str]:
    """Largest N in [0, hi] that compiles (binary search; assumes monotonicity) and the error above it."""
    ok, err = compiles(typst, engine, kind, 0)
    if not ok:
        return -1, err
    lo, failure = 0, ""
    while lo < hi:
        mid = (lo + hi + 1) // 2
        ok, err = compiles(typst, engine, kind, mid)
        if ok:
            lo = mid
        else:
            hi, failure = mid - 1, err
    return lo, failure


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--engines", nargs="+", default=DEFAULT_ENGINES)
    ap.add_argument("--kinds", nargs="+", default=list(LOOP), choices=list(LOOP))
    ap.add_argument("--max-depth", type=int, default=160, help="upper end of the search (default 160)")
    ap.add_argument("--typst", default=shutil.which("typst"))
    args = ap.parse_args()
    if not args.typst:
        sys.exit("error: typst not found (add it to PATH or pass --typst)")

    print(f"{'kind':<10} {'engine':<26} {'largest':>7}  error at largest + 1")
    for kind in args.kinds:
        for engine in args.engines:
            n, err = largest(args.typst, engine, kind, args.max_depth)
            shown = "-" if n < 0 else (f">= {n}" if not err and n == args.max_depth else str(n))
            print(f"{kind:<10} {engine:<26} {shown:>7}  {err or '-'}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
