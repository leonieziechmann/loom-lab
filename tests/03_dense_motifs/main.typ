// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-dense>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed
#let compute-motif = loom.motif.compute
#let data-motif = loom.motif.data

#let counter(name, ..body) = managed-motif(
  name,
  measure: (ctx, children) => {
    let s = children.map(c => c.signal).sum(default: 0)
    (s + 1, (sum: s))
  },
  draw: (ctx, public, view, body) => [
    #block(stroke: 0.5pt + gray, inset: 2pt)[#name: #view.sum #body]
  ],
  body.pos().join()
)

#let leaf(val) = data-motif(
  "leaf",
  measure: ctx => val
)

#weave(max-passes: 4)[
  = Dense Motif Tree Benchmark
  
  #for g in range(8) [
    #counter("group-" + str(g))[
      #grid(columns: 5,
        ..range(10).map(i => [
          #counter("cell-" + str(g) + "-" + str(i))[
            #leaf(i)
            #leaf(i * 2)
          ]
        ])
      )
    ]
  ]
]
