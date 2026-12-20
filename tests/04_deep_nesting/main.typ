// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-deep>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed

#let nest(level, max-level) = {
  if level >= max-level {
    managed-motif(
      "leaf",
      measure: (ctx, children) => (1, (level: level)),
      draw: (ctx, public, view, body) => [Leaf (lvl: #view.level)],
      none
    )
  } else {
    managed-motif(
      "node-" + str(level),
      measure: (ctx, children) => {
        let s = children.map(c => c.signal).sum(default: 0)
        (s * 2 + 1, (level: level, sum: s))
      },
      draw: (ctx, public, view, body) => [
        #block(inset: (left: 4pt), stroke: (left: 1pt + blue))[
          Lvl #view.level (sum: #view.sum):
          #body
        ]
      ],
      nest(level + 1, max-level)
    )
  }
}

#weave(max-passes: 3)[
  = Deep Nesting Benchmark (Depth 20)
  #nest(1, 20)
]
