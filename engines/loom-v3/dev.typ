// ==============================================================================
//  Loom v3 · Dev Evaluator, Provenance Tracker & Non-Invasive X-Ray Injector
// ==============================================================================
// Runs ONLY in Dev / Test / Debug-Report mode (0% overhead on `engine.typ`'s
// Release hot path!). 100% pure functional Typst (no outer closure mutations).

#import "../../tracker.typ" as tracker
#import "matcher.typ" as m
#import "schema.typ" as m-schema
#import "scope.typ": compile-scope
#import "provider.typ" as m-prov
#import "engine.typ" as core

#let _seq-func = [].func()
#let _space-func = [ ].func()

#let _short-val(v) = {
  if v == none { return "none" }
  let t = type(v)
  if t in (int, float, decimal, bool, ratio, length) { return repr(v) }
  if t == str {
    return if v.len() > 28 { repr(v.slice(0, 25) + "...") } else { repr(v) }
  }
  if t == function { return "<fn>" }
  if t == content { return "<content>" }
  if t == array { return "array[" + str(v.len()) + "]" }
  if t == dictionary {
    let ks = v.keys()
    let shown = if ks.len() <= 4 { ks.join(", ") } else { ks.slice(0, 4).join(", ") + ", ..." }
    return "{" + shown + "}"
  }
  str(t)
}

#let _label-of(kind, id, custom: none) = {
  let k = if kind != none { kind } else if custom != none { custom } else { "motif" }
  if id != none { k + "[" + repr(id) + "]" } else { k }
}

// ----------------------------------------------------------------------------
// 1. EXTRACT FULL MOTIF TREE (Preserves exact Typst content wrappers!)
// ----------------------------------------------------------------------------

#let _extract(node, key, counter, parent-uid, depth, ancestors, path-parts) = {
  if type(node) != content { return (motif: false, st: node, counter: counter, nodes: (:)) }
  let func = node.func()

  if func == metadata and node.has("label") {
    let v = node.value
    if type(v) == dictionary and v.at("__v3", default: false) and (key == auto or node.label == key or v.at("__synthetic", default: false)) {
      let uid = "n" + str(counter)
      let next-c = counter + 1
      let kind = v.kind
      let id = v.id
      let custom-lbl = v.at("label", default: none)
      let lbl = _label-of(kind, id, custom: custom-lbl)
      let display-kind = if kind != none { kind } else if custom-lbl != none { custom-lbl } else { "motif" }
      let my-path = path-parts + (lbl,)
      let next-anc = if kind != none { ancestors + (kind,) } else { ancestors }
      let sc = v.scope
      if type(sc) != dictionary or "__scope" not in sc { sc = compile-scope(sc) }

      let b = if type(v.body) == content {
        _extract(v.body, key, next-c, uid, depth + 1, next-anc, my-path)
      } else {
        (motif: false, st: v.body, counter: next-c, nodes: (:), child-uids: (), sk: none)
      }

      let child-uids = if b.motif { b.child-uids } else { () }
      let rec = (
        uid: uid,
        parent-uid: parent-uid,
        parent-kind: if ancestors.len() > 0 { ancestors.last() } else { none },
        ancestors: ancestors,
        depth: depth,
        path: my-path.join(" > "),
        kind: kind,
        display-kind: display-kind,
        id: id,
        label: lbl,
        pub-key: if kind != none and id != none { kind + ":" + str(id) } else { none },
        schema: v.schema,
        synthetic: v.at("__synthetic", default: false),
        raw: v.at("__raw", default: false),
        partial: v.at("__partial", default: false),
        pre: v.pre,
        scope: sc,
        agg: v.agg,
        post: v.post,
        measure: v.measure,
        draw: v.draw,
        draws: v.draw != none,
        child-uids: child-uids,
        body-sk: if b.motif { b.sk } else { (type: "inert", content: b.st, wraps: none) },
      )
      let all-nodes = b.nodes
      all-nodes.insert(uid, rec)

      return (
        motif: true,
        counter: b.counter,
        nodes: all-nodes,
        child-uids: (uid,),
        sk: (type: "motif", uid: uid, wraps: none),
      )
    }
  }

  if node.has("children") {
    let is-seq = func == _seq-func
    let c = counter
    let all-nodes = (:)
    let child-uids = ()
    let segments = ()
    let dynamic = ()
    let run = ()
    let has-m = false

    for ch in node.children {
      if type(ch) != content {
        if ch != none { run.push(ch) }
        continue
      }
      let cf = ch.func()
      if cf == text or cf == _space-func or cf == parbreak or cf == linebreak {
        run.push(ch)
        continue
      }
      if cf == metadata and not ch.has("label") {
        run.push(ch)
        continue
      }
      if cf == metadata and key != auto and ch.label != key and not (type(ch.value) == dictionary and ch.value.at("__synthetic", default: false)) {
        run.push(ch)
        continue
      }
      if cf != metadata and not ch.has("children") and not ch.has("body") and not ch.has("child") {
        run.push(ch)
        continue
      }
      let r = _extract(ch, key, c, parent-uid, depth, ancestors, path-parts)
      c = r.counter
      if not r.motif {
        run.push(ch)
        continue
      }
      has-m = true
      all-nodes += r.nodes
      child-uids += r.child-uids
      let seg = if is-seq {
        if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }
      } else { run }
      segments.push(seg)
      run = ()
      dynamic.push(r.sk)
    }

    if not has-m { return (motif: false, st: node, counter: c, nodes: (:)) }

    let tail = if is-seq {
      if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }
    } else { run }
    segments.push(tail)

    let sk = if is-seq {
      (type: "seq", segs: segments, children: dynamic, wraps: none)
    } else {
      let args = node.fields()
      let _ = args.remove("children")
      (type: "func", func: func, args: args, segs: segments, children: dynamic, wraps: none)
    }
    return (motif: true, counter: c, nodes: all-nodes, child-uids: child-uids, sk: sk)
  }

  let is-body = node.has("body")
  if is-body or node.has("child") {
    let x = if is-body { node.body } else { node.child }
    if type(x) != content { return (motif: false, st: node, counter: counter, nodes: (:)) }
    let r = _extract(x, key, counter, parent-uid, depth, ancestors, path-parts)
    if not r.motif { return (motif: false, st: node, counter: r.counter, nodes: (:)) }
    let args = node.fields()
    let desc = if is-body {
      let _ = args.remove("body")
      let pos-args = ()
      if "alignment" in args { pos-args.push(args.remove("alignment")) }
      if "angle" in args { pos-args.push(args.remove("angle")) }
      if "dest" in args { pos-args.push(args.remove("dest")) }
      if "count" in args { pos-args.push(args.remove("count")) }
      (body: true, func: func, pos: pos-args, args: args)
    } else {
      let _ = args.remove("child")
      let pos-args = ()
      if "styles" in args { pos-args.push(args.remove("styles")) }
      (body: false, func: func, pos: pos-args, args: args)
    }
    let sk = r.sk
    let ws = if sk.wraps == none { (desc,) } else { sk.wraps + (desc,) }
    sk.insert("wraps", ws)
    return (..r, sk: sk)
  }

  (motif: false, st: node, counter: counter, nodes: (:))
}

// ----------------------------------------------------------------------------
// 2. WCC + CYCLE-PATH ANALYZER
// ----------------------------------------------------------------------------

#let _plan-container-dev(child-uids, nodes, synthetic-link-keys, reorder) = {
  let n = child-uids.len()
  if n == 0 {
    return (order: (), wccs: (), dangling: (), cyclic-paths: ())
  }

  let key-to-idx = (:)
  for i in range(n) {
    let nd = nodes.at(child-uids.at(i))
    if nd.pub-key != none { key-to-idx.insert(nd.pub-key, i) }
  }

  let has-sib = false
  let is-linked = (false,) * n
  let uadj = ((),) * n
  let in-deg = (0,) * n
  let dadj = ((),) * n
  let dangling = ()

  for i in range(n) {
    let nd = nodes.at(child-uids.at(i))
    for tk in nd.pre.needed-keys {
      let d = key-to-idx.at(tk, default: none)
      if d != none and d != i {
        if i not in dadj.at(d) {
          has-sib = true
          is-linked.at(i) = true
          is-linked.at(d) = true
          in-deg.at(i) += 1
          dadj.at(d).push(i)
          uadj.at(i).push(d)
          uadj.at(d).push(i)
        }
      } else if tk not in synthetic-link-keys {
        dangling.push((uid: nd.uid, path: nd.path, kind: nd.kind, target: tk))
      }
    }
  }

  if not has-sib {
    return (order: range(n), wccs: (), dangling: dangling, cyclic-paths: ())
  }

  let visited = (false,) * n
  let wccs = ()
  let cyclic-paths = ()
  let unlinked = ()
  for i in range(n) { if not is-linked.at(i) { unlinked.push(i) } }

  for s in range(n) {
    if not is-linked.at(s) or visited.at(s) { continue }
    let comp = ()
    let q = (s,)
    visited.at(s) = true
    let qi = 0
    while qi < q.len() {
      let u = q.at(qi); qi += 1; comp.push(u)
      for nb in uadj.at(u) {
        if not visited.at(nb) { visited.at(nb) = true; q.push(nb) }
      }
    }
    let sc = comp.sorted()
    let k = sc.len()
    let deg = in-deg
    let kq = ()
    for u in sc { if deg.at(u) == 0 { kq.push(u) } }
    let ord = ()
    let kqi = 0
    while kqi < kq.len() {
      let u = kq.at(kqi); kqi += 1; ord.push(u)
      for nxt in dadj.at(u) {
        let nd = deg.at(nxt) - 1
        deg.at(nxt) = nd
        if nd == 0 { kq.push(nxt) }
      }
    }
    let cyc = ord.len() < k
    let cyc-ring = ()
    if cyc {
      let stuck = sc.filter(u => deg.at(u) > 0)
      for u in stuck { ord.push(u) }
      if stuck.len() > 0 {
        let cur = stuck.at(0)
        let seen = ()
        let chain = ()
        for _ in range(stuck.len() + 1) {
          if cur in seen {
            let pos = seen.position(x => x == cur)
            cyc-ring = chain.slice(pos) + (cur,)
            break
          }
          seen.push(cur)
          chain.push(cur)
          let nexts = dadj.at(cur).filter(x => x in stuck)
          if nexts.len() == 0 { break }
          cur = nexts.at(0)
        }
        if cyc-ring.len() > 0 {
          cyclic-paths.push(cyc-ring.map(idx => nodes.at(child-uids.at(idx)).label))
        }
      }
    }
    wccs.push((
      members: sc.map(idx => child-uids.at(idx)),
      ordered-uids: ord.map(idx => child-uids.at(idx)),
      order: ord,
      cyclic: cyc,
      ring: cyc-ring.map(idx => child-uids.at(idx)),
    ))
  }

  let eval-order = if not reorder {
    range(n)
  } else {
    let o = unlinked
    for w in wccs { o += w.order }
    o
  }

  (order: eval-order, wccs: wccs, dangling: dangling, cyclic-paths: cyclic-paths)
}

// ----------------------------------------------------------------------------
// 3. PURE HELPERS (PROVENANCE, LINKS, PRE, SIBLING CHECKS)
// ----------------------------------------------------------------------------

#let _lookup-origin(prov-map, field-path) = {
  let clean = if field-path.starts-with("ctx.") { field-path.slice(4) } else { field-path }
  let parts = clean.split(".")
  let top = parts.at(0)
  let rec = prov-map.at(top, default: none)
  if rec == none {
    return "key `" + top + "` was never set by any ancestor or `weave(inputs)`"
  }
  let base = "last written by `" + rec.writer + "` via `" + rec.stage + "`"
  if rec.prev != none {
    base + " (overwrote `" + rec.prev.writer + "`)"
  } else {
    base
  }
}

#let _resolve-links-dev(link-ops, pubs-by-key, syn-pubs, consumer-uid) = {
  if link-ops.len() == 0 { return ((:), ()) }
  let out = (:)
  let ed = ()
  for lk in link-ops {
    if lk.op == "link" {
      let tk = lk.kind + ":" + str(lk.target)
      let hit = pubs-by-key.at(tk, default: none)
      let from-uid = none
      let got = none
      if hit != none {
        from-uid = hit.uid
        got = hit.signal
      } else if tk in syn-pubs {
        from-uid = "provider"
        got = syn-pubs.at(tk)
      }
      let val = if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got }
      out.insert(lk.into, val)
      if from-uid != none {
        ed.push((from: from-uid, to: consumer-uid, ch: "link", label: (if lk.field != none { lk.field } else { lk.kind }) + " -> " + lk.into))
      }
    } else {
      let vals = ()
      for t in lk.targets {
        let tk = lk.kind + ":" + str(t)
        let hit = pubs-by-key.at(tk, default: none)
        let from-uid = none
        let got = none
        if hit != none { from-uid = hit.uid; got = hit.signal }
        else if tk in syn-pubs { from-uid = "provider"; got = syn-pubs.at(tk) }
        vals.push(if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
        if from-uid != none {
          ed.push((from: from-uid, to: consumer-uid, ch: "link", label: (if lk.field != none { lk.field } else { lk.kind }) + " -> " + lk.into))
        }
      }
      out.insert(lk.into, vals)
    }
  }
  (out, ed)
}

#let _run-agg-dev(ag, frames) = {
  if ag.ops.len() == 0 { return frames }
  let out = (:)
  for op in ag.ops {
    out.insert(op.into, core._eval-agg-compute-src(op, frames, false))
  }
  out
}

#let _run-pre-rec(uid, nodes, anc-counts, acc) = {
  let order = acc.order + (uid,)
  let nd = nodes.at(uid)
  let pv = (:)
  let c2 = acc.counters
  let s2 = acc.seen
  for op in nd.pre.ops {
    if op.op == "counter" {
      let sid = if op.per == none { "doc" } else { str(anc-counts.at(op.per, default: 0)) }
      let bk = op.kind + ":" + sid
      let nxt = c2.at(bk, default: 0) + 1
      c2.insert(bk, nxt)
      pv.insert(op.into, nxt)
    } else if op.op == "seen" {
      let ch = s2.at(op.channel, default: (seen-map: (:), used: ()))
      let is-f = op.key not in ch.seen-map
      if is-f { ch.seen-map.insert(op.key, true); ch.used.push(op.key) }
      s2.insert(op.channel, ch)
      pv.insert(op.into, is-f)
    } else if op.op == "compute" {
      let vals = ()
      for src in op.sources {
        if src.op == "counter" {
          let sid = if src.per == none { "doc" } else { str(anc-counts.at(src.per, default: 0)) }
          let bk = src.kind + ":" + sid
          let nxt = c2.at(bk, default: 0) + 1
          c2.insert(bk, nxt)
          vals.push(nxt)
        } else if src.op == "seen" {
          let ch = s2.at(src.channel, default: (seen-map: (:), used: ()))
          let is-f = src.key not in ch.seen-map
          if is-f { ch.seen-map.insert(src.key, true); ch.used.push(src.key) }
          s2.insert(src.channel, ch)
          vals.push(is-f)
        }
      }
      pv.insert(op.into, (op.fn)(..vals))
    }
  }
  let pvals = acc.pre-vals
  pvals.insert(uid, pv)

  let next-anc = anc-counts
  if nd.kind != none {
    let inst = c2.at("__inst:" + nd.kind, default: 0) + 1
    c2.insert("__inst:" + nd.kind, inst)
    next-anc.insert(nd.kind, inst)
  }

  let cur-acc = (order: order, pre-vals: pvals, counters: c2, seen: s2)
  for cid in nd.child-uids {
    cur-acc = _run-pre-rec(cid, nodes, next-anc, cur-acc)
  }
  cur-acc
}

#let _check-sibling-ids(uids, nodes, parent-label) = {
  let errs = ()
  let seen-ids = (:)
  for uid in uids {
    let nd = nodes.at(uid)
    let sch = nd.schema
    if sch != none and type(sch) == dictionary and "__schema" in sch {
      let idr = sch.at("__id", default: none)
      if idr != none {
        if nd.id == none and idr.required {
          errs.push((
            code: "id-missing", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
            title: "Schema `" + nd.kind + "` requires an `id:` argument",
            expected: m.display(idr.pattern), actual: "none",
            origin: "Rule `r.id(required: true)` on `" + nd.kind + "`",
            fix: "Pass `id: \"...\"` to this `" + nd.kind + "` motif.",
          ))
        } else if nd.id != none {
          let ex = m.explain(nd.id, idr.pattern, path: "id")
          for e in ex {
            errs.push((
              code: "id-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
              title: "Invalid `id` on `" + nd.label + "`",
              expected: e.expected, actual: e.actual,
              origin: "Rule `r.id(...)` on `" + nd.kind + "`",
              fix: "Adjust `id` to satisfy " + e.expected + ".",
            ))
          }
          if idr.unique {
            let k = nd.kind + ":" + str(nd.id)
            if k in seen-ids {
              errs.push((
                code: "duplicate-id", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
                title: "Duplicate sibling ID `" + str(nd.id) + "` in `" + parent-label + "`",
                expected: "unique ID per container", actual: repr(nd.id) + " (already used by `" + seen-ids.at(k) + "`)",
                origin: "Sibling collision under `" + parent-label + "`",
                fix: "Give each `" + nd.kind + "` inside `" + parent-label + "` a unique `id:`.",
              ))
            } else {
              seen-ids.insert(k, nd.path)
            }
          }
        }
      }
    }
  }
  errs
}

// Pure recursive evaluator returning `(my-frames, final-pub, out-recs, st-acc)`
#let _eval-node-dev(uid, env, prov-map, link-v, nodes, pre-vals-by-uid, syn-links, cfg, reorder, max-local-passes, st-acc) = {
  let nd = nodes.at(uid)
  let sc = nd.scope
  let pv = pre-vals-by-uid.at(uid, default: (:))
  let max-r = if sc.uses-store { max-local-passes } else { 1 }
  let store-v = none

  let acc = st-acc
  let plan = _plan-container-dev(nd.child-uids, nodes, syn-links.keys(), reorder)
  if cfg.links {
    for dl in plan.dangling {
      acc.diags.push((
        code: "dangling-link", severity: "warning", node-id: dl.uid, path: dl.path, schema: dl.kind,
        title: "Link target `" + dl.target + "` not found among siblings",
        expected: "existing sibling with key `" + dl.target + "`", actual: "not found (falls back to default)",
        origin: "`pre.link` / `pre.links` on `" + dl.path + "`",
        fix: "Check for ID typos or supply `p.link(...)` in your test provider.",
      ))
    }
    for ring in plan.cyclic-paths {
      let first-u = plan.wccs.filter(w => w.cyclic).at(0).members.at(0)
      acc.diags.push((
        code: "cycle-detected", severity: "warning", node-id: first-u, path: nd.path, schema: nd.kind,
        title: "Lateral dependency cycle detected: " + ring.join(" -> "),
        expected: "acyclic sibling DAG (1-pass WCC)", actual: "cycle (" + ring.join(" -> ") + ") -> isolated local fixpoint fallback",
        origin: "WCC planner inside `" + nd.label + "`",
        fix: "Break one link in " + ring.join(" -> ") + " to restore 1-pass WCC execution.",
      ))
    }
  }
  for w in plan.wccs {
    acc.wccs.push((owner-uid: uid, owner-label: nd.label, ..w))
  }

  // Record ALL lateral sibling `link` edges statically (works for BOTH acyclic AND cyclic WCCs!)
  let sib-uid-by-pk = (:)
  for cid in nd.child-uids {
    let cnd = nodes.at(cid)
    if cnd.pub-key != none { sib-uid-by-pk.insert(cnd.pub-key, cid) }
  }
  for cid in nd.child-uids {
    let cnd = nodes.at(cid)
    for lk in cnd.pre.links {
      let targets = if lk.op == "link" { (lk.target,) } else { lk.targets }
      for t in targets {
        let tk = lk.kind + ":" + str(t)
        let src-uid = sib-uid-by-pk.at(tk, default: none)
        if src-uid != none and src-uid != cid {
          acc.edges.push((from: src-uid, to: cid, ch: "link", label: (if lk.field != none { lk.field } else { lk.kind }) + " -> " + lk.into))
        }
      }
    }
  }

  if nd.agg.ops.len() > 0 {
    for op in nd.agg.ops {
      if op.op == "many" and op.field == none and op.only == none and nd.child-uids.len() >= 4 {
        let kname = if op.at("kinds", default: none) != none { op.kinds.join("|") } else { op.kind }
        acc.lints.push((
          kind: "missing-agg-only",
          node-id: uid,
          path: nd.path,
          message: "`" + nd.label + "` uses `agg.many(" + kname + ")` without `only:`/`field:` — consider projecting only needed fields for a `comemo` firewall.",
        ))
      }
    }
  }

  let final-pub = none
  let final-view = none
  let final-self = (:)
  let final-self-prov = ()
  let final-child-env = (:)
  let final-frames = ()
  let final-deep-recs = ()

  for r in range(max-r) {
    let self-ctx = core._build-self-ctx(sc.self-ops, env, pv, link-v, store-v)
    let s-prov = ()
    for k in self-ctx.keys() {
      let p-rec = if k in link-v {
        (k: k, val: _short-val(self-ctx.at(k)), origin: "pre.link / sibling", state: "link")
      } else if k in pv {
        (k: k, val: _short-val(self-ctx.at(k)), origin: "pre stage", state: "pre")
      } else if k in prov-map {
        let pr = prov-map.at(k)
        (k: k, val: _short-val(self-ctx.at(k)), origin: pr.writer + " (" + pr.stage + ")", state: "inherited")
      } else {
        (k: k, val: _short-val(self-ctx.at(k)), origin: nd.label + " (scope.bind)", state: "set")
      }
      s-prov.push(p-rec)
    }

    let child-env = env
    let child-prov = prov-map
    for op in sc.put-ops {
      if op.op == "drop" {
        let _ = child-env.remove(op.key, default: none)
        let _ = child-prov.remove(op.key, default: none)
      } else {
        let new-v = core._eval-source(op.value, env, pv, link-v, store-v)
        let prev-rec = child-prov.at(op.key, default: none)
        child-env.insert(op.key, new-v)
        child-prov.insert(op.key, (writer: nd.label, stage: "scope.put", val: _short-val(new-v), prev: prev-rec))
      }
    }

    if r == 0 {
      for cid in nd.child-uids {
        let cnd = nodes.at(cid)
        let watched = cnd.scope.watch.keys()
        if watched.len() > 0 {
          let lbl = if watched.len() <= 3 { watched.join(", ") } else { watched.slice(0, 2).join(", ") + " +" + str(watched.len() - 2) }
          acc.edges.push((from: uid, to: cid, ch: "scope", label: lbl))
        }
      }
    }

    let sch = nd.schema
    if r == 0 and sch != none and type(sch) == dictionary and "__schema" in sch and not nd.raw {
      let cr = sch.at("__context", default: none)
      if cfg.expects and cr != none {
        // Real motifs check their sliced `self-ctx`; synthetic `provider.child` stubs check parent `env`!
        let ctx-target = if nd.synthetic { env } else { self-ctx }
        let ex = m.explain(ctx-target, cr.pattern, path: "ctx", strict: cr.strict)
        for e in ex {
          acc.diags.push((
            code: "context-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
            title: "`" + e.path + "` violates `" + nd.kind + "` (`r.expects`)",
            expected: e.expected, actual: e.actual,
            origin: _lookup-origin(prov-map, e.path),
            fix: "Check which ancestor sets `" + e.path + "` (or add it to your test provider).",
          ))
        }
      }
      let prr = sch.at("__provides", default: none)
      if cfg.provides and prr != none {
        let ex = m.explain(child-env, prr.pattern, path: "provides", strict: prr.strict)
        for e in ex {
          acc.diags.push((
            code: "provides-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
            title: "`" + e.path + "` violates `" + nd.kind + "` (`r.provides`)",
            expected: e.expected, actual: e.actual,
            origin: "Produced by `" + nd.label + "` `scope`",
            fix: "Ensure `" + nd.label + "` sets `" + e.path + "` with a valid value.",
          ))
        }
      }
    }

    let has-cyc = plan.wccs.any(w => w.cyclic)
    let child-pubs = (:)
    let child-frames-by-uid = (:)
    let child-recs = ()

    if not has-cyc {
      for idx in plan.order {
        let cid = nd.child-uids.at(idx)
        let cnd = nodes.at(cid)
        let (c-links, _) = _resolve-links-dev(cnd.pre.links, child-pubs, syn-links, cid)
        let (cf, cpub, crec, acc2) = _eval-node-dev(cid, child-env, child-prov, c-links, nodes, pre-vals-by-uid, syn-links, cfg, reorder, max-local-passes, acc)
        acc = acc2
        child-frames-by-uid.insert(cid, cf)
        if cnd.pub-key != none and cpub != none {
          child-pubs.insert(cnd.pub-key, (uid: cid, signal: cpub))
        }
        child-recs += crec
      }
    } else {
      let prev-pubs = (:)
      for fr in range(calc.min(max-local-passes, 12)) {
        let cur-pubs = (:)
        let cur-fbu = (:)
        let cur-recs = ()
        for idx in plan.order {
          let cid = nd.child-uids.at(idx)
          let cnd = nodes.at(cid)
          let (c-links, _) = _resolve-links-dev(cnd.pre.links, prev-pubs, syn-links, cid)
          let child-acc = if fr == 0 { acc } else { (states: acc.states, edges: (), wccs: (), lints: (), diags: (), recs: ()) }
          let (cf, cpub, crec, acc2) = _eval-node-dev(cid, child-env, child-prov, c-links, nodes, pre-vals-by-uid, syn-links, cfg, reorder, max-local-passes, child-acc)
          if fr == 0 { acc = acc2 } else { acc.states = acc2.states }
          cur-fbu.insert(cid, cf)
          if cnd.pub-key != none and cpub != none {
            cur-pubs.insert(cnd.pub-key, (uid: cid, signal: cpub))
          }
          cur-recs += crec
        }
        child-frames-by-uid = cur-fbu
        child-recs = cur-recs
        if fr > 0 and cur-pubs == prev-pubs { break }
        prev-pubs = cur-pubs
      }
    }

    let frames = ()
    for cid in nd.child-uids {
      frames += child-frames-by-uid.at(cid, default: ())
    }

    if r == 0 and nd.agg.ops.len() > 0 {
      for cid in nd.child-uids {
        let cnd = nodes.at(cid)
        if cnd.kind in nd.agg.kinds {
          let only-lbl = if nd.agg.only-by-kind != none and cnd.kind in nd.agg.only-by-kind {
            "only(" + nd.agg.only-by-kind.at(cnd.kind).join(",") + ")"
          } else {
            cnd.kind
          }
          acc.edges.push((from: cid, to: uid, ch: "agg", label: only-lbl))
        }
      }
    }

    let kids-in = _run-agg-dev(nd.agg, frames)
    let pub = none
    let view = none
    let next-store = store-v
    if nd.measure != none {
      let res = tracker.eval-measure(nd.measure, self-ctx, kids-in)
      if res != none {
        pub = res.at(0)
        view = res.at(1, default: none)
        next-store = res.at(2, default: none)
      }
    }

    final-pub = pub
    final-view = view
    final-self = self-ctx
    final-self-prov = s-prov
    final-child-env = child-env
    final-frames = frames
    final-deep-recs = child-recs

    if not sc.uses-store or next-store == store-v { break }
    store-v = next-store
  }

  let sch = nd.schema
  if sch != none and type(sch) == dictionary and "__schema" in sch and not nd.raw {
    if cfg.types {
      let pr = sch.at("__public", default: none)
      if pr != none {
        if final-pub == none {
          if not pr.at("optional", default: true) {
            acc.diags.push((
              code: "public-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
              title: "`" + nd.label + "` returned `none` public signal (required by schema)",
              expected: m.display(pr.pattern), actual: "none",
              origin: "`measure` of `" + nd.label + "`",
              fix: "Return `(public, view)` from `measure` matching `r.public(...)`.",
            ))
          }
        } else {
          let ex = m.explain(final-pub, pr.pattern, path: "public", strict: pr.strict, partial: nd.at("partial", default: false))
          for e in ex {
            acc.diags.push((
              code: "public-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
              title: "`" + e.path + "` violates `" + nd.kind + "` (`r.public`)",
              expected: e.expected, actual: e.actual,
              origin: "Returned by `measure` of `" + nd.label + "`",
              fix: "Fix `" + e.path + "` in `" + nd.kind + "`'s `measure` output (" + e.reason + ").",
            ))
          }
        }
      }
      let vr = sch.at("__view", default: none)
      if vr != none {
        let ex = m.explain(final-view, vr.pattern, path: "view", strict: vr.strict)
        for e in ex {
          acc.diags.push((
            code: "view-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
            title: "`" + e.path + "` violates `" + nd.kind + "` (`r.view`)",
            expected: e.expected, actual: e.actual,
            origin: "Returned as `view` by `measure` of `" + nd.label + "`",
            fix: "Fix `" + e.path + "` in `" + nd.kind + "`'s `view` output.",
          ))
        }
      }
    }
    if cfg.invariants {
      for inv in sch.at("__invariants", default: ()) {
        let ok = (inv.fn)(final-self, final-pub, final-view)
        if not ok {
          acc.diags.push((
            code: "invariant-failed", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
            title: "Invariant `" + inv.name + "` failed on `" + nd.label + "`",
            expected: inv.name + " == true", actual: "false (public=" + _short-val(final-pub) + ")",
            origin: "Rule `r.invariant(\"" + inv.name + "\", ...)` on `" + nd.kind + "`",
            fix: "Inspect `measure` logic on `" + nd.label + "` to restore `" + inv.name + "`.",
          ))
        }
      }
    }
  }

  let my-rec = if final-pub != none and nd.kind != none {
    ((kind: nd.kind, id: nd.id, pub-key: nd.pub-key, signal: final-pub, uid: uid),)
  } else { () }
  let out-recs = final-deep-recs + my-rec
  acc.recs += my-rec

  acc.states.insert(uid, (
    ctx: final-self,
    ctx-prov: final-self-prov,
    down-env: final-child-env,
    pre: pv,
    links: link-v,
    public: final-pub,
    view: final-view,
    child-frames: final-frames,
    deep-recs: out-recs,
    post-vals: (:),
    wccs: plan.wccs,
    has-only: nd.agg.only-by-kind != none,
    has-fold: nd.agg.fold-ops.len() > 0,
    auto-chunked: nd.child-uids.len() > 8 and not nd.child-uids.any(cid => nodes.at(cid).draws),
  ))

  let my-frames = if nd.measure == none {
    final-frames
  } else if final-pub == none {
    ()
  } else {
    ((kind: nd.kind, id: nd.id, pub-key: nd.pub-key, signal: final-pub, uid: uid),)
  }
  (my-frames, final-pub, out-recs, acc)
}

// ----------------------------------------------------------------------------
// 4. PUBLIC `evaluate` ENTRYPOINT
// ----------------------------------------------------------------------------

#let _default-check = (
  types: true,
  structure: true,
  expects: true,
  provides: true,
  invariants: true,
  provenance: true,
  links: true,
  on-error: "collect", // "collect" | "panic"
)

#let evaluate(
  doc,
  key: auto,
  inputs: (:),
  provider: none,
  check: (:),
  reorder: true,
  max-local-passes: 32,
  xray: "none",
) = {
  let cfg = _default-check + check
  let prov = if provider != none and type(provider) == dictionary and "__provider" in provider {
    provider
  } else {
    none
  }

  let init-env = if prov != none { prov.scope-env + inputs } else { inputs }
  let init-anc = if prov != none {
    let a = prov.ancestors
    if prov.parent-kind != none { a + (prov.parent-kind,) } else { a }
  } else { () }
  let init-path = if prov != none and prov.parent-kind != none { ("provider(" + prov.parent-kind + ")",) } else { () }

  let init-prov = (:)
  for k in init-env.keys() {
    let src-name = if prov != none and k in prov.scope-env and k not in inputs { "provider(" + prov.name + ")" } else { "weave(inputs)" }
    init-prov.insert(k, (writer: src-name, stage: "inputs", val: _short-val(init-env.at(k)), prev: none))
  }

  let diagnostics = ()
  if prov != none and cfg.types {
    diagnostics += m-prov.validate-provider(prov)
  }

  let effective-doc = doc
  if prov != none and prov.children.len() > 0 {
    let stub-key = if key == auto { <loom-v3> } else { key }
    let stubs = prov.children.map(c => m-prov.child(c.schema, c.signal, id: c.id, key: stub-key, raw: c.raw, partial: c.at("partial", default: false))).join()
    effective-doc = effective-doc + stubs
  }

  let ext = _extract(effective-doc, key, 0, none, 0, init-anc, init-path)
  if not ext.motif {
    return (
      content: doc,
      public: none,
      view: none,
      nodes: (:),
      states: (:),
      root-uids: (),
      order-uids: (),
      edges: (),
      wccs: (),
      diagnostics: diagnostics,
      diags-by-uid: (:),
      lints: (),
      stats: (total-motifs: 0, drawing-motifs: 0, data-motifs: 0, wcc-count: 0, cyclic-wccs: 0, errors: diagnostics.len(), warnings: 0),
    )
  }

  let nodes = ext.nodes
  let root-uids = ext.child-uids

  let syn-links = (:)
  if prov != none {
    for lk in prov.links { syn-links.insert(lk.kind + ":" + str(lk.id), lk.signal) }
  }
  let syn-post-frames = if prov != none {
    prov.posts.map(p => (kind: p.kind, id: p.id, pub-key: if p.id != none { p.kind + ":" + str(p.id) } else { none }, signal: p.signal, uid: "provider"))
  } else { () }

  // Stage 0.5: Pure Pre-Pass
  let init-seen = (:)
  if prov != none {
    for (ch-name, list) in prov.pre-seen {
      let sm = (:)
      for it in list { sm.insert(it, true) }
      init-seen.insert(ch-name, (seen-map: sm, used: list))
    }
  }
  let pre-acc = (order: (), pre-vals: (:), counters: if prov != none { prov.pre-counters } else { (:) }, seen: init-seen)
  for ruid in root-uids {
    pre-acc = _run-pre-rec(ruid, nodes, (:), pre-acc)
  }
  let order-uids = pre-acc.order
  let pre-vals-by-uid = pre-acc.pre-vals
  let seen-ch = pre-acc.seen

  // Stage 1: Structural, ID & Cardinality Validation
  if cfg.structure {
    diagnostics += _check-sibling-ids(root-uids, nodes, "document-root")
    for uid in order-uids {
      let nd = nodes.at(uid)
      diagnostics += _check-sibling-ids(nd.child-uids, nodes, nd.label)
      let sch = nd.schema
      if sch == none or type(sch) != dictionary or "__schema" not in sch { continue }

      if sch.at("__root", default: false) and nd.parent-kind != none {
        diagnostics.push((
          code: "root-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
          title: "Schema `" + nd.kind + "` must be at root level",
          expected: "root (no parent motif)", actual: "direct parent `" + nd.parent-kind + "`",
          origin: "Rule `r.root()` on `" + nd.kind + "`",
          fix: "Move `" + nd.label + "` out of `" + nd.parent-kind + "` to the top level.",
        ))
      }
      let rp = sch.at("__parents", default: none)
      if rp != none and nd.parent-kind not in rp {
        diagnostics.push((
          code: "parent-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
          title: "Schema `" + nd.kind + "` cannot be placed directly under `" + (if nd.parent-kind == none { "root" } else { nd.parent-kind }) + "`",
          expected: "direct parent in " + rp.map(x => "`" + x + "`").join(" | "),
          actual: if nd.parent-kind == none { "none (top-level)" } else { "`" + nd.parent-kind + "`" },
          origin: "Rule `r.parents(...)` on `" + nd.kind + "`",
          fix: "Wrap `" + nd.label + "` inside " + rp.map(x => "`" + x + "`").join(" or ") + ".",
        ))
      }
      let ri = sch.at("__inside", default: ())
      if ri.len() > 0 and not ri.any(k => k in nd.ancestors) {
        diagnostics.push((
          code: "inside-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
          title: "Schema `" + nd.kind + "` must be nested inside " + ri.join(" | "),
          expected: "ancestor in " + repr(ri), actual: "ancestors = " + repr(nd.ancestors),
          origin: "Rule `r.inside(...)` on `" + nd.kind + "`",
          fix: "Place `" + nd.label + "` inside an enclosing " + ri.join(" or ") + ".",
        ))
      }
      let rni = sch.at("__not-inside", default: ())
      for forb in rni {
        if forb in nd.ancestors {
          diagnostics.push((
            code: "not-inside-mismatch", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
            title: "Schema `" + nd.kind + "` must NOT be nested inside `" + forb + "`",
            expected: "not inside `" + forb + "`", actual: "ancestors = " + repr(nd.ancestors),
            origin: "Rule `r.not-inside(...)` on `" + nd.kind + "`",
            fix: "Move `" + nd.label + "` outside of `" + forb + "`.",
          ))
        }
      }
      let rch = sch.at("__children", default: none)
      if rch != none {
        for cid in nd.child-uids {
          let cnd = nodes.at(cid)
          if cnd.kind != none and cnd.kind not in rch {
            diagnostics.push((
              code: "children-mismatch", severity: "error", node-id: cid, path: cnd.path, schema: nd.kind,
              title: "`" + nd.kind + "` does not allow direct child `" + cnd.kind + "`",
              expected: "allowed children: " + rch.join(" | "), actual: "`" + cnd.kind + "`",
              origin: "Rule `r.children(...)` on `" + nd.kind + "`",
              fix: "Remove `" + cnd.label + "` from `" + nd.label + "` or add `" + cnd.kind + "` to `r.children(...)`.",
            ))
          }
        }
      }
      let md = sch.at("__max-depth", default: none)
      if md != none and nd.depth > md {
        diagnostics.push((
          code: "max-depth-exceeded", severity: "error", node-id: uid, path: nd.path, schema: nd.kind,
          title: "Nesting depth " + str(nd.depth) + " exceeds `r.max-depth(" + str(md) + ")`",
          expected: "depth <= " + str(md), actual: "depth = " + str(nd.depth),
          origin: "Rule `r.max-depth(" + str(md) + ")` on `" + nd.kind + "`",
          fix: "Flatten nested `" + nd.kind + "` hierarchy.",
        ))
      }
    }

    let schemas-by-kind = (:)
    for uid in order-uids {
      let nd = nodes.at(uid)
      if nd.kind != none and nd.schema != none and type(nd.schema) == dictionary and "__schema" in nd.schema {
        schemas-by-kind.insert(nd.kind, nd.schema)
      }
    }
    for (sk, sch) in schemas-by-kind {
      for cr in sch.at("__cardinalities", default: ()) {
        let scope-uids = if cr.per == none { (none,) } else {
          order-uids.filter(u => nodes.at(u).kind == cr.per)
        }
        for suid in scope-uids {
          let matches = order-uids.filter(u => {
            let nd = nodes.at(u)
            if nd.kind != sk { return false }
            if suid == none { return true }
            let cur = nd.parent-uid
            while cur != none {
              if cur == suid { return true }
              cur = nodes.at(cur).parent-uid
            }
            false
          })
          let cnt = matches.len()
          let scope-lbl = if suid == none { "document" } else { nodes.at(suid).label }
          if cr.max != none and cnt > cr.max {
            let blame = matches.at(cr.max)
            diagnostics.push((
              code: "cardinality-mismatch", severity: "error", node-id: blame, path: nodes.at(blame).path, schema: sk,
              title: "At most " + str(cr.max) + " `" + sk + "` allowed per `" + scope-lbl + "` (found " + str(cnt) + ")",
              expected: "count <= " + str(cr.max), actual: str(cnt) + " instances",
              origin: "Rule `r.cardinality(max: " + str(cr.max) + ")` on `" + sk + "`",
              fix: "Remove duplicate `" + sk + "` inside `" + scope-lbl + "`.",
            ))
          }
          if cnt < cr.min {
            let blame = if suid == none { root-uids.at(0) } else { suid }
            diagnostics.push((
              code: "cardinality-mismatch", severity: "error", node-id: blame, path: if suid == none { "document" } else { nodes.at(suid).path }, schema: sk,
              title: "At least " + str(cr.min) + " `" + sk + "` required per `" + scope-lbl + "` (found " + str(cnt) + ")",
              expected: "count >= " + str(cr.min), actual: str(cnt) + " instances",
              origin: "Rule `r.cardinality(min: " + str(cr.min) + ")` on `" + sk + "`",
              fix: "Add at least " + str(cr.min) + " `" + sk + "` motif inside `" + scope-lbl + "`.",
            ))
          }
        }
      }
    }
  }

  // Stage 2: Intertwine Evaluation
  let acc = (states: (:), edges: (), wccs: (), lints: (), diags: diagnostics, recs: ())
  let root-plan = _plan-container-dev(root-uids, nodes, syn-links.keys(), reorder)
  let root-pubs = (:)
  for idx in root-plan.order {
    let ruid = root-uids.at(idx)
    let rnd = nodes.at(ruid)
    let (r-links, led) = _resolve-links-dev(rnd.pre.links, root-pubs, syn-links, ruid)
    acc.edges += led
    let (_, rpub, _, acc2) = _eval-node-dev(ruid, init-env, init-prov, r-links, nodes, pre-vals-by-uid, syn-links, cfg, reorder, max-local-passes, acc)
    acc = acc2
    if rnd.pub-key != none and rpub != none {
      root-pubs.insert(rnd.pub-key, (uid: ruid, signal: rpub))
    }
  }

  let states = acc.states
  let all-edges = acc.edges
  let all-wccs = acc.wccs
  let lints = acc.lints
  diagnostics = acc.diags
  let all-records = acc.recs

  // Stage 3: Pure Post Resolution
  let global-recs = syn-post-frames + all-records
  for uid in order-uids {
    let nd = nodes.at(uid)
    let po = nd.post
    if po.ops.len() == 0 { continue }
    let pbank = (:)
    for (rk, op) in po.reqs {
      let pool = global-recs
      if op.scope != none {
        let cur = nd.parent-uid
        while cur != none {
          if nodes.at(cur).kind == op.scope {
            pool = syn-post-frames + states.at(cur).deep-recs
            break
          }
          cur = nodes.at(cur).parent-uid
        }
      }
      let matches = pool.filter(f => f.kind == op.kind)
      if op.op == "ancestor" {
        let val = op.default
        let cur = nd.parent-uid
        while cur != none {
          if nodes.at(cur).kind == op.kind {
            let sp = states.at(cur).public
            val = if sp == none { op.default } else if op.field != none and type(sp) == dictionary { sp.at(op.field, default: op.default) } else { sp }
            all-edges.push((from: cur, to: uid, ch: "post", label: "anc:" + (if op.field != none { op.field } else { op.kind })))
            break
          }
          cur = nodes.at(cur).parent-uid
        }
        pbank.insert(rk, val)
      } else if op.op == "seen-list" {
        pbank.insert(rk, seen-ch.at(op.channel, default: (used: ())).used)
      } else if op.op == "one" {
        let val = if matches.len() == 0 {
          op.default
        } else {
          let f = matches.at(0)
          if f.uid != "provider" {
            all-edges.push((from: f.uid, to: uid, ch: "post", label: "post:" + (if op.field != none { op.field } else { op.kind })))
          }
          if op.field != none and type(f.signal) == dictionary { f.signal.at(op.field, default: op.default) } else { f.signal }
        }
        pbank.insert(rk, val)
      } else if op.op == "all" {
        let list = ()
        for f in matches {
          let s = f.signal
          list.push(if op.field != none and type(s) == dictionary { s.at(op.field, default: none) } else { s })
        }
        pbank.insert(rk, list)
      } else if op.op == "by-id" {
        let found = op.default
        for f in matches {
          if f.id != none and str(f.id) == str(op.id) {
            found = if op.field != none and type(f.signal) == dictionary { f.signal.at(op.field, default: op.default) } else { f.signal }
            if f.uid != "provider" {
              all-edges.push((from: f.uid, to: uid, ch: "post", label: "post:" + str(op.id)))
            }
            break
          }
        }
        pbank.insert(rk, found)
      } else if op.op == "scan" {
        let acc-v = op.init; let min-v = acc-v; let steps = ()
        for f in matches {
          let delta = if type(f.signal) == dictionary { f.signal.at(op.field, default: 0) } else { 0 }
          let b = acc-v; acc-v = (op.step)(acc-v, delta)
          if acc-v < min-v { min-v = acc-v }
          steps.push((id: f.id, before: b, after: acc-v))
        }
        pbank.insert(rk, (init: op.init, final: acc-v, min: min-v, steps: steps))
      }
    }
    let resolved = (:)
    let st = states.at(uid)
    let nid = if type(st.public) == dictionary { st.public.at("id", default: none) } else { none }
    for op in po.ops {
      resolved.insert(op.into, core._eval-post-op(op, pbank, nid))
    }
    st.insert("post-vals", resolved)
    states.insert(uid, st)
  }

  let diags-by-uid = (:)
  for d in diagnostics {
    let u = d.node-id
    let list = diags-by-uid.at(u, default: ())
    list.push(d)
    diags-by-uid.insert(u, list)
  }
  let rolled-errs = (:)
  for d in diagnostics {
    let cur = d.node-id
    if cur not in nodes { continue }
    while cur != none and not nodes.at(cur).draws {
      cur = nodes.at(cur).parent-uid
    }
    if cur != none {
      let list = rolled-errs.at(cur, default: ())
      list.push(d)
      rolled-errs.insert(cur, list)
    }
  }

  if cfg.on-error == "panic" {
    let errs = diagnostics.filter(d => d.severity == "error")
    if errs.len() > 0 {
      let lines = errs.map(e =>
        "[" + e.code + "] " + e.path + "\n  " + e.title + "\n  expected: " + e.expected + "\n  actual:   " + e.actual + "\n  origin:   " + e.origin
      )
      panic("Loom v3 Dev Check failed (" + str(errs.len()) + " error(s)):\n\n" + lines.join("\n\n"))
    }
  }

  // Stage 4: Draw + ZERO-DISPLACEMENT `<loom-xray>` markers
  let inject-xray = xray != "none"
  let render-sk(sk) = {
    let t = sk.type
    let out = if t == "inert" {
      sk.content
    } else if t == "motif" {
      let uid = sk.uid
      let nd = nodes.at(uid)
      let st = states.at(uid)
      let body-out = render-sk(nd.body-sk)
      if nd.draw == none {
        body-out
      } else {
        let draw-ctx = if st.post-vals.len() == 0 { st.ctx } else { st.ctx + st.post-vals }
        let drawn = tracker.eval-draw(nd.draw, draw-ctx, st.public, st.view, body-out)
        if inject-xray and drawn != none {
          let r-d = rolled-errs.at(uid, default: ())
          let err-cnt = r-d.filter(x => x.severity == "error").len()
          let warn-cnt = r-d.filter(x => x.severity == "warning").len()
          let status = if err-cnt > 0 { "error" } else if warn-cnt > 0 { "warning" } else { "ok" }
          let tag-start = [#metadata((
            __loom_xray: "start",
            uid: uid,
            kind: nd.display-kind,
            id: nd.id,
            label: nd.label,
            depth: nd.depth,
            status: status,
            err-count: err-cnt,
            warn-count: warn-cnt,
            has-post: st.post-vals.len() > 0,
            has-only: st.has-only,
            first-err: if r-d.len() > 0 { r-d.at(0).title } else { none },
          ))<loom-xray>]
          let tag-end = [#metadata((__loom_xray: "end", uid: uid))<loom-xray>]
          tag-start + drawn + tag-end
        } else {
          drawn
        }
      }
    } else if t == "seq" {
      let parts = ()
      let i = 0
      for ch in sk.children {
        let seg = sk.segs.at(i)
        if seg != none { parts.push(seg) }
        let o = render-sk(ch)
        if o != none { parts.push(o) }
        i += 1
      }
      let tail = sk.segs.at(i)
      if tail != none { parts.push(tail) }
      if parts.len() == 0 { none } else if parts.len() == 1 { parts.first() } else { parts.join() }
    } else if t == "func" {
      let items = ()
      let i = 0
      for ch in sk.children {
        items += sk.segs.at(i)
        items.push(render-sk(ch))
        i += 1
      }
      items += sk.segs.at(i)
      (sk.func)(..sk.args, ..items)
    } else {
      none
    }

    if sk.at("wraps", default: none) != none {
      for wd in sk.wraps {
        out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
      }
    }
    out
  }

  let content = render-sk(ext.sk)
  let primary-uid = if root-uids.len() > 0 { root-uids.at(0) } else { none }
  let primary-st = if primary-uid != none { states.at(primary-uid) } else { (public: none, view: none) }

  let drawing-cnt = order-uids.filter(u => nodes.at(u).draws).len()
  let err-total = diagnostics.filter(d => d.severity == "error").len()
  let warn-total = diagnostics.filter(d => d.severity == "warning").len()

  (
    content: content,
    public: primary-st.public,
    view: primary-st.view,
    nodes: nodes,
    states: states,
    root-uids: root-uids,
    order-uids: order-uids,
    edges: all-edges,
    wccs: all-wccs,
    diagnostics: diagnostics,
    diags-by-uid: diags-by-uid,
    lints: lints,
    stats: (
      total-motifs: order-uids.len(),
      drawing-motifs: drawing-cnt,
      data-motifs: order-uids.len() - drawing-cnt,
      wcc-count: all-wccs.len(),
      cyclic-wccs: all-wccs.filter(w => w.cyclic).len(),
      errors: err-total,
      warnings: warn-total,
    ),
  )
}
