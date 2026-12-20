// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 7.3, Anhang D.4
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
// Minimal number of evaluations for benchmark 11 (thesis appendix D.4,
// "exakte Abhängigkeiten").
//
// Simulates the rounds of the global formulation without Loom: in round p
// every task reads the end dates of its predecessors from the schedules of
// round p - 1 (round 0: no schedules), every subproject collects the results
// of its tasks and the program those of its subprojects, as in the global
// Weave-Schleife of every engine. The simulation stops after the first round
// in which no result changes (the round that confirms the fixpoint).
//
// Per round it counts the motifs (tasks, subprojects, program)
//   all      evaluated by the global Weave-Schleife (every motif, every round),
//   inputs   whose inputs differ from the previous round (round 1: all):
//            the evaluations an engine with exact dependencies must make
//            (1697 in the thesis). Inputs: task = end dates of its
//            predecessors; subproject = its own schedule of the previous
//            round (scope) and the results of its tasks; program = results
//            of its subprojects. A motif with unchanged inputs returns the
//            same result as before and can be skipped.
//
// Only without links between subprojects (links=0, the default).
// Usage (from the repository root):
//   typst eval --root . --in code/tests/11_local_fixpoint/min_evaluations.typ "query(<min-evaluations>).first().value"
//   python3 code/scripts/min_evaluations_report.py
#import "local_fixpoint.typ": _generate, compute-summaries, local-defaults, read-knobs

#let k = read-knobs()
#let subprojects = _generate(k)
#assert(subprojects.all(sp => sp.link == none), message: "min_evaluations.typ supports links=0 only")

#let run() = {
  let tasks-of(sp) = sp.levels.flatten()
  let prev-sched = (:)   // schedules of round p - 1 (id -> (task id -> finish))
  let prev-in = none     // inputs of round p - 1 per motif key
  let prev-res = none    // results of round p - 1 per motif key
  let rounds = ()
  let p = 0
  while true {
    p += 1
    let res = (:)
    let inp = (:)
    let sched = (:)
    let program-in = ()
    for sp in subprojects {
      let own = prev-sched.at(sp.id, default: (:))
      let s = (:)
      let children = ()
      for t in tasks-of(sp) {
        let reads = t.deps.map(d => own.at(d, default: 0))
        let start = reads.fold(0, calc.max)
        let r = (id: t.id, start: start, finish: start + t.dur)
        inp.insert(sp.id + "/" + t.id, reads)
        res.insert(sp.id + "/" + t.id, r)
        s.insert(t.id, r.finish)
        children.push(r)
      }
      let ends = s.values()
      let summary = (id: sp.id, duration: ends.fold(0, calc.max), tasks: ends.len(),
        finish-sum: ends.sum(default: 0), schedule: s)
      inp.insert(sp.id, (own, children))
      res.insert(sp.id, summary)
      sched.insert(sp.id, s)
      program-in.push(summary)
    }
    inp.insert("program", program-in)
    res.insert("program", program-in)
    let n = res.len()
    let changed-res = if prev-res == none { n } else { res.keys().filter(key => res.at(key) != prev-res.at(key)).len() }
    let changed-in = if prev-in == none { n } else { inp.keys().filter(key => inp.at(key) != prev-in.at(key)).len() }
    rounds.push((all: n, inputs: changed-in))
    if prev-res != none and changed-res == 0 { break }
    prev-sched = sched
    prev-in = inp
    prev-res = res
    assert(p < 100, message: "no fixpoint after 100 rounds")
  }
  // Check against the generator: the last round must hold the expected values.
  let expected = compute-summaries(subprojects)
  let final = subprojects.map(sp => {
    let s = prev-sched.at(sp.id)
    let ends = s.values()
    (id: sp.id, duration: ends.fold(0, calc.max), tasks: ends.len(), finish-sum: ends.sum(default: 0))
  })
  (
    rounds: rounds,
    total: (
      all: rounds.map(r => r.all).sum(),
      inputs: rounds.map(r => r.inputs).sum(),
    ),
    matches-expected: final == expected,
  )
}

#metadata(run())<min-evaluations>
