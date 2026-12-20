// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [loom-v0.1.1 · nachgebaut]
//  Section : Abschnitt 4.3, Abschnitt 4.5, Abschnitt 6.1
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Engine: current-release (Pure Loom v0.1.1 unoptimized recursive AST traversal)
 */

#import "../../loom/data/frame.typ"
#import "../../loom/core/context.typ": get-system-field
#import "../../tracker.typ" as tracker

#let get-component(node, key) = {
  if node == none or node.func() != metadata { return none }
  if node.at("label", default: none) != key { return none }
  let value = node.value
  if type(value) != dictionary { return none }
  if value.at("type", default: none) != "component" { return none }
  return value
}

#let intertwine(
  ctx,
  node,
  key: <motif>,
  draw: false,
) = {
  // Base Case: Empty node
  if node == none { return (none, ()) }

  // --- CASE 1: COMPONENT (The core logic) ---
  let component = get-component(node, key)
  if component != none {
    // 1. SCOPE PHASE
    let child-ctx = if component.scope != none { tracker.eval-scope(component.scope, ctx) } else { ctx }
    child-ctx.sys.insert("relative-id", 0)

    // 2. AUTO-TRAVERSAL
    let (body-content, children-public) = intertwine(
      child-ctx,
      component.body,
      key: key,
      draw: draw,
    )

    // Prepare input data for the measure function.
    let raw-data = if type(children-public) == array { children-public } else {
      (children-public,)
    }
    let clean-data = raw-data.filter(d => d != none)

    // 3. MEASURE PHASE
    let (my-public, my-view) = if component.measure != none {
      tracker.eval-measure(component.measure, child-ctx, clean-data)
    } else {
      (none, none)
    }

    if type(my-public) == dictionary {
      if get-system-field(child-ctx, "debug", default: false) {
        my-public = frame.add-sys(my-public, (children: clean-data))
      }
    }

    // 4. DRAW PHASE
    let content = if draw {
      if component.draw != none {
        tracker.eval-draw(component.draw, child-ctx, my-public, my-view, body-content)
      } else {
        body-content
      }
    } else {
      none
    }

    return (content, frame.normalize(my-public))
  }

  // --- CASE 2: CONTAINER (Grid, Stack, Sequence) ---
  if node.has("children") {
    let results = node
      .children
      .enumerate()
      .map(((i, child)) => {
        let inner-ctx = ctx
        inner-ctx.sys.insert("relative-id", i)
        let result = intertwine(inner-ctx, child, key: key, draw: draw)
        result
      })

    let merged-content = if draw {
      results.map(r => r.at(0)).join()
    } else {
      none
    }

    let collected-public = frame.normalize(results.map(((_, public)) => public))

    if node.func() == [].func() {
      return (merged-content, collected-public)
    } else if draw {
      let new-children = results.map(r => r.at(0)).filter(c => c != none)
      let args = node.fields()
      let _ = args.remove("children")
      return ((node.func())(..args, ..new-children), collected-public)
    } else {
      return (none, collected-public)
    }
  }

  // --- CASE 3: WRAPPER (Block, Align, Styles) ---
  if node.has("body") {
    let (child-content, signals) = intertwine(
      ctx,
      node.body,
      key: key,
      draw: draw,
    )

    let content = if draw {
      let args = node.fields()
      let _ = args.remove("body")
      let pos-args = ()
      if "alignment" in args { pos-args.push(args.remove("alignment")) }
      if "angle" in args { pos-args.push(args.remove("angle")) }
      if "dest" in args { pos-args.push(args.remove("dest")) }
      if "count" in args { pos-args.push(args.remove("count")) }
      (node.func())(..pos-args, ..args, child-content)
    } else {
      none
    }
    return (content, signals)
  }

  // --- CASE 4: GENERIC WRAPPER (fallback for elements with 'child') ---
  if node.has("child") {
    let (child-content, signals) = intertwine(
      ctx,
      node.child,
      key: key,
      draw: draw,
    )

    let content = if draw {
      let args = node.fields()
      let _ = args.remove("child")
      let pos-args = ()
      if "styles" in args { pos-args.push(args.remove("styles")) }
      (node.func())(..args, child-content, ..pos-args)
    } else {
      none
    }
    return (content, signals)
  }

  // --- CASE 5: ATOMIC CONTENT (Text, Image, Shapes) ---
  return (if draw { node } else { none }, ())
}
