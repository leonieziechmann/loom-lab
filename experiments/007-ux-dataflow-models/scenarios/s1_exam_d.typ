// Scenario 1 (Exam: P1+P2+P3+P4+P5) — Model D: Explicit Dataflow Primitives (Algebra)
#import "../engines/model_d_algebra.typ": *

#let _letters = ("a", "b", "c", "d", "e", "f")

// --- Package Components (each dataflow pattern explicitly named!) ---

#let klausur(title, show-solutions: false, body) = motif(
  "klausur",
  down: (show-sol: show-solutions),                                       // P1
  up:   (total: fold("aufgabe", "points", ps => ps.sum(default: 0))),     // P2
  view: (
    aufgaben: gather("aufgabe", "summary", xs => xs),                     // P5
    teile:    gather("teil", "info", xs => xs),                           // P5
  ),
  draw: (ctx, body) => [
    = #title (#ctx.total Punkte)
    #body
    #metadata((total: ctx.total, aufgaben: ctx.aufgaben, teile: ctx.teile))<result>
  ],
  body,
)

#let deckblatt() = motif(
  "deckblatt",
  view: (
    total: broadcast("klausur", "total"),                                 // P5
    rows:  gather("aufgabe", "summary", xs => xs),                        // P5
  ),
  draw: (ctx, _) => [
    *Deckblatt* (Gesamt: #ctx.total P.)
    #for r in ctx.rows [ — Aufgabe #r.nr (#r.title): #r.points P. ]
  ],
  none,
)

#let aufgabe(title, show-solutions: auto, body) = motif(
  "aufgabe",
  down: (                                                                 // P1 + P3 + P4
    show-sol: if show-solutions == auto { inherit("show-sol") } else { show-solutions },
    nr:       scan("aufgabe", "nr", init: 0, n => n + 1),
  ),
  up: (                                                                   // P2 + P3
    points:  fold("teil", "points", ps => ps.sum(default: 0)),
    summary: combine(field("nr"), field("points"), (nr, pts) => (nr: nr, title: title, points: pts)),
  ),
  draw: (ctx, body) => [
    == Aufgabe #ctx.nr: #title (#ctx.points P.)
    #body
  ],
  body,
)

#let teil(points, solution: none, body) = motif(
  "teil",
  down: (                                                                 // P1 + P4
    show-sol: inherit("show-sol"),
    idx:      scan("teil", "idx", init: 0, i => i + 1),
    label:    combine(inherit("nr"), field("idx"), (nr, i) => str(nr) + _letters.at(i - 1)),
  ),
  up: (points: points),                                                   // P2
  view: (                                                                 // P5 feedback!
    percent: combine(broadcast("klausur", "total"), tot => calc.round(points / tot * 100, digits: 1)),
    info:    combine(field("label"), field("percent"), field("show-sol"), (lbl, pct, ss) => (
      label: lbl, points: points, percent: pct, show-sol: ss,
    )),
  ),
  draw: (ctx, body) => [
    *#ctx.label)* (#points P. / #ctx.percent%): #body
    #if ctx.show-sol and solution != none [ _Lösung: #solution _ ]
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
