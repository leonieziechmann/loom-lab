// Scenario 2 (Project Plan + Forward Links + CPM Backward Pass: P2+P3+P6) — Model B: Pull (`ask`)
#import "../engines/model_b_pull.typ": *

// --- Package Components ---

#let program(name, body) = node(
  "program",
  attrs: (
    duration: ask => ask("end", of: children("subproject")).fold(0, calc.max),
  ),
  draw: (ask, body) => [
    = #name (Gesamtdauer: #ask("duration") Tage)
    #body
    #metadata((
      duration:    ask("duration"),
      subprojects: ask("info", of: children("subproject")),
      tasks:       ask("info", of: descendants("task")),
    ))<result>
  ],
  body,
)

#let subproject(id-val, link: none, body) = node(
  "subproject",
  id: id-val,
  attrs: (
    link:  link,
    start: ask => if link == none { 0 } else { ask("end", of: id("subproject", link)) },
    end:   ask => ask("ef", of: children("task")).fold(0, calc.max),
    lf:    ask => {
      let succ = ask("ls", of: backlinks("subproject", "link"))
      let dur = ask("duration", of: ancestor("program"))
      if succ.len() == 0 { dur } else { succ.fold(dur, calc.min) }
    },
    ls:    ask => ask("ls", of: children("task")).fold(999999, calc.min),
    info:  ask => (id: id-val, start: ask("start"), end: ask("end")),
  ),
  draw: (ask, body) => [
    == #id-val (Tag #ask("start")–#ask("end"))
    #body
  ],
  body,
)

#let task(id-val, dur, deps: ()) = node(
  "task",
  id: id-val,
  attrs: (
    deps: deps,
    es:   ask => if deps.len() == 0 {
      ask("start", of: ancestor("subproject"))
    } else {
      ask("ef", of: ids("task", deps)).fold(0, calc.max)
    },
    ef:       ask => ask("es") + dur,
    lf:       ask => {
      let succ = ask("ls", of: backlinks("task", "deps"))
      let sp-lf = ask("lf", of: ancestor("subproject"))
      if succ.len() == 0 { sp-lf } else { succ.fold(sp-lf, calc.min) }
    },
    ls:       ask => ask("lf") - dur,
    slack:    ask => ask("ls") - ask("es"),
    critical: ask => ask("slack") == 0,
    info:     ask => (id: id-val, es: ask("es"), ef: ask("ef"), slack: ask("slack"), critical: ask("critical")),
  ),
  draw: (ask, _) => [
    - *#id-val*: Tag #ask("es")–#ask("ef") (Puffer: #ask("slack")#if ask("critical") [ · *KRITISCH*])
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
