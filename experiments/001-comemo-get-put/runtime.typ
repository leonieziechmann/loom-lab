// Experiment 001: Comemo-First Runtime (`weave`)
// Notice how tiny the fixpoint loop is: no dirty flags, no old state tree,
// no delta/diff! Just pure rounds where `comemo` caches unchanged subtrees.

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
  director,
) = {
  let base-ctx = empty-context + inputs
  base-ctx = set-system-fields(base-ctx, debug: debug, key: key, pass: "measure")

  let tree = engine.preprocess(director, key)

  let passes = if max-passes < 1 { 1 } else { max-passes }
  let payload = ()
  let state = none
  let loop-content = none

  for i in range(passes) {
    let env = base-ctx + injector(base-ctx, payload)
    let (new-payload, new-state) = if tree.has-ind {
      engine.eval-root(tree.induced, env)
    } else {
      ((), none)
    }
    state = new-state

    if i > 0 and new-payload == payload {
      if debug { loop-content = rect(fill: red)[Converged early at pass #i] }
      break
    }
    if i == passes - 1 and passes > 1 {
      loop-content = [#handle-nonconvergence(env, i + 1, payload, new-payload)]
      break
    }
    payload = new-payload
  }

  let final-director = engine.construct-root(tree.skeleton, state)
  if loop-content != none {
    loop-content
  }
  final-director
}
