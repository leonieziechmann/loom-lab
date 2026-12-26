// Scenario 3 (Multi-Package Composition: Plan + Invoice + First-Use Acro + Anti-Cycle Q) — Model C: Layered Domains
#import "../engines/model_c_layers.typ": *

#let _glossary = (
  "API": "Application Programming Interface",
  "SSO": "Single Sign-On",
)

// === 1. Thin Markup Markers (each belongs to its OWN domain!) ===

#let acro(key) = mark("acro", "acro", data: (key: key),
  draw: (st, _, _) => if st.first [#_glossary.at(key) (#key)] else [#key], none)

#let acro-index() = mark("acro", "acro-index",
  draw: (_, layers, _) => [*Abkürzungen:* #layers.acro.used.map(k => k + " = " + _glossary.at(k)).join("; ")], none)

#let work-pkg(id, days: 1, deps: (), body) = mark("plan", "work-pkg", id: id, data: (days: days, deps: deps),
  draw: (st, _, body) => [Arbeitspaket *#id* (bis Tag #st.end): #body], body)

#let invoice(tax: 0.19, body) = mark("invoice", "invoice", data: (tax: tax),
  draw: (_, layers, body) => [=== Rechnung (Brutto: #layers.invoice.gross €) #body], body)

#let bundle(tax: 0.07, body) = mark("invoice", "bundle", data: (tax: tax), draw: (_, _, body) => body, body)

#let item(name, rate: 100, qty: 1, from-pkg: none, body) = mark(
  "invoice", "item", data: (name: name, rate: rate, qty: qty, from-pkg: from-pkg),
  draw: (st, _, body) => [- #name (#st.qty × #rate € → #st.gross €): #body], body)

#let payment-goal(days: 14) = mark("invoice", "payment-goal",
  draw: (_, layers, _) => [Zahlbar: #layers.invoice.gross € binnen #days Tagen.], none)

#let pkg-a(id, val: none, ref-a: none, body) = mark("pkg-a", "pkg-a", id: id, data: (val: val, ref: ref-a),
  draw: (st, _, body) => [#id=#st.v #body], body)

#let pkg-b(id, val: none, ref-b: none, body) = mark("pkg-b", "pkg-b", id: id, data: (val: val, ref: ref-b),
  draw: (st, _, body) => [#id=#st.v #body], body)

#let report(body) = mark("report", "report", draw: (_, layers, body) => [
  #body
  #metadata((
    acros: layers.acro.list,
    used-acros: layers.acro.used,
    pkg-ends: layers.plan.ends,
    invoice-gross: layers.invoice.gross,
    payment-goal-gross: layers.invoice.gross,
    cross-nest: (a2: layers.at("pkg-a").vals.a2, b1: layers.at("pkg-b").vals.b1),
  ))<result>
], body)

// === 2. Independent, Composable Domain Layers (directed order: plan -> invoice!) ===

#let acro-layer = layer("acro", (dom, _) => {
  let seen = (:)
  let used = ()
  let list = ()
  let nodes = (:)
  for n in dom.by-kind.at("acro", default: ()) {
    let k = n.data.key
    let first = k not in seen
    if first { seen.insert(k, true); used.push(k) }
    let info = (key: k, first: first)
    list.push(info)
    nodes.insert(str(n.nid), info)
  }
  (list: list, used: used, nodes: nodes)
})

#let plan-layer = layer("plan", (dom, _) => {
  let ends = (:)
  let nodes = (:)
  let pend = dom.by-kind.at("work-pkg", default: ())
  while pend.len() > 0 {
    let rest = ()
    for p in pend {
      if p.data.deps.any(d => d not in ends) { rest.push(p); continue }
      let s = if p.data.deps.len() == 0 { 0 } else { p.data.deps.map(d => ends.at(d)).fold(0, calc.max) }
      let e = s + p.data.days
      ends.insert(p.id, e)
      nodes.insert(str(p.nid), (start: s, end: e))
    }
    pend = rest
  }
  (ends: ends, nodes: nodes)
})

// Invoice layer reads finished `prev.plan.ends` — guaranteed acyclic cross-domain bridge!
#let invoice-layer = layer("invoice", (dom, prev) => {
  let nodes = (:)
  let total = 0.0
  let walk(nid, tax) = {
    let n = dom.nodes.at(str(nid))
    let cur-tax = if "tax" in n.data { n.data.tax } else { tax }
    let sub-total = 0.0
    if n.kind == "item" {
      let q = if n.data.from-pkg == none { n.data.qty } else { prev.plan.ends.at(n.data.from-pkg) }
      let g = calc.round(q * n.data.rate * (1.0 + cur-tax), digits: 2)
      return (g, ((str(nid)): (qty: q, gross: g)))
    }
    let map = (:)
    for cid in n.children {
      let (cg, cm) = walk(cid, cur-tax)
      sub-total += cg
      map += cm
    }
    (sub-total, map)
  }
  for r in dom.roots {
    let (g, m) = walk(r.nid, 0.19)
    total += g
    nodes += m
  }
  (gross: total, nodes: nodes)
})

#let make-simple-dag(name) = layer(name, (dom, _) => {
  let vals = (:)
  let nodes = (:)
  let pend = dom.order
  while pend.len() > 0 {
    let rest = ()
    for n in pend {
      if n.data.val != none {
        vals.insert(n.id, n.data.val)
        nodes.insert(str(n.nid), (v: n.data.val))
      } else if n.data.ref in vals {
        let v = vals.at(n.data.ref) + 1
        vals.insert(n.id, v)
        nodes.insert(str(n.nid), (v: v))
      } else {
        rest.push(n)
      }
    }
    pend = rest
  }
  (vals: vals, nodes: nodes)
})

// === 3. User Document (explicit layer pipeline guarantees zero accidental cycles!) ===

#weave(
  layers: (acro-layer, plan-layer, invoice-layer, make-simple-dag("pkg-a"), make-simple-dag("pkg-b")),
  report[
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
  ],
)
