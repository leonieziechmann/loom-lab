// Herkunft: neu in der Bachelorarbeit – Prototyp mit Subscriptions für den Vorversuch im Ausblick
//   (Abschnitt 8.3).
/*
 * DBUTT Engine: Escalating Fixpoint Evaluation with Subscriptions
 * (experimental proof of concept, 2026-09-26)
 *
 * Copy of dbutt-folding-escalating (rounds over a state tree, local stores,
 * bubble-up escalation) with one change: the injected context is no longer
 * part of the context that every motif inherits. A motif declares which parts
 * of it it reads (`subscribe`, see motifs.typ), and the engine
 *
 *   - passes only these parts to the motif: they are merged into the context
 *     of its scope, measure and draw, and removed again from the context its
 *     children inherit (children subscribe for themselves);
 *   - after a round that changed the injected context, marks only the
 *     subscribers of the changed paths (and their ancestors) for the next
 *     round, instead of escalating to the whole document.
 *
 * A subscription is a path into the injector result, e.g.
 * `("schedules", "TP 3")`. `subscribe: auto` (the default, and every motif
 * that is not a managed motif of this engine) subscribes to the whole injected
 * context; such a motif sees the same context as on every other engine and is
 * evaluated again after every change of it. `subscribe: ()` reads nothing
 * from the injected context.
 *
 * Known differences to v0.1.1 (accepted for the experiment): a scope that
 * overwrites a key of the injected context does not pass the new value on to
 * its children, and a subscribed value that is `none` counts as missing.
 *
 * Local store: a measure function may return a third value,
 * `(public, view, store)`. The store stays with the motif: the engine injects
 * it into the motif's own context in the next round (`ctx.sys.store`, see
 * motifs.typ) and removes it from the context its children inherit.
 * Unlike the public signal it neither reaches the parent nor the root payload.
 */
#import "../../loom/data/frame.typ"
#import "../../tracker.typ" as tracker

// ----------------------------------------------------------------------------
// SUBSCRIPTIONS
// ----------------------------------------------------------------------------

// A set of paths is kept grouped by its first key: `groups` maps a key to
// `true` (the whole value) or to a dictionary of second keys (`k2: true`).
// Paths have one or two keys (enough for the experiment).
#let _no-groups = (:)

#let _group-add(g, p) = {
  let k1 = p.at(0)
  if p.len() == 1 {
    g.insert(k1, true)
  } else {
    let spec = g.at(k1, default: (:))
    if spec != true {
      spec.insert(p.at(1), true)
      g.insert(k1, spec)
    }
  }
  g
}

#let _group-union(a, b) = {
  let g = a
  for (k1, spec) in b {
    let mine = g.at(k1, default: none)
    if mine == true { continue }
    if spec == true or mine == none { g.insert(k1, spec) } else { g.insert(k1, mine + spec) }
  }
  g
}

// `subscribe` of a motif: `none` (the whole context) or the grouped paths.
#let _normalize-sub(sub) = {
  if sub == auto { return none }
  assert(type(sub) == array, message: "subscribe must be auto or an array of paths, got " + repr(sub))
  let g = _no-groups
  for p in sub {
    let p = if type(p) == array { p } else { (p,) }
    assert(
      p.len() in (1, 2) and p.all(k => type(k) == str),
      message: "a subscription path is an array of one or two strings, got " + repr(p),
    )
    g = _group-add(g, p)
  }
  g
}

/// The values of `d` at the grouped paths `groups`, with the same nesting
/// (`(schedule: ("1.2": true))` gives `(schedule: ("1.2": ...))`); missing
/// and `none` values are left out.
#let select(d, groups) = {
  let v = (:)
  for (k1, spec) in groups {
    let x = d.at(k1, default: none)
    if x == none { continue }
    if spec == true {
      v.insert(k1, x)
    } else if type(x) == dictionary {
      let part = (:)
      for (k2, _) in spec {
        let y = x.at(k2, default: none)
        if y != none { part.insert(k2, y) }
      }
      if part.len() > 0 { v.insert(k1, part) }
    }
  }
  v
}

/// The grouped paths of `groups` whose values differ between `new` and `old`.
#let diff(new, old, groups) = {
  let out = (:)
  for (k1, spec) in groups {
    let a = new.at(k1, default: none)
    let b = old.at(k1, default: none)
    if a == b { continue }
    if spec == true {
      out.insert(k1, true)
    } else {
      let part = (:)
      for (k2, _) in spec {
        let a2 = if type(a) == dictionary { a.at(k2, default: none) } else { none }
        let b2 = if type(b) == dictionary { b.at(k2, default: none) } else { none }
        if a2 != b2 { part.insert(k2, true) }
      }
      if part.len() > 0 { out.insert(k1, part) }
    }
  }
  out
}

/// Number of paths in grouped paths (for the statistics).
#let count(groups) = groups.values().map(spec => if spec == true { 1 } else { spec.len() }).sum(default: 0)

// Subscriptions of a subtree: `all` when some motif in it reads the whole
// context (`subscribe: auto`), and the grouped declared paths.
#let _no-subs = (all: false, groups: _no-groups)
#let _union(a, b) = (all: a.all or b.all, groups: _group-union(a.groups, b.groups))

#let _get-static-content(annotated) = {
  if annotated == none { return none }
  if annotated.type == "inert" { return annotated.content }
  return none
}

#let _make-seq-assembler(statics, transformers) = {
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

#let _make-func-assembler(func, args, statics, transformers) = {
  let num-motifs = transformers.len()
  if num-motifs == 1 {
    let s0 = statics.at(0)
    let s1 = statics.at(1)
    let t = transformers.at(0)
    return motifs => {
      let m = motifs.at(0)
      let rendered = if t != none { t(m) } else { m }
      let parts = ()
      if s0 != none {
        for item in s0 { parts.push(item) }
      }
      if rendered != none { parts.push(rendered) }
      if s1 != none {
        for item in s1 { parts.push(item) }
      }
      func(..args, ..parts)
    }
  }

  motifs => {
    let parts = ()
    for i in range(num-motifs) {
      let s = statics.at(i)
      if s != none {
        for item in s { parts.push(item) }
      }
      let m = motifs.at(i)
      let t = transformers.at(i)
      let rendered = if t != none { t(m) } else { m }
      if rendered != none { parts.push(rendered) }
    }
    let last-s = statics.at(num-motifs)
    if last-s != none {
      for item in last-s { parts.push(item) }
    }
    func(..args, ..parts)
  }
}

#let _preprocess(node, key, rel-id: 0) = {
  if node == none or type(node) != content {
    return (
      induced: (),
      annotated: (type: "inert", content: node),
      has-draw: false,
      has-motif: false,
      static-content: node,
      transformer: none,
      is-wrapper: false,
      subs: _no-subs,
    )
  }

  // 1. FAST PATH: Loom Component (Metadata)
  if node.func() == metadata and node.has("label") and node.label == key {
    let value = node.value
    if type(value) == dictionary and value.at("type", default: none) == "component" {
      // Inside a motif, child state tree is local, so relative indexing resets to 0
      let body-res = _preprocess(value.body, key, rel-id: 0)

      let has-active-children = body-res.induced.any(c => c != none)
      let has-my-measure = value.measure != none
      let has-draw = value.draw != none
      let any-draw = has-draw or body-res.has-draw
      let sub = _normalize-sub(value.at("subscribe", default: auto))

      // What the subtree reads: `below` for everything in the body (also
      // motifs outside the induced subgraph, which read their values in the
      // draw pass), `watch` for the motif and its body.
      let below = body-res.subs
      let own = if sub == none { (all: true, groups: _no-groups) } else { (all: false, groups: sub) }
      let watch = _union(own, below)

      // A motif with measure takes part in the rounds. A motif without measure
      // drops the signals of its descendants, but it still takes part in the
      // rounds when its drawn body contains measuring motifs: their local
      // stores evolve from round to round, so they cannot be evaluated lazily
      // in the draw pass (the local-induced case of dbutt-folding-state-tree).
      let induced = if has-my-measure or (any-draw and has-active-children) {
        (
          (
            rel-id: rel-id,
            scope: value.scope,
            measure: value.measure,
            children: body-res.induced,
            sub: sub,
            watch: watch,
            below: below,
          ),
        )
      } else {
        (none,)
      }

      let body-annotated = if body-res.at("transformer", default: none) != none {
        (
          type: "container",
          assemble: motifs => (body-res.transformer)(motifs.at(0)),
          children: (body-res.annotated,),
        )
      } else {
        body-res.annotated
      }

      let annotated = if any-draw {
        (
          type: "motif",
          rel-id: rel-id,
          scope: value.scope,
          draw: value.draw,
          body: body-annotated,
          sub: sub,
        )
      } else {
        (
          type: "inert",
          content: _get-static-content(body-annotated),
        )
      }

      return (
        induced: induced,
        annotated: annotated,
        has-draw: any-draw,
        has-motif: true,
        static-content: if not any-draw { _get-static-content(body-annotated) } else { none },
        transformer: none,
        is-wrapper: false,
        subs: watch,
      )
    }
  }

  // 2. UNIFIED SINGLE-CHILD WRAPPERS (Deforested / Fused)
  let is-container = node.has("children")
  let is-body-wrapper = not is-container and node.has("body")
  let is-child-wrapper = not is-container and not is-body-wrapper and node.has("child")

  if is-body-wrapper or is-child-wrapper {
    let raw-child = if is-body-wrapper { node.body } else { node.child }
    let child-res = _preprocess(raw-child, key, rel-id: rel-id)

    let args = node.fields()
    let func = node.func()

    let wrap-fn = if is-body-wrapper {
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

    if not child-res.has-draw {
      if not child-res.has-motif {
        return (
          induced: (),
          annotated: (type: "inert", content: node),
          has-draw: false,
          has-motif: false,
          static-content: node,
          transformer: none,
          is-wrapper: false,
          subs: child-res.subs,
        )
      }

      let folded-content = wrap-fn(child-res.static-content)
      return (
        induced: child-res.induced,
        annotated: (type: "inert", content: folded-content),
        has-draw: false,
        has-motif: true,
        static-content: folded-content,
        transformer: none,
        is-wrapper: false,
        subs: child-res.subs,
      )
    }

    // child-res.has-draw is true
    // Case 1: Child is a multi-child container
    if child-res.annotated.type == "container" {
      let child-assemble = child-res.annotated.assemble
      let fused-assemble = motifs => wrap-fn(child-assemble(motifs))
      return (
        induced: child-res.induced,
        annotated: (
          type: "container",
          assemble: fused-assemble,
          children: child-res.annotated.children,
        ),
        has-draw: true,
        has-motif: true,
        static-content: none,
        transformer: none,
        is-wrapper: false,
        subs: child-res.subs,
      )
    }

    // Case 2: Child is a motif or wrapper
    let child-transformer = child-res.at("transformer", default: none)
    let fused-transformer = if child-transformer != none {
      c => wrap-fn(child-transformer(c))
    } else {
      wrap-fn
    }

    return (
      induced: child-res.induced,
      annotated: child-res.annotated,
      has-draw: true,
      has-motif: true,
      static-content: none,
      transformer: fused-transformer,
      is-wrapper: true,
      subs: child-res.subs,
    )
  }

  // 3. MULTI-CHILD CONTAINERS (Sequence, Grid, Stack, Table, etc.)
  if is-container {
    let induced = ()
    let dynamic-children = ()
    let transformers = ()
    let static-segments = ()
    let current-static-run = ()
    let has-draw = false
    let has-motif = false
    let current-rel-id = rel-id
    let func = node.func()
    let is-seq = func == [].func()
    let subs = _no-subs

    for c in node.children {
      let res = _preprocess(c, key, rel-id: current-rel-id)
      subs = _union(subs, res.subs)
      for ind in res.induced {
        induced.push(ind)
        current-rel-id += 1
      }
      if res.has-motif {
        has-motif = true
      }

      if res.has-draw {
        has-draw = true
        let seg = if is-seq {
          if current-static-run.len() == 0 { none }
          else if current-static-run.len() == 1 { current-static-run.first() }
          else { current-static-run.join() }
        } else {
          current-static-run
        }
        static-segments.push(seg)
        current-static-run = ()

        dynamic-children.push(res.annotated)
        transformers.push(res.at("transformer", default: none))
      } else {
        let sc = res.static-content
        if sc != none {
          current-static-run.push(sc)
        }
      }
    }

    let trailing-seg = if is-seq {
      if current-static-run.len() == 0 { none }
      else if current-static-run.len() == 1 { current-static-run.first() }
      else { current-static-run.join() }
    } else {
      current-static-run
    }
    static-segments.push(trailing-seg)

    let args = node.fields()
    let _ = args.remove("children")

    if not has-draw {
      if not has-motif {
        return (
          induced: (),
          annotated: (type: "inert", content: node),
          has-draw: false,
          has-motif: false,
          static-content: node,
          transformer: none,
          is-wrapper: false,
          subs: subs,
        )
      }

      let folded-content = if is-seq {
        let valid = static-segments.filter(s => s != none)
        if valid.len() == 0 { none }
        else if valid.len() == 1 { valid.first() }
        else { valid.join() }
      } else {
        func(..args, ..static-segments.filter(s => s != none).flatten())
      }

      return (
        induced: induced,
        annotated: (type: "inert", content: folded-content),
        has-draw: false,
        has-motif: true,
        static-content: folded-content,
        transformer: none,
        is-wrapper: false,
        subs: subs,
      )
    }

    let assemble = if is-seq {
      _make-seq-assembler(static-segments, transformers)
    } else {
      _make-func-assembler(func, args, static-segments, transformers)
    }

    return (
      induced: induced,
      annotated: (
        type: "container",
        assemble: assemble,
        children: dynamic-children,
      ),
      has-draw: true,
      has-motif: true,
      static-content: none,
      transformer: none,
      is-wrapper: false,
      subs: subs,
    )
  }

  // 4. ATOMIC CONTENT
  return (
    induced: (),
    annotated: (type: "inert", content: node),
    has-draw: false,
    has-motif: false,
    static-content: node,
    transformer: none,
    is-wrapper: false,
    subs: _no-subs,
  )
}

#let preprocess-tree(node, key: <motif>) = {
  let res = _preprocess(node, key, rel-id: 0)
  let annotated = if res.at("transformer", default: none) != none {
    (
      type: "container",
      assemble: motifs => (res.transformer)(motifs.at(0)),
      children: (res.annotated,),
    )
  } else {
    res.annotated
  }
  return (
    induced-subgraph: res.induced,
    annotated-tree: annotated,
    subscriptions: res.subs,
  )
}

// ----------------------------------------------------------------------------
// ESCALATING FIXPOINT EVALUATION (Rounds over the State Tree)
// ----------------------------------------------------------------------------

// The engine updates the system fields of contexts in place instead of
// calling set-system-fields / get-system-field: Typst hashes the arguments of
// every closure call, and hashing the context in each helper call dominates
// the engine overhead when the context is large.

// Evaluates one level of the induced subgraph (the root level or the body of a
// motif) for one round.
//
//   nodes    induced nodes of the level (`none`: motif outside the subgraph)
//   level    state of the level from the previous round, or `none` in round 0
//   ctx      context the level inherits (see below)
//   changed  `ctx` differs from the previous round in a way `delta` does not
//            describe (a changed `sys`, or anything below a `subscribe: auto`)
//   track    whether the caller needs to know if a public signal changed
//   round    number of the round (kept in the entries for the statistics)
//   inj      injected values of this round, as `metadata(dictionary)` (Typst
//            caches the hash of content, not of dictionaries)
//   delta    `(any, keys, force)`: whether and at which subscription paths the
//            values of this level changed since the previous round; `force`
//            evaluates every motif (escalation=off)
//
// Context model. The effective context of a level is the injected values,
// shadowed by the inherited ones. A motif with `subscribe: auto` sees all of
// it. A motif with declared paths sees `sys` and exactly these values, and its
// scope's additions are merged into the context its children inherit. Parents
// reach their children only through scope, so below a node whose subtree
// declares all its reads (no `auto`), the engine passes on just `sys` and the
// values of the paths subscribed in that subtree, compares them with the
// previous round, and evaluates only the children whose values changed.
//
// Returns (level, signals, signals-changed, dirty). `dirty` is true when an
// entry of the level needs another round (its own store or a store below it
// changed).
//
// A level of the state tree is `metadata(entries)`, with one entry per induced
// node (`none` for placeholders); the wrapper keeps Typst from hashing the
// whole subtree in every recursive call.
//
// State entry of a motif:
//   ctx       input of the motif after its scope (with relative-id), passed to
//             measure/draw
//   vin       input of the motif before its scope (`none` for `auto`)
//   adds/dsys what its scope added to the context and the `sys` it passes on
//             (declared motifs)
//   down      context an `auto` motif passes on (its scope result)
//   kids      `(ctx, inj)` the body inherits (in the rounds and in the draw
//             pass)
//   public    public signal (after the debug decoration), sent to the parent
//   view      private view data for draw
//   store     local store returned by measure in its latest run
//   used      store that was injected into `ctx`
//   children  state of the body (a level) or `none`
//   dirty     the entry or an entry below it must be evaluated again
//   er/sr/mr  round of the latest evaluation / scope call / measure call
#let _no-inj = metadata((:))
#let _no-delta = (any: false, groups: (:), force: false)

// Context an `auto` motif passes on: its scope result without the store and
// without the injected values it neither inherited nor changed (children get
// those from `inj` again), as on every other engine.
#let _auto-down(cout, ctx, inj) = {
  let d = cout
  if "store" in d.at("sys", default: (:)) { let _ = d.sys.remove("store") }
  for (k, v) in inj.value {
    if k not in ctx and d.at(k, default: none) == v { let _ = d.remove(k) }
  }
  d
}

// The loop below inlines `select` and `diff` (and does not call helpers per
// path): Typst hashes the arguments of every closure call, and one call per
// path and node cost more than the evaluations the subscriptions save.
#let _eval-level(nodes, level, ctx, changed, track, round, inj, delta) = {
  let entries = if level == none { none } else { level.value }
  let new-entries = ()
  let collected = ()
  let any-changed = false
  let any-dirty = false
  // Effective context of the level: injected values, shadowed by inherited ones.
  let eff = if inj.value.len() == 0 { ctx } else { inj.value + ctx }

  for (i, node) in nodes.enumerate() {
    if node == none {
      new-entries.push(none)
      continue
    }
    let old = if entries == none { none } else { entries.at(i) }

    // Does a changed value reach this subtree?
    let touched = delta.force
    if not touched and delta.any {
      if node.watch.all {
        touched = true
      } else {
        for (k1, dspec) in delta.groups {
          let wspec = node.watch.groups.at(k1, default: none)
          if wspec == none { continue }
          if wspec == true or dspec == true {
            touched = true
          } else {
            for (k2, _) in dspec {
              if k2 in wspec {
                touched = true
                break
              }
            }
          }
          if touched { break }
        }
      }
    }

    // Clean subtree: no changed value reaches it and nothing below it is
    // dirty, so the previous round's results are still valid.
    if old != none and not changed and not old.dirty and not touched {
      new-entries.push(old)
      if old.public != none { collected.push(old.public) }
      continue
    }

    // Input: the whole effective context for `auto`, otherwise `sys` and the
    // subscribed values (inlined `select`).
    let vin = if node.sub == none { eff } else {
      let v = (:)
      for (k1, spec) in node.sub {
        let x = eff.at(k1, default: none)
        if x == none { continue }
        if spec == true {
          v.insert(k1, x)
        } else if type(x) == dictionary {
          let part = (:)
          for (k2, _) in spec {
            let y = x.at(k2, default: none)
            if y != none { part.insert(k2, y) }
          }
          if part.len() > 0 { v.insert(k1, part) }
        }
      }
      v.insert("sys", eff.at("sys", default: (:)))
      v
    }
    let vin-changed = if old == none or delta.force { true } else if node.sub == none {
      changed or delta.any
    } else { vin != old.vin }

    // 1. SCOPE: again when the input or the own store changed.
    let store-in = if old == none { none } else { old.store }
    let rescope = old == none or vin-changed or store-in != old.used
    let (local-ctx, adds, dsys, auto-down, sr) = if rescope {
      // The own store is visible to scope, measure and draw of the motif but
      // not to its children.
      let c = vin
      if store-in != none {
        if "sys" in c { c.sys.insert("store", store-in) } else { c.insert("sys", (store: store-in)) }
      }
      let c2 = if node.scope != none { tracker.eval-scope(node.scope, c) } else { c }
      if "sys" in c2 { c2.sys.insert("relative-id", node.rel-id) } else { c2.insert("sys", (relative-id: node.rel-id)) }
      let r = if node.scope != none { round } else if old == none { -1 } else { old.sr }
      if node.sub == none {
        (c2, none, none, _auto-down(c2, ctx, inj), r)
      } else {
        // What the scope added or changed (without `sys`).
        let a = (:)
        for (k, v) in c2 {
          if k != "sys" and c.at(k, default: none) != v { a.insert(k, v) }
        }
        let ds = c2.sys
        if "store" in ds { let _ = ds.remove("store") }
        (c2, a, ds, none, r)
      }
    } else {
      (old.ctx, old.adds, old.dsys, old.down, old.sr)
    }

    // Context of the body: everything below an `auto` motif, otherwise `sys`
    // and the values the body subscribed to (inlined `select`/`diff`).
    let d = if node.sub == none { auto-down } else {
      let x = if adds.len() == 0 { ctx } else { ctx + adds }
      x.insert("sys", dsys)
      x
    }
    let old-kids = if old == none { none } else { old.kids }
    let (kids, kchanged, kdelta) = if node.below.all {
      let k = (ctx: d, inj: inj)
      (k, old-kids == none or delta.force or d != old-kids.ctx, delta)
    } else {
      let src = if inj.value.len() == 0 { d } else { inj.value + d }
      let lv = (:)
      for (k1, spec) in node.below.groups {
        let x = src.at(k1, default: none)
        if x == none { continue }
        if spec == true {
          lv.insert(k1, x)
        } else if type(x) == dictionary {
          let part = (:)
          for (k2, _) in spec {
            let y = x.at(k2, default: none)
            if y != none { part.insert(k2, y) }
          }
          if part.len() > 0 { lv.insert(k1, part) }
        }
      }
      lv.insert("sys", d.at("sys", default: (:)))
      if old-kids == none {
        ((ctx: lv, inj: _no-inj), true, (any: false, groups: (:), force: delta.force))
      } else {
        let prev = old-kids.ctx
        let out = (:)
        if lv != prev {
          for (k1, spec) in node.below.groups {
            let a = lv.at(k1, default: none)
            let b = prev.at(k1, default: none)
            if a == b { continue }
            if spec == true {
              out.insert(k1, true)
            } else {
              let part = (:)
              for (k2, _) in spec {
                let a2 = if type(a) == dictionary { a.at(k2, default: none) } else { none }
                let b2 = if type(b) == dictionary { b.at(k2, default: none) } else { none }
                if a2 != b2 { part.insert(k2, true) }
              }
              if part.len() > 0 { out.insert(k1, part) }
            }
          }
        }
        (
          (ctx: lv, inj: _no-inj),
          delta.force or lv.at("sys", default: none) != prev.at("sys", default: none),
          (any: out.len() > 0, groups: out, force: delta.force),
        )
      }
    }

    // 2. CHILDREN: only the subtrees that a changed value reaches or that
    // are dirty.
    let watch = not rescope and node.measure != none
    let (child-level, signals, children-changed, children-dirty) = if node.children.len() == 0 {
      (none, (), false, false)
    } else {
      _eval-level(
        node.children,
        if old == none { none } else { old.children },
        kids.ctx,
        kchanged,
        watch,
        round,
        kids.inj,
        kdelta,
      )
    }

    // 3. MEASURE: again when the input or a child signal changed.
    let measured = node.measure != none and (rescope or children-changed)
    let (public, view, store) = if node.measure == none {
      (none, none, none)
    } else if measured {
      let res = tracker.eval-measure(node.measure, local-ctx, signals)
      let my-public = res.at(0)
      if type(my-public) == dictionary {
        if local-ctx.at("sys", default: (:)).at("debug", default: false) {
          my-public = frame.add-sys(my-public, (children: signals))
        }
      }
      (my-public, res.at(1), res.at(2, default: none))
    } else {
      (old.public, old.view, old.store)
    }

    // Bubble-up: the parent re-measures only if a signal really changed.
    if track and measured and (old == none or public != old.public) { any-changed = true }

    let dirty = children-dirty or store != store-in
    if dirty { any-dirty = true }
    if public != none { collected.push(public) }
    new-entries.push((
      ctx: local-ctx,
      vin: if node.sub == none { none } else { vin },
      adds: adds,
      dsys: dsys,
      down: auto-down,
      kids: kids,
      public: public,
      view: view,
      store: store,
      used: store-in,
      children: child-level,
      dirty: dirty,
      er: round,
      sr: sr,
      mr: if measured { round } else if old == none { -1 } else { old.mr },
    ))
  }

  (metadata(new-entries), frame.normalize(collected), any-changed, any-dirty)
}

/// Evaluates one round of the induced subgraph.
///
/// `state` is the state tree of the previous round (`none` in round 0),
/// `changed` says that the root context changed, `inj` is the injected context
/// of this round (`metadata(dictionary)`) and `delta` describes what changed in
/// it since the previous round (see `_eval-level`). Returns
/// `(state, payload, dirty)`; `dirty` means that some local store changed and
/// the next round must evaluate the marked subtrees again.
#let evaluate-round(ctx, induced, state, changed, round, inj, delta) = {
  let (level, payload, _, dirty) = _eval-level(induced, state, ctx, changed, false, round, inj, delta)
  (level, payload, dirty)
}

/// Counts the motifs of a state tree that were evaluated in `round`, and the
/// scope and measure calls of that round.
#let round-stats(state, round) = {
  let stats = (motifs: 0, evaluated: 0, scope: 0, measure: 0)
  if state == none { return stats }
  for e in state.value {
    if e == none { continue }
    let sub = round-stats(e.children, round)
    stats.motifs += 1 + sub.motifs
    stats.evaluated += int(e.er == round) + sub.evaluated
    stats.scope += int(e.sr == round) + sub.scope
    stats.measure += int(e.mr == round) + sub.measure
  }
  stats
}

// ----------------------------------------------------------------------------
// CONSTRUCT & RENDER ENGINE (Deforested Container Injection)
// ----------------------------------------------------------------------------

// Draws the skeleton from the final state tree. Scope and measure ran in the
// rounds with `sys.pass = "measure"`; draw functions get `sys.pass = "draw"`.
// `ctx` and `inj` are the context and injected values of the current level
// (for a motif of the rounds: the `kids` of its entry).
#let construct(annotated-node, state, ctx: (:), inj: metadata((:))) = {
  if annotated-node == none { return none }

  let node-type = annotated-node.type

  if node-type == "inert" {
    return annotated-node.content
  }

  if node-type == "motif" {
    let rel-id = annotated-node.rel-id
    let entry = if state == none { none } else { state.value.at(rel-id, default: none) }

    if entry != none {
      let body-content = construct(annotated-node.body, entry.children, ctx: entry.kids.ctx, inj: entry.kids.inj)
      if annotated-node.draw == none { return body-content }
      let draw-ctx = entry.ctx
      if "sys" in draw-ctx { draw-ctx.sys.insert("pass", "draw") } else { draw-ctx.insert("sys", (pass: "draw")) }
      return tracker.eval-draw(annotated-node.draw, draw-ctx, entry.public, entry.view, body-content)
    }

    // Motif outside the induced subgraph (no measure, no measuring motif
    // below it): its scope only matters for the draw pass. Same context
    // model as in the rounds; its body gets the unrestricted context.
    let eff = if inj.value.len() == 0 { ctx } else { inj.value + ctx }
    let vin = if annotated-node.sub == none { eff } else {
      let v = select(eff, annotated-node.sub)
      v.insert("sys", eff.at("sys", default: (:)))
      v
    }
    let c2 = if annotated-node.scope != none { tracker.eval-scope(annotated-node.scope, vin) } else { vin }
    if "sys" in c2 { c2.sys.insert("relative-id", rel-id) } else { c2.insert("sys", (relative-id: rel-id)) }
    let body-ctx = if annotated-node.sub == none { _auto-down(c2, ctx, inj) } else {
      let x = ctx
      for (k, v) in c2 {
        if k != "sys" and vin.at(k, default: none) != v { x.insert(k, v) }
      }
      x.insert("sys", c2.sys)
      x
    }
    let body-content = construct(annotated-node.body, none, ctx: body-ctx, inj: inj)
    if annotated-node.draw == none { return body-content }
    let draw-ctx = c2
    draw-ctx.sys.insert("pass", "draw")
    return tracker.eval-draw(annotated-node.draw, draw-ctx, none, none, body-content)
  }

  if node-type == "container" {
    let rendered-children = ()
    for c in annotated-node.children {
      rendered-children.push(construct(c, state, ctx: ctx, inj: inj))
    }
    return (annotated-node.assemble)(rendered-children)
  }

  return none
}
