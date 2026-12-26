// ==============================================================================
//  Exp 011 · Watch Topology-Stress Harness on Production `engines/loom-v3/`
// ==============================================================================
// Runs the EXACT SAME 11-step isolated live `typst watch` stress sequence as
// Exp 010 so we can measure the exact impact of our v3 optimizations:
//   - Topology-vs.-Payload-Split (`_kahn-small` & `_plan-wcc-topo` -> 0 ms on value edits!)
//   - Inline Leaves inside chunks & WCCs (zero extra `Route::within` frame!)
//   - `(0,) * n` array repeat & zero-closure `_run-agg`!

#import "../../tests/common.typ" as cm
#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, post, motif, weave
#import "state.typ": cfg

#let _gen-base-subprojects(seed, S, max-depth, deep-ratio, width) = {
  let s = cm.rng(seed)
  let shallow = calc.max(1, calc.div-euclid(max-depth, 4))
  let out = ()
  for i in range(S) {
    let (s1, deep) = cm.rand-bool(s, deep-ratio)
    let (s2, depth) = cm.rand-int(s1, 1, if deep { max-depth } else { shallow })
    s = s2
    let levels = ()
    for l in range(depth + 1) {
      let (s5, w) = cm.rand-int(s, calc.max(1, width - 1), width + 1)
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
  out
}

#let _gen-links(n, sp-ids, link-seed, link-prob, link-dir) = {
  let ls = cm.rng(link-seed)
  let links = ()
  for i in range(n) {
    let (l1, linked) = cm.rand-bool(ls, link-prob)
    let (l2, pick) = if link-dir == "back" { cm.rand-int(l1, 0, i - 1) } else { cm.rand-int(l1, i + 1, n - 1) }
    ls = l2
    let candidates = if link-dir == "back" { i } else { n - 1 - i }
    links.push(if linked and candidates > 0 { sp-ids.at(pick) } else { none })
  }
  links
}

#let _build-sps(c) = {
  let sps = _gen-base-subprojects(c.seed, c.S, 8, 0.25, 3)
  let ids = sps.map(x => x.id)
  let links = _gen-links(sps.len(), ids, c.link-seed, c.links, c.link-dir)

  if c.storm-half {
    let alt = _gen-links(sps.len(), ids, c.link-seed + 999, c.links, c.link-dir)
    for i in range(sps.len()) {
      if calc.rem(i, 2) == 0 { links.at(i) = alt.at(i) }
    }
  }

  for i in range(sps.len()) {
    let id = sps.at(i).id
    let lk = c.link-overrides.at(id, default: "__keep__")
    let final-lk = if lk == "__keep__" { links.at(i) } else { lk }
    sps.at(i).insert("link", final-lk)

    let bump = c.dur-bumps.at(id, default: 0)
    if bump != 0 { sps.at(i).levels.at(0).at(0).dur += bump }
  }

  if c.insert-extra {
    let extra = (
      id: "TP NEW",
      depth: 1,
      link: none,
      levels: (
        ((id: "1.1", dur: 4, deps: ()), (id: "1.2", dur: 3, deps: ())),
        ((id: "2.1", dur: 5, deps: ("1.1", "1.2")),),
      ),
    )
    sps = sps.slice(0, 3) + (extra,) + sps.slice(3)
  }
  sps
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
    if rest.len() == pending.len() { return none }
    pending = rest
  }
  let list = subprojects.map(sp => done.at(sp.id))
  (subprojects: list, total-duration: list.map(x => x.duration).fold(0, calc.max))
}

// --- Hoisted Loom v3 Schemas, Scopes & Aggregators (O(1) reuse!) ---
#let Program    = schema.schema("program",    total-duration: int, count: int)
#let Subproject = schema.schema("subproject", parents: "program", id: str, duration: int, tasks: int, finish-sum: int)
#let Task       = schema.schema("task",       parents: "subproject", id: str, start: int, end: int)

#let _task-scope = scope.build(scope.get("offset"))
#let _sp-scope   = scope.build(scope.put("offset", scope.from-link("offset", default: 0)))
#let _sp-agg     = agg.build(agg.many(Task, field: "end", into: "ends"))
#let _prog-agg   = agg.build(agg.many(Subproject, into: "sps"))

#let _task-measure(t-id, t-dur, has-deps) = (ctx, _) => {
  let start = if not has-deps {
    ctx.at("offset", default: 0)
  } else {
    ctx.at("dep-ends", default: ()).fold(0, calc.max)
  }
  ((id: t-id, start: start, end: start + t-dur),)
}

#let _sp-measure(sp-id) = (_, kids) => {
  let ends = kids.ends
  let dur = ends.fold(0, calc.max)
  ((id: sp-id, duration: dur, tasks: ends.len(), finish-sum: ends.sum(default: 0)),)
}

#let _prog-measure(_, kids) = {
  let sps = kids.sps
  let tot = sps.map(x => x.duration).fold(0, calc.max)
  ((total-duration: tot, count: sps.len()), (subprojects: sps, total-duration: tot))
}

#let _build-task(t) = motif(
  schema: Task,
  id: t.id,
  pre: if t.deps.len() > 0 {
    pre.build(pre.links(Task, t.deps, field: "end", into: "dep-ends", default: 0))
  } else { pre.empty },
  scope: _task-scope,
  measure: _task-measure(t.id, t.dur, t.deps.len() > 0),
  none,
)

#let _build-sp(sp) = motif(
  schema: Subproject,
  id: sp.id,
  pre: if sp.link != none {
    pre.build(pre.link(Subproject, sp.link, field: "duration", into: "offset", default: 0))
  } else { pre.empty },
  scope: _sp-scope,
  aggregate: _sp-agg,
  measure: _sp-measure(sp.id),
  {
    for level in sp.levels {
      for t in level { _build-task(t) }
    }
  },
)

#let reorder-opt = sys.inputs.at("reorder", default: "true") == "true"
#let sps = _build-sps(cfg)
#let expected = if cfg.has-cycle { none } else { _compute-expected(sps) }
#let max-loc = if cfg.has-cycle { 6 } else { 32 }

#weave(
  reorder: reorder-opt,
  max-local-passes: max-loc,
  motif(
    schema: Program,
    aggregate: _prog-agg,
    measure: _prog-measure,
    draw: (_, pub, view, _) => [
      = Loom v3 Watch Stress (step: `#cfg.step`, S=#pub.count, dur=#pub.total-duration)
      #if expected != none { assert(view == expected, message: "Parity mismatch at " + cfg.step) }
    ],
    { for sp in sps { _build-sp(sp) } },
  ),
)
