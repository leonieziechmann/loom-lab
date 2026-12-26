// Scenario 4 (Ledger Prefix-Scan P3+P4+P5 + Budget Fixpoint P7) — Model C: Layered Domains
#import "../engines/model_c_layers.typ": *

// === 1. Thin Markup Nodes ===

#let ledger(start: 1000, body) = mark("ledger", "ledger", data: (start: start),
  draw: (_, layers, body) => [=== Kontoauszug (Endsaldo: #layers.ledger.end €) #body], body)

#let ledger-head() = mark("ledger", "ledger-head",
  draw: (_, layers, _) => [Übersicht: Endsaldo *#layers.ledger.end €*, Tiefststand *#layers.ledger.min €*.], none)

#let month(name, body) = mark("ledger", "month", data: (name: name),
  draw: (st, _, body) => [*#name* (Start: #st.start € → Ende: #st.end €) #body], body)

#let tx(label, amount) = mark("ledger", "tx", data: (label: label, amount: amount),
  draw: (st, _, _) => [- #label (#amount €) ⇒ Saldo *#st.balance €*], none)

#let budget(target: 300, body) = mark("budget", "budget", data: (target: target),
  draw: (_, layers, body) => [=== Budget-Gleichgewicht (scale: #layers.budget.scale) #body], body)

#let sec(name, ideal: 100, min: 20) = mark("budget", "sec", data: (name: name, ideal: ideal, min: min),
  draw: (st, _, _) => [- #name: #st.alloc pt / #ideal pt], none)

#let doc-wrap(body) = mark("wrap", "wrap", draw: (_, layers, body) => [
  #body
  #metadata((
    ledger: (
      months:   layers.ledger.months,
      balances: layers.ledger.balances,
      end:      layers.ledger.end,
      min:      layers.ledger.min,
    ),
    budget: (
      scale:  layers.budget.scale,
      allocs: layers.budget.allocs,
    ),
  ))<result>
], body)

// === 2. Two Ultra-Clean, Plain-Typst Domain Layers! ===

#let ledger-layer = layer("ledger", (dom, _) => {
  let root = dom.by-kind.at("ledger").at(0)
  let bal = root.data.start
  let min-bal = bal
  let months = ()
  let balances = ()
  let nodes = (:)

  for mid in root.children {
    let m = dom.nodes.at(str(mid))
    if m.kind != "month" { continue }
    let m-start = bal
    for tid in m.children {
      let t = dom.nodes.at(str(tid))
      if t.kind != "tx" { continue }
      bal += t.data.amount
      if bal < min-bal { min-bal = bal }
      balances.push(bal)
      nodes.insert(str(tid), (balance: bal))
    }
    let m-info = (name: m.data.name, start: m-start, end: bal)
    months.push(m-info)
    nodes.insert(str(mid), m-info)
  }
  (months: months, balances: balances, end: bal, min: min-bal, nodes: nodes)
})

// Fixpoint is just a normal 10-line `for` loop — no special engine construct needed!
#let budget-layer = layer("budget", (dom, _) => {
  let b = dom.by-kind.at("budget").at(0)
  let secs = dom.by-kind.at("sec", default: ())
  let target = b.data.target
  let scale = 1.0
  let allocs = ()

  for _ in range(20) {
    allocs = secs.map(s => calc.max(s.data.min, calc.min(s.data.ideal, calc.round(s.data.ideal * scale))))
    let sum = allocs.sum(default: 0)
    let next = if sum == 0 { 1.0 } else {
      let step = (target / sum - 1.0) * 0.5
      calc.round(calc.max(0.2, calc.min(1.5, scale * (1.0 + step))), digits: 2)
    }
    if next == scale { break }
    scale = next
  }

  let nodes = (:)
  let out-allocs = ()
  for (s, a) in secs.zip(allocs) {
    let info = (name: s.data.name, alloc: a)
    out-allocs.push(info)
    nodes.insert(str(s.nid), info)
  }
  (scale: scale, allocs: out-allocs, nodes: nodes)
})

// === 3. User Document ===

#weave(layers: (ledger-layer, budget-layer), doc-wrap[
  #ledger(start: 1000)[
    #ledger-head()
    #month("Januar")[
      #tx("Gehalt", 500)
      #tx("Miete", -800)
    ]
    #month("Februar")[
      #tx("Strom", -150)
      #tx("Bonus", 450)
    ]
  ]
  #budget(target: 300)[
    #sec("Hero", ideal: 200, min: 80)
    #sec("Metrics", ideal: 180, min: 70)
    #sec("Footer", ideal: 90, min: 30)
  ]
])
