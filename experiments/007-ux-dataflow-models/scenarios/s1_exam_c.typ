// Scenario 1 (Exam: P1+P2+P3+P4+P5) — Model C: Layered Domains (Extract -> Solve -> Render)
#import "../engines/model_c_layers.typ": *

#let _letters = ("a", "b", "c", "d", "e", "f")

// --- 1. Thin Declarative Markup Nodes ---

#let klausur(title, show-solutions: false, body) = mark(
  "exam", "klausur",
  data: (title: title, show-sol: show-solutions),
  draw: (st, _, body) => [
    = #title (#st.total Punkte)
    #body
    #metadata((total: st.total, aufgaben: st.aufgaben, teile: st.teile))<result>
  ],
  body,
)

#let deckblatt() = mark(
  "exam", "deckblatt",
  draw: (_, layers, _) => {
    let ex = layers.exam
    [*Deckblatt* (Gesamt: #ex.total P.) #for r in ex.aufgaben [ — Aufgabe #r.nr (#r.title): #r.points P. ]]
  },
  none,
)

#let aufgabe(title, show-solutions: auto, body) = mark(
  "exam", "aufgabe",
  data: (title: title, show-sol: show-solutions),
  draw: (st, _, body) => [
    == Aufgabe #st.nr: #title (#st.points P.)
    #body
  ],
  body,
)

#let teil(points, solution: none, body) = mark(
  "exam", "teil",
  data: (points: points),
  draw: (st, _, body) => [
    *#st.label)* (#points P. / #st.percent%): #body
    #if st.show-sol and solution != none [ _Lösung: #solution _ ]
  ],
  body,
)

// --- 2. Central Domain Solver Layer (plain Typst!) ---

#let exam-layer = layer("exam", (dom, _) => {
  let root = dom.by-kind.at("klausur").at(0)
  let base-sol = root.data.show-sol
  let nodes = (:)
  let aufgaben = ()
  let raw-teile = ()
  let total = 0

  // Pass 1: Numbering, inheritance, and point totals
  let nr = 0
  for aid in root.children {
    let a = dom.nodes.at(str(aid))
    if a.kind != "aufgabe" { continue }
    nr += 1
    let a-sol = if a.data.show-sol == auto { base-sol } else { a.data.show-sol }
    let a-pts = 0
    let ti = 0
    for tid in a.children {
      let t = dom.nodes.at(str(tid))
      if t.kind != "teil" { continue }
      ti += 1
      let lbl = str(nr) + _letters.at(ti - 1)
      a-pts += t.data.points
      raw-teile.push((nid: tid, label: lbl, points: t.data.points, show-sol: a-sol))
    }
    total += a-pts
    let summary = (nr: nr, title: a.data.title, points: a-pts)
    aufgaben.push(summary)
    nodes.insert(str(aid), summary)
  }

  // Pass 2: Percentages once `total` is known
  let teile = ()
  for t in raw-teile {
    let info = (
      label: t.label,
      points: t.points,
      percent: calc.round(t.points / total * 100, digits: 1),
      show-sol: t.show-sol,
    )
    teile.push(info)
    nodes.insert(str(t.nid), info)
  }

  nodes.insert(str(root.nid), (total: total, aufgaben: aufgaben, teile: teile))
  (total: total, aufgaben: aufgaben, teile: teile, nodes: nodes)
})

// --- 3. User Document ---

#weave(layers: (exam-layer,), klausur("Algorithmen-Klausur", show-solutions: false)[
  #deckblatt()
  #aufgabe("Sortierverfahren")[
    #teil(8, solution: [Quicksort])[Beschreibe Quicksort.]
    #teil(12, solution: [Mergesort])[Vergleiche Mergesort.]
  ]
  #aufgabe("Graphen", show-solutions: true)[
    #teil(10, solution: [Dijkstra])[Erkläre Dijkstra.]
    #teil(20, solution: [Bellman-Ford])[Analysiere negative Kanten.]
  ]
])
