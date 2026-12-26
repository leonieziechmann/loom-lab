// Scenario 2 (Project Plan + Forward Links + CPM Backward Pass: P2+P3+P6) — Model A: Cells
#import "../engines/model_a_cells.typ": *

// --- Package Components ---

#let program(name, body) = node(
  "program",
  attrs: (
    duration: cell(children("subproject", "end"), ends => ends.fold(0, calc.max)),
    sps:      cell(children("subproject", "info"), xs => xs),
    tasks:    cell(descendants("task", "info"), xs => xs),
  ),
  draw: (self, body) => [
    = #name (Gesamtdauer: #self.duration Tage)
    #body
    #metadata((duration: self.duration, subprojects: self.sps, tasks: self.tasks))<result>
  ],
  body,
)

#let subproject(id, link: none, body) = node(
  "subproject",
  id: id,
  attrs: (
    link:  link,
    // Forward pass (P3 split: start ↓, end ↑)
    start: if link == none { 0 } else { from(ref("subproject", link, "end")) },
    end:   cell(children("task", "ef"), efs => efs.fold(0, calc.max)),
    // Backward pass (CPM via reverse backlinks!)
    lf:    cell(
      backlinks("subproject", "link", "ls"),
      ancestor("program", "duration"),
      (succ-ls, dur) => if succ-ls.len() == 0 { dur } else { succ-ls.fold(dur, calc.min) },
    ),
    ls:    cell(children("task", "ls"), lss => lss.fold(999999, calc.min)),
    info:  cell(self("start"), self("end"), (s, e) => (id: id, start: s, end: e)),
  ),
  draw: (self, body) => [
    == #id (Tag #self.start–#self.end)
    #body
  ],
  body,
)

#let task(id, dur, deps: ()) = node(
  "task",
  id: id,
  attrs: (
    deps: deps,
    // Forward pass
    es:   if deps.len() == 0 {
      from(ancestor("subproject", "start"))
    } else {
      cell(refs("task", deps, "ef"), efs => efs.fold(0, calc.max))
    },
    ef:   cell(self("es"), es => es + dur),
    // Backward pass (CPM)
    lf:   cell(
      backlinks("task", "deps", "ls"),
      ancestor("subproject", "lf"),
      (succ-ls, sp-lf) => if succ-ls.len() == 0 { sp-lf } else { succ-ls.fold(sp-lf, calc.min) },
    ),
    ls:       cell(self("lf"), lf => lf - dur),
    slack:    cell(self("ls"), self("es"), (ls, es) => ls - es),
    critical: cell(self("slack"), s => s == 0),
    info:     cell(self("es"), self("ef"), self("slack"), self("critical"), (es, ef, sl, cr) => (
      id: id, es: es, ef: ef, slack: sl, critical: cr,
    )),
  ),
  draw: (self, _) => [
    - *#id*: Tag #self.es–#self.ef (Puffer: #self.slack#if self.critical [ · *KRITISCH*])
  ],
  none,
)

// --- User Document (Notice Forward-Link: TP-B appears BEFORE TP-A!) ---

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
