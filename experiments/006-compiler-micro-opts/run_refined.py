#!/usr/bin/env python3
"""Experiment 006 — Phase 2: Surgical sub-variant ablation (zero bloat!).

Tests the exact lean sub-pieces that didn't regress `07_real`:
  - baseline        : Exact current `engines/comemo-scope/`
  - A_boxed_scope   : `scope.build` & `scope.empty` boxed in `metadata(...)` (O(1) HashLock)
  - B2_p2_seq       : ONLY inline `b.type == "seq"` in `construct-box` (-1 Route frame in P2,
                      keeps lean 3-way `eval-box` untouched!)
  - C1_readpath     : ONLY inline `_read-path` inside `_build-self-ctx` & `_eval-source`
                      (zero extra AST bloat in `_preprocess` or `eval-box`!)
  - D1_motif_clos   : ONLY key-capturing closures for `motif.plain`/`managed` (keeps `scope: sc`
                      Module so `s.get(...)` dot-syntax stays 100% intact!)

Measures:
  1. Interleaved Clean Cold Compile (NO --timings, 3 runs `06_gen`/`07_real`, 5 runs `11_S160`)
  2. Targeted 4b: 2,000x `make-item(loom, sc, i)` with 4-op scope (5 interleaved runs)
"""

from __future__ import annotations

import hashlib
import json
import shutil
import statistics
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXP_DIR = Path(__file__).resolve().parent
VDIR = EXP_DIR / "variants_refined"
SRC_ENGINE = ROOT / "engines" / "comemo-scope"
TIMESTAMP = "1700000000"

import sys
sys.path.insert(0, str(EXP_DIR))
from run_ablation import apply_A_boxed_scope, must_replace


def apply_B2_p2_seq(vdir: Path):
    """ONLY inline `b.type == "seq"` inside `construct-box` (saves 1 Route frame in P2, zero eval-box bloat)."""
    ep = vdir / "engine.typ"
    eng = ep.read_text(encoding="utf-8")
    old = """  } else {
    _render-container(b, children-states, 0, down-env, construct-box)
  }"""
    new = """  } else if b.type == "seq" {
    let parts = ()
    let segs = b.segs
    let idx = 0
    let i = 0
    for ch in b.children {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
      let t = ch.type
      let o = if t == "motif-leaf" {
        let cs = children-states.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box(ch.box, children-states.at(idx))
        idx += 1
        r
      } else if t == "motif-draw" {
        _render-draw-only(ch, down-env, _render-container, construct-box)
      } else if t == "seq" or t == "func" {
        let r = _render-container(ch, children-states, idx, down-env, construct-box)
        idx += ch.n-draw
        r
      } else {
        ch.content
      }
      if t != "seq" and t != "func" and ch.wraps != none {
        for wd in ch.wraps {
          o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
        }
      }
      if o != none { parts.push(o) }
      i += 1
    }
    let tail = segs.at(i)
    if tail != none { parts.push(tail) }
    let out = if parts.len() == 0 { none } else if parts.len() == 1 { parts.first() } else { parts.join() }
    if b.wraps != none {
      for wd in b.wraps {
        out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
      }
    }
    out
  } else {
    _render-container(b, children-states, 0, down-env, construct-box)
  }"""
    ep.write_text(must_replace(eng, old, new, "B2:seq-inline"), encoding="utf-8")


def apply_C1_readpath(vdir: Path):
    """ONLY inline `_read-path` inside `_eval-source` & `_build-self-ctx` (-1 Route frame, zero bloat in P0/eval-box)."""
    ep = vdir / "engine.typ"
    eng = ep.read_text(encoding="utf-8")
    old = """#let _read-path(env, p, default) = {
  let cur = env
  for k in p {
    if type(cur) != dictionary { return default }
    cur = cur.at(k, default: none)
    if cur == none { return default }
  }
  cur
}

#let _eval-source(src, env, local-store) = {
  if type(src) != dictionary or "__src" not in src { return src }
  let kind = src.__src
  if kind == "from" { return _read-path(env, src.path, src.default) }
  if kind == "store" { return if local-store == none { src.default } else { local-store } }
  if kind == "compute" {
    let vals = ()
    for s in src.sources { vals.push(_eval-source(s, env, local-store)) }
    if vals.len() == 1 { return tracker.eval-scope(src.fn, vals.at(0)) }
    return (src.fn)(..vals)
  }
  src
}

#let _build-self-ctx(self-ops, env, local-store) = {
  if self-ops.len() == 0 { return (:) }
  let v = (:)
  for op in self-ops {
    if op.op == "get" {
      let val = _read-path(env, op.path, op.default)
      if op.into != auto {
        v.insert(op.into, val)
      } else if op.path.len() == 1 {
        if val != none { v.insert(op.path.at(0), val) }
      } else if val != none {
        let k1 = op.path.at(0)
        let part = v.at(k1, default: (:))
        part.insert(op.path.at(1), val)
        v.insert(k1, part)
      }
    } else {
      v.insert(op.key, _eval-source(op.value, env, local-store))
    }
  }
  v
}"""
    new = """#let _eval-source(src, env, local-store) = {
  if type(src) != dictionary or "__src" not in src { return src }
  let kind = src.__src
  if kind == "from" {
    let p = src.path
    if p.len() == 1 {
      let x = env.at(p.at(0), default: none)
      return if x == none { src.default } else { x }
    }
    let cur = env
    for k in p {
      if type(cur) != dictionary { return src.default }
      cur = cur.at(k, default: none)
      if cur == none { return src.default }
    }
    return cur
  }
  if kind == "store" { return if local-store == none { src.default } else { local-store } }
  if kind == "compute" {
    let vals = ()
    for s in src.sources { vals.push(_eval-source(s, env, local-store)) }
    if vals.len() == 1 { return tracker.eval-scope(src.fn, vals.at(0)) }
    return (src.fn)(..vals)
  }
  src
}

#let _build-self-ctx(self-ops, env, local-store) = {
  if self-ops.len() == 0 { return (:) }
  let v = (:)
  for op in self-ops {
    if op.op == "get" {
      let p = op.path
      let val = if p.len() == 1 {
        let x = env.at(p.at(0), default: none)
        if x == none { op.default } else { x }
      } else {
        let cur = env
        let ok = true
        for k in p {
          if type(cur) != dictionary { ok = false; break }
          cur = cur.at(k, default: none)
          if cur == none { ok = false; break }
        }
        if ok { cur } else { op.default }
      }
      if op.into != auto {
        v.insert(op.into, val)
      } else if p.len() == 1 {
        if val != none { v.insert(p.at(0), val) }
      } else if val != none {
        let k1 = p.at(0)
        let part = v.at(k1, default: (:))
        part.insert(p.at(1), val)
        v.insert(k1, part)
      }
    } else {
      let src = op.value
      let val = if type(src) != dictionary or "__src" not in src {
        src
      } else if src.__src == "store" {
        if local-store == none { src.default } else { local-store }
      } else if src.__src == "from" and src.path.len() == 1 {
        let x = env.at(src.path.at(0), default: none)
        if x == none { src.default } else { x }
      } else {
        _eval-source(src, env, local-store)
      }
      v.insert(op.key, val)
    }
  }
  v
}"""
    ep.write_text(must_replace(eng, old, new, "C1:readpath"), encoding="utf-8")


def apply_D1_motif_clos(vdir: Path):
    """ONLY replace `m.motif.with(key: key)` with key-capturing closures; keep `scope: sc` Module intact!"""
    sp = vdir / "setup.typ"
    sp.write_text(
        """// Loom v2 · Setup (D1_motif_clos: closures for motif constructors, Module `scope: sc` intact)
#import "runtime.typ"
#import "scope.typ" as sc

#let _empty-scope = sc.empty

#let construct-loom(key) = (
  weave: runtime.weave.with(key: key),
  motif: (
    plain: (scope: _empty-scope, measure: none, draw: none, body) => [#metadata((
      type: "component",
      managed: false,
      name: none,
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key],
    managed: (name, scope: _empty-scope, measure: none, draw: none, body) => [#metadata((
      type: "component",
      managed: true,
      name: name,
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key],
  ),
  scope: sc,
  comemo-scope: true,
)

#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let scope = sc

#let managed-motif = motif.managed
#let plain-motif = motif.plain
""",
        encoding="utf-8",
    )


def build_all(specs: dict[str, list]):
    shutil.rmtree(VDIR, ignore_errors=True)
    VDIR.mkdir(parents=True)
    for name, fns in specs.items():
        vd = VDIR / name
        shutil.copytree(SRC_ENGINE, vd)
        ep = vd / "engine.typ"
        ep.write_text(
            must_replace(ep.read_text(encoding="utf-8"), '#import "../../tracker.typ" as tracker', '#import "/tracker.typ" as tracker', f"{name}:tracker"),
            encoding="utf-8",
        )
        for fn in fns:
            fn(vd)


def pin():
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def input_args(d: dict) -> list[str]:
    out = []
    for k, v in d.items():
        out += ["--input", f"{k}={v}"]
    return out


def main():
    typst = shutil.which("typst")
    specs = {
        "baseline": [],
        "A_boxed_scope": [apply_A_boxed_scope],
        "B2_p2_seq": [apply_B2_p2_seq],
        "C1_readpath": [apply_C1_readpath],
        "D1_motif_clos": [apply_D1_motif_clos],
    }
    variants = list(specs.keys())
    build_all(specs)

    benches = [
        ("06_gen",  "tests/06_generator/generator.typ", {}, 3),
        ("07_real", "tests/07_realistic_generator/realistic_generator.typ", {}, 3),
        ("11_S160", "tests/11_local_fixpoint/local_fixpoint.typ", {"subprojects": "160", "links": "0.3", "link-dir": "back", "mode": "scope"}, 5),
    ]
    tmp = ROOT / "results" / "exp006_refined"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)

    out = {"cold": {}, "micro_4b": {}}
    try:
        print("=== Refined Individual Cold Ablation (Interleaved, Clean NO --timings) ===")
        for bname, bpath, knobs, runs in benches:
            print(f"\n  [{bname}] ({runs} interleaved runs)")
            runners = {}
            samples = {v: [] for v in variants}
            base_pdf = None
            for v in variants:
                r = tmp / f"r_{v}_{bname}.typ"
                r.write_text(
                    f'#import "/experiments/006-compiler-micro-opts/variants_refined/{v}/setup.typ": construct-loom\n'
                    f'#import "/{bpath}": render-bench\n'
                    f'#let loom = construct-loom(<bench-suite>)\n'
                    f'#let tracked-weave(..args) = (loom.weave)(..args)\n'
                    f'#render-bench(loom, tracked-weave)\n',
                    encoding="utf-8",
                )
                runners[v] = r
                pdf = tmp / f"{bname}_{v}.pdf"
                cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                               "--creation-timestamp", TIMESTAMP, *input_args(knobs), str(r), str(pdf)]
                p = subprocess.run(cmd, capture_output=True, text=True)
                if p.returncode != 0:
                    raise RuntimeError(f"FAIL {bname}/{v}:\n{p.stderr}")
                h = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
                if base_pdf is None:
                    base_pdf = h
                elif h != base_pdf:
                    raise RuntimeError(f"PDF MISMATCH {bname}/{v}")

            for i in range(runs):
                order = variants if i % 2 == 0 else list(reversed(variants))
                for v in order:
                    pdf = tmp / f"{bname}_{v}.pdf"
                    cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                   "--creation-timestamp", TIMESTAMP, *input_args(knobs), str(runners[v]), str(pdf)]
                    t0 = time.perf_counter()
                    subprocess.run(cmd, check=True, capture_output=True)
                    samples[v].append(round((time.perf_counter() - t0) * 1000.0, 2))

            bmed = statistics.median(samples["baseline"])
            out["cold"][bname] = {}
            for v in variants:
                med = round(statistics.median(samples[v]), 2)
                delta = round((med - bmed) / bmed * 100.0, 2)
                out["cold"][bname][v] = {"median_ms": med, "delta_pct": delta, "samples": samples[v]}
                print(f"    {v:16s}: {med:7.1f} ms ({delta:+5.2f}%)  samples={samples[v]}")

        # Targeted 4b: 2,000x motif factory with realistic 5-op scope
        print("\n=== Targeted 4b: 2,000x motif(scope: 5-op scope.build) Construction ===")
        files = {}
        msamp = {v: [] for v in variants}
        for v in variants:
            f = tmp / f"m4b_{v}.typ"
            f.write_text(
                f'#import "/experiments/006-compiler-micro-opts/variants_refined/{v}/setup.typ": construct-loom\n'
                f'#let loom = construct-loom(<c4b>)\n'
                f'#let s = loom.scope\n'
                f'#let sc = s.build({{ s.get("a"); s.get("b"); s.get("c", "x", into: "cx", default: 0); s.put("p", 1); s.bind("tag", "item") }})\n'
                f'#let pm = loom.motif.plain\n'
                f'#let items = range(2000).map(i => pm(scope: sc, measure: (ctx, _) => (i, i), draw: none, [Item #i]))\n'
                f'Count: #items.len()\n',
                encoding="utf-8",
            )
            files[v] = f
            subprocess.run(pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                    "--creation-timestamp", TIMESTAMP, str(f), str(tmp / f"m4b_{v}.pdf")],
                           check=True, capture_output=True)
        for i in range(5):
            order = variants if i % 2 == 0 else list(reversed(variants))
            for v in order:
                t0 = time.perf_counter()
                subprocess.run(pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                        "--creation-timestamp", TIMESTAMP, str(files[v]), str(tmp / f"m4b_{v}.pdf")],
                               check=True, capture_output=True)
                msamp[v].append(round((time.perf_counter() - t0) * 1000.0, 2))
        bmed = statistics.median(msamp["baseline"])
        for v in variants:
            med = round(statistics.median(msamp[v]), 2)
            delta = round((med - bmed) / bmed * 100.0, 2)
            out["micro_4b"][v] = {"median_ms": med, "delta_pct": delta, "samples": msamp[v]}
            print(f"    {v:16s}: {med:6.2f} ms ({delta:+5.2f}%)  samples={msamp[v]}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    p = EXP_DIR / "ablation_refined.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {p}")


if __name__ == "__main__":
    main()
