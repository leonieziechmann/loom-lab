// ==============================================================================
//  Loom v3 Demo 2 · Klausur (Pre-Counter + Agg-Sum + Post-Feedback & Deckblatt)
// ==============================================================================
// Demonstriert den 3-Stufen-Fluss in 1 Pass:
//   Pre:        fortlaufende Aufgabennummer (`pre.counter`)
//   Intertwine: `agg.sum` summiert Teilaufgaben -> Aufgabe -> Klausur
//   Post:       `post.ancestor` liefert Klausur-Summe fuer %-Anteil; `post.all` fuellt Deckblatt!

#import "../loom_v3/lib.typ": schema, scope, agg, pre, post, motif, weave

#let Klausur     = schema.schema("klausur",     total: int)
#let Aufgabe     = schema.schema("aufgabe",     parents: "klausur", nr: int, title: str, pts: int)
#let Teilaufgabe = schema.schema("teilaufgabe", parents: "aufgabe", pts: int)
#let Deckblatt   = schema.schema("deckblatt",   parents: "klausur")

#let deckblatt() = motif(
  schema: Deckblatt,
  post: post.build(
    post.ancestor(Klausur, field: "total", into: "total"),
    post.all(Aufgabe, scope: Klausur, into: "aufgaben"),
  ),
  draw: (ctx, _, _, _) => [
    == Notenspiegel (Deckblatt — 1 Pass via `post.all`!)
    #for a in ctx.aufgaben [
      - Aufgabe #a.nr (#a.title): #a.pts Pkt. (#calc.round(a.pts / ctx.total * 100, digits: 1) %)
    ]
    *Gesamt: #ctx.total Punkte*
    #metadata((total: ctx.total, aufgaben: ctx.aufgaben))<exam-result>
  ],
  none,
)

#let teilaufgabe(pts, body) = motif(
  schema: Teilaufgabe,
  measure: (_, _) => ((pts: pts),),
  draw: (_, pub, _, body) => [- #body (#pub.pts Pkt.)],
  body,
)

#let aufgabe(title, body) = motif(
  schema: Aufgabe,
  pre: pre.build(pre.counter(Aufgabe, per: Klausur, into: "nr")),
  aggregate: agg.build(agg.sum(Teilaufgabe, "pts", into: "pts")),
  post: post.build(
    post.compute(
      post.ancestor(Klausur, field: "total"),
      total => total,
      into: "klausur-total",
    ),
  ),
  measure: (ctx, kids) => ((nr: ctx.nr, title: title, pts: kids.pts),),
  draw: (ctx, pub, _, body) => {
    let pct = calc.round(pub.pts / ctx.klausur-total * 100, digits: 1)
    [=== Aufgabe #pub.nr: #pub.title (#pub.pts / #ctx.klausur-total Pkt. = #pct %)
     #body]
  },
  body,
)

#let klausur(title, body) = weave(
  max-passes: 1,
  debug: true,
  motif(
    schema: Klausur,
    aggregate: agg.build(agg.sum(Aufgabe, "pts", into: "total")),
    measure: (_, kids) => ((total: kids.total),),
    draw: (_, pub, _, body) => [
      = #title (#pub.total Punkte)
      #body
    ],
    body,
  ),
)

#klausur("Algorithmen & Datenstrukturen")[
  #deckblatt()
  #aufgabe("Baeume")[
    #teilaufgabe(4)[AVL-Rotation]
    #teilaufgabe(6)[B-Baum-Split]
  ]
  #aufgabe("Graphen")[
    #teilaufgabe(5)[Topologische Sortierung]
    #teilaufgabe(10)[Dijkstra-Beweis]
  ]
  #aufgabe("Dynamische Programmierung")[
    #teilaufgabe(15)[Rucksackproblem]
  ]
]
