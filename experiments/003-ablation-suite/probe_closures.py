#!/usr/bin/env python3
"""Micro-probe for Typst/comemo Closure Hashing & Lazy-Thunk Behavior:
1. Does Typst capture ONLY referenced free variables in a closure, or the whole lexical scope?
2. Does a freshly created closure `() => x + 1` with identical span & captured `x` hit comemo?
3. Cost of passing a closure capturing a large dict (N=500) vs raw dict vs metadata(dict).
4. Cost of lazy thunk creation + selective forcing (e.g. 20% forced vs 100% forced vs eager).
"""

from __future__ import annotations

import shutil
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

TYPST = shutil.which("typst")
assert TYPST

CASES = {
    # 1. Closure capturing ONLY `x` while huge `big` is in outer lexical scope (unreferenced).
    "closure_unreferenced_big": """
#let big = range(2000).map(i => ("k" + str(i), i)).to-dict()
#let f(cb, i) = i
#let make(x) = () => x + 1
#let c = make(42)
#{ let s = 0; for i in range(2000) { s += f(c, i) }; s }
""",
    # 2. Closure actually referencing `big` (does closure cache its hash like metadata?).
    "closure_referencing_big": """
#let big = range(2000).map(i => ("k" + str(i), i)).to-dict()
#let f(cb, i) = i
#let c = () => big.len()
#{ let s = 0; for i in range(2000) { s += f(c, i) }; s }
""",
    # 3. Same as #2, but freshly recreating the closure on every iteration (2000 fresh closures!).
    "closure_recreated_big": """
#let big = range(2000).map(i => ("k" + str(i), i)).to-dict()
#let f(cb, i) = i
#{ let s = 0; for i in range(2000) { let c = () => big.len(); s += f(c, i) }; s }
""",
    # 4. Baseline: passing raw `big` vs `metadata(big)` 2000 times.
    "raw_big_2000": """
#let big = range(2000).map(i => ("k" + str(i), i)).to-dict()
#let f(x, i) = i
#{ let s = 0; for i in range(2000) { s += f(big, i) }; s }
""",
    "meta_big_2000": """
#let big = metadata(range(2000).map(i => ("k" + str(i), i)).to-dict())
#let f(x, i) = i
#{ let s = 0; for i in range(2000) { s += f(big, i) }; s }
""",
    # 5. Does freshly recreated closure `() => x + 1` with SAME captured `x` HIT comemo?
    # `heavy(cb)` runs a 5000-step loop; called 50 times with freshly built `() => x + 1`!
    "closure_comemo_hit_same_x": """
#let heavy(cb) = { let s = cb(); for i in range(5000) { s += calc.rem(i, 7) }; s }
#let mk(x) = () => x + 1
#{ let s = 0; for _ in range(50) { s += heavy(mk(10)) }; s }
""",
    "closure_comemo_miss_diff_x": """
#let heavy(cb) = { let s = cb(); for i in range(5000) { s += calc.rem(i, 7) }; s }
#let mk(x) = () => x + 1
#{ let s = 0; for i in range(50) { s += heavy(mk(i)) }; s }
""",
    # 6. Lazy thunk aggregation: 320 items, each computes a 20-entry dict if forced.
    # Compare: eager all 320 vs lazy thunks (only 20% forced = 64) vs lazy thunks (100% forced = 320).
    "agg_eager_320": """
#let items = range(320).map(i => (id: "TP " + str(i), n: 20))
#let build(it) = {
  let d = (:)
  for j in range(it.n) { d.insert(str(j), it.n + j) }
  d
}
#{
  let out = (:)
  for it in items { out.insert(it.id, build(it)) }
  let sum = 0
  for i in range(64) { sum += out.at("TP " + str(i)).len() }
  sum
}
""",
    "agg_lazy_20pct_forced": """
#let items = range(320).map(i => (id: "TP " + str(i), n: 20))
#let build(it) = {
  let d = (:)
  for j in range(it.n) { d.insert(str(j), it.n + j) }
  d
}
#{
  let out = (:)
  for it in items { out.insert(it.id, () => build(it)) }
  let sum = 0
  for i in range(64) { sum += (out.at("TP " + str(i)))().len() }
  sum
}
""",
    "agg_lazy_100pct_forced": """
#let items = range(320).map(i => (id: "TP " + str(i), n: 20))
#let build(it) = {
  let d = (:)
  for j in range(it.n) { d.insert(str(j), it.n + j) }
  d
}
#{
  let out = (:)
  for it in items { out.insert(it.id, () => build(it)) }
  let sum = 0
  for i in range(320) { sum += (out.at("TP " + str(i)))().len() }
  sum
}
""",
}


def main() -> None:
    with tempfile.TemporaryDirectory(dir="/dev/shm" if Path("/dev/shm").is_dir() else None) as td:
        tmp = Path(td)
        print(f"{'Case':<30} {'Median ms':>10}")
        print("-" * 42)
        for name, src in CASES.items():
            p = tmp / f"{name}.typ"
            out = tmp / f"{name}.pdf"
            p.write_text(src, encoding="utf-8")
            ts = []
            for r in range(6):
                t0 = time.perf_counter()
                subprocess.run(
                    ["taskset", "-c", "3", TYPST, "compile", "--ignore-system-fonts", str(p), str(out)],
                    check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                )
                if r > 0:
                    ts.append((time.perf_counter() - t0) * 1000.0)
            print(f"{name:<30} {statistics.median(ts):10.2f}")


if __name__ == "__main__":
    main()
