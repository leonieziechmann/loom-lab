// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.2, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Engine: remeasure (Re-Measure architecture)
 *
 *   Phase 0  preprocess-tree(..., mode: "demand")
 *   Phase 1  measure-level over G_ind (no state recorded)
 *   Phase 2  construct over T_skel with converged ctx (re-evaluates scope & measure,
 *            hit from Typst's memoization cache, plus draw with sys.pass = "draw")
 */
#import "../../pipeline/transducer.typ": preprocess-tree, flatten-signals
#import "../../loom/data/frame.typ"
#import "../../tracker.typ" as tracker

/// Phase 0 of this engine.
///
/// -> dictionary
#let preprocess(node, key) = preprocess-tree(node, key: key, mode: "demand")

/// One measure pass over a G_ind level (mode "demand": every entry is a
/// measuring motif, `none` items are skipped). Returns the signals of the
/// level: the publics that are not `none`, flattened like frame.normalize
/// (the payload at the root).
///
/// -> array
#let measure-level(
  /// G_ind level (array of entries and `none` items).
  /// -> array
  level,
  /// Context inherited by the level.
  /// -> dictionary
  ctx,
) = {
  let publics = ()
  let nested = false
  let i = 0
  for node in level {
    if node != none {
      let c = if node.scope == none { ctx } else { tracker.eval-scope(node.scope, ctx) }
      c.sys.insert("relative-id", i)
      let signals = if node.live { measure-level(node.children, c) } else { () }
      let (public, _) = tracker.eval-measure(node.measure, c, signals)
      if public != none {
        let t = type(public)
        if t == dictionary {
          if c.sys.at("debug", default: false) { public = frame.add-sys(public, (children: signals)) }
        } else if t == array {
          nested = true
        }
        publics.push(public)
      }
    }
    i += 1
  }
  if nested { flatten-signals(publics) } else { publics }
}

/// Phase 2 over the demand-mode skeleton. Returns the output of the node and
/// its signals: the concatenation of the signals of its motifs in document
/// order, where a motif gives `()` when its public is `none` (also when it
/// calls no measure) and its flattened public otherwise. Wherever a measure
/// is called, these are exactly the children arrays of Phase 1 (demand rule).
///
/// The motifs of a container (or a single motif node) are evaluated in the
/// loop; only motif bodies and nested containers cost a call.
///
/// -> (content, array)
#let construct(
  /// Skeleton node ("container" or "motif"; "inert" only at the root).
  /// -> dictionary
  node,
  /// Context of the enclosing motif (the final context at the root).
  /// -> dictionary
  ctx,
) = {
  let t = node.type
  if t == "inert" { return (node.content, ()) }
  let container = t == "container"
  let outputs = ()
  let signals = ()
  for child in if container { node.children } else { (node,) } {
    if child.type == "container" {
      let (output, s) = construct(child, ctx)
      outputs.push(output)
      signals += s
      continue
    }
    // Motif: the same operations in the same order as measure-level.
    let c = if child.scope == none { ctx } else { tracker.eval-scope(child.scope, ctx) }
    c.sys.insert("relative-id", child.rel-id)
    let (body, s) = if child.body.type == "inert" { (child.body.content, ()) } else { construct(child.body, c) }
    if child.measure == none {
      if child.draw == none {
        outputs.push(body)
      } else {
        c.sys.insert("pass", "draw")
        outputs.push(tracker.eval-draw(child.draw, c, none, none, body))
      }
      continue
    }
    let (public, view) = tracker.eval-measure(child.measure, c, s)
    if public != none {
      let tp = type(public)
      if tp == dictionary {
        if c.sys.at("debug", default: false) { public = frame.add-sys(public, (children: s)) }
        signals.push(public)
      } else if tp == array {
        for y in public.flatten() {
          if y != none { signals.push(y) }
        }
      } else {
        signals.push(public)
      }
    }
    if child.draw == none {
      outputs.push(body)
    } else {
      // The body is already built, so c itself becomes the copy handed to draw.
      c.sys.insert("pass", "draw")
      outputs.push(tracker.eval-draw(child.draw, c, public, view, body))
    }
  }
  (if container { (node.assemble)(outputs) } else { outputs.at(0) }, signals)
}
