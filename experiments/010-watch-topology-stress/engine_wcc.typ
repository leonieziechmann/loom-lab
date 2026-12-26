// ==============================================================================
//  Exp 010 · Comemo-First WCC-Merkle Reordering Engine (`wcc` vs. `fixpoint`)
// ==============================================================================
// Built strictly around Typst's `comemo` (LEARNINGS.md Befunde 1-17):
//   - ZERO global `nodes` array, ZERO global `nid`!
//   - Every motif/chunk/WCC is a self-contained, position-independent `metadata(...)` box.
//   - `mode == "fixpoint"`: B=8 Merkle-Chunks with chunk-sliced Jacobi link propagation
//     (fair Comemo-First Loom v2 equivalent!).
//   - `mode == "wcc"`:
//       1. Windowed-8 B=8 Merkle-Chunks for unlinked siblings (no index shift when links change!)
//       2. Weakly Connected Components (WCC) partitioning of linked siblings
//       3. Isolated Kahn topological sort per WCC (`_kahn-wcc`) -> 1-Pass evaluation!
//       4. Local cycle fallback isolated strictly to the cyclic WCC (other WCCs = 100% O(1) hit!)

#import "tracker_v3.typ" as trk

#let _B = 8

#let motif(
  key: <loom-wcc>,
  kind: none,
  id: none,
  links: (),
  scope-fn: none,
  agg-kind: none,
  measure: none,
  draw: none,
  body,
) = [
  #metadata((
    __wcc: true,
    kind: kind,
    id: id,
    links: links,
    scope-fn: scope-fn,
    agg-kind: agg-kind,
    measure: measure,
    draw: draw,
    body: body,
  ))#key
]

// ------------------------------------------------------------------------------
// PHASE 0: POSITION-INDEPENDENT, COMEMO-MEMOIZED PREPROCESSING + WCC PLANNER
// ------------------------------------------------------------------------------

#let _slice-dict(d, keys) = {
  if keys.len() == 0 or d.len() == 0 { return (:) }
  let out = (:)
  for k in keys {
    if k in d { out.insert(k, d.at(k)) }
  }
  out
}

#let _resolve-node-links(link-specs, pubs) = {
  if link-specs.len() == 0 { return (:) }
  let out = (:)
  for lk in link-specs {
    if lk.op == "link" {
      let tk = lk.kind + ":" + str(lk.target)
      let got = pubs.at(tk, default: none)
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
        let got = pubs.at(tk, default: none)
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

#let _needed-keys-of-specs(link-specs) = {
  let ks = ()
  for lk in link-specs {
    let ts = if lk.op == "link" { if lk.target == none { () } else { (lk.target,) } } else { lk.targets }
    for t in ts {
      let tk = lk.kind + ":" + str(t)
      if tk not in ks { ks.push(tk) }
    }
  }
  ks
}

/// Packs an array of boxed items into a balanced B=8 Merkle tree of `chunk` boxes.
/// Each chunk aggregates `needed` link keys of its subtree for O(1) sliced cache hits!
#let _chunk8(items) = {
  if items.len() <= _B {
    let needed = ()
    for b in items {
      for k in b.value.needed { if k not in needed { needed.push(k) } }
    }
    return metadata((tag: "chunk", kids: items, needed: needed))
  }
  let groups = ()
  let i = 0
  while i < items.len() {
    let end = calc.min(i + _B, items.len())
    let sl = items.slice(i, end)
    let needed = ()
    for b in sl {
      for k in b.value.needed { if k not in needed { needed.push(k) } }
    }
    groups.push(metadata((tag: "chunk", kids: sl, needed: needed)))
    i = end
  }
  _chunk8(groups)
}

/// Isolated Kahn topological sort on a single Weakly Connected Component (for `--timings`).
#let _kahn-wcc(wcc-boxes) = {
  let k = wcc-boxes.len()
  let key-to-idx = (:)
  for i in range(k) {
    let v = wcc-boxes.at(i).value
    if v.pub-key != none { key-to-idx.insert(v.pub-key, i) }
  }

  let in-deg = range(k).map(_ => 0)
  let adj = range(k).map(_ => ())
  for i in range(k) {
    let v = wcc-boxes.at(i).value
    let seen-d = (:)
    for tk in v.needed {
      let d = key-to-idx.at(tk, default: none)
      if d != none and d != i and str(d) not in seen-d {
        seen-d.insert(str(d), true)
        in-deg.at(i) += 1
        adj.at(d).push(i)
      }
    }
  }

  let queue = ()
  for i in range(k) {
    if in-deg.at(i) == 0 { queue.push(i) }
  }

  let order = ()
  let q-idx = 0
  while q-idx < queue.len() {
    let u = queue.at(q-idx)
    q-idx += 1
    order.push(u)
    for nxt in adj.at(u) {
      in-deg.at(nxt) -= 1
      if in-deg.at(nxt) == 0 { queue.push(nxt) }
    }
  }

  let cyclic = order.len() < k
  if cyclic {
    for i in range(k) { if i not in order { order.push(i) } }
  }

  let ordered-boxes = order.map(idx => wcc-boxes.at(idx))
  metadata((
    tag: "wcc",
    nodes: ordered-boxes,
    cyclic: cyclic,
    needed: (), // WCC is self-contained w.r.t. sibling links!
  ))
}

/// Builds container execution plan from child boxes (`mode`: `"fixpoint"` | `"wcc"`).
#let _plan-children(child-boxes, mode) = {
  let n = child-boxes.len()
  if n == 0 { return none }

  // Fast check: does ANY child declare sibling links?
  let any-link = false
  for b in child-boxes {
    if b.value.needed.len() > 0 { any-link = true; break }
  }

  // Zero-link fast-path: pure B=8 Merkle-Chunking!
  if not any-link {
    return (kind: "tree", root: _chunk8(child-boxes), has-links: false, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
  }

  // Map sibling pub-key -> local child index
  let key-to-idx = (:)
  for i in range(n) {
    let pk = child-boxes.at(i).value.pub-key
    if pk != none { key-to-idx.insert(pk, i) }
  }

  // Check if any declared link actually targets a sibling in this container
  let has-sib-link = false
  for i in range(n) {
    for tk in child-boxes.at(i).value.needed {
      let tid = key-to-idx.at(tk, default: none)
      if tid != none and tid != i { has-sib-link = true; break }
    }
    if has-sib-link { break }
  }
  if not has-sib-link {
    return (kind: "tree", root: _chunk8(child-boxes), has-links: false, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
  }

  // Mode A: Comemo-First B=8 Merkle Fixpoint (no reordering!)
  if mode == "fixpoint" {
    return (kind: "fp", root: _chunk8(child-boxes), has-links: true, wcc-count: 0, max-wcc: 0, cyclic-wccs: 0)
  }

  // Mode C: Comemo-First WCC-Merkle Reordering!
  // 1. Build undirected adjacency to partition into unlinked pool + WCCs
  let uadj = range(n).map(_ => ())
  let is-linked = range(n).map(_ => false)
  for i in range(n) {
    for tk in child-boxes.at(i).value.needed {
      let d = key-to-idx.at(tk, default: none)
      if d != none and d != i {
        is-linked.at(i) = true
        is-linked.at(d) = true
        uadj.at(i).push(d)
        uadj.at(d).push(i)
      }
    }
  }

  // 2. Windowed-8 B=8 chunks for unlinked siblings (prevents shift cascades when adding/removing links!)
  let unlinked-win-chunks = ()
  let i = 0
  while i < n {
    let end = calc.min(i + _B, n)
    let win = ()
    for j in range(i, end) {
      if not is-linked.at(j) { win.push(child-boxes.at(j)) }
    }
    if win.len() > 0 {
      unlinked-win-chunks.push(metadata((tag: "chunk", kids: win, needed: ())))
    }
    i = end
  }
  let unlinked-tree = if unlinked-win-chunks.len() == 0 {
    none
  } else if unlinked-win-chunks.len() == 1 {
    unlinked-win-chunks.at(0)
  } else {
    _chunk8(unlinked-win-chunks)
  }

  // 3. Connected Components (BFS) -> isolated Kahn sort per WCC -> B=8 tree of WCC boxes!
  let visited = range(n).map(_ => false)
  let wcc-boxes = ()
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
    // Canonical document order inside component before Kahn -> deterministic hash!
    let sorted-comp = comp.sorted()
    if sorted-comp.len() > max-wcc { max-wcc = sorted-comp.len() }
    let wb = _kahn-wcc(sorted-comp.map(idx => child-boxes.at(idx)))
    if wb.value.cyclic { cyclic-wccs += 1 }
    wcc-boxes.push(wb)
  }
  let wcc-tree = if wcc-boxes.len() == 0 { none } else { _chunk8(wcc-boxes) }

  // Record document order pub-keys so `measure` always sees deterministic original doc order!
  let doc-keys = child-boxes.map(b => b.value.pub-key)

  (
    kind: "wcc",
    unlinked: unlinked-tree,
    wccs: wcc-tree,
    doc-keys: doc-keys,
    has-links: true,
    wcc-count: wcc-boxes.len(),
    max-wcc: max-wcc,
    cyclic-wccs: cyclic-wccs,
  )
}

/// Bottom-up, position-independent `comemo`-memoized AST preprocessor!
#let _prep(node, key, mode) = {
  if type(node) != content { return () }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == key {
    let v = node.value
    if type(v) == dictionary and v.at("__wcc", default: false) {
      let kids = _prep(v.body, key, mode)
      let plan = _plan-children(kids, mode)
      let pk = if v.kind != none and v.id != none { v.kind + ":" + str(v.id) } else { none }
      let needed = _needed-keys-of-specs(v.links)
      return (metadata((
        tag: "node",
        kind: v.kind,
        id: v.id,
        pub-key: pk,
        links: v.links,
        needed: needed,
        scope-fn: v.scope-fn,
        agg-kind: v.agg-kind,
        measure: v.measure,
        draw: v.draw,
        plan: plan,
      )),)
    }
  }
  if node.has("children") {
    let out = ()
    for c in node.children {
      let k = _prep(c, key, mode)
      if k.len() > 0 { out += k }
    }
    return out
  }
  if node.has("body")  { return _prep(node.body, key, mode) }
  if node.has("child") { return _prep(node.child, key, mode) }
  ()
}

// ------------------------------------------------------------------------------
// PHASE 1: COMEMO-FIRST EVALUATION (`_eval-box`: Pure O(1) HashLock Subtree Caching!)
// ------------------------------------------------------------------------------

/// Evaluates a `node`, `chunk`, or `wcc` box.
/// ALL parameters are either `metadata(...)` boxes (O(1) HashLock) or tiny sliced dicts!
/// Returns `(frames, pubs-by-key, view, stats)`.
#let _eval-box(box, env, link-slice, max-local) = {
  let b = box.value

  // --- CASE 1: B=8 Merkle-Chunk (both tree & fixpoint & unlinked & WCC-groups!) ---
  if b.tag == "chunk" {
    let all-frames = ()
    let all-pubs = (:)
    let total-m = 0
    let total-r = 0
    for kid in b.kids {
      let kv = kid.value
      let k-slice = if kv.tag == "node" {
        _resolve-node-links(kv.links, link-slice)
      } else if kv.tag == "chunk" {
        _slice-dict(link-slice, kv.needed)
      } else {
        (:) // `wcc` is self-contained!
      }
      let (kf, kp, _, km, kr) = _eval-box(kid, env, k-slice, max-local)
      all-frames += kf
      all-pubs += kp
      total-m += km
      total-r += kr
    }
    return (all-frames, all-pubs, none, total-m, total-r)
  }

  // --- CASE 2: Weakly Connected Component (1-Pass Topological OR isolated Cycle Fallback!) ---
  if b.tag == "wcc" {
    let max-r = if b.cyclic { max-local } else { 1 }
    let prev-pubs = (:)
    let final-frames = ()
    let final-pubs = (:)
    let total-m = 0
    let total-r = 0

    for r in range(max-r) {
      total-r += 1
      let cur-pubs = (:)
      let cur-frames = ()
      for nb in b.nodes {
        let nv = nb.value
        let c-links = if not b.cyclic {
          _resolve-node-links(nv.links, cur-pubs)
        } else {
          _resolve-node-links(nv.links, prev-pubs)
        }
        let (nf, np, _, nm, nr) = _eval-box(nb, env, c-links, max-local)
        cur-frames += nf
        cur-pubs += np
        total-m += nm
        total-r += nr
      }
      final-frames = cur-frames
      final-pubs = cur-pubs
      if not b.cyclic or (r > 0 and cur-pubs == prev-pubs) { break }
      prev-pubs = cur-pubs
    }
    return (final-frames, final-pubs, none, total-m, total-r)
  }

  // --- CASE 3: Motif Node ---
  let (self-ctx, child-env) = if b.scope-fn == none {
    (env + link-slice, env)
  } else {
    (b.scope-fn)(env, link-slice)
  }

  let all-frames = ()
  let total-m = 0
  let total-r = 0

  if b.plan != none {
    if b.plan.kind == "tree" {
      let (cf, _, _, cm, cr) = _eval-box(b.plan.root, child-env, (:), max-local)
      all-frames = cf
      total-m += cm
      total-r += cr
    } else if b.plan.kind == "fp" {
      // Comemo-First B=8 Merkle Jacobi Fixpoint!
      let prev-pubs = (:)
      for r in range(max-local) {
        total-r += 1
        let root-slice = _slice-dict(prev-pubs, b.plan.root.value.needed)
        let (cf, cp, _, cm, cr) = _eval-box(b.plan.root, child-env, root-slice, max-local)
        all-frames = cf
        total-m += cm
        total-r += cr
        if r > 0 and cp == prev-pubs { break }
        prev-pubs = cp
      }
    } else if b.plan.kind == "wcc" {
      // 1-Pass WCC-Merkle Evaluation: unlinked B=8 tree + WCC B=8 tree!
      total-r += 1
      let frames-by-key = (:)
      let extra-frames = ()
      if b.plan.unlinked != none {
        let (uf, _, _, um, ur) = _eval-box(b.plan.unlinked, child-env, (:), max-local)
        total-m += um
        total-r += ur
        for fr in uf {
          if fr.pub-key != none { frames-by-key.insert(fr.pub-key, fr) } else { extra-frames.push(fr) }
        }
      }
      if b.plan.wccs != none {
        let (wf, _, _, wm, wr) = _eval-box(b.plan.wccs, child-env, (:), max-local)
        total-m += wm
        total-r += wr
        for fr in wf {
          if fr.pub-key != none { frames-by-key.insert(fr.pub-key, fr) } else { extra-frames.push(fr) }
        }
      }
      // Deterministic original document order for `measure`!
      for dk in b.plan.doc-keys {
        if dk != none and dk in frames-by-key {
          all-frames.push(frames-by-key.at(dk))
        }
      }
      all-frames += extra-frames
    }
  }

  let kids-input = if b.agg-kind == none {
    all-frames
  } else {
    all-frames.filter(fr => fr.kind == b.agg-kind).map(fr => fr.signal)
  }

  let pub = none
  let view = none
  if b.measure != none {
    total-m += 1
    let res = trk.eval-measure(b.measure, self-ctx, kids-input)
    if res != none {
      pub = res.at(0)
      view = res.at(1, default: none)
    }
  }

  let my-frames = if b.measure == none {
    all-frames
  } else if pub == none {
    ()
  } else {
    ((kind: b.kind, id: b.id, pub-key: b.pub-key, signal: pub),)
  }
  let my-pubs = if b.pub-key != none and pub != none {
    let d = (:)
    d.insert(b.pub-key, pub)
    d
  } else {
    (:)
  }

  (my-frames, my-pubs, view, total-m, total-r)
}

#let weave(
  key: <loom-wcc>,
  mode: "wcc",
  inputs: (:),
  max-local: 32,
  doc,
) = {
  let root-boxes = _prep(doc, key, mode)
  assert(root-boxes.len() == 1, message: "Expected 1 root motif, got " + str(root-boxes.len()))
  let rb = root-boxes.at(0)
  let (frames, _, view, total-m, total-r) = _eval-box(rb, inputs, (:), max-local)

  let plan = rb.value.plan
  let stats = (
    mode: mode,
    logical-measures: total-m,
    container-rounds: total-r,
    wcc-count: if plan != none { plan.wcc-count } else { 0 },
    max-wcc: if plan != none { plan.max-wcc } else { 0 },
    cyclic-wccs: if plan != none { plan.cyclic-wccs } else { 0 },
  )

  [
    #if rb.value.draw != none { trk.eval-draw(rb.value.draw, inputs, frames.first(default: (:)).at("signal", default: none), view, none) }
    #metadata(stats)<wcc-stats>
  ]
}
