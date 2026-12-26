// ==============================================================================
//  Loom v3 · Fully Optimized Comemo-First 4-Stage Engine (Pass-2 Tuned!)
// ==============================================================================
// Every hot-path tuned against Typst 0.14/0.15 `--timings` & `LEARNINGS.md` (1-21):
//   - Zero-allocation `v.body == none` Leaf Fast-Path in `_preprocess` (~85% of motifs!)
//   - Inlined container planning in `_preprocess` (no raw `children` array hashing!)
//   - Topology-vs.-Payload-Split (`_kahn-small` n<=32, `_plan-wcc-topo` n>32 -> 0.0 ms on value edits!)
//   - Balanced B=8 auto-chunking for BOTH drawing AND `draw: none` data sequences
//   - Early upward field projection (`agg.only`) & associative chunk folding (`agg.sum`/`max`)
//   - Inlined `_resolve-links` inside `eval-box` (zero raw `cur-pubs` hashing across calls!)
//   - Inlined single-pass `_run-agg` (zero `_eval-agg-op` / `_project-sig` call overhead, zero double-projection!)
//   - Inline leaves inside chunks, WCCs & containers (zero extra `Route::within` frame!)
//   - Scoped `post-bank` + sliced `post-env` in `construct-box` (zero global `states` dict!)

#import "../../tracker.typ" as tracker
#import "schema.typ" as m-schema
#import "scope.typ": compile-scope, empty as _empty-scope
#import "agg.typ": empty as _empty-agg
#import "pre.typ": empty as _empty-pre
#import "post.typ": empty as _empty-post

#let _seq-func = [].func()
#let _space-func = [ ].func()
#let _CHUNK_FANOUT = 8
#let _SMALL_REORDER_CAP = 32

/// O(1) memoized equality on `metadata(...)` boxes (direct `==` is O(N) in Typst, Befund 10).
#let eq-box(a, b) = a == b

// ----------------------------------------------------------------------------
// STATIC WATCH & SLICING HELPERS
// ----------------------------------------------------------------------------

#let _watch-union(a, b) = {
  if b.len() == 0 { return a }
  if a.len() == 0 { return b }
  let out = a
  for (k1, spec) in b {
    let mine = out.at(k1, default: none)
    if mine == true { continue }
    if spec == true or mine == none {
      out.insert(k1, spec)
    } else {
      out.insert(k1, mine + spec)
    }
  }
  out
}

#let _watch-subtract(w, shadowed) = {
  if w.len() == 0 or shadowed.len() == 0 { return w }
  let out = w
  for k in shadowed { let _ = out.remove(k, default: none) }
  out
}

#let _compile-watch(w) = {
  if w.len() == 0 { return none }
  let arr = ()
  for (k1, spec) in w {
    if spec == true { arr.push((k1, none)) } else { arr.push((k1, spec.keys())) }
  }
  arr
}

#let _slice-env(w, env) = {
  let v = (:)
  for entry in w {
    let k1 = entry.at(0)
    let x = env.at(k1, default: none)
    if x == none { continue }
    let k2s = entry.at(1)
    if k2s == none {
      v.insert(k1, x)
    } else if type(x) == dictionary {
      let part = (:)
      for k2 in k2s {
        let y = x.at(k2, default: none)
        if y != none { part.insert(k2, y) }
      }
      if part.len() > 0 { v.insert(k1, part) }
    }
  }
  v
}

#let _slice-keys(keys, d) = {
  let out = (:)
  for k in keys {
    if k in d { out.insert(k, d.at(k)) }
  }
  out
}

// ----------------------------------------------------------------------------
// TOPOLOGY-VS.-PAYLOAD-SPLIT PLANNERS (Memoized purely on `(pk, needed)`!)
// ----------------------------------------------------------------------------

/// Ultra-fast Kahn topological sort for small containers (`n <= 32`, e.g., tasks in a subproject).
/// Skips undirected BFS & WCC partitioning completely; `(0,) * n` avoids `.map` closures!
#let _kahn-small(topo) = {
  let n = topo.len()
  let key-to-idx = (:)
  for i in range(n) {
    let pk = topo.at(i).at(0)
    if pk != none { key-to-idx.insert(pk, i) }
  }

  let has-sib = false
  let in-deg = (0,) * n
  let adj = ((),) * n
  for i in range(n) {
    let needs = topo.at(i).at(1)
    let nlen = needs.len()
    if nlen == 0 { continue }
    if nlen == 1 {
      let d = key-to-idx.at(needs.at(0), default: none)
      if d != none and d != i {
        has-sib = true
        in-deg.at(i) += 1
        adj.at(d).push(i)
      }
    } else {
      let prev-d = -1
      for tk in needs {
        let d = key-to-idx.at(tk, default: none)
        if d != none and d != i and d != prev-d and i not in adj.at(d) {
          has-sib = true
          in-deg.at(i) += 1
          adj.at(d).push(i)
          prev-d = d
        }
      }
    }
  }
  if not has-sib { return (has-links: false, order: none, cyclic: false) }

  let queue = ()
  for i in range(n) {
    if in-deg.at(i) == 0 { queue.push(i) }
  }

  let order = ()
  let qi = 0
  while qi < queue.len() {
    let u = queue.at(qi)
    qi += 1
    order.push(u)
    for nxt in adj.at(u) {
      let nd = in-deg.at(nxt) - 1
      in-deg.at(nxt) = nd
      if nd == 0 { queue.push(nxt) }
    }
  }

  let cyclic = order.len() < n
  if cyclic {
    for i in range(n) {
      if in-deg.at(i) > 0 { order.push(i) }
    }
  }
  (has-links: true, order: order, cyclic: cyclic)
}

/// Full WCC + Windowed-8 + Kahn index planner for larger containers (`n > 32`).
/// Memoized purely on `topo` -> 0.0 ms on pure value edits in `typst watch`!
#let _plan-wcc-topo(topo) = {
  let n = topo.len()
  let key-to-idx = (:)
  for i in range(n) {
    let pk = topo.at(i).at(0)
    if pk != none { key-to-idx.insert(pk, i) }
  }

  let has-sib = false
  let is-linked = (false,) * n
  let uadj = ((),) * n
  let in-deg = (0,) * n
  let dadj = ((),) * n

  for i in range(n) {
    let needs = topo.at(i).at(1)
    if needs.len() == 0 { continue }
    for tk in needs {
      let d = key-to-idx.at(tk, default: none)
      if d != none and d != i and i not in dadj.at(d) {
        has-sib = true
        is-linked.at(i) = true
        is-linked.at(d) = true
        in-deg.at(i) += 1
        dadj.at(d).push(i)
        uadj.at(i).push(d)
        uadj.at(d).push(i)
      }
    }
  }

  if not has-sib {
    return (has-links: false, unlinked-wins: (), wcc-specs: (), wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
  }

  // 1. Windowed-8 index groups for unlinked siblings (eliminates shift cascades!)
  let unlinked-wins = ()
  let wi = 0
  while wi < n {
    let end = calc.min(wi + _CHUNK_FANOUT, n)
    let win = ()
    for j in range(wi, end) {
      if not is-linked.at(j) { win.push(j) }
    }
    if win.len() > 0 { unlinked-wins.push(win) }
    wi = end
  }

  // 2. Undirected BFS -> Weakly Connected Components -> Kahn topological order per WCC!
  let visited = (false,) * n
  let wcc-specs = ()
  let max-wcc = 0
  let cyclic-wccs = 0

  for s in range(n) {
    if not is-linked.at(s) or visited.at(s) { continue }
    let comp = ()
    let q = (s,)
    visited.at(s) = true
    let qi = 0
    while qi < q.len() {
      let u = q.at(qi)
      qi += 1
      comp.push(u)
      for nb in uadj.at(u) {
        if not visited.at(nb) {
          visited.at(nb) = true
          q.push(nb)
        }
      }
    }
    let sc = comp.sorted()
    let k = sc.len()
    if k > max-wcc { max-wcc = k }

    let kq = ()
    for u in sc {
      if in-deg.at(u) == 0 { kq.push(u) }
    }
    let ord = ()
    let kqi = 0
    while kqi < kq.len() {
      let u = kq.at(kqi)
      kqi += 1
      ord.push(u)
      for nxt in dadj.at(u) {
        let nd = in-deg.at(nxt) - 1
        in-deg.at(nxt) = nd
        if nd == 0 { kq.push(nxt) }
      }
    }
    let cyc = ord.len() < k
    if cyc {
      cyclic-wccs += 1
      for u in sc { if in-deg.at(u) > 0 { ord.push(u) } }
    }
    wcc-specs.push((indices: ord, cyclic: cyc))
  }

  (
    has-links: true,
    unlinked-wins: unlinked-wins,
    wcc-specs: wcc-specs,
    wcc-count: wcc-specs.len(),
    max-wcc: max-wcc,
    cyclic-wccs: cyclic-wccs,
  )
}

// ----------------------------------------------------------------------------
// BALANCED B=8 AUTO-CHUNKING (BOTH DRAWING & `draw: none` DATA SEQUENCES!)
// ----------------------------------------------------------------------------

#let _partition-indices(n, fanout) = {
  let g = calc.min(fanout, n)
  let base = calc.quo(n, g)
  let rem = calc.rem(n, g)
  let out = ()
  let pos = 0
  for i in range(g) {
    let sz = base + if i < rem { 1 } else { 0 }
    out.push((pos, pos + sz))
    pos += sz
  }
  out
}

/// Builds balanced B=8 Merkle-Chunks for `draw: none` data sequences (fixes v2 Befund 19!).
/// Supports early `only-by-kind` upward projection & `fold-ops` associative pre-folding!
#let _build-data-chunks(entries, fold-ops, only-by-kind, need-pubs, post-kinds) = {
  let n = entries.len()
  if n <= _CHUNK_FANOUT {
    let w = (:)
    let needed = ()
    for e in entries {
      if e.watch != none { w = _watch-union(w, e.watch-map) }
      if e.needed.len() > 0 {
        for tk in e.needed { if tk not in needed { needed.push(tk) } }
      }
    }
    return (
      tag: "chunk",
      leaf: false,
      draws: false,
      pub-key: none,
      needed: needed,
      watch-map: w,
      watch: if w.len() == 0 { none } else { _compile-watch(w) },
      post-keys: (),
      box: metadata((
        tag: "chunk",
        draws: false,
        keyed-states: false,
        children: entries,
        fold-ops: fold-ops,
        only-by-kind: only-by-kind,
        need-pubs: need-pubs,
        post-kinds: post-kinds,
      )),
    )
  }

  let ranges = _partition-indices(n, _CHUNK_FANOUT)
  let kids = ()
  let w = (:)
  let needed = ()
  for (lo, hi) in ranges {
    // Only leaf chunks need to project `only-by-kind`; upper chunks receive already-projected frames!
    let sub = _build-data-chunks(entries.slice(lo, hi), fold-ops, only-by-kind, need-pubs, post-kinds)
    kids.push(sub)
    if sub.watch != none { w = _watch-union(w, sub.watch-map) }
    if sub.needed.len() > 0 {
      for tk in sub.needed { if tk not in needed { needed.push(tk) } }
    }
  }
  (
    tag: "chunk",
    leaf: false,
    draws: false,
    pub-key: none,
    needed: needed,
    watch-map: w,
    watch: if w.len() == 0 { none } else { _compile-watch(w) },
    post-keys: (),
    box: metadata((
      tag: "chunk",
      draws: false,
      keyed-states: false,
      children: kids,
      fold-ops: fold-ops,
      only-by-kind: none, // already projected at leaf-chunk level!
      need-pubs: need-pubs,
      post-kinds: post-kinds,
    )),
  )
}

/// Builds balanced B=8 Merkle-Chunks for drawing sequences.
#let _build-draw-chunks(items, trailing-seg) = {
  let n = items.len()
  if n <= _CHUNK_FANOUT {
    let ind = ()
    let sks = ()
    let segs = ()
    let w = (:)
    let pkeys = ()
    for it in items {
      let (e, ew, sk, seg) = it
      ind.push(e)
      if ew.len() > 0 { w = _watch-union(w, ew) }
      sks.push(sk)
      segs.push(seg)
      if e.post-keys.len() > 0 {
        for pk in e.post-keys { if pk not in pkeys { pkeys.push(pk) } }
      }
    }
    segs.push(trailing-seg)
    return (
      ind: (
        (
          tag: "chunk",
          leaf: false,
          draws: true,
          pub-key: none,
          needed: (),
          watch-map: w,
          watch: if w.len() == 0 { none } else { _compile-watch(w) },
          post-keys: pkeys,
          box: metadata((
            tag: "chunk",
            draws: true,
            keyed-states: false,
            children: ind,
            fold-ops: (),
            only-by-kind: none,
            need-pubs: false,
            post-kinds: (),
          )),
        ),
      ),
      sk: (
        type: "skel-chunk",
        n-draw: 1,
        wraps: none,
        post-keys: pkeys,
        box: metadata((chunk: true, segs: segs, children: sks)),
      ),
      watch: w,
      post-keys: pkeys,
    )
  }

  let ranges = _partition-indices(n, _CHUNK_FANOUT)
  let child-inds = ()
  let child-sks = ()
  let child-segs = ()
  let w = (:)
  let pkeys = ()
  for (ci, (lo, hi)) in ranges.enumerate() {
    let sub-trailing = if ci == ranges.len() - 1 { trailing-seg } else { none }
    let sub = _build-draw-chunks(items.slice(lo, hi), sub-trailing)
    child-inds.push(sub.ind.at(0))
    child-sks.push(sub.sk)
    child-segs.push(none)
    if sub.watch.len() > 0 { w = _watch-union(w, sub.watch) }
    if sub.post-keys.len() > 0 {
      for pk in sub.post-keys { if pk not in pkeys { pkeys.push(pk) } }
    }
  }
  child-segs.push(none)
  (
    ind: (
      (
        tag: "chunk",
        leaf: false,
        draws: true,
        pub-key: none,
        needed: (),
        watch-map: w,
        watch: if w.len() == 0 { none } else { _compile-watch(w) },
        post-keys: pkeys,
        box: metadata((
          tag: "chunk",
          draws: true,
          keyed-states: false,
          children: child-inds,
          fold-ops: (),
          only-by-kind: none,
          need-pubs: false,
          post-kinds: (),
        )),
      ),
    ),
    sk: (
      type: "skel-chunk",
      n-draw: 1,
      wraps: none,
      post-keys: pkeys,
      box: metadata((chunk: true, segs: child-segs, children: child-sks)),
    ),
    watch: w,
    post-keys: pkeys,
  )
}

/// Packs already-boxed WCCs or unlinked window chunks into a balanced B=8 tree.
#let _chunk-boxes(boxes, need-pubs, draws) = {
  let n = boxes.len()
  if n == 1 { return boxes.at(0) }
  if n <= _CHUNK_FANOUT {
    let w = (:)
    for b in boxes {
      if b.watch != none { w = _watch-union(w, b.watch-map) }
    }
    return (
      tag: "chunk",
      leaf: false,
      draws: draws,
      pub-key: none,
      needed: (),
      watch-map: w,
      watch: if w.len() == 0 { none } else { _compile-watch(w) },
      post-keys: (),
      box: metadata((
        tag: "chunk",
        draws: draws,
        keyed-states: false,
        children: boxes,
        fold-ops: (),
        only-by-kind: none,
        need-pubs: need-pubs,
        post-kinds: (),
      )),
    )
  }
  let ranges = _partition-indices(n, _CHUNK_FANOUT)
  let kids = ()
  let w = (:)
  for (lo, hi) in ranges {
    let sub = _chunk-boxes(boxes.slice(lo, hi), need-pubs, draws)
    kids.push(sub)
    if sub.watch != none { w = _watch-union(w, sub.watch-map) }
  }
  (
    tag: "chunk",
    leaf: false,
    draws: draws,
    pub-key: none,
    needed: (),
    watch-map: w,
    watch: if w.len() == 0 { none } else { _compile-watch(w) },
    post-keys: (),
    box: metadata((
      tag: "chunk",
      draws: draws,
      keyed-states: false,
      children: kids,
      fold-ops: (),
      only-by-kind: none,
      need-pubs: need-pubs,
      post-kinds: (),
    )),
  )
}

// ----------------------------------------------------------------------------
// PHASE 0: POSITION-INDEPENDENT PREPROCESSOR (ZERO-ALLOC LEAF FAST-PATH!)
// ----------------------------------------------------------------------------

#let _preprocess(node, key, reorder, debug) = {
  if type(node) != content { return (motif: false, st: node) }
  let func = node.func()

  // 1. MOTIF
  if func == metadata and node.has("label") and node.label == key {
    let v = node.value
    if type(v) == dictionary and v.at("__v3", default: false) {
      let body = v.body
      let kind = v.kind
      let id = v.id
      let sc = v.scope
      if type(sc) != dictionary or "__scope" not in sc { sc = compile-scope(sc) }
      let ag = v.agg
      let pr = v.pre
      let po = v.post

      // === ULTRA-FAST LEAF PATH (`body == none`, ~85% of all motifs!) ===
      // Skips dummy `b` dict, watch-subtract/union, post-req splitting & container planning!
      if body == none and v.measure != none and not debug and sc.put-ops.len() == 0 and not sc.uses-store and ag.ops.len() == 0 and not pr.has-ops {
        let pk = if kind != none and id != none { kind + ":" + str(id) } else { none }
        let pkeys = po.keys
        let has-draw = v.draw != none
        let entry = (
          tag: "node",
          leaf: true,
          kind: kind,
          id: id,
          pub-key: pk,
          needed: pr.needed-keys,
          links: pr.links,
          raw-self: sc.raw-self,
          self-ops: if sc.raw-self { () } else { sc.self-ops },
          draws: has-draw,
          watch-map: sc.watch,
          watch: sc.compiled-watch,
          post-keys: pkeys,
          measure: v.measure,
        )
        if not has-draw {
          return (
            ind: (entry,),
            dyn: false,
            delta: false,
            motif: true,
            st: none,
            sk: none,
            watch: sc.watch,
            live: true,
            draw-only: false,
            n-draw: 0,
            has-pre: false,
            post-reqs: po.reqs,
            child-kinds: (),
          )
        }
        return (
          ind: (entry,),
          dyn: true,
          delta: true,
          motif: true,
          st: none,
          sk: (
            type: "motif-leaf",
            n-draw: 1,
            wraps: none,
            post: po,
            post-keys: pkeys,
            draw: v.draw,
            body-content: none,
          ),
          watch: sc.watch,
          live: true,
          draw-only: false,
          n-draw: 1,
          has-pre: false,
          post-reqs: po.reqs,
          child-kinds: (),
        )
      }

      // === GENERAL MOTIF PATH ===
      let sch = v.schema
      let pk = if kind != none and id != none { kind + ":" + str(id) } else { none }
      let has-measure = v.measure != none
      let has-draw = v.draw != none

      let b = if type(body) != content {
        (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, has-pre: false, post-reqs: (:), child-kinds: ())
      } else {
        let bf = body.func()
        if bf == text or bf == _space-func or bf == parbreak or bf == linebreak {
          (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, has-pre: false, post-reqs: (:), child-kinds: ())
        } else {
          let r = _preprocess(body, key, reorder, debug)
          if r.motif { r } else {
            (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, has-pre: false, post-reqs: (:), child-kinds: ())
          }
        }
      }

      // Local static `schema.parents` guard (ONLY when `debug: true`, zero global table!)
      if debug and b.child-kinds.len() > 0 {
        for ck in b.child-kinds {
          let req-p = ck.at(1)
          if req-p != none and kind not in req-p {
            panic("Loom v3 schema `" + ck.at(0) + "` requires parent in " + repr(req-p) + ", got " + repr(kind))
          }
        }
      }

      let delta = has-draw or b.delta
      let live = has-measure or b.live or pr.has-ops
      let has-pre = pr.has-ops or b.has-pre
      let below-unshadowed = if b.watch.len() == 0 { (:) } else { _watch-subtract(b.watch, sc.shadowed) }
      let my-watch = if below-unshadowed.len() == 0 { sc.watch } else { _watch-union(sc.watch, below-unshadowed) }
      let compiled-watch = if below-unshadowed.len() == 0 { sc.compiled-watch } else { _compile-watch(my-watch) }
      let inherit-below = below-unshadowed.len() > 0

      // Split descendant `post-reqs`: those scoped to THIS `kind` are resolved HERE!
      let all-post-reqs = if po.reqs.len() == 0 {
        b.post-reqs
      } else if b.post-reqs.len() == 0 {
        po.reqs
      } else {
        po.reqs + b.post-reqs
      }
      let local-post-reqs = (:)
      let upward-post-reqs = (:)
      let collect-post-kinds = ()
      if all-post-reqs.len() > 0 {
        for (rk, rop) in all-post-reqs {
          if kind != none and rop.at("scope", default: none) == kind {
            local-post-reqs.insert(rk, rop)
            let tk = rop.at("kind", default: none)
            if tk != none and tk != kind and tk not in collect-post-kinds {
              collect-post-kinds.push(tk)
            }
          } else {
            upward-post-reqs.insert(rk, rop)
          }
        }
      }
      let my-post-keys = if upward-post-reqs.len() == 0 { () } else { upward-post-reqs.keys() }
      let my-child-pair = if debug and kind != none { ((kind, m-schema.schema-parents(sch)),) } else { () }

      // Case 1a: Pure draw-only motif (skipped in Phase 1, evaluated lazily once in Phase 2!)
      if not live and not pr.has-links {
        if not delta {
          return (ind: (), dyn: false, delta: false, motif: true, st: b.st, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, has-pre: false, post-reqs: (:), child-kinds: my-child-pair)
        }
        let body-sk = if not b.dyn { (type: "inert", content: b.st, wraps: none, post-keys: ()) } else { b.sk }
        return (
          ind: (),
          dyn: true,
          delta: true,
          motif: true,
          st: none,
          sk: (
            type: "motif-draw",
            n-draw: 0,
            wraps: none,
            watch: compiled-watch,
            self-ops: sc.self-ops,
            put-ops: sc.put-ops,
            inherit-below: inherit-below,
            post: po,
            post-keys: my-post-keys,
            draw: v.draw,
            body: body-sk,
          ),
          watch: my-watch,
          live: false,
          draw-only: true,
          n-draw: 0,
          has-pre: false,
          post-reqs: upward-post-reqs,
          child-kinds: my-child-pair,
        )
      }

      // Case 1b: Live motif!
      let kids = b.ind
      let nk = kids.len()
      let is-leaf = has-measure and nk == 0 and not b.dyn and not sc.uses-store and sc.put-ops.len() == 0 and local-post-reqs.len() == 0 and ag.ops.len() == 0 and not pr.has-ops and not debug

      let entry = if is-leaf {
        (
          tag: "node",
          leaf: true,
          kind: kind,
          id: id,
          pub-key: pk,
          needed: pr.needed-keys,
          links: pr.links,
          raw-self: sc.raw-self,
          self-ops: if sc.raw-self { () } else { sc.self-ops },
          draws: delta,
          watch-map: my-watch,
          watch: compiled-watch,
          post-keys: my-post-keys,
          measure: v.measure,
        )
      } else {
        // === INLINED CONTAINER PLANNING (ZERO raw `children` array function-call hash!) ===
        let plan = if nk == 0 {
          (kind: "none", wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
        } else {
          let any-link = false
          for c in kids {
            if c.needed.len() > 0 { any-link = true; break }
          }
          if not any-link {
            if not b.dyn and nk > _CHUNK_FANOUT {
              let root = _build-data-chunks(kids, ag.fold-ops, ag.only-by-kind, false, collect-post-kinds)
              (kind: "data-tree", root: root, pre-projected: ag.only-by-kind != none, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
            } else {
              (kind: "direct", children: kids, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
            }
          } else if not reorder {
            let root = _build-data-chunks(kids, (), none, true, collect-post-kinds)
            (kind: "fp", root: root, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
          } else {
            // Pure topology signature (Topology-vs.-Payload-Split -> 0.0 ms Kahn on value edits!)
            let topo = ()
            let doc-keys = ()
            for c in kids {
              topo.push((c.pub-key, c.needed))
              doc-keys.push(c.pub-key)
            }
            if nk <= _SMALL_REORDER_CAP {
              let kp = _kahn-small(topo)
              if not kp.has-links {
                (kind: "direct", children: kids, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
              } else {
                let ordered = ()
                let w = (:)
                for idx in kp.order {
                  let c = kids.at(idx)
                  ordered.push(c)
                  if c.watch != none { w = _watch-union(w, c.watch-map) }
                }
                (
                  kind: "wcc-single",
                  wcc: (
                    tag: "wcc",
                    leaf: false,
                    draws: b.dyn,
                    pub-key: none,
                    needed: (),
                    watch-map: w,
                    watch: if w.len() == 0 { none } else { _compile-watch(w) },
                    post-keys: (),
                    box: metadata((
                      tag: "wcc",
                      draws: b.dyn,
                      nodes: ordered,
                      cyclic: kp.cyclic,
                      post-kinds: collect-post-kinds,
                    )),
                  ),
                  doc-keys: doc-keys,
                  wcc-count: 1,
                  max-wcc: nk,
                  cyclic-wccs: if kp.cyclic { 1 } else { 0 },
                )
              }
            } else {
              let wp = _plan-wcc-topo(topo)
              if not wp.has-links {
                if not b.dyn and nk > _CHUNK_FANOUT {
                  let root = _build-data-chunks(kids, ag.fold-ops, ag.only-by-kind, false, collect-post-kinds)
                  (kind: "data-tree", root: root, pre-projected: ag.only-by-kind != none, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
                } else {
                  (kind: "direct", children: kids, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
                }
              } else {
                let unlinked-chunks = ()
                for win in wp.unlinked-wins {
                  let wkids = ()
                  let w = (:)
                  for idx in win {
                    let c = kids.at(idx)
                    wkids.push(c)
                    if c.watch != none { w = _watch-union(w, c.watch-map) }
                  }
                  unlinked-chunks.push((
                    tag: "chunk",
                    leaf: false,
                    draws: b.dyn,
                    pub-key: none,
                    needed: (),
                    watch-map: w,
                    watch: if w.len() == 0 { none } else { _compile-watch(w) },
                    post-keys: (),
                    box: metadata((
                      tag: "chunk",
                      draws: b.dyn,
                      keyed-states: b.dyn,
                      children: wkids,
                      fold-ops: (),
                      only-by-kind: none,
                      need-pubs: false,
                      post-kinds: collect-post-kinds,
                    )),
                  ))
                }
                let unlinked-tree = if unlinked-chunks.len() == 0 { none } else { _chunk-boxes(unlinked-chunks, false, b.dyn) }

                let wcc-boxes = ()
                for spec in wp.wcc-specs {
                  let wnodes = ()
                  let w = (:)
                  for idx in spec.indices {
                    let c = kids.at(idx)
                    wnodes.push(c)
                    if c.watch != none { w = _watch-union(w, c.watch-map) }
                  }
                  wcc-boxes.push((
                    tag: "wcc",
                    leaf: false,
                    draws: b.dyn,
                    pub-key: none,
                    needed: (),
                    watch-map: w,
                    watch: if w.len() == 0 { none } else { _compile-watch(w) },
                    post-keys: (),
                    box: metadata((
                      tag: "wcc",
                      draws: b.dyn,
                      nodes: wnodes,
                      cyclic: spec.cyclic,
                      post-kinds: collect-post-kinds,
                    )),
                  ))
                }
                let wcc-tree = if wcc-boxes.len() == 0 { none } else { _chunk-boxes(wcc-boxes, false, b.dyn) }

                (
                  kind: "wcc",
                  unlinked: unlinked-tree,
                  wccs: wcc-tree,
                  doc-keys: doc-keys,
                  wcc-count: wp.wcc-count,
                  max-wcc: wp.max-wcc,
                  cyclic-wccs: wp.cyclic-wccs,
                )
              }
            }
          }
        }

        let full = (
          tag: "node",
          kind: kind,
          id: id,
          pub-key: pk,
          schema: if debug { sch } else { none },
          debug: debug,
          links: pr.links,
          pre-ops: pr.ops,
          has-pre: has-pre,
          self-ops: sc.self-ops,
          put-ops: sc.put-ops,
          uses-store: sc.uses-store,
          inherit-below: inherit-below,
          save-down: b.draw-only,
          agg: ag,
          measure: v.measure,
          draws: delta,
          plan: plan,
          local-post-reqs: local-post-reqs,
          collect-post-kinds: collect-post-kinds,
          emit-post: b.post-reqs.len() > 0 or upward-post-reqs.len() > 0 or po.ops.len() > 0,
        )
        (
          tag: "node",
          leaf: false,
          kind: kind,
          id: id,
          pub-key: pk,
          needed: pr.needed-keys,
          links: pr.links,
          draws: delta,
          watch-map: my-watch,
          watch: compiled-watch,
          post-keys: my-post-keys,
          box: metadata(full),
        )
      }

      if not delta {
        return (
          ind: (entry,),
          dyn: false,
          delta: false,
          motif: true,
          st: b.st,
          sk: none,
          watch: my-watch,
          live: true,
          draw-only: false,
          n-draw: 0,
          has-pre: has-pre,
          post-reqs: upward-post-reqs,
          child-kinds: my-child-pair,
        )
      }

      let sk-motif = if is-leaf {
        (
          type: "motif-leaf",
          n-draw: 1,
          wraps: none,
          post: po,
          post-keys: my-post-keys,
          draw: v.draw,
          body-content: b.st,
        )
      } else {
        let body-sk = if not b.dyn { (type: "inert", content: b.st, wraps: none, post-keys: ()) } else { b.sk }
        (
          type: "motif-box",
          n-draw: 1,
          wraps: none,
          post-keys: my-post-keys,
          box: metadata((
            chunk: false,
            post: po,
            has-local-post: local-post-reqs.len() > 0,
            draw: v.draw,
            body: body-sk,
          )),
        )
      }

      return (
        ind: (entry,),
        dyn: true,
        delta: true,
        motif: true,
        st: none,
        sk: sk-motif,
        watch: my-watch,
        live: true,
        draw-only: false,
        n-draw: 1,
        has-pre: has-pre,
        post-reqs: upward-post-reqs,
        child-kinds: my-child-pair,
      )
    }
  }

  // 2. MULTI-CHILD CONTAINERS
  if node.has("children") {
    let is-seq = func == _seq-func
    let ind = ()
    let segments = ()
    let dynamic = ()
    let chunk-items = ()
    let can-chunk = is-seq
    let run = ()
    let dyn = false
    let delta = false
    let motif = false
    let live = false
    let draw-only = false
    let has-pre = false
    let n-draw = 0
    let watch = (:)
    let post-reqs = (:)
    let child-kinds = ()

    for c in node.children {
      if type(c) != content {
        if c != none { run.push(c) }
        continue
      }
      let cf = c.func()
      if cf == text or cf == _space-func or cf == parbreak or cf == linebreak {
        run.push(c)
        continue
      }
      if cf == metadata {
        if not c.has("label") or c.label != key {
          run.push(c)
          continue
        }
      } else if not c.has("children") and not c.has("body") and not c.has("child") {
        run.push(c)
        continue
      }
      let r = _preprocess(c, key, reorder, debug)
      if not r.motif {
        run.push(c)
        continue
      }
      motif = true
      if r.watch.len() > 0 {
        watch = if watch.len() == 0 { r.watch } else { _watch-union(watch, r.watch) }
      }
      if r.post-reqs.len() > 0 {
        post-reqs = if post-reqs.len() == 0 { r.post-reqs } else { post-reqs + r.post-reqs }
      }
      if r.has-pre { has-pre = true }
      if debug and r.child-kinds.len() > 0 { child-kinds += r.child-kinds }
      let n = r.ind.len()
      if n > 0 {
        for e in r.ind {
          ind.push(e)
          if e.needed.len() > 0 { can-chunk = false }
        }
      }
      if r.delta { delta = true }
      if r.live { live = true }
      if r.draw-only { draw-only = true }
      if r.dyn {
        dyn = true
        n-draw += r.n-draw
        let seg = if is-seq {
          if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }
        } else { run }
        segments.push(seg)
        run = ()
        dynamic.push(r.sk)
        if can-chunk {
          if n == 1 and r.n-draw == 1 and r.sk.type in ("motif-leaf", "motif-box") and not r.draw-only {
            chunk-items.push((r.ind.at(0), r.watch, r.sk, seg))
          } else {
            can-chunk = false
          }
        }
      } else {
        if n > 0 { can-chunk = false }
        if r.st != none { run.push(r.st) }
      }
    }

    if not dyn {
      if not motif { return (motif: false, st: node) }
      let folded = if is-seq {
        if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }
      } else {
        let args = node.fields()
        let _ = args.remove("children")
        func(..args, ..run)
      }
      return (ind: ind, dyn: false, delta: false, motif: true, st: folded, sk: none, watch: watch, live: live, draw-only: false, n-draw: 0, has-pre: has-pre, post-reqs: post-reqs, child-kinds: child-kinds)
    }

    let trailing = if is-seq {
      if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }
    } else { run }

    if can-chunk and chunk-items.len() > _CHUNK_FANOUT {
      let ch = _build-draw-chunks(chunk-items, trailing)
      return (
        ind: ch.ind,
        dyn: true,
        delta: delta,
        motif: true,
        st: none,
        sk: ch.sk,
        watch: ch.watch,
        live: true,
        draw-only: false,
        n-draw: 1,
        has-pre: has-pre,
        post-reqs: post-reqs,
        child-kinds: child-kinds,
      )
    }

    segments.push(trailing)
    let pkeys = if post-reqs.len() == 0 { () } else { post-reqs.keys() }
    let sk = if is-seq {
      (type: "seq", n-draw: n-draw, segs: segments, children: dynamic, wraps: none, post-keys: pkeys)
    } else {
      let args = node.fields()
      let _ = args.remove("children")
      (type: "func", n-draw: n-draw, func: func, args: args, segs: segments, children: dynamic, wraps: none, post-keys: pkeys)
    }
    return (
      ind: ind,
      dyn: true,
      delta: delta,
      motif: true,
      st: none,
      sk: sk,
      watch: watch,
      live: live,
      draw-only: draw-only,
      n-draw: n-draw,
      has-pre: has-pre,
      post-reqs: post-reqs,
      child-kinds: child-kinds,
    )
  }

  // 3. SINGLE-CHILD WRAPPERS (data-driven descriptors, zero closures!)
  let is-body = node.has("body")
  if is-body or node.has("child") {
    let x = if is-body { node.body } else { node.child }
    if type(x) != content { return (motif: false, st: node) }
    let xf = x.func()
    if xf == text or xf == _space-func or xf == parbreak or xf == linebreak { return (motif: false, st: node) }
    if xf == metadata {
      if not x.has("label") or x.label != key { return (motif: false, st: node) }
    } else if not x.has("children") and not x.has("body") and not x.has("child") {
      return (motif: false, st: node)
    }
    let r = _preprocess(x, key, reorder, debug)
    if not r.motif { return (motif: false, st: node) }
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
    if not r.dyn {
      let wrapped = if desc.body { (desc.func)(..desc.pos, ..desc.args, r.st) } else { (desc.func)(..desc.args, r.st, ..desc.pos) }
      return (..r, st: wrapped)
    }
    let sk = r.sk
    let ws = if sk.wraps == none { (desc,) } else { sk.wraps + (desc,) }
    sk.insert("wraps", ws)
    return (..r, sk: sk)
  }

  (motif: false, st: node)
}

#let preprocess(node, key, reorder: true, debug: false) = {
  let r = _preprocess(node, key, reorder, debug)
  if not r.motif {
    return (
      induced: (),
      live: false,
      draw-only: false,
      has-pre: false,
      post-reqs: (:),
      demand: (:),
      skeleton: (type: "inert", content: node, wraps: none, post-keys: ()),
    )
  }
  (
    induced: r.ind,
    live: r.live,
    draw-only: r.draw-only,
    has-pre: r.has-pre,
    post-reqs: r.post-reqs,
    demand: r.watch,
    skeleton: if not r.dyn { (type: "inert", content: r.st, wraps: none, post-keys: ()) } else { r.sk },
  )
}

// ----------------------------------------------------------------------------
// RUNTIME HELPERS (INLINED FAST-PATHS, ZERO HOT-LOOP HELPER CALLS!)
// ----------------------------------------------------------------------------

#let _insert-nested(d, path, idx, val) = {
  let k = path.at(idx)
  if idx == path.len() - 1 {
    d.insert(k, val)
    return d
  }
  let sub = d.at(k, default: (:))
  d.insert(k, _insert-nested(sub, path, idx + 1, val))
  d
}

#let _eval-source(src, env, pre-v, link-v, local-store) = {
  if type(src) != dictionary or "__src" not in src { return src }
  let kind = src.__src
  if kind == "from" {
    let p = src.path
    if p.len() == 1 {
      let x = env.at(p.at(0), default: none)
      return if x == none { src.default } else { x }
    }
    let cur = env
    for k in p {
      if type(cur) != dictionary { return src.default }
      cur = cur.at(k, default: none)
      if cur == none { return src.default }
    }
    return cur
  }
  if kind == "pre"   { return pre-v.at(src.key, default: src.default) }
  if kind == "link"  { return link-v.at(src.key, default: src.default) }
  if kind == "store" { return if local-store == none { src.default } else { local-store } }
  if kind == "compute" {
    let vals = ()
    for s in src.sources { vals.push(_eval-source(s, env, pre-v, link-v, local-store)) }
    if vals.len() == 1 { return tracker.eval-scope(src.fn, vals.at(0)) }
    return (src.fn)(..vals)
  }
  src
}

#let _build-self-ctx(self-ops, env, pre-v, link-v, local-store) = {
  let v = if pre-v.len() == 0 {
    if link-v.len() == 0 { (:) } else { link-v }
  } else if link-v.len() == 0 {
    pre-v
  } else {
    pre-v + link-v
  }
  if self-ops.len() == 0 { return v }
  for op in self-ops {
    if op.op == "get" {
      let p = op.path
      let val = if p.len() == 1 {
        let x = env.at(p.at(0), default: none)
        if x == none { op.default } else { x }
      } else {
        let cur = env
        let ok = true
        for k in p {
          if type(cur) != dictionary { ok = false; break }
          cur = cur.at(k, default: none)
          if cur == none { ok = false; break }
        }
        if ok { cur } else { op.default }
      }
      if op.into != auto {
        v.insert(op.into, val)
      } else if p.len() == 1 {
        if val != none { v.insert(p.at(0), val) }
      } else if p.len() == 2 {
        if val != none {
          let k1 = p.at(0)
          let part = v.at(k1, default: (:))
          part.insert(p.at(1), val)
          v.insert(k1, part)
        }
      } else if val != none {
        v = _insert-nested(v, p, 0, val)
      }
    } else {
      let src = op.value
      let val = if type(src) != dictionary or "__src" not in src {
        src
      } else if src.__src == "link" {
        link-v.at(src.key, default: src.default)
      } else if src.__src == "pre" {
        pre-v.at(src.key, default: src.default)
      } else if src.__src == "store" {
        if local-store == none { src.default } else { local-store }
      } else if src.__src == "from" and src.path.len() == 1 {
        let x = env.at(src.path.at(0), default: none)
        if x == none { src.default } else { x }
      } else {
        _eval-source(src, env, pre-v, link-v, local-store)
      }
      v.insert(op.key, val)
    }
  }
  v
}

/// Recursive fallback ONLY for `agg.compute` (rare).
#let _eval-agg-compute-src(op, frames, pre-proj) = {
  let k = op.op
  if k == "compute" {
    let vals = ()
    for s in op.sources { vals.push(_eval-agg-compute-src(s, frames, pre-proj)) }
    return (op.fn)(..vals)
  }
  let target = op.kind
  if k == "one" {
    let found = none
    let cnt = 0
    for f in frames { if f.kind == target { cnt += 1; found = f.signal } }
    assert(cnt <= 1, message: "agg.one(" + target + ") expected at most 1 signal, got " + str(cnt))
    if cnt == 0 {
      assert(op.optional, message: "agg.one(" + target + ") required, but none found")
      return op.default
    }
    if op.field != none { return found.at(op.field, default: op.default) }
    if not pre-proj and op.only != none and type(found) == dictionary {
      let p = (:); for fk in op.only { if fk in found { p.insert(fk, found.at(fk)) } }; return p
    }
    return found
  }
  if k == "many" {
    let out = ()
    let fld = op.field
    let only = if pre-proj { none } else { op.only }
    let tagged = op.at("tagged", default: false)
    let multi = op.at("kinds", default: none)
    for f in frames {
      let ok = if multi != none { f.kind in multi } else { f.kind == target }
      if ok {
        let s = f.signal
        let val = if fld != none { s.at(fld, default: none) }
          else if only != none and type(s) == dictionary {
            let p = (:); for fk in only { if fk in s { p.insert(fk, s.at(fk)) } }; p
          } else { s }
        out.push(if tagged { (kind: f.kind, signal: val) } else { val })
      }
    }
    return out
  }
  if k == "sum" {
    let acc = op.default
    let fld = op.field
    let ftag = "__fold:sum:" + target + ":" + fld
    for f in frames { if f.kind == target or f.kind == ftag { acc += f.signal.at(fld, default: 0) } }
    return acc
  }
  if k == "max" {
    let acc = op.default
    let first = true
    let fld = op.field
    let ftag = "__fold:max:" + target + ":" + fld
    for f in frames {
      if f.kind == target or f.kind == ftag {
        let v = f.signal.at(fld, default: op.default)
        if first or v > acc { acc = v; first = false }
      }
    }
    return acc
  }
  if k == "by-id" {
    let out = (:)
    let kf = op.key
    let fld = op.field
    for f in frames {
      if f.kind == target {
        let s = f.signal
        let kv = s.at(kf, default: none)
        if kv != none { out.insert(str(kv), if fld != none { s.at(fld, default: none) } else { s }) }
      }
    }
    return out
  }
  panic("Unknown agg op: " + repr(op))
}

/// Applies associative `fold-ops` pre-reduction at a B=8 data chunk boundary!
#let _fold-chunk-signals(signals, fold-ops) = {
  let out = ()
  for fop in fold-ops {
    let target = fop.kind
    let fld = fop.field
    let ftag = "__fold:" + fop.op + ":" + target + ":" + fld
    let acc = fop.default
    let seen = false
    if fop.op == "sum" {
      for f in signals {
        if f.kind == target or f.kind == ftag {
          acc += f.signal.at(fld, default: 0)
          seen = true
        }
      }
    } else {
      for f in signals {
        if f.kind == target or f.kind == ftag {
          let v = f.signal.at(fld, default: fop.default)
          if not seen or v > acc { acc = v; seen = true }
        }
      }
    }
    if seen {
      let d = (:)
      d.insert(fld, acc)
      out.push((kind: ftag, id: none, pub-key: none, signal: d))
    }
  }
  out
}

/// Builds a compact `post-bank` at a scoping container (or document root) from collected frames.
#let _build-post-bank(reqs, direct-frames, deep-frames, own-kind, own-pub, seen-channels) = {
  let bank = (:)
  for (rk, op) in reqs {
    let k = op.op
    if k == "ancestor" {
      if own-kind == op.kind and own-pub != none {
        let val = if op.field != none and type(own-pub) == dictionary { own-pub.at(op.field, default: op.default) } else { own-pub }
        bank.insert(rk, val)
      } else {
        bank.insert(rk, op.default)
      }
    } else if k == "seen-list" {
      bank.insert(rk, seen-channels.at(op.channel, default: (used: ())).used)
    } else {
      let matches = ()
      for f in direct-frames { if f.kind == op.kind { matches.push(f) } }
      if matches.len() == 0 {
        for f in deep-frames { if f.kind == op.kind { matches.push(f) } }
      }
      if k == "one" {
        assert(matches.len() <= 1, message: "post.one(" + op.kind + ") found " + str(matches.len()) + " signals")
        let val = if matches.len() == 0 {
          op.default
        } else {
          let found = matches.at(0).signal
          if op.field != none and type(found) == dictionary { found.at(op.field, default: op.default) } else { found }
        }
        bank.insert(rk, val)
      } else if k == "all" {
        let list = ()
        let fld = op.field
        let only = op.only
        for f in matches {
          let s = f.signal
          if fld != none and type(s) == dictionary {
            list.push(s.at(fld, default: none))
          } else if only != none and type(s) == dictionary {
            let p = (:); for fk in only { if fk in s { p.insert(fk, s.at(fk)) } }; list.push(p)
          } else {
            list.push(s)
          }
        }
        bank.insert(rk, list)
      } else if k == "by-id" {
        let found = op.default
        let want = str(op.id)
        for f in matches {
          if f.id != none and str(f.id) == want {
            let s = f.signal
            found = if op.field != none and type(s) == dictionary { s.at(op.field, default: op.default) } else { s }
            break
          }
        }
        bank.insert(rk, found)
      } else if k == "scan" {
        let acc = op.init
        let min-v = acc
        let steps = ()
        for f in matches {
          let s = f.signal
          let delta = if type(s) == dictionary { s.at(op.field, default: 0) } else { 0 }
          let b = acc
          acc = (op.step)(acc, delta)
          if acc < min-v { min-v = acc }
          steps.push((id: f.id, before: b, after: acc))
        }
        bank.insert(rk, (init: op.init, final: acc, min: min-v, steps: steps))
      }
    }
  }
  bank
}

// ----------------------------------------------------------------------------
// PHASE 0.5: SELECTIVE `PRE` PASS (ONLY WHEN `tree.has-pre == true`!)
// ----------------------------------------------------------------------------

#let _run-pre-entry(entry, anc-counts, counters, seen-ch) = {
  if entry.leaf { return (entry, counters, seen-ch) }
  let box-v = entry.box.value
  if box-v.tag == "chunk" {
    let new-kids = ()
    let c = counters
    let s = seen-ch
    for k in box-v.children {
      let (nk, c2, s2) = _run-pre-entry(k, anc-counts, c, s)
      new-kids.push(nk)
      c = c2
      s = s2
    }
    box-v.children = new-kids
    entry.box = metadata(box-v)
    return (entry, c, s)
  }
  if box-v.tag != "node" or not box-v.has-pre { return (entry, counters, seen-ch) }

  let c = counters
  let s = seen-ch
  let pv = (:)
  for op in box-v.pre-ops {
    if op.op == "counter" {
      let scope-id = if op.per == none { "doc" } else { str(anc-counts.at(op.per, default: 0)) }
      let bk = op.kind + ":" + scope-id
      let nxt = c.at(bk, default: 0) + 1
      c.insert(bk, nxt)
      pv.insert(op.into, nxt)
    } else if op.op == "seen" {
      let ch = s.at(op.channel, default: (seen-map: (:), used: ()))
      let is-f = op.key not in ch.seen-map
      if is-f { ch.seen-map.insert(op.key, true); ch.used.push(op.key) }
      s.insert(op.channel, ch)
      pv.insert(op.into, is-f)
    } else if op.op == "compute" {
      let vals = ()
      for src in op.sources {
        if src.op == "counter" {
          let scope-id = if src.per == none { "doc" } else { str(anc-counts.at(src.per, default: 0)) }
          let bk = src.kind + ":" + scope-id
          let nxt = c.at(bk, default: 0) + 1
          c.insert(bk, nxt)
          vals.push(nxt)
        } else if src.op == "seen" {
          let ch = s.at(src.channel, default: (seen-map: (:), used: ()))
          let is-f = src.key not in ch.seen-map
          if is-f { ch.seen-map.insert(src.key, true); ch.used.push(src.key) }
          s.insert(src.channel, ch)
          vals.push(is-f)
        }
      }
      pv.insert(op.into, (op.fn)(..vals))
    }
  }

  let next-anc = anc-counts
  if box-v.kind != none {
    let inst = c.at("__inst:" + box-v.kind, default: 0) + 1
    c.insert("__inst:" + box-v.kind, inst)
    next-anc.insert(box-v.kind, inst)
  }

  let pl = box-v.plan
  if pl.kind == "direct" {
    let nk = ()
    for ch in pl.children {
      let (ch2, c2, s2) = _run-pre-entry(ch, next-anc, c, s)
      nk.push(ch2)
      c = c2
      s = s2
    }
    pl.children = nk
    box-v.plan = pl
  } else if pl.kind == "data-tree" {
    let (r2, c2, s2) = _run-pre-entry(pl.root, next-anc, c, s)
    pl.root = r2
    box-v.plan = pl
    c = c2
    s = s2
  }

  box-v.insert("pre-vals", pv)
  entry.box = metadata(box-v)
  (entry, c, s)
}

// ----------------------------------------------------------------------------
// PHASE 1: PURE COMEMO-FIRST EVALUATION (INLINED HOT PATHS + INLINE LEAVES!)
// ----------------------------------------------------------------------------

/// Evaluates any `chunk`, `wcc`, or `node` box.
/// Returns `(frames, pubs-by-key, state-box, post-records)`.
#let eval-box(boxed, env, link-slice, max-local) = {
  let node = boxed.value
  let tag = node.tag

  // === FAST-PATH 1: B=8 MERKLE-CHUNK (both drawing & `draw: none` data!) ===
  if tag == "chunk" {
    let frames = ()
    let pubs = (:)
    let keyed = node.keyed-states
    let draws = node.draws
    let child-states = if not draws { none } else if keyed { (:) } else { () }
    let need-pubs = node.need-pubs
    let only-map = node.only-by-kind
    let has-only = only-map != none
    let post-kinds = node.post-kinds
    let has-pk = post-kinds.len() > 0
    let env-nonempty = env.len() > 0
    let ls-nonempty = link-slice.len() > 0
    let prec = ()

    for c in node.children {
      let c-env = if c.watch == none or not env-nonempty { (:) } else { _slice-env(c.watch, env) }
      if c.leaf {
        let c-links = if c.links.len() == 0 or not ls-nonempty {
          (:)
        } else {
          let out = (:)
          for lk in c.links {
            if lk.op == "link" {
              let got = link-slice.at(lk.kind + ":" + str(lk.target), default: none)
              out.insert(lk.into, if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
            } else {
              let vals = ()
              for t in lk.targets {
                let got = link-slice.at(lk.kind + ":" + str(t), default: none)
                vals.push(if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
              }
              out.insert(lk.into, vals)
            }
          }
          out
        }
        let leaf-ctx = if c.raw-self and c-links.len() == 0 {
          c-env
        } else {
          _build-self-ctx(c.self-ops, c-env, (:), c-links, none)
        }
        let res = tracker.eval-measure(c.measure, leaf-ctx, ())
        let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1, default: none)) }
        if pub != none {
          if need-pubs and c.pub-key != none { pubs.insert(c.pub-key, pub) }
          let emitted = if has-only and c.kind in only-map and type(pub) == dictionary {
            let p = (:)
            for fk in only-map.at(c.kind) { if fk in pub { p.insert(fk, pub.at(fk)) } }
            p
          } else { pub }
          frames.push((kind: c.kind, id: c.id, pub-key: c.pub-key, signal: emitted))
          if has-pk and c.kind in post-kinds { prec.push((kind: c.kind, id: c.id, pub-key: c.pub-key, signal: pub)) }
        }
        if draws and c.draws {
          let lst = (ctx: leaf-ctx, public: pub, view: view)
          if keyed and c.pub-key != none { child-states.insert(c.pub-key, lst) } else if not keyed { child-states.push(lst) }
        }
      } else {
        let c-links = if not ls-nonempty {
          (:)
        } else if c.tag == "node" {
          if c.links.len() == 0 { (:) } else {
            let out = (:)
            for lk in c.links {
              if lk.op == "link" {
                let got = link-slice.at(lk.kind + ":" + str(lk.target), default: none)
                out.insert(lk.into, if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
              } else {
                let vals = ()
                for t in lk.targets {
                  let got = link-slice.at(lk.kind + ":" + str(t), default: none)
                  vals.push(if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
                }
                out.insert(lk.into, vals)
              }
            }
            out
          }
        } else if c.tag == "chunk" {
          if c.needed.len() == 0 { (:) } else { _slice-keys(c.needed, link-slice) }
        } else {
          (:)
        }
        let (cf, cp, cst, cpr) = eval-box(c.box, c-env, c-links, max-local)
        if has-only {
          for f in cf {
            if f.kind in only-map and type(f.signal) == dictionary {
              let s = f.signal
              let p = (:)
              for fk in only-map.at(f.kind) { if fk in s { p.insert(fk, s.at(fk)) } }
              frames.push((kind: f.kind, id: f.id, pub-key: f.pub-key, signal: p))
            } else {
              frames.push(f)
            }
          }
        } else {
          frames += cf
        }
        if need-pubs and cp.len() > 0 { pubs += cp }
        if cpr.len() > 0 { prec += cpr }
        if draws and c.draws {
          if keyed and c.pub-key != none { child-states.insert(c.pub-key, cst) } else if not keyed { child-states.push(cst) }
        }
      }
    }

    if node.fold-ops.len() > 0 {
      frames = _fold-chunk-signals(frames, node.fold-ops)
    }
    return (frames, pubs, if draws { metadata(child-states) } else { none }, prec)
  }

  // === FAST-PATH 2: WEAKLY CONNECTED COMPONENT (INLINED LINK RESOLVER + INLINE LEAVES!) ===
  if tag == "wcc" {
    let draws = node.draws
    let post-kinds = node.post-kinds
    let has-pk = post-kinds.len() > 0
    let env-nonempty = env.len() > 0

    if not node.cyclic {
      let cur-pubs = (:)
      let frames = ()
      let child-states = if draws { (:) } else { none }
      let prec = ()

      for c in node.nodes {
        let c-env = if c.watch == none or not env-nonempty { (:) } else { _slice-env(c.watch, env) }
        // INLINED link resolution -> `cur-pubs` NEVER crosses a function call (zero O(N) SipHash!!)!
        let c-links = if c.links.len() == 0 {
          (:)
        } else {
          let out = (:)
          for lk in c.links {
            if lk.op == "link" {
              let got = cur-pubs.at(lk.kind + ":" + str(lk.target), default: none)
              out.insert(lk.into, if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
            } else {
              let vals = ()
              for t in lk.targets {
                let got = cur-pubs.at(lk.kind + ":" + str(t), default: none)
                vals.push(if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
              }
              out.insert(lk.into, vals)
            }
          }
          out
        }

        if c.leaf {
          let leaf-ctx = if c.raw-self {
            if c-env.len() == 0 { c-links } else if c-links.len() == 0 { c-env } else { c-env + c-links }
          } else {
            _build-self-ctx(c.self-ops, c-env, (:), c-links, none)
          }
          let res = tracker.eval-measure(c.measure, leaf-ctx, ())
          let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1, default: none)) }
          if pub != none {
            if c.pub-key != none { cur-pubs.insert(c.pub-key, pub) }
            let fr = (kind: c.kind, id: c.id, pub-key: c.pub-key, signal: pub)
            frames.push(fr)
            if has-pk and c.kind in post-kinds { prec.push(fr) }
          }
          if draws and c.draws and c.pub-key != none {
            child-states.insert(c.pub-key, (ctx: leaf-ctx, public: pub, view: view))
          }
        } else {
          let (cf, cp, cst, cpr) = eval-box(c.box, c-env, c-links, max-local)
          frames += cf
          if cp.len() > 0 { cur-pubs += cp }
          if cpr.len() > 0 { prec += cpr }
          if draws and c.draws and c.pub-key != none { child-states.insert(c.pub-key, cst) }
        }
      }
      return (frames, cur-pubs, if draws { metadata(child-states) } else { none }, prec)
    }

    // Isolated Cycle Fallback (ONLY for this 1 cyclic WCC!)
    let prev-pubs = (:)
    let prev-box = metadata((:))
    let final-frames = ()
    let final-pubs = (:)
    let final-states = none
    let final-prec = ()

    for r in range(max-local) {
      let cur-pubs = (:)
      let cur-frames = ()
      let cur-states = if draws { (:) } else { none }
      let cur-prec = ()
      for c in node.nodes {
        let c-env = if c.watch == none or not env-nonempty { (:) } else { _slice-env(c.watch, env) }
        let c-links = if c.links.len() == 0 {
          (:)
        } else {
          let out = (:)
          for lk in c.links {
            if lk.op == "link" {
              let got = prev-pubs.at(lk.kind + ":" + str(lk.target), default: none)
              out.insert(lk.into, if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
            } else {
              let vals = ()
              for t in lk.targets {
                let got = prev-pubs.at(lk.kind + ":" + str(t), default: none)
                vals.push(if got == none { lk.default } else if lk.field != none and type(got) == dictionary { got.at(lk.field, default: lk.default) } else { got })
              }
              out.insert(lk.into, vals)
            }
          }
          out
        }
        if c.leaf {
          let leaf-ctx = if c.raw-self {
            if c-env.len() == 0 { c-links } else if c-links.len() == 0 { c-env } else { c-env + c-links }
          } else {
            _build-self-ctx(c.self-ops, c-env, (:), c-links, none)
          }
          let res = tracker.eval-measure(c.measure, leaf-ctx, ())
          let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1, default: none)) }
          if pub != none {
            if c.pub-key != none { cur-pubs.insert(c.pub-key, pub) }
            let fr = (kind: c.kind, id: c.id, pub-key: c.pub-key, signal: pub)
            cur-frames.push(fr)
            if has-pk and c.kind in post-kinds { cur-prec.push(fr) }
          }
          if draws and c.draws and c.pub-key != none { cur-states.insert(c.pub-key, (ctx: leaf-ctx, public: pub, view: view)) }
        } else {
          let (cf, cp, cst, cpr) = eval-box(c.box, c-env, c-links, max-local)
          cur-frames += cf
          if cp.len() > 0 { cur-pubs += cp }
          if cpr.len() > 0 { cur-prec += cpr }
          if draws and c.draws and c.pub-key != none { cur-states.insert(c.pub-key, cst) }
        }
      }
      final-frames = cur-frames
      final-pubs = cur-pubs
      final-states = cur-states
      final-prec = cur-prec
      let cur-box = metadata(cur-pubs)
      if r > 0 and eq-box(cur-box, prev-box) { break }
      prev-pubs = cur-pubs
      prev-box = cur-box
    }
    return (final-frames, final-pubs, if draws { metadata(final-states) } else { none }, final-prec)
  }

  // === FAST-PATH 3: MOTIF NODE ===
  let pre-v = node.at("pre-vals", default: (:))
  let pl = node.plan
  let pk-kind = pl.kind
  let max-r = if node.uses-store { max-local } else { 1 }
  let store-v = none
  let final-pub = none
  let final-view = none
  let final-self = (:)
  let final-down = none
  let final-cstates = none
  let final-prec = ()
  let all-frames = ()

  for r in range(max-r) {
    let self-ctx = if node.self-ops.len() == 0 and pre-v.len() == 0 {
      link-slice
    } else {
      _build-self-ctx(node.self-ops, env, pre-v, link-slice, store-v)
    }
    let child-env = if pk-kind == "none" and not node.save-down {
      (:)
    } else if node.put-ops.len() == 0 {
      if node.inherit-below { env } else { (:) }
    } else {
      let out = if node.inherit-below { env } else { (:) }
      for op in node.put-ops {
        if op.op == "drop" {
          let _ = out.remove(op.key, default: none)
        } else {
          out.insert(op.key, _eval-source(op.value, env, pre-v, link-slice, store-v))
        }
      }
      out
    }

    let frames = ()
    let cstates = none
    let prec = ()
    let ce-nonempty = child-env.len() > 0

    if pk-kind == "direct" {
      cstates = if node.draws { () } else { none }
      let cpk = node.collect-post-kinds
      let has-cpk = cpk.len() > 0
      for c in pl.children {
        let c-env = if c.watch == none or not ce-nonempty { (:) } else { _slice-env(c.watch, child-env) }
        if c.leaf {
          let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, (:), (:), none) }
          let res = tracker.eval-measure(c.measure, leaf-ctx, ())
          let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1, default: none)) }
          if pub != none {
            let fr = (kind: c.kind, id: c.id, pub-key: c.pub-key, signal: pub)
            frames.push(fr)
            if (has-cpk and c.kind in cpk) or c.post-keys.len() > 0 { prec.push(fr) }
          }
          if node.draws and c.draws { cstates.push((ctx: leaf-ctx, public: pub, view: view)) }
        } else {
          let (cf, _, cst, cpr) = eval-box(c.box, c-env, (:), max-local)
          frames += cf
          if cpr.len() > 0 { prec += cpr }
          if node.draws and c.draws { cstates.push(cst) }
        }
      }
    } else if pk-kind == "data-tree" {
      let r-env = if pl.root.watch == none or not ce-nonempty { (:) } else { _slice-env(pl.root.watch, child-env) }
      let (cf, _, _, cpr) = eval-box(pl.root.box, r-env, (:), max-local)
      frames = cf
      prec = cpr
    } else if pk-kind == "wcc-single" {
      let w-env = if pl.wcc.watch == none or not ce-nonempty { (:) } else { _slice-env(pl.wcc.watch, child-env) }
      let (cf, _, wst, cpr) = eval-box(pl.wcc.box, w-env, (:), max-local)
      let by-k = (:)
      let extra = ()
      for f in cf {
        if f.pub-key != none { by-k.insert(f.pub-key, f) } else { extra.push(f) }
      }
      for dk in pl.doc-keys {
        if dk != none and dk in by-k { frames.push(by-k.at(dk)) }
      }
      frames += extra
      prec = cpr
      if node.draws and wst != none {
        let st-map = wst.value
        cstates = ()
        for dk in pl.doc-keys {
          if dk != none and dk in st-map { cstates.push(st-map.at(dk)) }
        }
      }
    } else if pk-kind == "wcc" {
      let by-k = (:)
      let extra = ()
      let st-map = if node.draws { (:) } else { none }
      if pl.unlinked != none {
        let u-env = if pl.unlinked.watch == none or not ce-nonempty { (:) } else { _slice-env(pl.unlinked.watch, child-env) }
        let (uf, _, ust, upr) = eval-box(pl.unlinked.box, u-env, (:), max-local)
        for f in uf {
          if f.pub-key != none { by-k.insert(f.pub-key, f) } else { extra.push(f) }
        }
        if upr.len() > 0 { prec += upr }
        if node.draws and ust != none {
          let flat-st(box-s) = {
            if type(box-s) == content {
              let v = box-s.value
              if type(v) == dictionary { return v }
              let m = (:)
              for x in v { m += flat-st(x) }
              return m
            }
            (:)
          }
          st-map += flat-st(ust)
        }
      }
      if pl.wccs != none {
        let w-env = if pl.wccs.watch == none or not ce-nonempty { (:) } else { _slice-env(pl.wccs.watch, child-env) }
        let (wf, _, wst, wpr) = eval-box(pl.wccs.box, w-env, (:), max-local)
        for f in wf {
          if f.pub-key != none { by-k.insert(f.pub-key, f) } else { extra.push(f) }
        }
        if wpr.len() > 0 { prec += wpr }
        if node.draws and wst != none {
          let flat-st(box-s) = {
            if type(box-s) == content {
              let v = box-s.value
              if type(v) == dictionary { return v }
              let m = (:)
              for x in v { m += flat-st(x) }
              return m
            }
            (:)
          }
          st-map += flat-st(wst)
        }
      }
      for dk in pl.doc-keys {
        if dk != none and dk in by-k { frames.push(by-k.at(dk)) }
      }
      frames += extra
      if node.draws {
        cstates = ()
        for dk in pl.doc-keys {
          if dk != none and dk in st-map { cstates.push(st-map.at(dk)) }
        }
      }
    } else if pk-kind == "fp" {
      let prev-pubs = (:)
      let prev-box = metadata((:))
      let r-env = if pl.root.watch == none or not ce-nonempty { (:) } else { _slice-env(pl.root.watch, child-env) }
      for fr-r in range(max-local) {
        let r-slice = if prev-pubs.len() == 0 or pl.root.needed.len() == 0 { (:) } else { _slice-keys(pl.root.needed, prev-pubs) }
        let (cf, cp, _, cpr) = eval-box(pl.root.box, r-env, r-slice, max-local)
        frames = cf
        prec = cpr
        let cur-box = metadata(cp)
        if fr-r > 0 and eq-box(cur-box, prev-box) { break }
        prev-pubs = cp
        prev-box = cur-box
      }
    }

    // === INLINED ZERO-CALL AGGREGATION (eliminates raw `frames` hashing & `_project-sig` calls!) ===
    let ag = node.agg
    let kids-input = if ag.ops.len() == 0 {
      frames
    } else {
      let pre-proj = pk-kind == "data-tree" and pl.pre-projected
      let out = (:)
      for op in ag.ops {
        let k = op.op
        if k == "many" {
          let target = op.kind
          let multi = op.at("kinds", default: none)
          let tagged = op.at("tagged", default: false)
          let fld = op.field
          let only = if pre-proj { none } else { op.only }
          let arr = ()
          if multi != none {
            for f in frames {
              if f.kind in multi {
                let s = f.signal
                let val = if fld != none { s.at(fld, default: none) }
                  else if only != none and type(s) == dictionary {
                    let p = (:); for fk in only { if fk in s { p.insert(fk, s.at(fk)) } }; p
                  } else { s }
                arr.push(if tagged { (kind: f.kind, signal: val) } else { val })
              }
            }
          } else if fld != none {
            for f in frames { if f.kind == target { arr.push(if tagged { (kind: f.kind, signal: f.signal.at(fld, default: none)) } else { f.signal.at(fld, default: none) }) } }
          } else if only != none {
            for f in frames {
              if f.kind == target {
                let s = f.signal
                let p = (:)
                for fk in only { if fk in s { p.insert(fk, s.at(fk)) } }
                arr.push(if tagged { (kind: f.kind, signal: p) } else { p })
              }
            }
          } else {
            for f in frames { if f.kind == target { arr.push(if tagged { (kind: f.kind, signal: f.signal) } else { f.signal }) } }
          }
          out.insert(op.into, arr)
        } else if k == "one" {
          let target = op.kind
          let found = none
          let cnt = 0
          for f in frames { if f.kind == target { cnt += 1; found = f.signal } }
          assert(cnt <= 1, message: "agg.one(" + target + ") expected at most 1 signal, got " + str(cnt))
          let val = if cnt == 0 {
            assert(op.optional, message: "agg.one(" + target + ") required, but none found")
            op.default
          } else if op.field != none {
            found.at(op.field, default: op.default)
          } else if not pre-proj and op.only != none and type(found) == dictionary {
            let p = (:)
            for fk in op.only { if fk in found { p.insert(fk, found.at(fk)) } }
            p
          } else {
            found
          }
          out.insert(op.into, val)
        } else if k == "sum" {
          let target = op.kind
          let fld = op.field
          let ftag = "__fold:sum:" + target + ":" + fld
          let acc = op.default
          for f in frames { if f.kind == target or f.kind == ftag { acc += f.signal.at(fld, default: 0) } }
          out.insert(op.into, acc)
        } else if k == "max" {
          let target = op.kind
          let fld = op.field
          let ftag = "__fold:max:" + target + ":" + fld
          let acc = op.default
          let first = true
          for f in frames {
            if f.kind == target or f.kind == ftag {
              let v = f.signal.at(fld, default: op.default)
              if first or v > acc { acc = v; first = false }
            }
          }
          out.insert(op.into, acc)
        } else {
          out.insert(op.into, _eval-agg-compute-src(op, frames, pre-proj))
        }
      }
      out
    }

    let pub = none
    let view = none
    let next-store = store-v

    if node.measure != none {
      let res = tracker.eval-measure(node.measure, self-ctx, kids-input)
      if res != none {
        pub = res.at(0)
        view = res.at(1, default: none)
        next-store = res.at(2, default: none)
      }
      if node.debug and node.schema != none {
        let errs = m-schema.validate-public(node.schema, pub)
        assert(errs.len() == 0, message: "Loom v3 schema validation error:\n" + errs.join("\n"))
      }
    }

    all-frames = frames
    final-pub = pub
    final-view = view
    final-self = self-ctx
    if node.save-down { final-down = child-env }
    final-cstates = cstates
    final-prec = prec

    if not node.uses-store or next-store == store-v { break }
    store-v = next-store
  }

  let my-frames = if node.measure == none {
    all-frames
  } else if final-pub == none {
    ()
  } else {
    ((kind: node.kind, id: node.id, pub-key: node.pub-key, signal: final-pub),)
  }
  let my-pubs = if node.pub-key != none and final-pub != none {
    let d = (:)
    d.insert(node.pub-key, final-pub)
    d
  } else {
    (:)
  }

  let post-bank = if node.local-post-reqs.len() > 0 {
    _build-post-bank(node.local-post-reqs, all-frames, final-prec, node.kind, final-pub, (:))
  } else {
    none
  }

  let out-prec = final-prec
  if final-pub != none and node.kind != none and node.emit-post {
    out-prec.push((kind: node.kind, id: node.id, pub-key: node.pub-key, signal: final-pub))
  }

  let st = if node.draws {
    metadata((
      ctx: final-self,
      down: final-down,
      public: final-pub,
      view: final-view,
      children: final-cstates,
      post-bank: post-bank,
    ))
  } else {
    none
  }

  (my-frames, my-pubs, st, out-prec)
}

// ----------------------------------------------------------------------------
// PHASE 2: DATA-DRIVEN CONSTRUCT WITH SLICED `post-env` (O(1) HITS!)
// ----------------------------------------------------------------------------

#let _eval-post-op(op, post-env, node-id) = {
  if op.op == "compute" {
    let vals = ()
    for s in op.sources { vals.push(_eval-post-op(s, post-env, node-id)) }
    return (op.fn)(..vals)
  }
  let val = post-env.at(op.key, default: op.at("default", default: none))
  if op.op != "scan" { return val }
  if val == none { return op.init }
  let r = op.read
  if r == "final" { return val.final }
  if r == "min"   { return val.min }
  if r == "all"   { return val.steps.map(s => s.after) }
  for s in val.steps {
    if s.id != none and s.id == node-id {
      return if r == "before" { s.before } else { s.after }
    }
  }
  val.init
}

#let _apply-post(po, ctx, post-env, pub) = {
  if po.ops.len() == 0 { return ctx }
  let out = ctx
  let nid = if type(pub) == dictionary { pub.at("id", default: none) } else { none }
  for op in po.ops {
    out.insert(op.into, _eval-post-op(op, post-env, nid))
  }
  out
}

#let _render-draw-only(dnode, env, post-env, render-container-fn, construct-box-fn) = {
  let sliced = if dnode.watch == none or env.len() == 0 { (:) } else { _slice-env(dnode.watch, env) }
  let self-ctx = _build-self-ctx(dnode.self-ops, sliced, (:), (:), none)
  if dnode.post.ops.len() > 0 { self-ctx = _apply-post(dnode.post, self-ctx, post-env, none) }
  let child-env = if dnode.put-ops.len() == 0 {
    if dnode.inherit-below { sliced } else { (:) }
  } else {
    let out = if dnode.inherit-below { sliced } else { (:) }
    for op in dnode.put-ops {
      if op.op == "drop" { let _ = out.remove(op.key, default: none) }
      else { out.insert(op.key, _eval-source(op.value, sliced, (:), (:), none)) }
    }
    out
  }
  let b = dnode.body
  let b-post = if post-env.len() == 0 or b.post-keys.len() == 0 { (:) } else { _slice-keys(b.post-keys, post-env) }
  let body = if b.type == "inert" {
    b.content
  } else if b.type == "motif-draw" {
    let inner = _render-draw-only(b, child-env, b-post, render-container-fn, construct-box-fn)
    if b.wraps != none {
      for wd in b.wraps {
        inner = if wd.body { (wd.func)(..wd.pos, ..wd.args, inner) } else { (wd.func)(..wd.args, inner, ..wd.pos) }
      }
    }
    inner
  } else {
    render-container-fn(b, none, 0, child-env, b-post, construct-box-fn)
  }
  if dnode.draw == none { return body }
  tracker.eval-draw(dnode.draw, self-ctx, none, none, body)
}

#let _render-container(cnode, cstates, base, down-env, post-env, construct-box-fn) = {
  let idx = base
  let is-seq = cnode.type == "seq"
  let segs = cnode.segs
  let pe-nonempty = post-env.len() > 0
  let out = if is-seq {
    let parts = ()
    let i = 0
    for ch in cnode.children {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
      let t = ch.type
      let c-post = if not pe-nonempty or ch.post-keys.len() == 0 { (:) } else { _slice-keys(ch.post-keys, post-env) }
      let o = if t == "motif-leaf" {
        let cs = cstates.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          let ctx = if ch.post.ops.len() == 0 { cs.ctx } else { _apply-post(ch.post, cs.ctx, c-post, cs.public) }
          tracker.eval-draw(ch.draw, ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box-fn(ch.box, cstates.at(idx), c-post)
        idx += 1
        r
      } else if t == "motif-draw" {
        _render-draw-only(ch, down-env, c-post, _render-container, construct-box-fn)
      } else if t == "seq" or t == "func" {
        let r = _render-container(ch, cstates, idx, down-env, c-post, construct-box-fn)
        idx += ch.n-draw
        r
      } else {
        ch.content
      }
      if t != "seq" and t != "func" and ch.wraps != none {
        for wd in ch.wraps {
          o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
        }
      }
      if o != none { parts.push(o) }
      i += 1
    }
    let tail = segs.at(i)
    if tail != none { parts.push(tail) }
    if parts.len() == 0 { none } else if parts.len() == 1 { parts.first() } else { parts.join() }
  } else {
    let items = ()
    let i = 0
    for ch in cnode.children {
      items += segs.at(i)
      let t = ch.type
      let c-post = if not pe-nonempty or ch.post-keys.len() == 0 { (:) } else { _slice-keys(ch.post-keys, post-env) }
      let o = if t == "motif-leaf" {
        let cs = cstates.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          let ctx = if ch.post.ops.len() == 0 { cs.ctx } else { _apply-post(ch.post, cs.ctx, c-post, cs.public) }
          tracker.eval-draw(ch.draw, ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box-fn(ch.box, cstates.at(idx), c-post)
        idx += 1
        r
      } else if t == "motif-draw" {
        _render-draw-only(ch, down-env, c-post, _render-container, construct-box-fn)
      } else if t == "seq" or t == "func" {
        let r = _render-container(ch, cstates, idx, down-env, c-post, construct-box-fn)
        idx += ch.n-draw
        r
      } else {
        ch.content
      }
      if t != "seq" and t != "func" and ch.wraps != none {
        for wd in ch.wraps {
          o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
        }
      }
      items.push(o)
      i += 1
    }
    items += segs.at(i)
    (cnode.func)(..cnode.args, ..items)
  }

  if cnode.wraps != none {
    for wd in cnode.wraps {
      out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
    }
  }
  out
}

#let construct-box(boxed-skel, boxed-state, post-env) = {
  let sk = boxed-skel.value
  let st = boxed-state.value
  let pe-nonempty = post-env.len() > 0

  if sk.chunk {
    let parts = ()
    let segs = sk.segs
    let idx = 0
    let i = 0
    for ch in sk.children {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
      let t = ch.type
      let c-post = if not pe-nonempty or ch.post-keys.len() == 0 { (:) } else { _slice-keys(ch.post-keys, post-env) }
      let o = if t == "motif-leaf" {
        let cs = st.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          let ctx = if ch.post.ops.len() == 0 { cs.ctx } else { _apply-post(ch.post, cs.ctx, c-post, cs.public) }
          tracker.eval-draw(ch.draw, ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box(ch.box, st.at(idx), c-post)
        idx += 1
        r
      } else {
        ch.content
      }
      if t != "seq" and t != "func" and ch.wraps != none {
        for wd in ch.wraps {
          o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
        }
      }
      if o != none { parts.push(o) }
      i += 1
    }
    let tail = segs.at(i)
    if tail != none { parts.push(tail) }
    return if parts.len() == 0 { none } else if parts.len() == 1 { parts.first() } else { parts.join() }
  }

  let child-post = if sk.has-local-post and st.post-bank != none {
    if not pe-nonempty { st.post-bank } else { post-env + st.post-bank }
  } else {
    post-env
  }

  let b = sk.body
  let children-states = st.children
  let down-env = st.down
  let b-post = if child-post.len() == 0 or b.post-keys.len() == 0 { (:) } else { _slice-keys(b.post-keys, child-post) }

  let body = if b.type == "inert" {
    b.content
  } else if b.type == "motif-leaf" {
    let cs = children-states.at(0)
    let o = if b.draw == none { b.body-content } else {
      let ctx = if b.post.ops.len() == 0 { cs.ctx } else { _apply-post(b.post, cs.ctx, b-post, cs.public) }
      tracker.eval-draw(b.draw, ctx, cs.public, cs.view, b.body-content)
    }
    if b.wraps != none {
      for wd in b.wraps {
        o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
      }
    }
    o
  } else if b.type == "motif-box" or b.type == "skel-chunk" {
    let o = construct-box(b.box, children-states.at(0), b-post)
    if b.wraps != none {
      for wd in b.wraps {
        o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
      }
    }
    o
  } else if b.type == "motif-draw" {
    let o = _render-draw-only(b, down-env, b-post, _render-container, construct-box)
    if b.wraps != none {
      for wd in b.wraps {
        o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
      }
    }
    o
  } else {
    _render-container(b, children-states, 0, down-env, b-post, construct-box)
  }

  if sk.draw == none { return body }
  let draw-ctx = if sk.post.ops.len() == 0 { st.ctx } else { _apply-post(sk.post, st.ctx, child-post, st.public) }
  tracker.eval-draw(sk.draw, draw-ctx, st.public, st.view, body)
}

#let construct-root(skel, root-states, final-env, root-post) = {
  let t = skel.type
  if t == "inert" { return skel.content }
  let r-post = if root-post.len() == 0 or skel.post-keys.len() == 0 { (:) } else { _slice-keys(skel.post-keys, root-post) }
  let out = if t == "motif-leaf" {
    let cs = root-states.at(0)
    if skel.draw == none { skel.body-content } else {
      let ctx = if skel.post.ops.len() == 0 { cs.ctx } else { _apply-post(skel.post, cs.ctx, r-post, cs.public) }
      tracker.eval-draw(skel.draw, ctx, cs.public, cs.view, skel.body-content)
    }
  } else if t == "motif-box" or t == "skel-chunk" {
    construct-box(skel.box, root-states.at(0), r-post)
  } else if t == "motif-draw" {
    _render-draw-only(skel, final-env, r-post, _render-container, construct-box)
  } else {
    return _render-container(skel, root-states, 0, final-env, r-post, construct-box)
  }
  if skel.wraps != none {
    for wd in skel.wraps {
      out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
    }
  }
  out
}

#let eval-root(induced, env, max-local, prev) = {
  let frames = ()
  let states = ()
  let all-prec = ()
  let has-prev = prev != none
  let next-envs = if has-prev { prev.envs } else { () }
  let next-fr = if has-prev { prev.frames } else { () }
  let next-sts = if has-prev { prev.sts } else { () }
  let next-pr = if has-prev { prev.prec } else { () }
  let env-nonempty = env.len() > 0
  let ci = 0

  for c in induced {
    let c-env = if c.watch == none or not env-nonempty { (:) } else { _slice-env(c.watch, env) }
    let cf = ()
    let cst = none
    let cpr = ()

    if has-prev and c-env == next-envs.at(ci) {
      cf = next-fr.at(ci)
      cst = next-sts.at(ci)
      cpr = next-pr.at(ci)
    } else if c.leaf {
      let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, (:), (:), none) }
      let res = tracker.eval-measure(c.measure, leaf-ctx, ())
      let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1, default: none)) }
      if pub != none {
        let fr = (kind: c.kind, id: c.id, pub-key: c.pub-key, signal: pub)
        cf = (fr,)
        cpr = (fr,)
      }
      cst = if c.draws { (ctx: leaf-ctx, public: pub, view: view) } else { none }
      if has-prev {
        next-envs.at(ci) = c-env; next-fr.at(ci) = cf; next-sts.at(ci) = cst; next-pr.at(ci) = cpr
      } else {
        next-envs.push(c-env); next-fr.push(cf); next-sts.push(cst); next-pr.push(cpr)
      }
    } else {
      let (f, _, st, pr) = eval-box(c.box, c-env, (:), max-local)
      cf = f
      cst = st
      cpr = pr
      if has-prev {
        next-envs.at(ci) = c-env; next-fr.at(ci) = cf; next-sts.at(ci) = cst; next-pr.at(ci) = cpr
      } else {
        next-envs.push(c-env); next-fr.push(cf); next-sts.push(cst); next-pr.push(cpr)
      }
    }

    frames += cf
    if cpr.len() > 0 { all-prec += cpr }
    if c.draws { states.push(cst) }
    ci += 1
  }

  (frames, states, all-prec, (envs: next-envs, frames: next-fr, sts: next-sts, prec: next-pr))
}

#let run-pre-root(induced) = {
  let out = ()
  let counters = (:)
  let seen-ch = (:)
  for e in induced {
    let (ne, c2, s2) = _run-pre-entry(e, (:), counters, seen-ch)
    out.push(ne)
    counters = c2
    seen-ch = s2
  }
  (out, seen-ch)
}
