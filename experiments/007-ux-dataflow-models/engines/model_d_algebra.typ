// ==============================================================================
//  Model D: Explicit Dataflow Primitives (Algebraic Channels — Depth-1 Solver)
// ==============================================================================
// Mental Model:
//   Each of the 7 fundamental dataflow patterns from our analysis gets its OWN
//   first-class, named operator — making the mathematical shape (and guarantees!)
//   of every computation explicit in the usercode:
//     - P1 `inherit(key)`        : top-down scoped context (shadowed by `down`)
//     - P2 `fold(kind, attr, fn)`: typed bottom-up tree aggregation
//     - P4 `scan(kind, ...)`     : guaranteed-acyclic sequential prefix scan (L->R)
//     - P5 `gather`/`broadcast`  : stage-2 scatter-gather / broadcast (even into leaves!)
//     - P6 `dag-ref`/`backlinks` : explicit ID-graph lookup + reverse backlinks
//     - P7 `iterate(init:, ...)` : explicit fixpoint block for true cycles
//     - Q  Typed kinds/domains   : foreign nodes never couple unrelated operators!
//
// Evaluated iteratively at call-depth 1 (immune to Typst's recursion limit!).

#import "../ast.typ" as ast

// --- Explicit Pattern Operators ---

/// P1: Inherit a scoped key from the nearest ancestor that defines it in `down`.
#let inherit(key, default: none) = (__op: "inherit", key: key, default: default)

/// P2: Typed bottom-up fold over scoped child nodes of `kind` (`deep: true` crosses nested containers).
#let fold(kind, attr, fn, stop-at: auto, deep: false) = (
  __op: "fold",
  kind: kind,
  attr: attr,
  fn: fn,
  stop-at: stop-at,
  deep: deep,
)

/// P4: Sequential prefix scan (either within parent `scope: "local"` or `"doc"`).
#let scan(kind, attr, init: none, scope: "local", within: none, step) = (
  __op: "scan",
  kind: kind,
  attr: attr,
  init: init,
  scope: scope,
  within: within,
  step: step,
)

/// P5: Scatter-gather / broadcast read (stage 2).
#let gather(kind, attr, fn) = (__op: "gather", kind: kind, attr: attr, fn: fn)
#let broadcast(kind, attr, scope: "ancestor", default: none) = (
  __op: "broadcast",
  kind: kind,
  attr: attr,
  scope: scope,
  default: default,
)

/// P6: Point-to-point ID-DAG edge + reverse backlinks.
#let dag-ref(kind, id, attr, default: none) = (__op: "dag-ref", kind: kind, id: id, attr: attr, default: default)
#let dag-refs(kind, ids, attr, fn) = (__op: "dag-refs", kind: kind, ids: ids, attr: attr, fn: fn)
#let backlinks(kind, via, attr, fn) = (__op: "backlinks", kind: kind, via: via, attr: attr, fn: fn)

/// Local field / combine helper for combining multiple explicit operators cleanly.
#let field(name, default: none) = (__op: "field", name: name, default: default)
#let combine(..args) = {
  let pos = args.pos()
  (__op: "combine", ops: pos.slice(0, -1), fn: pos.last())
}

/// P7: Explicit iterative fixpoint operator.
#let iterate(init: none, max-iters: 20, op, fn) = (
  __op: "iterate",
  init: init,
  max-iters: max-iters,
  op: op,
  fn: fn,
)

/// Node constructor with explicit P3/P5 phase separation: `down`, `up`, `view`, `draw`.
#let motif(
  kind,
  id: none,
  down: (:),
  up: (:),
  view: (:),
  draw: (ctx, body) => body,
  body,
) = {
  ast.tag-node(
    kind,
    id: id,
    payload: (down: down, up: up, view: view, draw: draw),
    body,
  )
}

// --- Iterative Depth-1 Evaluator ---

#let _has-attr(n, attr) = (attr in n.payload.down) or (attr in n.payload.up) or (attr in n.payload.view)

#let _try-op(tree, nid, op, cache) = {
  if type(op) != dictionary or "__op" not in op { return (ready: true, val: op) }
  let k = op.__op

  let read-one(tid, attr, default) = {
    if tid == none { return (ready: true, val: default) }
    let key = str(tid) + ":" + attr
    if key in cache {
      let v = cache.at(key)
      return (ready: true, val: if v == none { default } else { v })
    }
    let tn = tree.nodes.at(tid)
    if attr == "id" { return (ready: true, val: tn.id) }
    if not _has-attr(tn, attr) { return (ready: true, val: default) }
    (ready: false, val: none)
  }

  if k == "field" { return read-one(nid, op.name, op.default) }
  if k == "inherit" {
    for aid in tree.nodes.at(nid).ancestors {
      let an = tree.nodes.at(aid)
      if op.key in an.payload.down {
        return read-one(aid, op.key, op.default)
      }
    }
    return (ready: true, val: op.default)
  }
  if k == "fold" {
    let cids = if op.deep {
      ast.find-descendants(tree, nid, op.kind)
    } else {
      ast.find-children(tree, nid, op.kind, stop-at: op.stop-at)
    }
    let vals = ()
    for cid in cids {
      let r = read-one(cid, op.attr, none)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    return (ready: true, val: (op.fn)(vals))
  }
  if k == "scan" {
    let pid = if op.scope == "doc" {
      ast.find-prev-doc(tree, nid, op.kind)
    } else {
      ast.find-prev(tree, nid, op.kind, within: op.within)
    }
    let ra = if pid == none {
      _try-op(tree, nid, op.init, cache)
    } else {
      read-one(pid, op.attr, none)
    }
    if not ra.ready { return (ready: false, val: none) }
    return (ready: true, val: (op.step)(ra.val))
  }
  if k == "gather" {
    let vals = ()
    for tid in ast.find-all(tree, op.kind) {
      let r = read-one(tid, op.attr, none)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    return (ready: true, val: (op.fn)(vals))
  }
  if k == "broadcast" {
    let tid = if op.scope == "ancestor" {
      ast.find-ancestor(tree, nid, op.kind)
    } else {
      ast.find-first(tree, op.kind)
    }
    return read-one(tid, op.attr, op.default)
  }
  if k == "dag-ref" {
    return read-one(ast.find-by-id(tree, op.kind, op.id), op.attr, op.default)
  }
  if k == "dag-refs" {
    let vals = ()
    for rid in op.ids {
      let r = read-one(ast.find-by-id(tree, op.kind, rid), op.attr, none)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    return (ready: true, val: (op.fn)(vals))
  }
  if k == "backlinks" {
    let my-id = tree.nodes.at(nid).id
    if my-id == none { return (ready: true, val: (op.fn)(())) }
    let matches = ()
    for tid in ast.find-all(tree, op.kind) {
      let rl = read-one(tid, op.via, none)
      if not rl.ready { return (ready: false, val: none) }
      let links = rl.val
      let hit = if type(links) == array { my-id in links } else { links == my-id }
      if hit {
        let rv = read-one(tid, op.attr, none)
        if not rv.ready { return (ready: false, val: none) }
        matches.push(rv.val)
      }
    }
    return (ready: true, val: (op.fn)(matches))
  }
  if k == "combine" {
    let vals = ()
    for sub in op.ops {
      let r = _try-op(tree, nid, sub, cache)
      if not r.ready { return (ready: false, val: none) }
      vals.push(r.val)
    }
    return (ready: true, val: (op.fn)(..vals))
  }
  panic("Model D: unknown op " + repr(op))
}

#let _drain-ops(tree, pending, cache) = {
  let rem = pending
  let cur = cache
  while rem.len() > 0 {
    let next-rem = ()
    let progress = false
    for item in rem {
      let r = _try-op(tree, item.nid, item.spec, cur)
      if r.ready {
        cur.insert(item.key, r.val)
        progress = true
      } else {
        next-rem.push(item)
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
  let iterates = ()

  for n in tree.nodes {
    for bucket in (n.payload.down, n.payload.up, n.payload.view) {
      for (attr, spec) in bucket {
        let key = str(n.nid) + ":" + attr
        if type(spec) != dictionary or "__op" not in spec {
          cache.insert(key, spec)
        } else if spec.__op == "iterate" {
          iterates.push((nid: n.nid, attr: attr, key: key, spec: spec))
        } else {
          pending.push((nid: n.nid, attr: attr, key: key, spec: spec))
        }
      }
    }
  }

  (cache, pending) = _drain-ops(tree, pending, cache)

  while iterates.len() > 0 {
    let it-rem = ()
    let it-prog = false
    for it in iterates {
      let cur-val = it.spec.init
      let solved = false
      for _ in range(it.spec.max-iters) {
        let trial-cache = cache + ((it.key): cur-val)
        let (trial-out, _) = _drain-ops(tree, pending, trial-cache)
        let r = _try-op(tree, it.nid, it.spec.op, trial-out)
        if not r.ready { break }
        solved = true
        let nxt = (it.spec.fn)(cur-val, r.val)
        if nxt == cur-val { break }
        cur-val = nxt
      }
      if solved {
        cache.insert(it.key, cur-val)
        it-prog = true
        (cache, pending) = _drain-ops(tree, pending, cache)
      } else {
        it-rem.push(it)
      }
    }
    iterates = it-rem
    if not it-prog and iterates.len() > 0 {
      panic("Model D: unresolved iterate ops: " + repr(iterates.map(x => x.key)))
    }
  }

  if pending.len() > 0 {
    let names = pending.map(x => {
      let n = tree.nodes.at(x.nid)
      n.kind + "(" + repr(n.id) + ")." + x.attr
    })
    panic("Model D cycle detected among ops: " + names.join(", "))
  }

  let resolved = ()
  for n in tree.nodes {
    let ctx = (id: n.id)
    for bucket in (n.payload.down, n.payload.up, n.payload.view) {
      for k in bucket.keys() {
        ctx.insert(k, cache.at(str(n.nid) + ":" + k))
      }
    }
    resolved.push(ctx)
  }

  ast.render(doc, (nid, body) => {
    let draw = tree.nodes.at(nid).payload.draw
    if draw == none { body } else { draw(resolved.at(nid), body) }
  })
}
