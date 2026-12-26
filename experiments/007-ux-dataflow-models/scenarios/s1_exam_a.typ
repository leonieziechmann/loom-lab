// Scenario 1 (Exam: P1+P2+P3+P4+P5) — Model A: Declarative Attribute Cells
#import "../engines/model_a_cells.typ": *

#let _letters = ("a", "b", "c", "d", "e", "f")

// --- Package Components ---

#let klausur(title, show-solutions: false, body) = node(
  "klausur",
  attrs: (
    show-sol: show-solutions,
    total: cell(children("aufgabe", "points"), ps => ps.sum(default: 0)),
    overview: cell(children("aufgabe", "summary"), rows => rows),
    all-teile: cell(descendants("teil", "info"), ts => ts),
  ),
  draw: (self, body) => [
    = #title (#self.total Punkte)
    #body
    #metadata((total: self.total, aufgaben: self.overview, teile: self.all-teile))<result>
  ],
  body,
)

#let deckblatt() = node(
  "deckblatt",
  attrs: (
    total: from(ancestor("klausur", "total")),
    rows:  from(ancestor("klausur", "overview")),
  ),
  draw: (self, _) => [
    *Deckblatt* (Gesamt: #self.total P.)
    #for r in self.rows [ — Aufgabe #r.nr (#r.title): #r.points P. ]
  ],
  none,
)

#let aufgabe(title, show-solutions: auto, body) = node(
  "aufgabe",
  attrs: (
    show-sol: if show-solutions == auto { from(ancestor("klausur", "show-sol")) } else { show-solutions },
    nr:       cell(prev("aufgabe", "nr", default: 0), n => n + 1),
    points:   cell(children("teil", "points"), ps => ps.sum(default: 0)),
    summary:  cell(self("nr"), self("points"), (nr, pts) => (nr: nr, title: title, points: pts)),
  ),
  draw: (self, body) => [
    == Aufgabe #self.nr: #title (#self.points P.)
    #body
  ],
  body,
)

#let teil(points, solution: none, body) = node(
  "teil",
  attrs: (
    points:   points,
    idx:      cell(prev("teil", "idx", default: 0), i => i + 1),
    label:    cell(ancestor("aufgabe", "nr"), self("idx"), (nr, i) => str(nr) + _letters.at(i - 1)),
    show-sol: from(ancestor("aufgabe", "show-sol")),
    percent:  cell(ancestor("klausur", "total"), tot => calc.round(points / tot * 100, digits: 1)),
    info:     cell(self("label"), self("percent"), self("show-sol"), (lbl, pct, ss) => (
      label: lbl, points: points, percent: pct, show-sol: ss,
    )),
  ),
  draw: (self, body) => [
    *#self.label)* (#points P. / #self.percent%): #body
    #if self.show-sol and solution != none [ _Lösung: #solution _ ]
  ],
  body,
)

// --- User Document ---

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
])
