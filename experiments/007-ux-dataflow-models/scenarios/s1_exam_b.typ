// Scenario 1 (Exam: P1+P2+P3+P4+P5) — Model B: Pull-Query / Salsa (`ask`)
#import "../engines/model_b_pull.typ": *

#let _letters = ("a", "b", "c", "d", "e", "f")

// --- Package Components ---

#let klausur(title, show-solutions: false, body) = node(
  "klausur",
  attrs: (
    show-sol: show-solutions,
    total:    ask => ask("points", of: children("aufgabe")).sum(default: 0),
  ),
  draw: (ask, body) => [
    = #title (#ask("total") Punkte)
    #body
    #metadata((
      total:    ask("total"),
      aufgaben: ask("summary", of: children("aufgabe")),
      teile:    ask("info", of: descendants("teil")),
    ))<result>
  ],
  body,
)

// Pure display component: ZERO `attrs` needed!
#let deckblatt() = node(
  "deckblatt",
  draw: (ask, _) => [
    *Deckblatt* (Gesamt: #ask("total", of: ancestor("klausur")) P.)
    #for r in ask("summary", of: all("aufgabe")) [ — Aufgabe #r.nr (#r.title): #r.points P. ]
  ],
  none,
)

#let aufgabe(title, show-solutions: auto, body) = node(
  "aufgabe",
  attrs: (
    show-sol: ask => if show-solutions == auto { ask("show-sol", of: ancestor("klausur")) } else { show-solutions },
    nr:       ask => ask("nr", of: prev("aufgabe"), default: 0) + 1,
    points:   ask => ask("points", of: children("teil")).sum(default: 0),
    summary:  ask => (nr: ask("nr"), title: title, points: ask("points")),
  ),
  draw: (ask, body) => [
    == Aufgabe #ask("nr"): #title (#ask("points") P.)
    #body
  ],
  body,
)

#let teil(points, solution: none, body) = node(
  "teil",
  attrs: (
    points:   points,
    idx:      ask => ask("idx", of: prev("teil"), default: 0) + 1,
    label:    ask => str(ask("nr", of: ancestor("aufgabe"))) + _letters.at(ask("idx") - 1),
    show-sol: ask => ask("show-sol", of: ancestor("aufgabe")),
    percent:  ask => calc.round(points / ask("total", of: ancestor("klausur")) * 100, digits: 1),
    info:     ask => (label: ask("label"), points: points, percent: ask("percent"), show-sol: ask("show-sol")),
  ),
  draw: (ask, body) => [
    *#ask("label"))* (#points P. / #ask("percent")%): #body
    #if ask("show-sol") and solution != none [ _Lösung: #solution _ ]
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
