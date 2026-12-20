// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.4, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Local store API (escalating): measure may return `(public, view, store)`.
 * The store is injected into `ctx.sys.store` in the next round (readable via
 * `get(ctx)`) and stripped from children contexts. A changed store marks the
 * motif dirty for the next round without escalating to the root unless `public` changes.
 */
#import "../../loom/core/context.typ": get-system-field
#import "../../loom/data/primitives.typ"
#import "../../loom/data/frame.typ"
#import "../../loom/data/path.typ"

/// The store this motif returned in the previous round, or `default` in the
/// first round (and for motifs without a store).
///
/// -> any
#let get(
  /// The local context of the motif (argument of scope, measure or draw).
  /// -> dictionary
  ctx,
  /// -> any
  default: none,
) = {
  let s = get-system-field(ctx, "store", default: none)
  if s == none { default } else { s }
}

/// Same as `managed-motif` of loom, but a measure result
/// `(public, view, store)` keeps its store: the public value is wrapped in a
/// frame as usual and the store is passed on to the engine.
///
/// -> content
#let managed-motif(
  /// -> str
  name,
  /// -> label
  key: <motif>,
  /// -> function | none
  scope: none,
  /// -> function | none
  measure: none,
  /// -> function | none
  draw: none,
  /// -> content
  body,
) = {
  let managed-scope = if scope == none {
    ctx => path.append(ctx, name)
  } else {
    ctx => scope(path.append(ctx, name))
  }

  let managed-measure = if measure == none {
    (ctx, ..rest) => {
      let p = path.get(ctx)
      (
        frame.new(
          kind: name,
          key: p.last(default: ()),
          path: p,
          signal: none,
        ),
        none,
      )
    }
  } else {
    (ctx, children-data) => {
      let res = measure(ctx, children-data)
      let (user-public, user-view, ..user-store) = if res == none { (none, none) } else { res }
      let p = path.get(ctx)
      (
        frame.new(
          kind: name,
          key: p.last(default: ()),
          path: p,
          signal: user-public,
        ),
        user-view,
        ..user-store,
      )
    }
  }

  primitives.motif(key: key, scope: managed-scope, measure: managed-measure, draw: draw, body)
}
