// Scenario 2 (Project Plan + Forward Links + CPM Backward Pass) — Model A2: Typed Entities
#import "../engines/model_a2_entities.typ": *

// === 1. Schemas (every field is a typed handle!) ===

#let Program    = schema("program",    "duration")
#let Subproject = schema("subproject", "link", "start", "end", "lf", "ls", "info")
#let Task       = schema("task",       "deps", "es", "ef", "lf", "ls", "slack", "critical", "info")

// === 2. Components (coarse forward/backward blocks — plain Typst inside!) ===

#let program(name, body) = entity(
  Program,
  attrs: (duration: max-of(children(Subproject.end))),
  draw:  (self, body) => [= #name (Gesamtdauer: #self.duration Tage) #body],
  body,
)

#let subproject(id, link: none, body) = entity(
  Subproject, id: id,
  attrs: (
    link:  link,
    start: if link == none { 0 } else { by-id(Subproject.end, link) },
    end:   max-of(children(Task.ef)),
    ls:    min-of(children(Task.ls), default: 0),
    lf:    compute(
      succ: referring(Subproject.ls, via: Subproject.link),
      dur:  ancestor(Program.duration),
      d => if d.succ.len() == 0 { d.dur } else { d.succ.fold(d.dur, calc.min) },
    ),
    info:  compute(s: own("start"), e: own("end"), d => (id: id, start: d.s, end: d.e)),
  ),
  draw: (self, body) => [== #id (Tag #self.start–#self.end) #body],
  body,
)

#let task(id, dur, deps: ()) = entity(
  Task, id: id,
  attrs: (deps: deps),
  derive: (
    // Forward Pass: frühester Start & frühestes Ende
    fields(("es", "ef"),
      es: if deps.len() == 0 { ancestor(Subproject.start) } else { max-of(by-ids(Task.ef, deps)) },
      d => (es: d.es, ef: d.es + dur),
    ),
    // Backward Pass (CPM): spätestes Ende, Puffer & Kritischer Pfad in EINEM Block!
    fields(("lf", "ls", "slack", "critical", "info"),
      es:      own("es"),
      ef:      own("ef"),
      succ-ls: referring(Task.ls, via: Task.deps),
      sp-lf:   ancestor(Subproject.lf),
      d => {
        let lf = if d.succ-ls.len() == 0 { d.sp-lf } else { d.succ-ls.fold(d.sp-lf, calc.min) }
        let ls = lf - dur
        let slack = ls - d.es
        let critical = slack == 0
        (
          lf: lf, ls: ls, slack: slack, critical: critical,
          info: (id: id, es: d.es, ef: d.ef, slack: slack, critical: critical),
        )
      },
    ),
  ),
  draw: (self, _) => [- *#id*: Tag #self.es–#self.ef (Puffer: #self.slack#if self.critical [ · *KRITISCH*])],
  none,
)

// === 3. User Document (Forward-Link: TP-B stands BEFORE TP-A!) ===

#let _emit-result() = view(
  duration:    first(Program.duration),
  subprojects: all(Subproject.info),
  tasks:       all(Task.info),
  d => [#metadata(d)<result>],
)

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
  #_emit-result()
])
