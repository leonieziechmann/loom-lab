// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 7.4, Anhang D.2
//  KI      : In Zusammenarbeit von Mensch und KI erstellt (Mischform).
// ==============================================================================
/*
 * Benchmark 11 in plain Typst (`state` + `context` instead of Loom)
 * Entry: `tests/11_local_fixpoint/state.typ`
 *
 *   granularity=subproject  one state per subproject; links cost layout iterations via `final()`
 *   granularity=document    one state for the whole document; any edit invalidates all context blocks
 *
 * Emits <bench-actual> and <bench-expected> like the Loom version.
 */
#import "../common.typ" as cm
#import "local_fixpoint.typ": _days, _generate, compute-summaries, read-knobs

#let render-state(inputs: sys.inputs) = {
  let k = read-knobs(inputs: inputs, defaults: (granularity: "subproject"))
  assert(
    k.granularity in ("subproject", "document"),
    message: "granularity must be subproject or document, got " + repr(k.granularity),
  )
  assert(k.link-dir in ("back", "forward"), message: "link-dir must be back or forward, got " + repr(k.link-dir))
  let per-sp = k.granularity == "subproject"
  let subprojects = _generate(k)
  let index = subprojects.enumerate().map(((i, sp)) => (sp.id, i)).to-dict()

  // subproject: value (off: start of the tasks without predecessor, fin: end dates)
  // document:   value ("TP 1/1.1": end date, ..., "end/TP 1": end of TP 1, "off/TP 2": ...)
  let st-sp(id) = state("lf11-" + id, (off: 0, fin: (:)))
  let st-doc = state("lf11", (:))

  // End dates of the tasks of `sp` in the final state (inside context).
  let finals(sp) = if per-sp {
    let v = st-sp(sp.id).final()
    sp.levels.flatten().map(t => v.fin.at(t.id, default: 0))
  } else {
    let v = st-doc.final()
    sp.levels.flatten().map(t => v.at(sp.id + "/" + t.id, default: 0))
  }

  // Start of the tasks without predecessor: end of the predecessor subproject.
  let offset-update(sp) = if sp.link == none { none } else if per-sp {
    context {
      let e = st-sp(sp.link).final().fin.values().fold(0, calc.max)
      st-sp(sp.id).update(v => {
        v.insert("off", e)
        v
      })
    }
  } else if index.at(sp.link) < index.at(sp.id) {
    // The predecessor's updates come first: read its end in the update function.
    st-doc.update(v => {
      v.insert("off/" + sp.id, v.at("end/" + sp.link, default: 0))
      v
    })
  } else {
    context {
      let e = st-doc.final().at("end/" + sp.link, default: 0)
      st-doc.update(v => {
        v.insert("off/" + sp.id, e)
        v
      })
    }
  }

  // Zeitraum cell: update the end date, then show the period.
  let task-cell(sp, t) = if per-sp {
    let s = st-sp(sp.id)
    [#s.update(v => {
        let start = if t.deps.len() == 0 { v.off } else { t.deps.map(d => v.fin.at(d)).fold(0, calc.max) }
        v.fin.insert(t.id, start + t.dur)
        v
      })#context {
        let fin = s.get().fin.at(t.id)
        [Tag #(fin - t.dur + 1)#sym.dash.en#fin]
      }]
  } else {
    [#st-doc.update(v => {
        let start = if t.deps.len() == 0 { v.at("off/" + sp.id, default: 0) } else {
          t.deps.map(d => v.at(sp.id + "/" + d)).fold(0, calc.max)
        }
        let fin = start + t.dur
        v.insert(sp.id + "/" + t.id, fin)
        v.insert("end/" + sp.id, calc.max(v.at("end/" + sp.id, default: 0), fin))
        v
      })#context {
        let fin = st-doc.get().at(sp.id + "/" + t.id)
        [Tag #(fin - t.dur + 1)#sym.dash.en#fin]
      }]
  }

  let section(sp) = [
    == #sp.id: #sp.name
    #offset-update(sp)#context {
      let fs = finals(sp)
      [Dauer #_days(fs.fold(0, calc.max)) #sym.dot.c #fs.len() Vorgänge #sym.dot.c Abhängigkeitstiefe #sp.depth#if sp.link != none [ #sym.dot.c beginnt nach #sp.link]]
    }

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
        task-cell(sp, t),
      )).flatten()
    )
  ]

  let overview = context {
    let view = subprojects.map(sp => {
      let fs = finals(sp)
      (id: sp.id, duration: fs.fold(0, calc.max), tasks: fs.len(), finish-sum: fs.sum(default: 0))
    })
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
    ]
  }

  let summaries = compute-summaries(subprojects)
  show: cm.bench-page
  overview
  subprojects.map(section).join()
  [#metadata((
      subprojects: summaries,
      duration: summaries.map(v => v.duration).fold(0, calc.max),
      meta: (
        mode: "typst-state/" + k.granularity,
        depths: subprojects.map(sp => sp.depth),
        tasks: summaries.map(v => v.tasks).sum(default: 0),
        links: subprojects.filter(sp => sp.link != none).len(),
      ),
    )) <bench-expected>]
}
