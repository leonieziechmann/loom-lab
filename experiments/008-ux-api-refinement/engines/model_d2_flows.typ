// ==============================================================================
//  Model D2: First-Class Flows ("Schaltplan / Pipes" Mental Model)
// ==============================================================================
// Mental Model:
//   1. Declare the dataflows of your package ONCE at the top — like a circuit diagram!
//        - `flow-inherit`  (P1 ↓) : scoped top-down values
//        - `flow-sum` / `flow-max` (P2 ↑) : tree aggregation (gives BOTH `subtotal` & `total`!)
//        - `flow-counter`  (P4 →) : 1-based counter (global or reset per container)
//        - `flow-scan`     (P4 →) : running accumulator (gives `after`, `entry-of`, `exit-of`, `final`, `min-of`!)
//        - `flow-seen`     (P4+P5): First-Use tracker (`mark-seen`, `is-first`, `all-seen`)
//        - `flow-collect`  (P5 ✦) : scatter-gather list (`emit`, `all-of`)
//        - `flow-table`    (P6 ⇢) : ID -> value registry (`publish`, `lookup`, `lookup-many`, `max-in`, `min-in`)
//        - `flow-edges`    (P6 ⇢) : bidirectional graph (`connect`, `incoming`, `outgoing`!)
//        - `flow-feedback` (P7 ↻) : explicit iterative fixpoint (`solve`, `current`)
//   2. Components simply plug into those flows via `wire:` (send/connect) and `read:` (receive for `draw`).
//   3. Evaluated iteratively at call-depth 1 (zero recursion limit, exact cycle errors).

#import "../ast.typ" as ast

// --- 1. Flow Declarations (your package's visual dataflow diagram!) ---

#let flow-inherit(name, default: none) = (__flow: "inherit", name: name, default: default)
#let flow-counter(name, per: none) = (__flow: "counter", name: name, per: per)
#let flow-scan(name, init: 0, step: (acc, delta) => acc + delta) = (__flow: "scan", name: name, init: init, step: step)
#let flow-seen(name) = (__flow: "seen", name: name)
#let flow-sum(name) = (__flow: "agg", op: "sum", name: name, init: 0)
#let flow-max(name) = (__flow: "agg", op: "max", name: name, init: 0)
#let flow-collect(name) = (__flow: "collect", name: name)
#let flow-table(name) = (__flow: "table", name: name)
#let flow-edges(name) = (__flow: "edges", name: name)
#let flow-feedback(name, init: none, max-iters: 20) = (__flow: "feedback", name: name, init: init, max-iters: max-iters)

// --- 2. Wire Operations (how a component writes into flows) ---

#let provide(fl, value) = (__wire: "provide", flow: fl, value: value)
#let step(fl) = (__wire: "counter-step", flow: fl)
#let seed(fl, value) = (__wire: "scan-seed", flow: fl, value: value)
#let push(fl, delta) = (__wire: "scan-push", flow: fl, delta: delta)
#let mark-seen(fl, key) = (__wire: "seen-mark", flow: fl, key: key)
#let emit(fl, value) = (__wire: "emit", flow: fl, value: value)
#let publish(fl, key, value) = (__wire: "publish", flow: fl, key: key, value: value)
#let connect(fl, from: (), to: ()) = {
  let fs = if type(from) == array { from } else if from == none { () } else { (from,) }
  let ts = if type(to) == array { to } else if to == none { () } else { (to,) }
  (__wire: "connect", flow: fl, from: fs, to: ts)
}
#let solve(fl, ..args) = {
  let pos = args.pos()
  assert(pos.len() == 1 and type(pos.at(0)) == function, message: "solve expects (flow, ..named-deps, (prev, d) => next)")
  (__wire: "solve", flow: fl, deps: args.named(), fn: pos.at(0))
}

// --- 3. Flow Readers (how a component reads from flows — usable in `read:` and `derive:`) ---

#let current(fl) = (__read: "current", flow: fl)
#let own-val(fl) = (__read: "own-provide", flow: fl)
#let here(fl) = (__read: "counter-here", flow: fl)
#let nearest(fl) = (__read: "counter-nearest", flow: fl)

#let after(fl) = (__read: "scan-after", flow: fl)
#let entry-of(fl) = (__read: "scan-entry", flow: fl)
#let exit-of(fl) = (__read: "scan-exit", flow: fl)
#let final-of(fl) = (__read: "scan-final", flow: fl)
#let min-of(fl) = (__read: "scan-min", flow: fl)
#let all-steps(fl) = (__read: "scan-all", flow: fl)

#let is-first(fl) = (__read: "seen-first", flow: fl)
#let all-seen(fl) = (__read: "seen-all", flow: fl)
#let all-marks(fl) = (__read: "seen-marks", flow: fl)

#let subtotal(fl) = (__read: "agg-sub", flow: fl)
#let total(fl) = (__read: "agg-total", flow: fl)
#let all-of(fl) = (__read: "collect-all", flow: fl)

#let lookup(fl, key, default: none) = (__read: "table-get", flow: fl, key: key, default: default)
#let lookup-many(fl, keys-expr, default: none) = (__read: "table-many", flow: fl, keys: keys-expr, default: default)
#let max-in(fl, default: 0) = (__read: "table-max-in", flow: fl, default: default)
#let min-in(fl, default: none) = (__read: "table-min-in", flow: fl, default: default)
#let all-entries(fl) = (__read: "table-all", flow: fl)

#let incoming(fl) = (__read: "edges-in", flow: fl)
#let outgoing(fl) = (__read: "edges-out", flow: fl)

/// Pure transformation over named flow reads: `derive(a: read1, b: read2, d => ...)`.
#let derive(..args) = {
  let pos = args.pos()
  assert(pos.len() == 1 and type(pos.at(0)) == function, message: "derive expects named reads + 1 trailing fn(d)")
  (__read: "derive", deps: args.named(), fn: pos.at(0))
}

/// Concise helper: max of a list read expression (or `default`).
#let max-of(read-expr, default: 0) = derive(xs: read-expr, d => if d.xs.len() == 0 { default } else { d.xs.fold(default, calc.max) })
/// Concise helper: min of a list read expression, falling back to `fallback-expr` if empty!
#let min-or(read-expr, fallback-expr) = derive(
  xs: read-expr,
  fb: fallback-expr,
  d => if d.xs.len() == 0 { d.fb } else { d.xs.fold(d.fb, calc.min) },
)

// --- 4. Component Constructor ---

#let _norm-wires(raw) = {
  if raw == none { return () }
  if type(raw) == dictionary and "__wire" in raw { return (raw,) }
  raw.filter(x => x != none)
}

#let component(kind, id: none, wire: (), read: (:), draw: (r, body) => body, body) = {
  ast.tag-node(
    kind,
    id: id,
    payload: (wires: _norm-wires(wire), reads: read, draw: draw),
    body,
  )
}

// --- 5. Iterative Depth-1 Flow Runtime ---

#let _try-read(tree, idx, nid, expr, cache) = {
  if type(expr) != dictionary or "__read" not in expr { return (ready: true, val: expr) }
  let rk = expr.__read

  if rk == "derive" {
    let d = (:)
    for (name, sub) in expr.deps {
      let r = _try-read(tree, idx, nid, sub, cache)
      if not r.ready { return (ready: false, val: none) }
      d.insert(name, r.val)
    }
    return (ready: true, val: (expr.fn)(d))
  }

  let fl = expr.flow
  let fn = fl.name

  // P1 / P7: `current` reads nearest ancestor providing `fl` (or solving `fl` for feedback!)
  if rk == "current" {
    let candidates = (nid,) + tree.nodes.at(nid).ancestors
    if fl.__flow == "feedback" {
      let solvers = idx.solvers.at(fn, default: ())
      for cid in candidates {
        if cid in solvers {
          let key = "fb:" + fn + ":" + str(cid)
          if key in cache { return (ready: true, val: cache.at(key)) }
          return (ready: false, val: none)
        }
      }
      if solvers.len() > 0 {
        let key = "fb:" + fn + ":" + str(solvers.at(0))
        if key in cache { return (ready: true, val: cache.at(key)) }
        return (ready: false, val: none)
      }
      return (ready: true, val: fl.init)
    }
    // Inherit flow: check nearest ancestor (not self!) with a `provide` on `fn`
    let prov-map = idx.provides.at(fn, default: (:))
    for aid in tree.nodes.at(nid).ancestors {
      if str(aid) in prov-map {
        let key = "prov:" + fn + ":" + str(aid)
        if key in cache { return (ready: true, val: cache.at(key)) }
        return (ready: false, val: none)
      }
    }
    return (ready: true, val: fl.default)
  }

  if rk == "own-provide" {
    let key = "prov:" + fn + ":" + str(nid)
    if key in cache { return (ready: true, val: cache.at(key)) }
    return (ready: false, val: none)
  }

  // P4 Counters (pre-indexed in O(1)!)
  if rk == "counter-here" {
    return (ready: true, val: idx.counters.at(fn, default: (:)).at(str(nid), default: 0))
  }
  if rk == "counter-nearest" {
    let cmap = idx.counters.at(fn, default: (:))
    for aid in (nid,) + tree.nodes.at(nid).ancestors {
      if str(aid) in cmap { return (ready: true, val: cmap.at(str(aid))) }
    }
    return (ready: true, val: 0)
  }

  // P4 Seen-Set (pre-indexed in O(1)!)
  if rk == "seen-first" {
    return (ready: true, val: idx.seen.at(fn, default: (first: (:))).first.at(str(nid), default: false))
  }
  if rk == "seen-all" {
    return (ready: true, val: idx.seen.at(fn, default: (used: ())).used)
  }
  if rk == "seen-marks" {
    return (ready: true, val: idx.seen.at(fn, default: (marks: ())).marks)
  }

  // P4 General Scan (evaluate once all seeds & pushes for `fn` are ready!)
  if rk in ("scan-after", "scan-entry", "scan-exit", "scan-final", "scan-min", "scan-all") {
    let sc-key = "scan:" + fn
    if sc-key not in cache { return (ready: false, val: none) }
    let sc = cache.at(sc-key)
    if rk == "scan-after" { return (ready: true, val: sc.after.at(str(nid), default: sc.init)) }
    if rk == "scan-final" { return (ready: true, val: sc.final) }
    if rk == "scan-min"   { return (ready: true, val: sc.min) }
    if rk == "scan-all"   { return (ready: true, val: sc.all) }
    // `entry-of` / `exit-of` on a container node `nid`!
    let c = tree.nodes.at(nid)
    let first-before = none
    let last-after = none
    for p in sc.steps {
      if p.nid >= c.nid and p.nid <= c.sub-end {
        if first-before == none { first-before = p.before }
        last-after = p.after
      }
    }
    if first-before == none {
      // No pushes inside this container: find last push before `c.nid`
      let cur = sc.init
      for p in sc.steps { if p.nid < c.nid { cur = p.after } }
      return (ready: true, val: cur)
    }
    return (ready: true, val: if rk == "scan-entry" { first-before } else { last-after })
  }

  // P2 Tree Aggregation (`subtotal` & `total`)
  if rk == "agg-sub" or rk == "agg-total" {
    let emits = idx.emits.at(fn, default: ())
    let vals = ()
    for em in emits {
      if rk == "agg-sub" and not ast.in-subtree(tree, nid, em.nid) { continue }
      if em.key not in cache { return (ready: false, val: none) }
      vals.push(cache.at(em.key))
    }
    if fl.op == "sum" { return (ready: true, val: vals.sum(default: fl.init)) }
    if fl.op == "max" { return (ready: true, val: if vals.len() == 0 { fl.init } else { vals.fold(fl.init, calc.max) }) }
  }

  // P5 Scatter-Gather Collect
  if rk == "collect-all" {
    let emits = idx.emits.at(fn, default: ())
    let vals = ()
    for em in emits {
      if em.key not in cache { return (ready: false, val: none) }
      vals.push(cache.at(em.key))
    }
    return (ready: true, val: vals)
  }

  // P6 Edges (`incoming` & `outgoing` — pre-indexed in O(1)!)
  if rk == "edges-in" or rk == "edges-out" {
    let my-id = tree.nodes.at(nid).id
    if my-id == none { return (ready: true, val: ()) }
    let g = idx.edges.at(fn, default: (in-map: (:), out-map: (:)))
    let tbl = if rk == "edges-in" { g.in-map } else { g.out-map }
    return (ready: true, val: tbl.at(str(my-id), default: ()))
  }

  // P6 Table (`lookup`, `lookup-many`, `max-in`, `min-in`, `all-entries`)
  if rk == "table-get" {
    if expr.key == none { return (ready: true, val: expr.default) }
    let tmap = idx.tables.at(fn, default: (:))
    if str(expr.key) not in tmap { return (ready: true, val: expr.default) }
    let key = tmap.at(str(expr.key)).key
    if key in cache { return (ready: true, val: cache.at(key)) }
    return (ready: false, val: none)
  }
  if rk == "table-many" {
    let rk-res = _try-read(tree, idx, nid, expr.keys, cache)
    if not rk-res.ready { return (ready: false, val: none) }
    let tmap = idx.tables.at(fn, default: (:))
    let vals = ()
    for id-val in rk-res.val {
      if str(id-val) not in tmap { vals.push(expr.default); continue }
      let key = tmap.at(str(id-val)).key
      if key not in cache { return (ready: false, val: none) }
      vals.push(cache.at(key))
    }
    return (ready: true, val: vals)
  }
  if rk == "table-max-in" or rk == "table-min-in" {
    let entries = idx.table-list.at(fn, default: ())
    let vals = ()
    for en in entries {
      if not ast.in-subtree(tree, nid, en.nid) { continue }
      if en.key not in cache { return (ready: false, val: none) }
      vals.push(cache.at(en.key))
    }
    if vals.len() == 0 { return (ready: true, val: expr.default) }
    if rk == "table-max-in" { return (ready: true, val: vals.fold(expr.default, calc.max)) }
    return (ready: true, val: vals.slice(1).fold(vals.at(0), calc.min))
  }
  if rk == "table-all" {
    let entries = idx.table-list.at(fn, default: ())
    let out = (:)
    for en in entries {
      if en.key not in cache { return (ready: false, val: none) }
      out.insert(str(en.pub-key), cache.at(en.key))
    }
    return (ready: true, val: out)
  }

  panic("Model D2: unknown read " + repr(expr))
}

#let _drain(tree, idx, pending, scans, cache) = {
  let rem = pending
  let sc-rem = scans
  let cur = cache
  while rem.len() > 0 or sc-rem.len() > 0 {
    let next-rem = ()
    let progress = false
    for item in rem {
      let r = _try-read(tree, idx, item.nid, item.expr, cur)
      if r.ready {
        cur.insert(item.key, r.val)
        progress = true
      } else {
        next-rem.push(item)
      }
    }
    rem = next-rem

    // Check if any scan flow has all its seeds & pushes ready!
    let next-sc = ()
    for sc in sc-rem {
      let ok = true
      let init-val = sc.flow.init
      for sd in sc.seeds {
        if sd.key not in cur { ok = false; break }
        init-val = cur.at(sd.key)
      }
      if ok {
        for p in sc.pushes { if p.key not in cur { ok = false; break } }
      }
      if ok {
        let acc = init-val
        let min-v = acc
        let after-map = (:)
        let steps = ()
        let all-v = ()
        for p in sc.pushes {
          let before = acc
          acc = (sc.flow.step)(acc, cur.at(p.key))
          if acc < min-v { min-v = acc }
          after-map.insert(str(p.nid), acc)
          steps.push((nid: p.nid, before: before, after: acc))
          all-v.push(acc)
        }
        cur.insert("scan:" + sc.flow.name, (
          init: init-val, final: acc, min: min-v, after: after-map, steps: steps, all: all-v,
        ))
        progress = true
      } else {
        next-sc.push(sc)
      }
    }
    sc-rem = next-sc
    if not progress { break }
  }
  (cur, rem, sc-rem)
}

#let weave(doc) = {
  let tree = ast.extract(doc)

  // Phase 0: Index all static flows (counters, seen-sets, edges, tables, provides, emits, scans, solvers)
  let provides = (:)
  let emits = (:)
  let tables = (:)
  let table-list = (:)
  let edges = (:)
  let counters-raw = (:)
  let seen = (:)
  let scan-defs = (:)
  let solvers = (:)
  let feedback-ops = ()
  let pending = ()
  let cache = (:)

  let w-seq = 0
  for n in tree.nodes {
    for w in n.payload.wires {
      let wk = w.__wire
      let fn = w.flow.name
      if wk == "provide" {
        let key = "prov:" + fn + ":" + str(n.nid)
        let pm = provides.at(fn, default: (:))
        pm.insert(str(n.nid), key)
        provides.insert(fn, pm)
        pending.push((nid: n.nid, key: key, expr: w.value))
      } else if wk == "counter-step" {
        let list = counters-raw.at(fn, default: ())
        list.push((nid: n.nid, flow: w.flow))
        counters-raw.insert(fn, list)
      } else if wk == "seen-mark" {
        let cur = seen.at(fn, default: (seen-map: (:), used: (), first: (:), marks: ()))
        let is-f = w.key not in cur.seen-map
        if is-f { cur.seen-map.insert(w.key, true); cur.used.push(w.key) }
        cur.first.insert(str(n.nid), is-f)
        cur.marks.push((key: w.key, first: is-f))
        seen.insert(fn, cur)
      } else if wk == "scan-seed" {
        let key = "scseed:" + fn + ":" + str(w-seq); w-seq += 1
        let sd = scan-defs.at(fn, default: (flow: w.flow, seeds: (), pushes: ()))
        sd.seeds.push((nid: n.nid, key: key))
        scan-defs.insert(fn, sd)
        pending.push((nid: n.nid, key: key, expr: w.value))
      } else if wk == "scan-push" {
        let key = "scpush:" + fn + ":" + str(w-seq); w-seq += 1
        let sd = scan-defs.at(fn, default: (flow: w.flow, seeds: (), pushes: ()))
        sd.pushes.push((nid: n.nid, key: key))
        scan-defs.insert(fn, sd)
        pending.push((nid: n.nid, key: key, expr: w.delta))
      } else if wk == "emit" {
        let key = "emit:" + fn + ":" + str(w-seq); w-seq += 1
        let list = emits.at(fn, default: ())
        list.push((nid: n.nid, key: key))
        emits.insert(fn, list)
        pending.push((nid: n.nid, key: key, expr: w.value))
      } else if wk == "publish" {
        let key = "pub:" + fn + ":" + str(w.key)
        let tm = tables.at(fn, default: (:))
        tm.insert(str(w.key), (nid: n.nid, key: key))
        tables.insert(fn, tm)
        let tl = table-list.at(fn, default: ())
        tl.push((nid: n.nid, pub-key: w.key, key: key))
        table-list.insert(fn, tl)
        pending.push((nid: n.nid, key: key, expr: w.value))
      } else if wk == "connect" {
        let g = edges.at(fn, default: (in-map: (:), out-map: (:)))
        for f-id in w.from {
          for t-id in w.to {
            let ol = g.out-map.at(str(f-id), default: ())
            ol.push(t-id)
            g.out-map.insert(str(f-id), ol)
            let il = g.in-map.at(str(t-id), default: ())
            il.push(f-id)
            g.in-map.insert(str(t-id), il)
          }
        }
        edges.insert(fn, g)
      } else if wk == "solve" {
        let sl = solvers.at(fn, default: ())
        sl.push(n.nid)
        solvers.insert(fn, sl)
        feedback-ops.push((nid: n.nid, flow: w.flow, key: "fb:" + fn + ":" + str(n.nid), deps: w.deps, fn: w.fn))
      }
    }
  }

  // Finalize pre-indexed counters (supporting `per: none` = parent, `"doc"`, or container kind!)
  let counters = (:)
  for (fn, entries) in counters-raw {
    let per = entries.at(0).flow.per
    let buckets = (:)
    let out = (:)
    for e in entries {
      let bk = if per == "doc" {
        "doc"
      } else if per == none {
        str(tree.nodes.at(e.nid).parent)
      } else {
        str(ast.find-ancestor(tree, e.nid, per))
      }
      let next-n = buckets.at(bk, default: 0) + 1
      buckets.insert(bk, next-n)
      out.insert(str(e.nid), next-n)
    }
    counters.insert(fn, out)
  }

  let idx = (
    provides: provides,
    emits: emits,
    tables: tables,
    table-list: table-list,
    edges: edges,
    counters: counters,
    seen: seen,
    solvers: solvers,
  )
  let scans = scan-defs.values()

  // Phase 1a: Drain all acyclic flows (Call-Depth 1!)
  (cache, pending, scans) = _drain(tree, idx, pending, scans, cache)

  // Phase 1b: Resolve explicit feedback fixpoints (P7)
  while feedback-ops.len() > 0 {
    let fb-rem = ()
    let fb-prog = false
    for fb in feedback-ops {
      let cur-val = fb.flow.init
      let solved = false
      for _ in range(fb.flow.max-iters) {
        let trial-cache = cache + ((fb.key): cur-val)
        let (trial-out, _, _) = _drain(tree, idx, pending, scans, trial-cache)
        let d = (:)
        let ok = true
        for (name, sub) in fb.deps {
          let r = _try-read(tree, idx, fb.nid, sub, trial-out)
          if not r.ready { ok = false; break }
          d.insert(name, r.val)
        }
        if not ok { break }
        solved = true
        let nxt = (fb.fn)(cur-val, d)
        if nxt == cur-val { break }
        cur-val = nxt
      }
      if solved {
        cache.insert(fb.key, cur-val)
        fb-prog = true
        (cache, pending, scans) = _drain(tree, idx, pending, scans, cache)
      } else {
        fb-rem.push(fb)
      }
    }
    feedback-ops = fb-rem
    if not fb-prog and feedback-ops.len() > 0 {
      panic("Model D2: unresolved feedback flows " + repr(feedback-ops.map(x => x.key)))
    }
  }

  if pending.len() > 0 or scans.len() > 0 {
    panic("Model D2 cycle detected among flows: " + repr(pending.map(x => x.key) + scans.map(s => s.flow.name)))
  }

  // Phase 2: Resolve each component's `read:` map and render `draw(r, body)`
  let resolved = ()
  for n in tree.nodes {
    let rmap = (id: n.id)
    for (k, rexpr) in n.payload.reads {
      let res = _try-read(tree, idx, n.nid, rexpr, cache)
      assert(res.ready, message: "Model D2: unread flow in draw for " + n.kind + "." + k)
      rmap.insert(k, res.val)
    }
    resolved.push(rmap)
  }

  ast.render(doc, (nid, body) => {
    let draw = tree.nodes.at(nid).payload.draw
    if draw == none { body } else { draw(resolved.at(nid), body) }
  })
}
