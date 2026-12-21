// Benchmark 11 formulated with Comemo-First `get`/`put` two-context scope.
// Exact same generator, PRNG, document layout, and expected values as
// `tests/11_local_fixpoint/local_fixpoint.typ` for bit-identical PDF comparison.
#import "../../tests/common.typ" as cm
#import "motifs.typ": managed-motif, from, put-fn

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
  put-mode: "decl", // "decl" (declarative `from`) | "fn" (`put-fn` via eval-scope)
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

#let make-bench(key: <bench-suite>, ..knobs) = {
  let k = local-defaults + knobs.named()
  let managed = managed-motif.with(key: key)
  let subprojects = _generate(k)
  let linked = subprojects.any(sp => sp.link != none)

  // Task leaf: `get` ONLY its 1-2 predecessor finish times (or `offset`), `put: none`!
  // Self-ctx is literally `(schedule: ("1.1": 4))` or `(offset: 0)` — zero bloat!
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

  // Subproject: TWO SEPARATE CONTEXTS!
  //   - `get: ()` -> `self-ctx` for `measure` and `draw` is EMPTY `(:)`!
  //   - `put`: builds `child-ctx` (`schedule`, `offset`) from ONLY `("schedules", sp.id)` and `("ends", sp.link)`!
  let subproject(sp) = managed(
    "subproject",
    get: (),
    put: if k.put-mode == "decl" {
      (
        schedule: from(("schedules", sp.id), default: (:)),
        offset: if sp.link == none { 0 } else { from(("ends", sp.link), default: 0) },
      )
    } else {
      put-fn(
        get: (("schedules", sp.id),) + if sp.link == none { () } else { (("ends", sp.link),) },
        keys: ("schedule", "offset"),
        ctx => (
          schedule: ctx.at("schedules", default: (:)).at(sp.id, default: (:)),
          offset: if sp.link == none { 0 } else { ctx.at("ends", default: (:)).at(sp.link, default: 0) },
        ),
      )
    },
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
      let summary = (id: sp.id, duration: duration, tasks: children.len(), finish-sum: finish-sum)
      (summary + (schedule: schedule), summary)
    },
    draw: (ctx, public, view, body) => [
      == #sp.id: #sp.name
      Dauer #_days(view.duration) #sym.dot.c #view.tasks Vorgänge #sym.dot.c Abhängigkeitstiefe #sp.depth#if sp.link != none [ #sym.dot.c beginnt nach #sp.link]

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

  let program = managed(
    "program",
    get: (),
    measure: (ctx, children) => {
      let view = children.map(c => (
        id: c.signal.id,
        duration: c.signal.duration,
        tasks: c.signal.tasks,
        finish-sum: c.signal.finish-sum,
      ))
      (children.map(c => (id: c.signal.id, schedule: c.signal.schedule)), view)
    },
    draw: (ctx, public, view, body) => {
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
    subprojects.map(subproject).join(),
  )

  let catalog = if k.context-entries > 0 {
    range(k.context-entries).map(i => ("eintrag-" + str(i), (satz: i, einheit: "Tag"))).to-dict()
  } else { none }
  let static-ctx = if catalog == none { (:) } else { (katalog: catalog) }
  let program-signal(payload) = {
    for f in payload {
      if type(f) == dictionary and f.at("kind", default: none) == "program" { return f.signal }
    }
    ()
  }
  let injector = (ctx, payload) => {
    let schedules = (:)
    let ends = (:)
    for sp in program-signal(payload) {
      schedules.insert(sp.id, sp.schedule)
      if linked { ends.insert(sp.id, sp.schedule.values().fold(0, calc.max)) }
    }
    static-ctx + (schedules: schedules) + if linked { (ends: ends) } else { (:) }
  }

  let summaries = compute-summaries(subprojects)
  (
    doc: program,
    injector: injector,
    max-passes: cm.bench-max-passes(if linked { _chain-steps(subprojects) + 2 } else { k.max-depth }),
    expected: (
      subprojects: summaries,
      duration: summaries.map(v => v.duration).fold(0, calc.max),
      meta: (
        mode: "comemo-get-put-" + k.put-mode,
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
  k
}

#let render-bench(weave, key: <bench-suite>, inputs: sys.inputs, defaults: (:)) = {
  let k = read-knobs(inputs: inputs, defaults: defaults)
  show: cm.bench-page
  cm.emit-bench(weave, make-bench(key: key, ..k), force-max-passes: cm.forced-max-passes(inputs))
}
