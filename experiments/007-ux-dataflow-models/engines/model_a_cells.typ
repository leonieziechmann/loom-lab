// ==============================================================================
//  Model A: Declarative Attribute Cells (Static Dependency Graph — Depth-1 Solver)
// ==============================================================================
// Mental Model:
//   Every motif defines named reactive attributes (`attrs: (...)`).
//   Each attribute is either:
//     - a plain static value
//     - `cell(..selectors, fn)` — declares exact inputs, pure fn on resolved values
//     - `from(selector)`        — shorthand for forwarding one selector
//     - `fixpoint(init:, ..selectors, (prev, ..vals) => next)` — explicit cycle!
//
// Properties:
//   - Dependencies are statically visible in Phase 0 -> evaluated ITERATIVELY
//     at call-depth 1 (completely immune to Typst's 80-frame recursion cap!).
//   - Typed selectors isolate independent packages automatically (Q).
//   - Multiple attributes per node solve P3 (split ancestor/child) naturally.

#import "../ast.typ" as ast

// --- Declarative Selectors ---

#let self(attr, default: none) = (__sel: "self", attr: attr, default: default)
#let ancestor(kind, attr, default: none) = (__sel: "ancestor", kind: kind, attr: attr, default: default)
#let children(kind, attr, stop-at: auto) = (__sel: "children", kind: kind, attr: attr, stop-at: stop-at)
#let descendants(kind, attr) = (__sel: "descendants", kind: kind, attr: attr)
#let prev(kind, attr, within: none, default: none) = (__sel: "prev", kind: kind, attr: attr, within: within, default: default)
#let prev-doc(kind, attr, default: none) = (__sel: "prev-doc", kind: kind, attr: attr, default: default)
#let ref(kind, id, attr, default: none) = (__sel: "ref", kind: kind, id: id, attr: attr, default: default)
#let refs(kind, ids, attr, default: none) = (__sel: "refs", kind: kind, ids: ids, attr: attr, default: default)
#let all(kind, attr) = (__sel: "all", kind: kind, attr: attr)
#let first(kind, attr, default: none) = (__sel: "first", kind: kind, attr: attr, default: default)
#let backlinks(kind, via, attr) = (__sel: "backlinks", kind: kind, via: via, attr: attr)

// --- Cell Constructors ---

/// Declares a derived attribute from 1+ selectors and a trailing pure function.
#let cell(..args) = {
  let pos = args.pos()
  assert(pos.len() >= 2 and type(pos.last()) == function, message: "cell expects (..selectors, fn)")
  (__cell: "derived", deps: pos.slice(0, -1), fn: pos.last())
}

/// Shorthand for an attribute that directly mirrors a single selector.
#let from(sel) = (__cell: "forward", dep: sel)

/// Explicit iterative fixpoint cell (only needed for true cycles like P7).
#let fixpoint(init: none, max-iters: 20, ..args) = {
  let pos = args.pos()
  assert(pos.len() >= 2 and type(pos.last()) == function, message: "fixpoint expects (..selectors, fn)")
  (__cell: "fixpoint", init: init, max-iters: max-iters, deps: pos.slice(0, -1), fn: pos.last())
}

/// Defines a motif node with typed attributes and a `draw(self, body)` renderer.
#let node(kind, id: none, attrs: (:), draw: (self, body) => body, body) = {
  ast.tag-node(kind, id: id, payload: (attrs: attrs, draw: draw), body)
}

// --- Iterative Depth-1 Evaluator (handles arbitrary chain lengths!) ---

/// Attempts to read selector `sel` for `nid` strictly from `cache`.
/// Returns `(ready: true, val: ...)` or `(ready: false)`.
#let _try-sel(tree, nid, sel, cache) = {
  let k = sel.__sel
  let read-one(tid, attr, default) = {
    if tid == none { return (ready: true, val: default) }
    let key = str(tid) + ":" + attr
    if key in cache {
      let v = cache.at(key)
      return (ready: true, val: if v == none { default } else { v })
    }
    let tn = tree.nodes.at(tid)
    if attr == "id" { return (ready: true, val: tn.id) }
    if attr not in tn.payload.attrs { return (ready: true, val: default) }
    (ready: false, val: none)
  }
  let read-many(tids, attr, default) = {
    let vals = ()
    for tid in tids {
      let r = read-one(tid, attr, default)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    (ready: true, val: vals)
  }

  if k == "self"        { return read-one(nid, sel.attr, sel.default) }
  if k == "ancestor"    { return read-one(ast.find-ancestor(tree, nid, sel.kind), sel.attr, sel.default) }
  if k == "children"    { return read-many(ast.find-children(tree, nid, sel.kind, stop-at: sel.stop-at), sel.attr, none) }
  if k == "descendants" { return read-many(ast.find-descendants(tree, nid, sel.kind), sel.attr, none) }
  if k == "prev"        { return read-one(ast.find-prev(tree, nid, sel.kind, within: sel.within), sel.attr, sel.default) }
  if k == "prev-doc"    { return read-one(ast.find-prev-doc(tree, nid, sel.kind), sel.attr, sel.default) }
  if k == "ref"         { return read-one(ast.find-by-id(tree, sel.kind, sel.id), sel.attr, sel.default) }
  if k == "refs" {
    let vals = ()
    for rid in sel.ids {
      let r = read-one(ast.find-by-id(tree, sel.kind, rid), sel.attr, sel.default)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    return (ready: true, val: vals)
  }
  if k == "all"   { return read-many(ast.find-all(tree, sel.kind), sel.attr, none) }
  if k == "first" { return read-one(ast.find-first(tree, sel.kind), sel.attr, sel.default) }
  if k == "backlinks" {
    let my-id = tree.nodes.at(nid).id
    if my-id == none { return (ready: true, val: ()) }
    let matches = ()
    for tid in ast.find-all(tree, sel.kind) {
      let rl = read-one(tid, sel.via, none)
      if not rl.ready { return (ready: false, val: none) }
      let links = rl.val
      let hit = if type(links) == array { my-id in links } else { links == my-id }
      if hit {
        let rv = read-one(tid, sel.attr, none)
        if not rv.ready { return (ready: false, val: none) }
        matches.push(rv.val)
      }
    }
    return (ready: true, val: matches)
  }
  panic("Model A: unknown selector " + repr(sel))
}

/// Repeatedly resolves all ready non-fixpoint cells from `pending` into `cache`.
#let _drain-ready(tree, pending, cache) = {
  let rem = pending
  let cur = cache
  while rem.len() > 0 {
    let next-rem = ()
    let progress = false
    for item in rem {
      let spec = item.spec
      if spec.__cell == "forward" {
        let r = _try-sel(tree, item.nid, spec.dep, cur)
        if r.ready {
          cur.insert(item.key, r.val)
          progress = true
        } else {
          next-rem.push(item)
        }
      } else {
        let vals = ()
        let ok = true
        for s in spec.deps {
          let r = _try-sel(tree, item.nid, s, cur)
          if not r.ready { ok = false; break }
          vals.push(r.val)
        }
        if ok {
          cur.insert(item.key, (spec.fn)(..vals))
          progress = true
        } else {
          next-rem.push(item)
        }
      }
    }
    rem = next-rem
    if not progress { break }
  }
  (cur, rem)
}

/// Evaluates all cells iteratively (call depth = 1) and renders the document.
#let weave(doc) = {
  let tree = ast.extract(doc)
  let cache = (:)
  let pending = ()
  let fixpoints = ()

  for n in tree.nodes {
    for (attr, spec) in n.payload.attrs {
      let key = str(n.nid) + ":" + attr
      if type(spec) != dictionary or "__cell" not in spec {
        cache.insert(key, spec)
      } else if spec.__cell == "fixpoint" {
        fixpoints.push((nid: n.nid, attr: attr, key: key, spec: spec))
      } else {
        pending.push((nid: n.nid, attr: attr, key: key, spec: spec))
      }
    }
  }

  // 1. Drain all acyclic cells that do not depend on fixpoints
  (cache, pending) = _drain-ready(tree, pending, cache)

  // 2. Resolve explicit fixpoints (P7), re-draining dependent cells after each
  while fixpoints.len() > 0 {
    let fp-rem = ()
    let fp-prog = false
    for fp in fixpoints {
      let cur-val = fp.spec.init
      let solved = false
      for _ in range(fp.spec.max-iters) {
        let trial-cache = cache + ((fp.key): cur-val)
        let (trial-out, _) = _drain-ready(tree, pending, trial-cache)
        let vals = ()
        let ok = true
        for s in fp.spec.deps {
          let r = _try-sel(tree, fp.nid, s, trial-out)
          if not r.ready { ok = false; break }
          vals.push(r.val)
        }
        if not ok { break }
        solved = true
        let nxt = (fp.spec.fn)(cur-val, ..vals)
        if nxt == cur-val { break }
        cur-val = nxt
      }
      if solved {
        cache.insert(fp.key, cur-val)
        fp-prog = true
        (cache, pending) = _drain-ready(tree, pending, cache)
      } else {
        fp-rem.push(fp)
      }
    }
    fixpoints = fp-rem
    if not fp-prog and fixpoints.len() > 0 {
      panic("Model A: unresolved fixpoint dependencies: " + repr(fixpoints.map(x => x.key)))
    }
  }

  if pending.len() > 0 {
    let names = pending.map(x => {
      let n = tree.nodes.at(x.nid)
      n.kind + "(" + repr(n.id) + ")." + x.attr
    })
    panic("Model A cycle detected among cells: " + names.join(", "))
  }

  // Build resolved per-node dicts and render
  let resolved = ()
  for n in tree.nodes {
    let self-map = (id: n.id)
    for attr in n.payload.attrs.keys() {
      self-map.insert(attr, cache.at(str(n.nid) + ":" + attr))
    }
    resolved.push(self-map)
  }

  ast.render(doc, (nid, body) => {
    let draw = tree.nodes.at(nid).payload.draw
    if draw == none { body } else { draw(resolved.at(nid), body) }
  })
}
