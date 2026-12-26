// Scenario 3 (Multi-Package Composition: Plan + Invoice + First-Use Acro + Anti-Cycle Q) — Model A2
#import "../engines/model_a2_entities.typ": *

#let _glossary = (
  "API": "Application Programming Interface",
  "SSO": "Single Sign-On",
)

// === Package 1: First-Use Acronyms (P4 + P5) ===

#let Acro = schema("acro", "first", "seen", "info")

#let acro(key) = entity(
  Acro,
  derive: fields(
    ("first", "seen", "info"),
    before: prev-in-doc(Acro.seen, default: (:)),
    d => {
      let first = key not in d.before
      (first: first, seen: d.before + ((key): true), info: (key: key, first: first))
    },
  ),
  draw: (self, _) => if self.first [#_glossary.at(key) (#key)] else [#key],
  none,
)

#let acro-index() = view(
  all-acros: all(Acro.info),
  d => {
    let used = d.all-acros.filter(x => x.first).map(x => x.key)
    [*Abkürzungen:* #used.map(k => k + " = " + _glossary.at(k)).join("; ")]
  },
)

// === Package 2: Project Work-Packages (P6) ===

#let WorkPkg = schema("work-pkg", "start", "end", "info")

#let work-pkg(id, days: 1, deps: (), body) = entity(
  WorkPkg, id: id,
  derive: fields(
    ("start", "end", "info"),
    s: if deps.len() == 0 { 0 } else { max-of(by-ids(WorkPkg.end, deps)) },
    d => (start: d.s, end: d.s + days, info: (id: id, end: d.s + days)),
  ),
  draw: (self, body) => [Arbeitspaket *#id* (bis Tag #self.end): #body],
  body,
)

// === Package 3: Invoice (React-style `context-key` Tax + Cross-Package Bridge!) ===

#let Tax     = context-key("invoice:tax", default: 0.19)
#let Invoice = schema("invoice", "gross")
#let Item    = schema("item",    "qty", "gross")

#let invoice(tax: 0.19, body) = entity(
  Invoice,
  provide: bind(Tax, tax),
  attrs:   (gross: sum(descendants(Item.gross), default: 0.0)),
  draw:    (self, body) => [=== Rechnung (Brutto: #self.gross €) #body],
  body,
)

#let bundle(tax: 0.07, body) = entity("bundle", provide: bind(Tax, tax), body)

#let item(name, rate: 100, qty: 1, from-pkg: none, body) = entity(
  Item,
  derive: fields(
    ("qty", "gross"),
    tax: inherited(Tax),                                                          // Clean multi-level shadowing!
    qty: if from-pkg == none { qty } else { by-id(WorkPkg.end, from-pkg) },       // Explicit typed bridge!
    d => (qty: d.qty, gross: calc.round(d.qty * rate * (1.0 + d.tax), digits: 2)),
  ),
  draw: (self, body) => [- #name (#self.qty × #rate € → #self.gross €): #body],
  body,
)

#let payment-goal(days: 14) = view(
  gross: ancestor(Invoice.gross),
  d => [Zahlbar: #d.gross € binnen #days Tagen.],
)

// === Anti-Cycle Cross-Nesting Test (Q) ===

#let PkgA = schema("pkg-a", "v")
#let PkgB = schema("pkg-b", "v")

#let pkg-a(id, val: none, ref-a: none, body) = entity(
  PkgA, id: id,
  attrs: (v: if val != none { val } else { compute(x: by-id(PkgA.v, ref-a), d => d.x + 1) }),
  draw:  (self, body) => [#id=#self.v #body],
  body,
)

#let pkg-b(id, val: none, ref-b: none, body) = entity(
  PkgB, id: id,
  attrs: (v: if val != none { val } else { compute(x: by-id(PkgB.v, ref-b), d => d.x + 1) }),
  draw:  (self, body) => [#id=#self.v #body],
  body,
)

// === User Document ===

#let _emit-result() = view(
  acros: all(Acro.info),
  pkgs:  all(WorkPkg.info),
  gross: first(Invoice.gross),
  a2:    by-id(PkgA.v, "a2"),
  b1:    by-id(PkgB.v, "b1"),
  d => [#metadata((
    acros: d.acros,
    used-acros: d.acros.filter(x => x.first).map(x => x.key),
    pkg-ends: d.pkgs.map(x => (x.id, x.end)).to-dict(),
    invoice-gross: d.gross,
    payment-goal-gross: d.gross,
    cross-nest: (a2: d.a2, b1: d.b1),
  ))<result>],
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
