// ==============================================================================
//  Loom v3 Demo 4 · Pre-Guided Sibling Reordering Benchmark (Test-11-Generator!)
// ==============================================================================
// Verwendet exakt denselben Teilprojekt-/Task-DAG-Generator wie `tests/11_local_fixpoint`,
// aber ausgedrueckt mit Loom v3 (`pre.link` + `pre.links` + `schema` + `agg`).
//
// Derselbe Usercode laeuft unter 3 Modi (`--input reorder=...`):
//   - `none`    : Dokumentreihenfolge + automatischer Jacobi-Fixpunkt (wie Loom v2!)
//   - `program` : Pre-Guided Reordering auf Teilprojekt-Ebene (`program`), Tasks lokal als Fixpunkt
//   - `all`     : Pre-Guided Reordering auf BEIDEN Ebenen (`program` + `subproject`) -> 1 Pass!
//
// Knobs (`--input`): seed, subprojects, max-depth, deep-ratio, width, links, link-dir, work, reorder, debug

#import "../../../tests/common.typ" as cm
#import "../loom_v3/lib.typ": schema, scope, agg, pre, post, motif, weave

// --- 1. Identischer Generator & Ground-Truth wie `tests/11_local_fixpoint/local_fixpoint.typ` ---
#let _generate(k) = {
  let s = cm.rng(k.seed)
  let shallow = calc.max(1, calc.div-euclid(k.max-depth, 4))
  let out = ()
  for i in range(k.subprojects) {
    let (s1, deep) = cm.rand-bool(s, k.deep-ratio)
    let (s2, depth) = cm.rand-int(s1, 1, if deep { k.max-depth } else { shallow })
    s = s2
    let levels = ()
    for l in range(depth + 1) {
      let (s5, w) = cm.rand-int(s, calc.max(1, k.width - 1), k.width + 1)
      s = s5
      let tasks = ()
      for j in range(w) {
        let (s7, dur) = cm.rand-int(s, 1, 9)
        s = s7
        let deps = ()
        if l > 0 {
          let prev = levels.at(l - 1)
          let (s8, a) = cm.rand-int(s, 0, prev.len() - 1)
          let (s9, two) = cm.rand-bool(s8, 0.5)
          let (s10, b) = cm.rand-int(s9, 0, prev.len() - 1)
          s = s10
          deps.push(prev.at(a).id)
          if two and b != a { deps.push(prev.at(b).id) }
        }
        tasks.push((id: str(l + 1) + "." + str(j + 1), dur: dur, deps: deps))
      }
      levels.push(tasks)
    }
    out.push((id: "TP " + str(i + 1), depth: depth, levels: levels))
  }
  let ls = cm.rng(k.seed * 31 + 7)
  let n = out.len()
  for i in range(n) {
    let (l1, linked) = cm.rand-bool(ls, k.links)
    let (l2, pick) = if k.link-dir == "back" { cm.rand-int(l1, 0, i - 1) } else { cm.rand-int(l1, i + 1, n - 1) }
    ls = l2
    let candidates = if k.link-dir == "back" { i } else { n - 1 - i }
    out.at(i).insert("link", if linked and candidates > 0 { out.at(pick).id } else { none })
  }
  out
}

#let _expected-summary(sp, offset: 0) = {
  let finish = (:)
  for level in sp.levels {
    for t in level {
      let start = if t.deps.len() == 0 { offset } else { t.deps.map(d => finish.at(d)).fold(0, calc.max) }
      finish.insert(t.id, start + t.dur)
    }
  }
  let ends = finish.values()
  (id: sp.id, duration: ends.fold(0, calc.max), tasks: ends.len(), finish-sum: ends.sum(default: 0))
}

#let _compute-expected(subprojects) = {
  let done = (:)
  let pending = subprojects
  while pending.len() > 0 {
    let rest = ()
    for sp in pending {
      if sp.link == none or sp.link in done {
        let off = if sp.link == none { 0 } else { done.at(sp.link).duration }
        done.insert(sp.id, _expected-summary(sp, offset: off))
      } else {
        rest.push(sp)
      }
    }
    assert(rest.len() < pending.len(), message: "cyclic links")
    pending = rest
  }
  let list = subprojects.map(sp => done.at(sp.id))
  (subprojects: list, total-duration: list.map(x => x.duration).fold(0, calc.max))
}

// --- 2. Loom v3 Schemas & Komponenten ---
#let Program    = schema.schema("program",    total-duration: int, count: int)
#let Subproject = schema.schema("subproject", parents: "program", id: str, duration: int, tasks: int, finish-sum: int)
#let Task       = schema.schema("task",       parents: "subproject", id: str, start: int, end: int)

#let _task-scope = scope.build(scope.get("offset", default: 0))
#let _sp-agg     = agg.build(agg.many(Task, only: ("end",), into: "tasks"))
#let _prog-agg   = agg.build(agg.many(Subproject, into: "subprojects"))

#let _busy-work(n) = {
  let acc = 0
  for i in range(n) { acc += calc.rem(i * 17 + 3, 13) }
  acc
}

#let task-motif(t, work) = motif(
  schema: Task,
  id: t.id,
  pre: if t.deps.len() > 0 {
    pre.build(pre.links(Task, t.deps, field: "end", into: "dep-ends", default: 0))
  } else { pre.empty },
  scope: _task-scope,
  measure: (ctx, _) => {
    if work > 0 { let _ = _busy-work(work) }
    let start = if t.deps.len() == 0 {
      ctx.offset
    } else {
      ctx.at("dep-ends", default: ()).fold(0, calc.max)
    }
    let end = start + t.dur
    ((id: t.id, start: start, end: end),)
  },
  none,
)

#let subproject-motif(sp, work) = motif(
  schema: Subproject,
  id: sp.id,
  pre: if sp.link != none {
    pre.build(pre.link(Subproject, sp.link, field: "duration", into: "offset", default: 0))
  } else { pre.empty },
  scope: scope.build(
    scope.put("offset", scope.from-link("offset", default: 0)),
  ),
  aggregate: _sp-agg,
  measure: (_, kids) => {
    let ends = kids.tasks.map(t => t.end)
    let dur = ends.fold(0, calc.max)
    ((id: sp.id, duration: dur, tasks: ends.len(), finish-sum: ends.sum(default: 0)),)
  },
  {
    for level in sp.levels {
      for t in level { task-motif(t, work) }
    }
  },
)

// --- 3. Ausfuehrung & Verifikation ---
#let knobs = (
  seed:        int(sys.inputs.at("seed", default: "42")),
  subprojects: int(sys.inputs.at("subprojects", default: "40")),
  max-depth:   int(sys.inputs.at("max-depth", default: "8")),
  deep-ratio:  float(sys.inputs.at("deep-ratio", default: "0.25")),
  width:       int(sys.inputs.at("width", default: "3")),
  links:       float(sys.inputs.at("links", default: "0.3")),
  link-dir:    sys.inputs.at("link-dir", default: "back"),
  work:        int(sys.inputs.at("work", default: "0")),
  reorder:     sys.inputs.at("reorder", default: "all"),
  debug:       sys.inputs.at("debug", default: "false") == "true",
)

#let sps = _generate(knobs)
#let expected = _compute-expected(sps)

#let reorder-opt = if knobs.reorder == "all" {
  true
} else if knobs.reorder == "program" {
  "program"
} else {
  false
}

#weave(
  max-passes: 1,
  max-local-passes: 64,
  reorder: reorder-opt,
  debug: knobs.debug,
  motif(
    schema: Program,
    aggregate: _prog-agg,
    measure: (_, kids) => {
      let tot = kids.subprojects.map(x => x.duration).fold(0, calc.max)
      let act = (subprojects: kids.subprojects, total-duration: tot)
      ((total-duration: tot, count: kids.subprojects.len()), act)
    },
    draw: (_, pub, view, _) => [
      = Programmplan (#pub.count Teilprojekte, Gesamtdauer: *#pub.total-duration*, Reorder: `#knobs.reorder`)
      #metadata(expected)<bench-expected>
      #metadata(view)<bench-actual>
    ],
    {
      for sp in sps { subproject-motif(sp, knobs.work) }
    },
  ),
)
