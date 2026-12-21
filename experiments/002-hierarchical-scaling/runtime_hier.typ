// Experiment 002: Hierarchical Runtime (`weave`)
// Supports `strategy: "comemo"` (pure Merkle-Comemo) and `strategy: "pruned"`
// (hierarchical O(k log N) Merkle-diff + layer-by-layer subtree abortion).

#import "engine_hier.typ" as engine
#import "merkle.typ": eq-box, diff-merkle
#import "../../loom/core/context.typ": empty-context, set-system-fields

#let weave(
  key: <motif>,
  injector: (ctx, payload) => (global: payload),
  debug: false,
  inputs: (:),
  handle-nonconvergence: (ctx, iterations, last-payload, current-payload) => none,
  max-passes: 2,
  observer: none,
  strategy: "comemo", // "comemo" | "pruned"
  director,
) = {
  let base-ctx = empty-context + inputs
  base-ctx = set-system-fields(base-ctx, debug: debug, key: key, pass: "measure")

  let tree = engine.preprocess(director, key)

  let passes = if max-passes < 1 { 1 } else { max-passes }
  let payload = ()
  let state = none
  let prev-env = none
  let loop-content = none

  for i in range(passes) {
    let inj = injector(base-ctx, payload)
    let env = base-ctx + inj

    let (new-payload, new-state) = if not tree.has-ind {
      ((), none)
    } else if strategy == "pruned" and i > 0 {
      let changed = diff-merkle(inj, prev-env)
      if type(changed) == dictionary and changed.len() == 0 {
        // Fixpoint already reached before evaluating!
        break
      }
      engine.eval-root-pruned(tree.induced, env, state, changed)
    } else {
      engine.eval-root-comemo(tree.induced, env)
    }
    state = new-state
    prev-env = inj

    // O(1) fixpoint check when root returns a single `metadata`-boxed payload!
    let same = if i > 0 {
      if new-payload.len() == 1 and payload.len() == 1 {
        let a = new-payload.at(0)
        let b = payload.at(0)
        if type(a) == dictionary and type(b) == dictionary and type(a.signal) == content and type(b.signal) == content {
          eq-box(a.signal, b.signal)
        } else {
          new-payload == payload
        }
      } else {
        new-payload == payload
      }
    } else {
      false
    }

    if same {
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
  if loop-content != none { loop-content }
  final-director
}
