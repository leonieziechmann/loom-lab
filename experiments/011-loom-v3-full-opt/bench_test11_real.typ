// ==============================================================================
//  Exp 011 · Full Real Test 11 ("Programmplanung") on `engines/loom-v3/`
// ==============================================================================
// Produces a 100% BIT-IDENTICAL PDF to `tests/11_local_fixpoint/main.typ`
// (same generator, same tables, same prose, same page setup, same <bench-actual>
// and <bench-expected>), using Loom v3's 1-Pass WCC-Merkle Reordering (0 injector!).

#import "../../tests/common.typ" as cm
#import "../../tests/11_local_fixpoint/local_fixpoint.typ": _generate, compute-summaries, read-knobs, _days
#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, post, motif, weave

#let Program    = schema.schema("program")
#let Subproject = schema.schema("subproject", parents: "program", id: str, duration: int, tasks: int, finish-sum: int)
#let Task       = schema.schema("task",       parents: "subproject", id: str, start: int, finish: int)

#let _task-offset-scope = scope.build(scope.get("offset"))
#let _sp-unlinked-scope = scope.empty
#let _sp-linked-scope   = scope.build(scope.put("offset", scope.from-link("offset", default: 0)))
#let _sp-agg            = agg.build(agg.many(Task, field: "finish", into: "finishes"))
#let _prog-agg          = agg.build(agg.many(Subproject, into: "sps"))

#let _task-draw(ctx, pub, view, body) = [Tag #(view.start + 1)#sym.dash.en#view.finish]

#let _task-measure(t-id, t-dur, has-deps, work) = (ctx, _) => {
  let start = if not has-deps {
    ctx.at("offset", default: 0)
  } else {
    ctx.at("dep-ends", default: ()).fold(0, calc.max)
  }
  if work > 0 {
    let w = 0
    for i in range(work) { w += calc.rem(i * 7 + start, 13) }
    if w < 0 { start += 1 }
  }
  let r = (id: t-id, start: start, finish: start + t-dur)
  (r, r)
}

#let _sp-measure(sp-id) = (_, kids) => {
  let finishes = kids.finishes
  let duration = 0
  let finish-sum = 0
  for f in finishes {
    if f > duration { duration = f }
    finish-sum += f
  }
  let summary = (id: sp-id, duration: duration, tasks: finishes.len(), finish-sum: finish-sum)
  (summary, summary)
}

#let _sp-draw(sp-id, sp-name, sp-depth, sp-link) = (ctx, pub, view, body) => [
  == #sp-id: #sp-name
  Dauer #_days(view.duration) #sym.dot.c #view.tasks Vorgänge #sym.dot.c Abhängigkeitstiefe #sp-depth#if sp-link != none [ #sym.dot.c beginnt nach #sp-link]

  #body
]

#let _build-task(t, work) = motif(
  schema: Task,
  id: t.id,
  pre: if t.deps.len() > 0 {
    pre.build(pre.links(Task, t.deps, field: "finish", into: "dep-ends", default: 0))
  } else { pre.empty },
  scope: if t.deps.len() == 0 { _task-offset-scope } else { scope.empty },
  measure: _task-measure(t.id, t.dur, t.deps.len() > 0, work),
  draw: _task-draw,
  none,
)

#let _build-sp(sp, work) = motif(
  schema: Subproject,
  id: sp.id,
  pre: if sp.link != none {
    pre.build(pre.link(Subproject, sp.link, field: "duration", into: "offset", default: 0))
  } else { pre.empty },
  scope: if sp.link != none { _sp-linked-scope } else { _sp-unlinked-scope },
  aggregate: _sp-agg,
  measure: _sp-measure(sp.id),
  draw: _sp-draw(sp.id, sp.name, sp.depth, sp.link),
  [
    #sp.desc

    #table(
      columns: (auto, 1fr, auto, auto, auto),
      stroke: 0.4pt + luma(170),
      inset: 3pt,
      table.header([*Nr.*], [*Vorgang*], [*Dauer*], [*Vorgänger*], [*Zeitraum*]),
      ..sp.levels.flatten().map(t => (
        [#t.id],
        [#t.name],
        [#_days(t.dur)],
        [#if t.deps.len() == 0 [#sym.dash.en] else [#t.deps.join(", ")]],
        _build-task(t, work),
      )).flatten()
    )
  ],
)

#let k = read-knobs(inputs: sys.inputs)
#show: cm.bench-page
#let subprojects = _generate(k)
#let summaries = compute-summaries(subprojects)
#let expected = (
  subprojects: summaries,
  duration: summaries.map(v => v.duration).fold(0, calc.max),
  meta: (
    mode: "loom-v3",
    depths: subprojects.map(sp => sp.depth),
    tasks: summaries.map(v => v.tasks).sum(default: 0),
    links: subprojects.filter(sp => sp.link != none).len(),
  ),
)

#weave(
  max-passes: 1,
  reorder: true,
  motif(
    schema: Program,
    aggregate: _prog-agg,
    measure: (_, kids) => (none, kids.sps),
    draw: (_, _, view, body) => {
      let duration = view.map(v => v.duration).fold(0, calc.max)
      [
        = Programmplanung
        Das Programm umfasst #view.len() Teilprojekte mit zusammen #view.map(v => v.tasks).sum(default: 0) Vorgängen.
        Die Teilprojekte laufen parallel; das längste bestimmt die Gesamtdauer von *#_days(duration)*.

        #table(
          columns: (auto, 1fr, auto, auto),
          stroke: 0.4pt + luma(170),
          inset: 3pt,
          table.header([*Teilprojekt*], [*Thema*], [*Vorgänge*], [*Dauer*]),
          ..view
            .zip(subprojects)
            .map(((v, sp)) => ([#v.id], [#sp.name], [#v.tasks], [#_days(v.duration)]))
            .flatten()
        )
        #cm.emit-actual((subprojects: view, duration: duration))
        #body
      ]
    },
    subprojects.map(sp => _build-sp(sp, k.work)).join(),
  ),
)
#[#metadata(expected) <bench-expected>]
