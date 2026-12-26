// ==============================================================================
//  Loom v3 Prototype · 4-Stage Engine (Pre -> Intertwine [+Reorder] -> Post -> Draw)
// ==============================================================================
// Clean, instrumentable prototype applying key `comemo` best practices (`LEARNINGS.md`):
//   - Typed Schemas + Parent/Field validation + Live Debug Graph (`debug: true`)
//   - Declarative `scope`, `aggregate`, `pre`, and `post` (all with `.compute` hybrid!)
//   - `metadata(...)` O(1) HashLock boxing for `nodes`, `pre-data`, `states` across all calls
//     (enables true O(N) Phase 0 AND real `comemo` subtree hits in `_eval-node`!)
//   - Toggleable `reorder`:
//       - `true` / `"all"`  : Pre-guided topological sibling ordering in ALL containers
//       - `"program"` / str : Reorder only containers matching that schema name
//       - `false` / `"none"`: Document order + automatic Jacobi fixpoint fallback for `pre.link`

#import "schema.typ" as m-schema
#import "scope.typ" as m-scope
#import "agg.typ" as m-agg
#import "pre.typ" as m-pre
#import "post.typ" as m-post

#let _seq-func = [].func()

#let motif(
  key: <loom-v3>,
  schema: none,
  id: none,
  pre: m-pre.empty,
  scope: m-scope.empty,
  aggregate: m-agg.empty,
  post: m-post.empty,
  measure: none,
  draw: none,
  body,
) = [
  #metadata((
    __v3: true,
    schema: schema,
    kind: m-schema.schema-name(schema),
    id: id,
    pre: pre,
    scope: scope,
    agg: aggregate,
    post: post,
    measure: measure,
    draw: draw,
    body: body,
  ))#key
]

// ------------------------------------------------------------------------------
// PHASE 0: O(N) AST EXTRACTION + ITERATIVE FLATTENING + PRE-SIGNALS + REORDERING
// ------------------------------------------------------------------------------

/// Pure bottom-up AST extraction (no growing accumulator passed into recursion -> O(N)!).
#let _walk-extract(node, key) = {
  if type(node) != content { return () }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == key {
    let v = node.value
    if type(v) == dictionary and v.at("__v3", default: false) {
      let kids = _walk-extract(v.body, key)
      return ((
        schema: v.schema,
        kind: v.kind,
        id: v.id,
        pre: v.pre,
        scope: v.scope,
        agg: v.agg,
        post: v.post,
        measure: v.measure,
        draw: v.draw,
        kids: kids,
      ),)
    }
  }
  if node.has("children") {
    let out = ()
    for c in node.children {
      let k = _walk-extract(c, key)
      if k.len() > 0 { out += k }
    }
    return out
  }
  if node.has("body")  { return _walk-extract(node.body, key) }
  if node.has("child") { return _walk-extract(node.child, key) }
  ()
}

/// Iterative O(N) DFS-preorder flattening into indexed `nodes` table + `roots`.
#let _flatten-trees(root-trees) = {
  let nodes = ()
  let roots = ()
  let stack = ()
  for i in range(root-trees.len() - 1, -1, step: -1) {
    stack.push((tag: "enter", tree: root-trees.at(i), parent: none, ancestors: ()))
  }
  while stack.len() > 0 {
    let top = stack.pop()
    if top.tag == "exit" {
      nodes.at(top.nid).sub-end = nodes.len() - 1
    } else {
      let t = top.tree
      let nid = nodes.len()
      nodes.push((
        nid: nid,
        schema: t.schema,
        kind: t.kind,
        id: t.id,
        parent: top.parent,
        ancestors: top.ancestors,
        children: (),
        sub-end: nid,
        pre: t.pre,
        scope: t.scope,
        agg: t.agg,
        post: t.post,
        measure: t.measure,
        draw: t.draw,
      ))
      if top.parent == none { roots.push(nid) } else { nodes.at(top.parent).children.push(nid) }
      stack.push((tag: "exit", nid: nid))
      let next-anc = (nid,) + top.ancestors
      for i in range(t.kids.len() - 1, -1, step: -1) {
        stack.push((tag: "enter", tree: t.kids.at(i), parent: nid, ancestors: next-anc))
      }
    }
  }
  (nodes, roots)
}

#let _find-ancestor-kind(nodes, nid, kind) = {
  for aid in nodes.at(nid).ancestors {
    if nodes.at(aid).kind == kind { return aid }
  }
  none
}

#let _resolve-links(cn, pubs-by-key) = {
  let out = (:)
  for lk in cn.pre.links {
    if lk.op == "link" {
      let tk = lk.kind + ":" + str(lk.target)
      let got = pubs-by-key.at(tk, default: none)
      let val = if got == none {
        lk.default
      } else if lk.field != none and type(got) == dictionary {
        got.at(lk.field, default: lk.default)
      } else {
        got
      }
      out.insert(lk.into, val)
    } else if lk.op == "links" {
      let vals = ()
      for t in lk.targets {
        let tk = lk.kind + ":" + str(t)
        let got = pubs-by-key.at(tk, default: none)
        let val = if got == none {
          lk.default
        } else if lk.field != none and type(got) == dictionary {
          got.at(lk.field, default: lk.default)
        } else {
          got
        }
        vals.push(val)
      }
      out.insert(lk.into, vals)
    }
  }
  out
}

/// Topologically orders sibling `child-nids` using declared `pre.link` / `pre.links`.
/// Takes `nodes-box` (`metadata(nodes)`) -> O(1) hash per call!
/// Fast-path: 0 links -> returns `child-nids` untouched (zero sorting overhead!).
#let _reorder-siblings(nodes-box, child-nids, do-sort) = {
  let nodes = nodes-box.value
  // Fast check: does ANY child declare a link?
  let any-link = false
  for cid in child-nids {
    if nodes.at(cid).pre.links.len() > 0 { any-link = true; break }
  }
  if not any-link {
    return (order: child-nids, has-links: false, reordered: false, cyclic: false, edges: 0)
  }

  let id-to-child = (:)
  for cid in child-nids {
    let cn = nodes.at(cid)
    if cn.kind != none and cn.id != none {
      id-to-child.insert(cn.kind + ":" + str(cn.id), cid)
    }
  }

  let has-sib-link = false
  let edge-count = 0
  let deps-by-cid = (:)
  for cid in child-nids {
    let cn = nodes.at(cid)
    let my-deps = ()
    for lk in cn.pre.links {
      let targets = if lk.op == "link" { (lk.target,) } else { lk.targets }
      for t in targets {
        let tid = id-to-child.at(lk.kind + ":" + str(t), default: none)
        if tid != none and tid != cid and tid not in my-deps {
          my-deps.push(tid)
          has-sib-link = true
          edge-count += 1
        }
      }
    }
    deps-by-cid.insert(str(cid), my-deps)
  }
  if not has-sib-link {
    return (order: child-nids, has-links: false, reordered: false, cyclic: false, edges: 0)
  }
  if not do-sort {
    return (order: child-nids, has-links: true, reordered: false, cyclic: false, edges: edge-count)
  }

  // Kahn's topological sort (preserves document order among ready siblings!)
  let in-deg = (:)
  let adj = (:)
  for cid in child-nids {
    let ds = deps-by-cid.at(str(cid))
    in-deg.insert(str(cid), ds.len())
    for d in ds {
      let list = adj.at(str(d), default: ())
      list.push(cid)
      adj.insert(str(d), list)
    }
  }

  let queue = ()
  for cid in child-nids {
    if in-deg.at(str(cid)) == 0 { queue.push(cid) }
  }

  let order = ()
  let q-idx = 0
  while q-idx < queue.len() {
    let u = queue.at(q-idx)
    q-idx += 1
    order.push(u)
    for v in adj.at(str(u), default: ()) {
      let nd = in-deg.at(str(v)) - 1
      in-deg.insert(str(v), nd)
      if nd == 0 { queue.push(v) }
    }
  }

  if order.len() < child-nids.len() {
    // True cycle among siblings -> append remaining in doc order (fixpoint fallback handles it!)
    for cid in child-nids { if cid not in order { order.push(cid) } }
    return (order: order, has-links: true, reordered: true, cyclic: true, edges: edge-count)
  }
  (order: order, has-links: true, reordered: true, cyclic: false, edges: edge-count)
}

#let _should-reorder(reorder, container-kind) = {
  if reorder == true or reorder == "all" { return true }
  if reorder == false or reorder == "none" or reorder == none { return false }
  if type(reorder) == str { return container-kind == reorder }
  if type(reorder) == array { return container-kind in reorder }
  false
}

#let _run-pre(nodes-box, roots, reorder, debug) = {
  let nodes = nodes-box.value
  let pre-vals = nodes.map(_ => (:))
  let counter-buckets = (:)
  let seen-channels = (:)
  let edge-channels = (:)
  let schema-errors = ()
  let by-kind = (:)
  let by-id = (:)

  for n in nodes {
    if n.kind != none {
      let kl = by-kind.at(n.kind, default: ())
      kl.push(n.nid)
      by-kind.insert(n.kind, kl)
      if n.id != none { by-id.insert(n.kind + ":" + str(n.id), n.nid) }
    }

    // Static parent-schema validation (replaces manual `__parent` hacks!)
    if debug and n.schema != none and type(n.schema) == dictionary and n.schema.at("__parents", default: none) != none {
      let pkind = if n.parent == none { none } else { nodes.at(n.parent).kind }
      if pkind not in n.schema.__parents {
        schema-errors.push("Schema `" + n.schema.__name + "` requires parent in " + repr(n.schema.__parents) + ", got " + repr(pkind))
      }
    }

    let pv = (:)
    for op in n.pre.ops {
      if op.op == "counter" {
        let aid = if op.per == none { none } else { _find-ancestor-kind(nodes, n.nid, op.per) }
        let bk = op.kind + ":" + (if aid == none { "doc" } else { str(aid) })
        let nxt = counter-buckets.at(bk, default: 0) + 1
        counter-buckets.insert(bk, nxt)
        pv.insert(op.into, nxt)
      } else if op.op == "seen" {
        let ch = seen-channels.at(op.channel, default: (seen-map: (:), used: ()))
        let is-f = op.key not in ch.seen-map
        if is-f { ch.seen-map.insert(op.key, true); ch.used.push(op.key) }
        seen-channels.insert(op.channel, ch)
        pv.insert(op.into, is-f)
      } else if op.op == "edges" {
        let g = edge-channels.at(op.channel, default: (in-map: (:), out-map: (:)))
        for f-id in op.from {
          for t-id in op.to {
            let ol = g.out-map.at(str(f-id), default: ()); ol.push(t-id); g.out-map.insert(str(f-id), ol)
            let il = g.in-map.at(str(t-id), default: ()); il.push(f-id); g.in-map.insert(str(t-id), il)
          }
        }
        edge-channels.insert(op.channel, g)
      } else if op.op == "compute" {
        let vals = ()
        for s in op.sources {
          if s.op == "counter" {
            let aid = if s.per == none { none } else { _find-ancestor-kind(nodes, n.nid, s.per) }
            let bk = s.kind + ":" + (if aid == none { "doc" } else { str(aid) })
            let nxt = counter-buckets.at(bk, default: 0) + 1
            counter-buckets.insert(bk, nxt)
            vals.push(nxt)
          } else if s.op == "seen" {
            let ch = seen-channels.at(s.channel, default: (seen-map: (:), used: ()))
            let is-f = s.key not in ch.seen-map
            if is-f { ch.seen-map.insert(s.key, true); ch.used.push(s.key) }
            seen-channels.insert(s.channel, ch)
            vals.push(is-f)
          }
        }
        pv.insert(op.into, (op.fn)(..vals))
      }
    }
    pre-vals.at(n.nid) = pv
  }

  // Sibling link detection + optional Pre-Guided Sibling Reordering per container
  let eval-orders = (:)
  let reordered-containers = 0
  let total-link-edges = 0

  if roots.len() > 1 {
    let root-ord = _reorder-siblings(nodes-box, roots, _should-reorder(reorder, "root"))
    if root-ord.has-links {
      eval-orders.insert("root", root-ord)
      if root-ord.reordered { reordered-containers += 1 }
      total-link-edges += root-ord.edges
    }
  }

  for n in nodes {
    if n.children.len() > 1 {
      let co = _reorder-siblings(nodes-box, n.children, _should-reorder(reorder, n.kind))
      if co.has-links {
        eval-orders.insert(str(n.nid), co)
        if co.reordered { reordered-containers += 1 }
        total-link-edges += co.edges
      }
    }
  }

  (
    pre-vals: pre-vals,
    seen-channels: seen-channels,
    edge-channels: edge-channels,
    by-kind: by-kind,
    by-id: by-id,
    eval-orders: eval-orders,
    reordered-containers: reordered-containers,
    total-link-edges: total-link-edges,
    schema-errors: schema-errors,
  )
}

// ------------------------------------------------------------------------------
// PHASE 1: INTERTWINE (`scope` ↓ -> Children [+Reorder] -> `aggregate` ↑ -> `measure`)
// ------------------------------------------------------------------------------

#let _eval-src(src, env, pre-v, link-v, store-v) = {
  if type(src) != dictionary or "__src" not in src { return src }
  let k = src.__src
  if k == "from" {
    let cur = env
    for p in src.path {
      if type(cur) != dictionary { return src.default }
      cur = cur.at(p, default: none)
      if cur == none { return src.default }
    }
    return cur
  }
  if k == "pre"   { return pre-v.at(src.key, default: src.default) }
  if k == "link"  { return link-v.at(src.key, default: src.default) }
  if k == "store" { return if store-v == none { src.default } else { store-v } }
  if k == "compute" {
    let vals = src.sources.map(s => _eval-src(s, env, pre-v, link-v, store-v))
    return (src.fn)(..vals)
  }
  src
}

#let _run-scope(sc, env, pre-v, link-v, store-v) = {
  let self-ctx = pre-v + link-v
  for op in sc.self-ops {
    if op.op == "get" {
      let cur = env
      let ok = true
      for p in op.path {
        if type(cur) != dictionary or p not in cur { ok = false; break }
        cur = cur.at(p)
      }
      let val = if ok and cur != none { cur } else { op.default }
      if op.into != auto {
        self-ctx.insert(op.into, val)
      } else if op.path.len() == 1 {
        if val != none { self-ctx.insert(op.path.at(0), val) }
      } else if val != none {
        let k1 = op.path.at(0)
        let part = self-ctx.at(k1, default: (:))
        part.insert(op.path.at(1), val)
        self-ctx.insert(k1, part)
      }
    } else if op.op == "bind" {
      self-ctx.insert(op.key, _eval-src(op.value, env, pre-v, link-v, store-v))
    }
  }
  let child-env = env
  for op in sc.put-ops {
    if op.op == "drop" {
      let _ = child-env.remove(op.key, default: none)
    } else {
      child-env.insert(op.key, _eval-src(op.value, env, pre-v, link-v, store-v))
    }
  }
  (self-ctx, child-env)
}

#let _project(sig, only) = {
  if only == none or type(sig) != dictionary { return sig }
  let out = (:)
  for k in only { if k in sig { out.insert(k, sig.at(k)) } }
  out
}

#let _eval-agg-op(op, frames) = {
  let matches = frames.filter(f => f.kind == op.kind).map(f => f.signal)
  if op.op == "one" {
    assert(matches.len() <= 1, message: "agg.one(" + op.kind + ") expected at most 1 signal, got " + str(matches.len()))
    if matches.len() == 0 {
      assert(op.optional, message: "agg.one(" + op.kind + ") required, but none found")
      return op.default
    }
    let s = matches.at(0)
    return if op.field != none { s.at(op.field, default: op.default) } else { _project(s, op.only) }
  }
  if op.op == "many" {
    return matches.map(s => if op.field != none { s.at(op.field, default: none) } else { _project(s, op.only) })
  }
  if op.op == "sum" {
    return matches.map(s => s.at(op.field, default: op.default)).sum(default: op.default)
  }
  if op.op == "max" {
    return matches.map(s => s.at(op.field, default: op.default)).fold(op.default, calc.max)
  }
  if op.op == "by-id" {
    let out = (:)
    for s in matches {
      let k = s.at(op.key, default: none)
      if k != none { out.insert(str(k), if op.field != none { s.at(op.field, default: none) } else { s }) }
    }
    return out
  }
  if op.op == "compute" {
    let vals = op.sources.map(s => _eval-agg-op(s, frames))
    return (op.fn)(..vals)
  }
  panic("Unknown agg op: " + repr(op))
}

#let _run-agg(ag, frames) = {
  if ag.ops.len() == 0 { return frames }
  let out = (:)
  for op in ag.ops { out.insert(op.into, _eval-agg-op(op, frames)) }
  out
}

/// Evaluates one node (and its subtree).
/// `nodes-box` and `pre-box` are `metadata(...)` boxes -> O(1) hash AND automatic `comemo`
/// subtree memoization whenever `(nid, env, link-v)` is unchanged across fixpoint rounds!
#let _eval-node(nodes-box, pre-box, nid, env, link-v, max-local, debug) = {
  let nodes = nodes-box.value
  let pre-data = pre-box.value
  let n = nodes.at(nid)
  let pre-v = pre-data.pre-vals.at(nid)
  let uses-store = n.scope.uses-store

  // Container ordering & link-fixpoint info from Phase 0
  let ord-info = pre-data.eval-orders.at(
    str(nid),
    default: (order: n.children, has-links: false, reordered: false, cyclic: false),
  )
  let needs-link-fp = ord-info.has-links and (not ord-info.reordered or ord-info.cyclic)
  let max-r = if uses-store or needs-link-fp { max-local } else { 1 }

  let store-v = none
  let prev-child-pubs = (:)
  let final-frames = ()
  let final-states = (:)
  let total-measures = 0
  let rounds-run = 0
  let rounds-by-kind = (:)
  let total-errors = ()

  for r in range(max-r) {
    rounds-run += 1
    if n.kind != none {
      rounds-by-kind.insert(n.kind, rounds-by-kind.at(n.kind, default: 0) + 1)
    }
    let (self-ctx, child-env) = _run-scope(n.scope, env, pre-v, link-v, store-v)

    let child-frames-by-nid = (:)
    let cur-child-pubs = (:)
    let child-states = (:)

    for cid in ord-info.order {
      let cn = nodes.at(cid)
      let c-links = if cn.pre.links.len() == 0 {
        (:)
      } else if ord-info.reordered and not ord-info.cyclic {
        _resolve-links(cn, cur-child-pubs)
      } else {
        _resolve-links(cn, prev-child-pubs)
      }

      let (c-frames, c-sts, c-m, c-lr, c-rbk, c-err) = _eval-node(nodes-box, pre-box, cid, child-env, c-links, max-local, debug)
      total-measures += c-m
      rounds-run += c-lr - 1
      for (k, v) in c-rbk.pairs() {
        rounds-by-kind.insert(k, rounds-by-kind.at(k, default: 0) + v)
      }
      total-errors += c-err
      child-frames-by-nid.insert(str(cid), c-frames)
      child-states += c-sts

      if cn.kind != none and cn.id != none and str(cid) in c-sts {
        cur-child-pubs.insert(cn.kind + ":" + str(cn.id), c-sts.at(str(cid)).public)
      }
    }

    // Reassemble child frames in ORIGINAL document order for deterministic `measure`!
    let all-frames = ()
    for cid in n.children { all-frames += child-frames-by-nid.at(str(cid)) }

    let kids-input = _run-agg(n.agg, all-frames)
    let pub = none
    let view = none
    let next-store = store-v

    if n.measure != none {
      total-measures += 1
      let res = (n.measure)(self-ctx, kids-input)
      if res != none {
        pub = res.at(0)
        view = res.at(1, default: none)
        next-store = res.at(2, default: none)
      }
      if debug and n.schema != none {
        total-errors += m-schema.validate-public(n.schema, pub)
      }
    }

    let my-frames = if n.measure == none {
      all-frames
    } else if pub == none {
      ()
    } else if n.kind != none {
      ((kind: n.kind, nid: nid, id: n.id, signal: pub),)
    } else if type(pub) == array {
      pub
    } else {
      ((kind: none, nid: nid, id: n.id, signal: pub),)
    }

    child-states.insert(str(nid), (ctx: self-ctx, public: pub, view: view))
    final-frames = my-frames
    final-states = child-states

    let store-done = (not uses-store) or (next-store == store-v)
    let links-done = (not needs-link-fp) or (r > 0 and cur-child-pubs == prev-child-pubs)
    if store-done and links-done { break }
    store-v = next-store
    prev-child-pubs = cur-child-pubs
  }

  (final-frames, final-states, total-measures, rounds-run, rounds-by-kind, total-errors)
}

// ------------------------------------------------------------------------------
// PHASE 2: POST-SIGNAL RESOLUTION (After Intertwine, Before Draw!)
// ------------------------------------------------------------------------------

#let _eval-post-op(nodes-box, pre-box, states-box, nid, op, scan-box) = {
  let nodes = nodes-box.value
  let pre-data = pre-box.value
  let states = states-box.value
  let scan-cache = scan-box.value

  let get-pub(tid, field, default) = {
    let st = states.at(str(tid), default: none)
    if st == none or st.public == none { return default }
    if field != none and type(st.public) == dictionary {
      st.public.at(field, default: default)
    } else {
      st.public
    }
  }

  let scoped-nids(kind, scope-kind) = {
    let all = pre-data.by-kind.at(kind, default: ())
    if scope-kind == none { return all }
    let sid = _find-ancestor-kind(nodes, nid, scope-kind)
    if sid == none { return all }
    let sn = nodes.at(sid)
    all.filter(tid => tid >= sn.nid and tid <= sn.sub-end)
  }

  if op.op == "one" {
    let list = scoped-nids(op.kind, op.scope)
    assert(list.len() <= 1, message: "post.one(" + op.kind + ") found " + str(list.len()) + " nodes")
    if list.len() == 0 { return op.default }
    return get-pub(list.at(0), op.field, op.default)
  }
  if op.op == "all" {
    return scoped-nids(op.kind, op.scope).map(tid => {
      let v = get-pub(tid, op.field, none)
      _project(v, op.only)
    })
  }
  if op.op == "ancestor" {
    let aid = _find-ancestor-kind(nodes, nid, op.kind)
    if aid == none { return op.default }
    return get-pub(aid, op.field, op.default)
  }
  if op.op == "by-id" {
    let tid = pre-data.by-id.at(op.kind + ":" + str(op.id), default: none)
    if tid == none { return op.default }
    return get-pub(tid, op.field, op.default)
  }
  if op.op == "seen-list" {
    return pre-data.seen-channels.at(op.channel, default: (used: ())).used
  }
  if op.op == "scan" {
    let sc-key = op.kind + ":" + op.field
    let sc = scan-cache.at(sc-key)
    if op.read == "after"  { return sc.after.at(str(nid), default: sc.init) }
    if op.read == "before" { return sc.before.at(str(nid), default: sc.init) }
    if op.read == "final"  { return sc.final }
    if op.read == "min"    { return sc.min }
    if op.read == "all"    { return sc.all }
    let c = nodes.at(nid)
    let first-b = none
    let last-a = none
    for s in sc.steps {
      if s.nid >= c.nid and s.nid <= c.sub-end {
        if first-b == none { first-b = s.before }
        last-a = s.after
      }
    }
    if first-b == none { return sc.init }
    return if op.read == "entry" { first-b } else { last-a }
  }
  if op.op == "compute" {
    let vals = op.sources.map(s => _eval-post-op(nodes-box, pre-box, states-box, nid, s, scan-box))
    return (op.fn)(..vals)
  }
  panic("Unknown post op: " + repr(op))
}

#let _run-post(nodes-box, pre-box, states-box) = {
  let nodes = nodes-box.value
  let pre-data = pre-box.value
  let states = states-box.value

  // Fast-path: check if ANY node uses `post`
  let any-post = false
  for n in nodes {
    if n.post.ops.len() > 0 { any-post = true; break }
  }
  if not any-post { return states }

  let scan-cache = (:)
  for n in nodes {
    let check-ops = ()
    for op in n.post.ops {
      if op.op == "scan" { check-ops.push(op) }
      else if op.op == "compute" {
        for s in op.sources { if s.op == "scan" { check-ops.push(s) } }
      }
    }
    for op in check-ops {
      let sc-key = op.kind + ":" + op.field
      if sc-key in scan-cache { continue }
      let acc = op.init
      let min-v = acc
      let before-map = (:)
      let after-map = (:)
      let steps = ()
      let all-v = ()
      for tid in pre-data.by-kind.at(op.kind, default: ()) {
        let st = states.at(str(tid), default: none)
        let delta = if st != none and type(st.public) == dictionary { st.public.at(op.field, default: 0) } else { 0 }
        let b = acc
        acc = (op.step)(acc, delta)
        if acc < min-v { min-v = acc }
        before-map.insert(str(tid), b)
        after-map.insert(str(tid), acc)
        steps.push((nid: tid, before: b, after: acc))
        all-v.push(acc)
      }
      scan-cache.insert(sc-key, (init: op.init, final: acc, min: min-v, before: before-map, after: after-map, steps: steps, all: all-v))
    }
  }

  let scan-box = metadata(scan-cache)
  let out-states = states
  for n in nodes {
    if n.post.ops.len() == 0 { continue }
    let st = out-states.at(str(n.nid), default: (ctx: (:), public: none, view: none))
    let ctx = st.ctx
    for op in n.post.ops {
      ctx.insert(op.into, _eval-post-op(nodes-box, pre-box, states-box, n.nid, op, scan-box))
    }
    st.ctx = ctx
    out-states.insert(str(n.nid), st)
  }
  out-states
}

// ------------------------------------------------------------------------------
// PHASE 3: DRAW + DEBUG GRAPH + RUNTIME ENTRYPOINT `weave`
// ------------------------------------------------------------------------------

#let _walk-render(node, key, cursor, nodes-box, states-box) = {
  if type(node) != content { return (node, cursor) }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == key {
    let v = node.value
    if type(v) == dictionary and v.at("__v3", default: false) {
      let nid = cursor
      let (body-out, next-cur) = _walk-render(v.body, key, cursor + 1, nodes-box, states-box)
      let n = nodes-box.value.at(nid)
      let st = states-box.value.at(str(nid), default: (ctx: (:), public: none, view: none))
      let rendered = if n.draw == none { body-out } else { (n.draw)(st.ctx, st.public, st.view, body-out) }
      return (rendered, next-cur)
    }
  }
  if node.has("children") {
    let cur = cursor
    let out = ()
    for c in node.children {
      let (r, cur2) = _walk-render(c, key, cur, nodes-box, states-box)
      cur = cur2
      out.push(r)
    }
    if f == _seq-func { return (out.filter(x => x != none).join(), cur) }
    let args = node.fields()
    let _ = args.remove("children")
    return (f(..args, ..out), cur)
  }
  if node.has("body") {
    let (r, cur2) = _walk-render(node.body, key, cursor, nodes-box, states-box)
    let args = node.fields()
    let _ = args.remove("body")
    let pos = ()
    if "alignment" in args { pos.push(args.remove("alignment")) }
    if "angle" in args { pos.push(args.remove("angle")) }
    if "dest" in args { pos.push(args.remove("dest")) }
    if "count" in args { pos.push(args.remove("count")) }
    return (f(..pos, ..args, r), cur2)
  }
  if node.has("child") {
    let (r, cur2) = _walk-render(node.child, key, cursor, nodes-box, states-box)
    let args = node.fields()
    let _ = args.remove("child")
    let pos = ()
    if "styles" in args { pos.push(args.remove("styles")) }
    return (f(..args, r, ..pos), cur2)
  }
  (node, cursor)
}

#let _build-debug-graph(nodes, pre-data) = {
  let schemas = (:)
  let agg-edges = ()
  let post-edges = ()
  for n in nodes {
    if n.kind != none {
      schemas.insert(n.kind, schemas.at(n.kind, default: 0) + 1)
    }
    let nk = if n.kind == none { "anon" } else { n.kind }
    for k in n.agg.kinds {
      let edge = k + " -> " + nk
      if edge not in agg-edges { agg-edges.push(edge) }
    }
    for op in n.post.ops {
      if "kind" in op {
        let edge = op.kind + " -[" + op.op + "]-> " + nk
        if edge not in post-edges { post-edges.push(edge) }
      }
    }
  }
  (
    schemas: schemas,
    agg-edges: agg-edges,
    post-edges: post-edges,
    link-edges: pre-data.total-link-edges,
    reordered-containers: pre-data.reordered-containers,
  )
}

#let weave(
  key: <loom-v3>,
  inputs: (:),
  injector: (ctx, payload) => (:),
  max-passes: 1,
  max-local-passes: 32,
  reorder: true,
  debug: false,
  doc,
) = {
  // Stage 0 & 1: Extract AST + iterative flatten + O(1) boxing + Pre-Signals + optional Reordering
  let root-trees = _walk-extract(doc, key)
  let (nodes, roots) = _flatten-trees(root-trees)
  let nodes-box = metadata(nodes)
  let pre-data = _run-pre(nodes-box, roots, reorder, debug)
  let pre-box = metadata(pre-data)

  // Stage 2: Intertwine (1 pass when Pre/Post/Reorder suffice; automatic Jacobi fixpoint fallback!)
  let payload = ()
  let states = (:)
  let prev-inj = none
  let prev-root-pubs = (:)
  let passes-run = 0
  let total-measures = 0
  let extra-local-rounds = 0
  let rounds-by-kind = (:)
  let all-errors = pre-data.schema-errors

  let root-ord = pre-data.eval-orders.at("root", default: (order: roots, has-links: false, reordered: false, cyclic: false))
  let root-needs-link-fp = root-ord.has-links and (not root-ord.reordered or root-ord.cyclic)
  let outer-limit = calc.max(1, if root-needs-link-fp { calc.max(max-passes, max-local-passes) } else { max-passes })

  for i in range(outer-limit) {
    let inj = injector(inputs, payload)
    if i > 0 and not root-needs-link-fp and inj == prev-inj { break }
    let env = inputs + inj
    passes-run += 1

    let new-frames-by-nid = (:)
    let cur-root-pubs = (:)
    let new-states = (:)

    for rid in root-ord.order {
      let rn = nodes.at(rid)
      let r-links = if rn.pre.links.len() == 0 {
        (:)
      } else if root-ord.reordered and not root-ord.cyclic {
        _resolve-links(rn, cur-root-pubs)
      } else {
        _resolve-links(rn, prev-root-pubs)
      }
      let (rf, rs, rm, rlr, rbk, rerr) = _eval-node(nodes-box, pre-box, rid, env, r-links, max-local-passes, debug)
      total-measures += rm
      extra-local-rounds += rlr - 1
      for (k, v) in rbk.pairs() {
        rounds-by-kind.insert(k, rounds-by-kind.at(k, default: 0) + v)
      }
      all-errors += rerr
      new-frames-by-nid.insert(str(rid), rf)
      new-states += rs
      if rn.kind != none and rn.id != none and str(rid) in rs {
        cur-root-pubs.insert(rn.kind + ":" + str(rn.id), rs.at(str(rid)).public)
      }
    }

    let new-payload = ()
    for rid in roots { new-payload += new-frames-by-nid.at(str(rid)) }
    states = new-states
    let inj-done = (i > 0 and new-payload == payload) or (not root-needs-link-fp and max-passes <= 1)
    let links-done = (not root-needs-link-fp) or (i > 0 and cur-root-pubs == prev-root-pubs)
    prev-inj = inj
    payload = new-payload
    prev-root-pubs = cur-root-pubs
    if inj-done and links-done { break }
  }

  // Stage 3: Post-Signals (after Intertwine, before Draw!)
  let states-box-pre-post = metadata(states)
  states = _run-post(nodes-box, pre-box, states-box-pre-post)

  // Stage 4: Draw
  let states-box = metadata(states)
  let rendered = _walk-render(doc, key, 0, nodes-box, states-box).at(0)

  let stats = (
    nodes: nodes.len(),
    passes: passes-run,
    extra-local-rounds: extra-local-rounds,
    rounds-by-kind: rounds-by-kind,
    measures: total-measures,
    link-edges: pre-data.total-link-edges,
    reordered-containers: pre-data.reordered-containers,
    schema-errors: all-errors,
  )

  if debug {
    assert(all-errors.len() == 0, message: "Loom v3 schema errors:\n" + all-errors.join("\n"))
  }

  [
    #rendered
    #metadata(stats)<loom-v3-stats>
    #if debug [#metadata(_build-debug-graph(nodes, pre-data))<loom-v3-debug>]
  ]
}
