// Scenario 2 (Project Plan + Forward Links + CPM Backward Pass: P2+P3+P6) — Model D: Explicit Algebra
#import "../engines/model_d_algebra.typ": *

// --- Package Components ---

#let program(name, body) = motif(
  "program",
  up:   (duration: fold("subproject", "end", ends => ends.fold(0, calc.max))),   // P2
  view: (
    sps:   gather("subproject", "info", xs => xs),                               // P5
    tasks: gather("task", "info", xs => xs),                                     // P5
  ),
  draw: (ctx, body) => [
    = #name (Gesamtdauer: #ctx.duration Tage)
    #body
    #metadata((duration: ctx.duration, subprojects: ctx.sps, tasks: ctx.tasks))<result>
  ],
  body,
)

#let subproject(id, link: none, body) = motif(
  "subproject",
  id: id,
  down: (                                                                        // P3 + P6
    link:  link,
    start: if link == none { 0 } else { dag-ref("subproject", link, "end") },
  ),
  up: (                                                                          // P2 + P3
    end:  fold("task", "ef", efs => efs.fold(0, calc.max)),
    info: combine(field("start"), field("end"), (s, e) => (id: id, start: s, end: e)),
  ),
  view: (                                                                        // CPM backward pass!
    lf: combine(
      backlinks("subproject", "link", "ls", xs => xs),
      broadcast("program", "duration"),
      (succ, dur) => if succ.len() == 0 { dur } else { succ.fold(dur, calc.min) },
    ),
    ls: fold("task", "ls", lss => lss.fold(999999, calc.min)),
  ),
  draw: (ctx, body) => [
    == #id (Tag #ctx.start–#ctx.end)
    #body
  ],
  body,
)

#let task(id, dur, deps: ()) = motif(
  "task",
  id: id,
  down: (deps: deps),
  up: (                                                                          // P1 + P6
    es: if deps.len() == 0 {
      inherit("start")
    } else {
      dag-refs("task", deps, "ef", efs => efs.fold(0, calc.max))
    },
    ef: combine(field("es"), es => es + dur),
  ),
  view: (                                                                        // CPM backward pass!
    lf: combine(
      backlinks("task", "deps", "ls", xs => xs),
      broadcast("subproject", "lf"),
      (succ, sp-lf) => if succ.len() == 0 { sp-lf } else { succ.fold(sp-lf, calc.min) },
    ),
    ls:       combine(field("lf"), lf => lf - dur),
    slack:    combine(field("ls"), field("es"), (ls, es) => ls - es),
    critical: combine(field("slack"), s => s == 0),
    info:     combine(field("es"), field("ef"), field("slack"), field("critical"), (es, ef, sl, cr) => (
      id: id, es: es, ef: ef, slack: sl, critical: cr,
    )),
  ),
  draw: (ctx, _) => [
    - *#id*: Tag #ctx.es–#ctx.ef (Puffer: #ctx.slack#if ctx.critical [ · *KRITISCH*])
  ],
  none,
)

// --- User Document ---

#weave(program("Release 2.0")[
  #subproject("TP-B", link: "TP-A")[
    #task("b1", 4)
    #task("b2", 2)
    #task("b3", 3, deps: ("b1", "b2"))
  ]
  #subproject("TP-A")[
    #task("a1", 3)
    #task("a2", 5, deps: ("a1",))
  ]
  #subproject("TP-C", link: "TP-B")[
    #task("c1", 2)
  ]
])
