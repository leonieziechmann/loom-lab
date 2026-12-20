// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.4, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Runtime: escalating
 *
 * Loops up to max-passes rounds until neither root context nor any local store
 * changes; runs `complete` for kind-2 entries and Phase 2 `construct` (draw only).
 * Loop bookkeeping (debug rect / handle-nonconvergence) matches current-release.
 *
 * Switches (sys.inputs):
 *   escalation=off         evaluate all participants in every round (no dirty tracking)
 *   escalation-stats=true  emit <loom-escalation-stats> per-round counts
 */
#import "engine.typ"
#import "../../loom/core/context.typ": empty-context, set-system-fields
#import "../../loom/lib/assert.typ": assert-types

#let weave(
  key: <motif>,
  injector: (ctx, payload) => (global: payload),
  debug: false,
  inputs: (:),
  handle-nonconvergence: (ctx, iterations, last-payload, current-payload) => {
    none
  },
  max-passes: 2,
  observer: none,
  director,
) = {
  assert-types(observer, none, array)
  assert-types(director, none, content)

  let base-ctx = empty-context + inputs
  base-ctx = set-system-fields(base-ctx, debug: debug, key: key)
  let measure-base = set-system-fields(base-ctx, pass: "measure")
  let with-stats = sys.inputs.at("escalation-stats", default: "") == "true"
  let full-rounds = sys.inputs.at("escalation", default: "on") == "off"

  // Phase 0
  let tree = engine.preprocess(director, key)
  // The root level holds round participants (kind 0 or 3). A root level with
  // only kind-2 entries is left to the completion step.
  let work = tree.live
  if not work and tree.lazy {
    for x in tree.induced {
      if x != none and x.kind == 3 { work = true; break }
    }
  }

  // Phase 1: rounds over G_ind
  let passes = if max-passes < 1 { 1 } else { max-passes }
  let payload = ()
  let round-ctx = measure-base + injector(measure-base, payload)
  let root-changed = true
  let state = none
  // A store exists in the state tree (set when a store changed; kept). Full
  // rounds read the previous state tree only for its stores, so without
  // stores they evaluate from scratch (eval-fresh) and the old tree is not
  // passed on (it would be hashed once per round).
  let has-stores = false
  let converged-at = none
  let nc = none
  let stats = ()
  for i in range(passes) {
    // The round number (see engine.typ): the statistics fields er/sr/mr, and
    // distinct arguments of the level evaluations in every round.
    let round = if with-stats or full-rounds { i } else { none }
    let (new-payload, new-state, _, dirty) = if not work {
      ((), none, false, false)
    } else if not has-stores {
      // Round 0, and every later round of a document without stores (it
      // only runs when the root context changed).
      engine.eval-fresh(tree.induced, round-ctx, round)
    } else if root-changed or full-rounds {
      engine.eval-full(tree.induced, state, round-ctx, round)
    } else {
      engine.eval-partial(tree.induced, state, round-ctx, false, round)
    }
    state = new-state
    if dirty { has-stores = true }
    if with-stats {
      stats.push((round: i, root-changed: root-changed, ..engine.round-stats(state, i)))
    }

    // Payload sequence of current-release: NC and debug rect.
    let same = new-payload == payload
    if converged-at == none and i > 0 and same and not dirty { converged-at = i }
    if i == passes - 2 and i > 0 and converged-at == none {
      nc = (round-ctx, i + 1, payload, new-payload)
    }

    // The known last round: no injector call, no fixpoint test.
    if i == passes - 1 { break }

    let next-ctx = if same { round-ctx } else { measure-base + injector(measure-base, new-payload) }
    root-changed = if same { false } else { next-ctx != round-ctx }
    // Fixpoint: another round would reproduce the current state tree.
    if not root-changed and not dirty {
      // The payload of the next round would repeat this one.
      if converged-at == none { converged-at = i + 1 }
      break
    }
    payload = new-payload
    round-ctx = next-ctx
  }

  let loop-content = if converged-at != none and converged-at <= passes - 2 {
    if debug { rect(fill: red)[Converged early at pass #converged-at] }
  } else if nc != none {
    [#handle-nonconvergence(..nc)]
  }

  // Completion step: kind-2 entries, once, with the final contexts.
  if tree.lazy { state = engine.complete(tree.induced, state, round-ctx) }

  if with-stats {
    let last = stats.pop()
    last.insert("completion", if tree.lazy { engine.completion-stats(tree.induced, state) } else {
      (evaluated: 0, scope: 0)
    })
    stats.push(last)
    loop-content = [#loop-content#metadata(stats)<loom-escalation-stats>]
  }

  // Phase 2: draw only
  let final-director = engine.construct(tree.skeleton, state, if tree.k1 { round-ctx } else { none })

  if observer == none {
    loop-content
    final-director
  } else {
    let final-observer = ()
    for observer_ in observer {
      let obs = engine.preprocess(observer_, key)
      // Evaluated once with the final context: the payload is not used, so
      // the pruned root level suffices (kind-3 bodies are complete, as in the
      // rounds); stores are not iterated.
      let pruned = engine.prune-level(obs.induced)
      let part = false
      for x in pruned {
        if x != none and x.kind != 2 { part = true; break }
      }
      let obs-state = if part { engine.eval-fresh(pruned, round-ctx, none).at(1) } else { none }
      if obs.lazy { obs-state = engine.complete(pruned, obs-state, round-ctx) }
      final-observer.push(engine.construct(obs.skeleton, obs-state, if obs.k1 { round-ctx } else { none }))
    }
    (director: (loop-content, final-director).join(), observer: final-observer)
  }
}
