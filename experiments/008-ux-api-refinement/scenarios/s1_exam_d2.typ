// Scenario 1 (Exam: P1+P2+P3+P4+P5) — Model D2: First-Class Flows ("Schaltplan")
#import "../engines/model_d2_flows.typ": *

#let _letters = ("a", "b", "c", "d", "e", "f")

// === 1. Datenfluss-Schaltplan (das gesamte Paket auf einen Blick!) ===

#let show-sol  = flow-inherit("exam:show-sol", default: false)        // P1 ↓ Vererbung
#let aufg-nr   = flow-counter("exam:aufg-nr")                         // P4 → Zähler 1, 2, ...
#let teil-nr   = flow-counter("exam:teil-nr", per: "aufgabe")         // P4 → Zähler a, b, ... je Aufgabe
#let punkte    = flow-sum("exam:punkte")                              // P2 ↑ liefert subtotal() UND total()!
#let aufgaben  = flow-collect("exam:aufgaben")                        // P5 ✦ Liste fürs Deckblatt
#let teile-out = flow-collect("exam:teile")                           // (nur für Test-Verifikation)

// === 2. Komponenten klinken sich in die Flüsse ein ===

#let klausur(title, show-solutions: false, body) = component(
  "klausur",
  wire: provide(show-sol, show-solutions),
  read: (total: total(punkte)),
  draw: (r, body) => [
    = #title (#r.total Punkte)
    #body
  ],
  body,
)

#let deckblatt() = component(
  "deckblatt",
  read: (total: total(punkte), rows: all-of(aufgaben)),
  draw: (r, _) => [
    *Deckblatt* (Gesamt: #r.total P.)
    #for row in r.rows [ — Aufgabe #row.nr (#row.title): #row.points P. ]
  ],
  none,
)

#let aufgabe(title, show-solutions: auto, body) = component(
  "aufgabe",
  wire: (
    if show-solutions != auto { provide(show-sol, show-solutions) },
    step(aufg-nr),
    emit(aufgaben, derive(
      nr:     here(aufg-nr),
      points: subtotal(punkte),
      d => (nr: d.nr, title: title, points: d.points),
    )),
  ),
  read: (nr: here(aufg-nr), points: subtotal(punkte)),
  draw: (r, body) => [== Aufgabe #r.nr: #title (#r.points P.) #body],
  body,
)

#let teil(points, solution: none, body) = component(
  "teil",
  wire: (
    step(teil-nr),
    emit(punkte, points),
    emit(teile-out, derive(
      nr:  nearest(aufg-nr),
      idx: here(teil-nr),
      tot: total(punkte),
      ss:  current(show-sol),
      d => (
        label:    str(d.nr) + _letters.at(d.idx - 1),
        points:   points,
        percent:  calc.round(points / d.tot * 100, digits: 1),
        show-sol: d.ss,
      ),
    )),
  ),
  read: (
    nr:       nearest(aufg-nr),
    idx:      here(teil-nr),
    total:    total(punkte),
    show-sol: current(show-sol),
  ),
  draw: (r, body) => {
    let label = str(r.nr) + _letters.at(r.idx - 1)
    let pct = calc.round(points / r.total * 100, digits: 1)
    [*#label)* (#points P. / #pct%): #body #if r.show-sol and solution != none [ _Lösung: #solution _ ]]
  },
  body,
)

// === 3. User Document ===

#let _emit-result() = component(
  "__res",
  read: (total: total(punkte), aufgaben: all-of(aufgaben), teile: all-of(teile-out)),
  draw: (r, _) => [#metadata((total: r.total, aufgaben: r.aufgaben, teile: r.teile))<result>],
  none,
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
