// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.2, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Runtime: remeasure
 *
 * Phase 1 runs passes 0..m-2 over G_ind until fixpoint (p_i == p_{i-1}).
 * Phase 2 calls `construct` with the converged root context (for cache hits).
 * Loop bookkeeping (debug rect / handle-nonconvergence) matches current-release;
 * `sys.pass` is "measure" in scope/measure/injector and "draw" in draw.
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

  // Phase 1: measure passes over G_ind
  let measure-limit = if max-passes > 1 { max-passes - 1 } else { 0 }
  let payload = ()
  let loop-content = none
  let final-ctx = none
  for i in range(measure-limit) {
    let ctx = measure-base + injector(measure-base, payload)
    let new-payload = if tree.live { engine.measure-level(tree.induced, ctx) } else { () }
    if i > 0 and new-payload == payload {
      // Converged: Phase 2 reuses this pass's root context.
      final-ctx = ctx
      if debug { loop-content = rect(fill: red)[Converged early at pass #i] }
      break
    }
    if i == measure-limit - 1 and measure-limit > 1 {
      loop-content = [#handle-nonconvergence(ctx, i + 1, payload, new-payload)]
    }
    payload = new-payload
  }
  if final-ctx == none { final-ctx = measure-base + injector(measure-base, payload) }

  // Phase 2: scope, measure (where kept) and draw over the skeleton
  let (final-director, _) = engine.construct(tree.skeleton, final-ctx)

  if observer == none {
    loop-content
    final-director
  } else {
    let final-observer = ()
    for observer_ in observer {
      // Evaluated once with the final context (their payload is not used).
      let obs = engine.preprocess(observer_, key)
      final-observer.push(engine.construct(obs.skeleton, final-ctx).at(0))
    }
    (director: (loop-content, final-director).join(), observer: final-observer)
  }
}
