// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [loom-v0.1.1 · nachgebaut]
//  Section : Abschnitt 4.3, Abschnitt 4.5, Abschnitt 6.1
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Runtime: current-release
 */

#import "engine.typ"
#import "../../loom/core/context.typ": empty-context, get-system-field, set-system-fields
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

  // Initial Context Setup
  let base-ctx = empty-context + inputs
  base-ctx = set-system-fields(base-ctx, debug: debug, key: key)

  let current-payload = ()
  let fix-point-reached = false
  let measure-limit = if max-passes > 1 { max-passes - 1 } else { 0 }

  // --- 1. Measure Loop ---
  for i in range(measure-limit) {
    let measure-ctx = set-system-fields(base-ctx, pass: "measure")
    let transition-data = injector(measure-ctx, current-payload)
    measure-ctx = measure-ctx + transition-data

    let (_, new-payload) = engine.intertwine(
      measure-ctx,
      director,
      key: key,
      draw: false,
    )

    // check for convergence
    if i > 0 and new-payload == current-payload {
      fix-point-reached = true
      if debug { rect(fill: red)[Converged early at pass #i] }
      current-payload = new-payload
      break
    }

    if i == measure-limit - 1 and measure-limit > 1 {
      [#handle-nonconvergence(measure-ctx, i + 1, current-payload, new-payload)]
    }

    current-payload = new-payload
  }

  // --- 2. Final Draw ---
  let draw-ctx = set-system-fields(base-ctx, pass: "draw")
  let final-transition = injector(draw-ctx, current-payload)
  draw-ctx = draw-ctx + final-transition

  let (final-director, ..) = engine.intertwine(
    draw-ctx,
    director,
    key: key,
    draw: true,
  )

  if observer == none {
    final-director
  } else {
    let final-observer = observer.map(observer_ => {
      engine
        .intertwine(
          draw-ctx,
          observer_,
          key: key,
          draw: true,
        )
        .at(0)
    })

    (director: final-director, observer: final-observer)
  }
}
