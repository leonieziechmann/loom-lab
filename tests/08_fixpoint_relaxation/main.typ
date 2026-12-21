// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-fixpoint-relax>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed
#let v2 = loom.at("comemo-scope", default: false)
#let sc = if v2 { loom.scope } else { none }

// An iterative budget / space allocation solver
// Each section has an ideal size, min size, and priority.
// The injector distributes available budget across sections proportionally.
// Stabilizes in 4 passes.

#let section-block(id, title, ideal-size: 100, min-size: 20, priority: 1, ..body) = managed-motif(
  "section-" + id,
  ..(if v2 { (scope: (sc.get)("scale-factor", default: 1.0)) } else { (:) }),
  measure: (ctx, children) => {
    let scale = ctx.at("scale-factor", default: 1.0)
    let allocated = calc.max(min-size, calc.min(ideal-size, calc.round(ideal-size * scale)))
    let data = (id: id, allocated: allocated, ideal: ideal-size, priority: priority)
    (data, data)
  },
  draw: (ctx, public, view, body) => [
    #block(
      width: 100%,
      stroke: 0.5pt + luma(180),
      inset: 6pt,
      radius: 3pt,
      fill: luma(250),
    )[
      #grid(columns: (1fr, auto),
        [*#title*],
        [#view.allocated pt / #view.ideal pt (scale: #calc.round(ctx.at("scale-factor", default: 1.0), digits: 2))]
      )
      #line(length: 100%, stroke: 0.5pt + luma(200))
      #rect(width: (view.allocated / view.ideal) * 100%, height: 8pt, fill: rgb(60, 120, 220), radius: 2pt)
      #body
    ]
  ],
  body.pos().join()
)

#let target-budget = 650

#let relax-injector = (ctx, payload) => {
  if payload == none or payload.len() == 0 {
    return (scale-factor: 1.0, total-allocated: 0)
  }
  let current-sum = payload.map(item => item.signal.allocated).sum(default: 0)
  let prev-scale = ctx.at("scale-factor", default: 1.0)
  
  if current-sum == 0 {
    return (scale-factor: 1.0, total-allocated: 0)
  }
  
  // Damped relaxation towards target-budget
  let raw-ratio = target-budget / current-sum
  let step = (raw-ratio - 1.0) * 0.5
  let new-scale = calc.max(0.2, calc.min(1.5, prev-scale * (1.0 + step)))
  
  // Quantize to 2 decimal digits for exact fixpoint convergence
  new-scale = calc.round(new-scale, digits: 2)
  
  (
    scale-factor: new-scale,
    total-allocated: current-sum,
  )
}

#weave(
  max-passes: 8,
  injector: relax-injector,
)[
  = Multi-Pass Constraint Relaxation Benchmark
  Target Total Budget: #target-budget pt
  
  #grid(columns: (1fr, 1fr), gutter: 10pt,
    section-block("hero", "Hero Banner & Header", ideal-size: 200, min-size: 80, priority: 3)[
      Key marketing message and primary call to action.
    ],
    section-block("nav", "Navigation Sidebar", ideal-size: 120, min-size: 50, priority: 2)[
      Quick links and section bookmarks.
    ],
    section-block("metrics", "Analytics KPI Grid", ideal-size: 180, min-size: 70, priority: 2)[
      Real-time conversion metrics and user engagement.
    ],
    section-block("feed", "Activity Live Stream", ideal-size: 150, min-size: 40, priority: 1)[
      Recent events and operational notifications.
    ],
    section-block("details", "Financial Breakdown", ideal-size: 160, min-size: 60, priority: 2)[
      Line-item distribution and cost centers.
    ],
    section-block("footer", "Legal & Compliance Footer", ideal-size: 90, min-size: 30, priority: 1)[
      Terms of service, privacy policy, copyright.
    ]
  )
]
