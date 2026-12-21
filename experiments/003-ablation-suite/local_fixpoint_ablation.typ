// Benchmark 11 formulated with Minimal `scope` Bytecode-DSL and independent ablation flags:
//   local-fp    : true | false  (local mini-fixpoint via `from-store` inside `eval-node`)
//   auto-chunk  : true | false  (100% transparent B=8 chunking in engine Phase 0/1/2)
//   demand-mask : true | false  (static document-wide `demand` passed to injector)
//   lazy-agg    : true | false  (lazy closure thunks for injector values, forced only on read)
//
// ZERO manual `build-layer`, ZERO `b0/b1` addresses — 100% clean, ergonomic user code!
#import "../../tests/common.typ" as cm
#import "motifs.typ": managed-motif
#import "scope.typ" as sc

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
  // Ablation feature flags (0 or 1 via --input):
  local-fp: 0,
  auto-chunk: 0,
  demand-mask: 0,
  lazy-agg: 0,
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
  let use-local = k.local-fp != 0
  let use-chunk = k.auto-chunk != 0
  let use-demand = k.demand-mask != 0
  let use-lazy = k.lazy-agg != 0

  let managed = managed-motif.with(key: key)
  let subprojects = _generate(k)
  let linked = subprojects.any(sp => sp.link != none)

  let task(t) = managed(
    "task",
    scope: {
      import sc: *
      if t.deps.len() == 0 {
        get("offset", default: 0)
      } else {
        for d in t.deps { get("schedule", d, default: 0) }
      }
    },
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

  let subproject(sp) = {
    let sp-id = sp.id
    let sp-name = sp.name
    let sp-depth = sp.depth
    let sp-link = sp.link
    managed(
      "subproject",
      scope: {
        import sc: *
        if use-local {
          put("schedule", from-store(default: (:)))
        } else {
          put("schedule", from("schedules", sp-id, default: (:)))
        }
        if sp-link == none {
          put("offset", 0)
        } else {
          put("offset", from("ends", sp-link, default: 0))
        }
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
        let summary = (id: sp-id, duration: duration, tasks: children.len(), finish-sum: finish-sum)
        if use-local {
          (summary, summary, schedule)
        } else {
          (summary + (schedule: schedule), summary)
        }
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

  let program = managed(
    "program",
    scope: none,
    measure: (ctx, children) => {
      let view = children.map(c => (
        id: c.signal.id,
        duration: c.signal.duration,
        tasks: c.signal.tasks,
        finish-sum: c.signal.finish-sum,
      ))
      if use-local {
        (if linked { children.map(c => (id: c.signal.id, end: c.signal.duration)) } else { none }, view)
      } else {
        (children.map(c => (id: c.signal.id, schedule: c.signal.schedule)), view)
      }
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

  let build-catalog() = {
    range(k.context-entries).map(i => ("eintrag-" + str(i), (satz: i, einheit: "Tag"))).to-dict()
  }
  // Eager catalog only when neither demand-mask nor lazy-agg skips it!
  let eager-catalog = if k.context-entries > 0 and not use-demand and not use-lazy {
    build-catalog()
  } else { none }

  let program-signal(payload) = {
    for f in payload {
      if type(f) == dictionary and f.at("kind", default: none) == "program" {
        return if f.signal == none { () } else { f.signal }
      }
    }
    ()
  }

  let injector = (ctx, payload, demand: auto) => {
    let want-all = demand == auto
    let res = (:)
    if k.context-entries > 0 {
      if use-demand and not want-all and "katalog" not in demand {
        // Demand-mask skips building unrequested catalog completely!
      } else if use-lazy {
        res.insert("katalog", sc.lazy(() => build-catalog()))
      } else {
        res.insert("katalog", if eager-catalog != none { eager-catalog } else { build-catalog() })
      }
    }

    let sigs = program-signal(payload)
    if use-local {
      if linked {
        let want-ends = if want-all { auto } else { demand.at("ends", default: none) }
        if want-ends != none {
          let ends = (:)
          for sp in sigs {
            if want-ends == auto or want-ends == true or sp.id in want-ends {
              if use-lazy {
                let end-val = sp.end
                ends.insert(sp.id, sc.lazy(() => end-val))
              } else {
                ends.insert(sp.id, sp.end)
              }
            }
          }
          res.insert("ends", ends)
        }
      }
    } else {
      let want-sched = if want-all { auto } else { demand.at("schedules", default: none) }
      let want-ends = if not linked { none } else if want-all { auto } else { demand.at("ends", default: none) }
      let schedules = (:)
      let ends = (:)
      for sp in sigs {
        if want-sched != none and (want-sched == auto or want-sched == true or sp.id in want-sched) {
          schedules.insert(sp.id, sp.schedule)
        }
        if want-ends != none and (want-ends == auto or want-ends == true or sp.id in want-ends) {
          if use-lazy {
            let sched = sp.schedule
            ends.insert(sp.id, sc.lazy(() => sched.values().fold(0, calc.max)))
          } else {
            ends.insert(sp.id, sp.schedule.values().fold(0, calc.max))
          }
        }
      }
      if want-sched != none { res.insert("schedules", schedules) }
      if want-ends != none { res.insert("ends", ends) }
    }
    res
  }

  let summaries = compute-summaries(subprojects)
  (
    doc: program,
    injector: injector,
    max-passes: cm.bench-max-passes(if linked { _chain-steps(subprojects) + 2 } else { k.max-depth }),
    opts: (auto-chunk: use-chunk, demand-mask: use-demand, lazy-agg: use-lazy),
    expected: (
      subprojects: summaries,
      duration: summaries.map(v => v.duration).fold(0, calc.max),
      meta: (
        mode: "exp003",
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
  let b = make-bench(key: key, ..k)
  cm.emit-bench(weave.with(..b.opts), b, force-max-passes: cm.forced-max-passes(inputs))
}
