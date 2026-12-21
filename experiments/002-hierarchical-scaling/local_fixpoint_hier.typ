// Benchmark 11 formulated with Balanced B-ary Hierarchy + Merkle-Boxed Context.
// Exact same PRNG, subprojects, tasks, links, summaries, and BIT-IDENTICAL PDF
// as `tests/11_local_fixpoint/local_fixpoint.typ`!
#import "../../tests/common.typ" as cm
#import "motifs.typ": managed-motif, from

#let local-defaults = (
  seed: 42,
  subprojects: 40,
  max-depth: 8,
  deep-ratio: 0.25,
  width: 3,
  context-entries: 0,
  links: 0.0,
  link-dir: "back",
  work: 0,
  fanout: 8,
  strategy: "comemo", // "comemo" | "pruned"
)

#let _topics = (
  "Datenmigration", "Schnittstellen", "Berechtigungskonzept", "Reporting", "Mobile App",
  "Rechenzentrum", "Schulungen", "Qualitätssicherung", "Archivierung", "Kundenportal",
  "Zahlungsverkehr", "Stammdaten", "Monitoring", "Netzwerk", "Dokumentenmanagement",
  "Lagerverwaltung", "Personalwesen", "Controlling", "Service-Desk", "Web-Relaunch",
)

#let _activities = (
  "Analyse", "Konzeption", "Feinkonzept", "Prototyp", "Umsetzung", "Datenübernahme",
  "Integrationstest", "Lasttest", "Abnahme", "Schulung", "Pilotbetrieb", "Rollout",
  "Dokumentation", "Nachbesserung", "Freigabe", "Migration", "Review", "Betriebsübergabe",
)

#let _generate(k) = {
  let s = cm.rng(k.seed)
  let shallow = calc.max(1, calc.div-euclid(k.max-depth, 4))
  let out = ()
  for i in range(k.subprojects) {
    let (s1, deep) = cm.rand-bool(s, k.deep-ratio)
    let (s2, depth) = cm.rand-int(s1, 1, if deep { k.max-depth } else { shallow })
    let (s3, topic) = cm.rand-pick(s2, _topics)
    let (s4, desc) = cm.filler-paragraph(s3, sentences: 2)
    s = s4
    let levels = ()
    for l in range(depth + 1) {
      let (s5, w) = cm.rand-int(s, calc.max(1, k.width - 1), k.width + 1)
      s = s5
      let tasks = ()
      for j in range(w) {
        let (s6, act) = cm.rand-pick(s, _activities)
        let (s7, dur) = cm.rand-int(s6, 1, 9)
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
        tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))
      }
      levels.push(tasks)
    }
    out.push((id: "TP " + str(i + 1), name: topic, depth: depth, desc: desc, levels: levels))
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

#let _summary(sp, offset: 0) = {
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

#let compute-summaries(subprojects) = {
  let done = (:)
  let pending = subprojects
  while pending.len() > 0 {
    let rest = ()
    for sp in pending {
      if sp.link == none or sp.link in done {
        let off = if sp.link == none { 0 } else { done.at(sp.link).duration }
        done.insert(sp.id, _summary(sp, offset: off))
      } else {
        rest.push(sp)
      }
    }
    assert(rest.len() < pending.len(), message: "cyclic links between subprojects")
    pending = rest
  }
  subprojects.map(sp => done.at(sp.id))
}

#let _chain-steps(subprojects) = {
  let by-id = subprojects.map(sp => (sp.id, sp)).to-dict()
  let steps(sp) = {
    let own = sp.depth + 1
    if sp.link == none { own } else { own + steps(by-id.at(sp.link)) }
  }
  subprojects.map(steps).fold(0, calc.max)
}

#let _days(n) = if n == 1 { "1 Tag" } else { str(n) + " Tage" }

// Splits an array into at most `fanout` balanced contiguous groups.
#let _partition(items, fanout) = {
  let n = items.len()
  let g = calc.min(fanout, n)
  let base = calc.quo(n, g)
  let rem = calc.rem(n, g)
  let out = ()
  let pos = 0
  for i in range(g) {
    let sz = base + if i < rem { 1 } else { 0 }
    out.push(items.slice(pos, pos + sz))
    pos += sz
  }
  out
}

// Assigns every subproject its hierarchical Merkle address `(b0, b1, ..., sp.id)`
// matching the exact balanced B-ary tree structure.
#let _assign-addrs(items, fanout, prefix) = {
  if items.len() <= fanout {
    let m = (:)
    for sp in items {
      m.insert(sp.id, prefix + (sp.id,))
    }
    return m
  }
  let m = (:)
  for (i, grp) in _partition(items, fanout).enumerate() {
    let k = "b" + str(i)
    for (id, addr) in _assign-addrs(grp, fanout, prefix + (k,)) {
      m.insert(id, addr)
    }
  }
  m
}

// Flattens a hierarchical tree of summary chunks (only called ONCE in program.draw!).
#let _collect-summaries(node) = {
  let v = if type(node) == content and node.func() == metadata { node.value } else { node }
  if type(v) == array {
    let out = ()
    for x in v {
      for s in _collect-summaries(x) { out.push(s) }
    }
    return out
  }
  (v,)
}

#let _collect-rows(node) = {
  let v = if type(node) == content and node.func() == metadata { node.value } else { node }
  if type(v) == array and v.len() > 0 and type(v.at(0)) == content and v.at(0).func() == metadata {
    let out = ()
    for x in v {
      for r in _collect-rows(x) { out.push(r) }
    }
    return out
  }
  v
}

#let make-bench(key: <bench-suite>, ..knobs) = {
  let k = local-defaults + knobs.named()
  let managed = managed-motif.with(key: key)
  let subprojects = _generate(k)
  let linked = subprojects.any(sp => sp.link != none)
  let fanout = calc.max(2, k.fanout)
  let addr-by-id = _assign-addrs(subprojects, fanout, ())

  let task(t) = managed(
    "task",
    get: if t.deps.len() == 0 { (("offset",),) } else { t.deps.map(d => ("schedule", d)) },
    measure: (ctx, children) => {
      let schedule = ctx.at("schedule", default: (:))
      let start = if t.deps.len() == 0 { ctx.at("offset", default: 0) } else { 0 }
      for d in t.deps {
        let f = schedule.at(d, default: 0)
        if f > start { start = f }
      }
      if k.work > 0 {
        let w = 0
        for i in range(k.work) { w += calc.rem(i * 7 + start, 13) }
        if w < 0 { start += 1 }
      }
      let r = (id: t.id, start: start, finish: start + t.dur)
      (r, r)
    },
    draw: (ctx, public, view, body) => [Tag #(view.start + 1)#sym.dash.en#view.finish],
    none,
  )

  // Note: Separate `sp-id` and `sp-name` from `sp.desc` so a pure text edit in `sp.desc`
  // doesn't unnecessarily invalidate `measure`! (Same semantics, cleaner closure capture.)
  let subproject(sp) = {
    let sp-id = sp.id
    let sp-name = sp.name
    let sp-depth = sp.depth
    let sp-link = sp.link
    let my-addr = addr-by-id.at(sp-id)
    let link-addr = if sp-link == none { none } else { addr-by-id.at(sp-link) }
    managed(
      "subproject",
      get: (),
      put: (
        schedule: from(("schedules",) + my-addr, default: (:)),
        offset: if link-addr == none { 0 } else { from(("ends",) + link-addr, default: 0) },
      ),
      measure: (ctx, children) => {
        let schedule = (:)
        let duration = 0
        let finish-sum = 0
        for c in children {
          let t = c.signal
          schedule.insert(t.id, t.finish)
          if t.finish > duration { duration = t.finish }
          finish-sum += t.finish
        }
        let summary = (id: sp-id, duration: duration, tasks: children.len(), finish-sum: finish-sum)
        let row = ([#sp-id], [#sp-name], [#children.len()], [#_days(duration)])
        (
          (
            key: sp-id,
            sched: schedule,
            end: duration,
            duration: duration,
            tasks: children.len(),
            summaries: metadata(summary),
            rows: metadata(row),
          ),
          summary,
        )
      },
      draw: (ctx, public, view, body) => [
        == #sp-id: #sp-name
        Dauer #_days(view.duration) #sym.dot.c #view.tasks Vorgänge #sym.dot.c Abhängigkeitstiefe #sp-depth#if sp-link != none [ #sym.dot.c beginnt nach #sp-link]

        #body
      ],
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
            task(t),
          )).flatten()
        )
      ],
    )
  }

  // Recursive balanced B-ary layer builder!
  // Each layer aggregates <= `fanout` children into ONE `metadata`-boxed Merkle node
  // for `schedules`, `ends`, `summaries`, and `rows`, and claims `box-watch` on its
  // owned `("schedules", ..prefix)` bucket so its parent passes that box in O(1)!
  let build-layer(items, prefix) = {
    if items.len() <= fanout {
      return items.map(subproject).join()
    }
    let children-content = ()
    for (i, grp) in _partition(items, fanout).enumerate() {
      let bk = "b" + str(i)
      let child-prefix = prefix + (bk,)
      let inner = build-layer(grp, child-prefix)
      let layer = managed(
        "layer",
        get: (),
        box-watch: (("schedules",) + child-prefix,),
        measure: (ctx, children) => {
          let sched = (:)
          let ends = (:)
          let max-dur = 0
          let sum-tasks = 0
          let sum-boxes = ()
          let row-boxes = ()
          for c in children {
            let s = c.signal
            sched.insert(s.key, s.sched)
            if linked { ends.insert(s.key, s.end) }
            if s.duration > max-dur { max-dur = s.duration }
            sum-tasks += s.tasks
            sum-boxes.push(s.summaries)
            row-boxes.push(s.rows)
          }
          (
            (
              key: bk,
              sched: metadata(sched),
              end: if linked { metadata(ends) } else { none },
              duration: max-dur,
              tasks: sum-tasks,
              summaries: metadata(sum-boxes),
              rows: metadata(row-boxes),
            ),
            none,
          )
        },
        draw: (ctx, public, view, body) => body,
        inner,
      )
      children-content.push(layer)
    }
    children-content.join()
  }

  let program = managed(
    "program",
    get: (),
    box-watch: (("schedules",),) + if linked { (("ends",),) } else { () },
    measure: (ctx, children) => {
      let sched = (:)
      let ends = (:)
      let max-dur = 0
      let sum-tasks = 0
      let sum-boxes = ()
      let row-boxes = ()
      for c in children {
        let s = c.signal
        sched.insert(s.key, s.sched)
        if linked { ends.insert(s.key, s.end) }
        if s.duration > max-dur { max-dur = s.duration }
        sum-tasks += s.tasks
        sum-boxes.push(s.summaries)
        row-boxes.push(s.rows)
      }
      // Return ONE `metadata`-boxed payload so `eq-box` checks fixpoint convergence in O(1)!
      let top = metadata((schedules: sched, ends: ends))
      let view = (
        duration: max-dur,
        tasks: sum-tasks,
        count: subprojects.len(),
        summaries: metadata(sum-boxes),
        rows: metadata(row-boxes),
      )
      (top, view)
    },
    draw: (ctx, public, view, body) => {
      let all-summaries = _collect-summaries(view.summaries)
      let all-rows = _collect-rows(view.rows)
      [
        = Programmplanung
        Das Programm umfasst #view.count Teilprojekte mit zusammen #view.tasks Vorgängen.
        Die Teilprojekte laufen parallel; das längste bestimmt die Gesamtdauer von *#_days(view.duration)*.

        #table(
          columns: (auto, 1fr, auto, auto),
          stroke: 0.4pt + luma(170),
          inset: 3pt,
          table.header([*Teilprojekt*], [*Thema*], [*Vorgänge*], [*Dauer*]),
          ..all-rows
        )
        #cm.emit-actual((subprojects: all-summaries, duration: view.duration))
        #body
      ]
    },
    build-layer(subprojects, ()),
  )

  let catalog = if k.context-entries > 0 {
    range(k.context-entries).map(i => ("eintrag-" + str(i), (satz: i, einheit: "Tag"))).to-dict()
  } else { none }
  let static-ctx = if catalog == none { (:) } else { (katalog: catalog) }

  // O(1) injector: unboxes the single root Merkle payload (zero O(S) loop!!).
  let injector = (ctx, payload) => {
    if payload.len() == 0 {
      return static-ctx + (schedules: (:)) + if linked { (ends: (:)) } else { (:) }
    }
    let top = payload.at(0).signal.value
    static-ctx + (schedules: top.schedules) + if linked { (ends: top.ends) } else { (:) }
  }

  let summaries = compute-summaries(subprojects)
  (
    doc: program,
    injector: injector,
    max-passes: cm.bench-max-passes(if linked { _chain-steps(subprojects) + 2 } else { k.max-depth }),
    strategy: k.strategy,
    expected: (
      subprojects: summaries,
      duration: summaries.map(v => v.duration).fold(0, calc.max),
      meta: (
        mode: "hier-" + k.strategy,
        depths: subprojects.map(sp => sp.depth),
        tasks: summaries.map(v => v.tasks).sum(default: 0),
        links: subprojects.filter(sp => sp.link != none).len(),
      ),
    ),
  )
}

#let read-knobs(inputs: sys.inputs, defaults: (:)) = {
  let d = local-defaults + defaults
  let k = (:)
  for (key, v0) in d {
    let raw = inputs.at(key, default: none)
    let v = if raw == none or raw == "" { v0 } else if type(v0) == int { int(raw) } else if type(v0) == float {
      float(raw)
    } else { raw }
    k.insert(key, v)
  }
  k.subprojects = calc.max(1, k.subprojects)
  k.max-depth = calc.max(1, k.max-depth)
  k.width = calc.max(1, k.width)
  k.deep-ratio = calc.clamp(k.deep-ratio, 0.0, 1.0)
  k.context-entries = calc.max(0, k.context-entries)
  k.links = calc.clamp(float(k.links), 0.0, 1.0)
  k.work = calc.max(0, k.work)
  k.fanout = calc.max(2, k.fanout)
  k
}

#let render-bench(weave, key: <bench-suite>, inputs: sys.inputs, defaults: (:)) = {
  let k = read-knobs(inputs: inputs, defaults: defaults)
  show: cm.bench-page
  let b = make-bench(key: key, ..k)
  cm.emit-bench(weave.with(strategy: b.strategy), b, force-max-passes: cm.forced-max-passes(inputs))
}
