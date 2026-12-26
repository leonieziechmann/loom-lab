// Scenario 2 (Project Plan + Forward Links + CPM Backward Pass) — Model D2: First-Class Flows
#import "../engines/model_d2_flows.typ": *

// === 1. Datenfluss-Schaltplan (Topologie & Graph-Kanten auf einen Blick!) ===

#let sp-links   = flow-edges("plan:sp-links")         // P6: gerichtete Kanten Teilprojekt -> Teilprojekt
#let task-deps  = flow-edges("plan:task-deps")        // P6: gerichtete Kanten Task -> Task (gibt incoming & outgoing!)
#let sp-start   = flow-inherit("plan:sp-start")       // P1/P3: Starttag vom Teilprojekt ↓ an Tasks
#let sp-lf      = flow-inherit("plan:sp-lf")          // P1/P3: Spätestes Ende vom Teilprojekt ↓ an Tasks
#let sp-end     = flow-table("plan:sp-end")           // P6: id -> Endtag je Teilprojekt
#let sp-ls      = flow-table("plan:sp-ls")            // P6: id -> Spätester Start je Teilprojekt
#let task-ef    = flow-table("plan:task-ef")          // P6: id -> Frühestes Ende je Task
#let task-ls    = flow-table("plan:task-ls")          // P6: id -> Spätester Start je Task
#let prog-dur   = flow-max("plan:duration")           // P2: Gesamtdauer ↑

#let sp-out     = flow-collect("plan:sp-out")         // (für Übersicht / Test-Verifikation)
#let task-out   = flow-collect("plan:task-out")

// === 2. Komponenten ===

#let program(name, body) = component(
  "program",
  read: (duration: total(prog-dur)),
  draw: (r, body) => [= #name (Gesamtdauer: #r.duration Tage) #body],
  body,
)

#let subproject(id, link: none, body) = component(
  "subproject", id: id,
  wire: (
    if link != none { connect(sp-links, from: link, to: id) },
    // Forward Pass: Start ↓ an Tasks, Ende ↑ in Tabelle & Gesamtdauer
    provide(sp-start, if link == none { 0 } else { lookup(sp-end, link) }),
    publish(sp-end, id, max-in(task-ef)),
    emit(prog-dur, max-in(task-ef)),
    // Backward Pass (CPM): Spätestes Ende ↓ an Tasks, Spätester Start ↑ in Tabelle
    provide(sp-lf, min-or(lookup-many(sp-ls, outgoing(sp-links)), total(prog-dur))),
    publish(sp-ls, id, min-in(task-ls)),
    emit(sp-out, derive(s: own-val(sp-start), e: lookup(sp-end, id), d => (id: id, start: d.s, end: d.e))),
  ),
  read: (start: own-val(sp-start), end: lookup(sp-end, id)),
  draw: (r, body) => [== #id (Tag #r.start–#r.end) #body],
  body,
)

#let task(id, dur, deps: ()) = component(
  "task", id: id,
  wire: (
    connect(task-deps, from: deps, to: id),
    // Forward Pass
    publish(task-ef, id, derive(
      es: if deps.len() == 0 { current(sp-start) } else { max-of(lookup-many(task-ef, deps)) },
      d => d.es + dur,
    )),
    // Backward Pass (CPM via `outgoing(task-deps)` — keine manuelle Backlink-Syntax!)
    publish(task-ls, id, derive(
      lf: min-or(lookup-many(task-ls, outgoing(task-deps)), current(sp-lf)),
      d => d.lf - dur,
    )),
    emit(task-out, derive(
      ef: lookup(task-ef, id),
      ls: lookup(task-ls, id),
      d => {
        let es = d.ef - dur
        let slack = d.ls - es
        (id: id, es: es, ef: d.ef, slack: slack, critical: slack == 0)
      },
    )),
  ),
  read: (ef: lookup(task-ef, id), ls: lookup(task-ls, id)),
  draw: (r, _) => {
    let es = r.ef - dur
    let slack = r.ls - es
    [- *#id*: Tag #es–#r.ef (Puffer: #slack#if slack == 0 [ · *KRITISCH*])]
  },
  none,
)

// === 3. User Document ===

#let _emit-result() = component(
  "__res",
  read: (duration: total(prog-dur), subprojects: all-of(sp-out), tasks: all-of(task-out)),
  draw: (r, _) => [#metadata((duration: r.duration, subprojects: r.subprojects, tasks: r.tasks))<result>],
  none,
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
