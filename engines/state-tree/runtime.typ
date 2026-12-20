// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.2, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Runtime: state-tree
 *
 * Runs passes 0..m-2 with `eval-level`; on fixpoint, `complete` evaluates lazy entries.
 * At max-passes, pass m-1 runs `eval-pruned` on `prune-level(induced)`.
 * Phase 2 calls `construct` on the state tree (draw only).
 * Loop bookkeeping matches current-release; `sys.pass` is "measure" / "draw".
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

  // Phase 0
  let tree = engine.preprocess(director, key)

  // Phase 1: passes over G_ind
  let passes = if max-passes < 1 { 1 } else { max-passes }
  let payload = ()
  let loop-content = none
  let state = none
  let final-ctx = measure-base
  let converged = false
  for i in range(passes) {
    let ctx = measure-base + injector(measure-base, payload)
    final-ctx = ctx
    // Pass m-1 is known in advance to record with the final context. Its
    // payload is never used, so it evaluates only the demand-pruned G_ind
    // (the motifs whose results a draw uses), lazy entries included.
    if i == passes - 1 {
      let pruned = engine.prune-level(tree.induced)
      if pruned.len() > 0 { state = engine.eval-pruned(pruned, ctx).at(1) }
      break
    }
    let (new-payload, new-state) = if tree.live { engine.eval-level(tree.induced, ctx) } else { ((), none) }
    if i > 0 and new-payload == payload {
      // Converged: this pass already ran with the final context.
      state = new-state
      converged = true
      if debug { loop-content = rect(fill: red)[Converged early at pass #i] }
      break
    }
    if i == passes - 2 and passes > 2 {
      loop-content = [#handle-nonconvergence(ctx, i + 1, payload, new-payload)]
    }
    payload = new-payload
  }

  // Completion after a converged pass: lazy entries, once, with the final
  // context (pass m-1 evaluates them itself).
  if converged and tree.lazy { state = engine.complete(tree.induced, state, final-ctx) }

  // Phase 2: draw only
  let final-director = engine.construct(tree.skeleton, state, if tree.k1 { final-ctx } else { none })

  if observer == none {
    loop-content
    final-director
  } else {
    let final-observer = ()
    for observer_ in observer {
      let obs = engine.preprocess(observer_, key)
      // Evaluated once with the final context; the payload is not used.
      let pruned = engine.prune-level(obs.induced)
      let obs-state = if pruned.len() > 0 { engine.eval-pruned(pruned, final-ctx).at(1) } else { none }
      final-observer.push(engine.construct(obs.skeleton, obs-state, if obs.k1 { final-ctx } else { none }))
    }
    (director: (loop-content, final-director).join(), observer: final-observer)
  }
}
