#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [testsuite]
#  Section : Abschnitt 6.4, Anhang D.1/D.3
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Prüft 5 Layout-Grenzfälle auf PDF-Parität gegen current-release."""

import subprocess
import hashlib
import sys
import os

# Code submission root, derived from this file's location (scripts/erweitert/)
ROOT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))

def run_typst(code):
    proc = subprocess.run(
        # fixed creation date: otherwise two compiles in different seconds differ
        ['typst', 'compile', '--root', ROOT_DIR, '--ignore-system-fonts', '--creation-timestamp', '1700000000', '-f', 'pdf', '-', '-'],
        input=code.encode('utf-8'),
        capture_output=True
    )
    return proc.returncode, proc.stdout, proc.stderr.decode('utf-8')

ENGINE = sys.argv[1] if len(sys.argv) > 1 else "escalating"
if not os.path.isfile(os.path.join(ROOT_DIR, "engines", ENGINE, "setup.typ")):
    sys.exit(f"error: unknown engine {ENGINE!r}")

def check_parity(name, code_builder):
    code_cr = code_builder("engines/current-release/setup.typ")
    code_ldt = code_builder(f"engines/{ENGINE}/setup.typ")
    
    rc1, pdf1, err1 = run_typst(code_cr)
    if rc1 != 0:
        print(f"[{name}] CR ERROR: {err1.strip()}")
        return False
        
    rc2, pdf2, err2 = run_typst(code_ldt)
    if rc2 != 0:
        print(f"[{name}] {ENGINE} ERROR: {err2.strip()}")
        return False
        
    h1 = hashlib.sha256(pdf1).hexdigest()
    h2 = hashlib.sha256(pdf2).hexdigest()
    
    is_match = (h1 == h2)
    status = "IDENTICAL 🟢" if is_match else f"DIFF 🔴 ({h1[:8]} vs {h2[:8]})"
    print(f"[{name}] Parity: {status} (CR len: {len(pdf1)}, {ENGINE} len: {len(pdf2)})")
    return is_match

print("==========================================================================")
print("             TIER 5 ADVERSARIAL STRESS TEST & PARITY SUITE                ")
print("==========================================================================")

all_passed = True

# -----------------------------------------------------------------------------
# Test 1: Heavy Nested Tables with Functional Fills, Strokes, and Motifs in Cells
# -----------------------------------------------------------------------------
def test1_builder(engine_import):
    return f"""
#import "{engine_import}": construct-loom
#let loom = construct-loom(<bench-tier5-t1>)
#let weave = loom.weave
#let managed = loom.motif.managed
#let data = loom.motif.data

#let inj = (ctx, payload) => {{
  let totals = (:)
  if payload != none {{
    for p in payload {{
      if "metric" in p.signal {{
        totals.insert(p.signal.name, p.signal.metric)
      }}
    }}
  }}
  (totals: totals)
}}

#set page(width: auto, height: auto, margin: 15pt)

#weave(max-passes: 4, injector: inj)[
  #table(
    columns: (120pt, 1fr),
    fill: (x, y) => if y == 0 {{ rgb(240, 240, 245) }} else if calc.even(y) {{ rgb(250, 250, 250) }} else {{ white }},
    stroke: 0.5pt + luma(180),
    [Outer Header A], [Outer Header B],
    [
      #table(
        columns: (60pt, 60pt),
        stroke: 0.3pt + blue,
        [Inner 1], [Inner 2],
        [
          #managed("m-inner1", measure: (ctx, c) => ((name: "m1", metric: 42.5), 42.5), draw: (ctx, p, v, b) => [*#v*], none)
        ],
        [
          #managed("m-inner2", measure: (ctx, c) => {{
            let m1 = ctx.at("totals", default: (:) ).at("m1", default: 10.0)
            let v = m1 * 1.5
            ((name: "m2", metric: v), v)
          }}, draw: (ctx, p, v, b) => [V: #calc.round(v, digits: 1)], none)
        ]
      )
    ],
    [
      #grid(
        columns: (1fr, 1fr),
        gutter: 5pt,
        [Cell Grid Left],
        [
          #managed("m-grid", measure: (ctx, c) => {{
            let m2 = ctx.at("totals", default: (:) ).at("m2", default: 0.0)
            ((name: "m3", metric: m2 + 10.0), m2 + 10.0)
          }}, draw: (ctx, p, v, b) => [Result: #v], none)
        ]
      )
    ]
  )
]
"""

all_passed &= check_parity("Test 1: Nested Tables & Grids with Motifs", test1_builder)

# -----------------------------------------------------------------------------
# Test 2: Rotated Containers, Placed Overlays, and Progress Bars
# -----------------------------------------------------------------------------
def test2_builder(engine_import):
    return f"""
#import "{engine_import}": construct-loom
#let loom = construct-loom(<bench-tier5-t2>)
#let weave = loom.weave
#let managed = loom.motif.managed

#set page(width: auto, height: auto, margin: 15pt)

#weave(max-passes: 3)[
  #block(stroke: 1pt + black, inset: 10pt, radius: 4pt)[
    #rotate(-90deg)[
      #box(fill: rgb(30, 60, 90), inset: 5pt)[
        #text(white, weight: "bold")[ROTATED BADGE]
      ]
    ]
    #v(5pt)
    #place(top + right)[
      #box(stroke: 0.5pt + red, inset: 3pt)[
        #managed("m-placed", measure: (ctx, c) => (0.85, 0.85), draw: (ctx, p, v, b) => [Util: #(v * 100)%], none)
      ]
    ]
    #rect(width: 100%, height: 8pt, fill: luma(220), radius: 2pt)[
      #place(top + left)[
        #managed("m-bar", measure: (ctx, c) => (0.75, 0.75), draw: (ctx, p, v, b) => rect(
          width: v * 100%,
          height: 8pt,
          fill: rgb(50, 150, 250),
          radius: 2pt
        ), none)
      ]
    ]
  ]
]
"""

all_passed &= check_parity("Test 2: Rotated, Placed & Progress Bar Wrappers", test2_builder)

# -----------------------------------------------------------------------------
# Test 3: Observer Callbacks Validation During Visual Draw Pass
# -----------------------------------------------------------------------------
def test3_builder(engine_import):
    return f"""
#import "{engine_import}": construct-loom
#let loom = construct-loom(<bench-tier5-t3>)
#let weave = loom.weave
#let managed = loom.motif.managed
#let plain = loom.motif.plain

#set page(width: auto, height: auto, margin: 15pt)

#let obs1 = [
  #plain[Observer 1 Static Title]
  #managed("obs-m1", measure: (ctx, c) => (ctx.at("iter-data", default: "none"), ctx.at("iter-data", default: "none")), draw: (ctx, p, v, b) => [Obs1 Value: #v], none)
]

#let obs2 = [
  #block(stroke: 0.5pt + green, inset: 4pt)[
    #managed("obs-m2", measure: (ctx, c) => (999, 999), draw: (ctx, p, v, b) => [Obs2 Stat: #v], none)
  ]
]

#let inj = (ctx, payload) => (iter-data: "converged-payload-42")

#let res = weave(
  max-passes: 3,
  injector: inj,
  observer: (obs1, obs2),
)[
  #managed("main-m", measure: (ctx, c) => (100, 100), draw: (ctx, p, v, b) => [Main Body Value: #v], none)
]

#res.director
#v(10pt)
#res.observer.at(0)
#v(5pt)
#res.observer.at(1)
"""

all_passed &= check_parity("Test 3: Multi-Observer Callbacks with Motifs & Draw Pass Context", test3_builder)

# -----------------------------------------------------------------------------
# Test 4: Procedural Generation Tree (Depth 5, 500 Motifs, Mixed Wrappers)
# -----------------------------------------------------------------------------
def test4_builder(engine_import):
    return f"""
#import "{engine_import}": construct-loom
#let loom = construct-loom(<bench-tier5-t4>)
#let weave = loom.weave
#let managed = loom.motif.managed

#let build-procedural-tree(depth, breadth) = {{
  if depth <= 0 {{
    managed("leaf", measure: (ctx, c) => (1, 1), draw: (ctx, p, v, b) => [L#v], none)
  }} else {{
    let kids = ()
    for b in range(breadth) {{
      kids.push(build-procedural-tree(depth - 1, breadth))
    }}
    block(stroke: 0.2pt + gray, inset: 2pt)[
      #managed("node-" + str(depth), measure: (ctx, c) => {{
        let s = c.map(k => k.signal).sum(default: 0) + 1
        (s, s)
      }}, draw: (ctx, p, v, b) => [
        #text(7pt)[N(#depth):#v]
        #grid(columns: (1fr,) * breadth, ..kids)
      ], none)
    ]
  }}
}}

#set page(width: auto, height: auto, margin: 10pt)
#weave(max-passes: 3)[
  #build-procedural-tree(4, 3)
]
"""

all_passed &= check_parity("Test 4: Procedural Tree (4^3=81+ nodes with nested grids & blocks)", test4_builder)

# -----------------------------------------------------------------------------
# Test 5: Invoice Pro Line Items with Taxes, Discounts & Surcharges Topology
# -----------------------------------------------------------------------------
def test5_builder(engine_import):
    return f"""
#import "{engine_import}": construct-loom
#let loom = construct-loom(<bench-tier5-t5>)
#let weave = loom.weave
#let managed = loom.motif.managed

#let line-item(name, qty, unit-price) = managed(
  "item-" + name,
  measure: (ctx, c) => {{
    let total = qty * unit-price
    ((name: name, total: total, qty: qty), (name: name, total: total))
  }},
  draw: (ctx, p, v, b) => [
    #grid(
      columns: (2fr, 1fr, 1fr, 1fr),
      [#v.name], [#qty], [#unit-price €], [#v.total €]
    )
  ],
  none
)

#let bundle(title, discount-rate: 0.05, ..items) = managed(
  "bundle-" + title,
  measure: (ctx, children) => {{
    let raw-sum = children.map(c => c.signal.total).sum(default: 0.0)
    let disc = raw-sum * discount-rate
    let net = raw-sum - disc
    ((title: title, gross: raw-sum, net: net, disc: disc), (title: title, gross: raw-sum, net: net))
  }},
  draw: (ctx, p, v, b) => [
    #block(fill: rgb(245, 247, 250), inset: 6pt, radius: 3pt)[
      *#v.title* (Gross: #v.gross €, Net: #v.net €)
      #line(length: 100%, stroke: 0.3pt + gray)
      #b
    ]
  ],
  items.pos().join()
)

#set page(width: auto, height: auto, margin: 15pt)

#weave(max-passes: 2)[
  = Invoice Statement
  #bundle("Sprint 1 Delivery", discount-rate: 0.10,
    line-item("Design & Architecture", 10, 120.0),
    line-item("Implementation", 40, 95.0),
    line-item("QA & Testing", 15, 80.0),
  )
  #v(8pt)
  #bundle("Cloud & Hosting Infrastructure", discount-rate: 0.0,
    line-item("Kubernetes Cluster (Monthly)", 1, 450.0),
    line-item("Bandwidth Egress", 100, 0.12),
  )
]
"""

all_passed &= check_parity("Test 5: Invoice Pro Line Items, Bundles & Computations", test5_builder)

print("==========================================================================")
if all_passed:
    print("ALL TIER 5 ADVERSARIAL PARITY TESTS PASSED! 🟢")
    sys.exit(0)
else:
    print("SOME ADVERSARIAL PARITY TESTS FAILED! 🔴")
    sys.exit(1)
