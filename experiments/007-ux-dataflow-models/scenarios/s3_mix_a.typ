// Scenario 3 (Multi-Package Composition: Plan + Invoice + First-Use Acro + Anti-Cycle Q) — Model A: Cells
#import "../engines/model_a_cells.typ": *

#let _glossary = (
  "API": "Application Programming Interface",
  "SSO": "Single Sign-On",
)

// === Package 1: First-Use Acronyms (P4 + P5) ===

#let acro(key) = node(
  "acro",
  attrs: (
    seen-before: from(prev-doc("acro", "seen-after", default: (:))),
    is-first:    cell(self("seen-before"), s => key not in s),
    seen-after:  cell(self("seen-before"), s => s + ((key): true)),
    info:        cell(self("is-first"), f => (key: key, first: f)),
  ),
  draw: (self, _) => if self.is-first [#_glossary.at(key) (#key)] else [#key],
  none,
)

#let acro-index() = node(
  "acro-index",
  attrs: (
    used: cell(all("acro", "info"), xs => xs.filter(x => x.first).map(x => x.key)),
  ),
  draw: (self, _) => [*Abkürzungen:* #self.used.map(k => k + " = " + _glossary.at(k)).join("; ")],
  none,
)

// === Package 2: Project Work-Packages (P6) ===

#let work-pkg(id, days: 1, deps: (), body) = node(
  "work-pkg",
  id: id,
  attrs: (
    start: if deps.len() == 0 { 0 } else { cell(refs("work-pkg", deps, "end"), es => es.fold(0, calc.max)) },
    end:   cell(self("start"), s => s + days),
    info:  cell(self("end"), e => (id: id, end: e)),
  ),
  draw: (self, body) => [Arbeitspaket *#id* (bis Tag #self.end): #body],
  body,
)

// === Package 3: Invoice (P1 + P2 + P5 + explicit cross-domain bridge!) ===

#let invoice(tax: 0.19, body) = node(
  "invoice",
  attrs: (
    tax:   tax,
    gross: cell(descendants("item", "gross"), gs => gs.sum(default: 0.0)),
  ),
  draw: (self, body) => [=== Rechnung (Brutto: #self.gross €) #body],
  body,
)

#let bundle(tax: 0.07, body) = node("bundle", attrs: (tax: tax), draw: (_, body) => body, body)

#let item(name, rate: 100, qty: 1, from-pkg: none, body) = node(
  "item",
  attrs: (
    tax:   from(ancestor(("bundle", "invoice"), "tax", default: 0.19)),
    qty:   if from-pkg == none { qty } else { from(ref("work-pkg", from-pkg, "end")) },
    gross: cell(self("qty"), self("tax"), (q, t) => calc.round(q * rate * (1.0 + t), digits: 2)),
  ),
  draw: (self, body) => [- #name (#self.qty × #rate € → #self.gross €): #body],
  body,
)

#let payment-goal(days: 14) = node(
  "payment-goal",
  attrs: (gross: from(ancestor("invoice", "gross"))),
  draw: (self, _) => [Zahlbar: #self.gross € binnen #days Tagen.],
  none,
)

// === Anti-Cycle Cross-Nesting Test (Knackpunkt 1: #A1[#B1] and #B2[#A2]) ===

#let pkg-a(id, val: none, ref-a: none, body) = node(
  "pkg-a", id: id,
  attrs: (v: if val != none { val } else { cell(ref("pkg-a", ref-a, "v"), x => x + 1) }),
  draw: (self, body) => [#id=#self.v #body],
  body,
)

#let pkg-b(id, val: none, ref-b: none, body) = node(
  "pkg-b", id: id,
  attrs: (v: if val != none { val } else { cell(ref("pkg-b", ref-b, "v"), x => x + 1) }),
  draw: (self, body) => [#id=#self.v #body],
  body,
)

// --- Summary Collector ---

#let report(body) = node(
  "report",
  attrs: (
    acros:     cell(all("acro", "info"), xs => xs),
    used:      from(first("acro-index", "used")),
    pkgs:      cell(all("work-pkg", "info"), xs => xs.map(x => (x.id, x.end)).to-dict()),
    inv-gross: from(first("invoice", "gross")),
    pg-gross:  from(first("payment-goal", "gross")),
    a2:        from(ref("pkg-a", "a2", "v")),
    b1:        from(ref("pkg-b", "b1", "v")),
  ),
  draw: (self, body) => [
    #body
    #metadata((
      acros: self.acros,
      used-acros: self.used,
      pkg-ends: self.pkgs,
      invoice-gross: self.inv-gross,
      payment-goal-gross: self.pg-gross,
      cross-nest: (a2: self.a2, b1: self.b1),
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
