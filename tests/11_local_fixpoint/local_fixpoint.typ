// Herkunft: neu in der Bachelorarbeit – Generator der Programmplanung, globale und lokale Formulierung
//   (Abschnitt 5.4, Anhang D.2).
/*
 * ----------------------------------------------------------------------------
 * Benchmark 11: program schedule with local fixpoints ("Programmplanung")
 * File:    code/tests/11_local_fixpoint/local_fixpoint.typ
 * ----------------------------------------------------------------------------
 * A program of S subprojects (Teilprojekte). Every subproject is a small
 * project plan: its tasks (Vorgänge) are arranged in levels 0..d, and a task
 * of level l > 0 depends on one or two tasks of level l - 1 of the same
 * subproject. A task starts when its predecessors are finished, so the
 * schedule (start and end of every task) is a fixpoint: round r fixes the
 * tasks of level r, a subproject of depth d needs d + 1 rounds to compute its
 * schedule and d + 2 rounds to confirm it.
 *
 *   - Programmübersicht (top): drawn by the program motif from its view (one
 *     line per subproject: tasks, depth, duration); emits <bench-actual>.
 *   - Teilprojekte: managed motif "subproject" with a header (duration and
 *     number of tasks from its view), a static description and a task table
 *     (Vorgang | Dauer | Vorgänger | Zeitraum) whose Zeitraum cell is the
 *     reactive element (managed motif "task": start = latest end of its
 *     predecessors, read from `ctx.schedule`).
 *
 * The same data flow in three formulations (knob `mode`):
 *   global  every subproject forwards the end dates of its tasks to the
 *           program, which forwards them to the root. The injector builds the
 *           schedules of all subprojects and every subproject passes its own
 *           one to its tasks. Runs on every engine; every round evaluates the
 *           whole program until the deepest subproject has converged.
 *   local   every subproject keeps the end dates of its tasks in its local
 *           store and passes them to its tasks in the next round. The root
 *           payload never changes. Needs an engine with local stores
 *           (escalating); with escalating evaluation a
 *           subproject is only evaluated while its own schedule changes.
 *   subscribe  data flow as in global, but every motif declares what it
 *           reads (`subscribe`): a subproject its own schedule and the end of
 *           its predecessor (see `links`) from the injected context, a task
 *           the end dates of its predecessors (or the start offset) from the
 *           schedule its subproject passes down, the program nothing. Needs
 *           an engine with subscriptions (the prototype
 *           dbutt-folding-subscription in code/prototypes/).
 *   scope   declarative two-context `scope` bytecode-DSL with local stores and
 *           static `demand` propagation (`comemo-scope` engine).
 *   auto    scope if `"comemo-scope" in loom`, local if `"store" in loom`,
 *           global otherwise (default).
 * All formulations render the same document (bit-identical PDF).
 *
 * Links between subprojects (knob `links`, default 0): a linked subproject
 * starts when its predecessor subproject has finished, i.e. its tasks without
 * predecessor start at the end of that subproject. The end dates travel
 * through the root in every mode (`ends` in the injected context); in mode
 * local a changed end date therefore escalates to the whole document, in
 * mode subscribe it only reaches the successors. `link-dir` says where the
 * predecessor stands in the document: `back` (before the subproject) or
 * `forward` (after it). The plain-Typst version in typst_state.typ uses the
 * same generator; for it the direction matters (see there).
 *
 * Entry points:
 *   render-bench(loom, weave, inputs: sys.inputs, defaults: (:)) -> content
 *   make-bench(loom, ..knobs) -> (doc, injector, max-passes, expected)
 *
 * Knobs (sys.inputs):
 *   seed         PRNG seed (default 42)
 *   subprojects  number of subprojects S (default 40)
 *   max-depth    largest dependency depth D (default 8)
 *   deep-ratio   probability that a subproject is "deep" (depth uniform in
 *                1..D); all others are shallow (depth uniform in
 *                1..max(1, D / 4)); default 0.25
 *   width        tasks per level: uniform in width-1..width+1 (default 3)
 *   context-entries  size of a static lookup table (`ctx.katalog`) that the
 *                injector adds in both modes and no motif reads (default 0).
 *                Simulates bulky data in the context: Typst hashes the
 *                arguments of every closure call, so it makes every scope and
 *                measure call more expensive without changing the output.
 *   links        probability that a subproject has a predecessor subproject
 *                (default 0; drawn from a separate random stream, so the
 *                other knobs give the same subprojects with and without links)
 *   link-dir     back | forward: the predecessor stands before or after the
 *                subproject in the document (default back)
 *   work         loop iterations in the measure function of every task
 *                (default 0); simulates more expensive user code without
 *                changing the output
 *   mode         auto | local | global | subscribe (default auto)
 * `expected` (generator-computed) and `actual` (from the program's view)
 * both hold the duration, task count and sum of end dates per subproject and
 * the program duration; `expected.meta` is informational.
 * ----------------------------------------------------------------------------
 */
#import "../common.typ" as cm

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
  mode: "auto",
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

// Generates the subprojects. Every task is (id, name, dur, deps); `levels`
// holds the tasks of each level.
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
  // Links between subprojects (separate stream: without links the subprojects
  // are the same as before the knob existed).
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

// Generator-side schedule (levels in order): the values Loom must compute.
// Tasks without predecessor start at `offset` (end of the predecessor
// subproject, 0 without link).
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

/// Summaries of all subprojects, in document order (computed predecessors
/// first).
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

// Upper bound of the rounds a chain of linked subprojects needs: the depths
// along the chain plus one round per subproject.
#let _chain-steps(subprojects) = {
  let by-id = subprojects.map(sp => (sp.id, sp)).to-dict()
  let steps(sp) = {
    let own = sp.depth + 1
    if sp.link == none { own } else { own + steps(by-id.at(sp.link)) }
  }
  subprojects.map(steps).fold(0, calc.max)
}

#let _days(n) = if n == 1 { "1 Tag" } else { str(n) + " Tage" }

/// Builds the document. See the file header for the knobs.
///
/// -> dictionary
#let make-bench(loom, ..knobs) = {
  let k = local-defaults + knobs.named()
  assert(
    k.mode in ("auto", "local", "global", "subscribe", "scope"),
    message: "mode must be auto, local, global, subscribe or scope, got " + repr(k.mode),
  )
  assert(k.link-dir in ("back", "forward"), message: "link-dir must be back or forward, got " + repr(k.link-dir))
  let resolved-mode = if k.mode == "auto" {
    if loom.at("comemo-scope", default: false) { "scope" } else if "store" in loom { "local" } else { "global" }
  } else { k.mode }
  let local = resolved-mode == "local"
  let scope-mode = resolved-mode == "scope"
  let uses-local-store = local or scope-mode
  assert(not local or "store" in loom, message: "mode=local needs an engine with local stores (escalating)")
  assert(
    not scope-mode or loom.at("comemo-scope", default: false),
    message: "mode=scope needs an engine with declarative scope DSL (comemo-scope)",
  )
  let subscribe = resolved-mode == "subscribe"
  assert(
    not subscribe or loom.at("subscriptions", default: false),
    message: "mode=subscribe needs an engine with subscriptions (the prototype dbutt-folding-subscription)",
  )
  let sc = if scope-mode { loom.scope } else { none }
  let task-offset-scope = if scope-mode { (sc.build)((sc.get)("offset")) } else { none }
  let sp-unlinked-scope = if scope-mode { (sc.build)((sc.put)("schedule", (sc.from-store)(default: (:)))) } else { none }
  let prog-empty-scope = if scope-mode { sc.empty } else { none }
  // `subscribe` is only passed on to engines that know it.
  let managed = if subscribe { loom.motif.managed } else {
    (name, subscribe: auto, ..args) => (loom.motif.managed)(name, ..args)
  }
  let subprojects = _generate(k)
  let linked = subprojects.any(sp => sp.link != none)

  // Zeitraum cell: start = latest end of the predecessors (`ctx.schedule`).
  let task(t) = managed(
    "task",
    // Reads the end dates of its predecessors from the inherited schedule, or
    // the start offset if it has none.
    subscribe: if t.deps.len() == 0 { (("offset",),) } else { t.deps.map(d => ("schedule", d)) },
    ..(
      if scope-mode {
        (
          scope: if t.deps.len() == 0 {
            task-offset-scope
          } else {
            (sc.build)(t.deps.map(d => (sc.get)("schedule", d)).join())
          },
        )
      } else { (:) }
    ),
    measure: (ctx, children) => {
      let schedule = ctx.at("schedule", default: (:))
      let start = if t.deps.len() == 0 { ctx.at("offset", default: 0) } else { 0 }
      for d in t.deps {
        let f = schedule.at(d, default: 0)
        if f > start { start = f }
      }
      if k.work > 0 {
        // Simulated work; the sum is never negative, so the result is unchanged.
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

  // End of the predecessor subproject (injected `ends`), for linked subprojects.
  let offset(ctx, sp) = if sp.link == none { (:) } else {
    (offset: ctx.at("ends", default: (:)).at(sp.link, default: 0))
  }
  let subproject(sp) = managed(
    "subproject",
    subscribe: (("schedules", sp.id),) + if sp.link == none { () } else { (("ends", sp.link),) },
    scope: if scope-mode {
      if sp.link == none {
        sp-unlinked-scope
      } else {
        (sc.build)(
          (sc.put)("schedule", (sc.from-store)(default: (:))),
          (sc.put)("offset", (sc.from)("ends", sp.link, default: 0)),
        )
      }
    } else if local and sp.link == none {
      // Own schedule of the previous round, from the local store.
      ctx => ctx + (schedule: (loom.store.get)(ctx, default: (:)))
    } else if local {
      ctx => ctx + (schedule: (loom.store.get)(ctx, default: (:))) + offset(ctx, sp)
    } else if sp.link == none {
      // Own schedule of the previous round, from the global state.
      ctx => ctx + (schedule: ctx.at("schedules", default: (:)).at(sp.id, default: (:)))
    } else {
      ctx => ctx + (schedule: ctx.at("schedules", default: (:)).at(sp.id, default: (:))) + offset(ctx, sp)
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
      if uses-local-store {
        (summary, summary, schedule)
      } else {
        (summary + (schedule: schedule), summary)
      }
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
    subscribe: (),
    ..(if scope-mode { (scope: prog-empty-scope) } else { (:) }),
    measure: (ctx, children) => {
      let view = children.map(c => (
        id: c.signal.id,
        duration: c.signal.duration,
        tasks: c.signal.tasks,
        finish-sum: c.signal.finish-sum,
      ))
      if uses-local-store {
        // With links the end dates travel through the root.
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
  let injector = if scope-mode {
    (ctx, payload) => {
      let d = (sc.demand)(ctx)
      let out = if catalog != none and (d == auto or "katalog" in d) { (katalog: catalog) } else { (:) }
      if linked and (d == auto or "ends" in d) {
        let raw-ends = program-signal(payload).map(sp => (sp.id, sp.end)).to-dict()
        let want = if type(d) == dictionary { d.at("ends", default: true) } else { true }
        let ends = if type(want) == dictionary {
          let filtered = (:)
          for id in want.keys() {
            if id in raw-ends { filtered.insert(id, raw-ends.at(id)) }
          }
          filtered
        } else {
          raw-ends
        }
        out.insert("ends", ends)
      }
      out
    }
  } else if local {
    if linked {
      (ctx, payload) => static-ctx + (ends: program-signal(payload).map(sp => (sp.id, sp.end)).to-dict())
    } else {
      (ctx, payload) => static-ctx
    }
  } else {
    (ctx, payload) => {
      let schedules = (:)
      let ends = (:)
      for sp in program-signal(payload) {
        schedules.insert(sp.id, sp.schedule)
        if linked { ends.insert(sp.id, sp.schedule.values().fold(0, calc.max)) }
      }
      static-ctx + (schedules: schedules) + if linked { (ends: ends) } else { (:) }
    }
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
        mode: resolved-mode,
        depths: subprojects.map(sp => sp.depth),
        tasks: summaries.map(v => v.tasks).sum(default: 0),
        links: subprojects.filter(sp => sp.link != none).len(),
      ),
    ),
  )
}

/// Knobs from `inputs` (strings) with the types of the defaults.
///
/// -> dictionary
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

/// Reads the knobs from `inputs`, sets up the page and emits the weave call
/// followed by `metadata(expected) <bench-expected>`.
///
/// -> content
#let render-bench(loom, weave, inputs: sys.inputs, defaults: (:)) = {
  let k = read-knobs(inputs: inputs, defaults: defaults)
  show: cm.bench-page
  cm.emit-bench(weave, make-bench(loom, ..k), force-max-passes: cm.forced-max-passes(inputs))
}
