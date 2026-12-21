// Experiment 003: Modular Ablation Runtime (`weave`)

#import "engine.typ"
#import "../../loom/core/context.typ": empty-context, set-system-fields

#let weave(
  key: <motif>,
  injector: (ctx, payload) => (global: payload),
  debug: false,
  inputs: (:),
  handle-nonconvergence: (ctx, iterations, last-payload, current-payload) => none,
  max-passes: 2,
  observer: none,
  // Ablation feature flags:
  auto-chunk: false,
  demand-mask: false,
  lazy-agg: false,
  director,
) = {
  let base-ctx = empty-context + inputs
  base-ctx = set-system-fields(base-ctx, debug: debug, key: key, pass: "measure")

  let tree = engine.preprocess(director, key, auto-chunk: auto-chunk)

  // Static document-wide demand (passed to injector when `demand-mask` is on).
  let demand = if demand-mask { tree.demand } else { auto }

  let passes = if max-passes < 1 { 1 } else { max-passes }
  let payload = ()
  let state = none
  let prev-inj = none
  let loop-content = none

  for i in range(passes) {
    let inj = if demand-mask {
      injector(base-ctx, payload, demand: demand)
    } else {
      injector(base-ctx, payload)
    }

    // If demand-mask filtered out everything changed (e.g. an unlinked subproject changed,
    // or links=0 with local-fp!), `inj` didn't change from round 0 -> fixpoint ALREADY reached!
    if i > 0 and not lazy-agg and inj == prev-inj {
      if debug { loop-content = rect(fill: red)[Converged early at pass #i] }
      break
    }

    let env = base-ctx + inj
    let (new-payload, new-state) = if tree.has-ind {
      engine.eval-root(tree.induced, env, lazy-agg, passes)
    } else {
      ((), none)
    }
    state = new-state
    prev-inj = inj

    if i > 0 and new-payload == payload {
      if debug { loop-content = rect(fill: red)[Converged early at pass #i] }
      break
    }
    // Single-pass short-circuit when local-fp converged everything and demand is empty!
    if i == 0 and demand-mask and type(demand) == dictionary and demand.len() == 0 {
      break
    }
    if i == passes - 1 and passes > 1 {
      loop-content = [#handle-nonconvergence(env, i + 1, payload, new-payload)]
      break
    }
    payload = new-payload
  }

  let final-director = engine.construct-root(tree.skeleton, state)
  if loop-content != none { loop-content }
  final-director
}
