#!/usr/bin/env python3
"""Micro-probe for Comemo-First Loom architecture:
1. Boxed subtree node (`metadata(node)`) vs raw `node` across 15 fixpoint rounds (40 subtrees x 15 leaves).
2. Slicing cost: nested dict spec vs compact array spec.
3. Boxing break-even: `metadata(d)` create+unbox vs hashing raw `d` for dict sizes 1..500.
"""

from __future__ import annotations

import shutil
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

TYPST = shutil.which("typst")
assert TYPST, "typst not found on PATH"

CASES = {
    # 1. Subtree caching across 15 rounds (40 subtrees x 15 leaves = 600 leaves).
    # Only subtree 0 changes each round; subtrees 1..39 stay identical after round 0.
    "subtree_raw_bigctx": """
#let leaves(si) = range(15).map(j => (id: str(si) + "." + str(j), dur: calc.rem(si + j, 7) + 1))
#let tree = range(40).map(si => (id: "TP " + str(si), leaves: leaves(si)))
#let eval-sub(sub, ctx) = {
  let sched = ctx.at("schedules", default: (:)).at(sub.id, default: (:))
  let out = (:)
  for l in sub.leaves {
    out.insert(l.id, sched.at(l.id, default: 0) + l.dur)
  }
  out
}
#{
  let schedules = (:)
  for r in range(15) {
    let ctx = (schedules: schedules)
    let next = (:)
    for sub in tree {
      let res = eval-sub(sub, ctx)
      next.insert(sub.id, if sub.id == "TP 0" { res } else { schedules.at(sub.id, default: res) })
    }
    schedules = next
  }
  schedules.len()
}
""",
    "subtree_raw_tinyctx": """
#let leaves(si) = range(15).map(j => (id: str(si) + "." + str(j), dur: calc.rem(si + j, 7) + 1))
#let tree = range(40).map(si => (id: "TP " + str(si), leaves: leaves(si)))
#let eval-sub(sub, sched) = {
  let out = (:)
  for l in sub.leaves {
    out.insert(l.id, sched.at(l.id, default: 0) + l.dur)
  }
  out
}
#{
  let schedules = (:)
  for r in range(15) {
    let next = (:)
    for sub in tree {
      let res = eval-sub(sub, schedules.at(sub.id, default: (:)))
      next.insert(sub.id, if sub.id == "TP 0" { res } else { schedules.at(sub.id, default: res) })
    }
    schedules = next
  }
  schedules.len()
}
""",
    "subtree_boxed_tinyctx": """
#let leaves(si) = range(15).map(j => (id: str(si) + "." + str(j), dur: calc.rem(si + j, 7) + 1))
#let tree = range(40).map(si => (id: "TP " + str(si), box: metadata((id: "TP " + str(si), leaves: leaves(si)))))
#let eval-sub(sub-box, sched) = {
  let sub = sub-box.value
  let out = (:)
  for l in sub.leaves {
    out.insert(l.id, sched.at(l.id, default: 0) + l.dur)
  }
  out
}
#{
  let schedules = (:)
  for r in range(15) {
    let next = (:)
    for sub in tree {
      let res = eval-sub(sub.box, schedules.at(sub.id, default: (:)))
      next.insert(sub.id, if sub.id == "TP 0" { res } else { schedules.at(sub.id, default: res) })
    }
    schedules = next
  }
  schedules.len()
}
""",
    "subtree_boxed_tinyctx_boxedret": """
#let leaves(si) = range(15).map(j => (id: str(si) + "." + str(j), dur: calc.rem(si + j, 7) + 1))
#let tree = range(40).map(si => (id: "TP " + str(si), box: metadata((id: "TP " + str(si), leaves: leaves(si)))))
#let eval-sub(sub-box, sched-box) = {
  let sub = sub-box.value
  let sched = sched-box.value
  let out = (:)
  for l in sub.leaves {
    out.insert(l.id, sched.at(l.id, default: 0) + l.dur)
  }
  metadata(out)
}
#{
  let empty = metadata((:))
  let schedules = (:)
  for r in range(15) {
    let next = (:)
    for sub in tree {
      let res = eval-sub(sub.box, schedules.at(sub.id, default: empty))
      next.insert(sub.id, if sub.id == "TP 0" { res } else { schedules.at(sub.id, default: res) })
    }
    schedules = next
  }
  schedules.len()
}
""",
    # 2. Slicing cost: 5000 slices of 2 keys from a 30-entry dict.
    "slice_dict_spec": """
#let env = (schedule: range(30).map(i => ("k" + str(i), i)).to-dict(), offset: 7)
#let specs = range(500).map(i => (schedule: (("k" + str(calc.rem(i, 30))): true, ("k" + str(calc.rem(i + 1, 30))): true)))
#{
  let n = 0
  for _ in range(10) {
    for spec in specs {
      let v = (:)
      for (k1, s) in spec {
        let x = env.at(k1, default: none)
        if x == none { continue }
        if s == true { v.insert(k1, x) } else if type(x) == dictionary {
          let part = (:)
          for (k2, _) in s {
            let y = x.at(k2, default: none)
            if y != none { part.insert(k2, y) }
          }
          if part.len() > 0 { v.insert(k1, part) }
        }
      }
      n += v.len()
    }
  }
  n
}
""",
    "slice_arr_spec": """
#let env = (schedule: range(30).map(i => ("k" + str(i), i)).to-dict(), offset: 7)
#let specs = range(500).map(i => (("schedule", ("k" + str(calc.rem(i, 30)), "k" + str(calc.rem(i + 1, 30)))),))
#{
  let n = 0
  for _ in range(10) {
    for spec in specs {
      let v = (:)
      for entry in spec {
        let k1 = entry.at(0)
        let x = env.at(k1, default: none)
        if x == none { continue }
        let k2s = entry.at(1)
        if k2s == none { v.insert(k1, x) } else {
          let part = (:)
          for k2 in k2s {
            let y = x.at(k2, default: none)
            if y != none { part.insert(k2, y) }
          }
          if part.len() > 0 { v.insert(k1, part) }
        }
      }
      n += v.len()
    }
  }
  n
}
""",
    "slice_flat_alias": """
#let env = (schedule: range(30).map(i => ("k" + str(i), i)).to-dict(), offset: 7)
#let specs = range(500).map(i => (("a", "schedule", "k" + str(calc.rem(i, 30))), ("b", "schedule", "k" + str(calc.rem(i + 1, 30)))))
#{
  let n = 0
  for _ in range(10) {
    for spec in specs {
      let v = (:)
      for entry in spec {
        let x = env.at(entry.at(1), default: none)
        if x != none {
          let y = x.at(entry.at(2), default: none)
          if y != none { v.insert(entry.at(0), y) }
        }
      }
      n += v.len()
    }
  }
  n
}
""",
    # 3. Boxing break-even: 2000 calls passing dict of size N (raw vs boxed once vs boxed every call)
    "box_n5_raw": "#let d = range(5).map(i => (\"k\" + str(i), i)).to-dict()\n#let f(x, i) = i\n#{ let s = 0; for i in range(2000) { s += f(d, i) }; s }",
    "box_n5_boxed": "#let d = metadata(range(5).map(i => (\"k\" + str(i), i)).to-dict())\n#let f(x, i) = i\n#{ let s = 0; for i in range(2000) { s += f(d, i) }; s }",
    "box_n30_raw": "#let d = range(30).map(i => (\"k\" + str(i), i)).to-dict()\n#let f(x, i) = i\n#{ let s = 0; for i in range(2000) { s += f(d, i) }; s }",
    "box_n30_boxed": "#let d = metadata(range(30).map(i => (\"k\" + str(i), i)).to-dict())\n#let f(x, i) = i\n#{ let s = 0; for i in range(2000) { s += f(d, i) }; s }",
    "box_n200_raw": "#let d = range(200).map(i => (\"k\" + str(i), i)).to-dict()\n#let f(x, i) = i\n#{ let s = 0; for i in range(2000) { s += f(d, i) }; s }",
    "box_n200_boxed": "#let d = metadata(range(200).map(i => (\"k\" + str(i), i)).to-dict())\n#let f(x, i) = i\n#{ let s = 0; for i in range(2000) { s += f(d, i) }; s }",
}


def bench(name: str, src: str, tmp: Path, runs: int = 7) -> float:
    p = tmp / f"{name}.typ"
    out = tmp / f"{name}.pdf"
    p.write_text(src, encoding="utf-8")
    times = []
    for r in range(runs + 1):
        t0 = time.perf_counter()
        subprocess.run(
            ["taskset", "-c", "3", TYPST, "compile", "--ignore-system-fonts", str(p), str(out)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
        dt = (time.perf_counter() - t0) * 1000.0
        if r > 0:
            times.append(dt)
    return statistics.median(times)


def main() -> None:
    with tempfile.TemporaryDirectory(dir="/dev/shm" if Path("/dev/shm").is_dir() else None) as td:
        tmp = Path(td)
        print(f"{'Case':<32} {'Median ms':>10}")
        print("-" * 44)
        for name, src in CASES.items():
            ms = bench(name, src, tmp)
            print(f"{name:<32} {ms:10.2f}")


if __name__ == "__main__":
    main()
