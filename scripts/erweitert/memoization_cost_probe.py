#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [probe]
#  Section : Abschnitt 6.3, Anhang D.4
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Misst Typsts Memoisierungs-Kosten für Argument-Hashing und Aufruftiefe.

Usage: taskset -c 0-2 python3 scripts/erweitert/memoization_cost_probe.py [--runs 21] [--json out.json]
"""

from __future__ import annotations

import argparse
import json
import os
import random
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from bench_first_compile import clk_ms, cpu_stat, other_typst_on  # noqa: E402

ROOT = HERE.parents[1]
OUT = ROOT / "results" / "memo_cost"

HASH_BASE = """// memo_cost_probe.py: hashing, baseline
#let data = range(5000).map(i => (k: i, v: str(i)))
#let boxed = metadata(data)
#let f(x, i) = i
#data.len() #boxed.value.len()
"""
HASH_CALLS = """#{{
  let s = 0
  for i in range(2000) {{ s += f({arg}, i) }}
  s
}}
"""
DEPTH_BASE = """// memo_cost_probe.py: call depth, baseline
#let leaf(i) = i
#let wrap(d, i) = if d == 1 {{ leaf(i) }} else {{ wrap(d - 1, i) }}
{calls}
"""
DEPTH_CALLS = """#{{
  let s = 0
  for i in range(2000) {{ s += {call} }}
  s
}}
"""
DEPTHS = [0, 8, 16, 32]


def documents() -> dict[str, str]:
    docs = {
        "hash-base": HASH_BASE,
        "hash-array": HASH_BASE + HASH_CALLS.format(arg="data"),
        "hash-metadata": HASH_BASE + HASH_CALLS.format(arg="boxed"),
        "depth-base": DEPTH_BASE.format(calls=""),
    }
    for d in DEPTHS:
        call = "leaf(i)" if d == 0 else f"wrap({d}, i)"
        docs[f"depth-{d}"] = DEPTH_BASE.format(calls=DEPTH_CALLS.format(call=call))
    return docs


def compile_doc(typst: str, path: Path, core: int, attempts: int = 5) -> dict:
    for attempt in range(1, attempts + 1):
        cmd = ["taskset", "-c", str(core), typst, "compile", "--root", str(OUT), "--ignore-system-fonts",
               "--creation-timestamp", "1700000000", str(path), str(path.with_suffix(".pdf"))]
        others = other_typst_on(core, {os.getpid()})
        s0 = cpu_stat(core)
        t0 = time.perf_counter()
        proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        _, status, ru = os.wait4(proc.pid, 0)
        wall = (time.perf_counter() - t0) * 1000
        s1 = cpu_stat(core)
        err = proc.stderr.read().decode(errors="replace")
        proc.stderr.close()
        proc.returncode = os.waitstatus_to_exitcode(status)
        if proc.returncode != 0:
            raise RuntimeError(f"{path.name}: {err}")
        d = [b - a for a, b in zip(s0, s1)]
        busy = (d[0] + d[1] + d[2] + d[5] + d[6]) * clk_ms()
        steal = d[7] * clk_ms()
        cpu = (ru.ru_utime + ru.ru_stime) * 1000
        disturbed = bool(others) or busy > cpu + 50 + 0.05 * cpu or steal > 20 + 0.02 * wall
        if not disturbed or attempt == attempts:
            return {"cpu_ms": cpu, "wall_ms": wall, "attempt": attempt, "disturbed": disturbed}
    raise AssertionError


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--runs", type=int, default=21)
    ap.add_argument("--core", type=int, default=3)
    ap.add_argument("--seed", type=int, default=20261023)
    ap.add_argument("--typst", default=shutil.which("typst"))
    ap.add_argument("--json", type=Path, help="write all samples and the results as JSON")
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    docs = documents()
    paths = {}
    for name, src in docs.items():
        paths[name] = OUT / f"{name}.typ"
        paths[name].write_text(src, encoding="utf-8")
    samples: dict[str, list[dict]] = {n: [] for n in docs}
    names = list(docs)
    for run in range(args.runs + 1):  # run 0: warm-up
        order = names[:]
        random.Random(args.seed * 1000 + run).shuffle(order)
        for n in order:
            r = compile_doc(args.typst, paths[n], args.core)
            if run > 0:
                samples[n].append(r)
    med = {n: statistics.median(s["cpu_ms"] for s in samples[n]) for n in names}
    res = {
        "runs": args.runs,
        "median_cpu_ms": med,
        "hash_array_ms": med["hash-array"] - med["hash-base"],
        "hash_metadata_ms": med["hash-metadata"] - med["hash-base"],
        "depth_ms": {d: med[f"depth-{d}"] - med["depth-base"] for d in DEPTHS},
        "repeated": sum(s["attempt"] - 1 for v in samples.values() for s in v),
    }
    res["depth_ratio_32_0"] = res["depth_ms"][32] / res["depth_ms"][0]
    print(f"hashing: array {res['hash_array_ms']:.1f} ms, metadata {res['hash_metadata_ms']:.1f} ms "
          f"(2000 calls, median of {args.runs} runs minus baseline)")
    print("call depth: " + ", ".join(f"D = {d}: {v:.1f} ms" for d, v in res["depth_ms"].items())
          + f"; D = 32 / D = 0: {res['depth_ratio_32_0']:.1f}")
    print(f"repeated compiles: {res['repeated']}")
    if args.json:
        args.json.write_text(json.dumps({"results": res, "samples": samples, "documents": docs}, indent=1),
                             encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
