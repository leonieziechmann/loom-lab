// Scenario 3 (Multi-Package Composition: Plan + Invoice + First-Use Acro + Anti-Cycle Q) — Model D: Explicit Algebra
#import "../engines/model_d_algebra.typ": *

#let _glossary = (
  "API": "Application Programming Interface",
  "SSO": "Single Sign-On",
)

// === Package 1: First-Use Acronyms (explicit doc-wide P4 scan + P5 gather) ===

#let acro(key) = motif(
  "acro",
  down: (
    seen-before: scan("acro", "seen-after", init: (:), scope: "doc", s => s),   // P4 (doc-wide!)
    is-first:    combine(field("seen-before"), s => key not in s),
    seen-after:  combine(field("seen-before"), s => s + ((key): true)),
  ),
  up: (info: combine(field("is-first"), f => (key: key, first: f))),
  draw: (ctx, _) => if ctx.is-first [#_glossary.at(key) (#key)] else [#key],
  none,
)

#let acro-index() = motif(
  "acro-index",
  view: (used: gather("acro", "info", xs => xs.filter(x => x.first).map(x => x.key))), // P5
  draw: (ctx, _) => [*Abkürzungen:* #ctx.used.map(k => k + " = " + _glossary.at(k)).join("; ")],
  none,
)

// === Package 2: Project Work-Packages (explicit P6 DAG) ===

#let work-pkg(id, days: 1, deps: (), body) = motif(
  "work-pkg",
  id: id,
  up: (
    start: if deps.len() == 0 { 0 } else { dag-refs("work-pkg", deps, "end", es => es.fold(0, calc.max)) },
    end:   combine(field("start"), s => s + days),
    info:  combine(field("end"), e => (id: id, end: e)),
  ),
  draw: (ctx, body) => [Arbeitspaket *#id* (bis Tag #ctx.end): #body],
  body,
)

// === Package 3: Invoice (P1 inherit + P2 deep fold + P5 broadcast + P6 bridge) ===

#let invoice(tax: 0.19, body) = motif(
  "invoice",
  down: (tax: tax),                                                             // P1
  up:   (gross: fold("item", "gross", gs => gs.sum(default: 0.0), deep: true)), // P2
  draw: (ctx, body) => [=== Rechnung (Brutto: #ctx.gross €) #body],
  body,
)

#let bundle(tax: 0.07, body) = motif("bundle", down: (tax: tax), draw: (_, body) => body, body)

#let item(name, rate: 100, qty: 1, from-pkg: none, body) = motif(
  "item",
  down: (
    tax: inherit("tax", default: 0.19),                                         // P1 auto-shadowing!
    qty: if from-pkg == none { qty } else { dag-ref("work-pkg", from-pkg, "end") }, // P6 bridge!
  ),
  up: (gross: combine(field("qty"), field("tax"), (q, t) => calc.round(q * rate * (1.0 + t), digits: 2))),
  draw: (ctx, body) => [- #name (#ctx.qty × #rate € → #ctx.gross €): #body],
  body,
)

#let payment-goal(days: 14) = motif(
  "payment-goal",
  view: (gross: broadcast("invoice", "gross")),                                 // P5
  draw: (ctx, _) => [Zahlbar: #ctx.gross € binnen #days Tagen.],
  none,
)

// === Anti-Cycle Cross-Nesting Test (Q) ===

#let pkg-a(id, val: none, ref-a: none, body) = motif(
  "pkg-a", id: id,
  up: (v: if val != none { val } else { combine(dag-ref("pkg-a", ref-a, "v"), x => x + 1) }),
  draw: (ctx, body) => [#id=#ctx.v #body],
  body,
)

#let pkg-b(id, val: none, ref-b: none, body) = motif(
  "pkg-b", id: id,
  up: (v: if val != none { val } else { combine(dag-ref("pkg-b", ref-b, "v"), x => x + 1) }),
  draw: (ctx, body) => [#id=#ctx.v #body],
  body,
)

#let report(body) = motif(
  "report",
  view: (
    acros:     gather("acro", "info", xs => xs),
    used:      broadcast("acro-index", "used", scope: "first"),
    pkgs:      gather("work-pkg", "info", xs => xs.map(x => (x.id, x.end)).to-dict()),
    inv-gross: broadcast("invoice", "gross", scope: "first"),
    pg-gross:  broadcast("payment-goal", "gross", scope: "first"),
    a2:        dag-ref("pkg-a", "a2", "v"),
    b1:        dag-ref("pkg-b", "b1", "v"),
  ),
  draw: (ctx, body) => [
    #body
    #metadata((
      acros: ctx.acros,
      used-acros: ctx.used,
      pkg-ends: ctx.pkgs,
      invoice-gross: ctx.inv-gross,
      payment-goal-gross: ctx.pg-gross,
      cross-nest: (a2: ctx.a2, b1: ctx.b1),
    ))<result>
  ],
  body,
)

// --- User Document ---

#weave(report[
  #acro-index()
  #work-pkg("spec", days: 2)[Spezifikation der #acro("API").]
  #work-pkg("auth", days: 4, deps: ("spec",))[Aufbau von #acro("SSO") über #acro("API").]
  #invoice(tax: 0.19)[
    #bundle(tax: 0.07)[
      #item("Doku", rate: 100, qty: 2)[Handbuch für #acro("SSO").]
    ]
    #item("Umsetzung Auth", rate: 800, from-pkg: "auth")[Entwicklung.]
    #payment-goal(days: 14)
  ]
  #pkg-a("a1", val: 10)[#pkg-b("b1", ref-b: "b2")[ ]]
  #pkg-b("b2", val: 20)[#pkg-a("a2", ref-a: "a1")[ ]]
])
