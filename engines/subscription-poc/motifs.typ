// Herkunft: neu in der Bachelorarbeit – Prototyp mit Subscriptions für den Vorversuch im Ausblick
//   (Abschnitt 8.3).
/*
 * Managed motif with subscriptions and local store (dbutt-folding-subscription)
 *
 * `managed-motif` is the managed motif of dbutt-folding-escalating (local
 * store, see there) with one more parameter:
 *
 *   subscribe  which parts of the injected context (injector result) the motif
 *              reads: an array of paths, each an array of keys, e.g.
 *              `(("schedules", "TP 3"), ("ends", "TP 1"))`. The engine merges
 *              exactly these values into the context of scope, measure and
 *              draw (same nesting, missing values are left out) and evaluates
 *              the motif again only when one of them changed. `()` reads
 *              nothing; `auto` (default) reads the whole injected context,
 *              like on every other engine.
 *
 * Only this engine knows subscriptions. Documents check
 * `loom.at("subscriptions", default: false)` before passing `subscribe`.
 */
#import "../../loom/core/context.typ": get-system-field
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

/// Managed motif with `subscribe` (see the file header) and local store: a
/// measure result `(public, view, store)` keeps its store.
///
/// -> content
#let managed-motif(
  /// -> str
  name,
  /// -> label
  key: <motif>,
  /// -> array | auto
  subscribe: auto,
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

  [#metadata((
      type: "component",
      scope: managed-scope,
      measure: managed-measure,
      draw: draw,
      body: body,
      subscribe: subscribe,
    ))#key]
}
