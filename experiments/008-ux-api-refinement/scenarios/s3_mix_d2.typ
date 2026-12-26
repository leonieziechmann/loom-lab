// Scenario 3 (Multi-Package Composition: Plan + Invoice + First-Use Acro + Anti-Cycle Q) — Model D2
#import "../engines/model_d2_flows.typ": *

#let _glossary = (
  "API": "Application Programming Interface",
  "SSO": "Single Sign-On",
)

// === Package 1: First-Use Acronyms (just ONE `flow-seen`!) ===

#let seen-acros = flow-seen("acro:seen")

#let acro(key) = component(
  "acro",
  wire: mark-seen(seen-acros, key),
  read: (first: is-first(seen-acros)),
  draw: (r, _) => if r.first [#_glossary.at(key) (#key)] else [#key],
  none,
)

#let acro-index() = component(
  "acro-index",
  read: (used: all-seen(seen-acros)),
  draw: (r, _) => [*Abkürzungen:* #r.used.map(k => k + " = " + _glossary.at(k)).join("; ")],
  none,
)

// === Package 2: Project Work-Packages (exports `pkg-end` table!) ===

#let pkg-end = flow-table("plan:pkg-end")

#let work-pkg(id, days: 1, deps: (), body) = component(
  "work-pkg", id: id,
  wire: publish(pkg-end, id, derive(
    s: if deps.len() == 0 { 0 } else { max-of(lookup-many(pkg-end, deps)) },
    d => d.s + days,
  )),
  read: (end: lookup(pkg-end, id)),
  draw: (r, body) => [Arbeitspaket *#id* (bis Tag #r.end): #body],
  body,
)

// === Package 3: Invoice (imports `pkg-end` handle for cross-package bridge!) ===

#let tax-rate  = flow-inherit("invoice:tax", default: 0.19)
#let inv-gross = flow-sum("invoice:gross")

#let invoice(tax: 0.19, body) = component(
  "invoice",
  wire: provide(tax-rate, tax),
  read: (gross: subtotal(inv-gross)),
  draw: (r, body) => [=== Rechnung (Brutto: #r.gross €) #body],
  body,
)

#let bundle(tax: 0.07, body) = component("bundle", wire: provide(tax-rate, tax), body)

#let item(name, rate: 100, qty: 1, from-pkg: none, body) = {
  let qty-expr = if from-pkg == none { qty } else { lookup(pkg-end, from-pkg) }
  let gross-expr = derive(q: qty-expr, t: current(tax-rate), d => calc.round(d.q * rate * (1.0 + d.t), digits: 2))
  component(
    "item",
    wire: emit(inv-gross, gross-expr),
    read: (qty: qty-expr, gross: gross-expr),
    draw: (r, body) => [- #name (#r.qty × #rate € → #r.gross €): #body],
    body,
  )
}

#let payment-goal(days: 14) = component(
  "payment-goal",
  read: (gross: total(inv-gross)),
  draw: (r, _) => [Zahlbar: #r.gross € binnen #days Tagen.],
  none,
)

// === Anti-Cycle Cross-Nesting Test (Q — separate tables, zero AST coupling!) ===

#let tbl-a = flow-table("pkg-a:val")
#let tbl-b = flow-table("pkg-b:val")

#let pkg-a(id, val: none, ref-a: none, body) = component(
  "pkg-a", id: id,
  wire: publish(tbl-a, id, if val != none { val } else { derive(x: lookup(tbl-a, ref-a), d => d.x + 1) }),
  read: (v: lookup(tbl-a, id)),
  draw: (r, body) => [#id=#r.v #body],
  body,
)

#let pkg-b(id, val: none, ref-b: none, body) = component(
  "pkg-b", id: id,
  wire: publish(tbl-b, id, if val != none { val } else { derive(x: lookup(tbl-b, ref-b), d => d.x + 1) }),
  read: (v: lookup(tbl-b, id)),
  draw: (r, body) => [#id=#r.v #body],
  body,
)

// === User Document ===

#let _emit-result() = component(
  "__res",
  read: (
    acros: all-marks(seen-acros),
    used:  all-seen(seen-acros),
    pkgs:  all-entries(pkg-end),
    gross: total(inv-gross),
    a2:    lookup(tbl-a, "a2"),
    b1:    lookup(tbl-b, "b1"),
  ),
  draw: (r, _) => [#metadata((
    acros: r.acros,
    used-acros: r.used,
    pkg-ends: r.pkgs,
    invoice-gross: r.gross,
    payment-goal-gross: r.gross,
    cross-nest: (a2: r.a2, b1: r.b1),
  ))<result>],
  none,
)

#weave([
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
  #_emit-result()
])
