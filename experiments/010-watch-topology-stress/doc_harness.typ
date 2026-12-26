// ==============================================================================
//  Exp 010 · Watch Topology-Stress Document Harness (3 Engines, 11 Live Edits!)
// ==============================================================================
// Runs the EXACT SAME S=80 Program DAG + sidecar edit mutations (`state.typ`) across:
//   - `fixpoint` : Comemo-First B=8 Merkle Fixpoint (Loom v2 gold standard)
//   - `wcc`      : Comemo-First WCC-Merkle Reordering (Loom v3 production design)
//   - `naive`    : Exp-009 Global-Table Reordering (demonstrates watch cache trap!)

#import "../../tests/common.typ" as cm
#import "engine_wcc.typ" as wcc
#import "../009-loom-v3-stages/loom_v3/lib.typ" as v3
#import "state.typ": cfg

// --- 1. Deterministic Base DAG Generator (same structure as Test 11) ---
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

  // Optional 50% storm: rewire every even-indexed subproject with a second stream
  if c.storm-half {
    let alt = _gen-links(sps.len(), ids, c.link-seed + 999, c.links, c.link-dir)
    for i in range(sps.len()) {
      if calc.rem(i, 2) == 0 { links.at(i) = alt.at(i) }
    }
  }

  // Apply targeted link overrides (add, flip, cycle) and duration bumps BEFORE pure insert
  for i in range(sps.len()) {
    let id = sps.at(i).id
    let lk = c.link-overrides.at(id, default: "__keep__")
    let final-lk = if lk == "__keep__" { links.at(i) } else { lk }
    sps.at(i).insert("link", final-lk)

    let bump = c.dur-bumps.at(id, default: 0)
    if bump != 0 {
      sps.at(i).levels.at(0).at(0).dur += bump
    }
  }

  // Optional PURE structural insert near beginning (shifts doc indices 3..80, leaves existing links intact!)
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
    if rest.len() == pending.len() { return none } // cycle
    pending = rest
  }
  let list = subprojects.map(sp => done.at(sp.id))
  (subprojects: list, total-duration: list.map(x => x.duration).fold(0, calc.max))
}

// --- 2. Memoized Per-Subproject Builders (so unchanged SPs keep identical Content HashLock!) ---
// Note: Top-level closures keep stable spans & avoid recreating closures per task/SP!
#let _wcc-task-measure(t-id, t-dur, has-deps) = (ctx, _) => {
  let start = if not has-deps {
    ctx.at("offset", default: 0)
  } else {
    ctx.at("dep-ends", default: ()).fold(0, calc.max)
  }
  ((id: t-id, start: start, end: start + t-dur),)
}

#let _wcc-sp-scope(env, links) = (links, (offset: links.at("offset", default: 0)))

#let _wcc-sp-measure(sp-id) = (_, kids) => {
  let ends = kids.map(t => t.end)
  let dur = ends.fold(0, calc.max)
  ((id: sp-id, duration: dur, tasks: ends.len(), finish-sum: ends.sum(default: 0)),)
}

#let _wcc-prog-measure(_, kids) = {
  let tot = kids.map(x => x.duration).fold(0, calc.max)
  let act = (subprojects: kids, total-duration: tot)
  ((total-duration: tot, count: kids.len()), act)
}

#let _build-wcc-task(t) = wcc.motif(
  kind: "task",
  id: t.id,
  links: if t.deps.len() > 0 {
    ((op: "links", kind: "task", targets: t.deps, field: "end", into: "dep-ends", default: 0),)
  } else { () },
  measure: _wcc-task-measure(t.id, t.dur, t.deps.len() > 0),
  none,
)

#let _build-wcc-sp(sp) = wcc.motif(
  kind: "subproject",
  id: sp.id,
  links: if sp.link != none {
    ((op: "link", kind: "subproject", target: sp.link, field: "duration", into: "offset", default: 0),)
  } else { () },
  scope-fn: _wcc-sp-scope,
  agg-kind: "task",
  measure: _wcc-sp-measure(sp.id),
  {
    for level in sp.levels {
      for t in level { _build-wcc-task(t) }
    }
  },
)

// --- Exp-009 Naive Reorder Builders (global nodes-box + pre-box) ---
#let _v3-Program    = v3.schema.schema("program",    total-duration: int, count: int)
#let _v3-Subproject = v3.schema.schema("subproject", parents: "program", id: str, duration: int, tasks: int, finish-sum: int)
#let _v3-Task       = v3.schema.schema("task",       parents: "subproject", id: str, start: int, end: int)
#let _v3-task-scope = v3.scope.build(v3.scope.get("offset", default: 0))
#let _v3-sp-scope   = v3.scope.build(v3.scope.put("offset", v3.scope.from-link("offset", default: 0)))
#let _v3-sp-agg     = v3.agg.build(v3.agg.many(_v3-Task, only: ("end",), into: "tasks"))
#let _v3-prog-agg   = v3.agg.build(v3.agg.many(_v3-Subproject, into: "subprojects"))

#let _build-v3-sp(sp) = v3.motif(
  schema: _v3-Subproject,
  id: sp.id,
  pre: if sp.link != none {
    v3.pre.build(v3.pre.link(_v3-Subproject, sp.link, field: "duration", into: "offset", default: 0))
  } else { v3.pre.empty },
  scope: _v3-sp-scope,
  aggregate: _v3-sp-agg,
  measure: (_, kids) => {
    let ends = kids.tasks.map(t => t.end)
    ((id: sp.id, duration: ends.fold(0, calc.max), tasks: ends.len(), finish-sum: ends.sum(default: 0)),)
  },
  {
    for level in sp.levels {
      for t in level {
        v3.motif(
          schema: _v3-Task,
          id: t.id,
          pre: if t.deps.len() > 0 {
            v3.pre.build(v3.pre.links(_v3-Task, t.deps, field: "end", into: "dep-ends", default: 0))
          } else { v3.pre.empty },
          scope: _v3-task-scope,
          measure: (ctx, _) => {
            let start = if t.deps.len() == 0 { ctx.offset } else { ctx.at("dep-ends", default: ()).fold(0, calc.max) }
            ((id: t.id, start: start, end: start + t.dur),)
          },
          none,
        )
      }
    }
  },
)

// --- 3. Execute selected engine ---
#let engine-name = sys.inputs.at("engine", default: "wcc")
#let sps = _build-sps(cfg)
#let expected = if cfg.has-cycle { none } else { _compute-expected(sps) }
#let max-loc = if cfg.has-cycle { 6 } else { 32 }

#if engine-name == "naive" [
  #v3.weave(
    max-passes: 1,
    max-local-passes: max-loc,
    reorder: true,
    debug: false,
    v3.motif(
      schema: _v3-Program,
      aggregate: _v3-prog-agg,
      measure: (_, kids) => {
        let tot = kids.subprojects.map(x => x.duration).fold(0, calc.max)
        ((total-duration: tot, count: kids.subprojects.len()), (subprojects: kids.subprojects, total-duration: tot))
      },
      draw: (_, pub, view, _) => [
        = Watch Stress (`naive`, step: `#cfg.step`, S=#pub.count, dur=#pub.total-duration)
        #if expected != none { assert(view == expected, message: "Parity mismatch in naive at " + cfg.step) }
      ],
      { for sp in sps { _build-v3-sp(sp) } },
    ),
  )
] else [
  #wcc.weave(
    mode: engine-name,
    max-local: max-loc,
    wcc.motif(
      kind: "program",
      agg-kind: "subproject",
      measure: _wcc-prog-measure,
      draw: (_, pub, view, _) => [
        = Watch Stress (`#engine-name`, step: `#cfg.step`, S=#pub.count, dur=#pub.total-duration)
        #if expected != none { assert(view == expected, message: "Parity mismatch in " + engine-name + " at " + cfg.step) }
      ],
      { for sp in sps { _build-wcc-sp(sp) } },
    ),
  )
]
