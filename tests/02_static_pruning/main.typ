// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-static>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed

#let tracker(name, ..body) = managed-motif(
  name,
  measure: (ctx, children) => {
    let s = children.map(c => c.signal).sum(default: 0)
    (s + 1, (count: s + 1))
  },
  draw: (ctx, public, view, body) => [
    #box(stroke: 1pt + red, inset: 4pt)[*#name*: #view.count]
    #body
  ],
  body.pos().join()
)

#weave[
  = Annual Performance Report
  
  #for i in range(120) [
    == Section #i
    Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris.
    
    #grid(columns: (1fr, 1fr, 1fr),
      [Data A #i], [Data B #i], [Data C #i],
      [Val 100], [Val 200], [Val 300]
    )

    #if i == 40 [
      #tracker("mid-tracker")[
        #tracker("sub-tracker-1")[]
        #tracker("sub-tracker-2")[]
      ]
    ]

    #if i == 100 [
      #tracker("end-tracker")[
        #tracker("sub-tracker-3")[]
      ]
    ]
  ]
]
