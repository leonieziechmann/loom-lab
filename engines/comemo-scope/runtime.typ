// ==============================================================================
//  Loom v2 · Bare-Bones Comemo-First Runtime (`weave`)
// ==============================================================================

#import "engine.typ"

#let weave(
  key: <motif>,
  injector: (ctx, payload) => (global: payload),
  inputs: (:),
  max-passes: 2,
  max-local-passes: auto,
  handle-nonconvergence: (ctx, iterations, last-payload, current-payload) => none,
  director,
) = {
  let tree = engine.preprocess(director, key)
  let passes = if max-passes < 1 { 1 } else { max-passes }
  let local-cap = if max-local-passes == auto { calc.max(passes, 64) } else { max-local-passes }
  let inj-ctx = inputs + (demand: tree.demand)

  let payload = ()
  let state = none
  let prev-root = none
  let final-env = inputs
  let prev-inj = none
  let nc-content = none

  for i in range(passes) {
    let inj = injector(inj-ctx, payload)
    let env = inputs + inj
    final-env = env

    // Fast exit: demanded root inputs did not change since previous pass
    if i > 0 and inj == prev-inj { break }

    let (new-payload, new-state, next-root) = if tree.live {
      engine.eval-root(tree.induced, env, local-cap, prev-root)
    } else {
      ((), none, none)
    }
    state = new-state
    prev-root = next-root

    // Single-pass fast exit when document has zero upward global reads
    if i == 0 and tree.demand.len() == 0 { break }
    if i > 0 and new-payload == payload { break }

    if i == passes - 1 and passes > 1 {
      nc-content = [#handle-nonconvergence(env, i + 1, payload, new-payload)]
      break
    }

    prev-inj = inj
    payload = new-payload
  }

  let rendered = engine.construct-root(tree.skeleton, state, if tree.draw-only { final-env } else { none })
  if nc-content == none { rendered } else { nc-content + rendered }
}
