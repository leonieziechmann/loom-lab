// Herkunft: neu in der Bachelorarbeit – Prototyp mit Subscriptions für den Vorversuch im Ausblick
//   (Abschnitt 8.3).
/*
 * Runtime Engine: Escalating Fixpoint Evaluation with Subscriptions
 * (experimental proof of concept, see engine.typ and
 * sections/06-evaluation/entwicklung/dbutt-folding-subscription.md)
 */
#import "engine.typ"
#import "../../loom/core/context.typ": empty-context, set-system-fields

// Splits the injector result into the root context every motif inherits and
// the injected values that motifs subscribe to. Injectors may return the whole
// context they received plus new keys (like `ctx + (global: payload)`), so
// only keys whose value differs from `base` count as injected; they are
// removed from the root context. System fields always stay in the root
// context.
#let _split(base, raw) = {
  let root = base
  let inj = (:)
  for (k, v) in raw {
    if k == "sys" {
      root.insert("sys", v)
      continue
    }
    if base.at(k, default: none) == v { continue }
    inj.insert(k, v)
    let _ = root.remove(k, default: none)
  }
  (root, inj)
}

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
  let base-ctx = empty-context + inputs
  base-ctx = set-system-fields(base-ctx, debug: debug, key: key)
  let measure-ctx = set-system-fields(base-ctx, pass: "measure")

  let (induced-subgraph, annotated-tree, subscriptions) = engine.preprocess-tree(director, key: key)
  // Every declared subscription path (grouped); the runtime compares the
  // injected values at these paths after each round.
  let paths = subscriptions.groups

  // Rounds as in dbutt-folding-escalating: round 0 evaluates every motif, each
  // further round only the dirty subtrees. The injected context (injector
  // output) is kept apart from the inherited context. When it changes, the
  // runtime compares every subscription path and the next round evaluates
  // only the motifs whose subscribed values changed (plus the motifs with
  // `subscribe: auto`), instead of the whole document. The loop stops at the
  // fixpoint (neither the injected context nor a local store changed) or
  // after max-passes rounds.
  //
  // Experiment switches (command line inputs):
  //   escalation-stats=true  prepend metadata <loom-escalation-stats> with the
  //                          number of evaluated motifs and callback calls per round
  //   escalation=off         evaluate every motif in every round (the inputs
  //                          are still restricted to the subscribed values, so
  //                          Typst's cache can answer unchanged motifs)
  let with-stats = sys.inputs.at("escalation-stats", default: "") == "true"
  let full-rounds = sys.inputs.at("escalation", default: "on") == "off"
  let stats = ()
  let payload = ()
  let (root-ctx, inj) = _split(measure-ctx, injector(measure-ctx, payload))
  let root-changed = true
  let delta = (any: false, groups: (:), force: full-rounds)
  let state = none
  let passes = if max-passes < 1 { 1 } else { max-passes }
  for i in range(passes) {
    let (new-state, new-payload, dirty) = engine.evaluate-round(
      root-ctx,
      induced-subgraph,
      state,
      root-changed,
      i,
      metadata(inj),
      delta,
    )
    state = new-state
    if with-stats {
      stats.push((
        round: i,
        root-changed: delta.any,
        changed-paths: engine.count(delta.groups),
        ..engine.round-stats(state, i),
      ))
    }

    let (next-root, next-inj) = if new-payload == payload { (root-ctx, inj) } else {
      _split(measure-ctx, injector(measure-ctx, new-payload))
    }
    let inj-changed = next-inj != inj
    let next-root-changed = next-root != root-ctx

    // Fixpoint: another round would reproduce the current state tree.
    if not inj-changed and not next-root-changed and not dirty { break }

    if i == passes - 1 {
      if passes > 1 {
        [#handle-nonconvergence(root-ctx + inj, i + 1, payload, new-payload)]
      }
      break
    }

    let changed-paths = if inj-changed { engine.diff(next-inj, inj, paths) } else { (:) }
    delta = (any: inj-changed, groups: changed-paths, force: full-rounds)
    root-changed = next-root-changed
    payload = new-payload
    root-ctx = next-root
    inj = next-inj
  }

  let final-director = engine.construct(annotated-tree, state, ctx: root-ctx, inj: metadata(inj))
  if with-stats {
    final-director = [#metadata(stats)<loom-escalation-stats>#final-director]
  }

  if observer == none {
    final-director
  } else {
    let final-observer = observer.map(observer_ => {
      let (induced-subgraph: obs-induced, annotated-tree: obs-annotated, ..) = engine.preprocess-tree(observer_, key: key)
      let (obs-state, ..) = engine.evaluate-round(
        root-ctx,
        obs-induced,
        none,
        true,
        0,
        metadata(inj),
        (any: false, groups: (:), force: false),
      )
      engine.construct(obs-annotated, obs-state, ctx: root-ctx, inj: metadata(inj))
    })

    (director: final-director, observer: final-observer)
  }
}
