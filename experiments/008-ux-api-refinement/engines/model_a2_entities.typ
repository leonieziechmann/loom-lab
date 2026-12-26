// ==============================================================================
//  Model A2: Typed Entities & Schemas (Zero String-Soup, Coarse Compute Blocks)
// ==============================================================================
// Mental Model:
//   1. Declare your node types (`schema`) and scoped contexts (`context-key`) ONCE.
//      Fields become real Typst handles (`Aufgabe.points`, `Task.ef`) — zero string typos!
//   2. Every `entity` defines:
//      - `provide`: optional lexical context overrides (`bind(Tax, 0.07)`)
//      - `attrs`: single-field values, direct selectors, or reducers (`sum`, `max`, `counter`)
//      - `derive`: optional multi-field `fields(("es", "ef"), ..named-deps, d => (...))` blocks
//      - `draw`: `(self, body) => [...]`
//   3. Display-only components use `view(..named-deps, d => [...])` — zero dummy attrs!
//   4. Evaluated iteratively at call-depth 1 (unlimited chain depth, exact cycle errors).

#import "../ast.typ" as ast

// --- 1. Schemas & Typed Context Keys ---

/// Declares a typed entity schema. Every field name becomes a handle: `Task.ef`.
#let schema(kind, ..names) = {
  let out = (__schema: true, __kind: kind)
  for name in names.pos() {
    out.insert(name, (__field: true, kind: kind, name: name))
  }
  out
}

/// Declares a domain-scoped lexical context key (React-Context style shadowing).
#let context-key(name, default: none) = (__ctxkey: true, name: name, default: default)

/// Binds a `context-key` on a container entity (propagates to all descendants).
#let bind(ctx-key, value) = (__bind: true, key: ctx-key.name, value: value)

#let _kind-of(x) = if type(x) == dictionary and "__kind" in x { x.__kind } else { x }

// --- 2. Typed Selectors (take real `Schema.field` handles!) ---

#let own(name, default: none) = (__expr: "own", name: name, default: default)
#let inherited(ctx-key) = (__expr: "inherited", key: ctx-key.name, default: ctx-key.default)
#let ancestor(field, default: none) = (__expr: "ancestor", kind: field.kind, attr: field.name, default: default)
#let children(field, stop-at: auto) = (__expr: "children", kind: field.kind, attr: field.name, stop-at: stop-at)
#let descendants(field) = (__expr: "descendants", kind: field.kind, attr: field.name)
#let prev(field, within: none, default: none, fallback: none) = (
  __expr: "prev", kind: field.kind, attr: field.name, within: within, default: default, fallback: fallback,
)
#let prev-in-doc(field, default: none, fallback: none) = (
  __expr: "prev-doc", kind: field.kind, attr: field.name, default: default, fallback: fallback,
)
#let by-id(field, id-val, default: none) = (__expr: "by-id", kind: field.kind, id: id-val, attr: field.name, default: default)
#let by-ids(field, id-list, default: none) = (__expr: "by-ids", kind: field.kind, ids: id-list, attr: field.name, default: default)
#let all(field) = (__expr: "all", kind: field.kind, attr: field.name)
#let first(field, default: none) = (__expr: "first", kind: field.kind, attr: field.name, default: default)
#let referring(field, via: none) = (
  __expr: "referring", kind: field.kind, via: via.name, attr: field.name,
)

// --- 3. High-Level Reducers, Counters & Named Compute Blocks ---

#let sum(sel, default: 0) = (__expr: "reduce", op: "sum", sel: sel, default: default)
#let max-of(sel, default: 0) = (__expr: "reduce", op: "max", sel: sel, default: default)
#let min-of(sel, default: none) = (__expr: "reduce", op: "min", sel: sel, default: default)
#let last-of(sel, default: none, fallback: none) = (__expr: "reduce", op: "last", sel: sel, default: default, fallback: fallback)

/// Built-in 1-based counter (local within parent by default, or `scope: "doc"`).
#let counter(target, scope: "local", within: none) = (
  __expr: "counter", kind: _kind-of(target), scope: scope, within: if within == none { none } else { _kind-of(within) },
)

/// Single-field computation with NAMED dependencies: `compute(a: sel1, b: sel2, d => d.a + d.b)`.
#let compute(..args) = {
  let pos = args.pos()
  assert(pos.len() == 1 and type(pos.at(0)) == function, message: "compute expects named deps + 1 trailing fn(d)")
  (__expr: "calc", deps: args.named(), fn: pos.at(0))
}

/// Multi-field computation block: computes several fields at once in plain Typst!
#let fields(names, ..args) = {
  let pos = args.pos()
  assert(pos.len() == 1 and type(pos.at(0)) == function, message: "fields expects (names, ..named-deps, fn)")
  (__group: true, names: names, deps: args.named(), fn: pos.at(0))
}

/// Explicit fixpoint cell for true cycles (P7): `fixpoint(init: 1.0, allocs: ..., (prev, d) => next)`.
#let fixpoint(init: none, max-iters: 20, ..args) = {
  let pos = args.pos()
  assert(pos.len() == 1 and type(pos.at(0)) == function, message: "fixpoint expects named deps + 1 trailing fn(prev, d)")
  (__expr: "fixpoint", init: init, max-iters: max-iters, deps: args.named(), fn: pos.at(0))
}

// --- 4. Node Constructors (`entity` & zero-boilerplate `view`) ---

#let _norm-binds(raw) = {
  if raw == none { return () }
  if type(raw) == dictionary and raw.at("__bind", default: false) { return (raw,) }
  raw.filter(x => x != none)
}

#let entity(
  sch,
  id: none,
  provide: none,
  attrs: (:),
  derive: (),
  draw: (self, body) => body,
  body,
) = {
  let kind = _kind-of(sch)
  let binds = _norm-binds(provide)
  let groups = if type(derive) == dictionary and derive.at("__group", default: false) {
    (derive,)
  } else {
    derive.filter(x => x != none)
  }
  ast.tag-node(
    kind,
    id: id,
    payload: (kind: kind, binds: binds, attrs: attrs, groups: groups, draw: draw, is-view: false),
    body,
  )
}

/// Pure display component — ZERO dummy `attrs` needed!
/// Usage: `view(total: ancestor(Klausur.total), rows: all(Aufgabe.summary), d => [...])`
#let view(..args) = {
  let pos = args.pos()
  let draw-fn = pos.at(0)
  let body = if pos.len() >= 2 { pos.at(1) } else { none }
  let deps = args.named()
  ast.tag-node(
    "__view",
    id: none,
    payload: (kind: "__view", binds: (), attrs: deps, groups: (), draw: draw-fn, is-view: true),
    body,
  )
}

// --- 5. Iterative Depth-1 Evaluator ---

#let _has-field(n, attr) = {
  if attr in n.payload.attrs { return true }
  for g in n.payload.groups { if attr in g.names { return true } }
  false
}

#let _try-expr(tree, nid, expr, cache) = {
  if type(expr) != dictionary or "__expr" not in expr { return (ready: true, val: expr) }
  let k = expr.__expr

  let read-one(tid, attr, default) = {
    if tid == none { return (ready: true, val: default) }
    let key = str(tid) + ":" + attr
    if key in cache {
      let v = cache.at(key)
      return (ready: true, val: if v == none { default } else { v })
    }
    let tn = tree.nodes.at(tid)
    if attr == "id" { return (ready: true, val: tn.id) }
    if not _has-field(tn, attr) { return (ready: true, val: default) }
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

  if k == "own" { return read-one(nid, expr.name, expr.default) }
  if k == "inherited" {
    for aid in tree.nodes.at(nid).ancestors {
      let an = tree.nodes.at(aid)
      for b in an.payload.binds {
        if b.key == expr.key {
          let ck = str(aid) + ":__ctx:" + b.key
          if ck in cache {
            let v = cache.at(ck)
            return (ready: true, val: if v == none { expr.default } else { v })
          }
          return (ready: false, val: none)
        }
      }
    }
    return (ready: true, val: expr.default)
  }
  if k == "ancestor"    { return read-one(ast.find-ancestor(tree, nid, expr.kind), expr.attr, expr.default) }
  if k == "children"    { return read-many(ast.find-children(tree, nid, expr.kind, stop-at: expr.stop-at), expr.attr, none) }
  if k == "descendants" { return read-many(ast.find-descendants(tree, nid, expr.kind), expr.attr, none) }
  if k == "prev" {
    let pid = ast.find-prev(tree, nid, expr.kind, within: expr.within)
    if pid == none {
      return if expr.fallback != none { _try-expr(tree, nid, expr.fallback, cache) } else { (ready: true, val: expr.default) }
    }
    return read-one(pid, expr.attr, expr.default)
  }
  if k == "prev-doc" {
    let pid = ast.find-prev-doc(tree, nid, expr.kind)
    if pid == none {
      return if expr.fallback != none { _try-expr(tree, nid, expr.fallback, cache) } else { (ready: true, val: expr.default) }
    }
    return read-one(pid, expr.attr, expr.default)
  }
  if k == "by-id" { return read-one(ast.find-by-id(tree, expr.kind, expr.id), expr.attr, expr.default) }
  if k == "by-ids" {
    let vals = ()
    for rid in expr.ids {
      let r = read-one(ast.find-by-id(tree, expr.kind, rid), expr.attr, expr.default)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    return (ready: true, val: vals)
  }
  if k == "all"   { return read-many(ast.find-all(tree, expr.kind), expr.attr, none) }
  if k == "first" { return read-one(ast.find-first(tree, expr.kind), expr.attr, expr.default) }
  if k == "referring" {
    let my-id = tree.nodes.at(nid).id
    if my-id == none { return (ready: true, val: ()) }
    let matches = ()
    for tid in ast.find-all(tree, expr.kind) {
      let rl = read-one(tid, expr.via, none)
      if not rl.ready { return (ready: false, val: none) }
      let links = rl.val
      let hit = if type(links) == array { my-id in links } else { links == my-id }
      if hit {
        let rv = read-one(tid, expr.attr, none)
        if not rv.ready { return (ready: false, val: none) }
        matches.push(rv.val)
      }
    }
    return (ready: true, val: matches)
  }
  if k == "counter" {
    if expr.scope == "doc" {
      let list = ast.find-all(tree, expr.kind)
      let idx = list.position(x => x == nid)
      return (ready: true, val: if idx == none { 0 } else { idx + 1 })
    }
    let scope-nid = if expr.within != none { ast.find-ancestor(tree, nid, expr.within) } else { tree.nodes.at(nid).parent }
    let sibs = if scope-nid == none {
      ast.find-all(tree, expr.kind)
    } else {
      ast.find-children(tree, scope-nid, expr.kind, stop-at: none)
    }
    let idx = sibs.position(x => x == nid)
    return (ready: true, val: if idx == none { 0 } else { idx + 1 })
  }
  if k == "reduce" {
    let r = _try-expr(tree, nid, expr.sel, cache)
    if not r.ready { return (ready: false, val: none) }
    let arr = r.val
    if expr.op == "sum" { return (ready: true, val: arr.sum(default: expr.default)) }
    if expr.op == "max" { return (ready: true, val: if arr.len() == 0 { expr.default } else { arr.fold(expr.default, calc.max) }) }
    if expr.op == "min" {
      if arr.len() == 0 { return (ready: true, val: expr.default) }
      return (ready: true, val: arr.slice(1).fold(arr.at(0), calc.min))
    }
    if expr.op == "last" {
      if arr.len() > 0 { return (ready: true, val: arr.last()) }
      return if expr.fallback != none { _try-expr(tree, nid, expr.fallback, cache) } else { (ready: true, val: expr.default) }
    }
  }
  if k == "calc" {
    let d = (:)
    for (name, sub) in expr.deps {
      let r = _try-expr(tree, nid, sub, cache)
      if not r.ready { return (ready: false, val: none) }
      d.insert(name, r.val)
    }
    return (ready: true, val: (expr.fn)(d))
  }
  panic("Model A2: unknown expr " + repr(expr))
}

#let _drain(tree, pending, cache) = {
  let rem = pending
  let cur = cache
  while rem.len() > 0 {
    let next-rem = ()
    let progress = false
    for item in rem {
      if item.kind == "group" {
        let d = (:)
        let ok = true
        for (name, sub) in item.deps {
          let r = _try-expr(tree, item.nid, sub, cur)
          if not r.ready { ok = false; break }
          d.insert(name, r.val)
        }
        if ok {
          let res = (item.fn)(d)
          for fname in item.names {
            cur.insert(str(item.nid) + ":" + fname, res.at(fname, default: none))
          }
          progress = true
        } else {
          next-rem.push(item)
        }
      } else {
        let r = _try-expr(tree, item.nid, item.expr, cur)
        if r.ready {
          cur.insert(item.key, r.val)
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

#let weave(doc) = {
  let tree = ast.extract(doc)
  let cache = (:)
  let pending = ()
  let fixpoints = ()

  for n in tree.nodes {
    for b in n.payload.binds {
      let key = str(n.nid) + ":__ctx:" + b.key
      if type(b.value) != dictionary or "__expr" not in b.value {
        cache.insert(key, b.value)
      } else {
        pending.push((kind: "single", nid: n.nid, key: key, expr: b.value))
      }
    }
    for (attr, expr) in n.payload.attrs {
      let key = str(n.nid) + ":" + attr
      if type(expr) != dictionary or "__expr" not in expr {
        cache.insert(key, expr)
      } else if expr.__expr == "fixpoint" {
        fixpoints.push((nid: n.nid, key: key, expr: expr))
      } else {
        pending.push((kind: "single", nid: n.nid, key: key, expr: expr))
      }
    }
    for g in n.payload.groups {
      pending.push((kind: "group", nid: n.nid, names: g.names, deps: g.deps, fn: g.fn))
    }
  }

  (cache, pending) = _drain(tree, pending, cache)

  while fixpoints.len() > 0 {
    let fp-rem = ()
    let fp-prog = false
    for fp in fixpoints {
      let cur-val = fp.expr.init
      let solved = false
      for _ in range(fp.expr.max-iters) {
        let trial-cache = cache + ((fp.key): cur-val)
        let (trial-out, _) = _drain(tree, pending, trial-cache)
        let d = (:)
        let ok = true
        for (name, sub) in fp.expr.deps {
          let r = _try-expr(tree, fp.nid, sub, trial-out)
          if not r.ready { ok = false; break }
          d.insert(name, r.val)
        }
        if not ok { break }
        solved = true
        let nxt = (fp.expr.fn)(cur-val, d)
        if nxt == cur-val { break }
        cur-val = nxt
      }
      if solved {
        cache.insert(fp.key, cur-val)
        fp-prog = true
        (cache, pending) = _drain(tree, pending, cache)
      } else {
        fp-rem.push(fp)
      }
    }
    fixpoints = fp-rem
    if not fp-prog and fixpoints.len() > 0 {
      panic("Model A2: unresolved fixpoints " + repr(fixpoints.map(x => x.key)))
    }
  }

  if pending.len() > 0 {
    let names = pending.map(x => {
      let n = tree.nodes.at(x.nid)
      n.kind + "(" + repr(n.id) + ")." + (if x.kind == "group" { x.names.join("/") } else { x.key })
    })
    panic("Model A2 cycle detected: " + names.join(", "))
  }

  // Build clean per-node dicts for `draw`
  let resolved = ()
  for n in tree.nodes {
    let self-map = if n.payload.is-view { (:) } else { (id: n.id) }
    for attr in n.payload.attrs.keys() {
      self-map.insert(attr, cache.at(str(n.nid) + ":" + attr))
    }
    for g in n.payload.groups {
      for fname in g.names {
        self-map.insert(fname, cache.at(str(n.nid) + ":" + fname))
      }
    }
    resolved.push(self-map)
  }

  ast.render(doc, (nid, body) => {
    let n = tree.nodes.at(nid)
    let draw = n.payload.draw
    if draw == none { return body }
    if n.payload.is-view {
      if body == none { draw(resolved.at(nid)) } else { draw(resolved.at(nid), body) }
    } else {
      draw(resolved.at(nid), body)
    }
  })
}
