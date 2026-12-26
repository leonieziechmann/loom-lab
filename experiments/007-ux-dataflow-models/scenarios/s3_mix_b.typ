// Scenario 3 (Multi-Package Composition: Plan + Invoice + First-Use Acro + Anti-Cycle Q) — Model B: Pull (`ask`)
#import "../engines/model_b_pull.typ": *

#let _glossary = (
  "API": "Application Programming Interface",
  "SSO": "Single Sign-On",
)

// === Package 1: First-Use Acronyms (P4 + P5) ===

#let acro(key) = node(
  "acro",
  attrs: (
    is-first: ask => key not in ask("seen", of: prev-doc("acro"), default: (:)),
    seen:     ask => ask("seen", of: prev-doc("acro"), default: (:)) + ((key): true),
    info:     ask => (key: key, first: ask("is-first")),
  ),
  draw: (ask, _) => if ask("is-first") [#_glossary.at(key) (#key)] else [#key],
  none,
)

#let acro-index() = node(
  "acro-index",
  attrs: (used: ask => ask("info", of: all("acro")).filter(x => x.first).map(x => x.key)),
  draw: (ask, _) => [*Abkürzungen:* #ask("used").map(k => k + " = " + _glossary.at(k)).join("; ")],
  none,
)

// === Package 2: Project Work-Packages (P6) ===

#let work-pkg(id-val, days: 1, deps: (), body) = node(
  "work-pkg",
  id: id-val,
  attrs: (
    start: ask => if deps.len() == 0 { 0 } else { ask("end", of: ids("work-pkg", deps)).fold(0, calc.max) },
    end:   ask => ask("start") + days,
    info:  ask => (id: id-val, end: ask("end")),
  ),
  draw: (ask, body) => [Arbeitspaket *#id-val* (bis Tag #ask("end")): #body],
  body,
)

// === Package 3: Invoice (P1 + P2 + P5 + cross-domain bridge) ===

#let invoice(tax: 0.19, body) = node(
  "invoice",
  attrs: (
    tax:   tax,
    gross: ask => ask("gross", of: descendants("item")).sum(default: 0.0),
  ),
  draw: (ask, body) => [=== Rechnung (Brutto: #ask("gross") €) #body],
  body,
)

#let bundle(tax: 0.07, body) = node("bundle", attrs: (tax: tax), body)

#let item(name, rate: 100, qty: 1, from-pkg: none, body) = node(
  "item",
  attrs: (
    qty:   ask => if from-pkg == none { qty } else { ask("end", of: id("work-pkg", from-pkg)) },
    gross: ask => {
      let t = ask("tax", of: ancestor(("bundle", "invoice")), default: 0.19)
      calc.round(ask("qty") * rate * (1.0 + t), digits: 2)
    },
  ),
  draw: (ask, body) => [- #name (#ask("qty") × #rate € → #ask("gross") €): #body],
  body,
)

#let payment-goal(days: 14) = node(
  "payment-goal",
  attrs: (gross: ask => ask("gross", of: ancestor("invoice"))),
  draw: (ask, _) => [Zahlbar: #ask("gross") € binnen #days Tagen.],
  none,
)

// === Anti-Cycle Cross-Nesting Test (Knackpunkt 1: #A1[#B1] and #B2[#A2]) ===

#let pkg-a(id-val, val: none, ref-a: none, body) = node(
  "pkg-a", id: id-val,
  attrs: (v: ask => if val != none { val } else { ask("v", of: id("pkg-a", ref-a)) + 1 }),
  draw: (ask, body) => [#id-val=#ask("v") #body],
  body,
)

#let pkg-b(id-val, val: none, ref-b: none, body) = node(
  "pkg-b", id: id-val,
  attrs: (v: ask => if val != none { val } else { ask("v", of: id("pkg-b", ref-b)) + 1 }),
  draw: (ask, body) => [#id-val=#ask("v") #body],
  body,
)

#let report(body) = node(
  "report",
  draw: (ask, body) => [
    #body
    #metadata((
      acros: ask("info", of: all("acro")),
      used-acros: ask("used", of: first("acro-index")),
      pkg-ends: ask("info", of: all("work-pkg")).map(x => (x.id, x.end)).to-dict(),
      invoice-gross: ask("gross", of: first("invoice")),
      payment-goal-gross: ask("gross", of: first("payment-goal")),
      cross-nest: (a2: ask("v", of: id("pkg-a", "a2")), b1: ask("v", of: id("pkg-b", "b1"))),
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
