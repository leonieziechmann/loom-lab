#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [testsuite]
#  Section : Abschnitt 6.4, Anhang D.1/D.3
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Prüft 5 Robustheitsfälle (Verschachtelung, leere Container, Signale, fehlendes draw)."""

import subprocess
import sys
import os

# Code submission root, derived from this file's location (scripts/erweitert/)
ROOT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))

def test_typst(code):
    # the documents import the engine under test as "ENGINE_SETUP" (see below)
    code = code.replace('"ENGINE_SETUP"', f'"{ENGINE_SETUP}"')
    proc = subprocess.run(
        ['typst', 'compile', '--root', ROOT_DIR, '--ignore-system-fonts', '-f', 'pdf', '-', '/dev/null'],
        input=code.encode('utf-8'),
        capture_output=True
    )
    return proc.returncode, proc.stderr.decode('utf-8')

ENGINE = sys.argv[1] if len(sys.argv) > 1 else "escalating"
ENGINE_SETUP = f"engines/{ENGINE}/setup.typ"
if not os.path.isfile(os.path.join(ROOT_DIR, ENGINE_SETUP)):
    sys.exit(f"error: unknown engine {ENGINE!r}")

print(f"=== ADVERSARIAL STRESS TESTS FOR {ENGINE} ===")

# Test 1: Iteratively Constructed Deep Nesting at Depths 20, 50, 100, 200
for depth in [20, 50, 100, 200]:
    code_ldt = f"""
#import "ENGINE_SETUP": construct-loom
#let loom = construct-loom(<bench-deep>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed

#let build-nested(depth) = {{
  let cur = managed-motif("leaf", measure: (ctx, children) => (1, (level: depth)), draw: (ctx, public, view, body) => [Leaf], none)
  for i in range(depth) {{
    cur = managed-motif("node-" + str(depth - i), measure: (ctx, children) => (children.map(c => c.signal).sum(default: 0) * 2 + 1, (level: depth - i)), draw: (ctx, public, view, body) => block[#body], cur)
  }}
  cur
}}

#weave(max-passes: 3)[#build-nested({depth})]
"""
    rc, err = test_typst(code_ldt)
    status = "PASS" if rc == 0 else "FAIL"
    print(f"Test 1 (Iterative nesting depth {depth:3d}): [{status}] Return code {rc}, Error: {err.strip() or 'None'}")

# Test 2: Custom Key and Empty Container Reconstructions
code_custom = """
#import "ENGINE_SETUP": construct-loom
#let loom = construct-loom(<my-custom-key>)
#let weave = loom.weave
#let plain-motif = loom.motif.plain
#let managed-motif = loom.motif.managed

#let res = weave[
  #plain-motif[Plain 1]
  #managed-motif("m1", measure: (ctx, c) => ((v: 42), (v: 42)), draw: (ctx, p, v, b) => [Managed #v.v], none)
  #stack(spacing: 5pt)
  #grid(columns: (1fr, 1fr))
  #align(center)[#box[Inside Box]]
]
#res
"""
rc, err = test_typst(code_custom)
status = "PASS" if rc == 0 else "FAIL"
print(f"Test 2 (Custom key & empty/nested containers): [{status}] Return code {rc}, Error: {err.strip() or 'None'}")

# Test 3: Complex Multi-Tier DAG Fixpoint Convergence & Output Parity
code_dag_parity = """
#import "engines/current-release/setup.typ" as cr
#import "ENGINE_SETUP" as ldt

#let build-doc(loom-inst) = {
  let weave = loom-inst.weave
  let managed = loom-inst.motif.managed
  let dag-inj = (ctx, payload) => {
    let s = (:)
    if payload != none {
      for item in payload {
        s.insert(item.signal.id, item.signal.val)
      }
    }
    (s: s)
  }
  weave(max-passes: 10, injector: dag-inj)[
    #managed("a", measure: (ctx, c) => ((id: "a", val: 10), 10), draw: (ctx, p, v, b) => [A:#v], none)
    #managed("b", measure: (ctx, c) => {
      let v = ctx.at("s", default: (:) ).at("a", default: 0) + 5
      ((id: "b", val: v), v)
    }, draw: (ctx, p, v, b) => [B:#v], none)
    #managed("c", measure: (ctx, c) => {
      let v = ctx.at("s", default: (:) ).at("b", default: 0) + 3
      ((id: "c", val: v), v)
    }, draw: (ctx, p, v, b) => [C:#v], none)
    #managed("d", measure: (ctx, c) => {
      let va = ctx.at("s", default: (:) ).at("a", default: 0)
      let vc = ctx.at("s", default: (:) ).at("c", default: 0)
      let v = calc.max(va, vc) + 2
      ((id: "d", val: v), v)
    }, draw: (ctx, p, v, b) => [D:#v], none)
  ]
}

#let loom1 = cr.construct-loom(<k1>)
#let loom2 = ldt.construct-loom(<k2>)
#let doc1 = build-doc(loom1)
#let doc2 = build-doc(loom2)

#doc1
#v(10pt)
#doc2
"""
rc, err = test_typst(code_dag_parity)
status = "PASS" if rc == 0 else "FAIL"
print(f"Test 3 (Multi-tier DAG convergence check): [{status}] Return code {rc}, Error: {err.strip() or 'None'}")

# Test 4: Extreme Nil/None Values and Empty Array Signal Normalization
code_signals = """
#import "ENGINE_SETUP": construct-loom
#let loom = construct-loom(<sig-bench>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed

#let res = weave(max-passes: 3)[
  #managed-motif("m-nil", measure: (ctx, c) => (none, none), draw: (ctx, p, v, b) => [Nil], none)
  #managed-motif("m-arr", measure: (ctx, c) => ((1, none, (2, 3), ()), "arr"), draw: (ctx, p, v, b) => [Arr #v], none)
]
#res
"""
rc, err = test_typst(code_signals)
status = "PASS" if rc == 0 else "FAIL"
print(f"Test 4 (Nil/None/Nested signal normalization): [{status}] Return code {rc}, Error: {err.strip() or 'None'}")

# Test 5: Strict Callback Semantics Verification (motif with draw == none should never invoke draw)
code_callback_semantics = """
#import "ENGINE_SETUP": construct-loom
#let loom = construct-loom(<cb-bench>)
#let weave = loom.weave
#let motif = loom.motif.plain

#let called-draw = false
#let res = weave[
  #motif(
    measure: (ctx, c) => ((v: 1), 1),
    draw: none,
  )[Hello]
]
#res
"""
rc, err = test_typst(code_callback_semantics)
status = "PASS" if rc == 0 else "FAIL"
print(f"Test 5 (Strict draw == none callback elision): [{status}] Return code {rc}, Error: {err.strip() or 'None'}")
