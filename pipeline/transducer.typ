// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [pipeline] [neu]
//  Section : Abschnitt 5.2, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Phase 0 Transducer (shared by remeasure, state-tree, escalating)
 *
 * One bottom-up pass over A_0 (no motif callbacks) producing:
 *   G_ind     induced subgraph of measuring motifs (kinds 0, and in mode "fold" lazy 2/3)
 *   T_skel    folded draw skeleton: inert | container(assemble, children) | motif(rel-id, kind, ...)
 *   live/lazy/k1 flags for Phase 1 & Phase 2
 *
 * Modes:
 *   "fold"    state-tree, escalating: folding steps 1-3 (static delta=0 subtrees become constants)
 *   "demand"  remeasure: folding steps 1-2 + demand rule (keep iff delta=1 or demanded by draw/measure)
 *
 * Motif kinds (without measure, delta=1):
 *   1: plain draw-only (none placeholder in G_ind, drawn with parent ctx + relative-id)
 *   2: lazy with scope / scoped draw-only children, no measuring descendants
 *   3: lazy drawing container of measuring descendants (`full` = complete body for escalating)
 *
 * API: preprocess-tree(node, key:, mode:), prune-level(level), flatten-signals(values),
 *      seq-assembler(statics, transformers), func-assembler(func, args, statics, transformers)
 */

#let _seq-func = [].func()

/// Folding step 1 for sequences. `statics` has one item more than
/// `transformers`: the static segment (content or none) before each dynamic
/// child and the trailing one. `transformers` holds the fused wrapper
/// function of each dynamic child (or none). The result joins the segments
/// and the rendered children and skips `none` outputs.
///
/// -> function
#let seq-assembler(statics, transformers) = {
  let num-motifs = transformers.len()
  if num-motifs == 1 {
    let s0 = statics.at(0)
    let s1 = statics.at(1)
    let t = transformers.at(0)
    if s0 == none and s1 == none {
      if t == none {
        return motifs => motifs.at(0)
      } else {
        return motifs => t(motifs.at(0))
      }
    }
    return motifs => {
      let m = motifs.at(0)
      let rendered = if t != none { t(m) } else { m }
      let parts = ()
      if s0 != none { parts.push(s0) }
      if rendered != none { parts.push(rendered) }
      if s1 != none { parts.push(s1) }
      parts.join()
    }
  }

  motifs => {
    let parts = ()
    for i in range(num-motifs) {
      let s = statics.at(i)
      if s != none { parts.push(s) }
      let m = motifs.at(i)
      let t = transformers.at(i)
      let rendered = if t != none { t(m) } else { m }
      if rendered != none { parts.push(rendered) }
    }
    let last-s = statics.at(num-motifs)
    if last-s != none { parts.push(last-s) }
    parts.join()
  }
}

/// Folding step 1 for other containers (grid, stack, table, list, ...).
/// `statics` holds one array of static children before each dynamic child
/// and a trailing one. Rendered children equal to `none` are dropped, like
/// current-release drops them when it rebuilds a container.
///
/// -> function
#let func-assembler(func, args, statics, transformers) = {
  let num-motifs = transformers.len()
  if num-motifs == 1 {
    let s0 = statics.at(0)
    let s1 = statics.at(1)
    let t = transformers.at(0)
    return motifs => {
      let m = motifs.at(0)
      let rendered = if t != none { t(m) } else { m }
      let parts = s0
      if rendered != none { parts.push(rendered) }
      for item in s1 { parts.push(item) }
      func(..args, ..parts)
    }
  }

  motifs => {
    let parts = ()
    for i in range(num-motifs) {
      for item in statics.at(i) { parts.push(item) }
      let m = motifs.at(i)
      let t = transformers.at(i)
      let rendered = if t != none { t(m) } else { m }
      if rendered != none { parts.push(rendered) }
    }
    for item in statics.at(num-motifs) { parts.push(item) }
    func(..args, ..parts)
  }
}

/// Flattens an array of signals exactly like `frame.normalize` does for an
/// array without `none` items: nested arrays are flattened deeply and `none`
/// values inside them are dropped.
///
/// -> array
#let flatten-signals(values) = {
  let flat = ()
  for x in values {
    if type(x) == array {
      for y in x.flatten() {
        if y != none { flat.push(y) }
      }
    } else {
      flat.push(x)
    }
  }
  flat
}

// A static run of a sequence: none, its only item, or the joined items.
#let _join-run(run) = if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }

/// The pruned version (demand false) of a complete level: kind-0 entries
/// without draw below (delta = 0) become `none`; kind-0 entries that draw
/// themselves and lazy entries stay as they are; kind-0 entries that draw
/// only below lose their measure and get their pruned body. Returns `()`
/// when the result holds no entry. Only the entries that differ are rebuilt.
///
/// -> array
#let prune-level(
  /// A complete level (or `()`).
  /// -> array
  level,
) = {
  let out = ()
  let any = false
  for e in level {
    if e == none or (e.kind == 0 and not e.draws) {
      out.push(none)
    } else if e.kind != 0 or e.own-draw {
      out.push(e)
      any = true
    } else {
      let children = prune-level(e.children)
      let live = false
      let lazy = false
      for x in children {
        if x != none {
          if x.kind == 0 {
            live = true
            if x.lazy { lazy = true }
          } else {
            lazy = true
          }
        }
      }
      out.push((..e, measure: none, children: children, live: live, lazy: lazy))
      any = true
    }
  }
  if any { out } else { () }
}


// Classifies and projects one node of the document tree.
//
//   node    content (or any other child value of a container)
//   key     the label of the motif metadata
//   rel-id  relative-id of the first motif of this subtree on its level
//   demand  mode "demand": demand of the node (the demand rule of the
//           skeleton); mode "fold": always true (unused)
//   fold    mode "fold" (true) or "demand" (false)
//
// Returns `(motif: false, st: node)` for a subtree without motifs (it stays
// unchanged), otherwise a dictionary:
//   ind    items of the motifs of this subtree on the current level in a
//          complete level (one per motif, see "Levels")
//   dyn    the node is dynamic (part of the skeleton)
//   delta  the subtree has a draw function
//   motif  the subtree contains a motif (otherwise it is returned unchanged)
//   st     output of a node that is not dynamic
//   sk     skeleton node of a dynamic node
//   tf     fused wrapper function to apply to the output of `sk` (only for a
//          wrapper chain around a dynamic motif)
//   km     the level has a motif with measure or a kind-3 motif
//   kl     the level has a kind-2/3 motif
//   k1     the level has a kind-1 motif
#let _preprocess(node, key, rel-id, demand, fold) = {
  if type(node) != content { return (motif: false, st: node) }
  let func = node.func()

  // 1. MOTIF
  if func == metadata and node.has("label") and node.label == key {
    let value = node.value
    if type(value) == dictionary and value.at("type", default: none) == "component" {
      let has-measure = value.measure != none
      let has-draw = value.draw != none
      // Inside a motif the relative ids start again at 0. Mode "fold" builds
      // complete levels only (demand unused). (A leaf check before this call
      // saved calls on 06 and 07 but no measurable time, and made 09 slower.)
      let body = value.body
      let b = _preprocess(body, key, 0, fold or (has-measure and (has-draw or demand)), fold)
      if not b.motif {
        b = (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, tf: none, km: false, kl: false, k1: false)
      }
      let delta = has-draw or b.delta
      let dyn = delta or (not fold and has-measure and demand)

      let kind = 0
      if not has-measure and delta {
        kind = if b.km { 3 } else if value.scope != none or b.kl { 2 } else { 1 }
      }

      // Level item: a kind-0 entry for every measuring motif (complete
      // levels), a lazy entry (mode "fold") for kinds 2 and 3, whose body is
      // the pruned version of the complete body level.
      let entry = none
      if has-measure or (fold and kind >= 2) {
        let children = if has-measure { b.ind } else { prune-level(b.ind) }
        let live = false
        let lazy = false
        for e in children {
          if e != none {
            if e.kind == 0 {
              live = true
              if e.lazy { lazy = true }
            } else {
              lazy = true
            }
          }
        }
        entry = (
          kind: kind,
          scope: value.scope,
          measure: value.measure,
          children: if live or lazy { children } else { () },
          live: live,
          lazy: lazy,
          draws: delta,
          own-draw: has-draw,
        )
        // Kind 3 also keeps the complete body level (escalating's rounds; a
        // kind-3 body level always holds an entry).
        if kind == 3 { entry.insert("full", b.ind) }
      }

      if not dyn {
        return (
          ind: (entry,),
          dyn: false,
          delta: false,
          motif: true,
          st: b.st,
          sk: none,
          tf: none,
          km: has-measure,
          kl: false,
          k1: false,
        )
      }

      let body = if not b.dyn {
        (type: "inert", content: b.st)
      } else if b.tf != none {
        let t = b.tf
        (type: "container", assemble: outputs => t(outputs.at(0)), children: (b.sk,))
      } else {
        b.sk
      }

      return (
        ind: (entry,),
        dyn: true,
        delta: delta,
        motif: true,
        st: none,
        sk: (
          type: "motif",
          rel-id: rel-id,
          kind: kind,
          scope: if fold { none } else { value.scope },
          measure: if fold or not (has-measure and (has-draw or demand)) { none } else { value.measure },
          draw: value.draw,
          body: body,
          k1: b.k1,
        ),
        tf: none,
        km: if has-measure { true } else { kind == 3 },
        kl: kind >= 2,
        k1: kind == 1,
      )
    }
  }

  // 2. MULTI-CHILD CONTAINERS (sequence, grid, stack, table, list, ...)
  if node.has("children") {
    let is-seq = func == _seq-func
    let ind = ()
    let segments = ()
    let dynamic = ()
    let transformers = ()
    let run = ()
    let rid = rel-id
    let dyn = false
    let delta = false
    let motif = false
    let km = false
    let kl = false
    let k1 = false

    for c in node.children {
      // Leaf fast path: atomic children cannot contain a motif, so they join
      // the static run without a call (same result as the call). (Checking
      // wrappers around atomic content here as well saved calls on 06 but cost
      // more than it saved on 07 and 09.)
      if type(c) != content {
        if c != none { run.push(c) }
        continue
      }
      if c.func() != metadata and not c.has("children") and not c.has("body") and not c.has("child") {
        run.push(c)
        continue
      }

      let r = _preprocess(c, key, rid, demand, fold)
      if not r.motif {
        run.push(c)
        continue
      }
      motif = true
      let n = r.ind.len()
      if n > 0 {
        ind += r.ind
        rid += n
      }
      if r.delta { delta = true }
      if r.km { km = true }
      if r.kl { kl = true }
      if r.k1 { k1 = true }
      if r.dyn {
        dyn = true
        segments.push(if is-seq { _join-run(run) } else { run })
        run = ()
        dynamic.push(r.sk)
        transformers.push(r.tf)
      } else if r.st != none {
        run.push(r.st)
      }
    }

    if not dyn {
      if not motif { return (motif: false, st: node) }
      let folded = if is-seq {
        _join-run(run)
      } else {
        let args = node.fields()
        let _ = args.remove("children")
        func(..args, ..run)
      }
      return (
        ind: ind,
        dyn: false,
        delta: false,
        motif: true,
        st: folded,
        sk: none,
        tf: none,
        km: km,
        kl: false,
        k1: false,
      )
    }

    segments.push(if is-seq { _join-run(run) } else { run })
    let assemble = if is-seq {
      seq-assembler(segments, transformers)
    } else {
      let args = node.fields()
      let _ = args.remove("children")
      func-assembler(func, args, segments, transformers)
    }
    return (
      ind: ind,
      dyn: true,
      delta: delta,
      motif: true,
      st: none,
      sk: (type: "container", assemble: assemble, children: dynamic),
      tf: none,
      km: km,
      kl: kl,
      k1: k1,
    )
  }

  // 3. SINGLE-CHILD WRAPPERS (block, pad, align, styled, ...), fused
  let is-body = node.has("body")
  if is-body or node.has("child") {
    let x = if is-body { node.body } else { node.child }
    if type(x) != content or (x.func() != metadata and not x.has("children") and not x.has("body") and not x.has("child")) {
      return (motif: false, st: node)
    }
    let r = _preprocess(x, key, rel-id, demand, fold)
    if not r.motif { return (motif: false, st: node) }

    let args = node.fields()
    let wrap = if is-body {
      let _ = args.remove("body")
      let pos-args = ()
      if "alignment" in args { pos-args.push(args.remove("alignment")) }
      if "angle" in args { pos-args.push(args.remove("angle")) }
      if "dest" in args { pos-args.push(args.remove("dest")) }
      if "count" in args { pos-args.push(args.remove("count")) }
      c => func(..pos-args, ..args, c)
    } else {
      let _ = args.remove("child")
      let pos-args = ()
      if "styles" in args { pos-args.push(args.remove("styles")) }
      c => func(..args, c, ..pos-args)
    }

    if not r.dyn {
      return (..r, st: wrap(r.st))
    }
    // The wrapper encloses a container: fuse it into the container's template.
    if r.sk.type == "container" {
      let assemble = r.sk.assemble
      return (..r, sk: (type: "container", assemble: outputs => wrap(assemble(outputs)), children: r.sk.children))
    }
    // The wrapper encloses a motif: compose the wrapper chain.
    let t = r.tf
    return (..r, tf: if t == none { wrap } else { c => wrap(t(c)) })
  }

  // 4. ATOMIC CONTENT
  (motif: false, st: node)
}

/// Phase 0: builds G_ind and the folded skeleton of `node` (see the file
/// header for the formats).
///
/// -> dictionary
#let preprocess-tree(
  /// The document (or observer) content.
  /// -> content | none
  node,
  /// The label of the motif metadata.
  /// -> label
  key: <motif>,
  /// "fold" (state-tree, escalating) or "demand" (remeasure).
  /// -> str
  mode: "fold",
) = {
  assert(mode == "fold" or mode == "demand", message: "preprocess-tree: mode must be \"fold\" or \"demand\"")
  let fold = mode == "fold"
  // Mode "fold": the root level is complete (the passes need every signal).
  // Mode "demand": demand(root) = false for the skeleton.
  let r = _preprocess(node, key, 0, fold, fold)
  if not r.motif {
    r = (ind: (), dyn: false, st: node, k1: false)
  }
  let live = false
  let lazy = false
  for e in r.ind {
    if e != none {
      if e.kind == 0 {
        live = true
        if e.lazy { lazy = true }
      } else {
        lazy = true
      }
    }
  }
  let skeleton = if not r.dyn {
    (type: "inert", content: r.st)
  } else if r.tf != none {
    let t = r.tf
    (type: "container", assemble: outputs => t(outputs.at(0)), children: (r.sk,))
  } else {
    r.sk
  }
  (
    induced: if live or lazy { r.ind } else { () },
    live: live,
    lazy: lazy,
    skeleton: skeleton,
    k1: r.k1,
  )
}
