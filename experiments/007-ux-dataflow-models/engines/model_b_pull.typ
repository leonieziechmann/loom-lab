// ==============================================================================
//  Model B: Pull-Query / Salsa-Style (`ask(attr, of: ...)`)
// ==============================================================================
// Mental Model:
//   Write normal, idiomatic Typst functions `ask => ...`!
//   Whenever you need any value — from self, parent, children, previous sibling,
//   previous occurrence in doc, another node by ID, or reverse backlinks — just
//   call `ask("attr", of: <target>)`.
//   Display-only nodes need ZERO `attrs`: `draw: (ask, body) => ...` queries directly!
//
// Properties:
//   - Most concise & natural Typst syntax (no `cell(...)` wrapper, supports dynamic queries).
//   - Automatic cycle detection on `(node, attr)` granularity.
//   - Explicit `fixpoint(init:, ask => ...)` for true cycles (P7).
//   - NOTE: Because dynamic `ask` closures pull recursively, chains longer than ~25
//     uncached hops can hit Typst's hard 80-frame recursion limit (we mitigate via
//     pre-caching across top-level nodes and avoiding extra `.map` closure frames).

#import "../ast.typ" as ast

// --- Target Descriptors (passed to `of:` in `ask`) ---

#let self-target = (__tgt: "self")
#let ancestor(kind) = (__tgt: "ancestor", kind: kind)
#let children(kind, stop-at: auto) = (__tgt: "children", kind: kind, stop-at: stop-at)
#let descendants(kind) = (__tgt: "descendants", kind: kind)
#let prev(kind, within: none) = (__tgt: "prev", kind: kind, within: within)
#let prev-doc(kind) = (__tgt: "prev-doc", kind: kind)
#let id(kind, target-id) = (__tgt: "id", kind: kind, id: target-id)
#let ids(kind, target-ids) = (__tgt: "ids", kind: kind, ids: target-ids)
#let all(kind) = (__tgt: "all", kind: kind)
#let first(kind) = (__tgt: "first", kind: kind)
#let backlinks(kind, via) = (__tgt: "backlinks", kind: kind, via: via)

/// Explicit iterative fixpoint cell (only needed for true cycles like P7).
#let fixpoint(init: none, max-iters: 20, fn) = (
  __fp: true,
  init: init,
  max-iters: max-iters,
  fn: fn,
)

/// Defines a motif node with demand-driven `attrs` and `draw(ask, body)`.
#let node(kind, id: none, attrs: (:), draw: (ask, body) => body, body) = {
  ast.tag-node(kind, id: id, payload: (attrs: attrs, draw: draw), body)
}

// --- Naive Demand-Driven Evaluator (loop-based to minimize Typst stack frames) ---

#let _resolve(tree, nid, attr, stack, cache, overrides) = {
  let key = str(nid) + ":" + attr
  if key in overrides { return overrides.at(key) }
  if overrides.len() == 0 and key in cache { return cache.at(key) }
  if key in stack {
    let n = tree.nodes.at(nid)
    panic("Model B cycle detected at " + n.kind + "(" + repr(n.id) + ")." + attr + " via " + repr(stack))
  }

  let n = tree.nodes.at(nid)
  if attr == "id" and "id" not in n.payload.attrs { return n.id }
  if attr not in n.payload.attrs { return none }
  let spec = n.payload.attrs.at(attr)

  if type(spec) != function and (type(spec) != dictionary or not spec.at("__fp", default: false)) {
    return spec
  }

  let next-stack = stack + (key,)

  let make-ask(st, ov) = (a, of: self-target, default: none) => {
    let tk = of.__tgt
    if tk == "self" {
      let v = _resolve(tree, nid, a, st, cache, ov)
      return if v == none { default } else { v }
    }
    if tk == "ancestor" {
      let aid = ast.find-ancestor(tree, nid, of.kind)
      if aid == none { return default }
      let v = _resolve(tree, aid, a, st, cache, ov)
      return if v == none { default } else { v }
    }
    if tk == "children" {
      let out = ()
      for cid in ast.find-children(tree, nid, of.kind, stop-at: of.stop-at) {
        out.push(_resolve(tree, cid, a, st, cache, ov))
      }
      return out
    }
    if tk == "descendants" {
      let out = ()
      for cid in ast.find-descendants(tree, nid, of.kind) {
        out.push(_resolve(tree, cid, a, st, cache, ov))
      }
      return out
    }
    if tk == "prev" {
      let pid = ast.find-prev(tree, nid, of.kind, within: of.within)
      if pid == none { return default }
      let v = _resolve(tree, pid, a, st, cache, ov)
      return if v == none { default } else { v }
    }
    if tk == "prev-doc" {
      let pid = ast.find-prev-doc(tree, nid, of.kind)
      if pid == none { return default }
      let v = _resolve(tree, pid, a, st, cache, ov)
      return if v == none { default } else { v }
    }
    if tk == "id" {
      let tid = ast.find-by-id(tree, of.kind, of.id)
      if tid == none { return default }
      let v = _resolve(tree, tid, a, st, cache, ov)
      return if v == none { default } else { v }
    }
    if tk == "ids" {
      let out = ()
      for rid in of.ids {
        let tid = ast.find-by-id(tree, of.kind, rid)
        if tid == none { out.push(default) } else {
          let v = _resolve(tree, tid, a, st, cache, ov)
          out.push(if v == none { default } else { v })
        }
      }
      return out
    }
    if tk == "all" {
      let out = ()
      for tid in ast.find-all(tree, of.kind) {
        out.push(_resolve(tree, tid, a, st, cache, ov))
      }
      return out
    }
    if tk == "first" {
      let tid = ast.find-first(tree, of.kind)
      if tid == none { return default }
      let v = _resolve(tree, tid, a, st, cache, ov)
      return if v == none { default } else { v }
    }
    if tk == "backlinks" {
      let my-id = n.id
      if my-id == none { return () }
      let matches = ()
      for tid in ast.find-all(tree, of.kind) {
        let links = _resolve(tree, tid, of.via, st, cache, ov)
        let hit = if type(links) == array { my-id in links } else { links == my-id }
        if hit { matches.push(_resolve(tree, tid, a, st, cache, ov)) }
      }
      return matches
    }
    panic("Model B: unknown target " + repr(of))
  }

  if type(spec) == function {
    return spec(make-ask(next-stack, overrides))
  }

  // Explicit fixpoint cell: starts a fresh sub-stack `()` so nodes that depend on
  // this fixpoint can be re-evaluated cleanly under `iter-ov`!
  let cur = spec.init
  for _ in range(spec.max-iters) {
    let iter-ov = overrides + ((key): cur)
    let nxt = (spec.fn)(cur, make-ask((), iter-ov))
    if nxt == cur { return cur }
    cur = nxt
  }
  cur
}

/// Pre-resolves declared attributes into a cache (shortening pull stacks), then renders.
#let weave(doc) = {
  let tree = ast.extract(doc)
  let cache = (:)

  // Populate static values & pre-cache declared attributes in document order
  for n in tree.nodes {
    for (attr, spec) in n.payload.attrs {
      if type(spec) != function and (type(spec) != dictionary or not spec.at("__fp", default: false)) {
        cache.insert(str(n.nid) + ":" + attr, spec)
      }
    }
  }
  for n in tree.nodes {
    for attr in n.payload.attrs.keys() {
      let key = str(n.nid) + ":" + attr
      if key not in cache {
        cache.insert(key, _resolve(tree, n.nid, attr, (), cache, (:)))
      }
    }
  }

  let make-draw-ask(nid) = (a, of: self-target, default: none) => {
    let tk = of.__tgt
    if tk == "self" {
      let v = _resolve(tree, nid, a, (), cache, (:))
      return if v == none { default } else { v }
    }
    if tk == "ancestor" {
      let aid = ast.find-ancestor(tree, nid, of.kind)
      if aid == none { return default }
      let v = _resolve(tree, aid, a, (), cache, (:))
      return if v == none { default } else { v }
    }
    if tk == "children" {
      let out = ()
      for cid in ast.find-children(tree, nid, of.kind, stop-at: of.stop-at) {
        out.push(_resolve(tree, cid, a, (), cache, (:)))
      }
      return out
    }
    if tk == "descendants" {
      let out = ()
      for cid in ast.find-descendants(tree, nid, of.kind) {
        out.push(_resolve(tree, cid, a, (), cache, (:)))
      }
      return out
    }
    if tk == "all" {
      let out = ()
      for tid in ast.find-all(tree, of.kind) {
        out.push(_resolve(tree, tid, a, (), cache, (:)))
      }
      return out
    }
    if tk == "first" {
      let tid = ast.find-first(tree, of.kind)
      if tid == none { return default }
      let v = _resolve(tree, tid, a, (), cache, (:))
      return if v == none { default } else { v }
    }
    if tk == "id" {
      let tid = ast.find-by-id(tree, of.kind, of.id)
      if tid == none { return default }
      let v = _resolve(tree, tid, a, (), cache, (:))
      return if v == none { default } else { v }
    }
    if tk == "backlinks" {
      let my-id = tree.nodes.at(nid).id
      if my-id == none { return () }
      let matches = ()
      for tid in ast.find-all(tree, of.kind) {
        let links = _resolve(tree, tid, of.via, (), cache, (:))
        let hit = if type(links) == array { my-id in links } else { links == my-id }
        if hit { matches.push(_resolve(tree, tid, a, (), cache, (:))) }
      }
      return matches
    }
    panic("Model B: unsupported draw target " + repr(of))
  }

  ast.render(doc, (nid, body) => {
    let draw = tree.nodes.at(nid).payload.draw
    if draw == none { body } else { draw(make-draw-ask(nid), body) }
  })
}
