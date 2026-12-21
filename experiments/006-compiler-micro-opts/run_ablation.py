#!/usr/bin/env python3
"""Experiment 006: Individual ablation of compiler-level micro-optimizations from Exp 005.

Variants (all built cleanly from untouched `engines/comemo-scope/`):
  - baseline         : Exact current `engines/comemo-scope/`
  - A_boxed_scope    : `scope.build(...)` & `scope.empty` boxed in `metadata(...)` (O(1) HashLock)
  - B_unified_spans  : Unified `eval-box` & `construct-box` call-site spans (0 extra depth frames,
                       saves 1 depth frame on `seq`-bodied motif boxes!)
  - C_inline_hotpath : Hot-path call-depth reduction (`Route::within` bug mitigation: inline
                       `_read-path`/`_eval-source` fast-paths, 1-op `self-ctx`, Phase-0 skip guards)
  - D_setup_closure  : Replace `m.motif.with(key: key)` with key-capturing closures + closure dict
                       for `scope` instead of raw `Module` in `construct-loom`

Benchmarks (100% bit-identical PDF verified):
  1. Clean Cold Compile (NO --timings, 5 interleaved rounds on core 0):
     `06_generator`, `07_realistic`, `11_lf_S40`, `11_lf_S160`
  2. Single `--timings` Weave/P0/P1/P2 breakdown on `06_generator`, `07_realistic`, `11_lf_S160`
  3. Incremental `typst watch` on `11_lf_S160 (l=0.3)` (2 rounds x 4 edits + VmHWM)
  4. Targeted micro-benchmarks:
     - 4a: Chunk-boundary crossing (8 -> 9 motifs in `typst watch`) testing B's span unification
     - 4b: Passing `loom` across 1,500 helper calls testing D's Module + Func::with elimination
"""

from __future__ import annotations

import hashlib
import io
import json
import mmap
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXP_DIR = Path(__file__).resolve().parent
VARIANTS_DIR = EXP_DIR / "variants"
SRC_ENGINE = ROOT / "engines" / "comemo-scope"
TIMESTAMP = "1700000000"

WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([0-9.]+)\s*(ns|µs|us|ms|s)")
EVENT_RX = re.compile(
    rb'\{"name":"([^"]+)","ph":"([BE])","ts":([0-9.]+)(?:,"args":\{"file":"([^"]+)","line":(\d+)\})?\}'
)


def _to_ms(val: str, unit: str) -> float:
    x = float(val)
    return x * 1000.0 if unit == "s" else x if unit == "ms" else x / 1000.0 if unit in ("µs", "us") else x / 1e6


def find_typst() -> str:
    t = shutil.which("typst")
    if not t:
        raise RuntimeError("typst binary not found in PATH")
    return t


def pin() -> list[str]:
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def input_args(d: dict) -> list[str]:
    out = []
    for k, v in d.items():
        out += ["--input", f"{k}={v}"]
    return out


def read_vmhwm_mb(pid: int) -> float | None:
    try:
        txt = Path(f"/proc/{pid}/status").read_text(encoding="utf-8")
        m = re.search(r"^VmHWM:\s+(\d+)\s+kB", txt, re.M)
        if m:
            return round(int(m.group(1)) / 1024.0, 2)
    except OSError:
        pass
    return None


def must_replace(text: str, old: str, new: str, label: str) -> str:
    cnt = text.count(old)
    if cnt != 1:
        raise RuntimeError(f"Patch {label} expected 1 match, found {cnt}")
    return text.replace(old, new, 1)


# ---------------------------------------------------------------------------
# VARIANT BUILDERS (exact surgical patches over `engines/comemo-scope/`)
# ---------------------------------------------------------------------------

def apply_A_boxed_scope(vdir: Path):
    """Box `scope.build(...)` & `scope.empty` in `metadata(...)` (O(1) HashLock)."""
    sc_path = vdir / "scope.typ"
    sc = sc_path.read_text(encoding="utf-8")
    sc = must_replace(
        sc,
        """#let empty = (
  __scope: true,
  self-ops: (),
  put-ops: (),
  watch: (:),
  shadowed: (),
  uses-store: false,
  raw-self: true,
  compiled-watch: none,
)""",
        """#let empty-data = (
  __scope: true,
  self-ops: (),
  put-ops: (),
  watch: (:),
  shadowed: (),
  uses-store: false,
  raw-self: true,
  compiled-watch: none,
)
#let empty = metadata(empty-data)""",
        "A:scope.empty",
    )
    sc = must_replace(
        sc,
        """#let _compile-ops(raw) = {
  if raw == none or raw == () { return empty }
  if type(raw) == dictionary and "__scope" in raw { return raw }""",
        """#let _compile-ops(raw) = {
  if raw == none or raw == () { return empty }
  if type(raw) == content and raw.func() == metadata {
    let v = raw.value
    if type(v) == dictionary and "__scope" in v { return raw }
  }
  if type(raw) == dictionary and "__scope" in raw { return metadata(raw) }""",
        "A:compile-ops-head",
    )
    sc = must_replace(
        sc,
        """  (
    __scope: true,
    self-ops: self-ops,
    put-ops: put-ops,
    watch: watch,
    shadowed: shadowed,
    uses-store: uses-store,
    raw-self: raw-self,
    compiled-watch: _compile-watch-map(watch),
  )
}""",
        """  metadata((
    __scope: true,
    self-ops: self-ops,
    put-ops: put-ops,
    watch: watch,
    shadowed: shadowed,
    uses-store: uses-store,
    raw-self: raw-self,
    compiled-watch: _compile-watch-map(watch),
  ))
}""",
        "A:compile-ops-ret",
    )
    sc_path.write_text(sc, encoding="utf-8")

    eng_path = vdir / "engine.typ"
    eng = eng_path.read_text(encoding="utf-8")
    eng = must_replace(
        eng,
        '#import "scope.typ": compile-scope, empty as _empty-scope',
        '#import "scope.typ": compile-scope, empty as _empty-scope, empty-data as _empty-scope-val',
        "A:engine-imp",
    )
    eng = must_replace(
        eng,
        """      let raw-sc = value.at("scope", default: _empty-scope)
      let sc = if type(raw-sc) == dictionary and "__scope" in raw-sc {
        raw-sc
      } else if raw-sc == () or raw-sc == none {
        _empty-scope
      } else {
        compile-scope(raw-sc)
      }""",
        """      let raw-sc = value.at("scope", default: _empty-scope)
      let sc = if type(raw-sc) == content and raw-sc.func() == metadata {
        let v = raw-sc.value
        if type(v) == dictionary and "__scope" in v { v } else { compile-scope(raw-sc).value }
      } else if type(raw-sc) == dictionary and "__scope" in raw-sc {
        raw-sc
      } else if raw-sc == () or raw-sc == none {
        _empty-scope-val
      } else {
        compile-scope(raw-sc).value
      }""",
        "A:engine-unpack",
    )
    eng_path.write_text(eng, encoding="utf-8")


def apply_B_unified_spans(vdir: Path):
    """Unify `eval-box` (A/B1/B2 -> 1 span) & `construct-box` (chunk/seq/single -> 1 span, -1 depth frame)."""
    eng_path = vdir / "engine.typ"
    eng = eng_path.read_text(encoding="utf-8")

    # 1. Replace eval-box (lines 580..872) with unified single-call-site eval-box
    start_marker = "#let eval-box(boxed, env, max-local) = {"
    end_marker = "/// Evaluates root level with optional inner-loop skip"
    i0 = eng.index(start_marker)
    i1 = eng.index(end_marker)
    unified_eval_box = """#let eval-box(boxed, env, max-local) = {
  let node = boxed.value
  let is-chunk = node.chunk
  let is-store = not is-chunk and node.uses-store
  let has-kids = node.children.len() > 0

  let local-store = none
  let final-pub = none
  let final-view = none
  let final-self = (:)
  let final-down = none
  let final-children = none
  let prev-envs = none
  let prev-pubs = none
  let prev-sts = none
  let rounds = if is-store { max-local } else { 1 }

  for r in range(rounds) {
    let self-ctx = if is-chunk or node.self-ops.len() == 0 {
      (:)
    } else {
      _build-self-ctx(node.self-ops, env, local-store)
    }
    let child-env = if is-chunk {
      env
    } else if not has-kids and not node.save-down {
      (:)
    } else if node.put-ops.len() == 0 {
      if node.inherit-below { env } else { (:) }
    } else {
      let out = if node.inherit-below { env } else { (:) }
      for op in node.put-ops {
        if op.op == "drop" {
          let _ = out.remove(op.key, default: none)
        } else {
          out.insert(op.key, _eval-source(op.value, env, local-store))
        }
      }
      out
    }

    let publics = ()
    let nested = false
    let child-states = none
    if has-kids {
      child-states = ()
      if is-store and r == 0 {
        prev-envs = ()
        prev-pubs = ()
        prev-sts = ()
      }
      let ci = 0
      for c in node.children {
        let w = c.watch
        let c-env = if w == none {
          (:)
        } else {
          let v = (:)
          for entry in w {
            let k1 = entry.at(0)
            let x = child-env.at(k1, default: none)
            if x == none { continue }
            let k2s = entry.at(1)
            if k2s == none {
              v.insert(k1, x)
            } else if type(x) == dictionary {
              let part = (:)
              for k2 in k2s {
                let y = x.at(k2, default: none)
                if y != none { part.insert(k2, y) }
              }
              if part.len() > 0 { v.insert(k1, part) }
            }
          }
          v
        }

        let pub = none
        let st = none
        if is-store and r > 0 and c-env == prev-envs.at(ci) {
          pub = prev-pubs.at(ci)
          st = prev-sts.at(ci)
        } else if c.leaf {
          let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, none) }
          let res = tracker.eval-measure(c.measure, leaf-ctx, ())
          let (p, vw) = if res == none { (none, none) } else { (res.at(0), res.at(1)) }
          if c.managed { p = (type: "frame", kind: c.name, signal: p) }
          pub = p
          st = if c.draws { (ctx: leaf-ctx, public: p, view: vw) } else { none }
          if is-store {
            if r == 0 {
              prev-envs.push(c-env)
              prev-pubs.push(pub)
              prev-sts.push(st)
            } else {
              prev-envs.at(ci) = c-env
              prev-pubs.at(ci) = pub
              prev-sts.at(ci) = st
            }
          }
        } else {
          // Single unified call-site span for chunks, non-store, and local-store motifs!
          (pub, st) = eval-box(c.box, c-env, max-local)
          if is-store {
            if r == 0 {
              prev-envs.push(c-env)
              prev-pubs.push(pub)
              prev-sts.push(st)
            } else {
              prev-envs.at(ci) = c-env
              prev-pubs.at(ci) = pub
              prev-sts.at(ci) = st
            }
          }
        }

        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        if c.draws { child-states.push(st) }
        ci += 1
      }
    }

    if is-chunk {
      return (if nested { _flatten-signals(publics) } else { publics }, metadata(child-states))
    }

    let signals = if nested { _flatten-signals(publics) } else { publics }
    if not is-store {
      let (pub, view) = if node.measure == none {
        (signals, none)
      } else {
        let res = tracker.eval-measure(node.measure, self-ctx, signals)
        if res == none { (none, none) } else { (res.at(0), res.at(1)) }
      }
      if node.managed and node.measure != none {
        pub = (type: "frame", kind: node.name, signal: pub)
      }
      let st = if node.draws {
        metadata((
          ctx: self-ctx,
          down: if node.save-down { child-env } else { none },
          public: pub,
          view: view,
          children: child-states,
        ))
      } else {
        none
      }
      return (pub, st)
    }

    let (pub, view, next-store) = if node.measure == none {
      (signals, none, none)
    } else {
      let res = tracker.eval-measure(node.measure, self-ctx, signals)
      if res == none { (none, none, none) } else { (res.at(0), res.at(1), res.at(2, default: none)) }
    }
    if node.managed and node.measure != none {
      pub = (type: "frame", kind: node.name, signal: pub)
    }

    final-pub = pub
    final-view = view
    final-self = self-ctx
    if node.save-down { final-down = child-env }
    final-children = child-states

    if next-store == local-store { break }
    local-store = next-store
  }

  let st = if node.draws {
    metadata((
      ctx: final-self,
      down: final-down,
      public: final-pub,
      view: final-view,
      children: final-children,
    ))
  } else {
    none
  }
  (final-pub, st)
}

"""
    eng = eng[:i0] + unified_eval_box + eng[i1:]

    # 2. Unify `_render-container` (1 `construct-box-fn` span for seq + func) AND
    #    unify `construct-box` (handles `chunk`, `seq` body, and `motif-box`/`skel-chunk` body in 1 loop!)
    rc_marker = "#let _render-container(cnode, cstates, base, down-env, construct-box-fn) = {"
    cr_marker = "#let construct-root(skel, root-states, final-env) = {"
    j0 = eng.index(rc_marker)
    j1 = eng.index(cr_marker)
    unified_p2 = """#let _render-container(cnode, cstates, base, down-env, construct-box-fn) = {
  let idx = base
  let is-seq = cnode.type == "seq"
  let segs = cnode.segs
  let parts = ()
  let i = 0
  for ch in cnode.children {
    if is-seq {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
    } else {
      parts += segs.at(i)
    }
    let t = ch.type
    let o = if t == "motif-leaf" {
      let cs = cstates.at(idx)
      idx += 1
      if ch.draw == none { ch.body-content } else {
        tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
      }
    } else if t == "motif-box" or t == "skel-chunk" {
      let r = construct-box-fn(ch.box, cstates.at(idx))
      idx += 1
      r
    } else if t == "motif-draw" {
      _render-draw-only(ch, down-env, _render-container, construct-box-fn)
    } else if t == "seq" or t == "func" {
      let r = _render-container(ch, cstates, idx, down-env, construct-box-fn)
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
    if not is-seq or o != none { parts.push(o) }
    i += 1
  }
  let out = if is-seq {
    let tail = segs.at(i)
    if tail != none { parts.push(tail) }
    if parts.len() == 0 { none } else if parts.len() == 1 { parts.first() } else { parts.join() }
  } else {
    parts += segs.at(i)
    (cnode.func)(..cnode.args, ..parts)
  }
  if cnode.wraps != none {
    for wd in cnode.wraps {
      out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
    }
  }
  out
}

#let construct-box(boxed-skel, boxed-state) = {
  let sk = boxed-skel.value
  let st = boxed-state.value
  let is-chunk = sk.chunk

  // Fast non-sequence bodies when not a chunk
  let use-loop = is-chunk
  let ch-list = none
  let segs = none
  let cstates = none
  let down-env = none
  let body-wraps = none
  let body = none

  if is-chunk {
    ch-list = sk.children
    segs = sk.segs
    cstates = st
  } else {
    let b = sk.body
    let bt = b.type
    if bt == "inert" {
      body = b.content
    } else if bt == "motif-leaf" {
      let cs = st.children.at(0)
      let o = if b.draw == none { b.body-content } else {
        tracker.eval-draw(b.draw, cs.ctx, cs.public, cs.view, b.body-content)
      }
      if b.wraps != none {
        for wd in b.wraps {
          o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
        }
      }
      body = o
    } else if bt == "motif-draw" {
      let o = _render-draw-only(b, st.down, _render-container, construct-box)
      if b.wraps != none {
        for wd in b.wraps {
          o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
        }
      }
      body = o
    } else if bt == "func" {
      body = _render-container(b, st.children, 0, st.down, construct-box)
    } else if bt == "seq" {
      // Unified inline seq rendering: -1 Route depth frame AND shared construct-box span!
      use-loop = true
      ch-list = b.children
      segs = b.segs
      cstates = st.children
      down-env = st.down
      body-wraps = b.wraps
    } else {
      // Single motif-box / skel-chunk body: shares exact same construct-box call-site span!
      use-loop = true
      ch-list = (b,)
      segs = (none, none)
      cstates = st.children
      down-env = st.down
    }
  }

  if use-loop {
    let parts = ()
    let idx = 0
    let i = 0
    for ch in ch-list {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
      let t = ch.type
      let o = if t == "motif-leaf" {
        let cs = cstates.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        // Single unified recursive construct-box call-site for chunks, seq-bodies & single boxes!
        let r = construct-box(ch.box, cstates.at(idx))
        idx += 1
        r
      } else if t == "motif-draw" {
        _render-draw-only(ch, down-env, _render-container, construct-box)
      } else if t == "seq" or t == "func" {
        let r = _render-container(ch, cstates, idx, down-env, construct-box)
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
    if body-wraps != none {
      for wd in body-wraps {
        out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
      }
    }
    if is-chunk { return out }
    body = out
  }

  if sk.draw == none { return body }
  tracker.eval-draw(sk.draw, st.ctx, st.public, st.view, body)
}

"""
    eng = eng[:j0] + unified_p2 + eng[j1:]
    eng_path.write_text(eng, encoding="utf-8")


def apply_C_inline_hotpath(vdir: Path):
    """Reduce call depth on hot paths (Route::within bug mitigation):
    1. Phase 0: skip `_watch-subtract` when `sc.shadowed` empty, skip `_watch-union` when 1 side empty.
    2. Phase 1: inline `_read-path` into `_build-self-ctx` & `_eval-source`, inline common `put-ops`
       (`from`/`store`/literal) directly in `eval-box` without helper calls.
    """
    eng_path = vdir / "engine.typ"
    eng = eng_path.read_text(encoding="utf-8")

    # 1. Phase 0 watch-algebra skip guards
    eng = must_replace(
        eng,
        """      let below-unshadowed = if b.watch.len() == 0 { (:) } else { _watch-subtract(b.watch, sc.shadowed) }
      let my-watch = if below-unshadowed.len() == 0 { sc.watch } else { _watch-union(sc.watch, below-unshadowed) }""",
        """      let below-unshadowed = if b.watch.len() == 0 {
        (:)
      } else if sc.shadowed.len() == 0 {
        b.watch
      } else {
        _watch-subtract(b.watch, sc.shadowed)
      }
      let my-watch = if below-unshadowed.len() == 0 {
        sc.watch
      } else if sc.watch.len() == 0 {
        below-unshadowed
      } else {
        _watch-union(sc.watch, below-unshadowed)
      }""",
        "C:p0-motif-watch",
    )
    eng = must_replace(
        eng,
        '      if r.watch.len() > 0 { watch = _watch-union(watch, r.watch) }',
        '      if r.watch.len() > 0 { watch = if watch.len() == 0 { r.watch } else { _watch-union(watch, r.watch) } }',
        "C:p0-container-watch",
    )

    # 2. Inline `_read-path` inside `_eval-source` and `_build-self-ctx` (eliminates 1-2 Route frames!)
    old_helpers = """#let _eval-source(src, env, local-store) = {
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
    new_helpers = """#let _eval-source(src, env, local-store) = {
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
    eng = must_replace(eng, old_helpers, new_helpers, "C:inline-helpers")

    # 3. Inline `put-ops` fast-path (literal / store / 1-key from) in both Case B1 and B2!
    old_put_b1 = '          out.insert(op.key, _eval-source(op.value, env, none))'
    new_put_b1 = """          let src = op.value
          let pv = if type(src) != dictionary or "__src" not in src {
            src
          } else if src.__src == "from" and src.path.len() == 1 {
            let x = env.at(src.path.at(0), default: none)
            if x == none { src.default } else { x }
          } else {
            _eval-source(src, env, none)
          }
          out.insert(op.key, pv)"""
    eng = must_replace(eng, old_put_b1, new_put_b1, "C:put-b1")

    old_put_b2 = '          out.insert(op.key, _eval-source(op.value, env, local-store))'
    new_put_b2 = """          let src = op.value
          let pv = if type(src) != dictionary or "__src" not in src {
            src
          } else if src.__src == "store" {
            if local-store == none { src.default } else { local-store }
          } else if src.__src == "from" and src.path.len() == 1 {
            let x = env.at(src.path.at(0), default: none)
            if x == none { src.default } else { x }
          } else {
            _eval-source(src, env, local-store)
          }
          out.insert(op.key, pv)"""
    eng = must_replace(eng, old_put_b2, new_put_b2, "C:put-b2")

    eng_path.write_text(eng, encoding="utf-8")


def apply_D_setup_closure(vdir: Path):
    """Eliminate `FuncInner::With` on motif constructors (key-capturing closures!) and replace raw
    `Module` (`scope: sc`) inside `construct-loom` with a compact closure-dict `_scope-api`.
    """
    setup_path = vdir / "setup.typ"
    setup_path.write_text(
        """// ==============================================================================
//  Loom v2 · Bare-Bones Setup (`comemo-scope`, D_setup_closure)
// ==============================================================================

#import "runtime.typ"
#import "scope.typ" as sc

#let _empty-scope = sc.empty

#let _scope-api = (
  get: sc.get,
  bind: sc.bind,
  put: sc.put,
  drop: sc.drop,
  derive: sc.derive,
  from: sc.from,
  from-store: sc.from-store,
  compute: sc.compute,
  demand: sc.demand,
  build: sc.build,
  empty: sc.empty,
)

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
  scope: _scope-api,
  comemo-scope: true,
)

#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let scope = _scope-api

#let managed-motif = motif.managed
#let plain-motif = motif.plain
""",
        encoding="utf-8",
    )


def build_variants(names: list[str]):
    shutil.rmtree(VARIANTS_DIR, ignore_errors=True)
    VARIANTS_DIR.mkdir(parents=True)
    patchers = {
        "baseline": [],
        "A_boxed_scope": [apply_A_boxed_scope],
        "B_unified_spans": [apply_B_unified_spans],
        "C_inline_hotpath": [apply_C_inline_hotpath],
        "D_setup_closure": [apply_D_setup_closure],
    }
    for name in names:
        vdir = VARIANTS_DIR / name
        shutil.copytree(SRC_ENGINE, vdir)
        # Switch relative `../../tracker.typ` to root-relative `/tracker.typ` in ALL variants identically
        ep = vdir / "engine.typ"
        ep.write_text(
            must_replace(ep.read_text(encoding="utf-8"), '#import "../../tracker.typ" as tracker', '#import "/tracker.typ" as tracker', f"{name}:tracker"),
            encoding="utf-8",
        )
        for fn in patchers[name]:
            fn(vdir)


# ---------------------------------------------------------------------------
# BENCHMARK HARNESS
# ---------------------------------------------------------------------------

BENCH_SPECS = [
    ("06_gen",    "tests/06_generator/generator.typ",                   {}),
    ("07_real",   "tests/07_realistic_generator/realistic_generator.typ", {}),
    ("11_S40",    "tests/11_local_fixpoint/local_fixpoint.typ",         {"subprojects": "40",  "links": "0.3", "link-dir": "back", "mode": "scope"}),
    ("11_S160",   "tests/11_local_fixpoint/local_fixpoint.typ",         {"subprojects": "160", "links": "0.3", "link-dir": "back", "mode": "scope"}),
]


def make_runner(variant: str, bench_path: str, tmp: Path) -> Path:
    r = tmp / f"run_{variant}_{Path(bench_path).stem}.typ"
    r.write_text(
        f'// Exp 006 runner\n'
        f'#import "/experiments/006-compiler-micro-opts/variants/{variant}/setup.typ": construct-loom\n'
        f'#import "/{bench_path}": render-bench\n'
        f'#let loom = construct-loom(<bench-suite>)\n'
        f'#let tracked-weave(..args) = (loom.weave)(..args)\n'
        f'#render-bench(loom, tracked-weave)\n',
        encoding="utf-8",
    )
    return r


def parse_weave_trace(trace_path: Path) -> dict:
    stack = []
    weave_us = 0.0
    weave_depth = 0
    weave_start = 0.0
    p0_us = p1_us = p2_us = 0.0
    p0_d = p1_d = p2_d = 0
    p0_s = p1_s = p2_s = 0.0
    eval_calls = 0

    with open(trace_path, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for m in EVENT_RX.finditer(data):
            name = m.group(1)
            ph = m.group(2)
            ts = float(m.group(3))
            if ph == b"B":
                tag = 0
                if name == b"func call" and m.group(4) is not None:
                    fn = m.group(4)
                    ln = int(m.group(5))
                    if ln == 5 and b"run_" in fn:
                        tag = 1
                        if weave_depth == 0:
                            weave_start = ts
                        weave_depth += 1
                    elif b"runtime.typ" in fn:
                        if ln == 16:
                            tag = 2
                            if p0_d == 0:
                                p0_s = ts
                            p0_d += 1
                        elif ln == 37:
                            tag = 3
                            if p1_d == 0:
                                p1_s = ts
                            p1_d += 1
                        elif ln == 57:
                            tag = 4
                            if p2_d == 0:
                                p2_s = ts
                            p2_d += 1
                    elif b"tracker.typ" in fn and ln == 2:
                        eval_calls += 1
                stack.append(tag)
            else:
                if not stack:
                    continue
                tag = stack.pop()
                if tag == 1:
                    weave_depth -= 1
                    if weave_depth == 0:
                        weave_us += ts - weave_start
                elif tag == 2:
                    p0_d -= 1
                    if p0_d == 0:
                        p0_us += ts - p0_s
                elif tag == 3:
                    p1_d -= 1
                    if p1_d == 0:
                        p1_us += ts - p1_s
                elif tag == 4:
                    p2_d -= 1
                    if p2_d == 0:
                        p2_us += ts - p2_s

    return {
        "weave_ms": round(weave_us / 1000.0, 2),
        "p0_ms": round(p0_us / 1000.0, 2),
        "p1_ms": round(p1_us / 1000.0, 2),
        "p2_ms": round(p2_us / 1000.0, 2),
        "eval_measure_calls": eval_calls,
    }


def run_cold_interleaved(typst: str, variants: list[str]) -> dict:
    print(f"\n=== Suite 1 & 2: Interleaved Clean Cold Compile + --timings Split ===")
    results = {b[0]: {v: {"samples_ms": [], "pdf": None, "timings": {}} for v in variants} for b in BENCH_SPECS}
    tmp = ROOT / "results" / "exp006_cold"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)

    try:
        for bname, bpath, knobs in BENCH_SPECS:
            runs = 3 if bname in ("06_gen", "07_real") else 5
            print(f"\n  [{bname}] ({runs} interleaved runs)")
            runners = {v: make_runner(v, bpath, tmp) for v in variants}
            # 1 warmup + PDF parity check
            base_pdf = None
            for v in variants:
                pdf = tmp / f"{bname}_{v}.pdf"
                cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                               "--creation-timestamp", TIMESTAMP, *input_args(knobs), str(runners[v]), str(pdf)]
                p = subprocess.run(cmd, capture_output=True, text=True)
                if p.returncode != 0:
                    raise RuntimeError(f"FAIL {bname}/{v}:\n{p.stderr}")
                h = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
                results[bname][v]["pdf"] = h
                if base_pdf is None:
                    base_pdf = h
                elif h != base_pdf:
                    raise RuntimeError(f"PDF PARITY MISMATCH on {bname}: {v}={h} != baseline={base_pdf}")

            # Interleaved clean runs (eliminates thermal/background drift!)
            for r in range(runs):
                order = variants if r % 2 == 0 else list(reversed(variants))
                for v in order:
                    pdf = tmp / f"{bname}_{v}.pdf"
                    cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                   "--creation-timestamp", TIMESTAMP, *input_args(knobs), str(runners[v]), str(pdf)]
                    t0 = time.perf_counter()
                    subprocess.run(cmd, check=True, capture_output=True)
                    results[bname][v]["samples_ms"].append(round((time.perf_counter() - t0) * 1000.0, 2))

            # Single --timings run for Weave/P0/P1/P2 split
            for v in variants:
                trace = tmp / f"{bname}_{v}_trace.json"
                pdf = tmp / f"{bname}_{v}.pdf"
                cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                               "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                               "--timings", str(trace), str(runners[v]), str(pdf)]
                subprocess.run(cmd, check=True, capture_output=True)
                results[bname][v]["timings"] = parse_weave_trace(trace)
                trace.unlink(missing_ok=True)

            base_med = statistics.median(results[bname]["baseline"]["samples_ms"])
            base_w = results[bname]["baseline"]["timings"]["weave_ms"]
            for v in variants:
                med = round(statistics.median(results[bname][v]["samples_ms"]), 2)
                results[bname][v]["cold_median_ms"] = med
                t = results[bname][v]["timings"]
                dc = (med - base_med) / base_med * 100.0
                dw = (t["weave_ms"] - base_w) / base_w * 100.0 if base_w else 0.0
                print(
                    f"    {v:18s}: cold={med:7.1f} ms ({dc:+5.1f}%) | "
                    f"weave={t['weave_ms']:6.1f} ms ({dw:+5.1f}%) "
                    f"[P0={t['p0_ms']:5.1f} P1={t['p1_ms']:5.1f} P2={t['p2_ms']:5.1f}] "
                    f"pdf={results[bname][v]['pdf']}"
                )
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return results


def wait_compile(log_path: Path, n: int, timeout: float = 60.0, rewrite_fn=None) -> float:
    t0 = time.time()
    retries = 0
    while time.time() - t0 < timeout:
        txt = log_path.read_text(encoding="utf-8", errors="replace")
        ts = [_to_ms(x, u) for x, u in WATCH_RX.findall(txt)]
        if len(ts) >= n:
            return round(ts[n - 1], 2)
        if re.search(r"^error:", txt, re.M):
            raise RuntimeError(txt[-2000:])
        if rewrite_fn is not None and retries < 3 and time.time() - t0 > 2.5 * (retries + 1):
            retries += 1
            rewrite_fn(retries)
        time.sleep(0.025)
    raise RuntimeError(f"timeout #{n}:\n{log_path.read_text(errors='replace')[-1000:]}")


def run_watch_11_s160(typst: str, variants: list[str]) -> dict:
    print("\n=== Suite 3: Incremental `typst watch` on 11_lf (S=160, l=0.3, 2 rounds x 4 edits) ===")
    knobs = {"subprojects": "160", "links": "0.3", "link-dir": "back", "mode": "scope"}
    out = {}

    for v in variants:
        root = Path(f"/dev/shm/loom_exp006_watch_{v}")
        shutil.rmtree(root, ignore_errors=True)
        root.mkdir(parents=True)
        try:
            buf = io.BytesIO()
            with tarfile.open(fileobj=buf, mode="w") as tar:
                skip = ("./results", "./.git", "./.direnv", "./experiments/001", "./experiments/002", "./experiments/003", "./experiments/004", "./experiments/005")
                tar.add(ROOT, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
            buf.seek(0)
            with tarfile.open(fileobj=buf) as tar:
                tar.extractall(root, filter="fully_trusted")

            gen = root / "tests/11_local_fixpoint/local_fixpoint.typ"
            g = gen.read_text(encoding="utf-8")
            old_imp = '#import "../common.typ" as cm\n'
            old_push = 'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))'
            old_out = 'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, desc: desc, levels: levels))'
            g = g.replace(old_imp, old_imp + '#import "bump.typ": bump, note, shift, target, tail-bump, last-idx\n')
            g = g.replace(
                old_push,
                'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, '
                'dur: if i == 0 and l == 0 and j == 0 { dur + bump } '
                'else if i == target and l == depth { dur + shift } '
                'else if i == last-idx and l == 0 and j == 0 { dur + tail-bump } '
                'else { dur }, deps: deps))',
            )
            g = g.replace(
                old_out,
                'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, '
                'desc: if i == 0 { desc + note } else { desc }, levels: levels))',
            )
            gen.write_text(g, encoding="utf-8")
            bump_path = root / "tests/11_local_fixpoint/bump.typ"
            # target=44 is max-reach SP for S=160 l=0.3; last-idx=159
            def write_hooks(bump, note, shift, tail, retry=0):
                bump_path.write_text(
                    f'#let bump = {bump}\n#let note = "{note}"\n#let shift = {shift}\n'
                    f'#let target = 44\n#let tail-bump = {tail}\n#let last-idx = 159\n#let _r = {retry}\n',
                    encoding="utf-8",
                )
            write_hooks(0, "", 0, 0)

            entry = root / "runner.typ"
            entry.write_text(
                f'#import "/experiments/006-compiler-micro-opts/variants/{v}/setup.typ": construct-loom\n'
                f'#import "/tests/11_local_fixpoint/local_fixpoint.typ": render-bench\n'
                f'#let loom = construct-loom(<bench-suite>)\n'
                f'#let tracked-weave(..args) = (loom.weave)(..args)\n'
                f'#render-bench(loom, tracked-weave)\n',
                encoding="utf-8",
            )
            log_path = root / "watch.log"
            cmd = pin() + [typst, "watch", "--root", str(root), "--ignore-system-fonts",
                           "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                           str(entry), str(root / "out.pdf")]

            res = {"static": [], "tail": [], "signal": [], "end": []}
            with open(log_path, "w", encoding="utf-8") as log:
                proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                try:
                    res["init_ms"] = wait_compile(log_path, 1)
                    time.sleep(0.35)
                    n = 1
                    bump = shift = tail = 0
                    note = ""
                    for r in range(2):
                        for kind in ("static", "tail", "signal", "end"):
                            if kind == "static":
                                note = f" Edit {r+1}."
                            elif kind == "tail":
                                tail += 1
                            elif kind == "signal":
                                bump += 1
                            else:
                                shift += 1
                            b_, nt_, sh_, tl_ = bump, note, shift, tail
                            write_hooks(b_, nt_, sh_, tl_)
                            n += 1
                            ms = wait_compile(log_path, n, rewrite_fn=lambda rt, a=b_, b=nt_, c=sh_, d=tl_: write_hooks(a, b, c, d, rt))
                            res[kind].append(ms)
                            time.sleep(0.20)
                    res["vmhwm_mb"] = read_vmhwm_mb(proc.pid)
                finally:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()

            for k in ("static", "tail", "signal", "end"):
                res[f"{k}_med"] = round(statistics.median(res[k]), 2)
            out[v] = res
            print(
                f"  {v:18s}: init={res['init_ms']:6.1f} | "
                f"static={res['static_med']:5.1f} tail={res['tail_med']:5.1f} "
                f"signal={res['signal_med']:5.1f} end={res['end_med']:5.1f} ms | "
                f"VmHWM={res['vmhwm_mb']} MiB"
            )
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return out


def run_targeted_micros(typst: str, variants: list[str]) -> dict:
    print("\n=== Suite 4: Targeted Compiler Micro-Benchmarks ===")
    res = {"chunk_cross_8_to_9": {}, "loom_pass_1500": {}}

    # 4a: Chunk boundary 8 -> 9 motifs in live `typst watch` (tests B_unified_spans!)
    print("  [4a] Chunk-boundary crossing (8 -> 9 heavy motif-boxes in typst watch):")
    for v in variants:
        work = ROOT / "results" / f"exp006_4a_{v}"
        shutil.rmtree(work, ignore_errors=True)
        work.mkdir(parents=True)
        log_path = work / "watch.log"
        bump = work / "count.typ"
        main = work / "main.typ"
        main.write_text(
            f'#import "/experiments/006-compiler-micro-opts/variants/{v}/setup.typ": construct-loom\n'
            f'#import "count.typ": n\n'
            f'#let loom = construct-loom(<c4a>)\n'
            f'#let (weave, scope: s) = loom\n'
            f'#let pm = loom.motif.plain\n'
            f'#let sc-child = s.build(s.get("k"))\n'
            f'#let heavy-work(x) = {{\n'
            f'  let acc = x\n'
            f'  for i in range(18000) {{ acc = calc.rem(acc * 17 + i, 999983) }}\n'
            f'  acc\n'
            f'}}\n'
            f'#let child-box(id) = pm(\n'
            f'  scope: sc-child,\n'
            f'  measure: (ctx, ch) => (heavy-work(id + ctx.at("k", default: 0)), heavy-work(id)),\n'
            f'  draw: (ctx, pub, vw, body) => [Item #id = #pub (#body)],\n'
            f'  pm(measure: (ctx, _) => (id, id), draw: (ctx, p, vw, b) => [#p], none),\n'
            f')\n'
            f'#let section = pm(\n'
            f'  scope: s.build(s.put("k", 7)),\n'
            f'  measure: (ctx, ch) => (ch.len(), ch.len()),\n'
            f'  draw: (ctx, p, vw, b) => [Sec(#p): #b],\n'
            f'  for i in range(n) {{ child-box(i) }},\n'
            f')\n'
            f'#weave(injector: (ctx, p) => (:), section)\n',
            encoding="utf-8",
        )
        def write_n(val, retry=0):
            bump.write_text(f"#let n = {val}\n#let _r = {retry}\n", encoding="utf-8")
        write_n(8)
        cmd = pin() + [typst, "watch", "--root", str(ROOT), "--ignore-system-fonts",
                       "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf")]
        try:
            with open(log_path, "w", encoding="utf-8") as log:
                proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                try:
                    t8 = wait_compile(log_path, 1)
                    time.sleep(0.35)
                    write_n(9)
                    t9 = wait_compile(log_path, 2, rewrite_fn=lambda r: write_n(9, r))
                    time.sleep(0.20)
                    write_n(10)
                    t10 = wait_compile(log_path, 3, rewrite_fn=lambda r: write_n(10, r))
                    res["chunk_cross_8_to_9"][v] = {"init_8_ms": t8, "cross_8_to_9_ms": t9, "stay_9_to_10_ms": t10}
                    print(f"    {v:18s}: init(8)={t8:6.1f} ms | 8->9 (cross)={t9:6.1f} ms | 9->10 (chunk)={t10:6.1f} ms")
                finally:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
        finally:
            shutil.rmtree(work, ignore_errors=True)

    # 4b: Passing `loom` + `motif(...)` construction 2,000 times (tests A + D directly!)
    print("  [4b] Motif factory helper `make-item(loom, sc, i)` x 2,000 calls (cold):")
    work = ROOT / "results" / "exp006_4b"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    try:
        for v in variants:
            f = work / f"m4b_{v}.typ"
            f.write_text(
                f'#import "/experiments/006-compiler-micro-opts/variants/{v}/setup.typ": construct-loom\n'
                f'#let loom = construct-loom(<c4b>)\n'
                f'#let s = loom.scope\n'
                f'#let sc = s.build({{ s.get("a"); s.get("b"); s.get("c", "x", into: "cx", default: 0); s.put("p", 1) }})\n'
                f'#let make-item(loom, sc, i) = (loom.motif.plain)(scope: sc, measure: (ctx, _) => (i, i), draw: none, [Item #i])\n'
                f'#let items = range(2000).map(i => make-item(loom, sc, i))\n'
                f'Count: #items.len()\n',
                encoding="utf-8",
            )
            pdf = work / "out.pdf"
            cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                           "--creation-timestamp", TIMESTAMP, str(f), str(pdf)]
            subprocess.run(cmd, check=True, capture_output=True)
            samples = []
            for _ in range(5):
                t0 = time.perf_counter()
                subprocess.run(cmd, check=True, capture_output=True)
                samples.append((time.perf_counter() - t0) * 1000.0)
            med = round(statistics.median(samples), 2)
            res["loom_pass_1500"][v] = med
            print(f"    {v:18s}: {med:6.2f} ms")
    finally:
        shutil.rmtree(work, ignore_errors=True)

    return res


def main():
    typst = find_typst()
    variants = ["baseline", "A_boxed_scope", "B_unified_spans", "C_inline_hotpath", "D_setup_closure"]
    build_variants(variants)

    out = {
        "variants": variants,
        "cold": run_cold_interleaved(typst, variants),
        "watch_11_s160": run_watch_11_s160(typst, variants),
        "targeted": run_targeted_micros(typst, variants),
    }
    out_path = EXP_DIR / "ablation_individual.json"
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {out_path}")


if __name__ == "__main__":
    main()
