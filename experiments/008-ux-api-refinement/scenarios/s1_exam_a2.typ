// Scenario 1 (Exam: P1+P2+P3+P4+P5) — Model A2: Typed Entities & Schemas
#import "../engines/model_a2_entities.typ": *

#let _letters = ("a", "b", "c", "d", "e", "f")

// === 1. Schemas & Context (zero string soup, typo-safe handles!) ===

#let ShowSol = context-key("exam:show-sol", default: false)
#let Klausur = schema("klausur", "total")
#let Aufgabe = schema("aufgabe", "nr", "points", "summary")
#let Teil    = schema("teil",    "points", "label", "percent", "show-sol", "info")

// === 2. Components ===

#let klausur(title, show-solutions: false, body) = entity(
  Klausur,
  provide: bind(ShowSol, show-solutions),
  attrs:   (total: sum(children(Aufgabe.points))),
  draw: (self, body) => [
    = #title (#self.total Punkte)
    #body
  ],
  body,
)

#let deckblatt() = view(
  total: ancestor(Klausur.total),
  rows:  all(Aufgabe.summary),
  d => [
    *Deckblatt* (Gesamt: #d.total P.)
    #for r in d.rows [ — Aufgabe #r.nr (#r.title): #r.points P. ]
  ],
)

#let aufgabe(title, show-solutions: auto, body) = entity(
  Aufgabe,
  provide: if show-solutions != auto { bind(ShowSol, show-solutions) },
  attrs: (
    nr:      counter(Aufgabe),
    points:  sum(children(Teil.points)),
    summary: compute(nr: own("nr"), pts: own("points"), d => (nr: d.nr, title: title, points: d.pts)),
  ),
  draw: (self, body) => [== Aufgabe #self.nr: #title (#self.points P.) #body],
  body,
)

#let teil(points, solution: none, body) = entity(
  Teil,
  attrs: (
    points:   points,
    show-sol: inherited(ShowSol),
  ),
  derive: fields(
    ("label", "percent", "info"),
    nr:  ancestor(Aufgabe.nr),
    idx: counter(Teil),
    tot: ancestor(Klausur.total),
    ss:  own("show-sol"),
    d => {
      let label = str(d.nr) + _letters.at(d.idx - 1)
      let pct = calc.round(points / d.tot * 100, digits: 1)
      (label: label, percent: pct, info: (label: label, points: points, percent: pct, show-sol: d.ss))
    },
  ),
  draw: (self, body) => [
    *#self.label)* (#points P. / #self.percent%): #body
    #if self.show-sol and solution != none [ _Lösung: #solution _ ]
  ],
  body,
)

// === 3. User Document ===

#let _emit-result() = view(
  total:    first(Klausur.total),
  aufgaben: all(Aufgabe.summary),
  teile:    all(Teil.info),
  d => [#metadata(d)<result>],
)

#weave(klausur("Algorithmen-Klausur", show-solutions: false)[
  #deckblatt()
  #aufgabe("Sortierverfahren")[
    #teil(8, solution: [Quicksort])[Beschreibe Quicksort.]
    #teil(12, solution: [Mergesort])[Vergleiche Mergesort.]
  ]
  #aufgabe("Graphen", show-solutions: true)[
    #teil(10, solution: [Dijkstra])[Erkläre Dijkstra.]
    #teil(20, solution: [Bellman-Ford])[Analysiere negative Kanten.]
  ]
  #_emit-result()
])
