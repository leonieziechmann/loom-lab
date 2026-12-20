// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [pipeline] [neu]
//  Section : Abschnitt 5.2, Abschnitt 5.4, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * State-Tree Evaluation (shared by state-tree and escalating)
 *
 * Operates on transducer.preprocess-tree(..., mode: "fold"):
 *   eval-level(level, ctx) -> (signals, state)     Phase 1 pass (kind-0 entries)
 *   eval-pruned(level, ctx) -> (signals, state)    Pass with lazy entries (last pass / observers)
 *   complete(level, state, ctx) -> state           Evaluates lazy entries once with final ctx
 *   construct(node, state, ctx) -> content         Phase 2 draw pass over folded skeleton
 *
 * State level: `metadata(entries)` (content-boxed for Typst memoization hashing);
 * each entry is `none` or `(ctx, public, view, children)`.
 */
#import "../loom/data/frame.typ"
#import "../tracker.typ" as tracker
#import "transducer.typ": flatten-signals

/// One pass over a G_ind level (see the file header).
///
/// -> (array, content)
#let eval-level(
  /// G_ind level (array of entries and `none` placeholders).
  /// -> array
  level,
  /// Context inherited by the level.
  /// -> dictionary
  ctx,
) = {
  let publics = ()
  let nested = false
  let states = ()
  let i = 0
  for node in level {
    if node == none or node.kind != 0 {
      states.push(none)
    } else {
      let c = if node.scope == none { ctx } else { tracker.eval-scope(node.scope, ctx) }
      c.sys.insert("relative-id", i)
      let (signals, children) = if node.live { eval-level(node.children, c) } else { ((), none) }
      let (public, view) = tracker.eval-measure(node.measure, c, signals)
      if type(public) == dictionary and c.sys.at("debug", default: false) {
        public = frame.add-sys(public, (children: signals))
      }
      if public != none {
        publics.push(public)
        if type(public) == array { nested = true }
      }
      states.push(if node.draws { (ctx: c, public: public, view: view, children: children) } else { none })
    }
    i += 1
  }
  (if nested { flatten-signals(publics) } else { publics }, metadata(states))
}

/// Evaluates a level completely, lazy entries included (see the file header).
///
/// -> (array, content)
#let eval-pruned(
  /// Level (a G_ind level or the pruned body of a lazy entry).
  /// -> array
  level,
  /// Context inherited by the level.
  /// -> dictionary
  ctx,
) = {
  let publics = ()
  let nested = false
  let states = ()
  let i = 0
  for node in level {
    if node == none {
      states.push(none)
    } else {
      let c = if node.scope == none { ctx } else { tracker.eval-scope(node.scope, ctx) }
      c.sys.insert("relative-id", i)
      let (signals, children) = if node.live or node.lazy { eval-pruned(node.children, c) } else { ((), none) }
      if node.measure == none {
        states.push(if node.draws { (ctx: c, public: none, view: none, children: children) } else { none })
      } else {
        let (public, view) = tracker.eval-measure(node.measure, c, signals)
        if type(public) == dictionary and c.sys.at("debug", default: false) {
          public = frame.add-sys(public, (children: signals))
        }
        if public != none {
          publics.push(public)
          if type(public) == array { nested = true }
        }
        states.push(if node.draws { (ctx: c, public: public, view: view, children: children) } else { none })
      }
    }
    i += 1
  }
  (if nested { flatten-signals(publics) } else { publics }, metadata(states))
}

/// Completion step: evaluates the lazy entries below a G_ind level once and
/// stores their entries (see the file header).
///
/// -> content
#let complete(
  /// G_ind level.
  /// -> array
  level,
  /// State level recorded for `level`, or `none` if it was not evaluated.
  /// -> content | none
  state,
  /// Context inherited by the level (the final context at the root).
  /// -> dictionary
  ctx,
) = {
  let entries = if state == none { (none,) * level.len() } else { state.value }
  let i = 0
  for node in level {
    if node != none {
      if node.kind == 0 {
        if node.lazy {
          let e = entries.at(i)
          e.children = complete(node.children, e.children, e.ctx)
          entries.at(i) = e
        }
      } else {
        let c = if node.scope == none { ctx } else { tracker.eval-scope(node.scope, ctx) }
        c.sys.insert("relative-id", i)
        let children = if node.live or node.lazy { eval-pruned(node.children, c).at(1) } else { none }
        entries.at(i) = (ctx: c, public: none, view: none, children: children)
      }
    }
    i += 1
  }
  metadata(entries)
}

/// Phase 2: builds the output from the folded skeleton and the state tree,
/// calling only draw (see the file header).
///
/// -> content
#let construct(
  /// Skeleton node.
  /// -> dictionary
  node,
  /// State level of the enclosing motif body (`none` if it has no entries).
  /// -> content | none
  state,
  /// Context of the enclosing motif, needed only by kind-1 motifs.
  /// -> dictionary | none
  ctx,
) = {
  let t = node.type
  if t == "container" {
    let outputs = ()
    for child in node.children { outputs.push(construct(child, state, ctx)) }
    return (node.assemble)(outputs)
  }
  if t == "inert" { return node.content }

  // Motif. Kind 1: context of the parent plus the relative-id, no entry.
  if node.kind == 1 {
    let c = ctx
    c.sys.insert("relative-id", node.rel-id)
    let body = if node.body.type == "inert" { node.body.content } else { construct(node.body, none, c) }
    if node.draw == none { return body }
    c.sys.insert("pass", "draw")
    return tracker.eval-draw(node.draw, c, none, none, body)
  }

  let e = state.value.at(node.rel-id)
  let body = if node.body.type == "inert" {
    node.body.content
  } else {
    construct(node.body, e.children, if node.k1 { e.ctx } else { none })
  }
  if node.draw == none { return body }
  let c = e.ctx
  c.sys.insert("pass", "draw")
  tracker.eval-draw(node.draw, c, e.public, e.view, body)
}
