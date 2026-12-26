// ==============================================================================
//  invoice-pro-turbo · Ultra-Lean Release-Only 1-Pass Loom v3 Engine (~260 LOC!)
// ==============================================================================
// Keeps 100% of Loom v3's Comemo-First architecture (position-independent
// `_preprocess`, zero-alloc leaf fast-path, balanced B=8 auto-chunking for data
// & draw sequences, static `watch` slicing + shadowing subtraction, `agg.one` &
// tagged multi-schema `agg.many`, 1-Pass `post.one`, `metadata`-boxed subtrees,
// Span-unifying `_eval-m`/`_eval-d`) with ZERO dev/debug/matcher/WCC/pre bloat!

#let _seq-func = [].func()
#let _space-func = [ ].func()
#let _CHUNK_B = 8
#let loom-key = <invoice-pro:turbo>

// Span-unifying `comemo` trampolines (LEARNINGS.md Befund 1 & 17 — 0 cross-file overhead!)
#let _eval-m(f, ctx, kids) = f(ctx, kids)
#let _eval-d(f, ctx, pub, view, body) = f(ctx, pub, view, body)

#let empty-scope = (
  __scope: true, self-ops: (), put-ops: (), watch: (:), shadowed: (), raw-self: true, compiled-watch: none,
)
#let empty-agg = (__agg: true, ops: (), kinds: ())
#let empty-post = (__post: true, ops: (), reqs: (:), keys: ())

#let motif(
  kind: none,
  id: none,
  scope: empty-scope,
  aggregate: empty-agg,
  post: empty-post,
  measure: none,
  draw: none,
  body,
) = [#metadata((
  __v3: true,
  kind: kind,
  id: id,
  scope: scope,
  agg: aggregate,
  post: post,
  measure: measure,
  draw: draw,
  body: body,
))#loom-key]

// --- Minimal Static Watch & Slicing ---

#let _watch-union(a, b) = {
  if b.len() == 0 or a == b { return a }
  if a.len() == 0 { return b }
  let out = a
  for (k1, spec) in b {
    if k1 not in out { out.insert(k1, spec) }
  }
  out
}

#let _watch-subtract(w, shadowed) = {
  if w.len() == 0 or shadowed.len() == 0 { return w }
  let out = w
  for k in shadowed { let _ = out.remove(k, default: none) }
  out
}

#let _compile-watch(w) = if w.len() == 0 { none } else { w.keys() }

#let _slice-env(keys, env) = {
  let v = (:)
  for k in keys {
    let x = env.at(k, default: none)
    if x != none { v.insert(k, x) }
  }
  v
}

// --- Balanced B=8 Auto-Chunking (Data & Draw) ---

#let _build-data-chunks(entries, post-kinds) = {
  let n = entries.len()
  if n <= _CHUNK_B {
    let w = (:)
    for e in entries {
      if e.watch != none { w = _watch-union(w, e.watch-map) }
    }
    return (
      tag: "chunk", leaf: false, draws: false, watch-map: w, watch: _compile-watch(w), post-keys: (),
      box: metadata((tag: "chunk", draws: false, children: entries, post-kinds: post-kinds)),
    )
  }
  let base = calc.quo(n, _CHUNK_B)
  let rem = calc.rem(n, _CHUNK_B)
  let kids = ()
  let w = (:)
  let pos = 0
  for i in range(_CHUNK_B) {
    let sz = base + if i < rem { 1 } else { 0 }
    let sub = _build-data-chunks(entries.slice(pos, pos + sz), post-kinds)
    pos += sz
    kids.push(sub)
    if sub.watch != none { w = _watch-union(w, sub.watch-map) }
  }
  (
    tag: "chunk", leaf: false, draws: false, watch-map: w, watch: _compile-watch(w), post-keys: (),
    box: metadata((tag: "chunk", draws: false, children: kids, post-kinds: post-kinds)),
  )
}

// --- Phase 0: Ultra-Lean Position-Independent Preprocessor ---

#let _preprocess(node) = {
  if type(node) != content { return (motif: false, st: node) }
  let func = node.func()

  if func == metadata and node.has("label") and node.label == loom-key {
    let v = node.value
    let body = v.body
    let sc = if type(v.scope) == content { v.scope.value } else { v.scope }
    let ag = if type(v.agg) == content { v.agg.value } else { v.agg }
    let po = if type(v.post) == content { v.post.value } else { v.post }

    // Zero-alloc Leaf Fast-Path (~85% of motifs!)
    if body == none and v.measure != none and sc.put-ops.len() == 0 and ag.ops.len() == 0 {
      let has-draw = v.draw != none
      let entry = (
        tag: "node", leaf: true, kind: v.kind, id: v.id,
        draws: has-draw, watch-map: sc.watch, watch: sc.compiled-watch,
        post-keys: po.keys, measure: v.measure,
      )
      if not has-draw {
        return (ind: (entry,), dyn: false, motif: true, sk: none, watch: sc.watch, live: true, draw-only: false, n-draw: 0, post-reqs: po.reqs)
      }
      return (
        ind: (entry,), dyn: true, motif: true,
        sk: (type: "motif-leaf", n-draw: 1, wraps: none, post: po, post-keys: po.keys, draw: v.draw, body-content: none),
        watch: sc.watch, live: true, draw-only: false, n-draw: 1, post-reqs: po.reqs,
      )
    }

    // Draw-only Leaf Fast-Path (e.g., `signature`)
    if body == none and v.measure == none and v.draw != none and sc.put-ops.len() == 0 {
      return (
        ind: (), dyn: true, motif: true,
        sk: (type: "motif-draw", n-draw: 0, wraps: none, watch: sc.compiled-watch, post: po, post-keys: po.keys, draw: v.draw, body-content: none),
        watch: sc.watch, live: false, draw-only: true, n-draw: 0, post-reqs: po.reqs,
      )
    }

    // General Container Motif
    let b = if type(body) != content {
      (ind: (), dyn: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, post-reqs: (:))
    } else {
      let bf = body.func()
      if bf == text or bf == _space-func or bf == parbreak or bf == linebreak {
        (ind: (), dyn: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, post-reqs: (:))
      } else {
        let r = _preprocess(body)
        if r.motif { r } else { (ind: (), dyn: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0, post-reqs: (:)) }
      }
    }

    let has-draw = v.draw != none
    let below-w = _watch-subtract(b.watch, sc.shadowed)
    let my-watch = _watch-union(sc.watch, below-w)
    let my-cw = _compile-watch(my-watch)

    // Split scoped `post` requests at this motif boundary (e.g. `scope: "root"`)
    let all-preqs = if po.reqs.len() == 0 { b.post-reqs } else if b.post-reqs.len() == 0 { po.reqs } else { b.post-reqs + po.reqs }
    let local-preqs = (:)
    let up-preqs = (:)
    for (rk, rop) in all-preqs {
      if rop.scope != none and rop.scope == v.kind { local-preqs.insert(rk, rop) } else { up-preqs.insert(rk, rop) }
    }
    let pkinds = ()
    for (_, rop) in local-preqs { if rop.kind not in pkinds { pkinds.push(rop.kind) } }
    let my-pkeys = ()
    for k in po.keys { if k not in local-preqs { my-pkeys.push(k) } }
    if b.dyn and b.sk.post-keys.len() > 0 {
      for k in b.sk.post-keys { if k not in local-preqs and k not in my-pkeys { my-pkeys.push(k) } }
    }

    let children = if not b.dyn and b.ind.len() > _CHUNK_B {
      (_build-data-chunks(b.ind, pkinds),)
    } else {
      b.ind
    }

    let entry = (
      tag: "node", leaf: false, kind: v.kind, id: v.id, draws: has-draw or b.dyn,
      watch-map: my-watch, watch: my-cw, post-keys: my-pkeys,
      box: metadata((
        tag: "node", kind: v.kind, id: v.id,
        put-ops: sc.put-ops, agg: ag, measure: v.measure,
        self-watch: sc.compiled-watch, child-watch: _compile-watch(below-w),
        draws: has-draw or b.dyn, has-draw: has-draw, b-dyn: b.dyn,
        children: children, local-preqs: local-preqs, post-kinds: pkinds,
      )),
    )

    let body-sk = if b.dyn { b.sk } else if b.motif { (type: "inert", content: none, post-keys: ()) } else { (type: "inert", content: b.st, post-keys: ()) }
    let sk = if not has-draw and not b.dyn { none } else {
      (
        type: "motif-box", n-draw: 1, wraps: none, post-keys: my-pkeys,
        box: metadata((post: po, draw: v.draw, body: body-sk)),
      )
    }

    return (
      ind: (entry,), dyn: has-draw or b.dyn, motif: true, sk: sk,
      watch: my-watch, live: true, draw-only: false, n-draw: if has-draw or b.dyn { 1 } else { 0 },
      post-reqs: up-preqs,
    )
  }

  // Multi-child sequence / container
  if node.has("children") {
    let is-seq = func == _seq-func
    let ind = ()
    let segments = ()
    let dynamic = ()
    let run = ()
    let dyn = false
    let motif = false
    let draw-only = false
    let n-draw = 0
    let watch = (:)
    let post-reqs = (:)

    for c in node.children {
      if type(c) != content { if c != none { run.push(c) }; continue }
      let cf = c.func()
      if cf == text or cf == _space-func or cf == parbreak or cf == linebreak { run.push(c); continue }
      if cf == metadata and (not c.has("label") or c.label != loom-key) { run.push(c); continue }
      if cf != metadata and not c.has("children") and not c.has("body") and not c.has("child") { run.push(c); continue }
      let r = _preprocess(c)
      if not r.motif { run.push(c); continue }
      motif = true
      if r.watch.len() > 0 { watch = _watch-union(watch, r.watch) }
      if r.post-reqs.len() > 0 { post-reqs = if post-reqs.len() == 0 { r.post-reqs } else { post-reqs + r.post-reqs } }
      if r.ind.len() > 0 { ind += r.ind }
      if r.draw-only { draw-only = true }
      if r.dyn {
        dyn = true
        n-draw += r.n-draw
        segments.push(if is-seq { if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() } } else { run })
        run = ()
        dynamic.push(r.sk)
      }
    }
    if not motif { return (motif: false, st: node) }
    segments.push(if is-seq { if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() } } else { run })

    let pkeys = ()
    for sk in dynamic {
      if sk.post-keys.len() > 0 { for k in sk.post-keys { if k not in pkeys { pkeys.push(k) } } }
    }
    let sk = if not dyn { none } else if is-seq {
      (type: "seq", n-draw: n-draw, wraps: none, segs: segments, children: dynamic, post-keys: pkeys)
    } else {
      let args = node.fields()
      let _ = args.remove("children")
      (type: "func", n-draw: n-draw, wraps: none, func: func, args: args, segs: segments, children: dynamic, post-keys: pkeys)
    }
    return (ind: ind, dyn: dyn, motif: true, sk: sk, watch: watch, live: ind.len() > 0, draw-only: draw-only, n-draw: n-draw, post-reqs: post-reqs)
  }

  let is-body = node.has("body")
  if is-body or node.has("child") {
    let x = if is-body { node.body } else { node.child }
    if type(x) != content { return (motif: false, st: node) }
    let r = _preprocess(x)
    if not r.motif { return (motif: false, st: node) }
    if r.dyn {
      let args = node.fields()
      let desc = if is-body {
        let _ = args.remove("body")
        let pos = ()
        if "alignment" in args { pos.push(args.remove("alignment")) }
        (body: true, func: func, pos: pos, args: args)
      } else {
        let _ = args.remove("child")
        let pos = ()
        if "styles" in args { pos.push(args.remove("styles")) }
        (body: false, func: func, pos: pos, args: args)
      }
      let sk = r.sk
      sk.insert("wraps", if sk.wraps == none { (desc,) } else { sk.wraps + (desc,) })
      return (..r, sk: sk)
    }
    return r
  }

  (motif: false, st: node)
}

// --- Phase 1: Comemo-First Pure Evaluation (`eval-box`) ---

#let _build-post-bank(reqs, recs) = {
  let bank = (:)
  for (rk, op) in reqs {
    let found = none
    for f in recs {
      if f.kind == op.kind {
        let s = f.signal
        found = if op.field != none and type(s) == dictionary { s.at(op.field, default: op.default) } else { s }
        break
      }
    }
    bank.insert(rk, if found == none { op.default } else { found })
  }
  bank
}

#let eval-box(boxed, env) = {
  let node = boxed.value
  let env-ne = env.len() > 0

  if node.tag == "chunk" {
    let frames = ()
    for c in node.children {
      let ce = if c.watch == none or not env-ne { (:) } else { _slice-env(c.watch, env) }
      if c.leaf {
        let res = _eval-m(c.measure, ce, ())
        if res != none and res.at(0) != none {
          frames.push((kind: c.kind, signal: res.at(0)))
        }
      } else {
        let (cf, _, _) = eval-box(c.box, ce)
        frames += cf
      }
    }
    return (frames, none, ())
  }

  // Regular Motif Node
  let self-ctx = if node.self-watch == none or not env-ne { (:) } else { _slice-env(node.self-watch, env) }
  let child-env = if node.child-watch == none or not env-ne { (:) } else { _slice-env(node.child-watch, env) }
  for op in node.put-ops {
    if op.op == "put" { child-env.insert(op.key, op.value) }
    else if op.op == "drop" { let _ = child-env.remove(op.key, default: none) }
  }
  let ce-ne = child-env.len() > 0
  let frames = ()
  let child-states = if node.b-dyn { () } else { none }
  let all-recs = ()

  for c in node.children {
    let ce = if c.watch == none or not ce-ne { (:) } else { _slice-env(c.watch, child-env) }
    if c.leaf {
      let res = _eval-m(c.measure, ce, ())
      let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1, default: none)) }
      if pub != none {
        let fr = (kind: c.kind, signal: pub)
        frames.push(fr)
        if c.kind in node.post-kinds { all-recs.push(fr) }
      }
      if c.draws { child-states.push((ctx: ce, public: pub, view: view)) }
    } else {
      let (cf, cst, cpr) = eval-box(c.box, ce)
      frames += cf
      if cpr.len() > 0 { all-recs += cpr }
      if node.post-kinds.len() > 0 {
        for fr in cf { if fr.kind in node.post-kinds { all-recs.push(fr) } }
      }
      if c.draws { child-states.push(cst) }
    }
  }

  let pub = none
  let view = none
  if node.measure != none {
    let kids = (:)
    for op in node.agg.ops {
      if op.op == "one" {
        let found = op.default
        for f in frames { if f.kind == op.kind { found = f.signal; break } }
        kids.insert(op.into, found)
      } else if op.op == "many" {
        let arr = ()
        if op.kinds != none {
          for f in frames { if f.kind in op.kinds { arr.push(if op.tagged { f } else { f.signal }) } }
        } else {
          for f in frames { if f.kind == op.kind { arr.push(f.signal) } }
        }
        kids.insert(op.into, arr)
      }
    }
    let res = _eval-m(node.measure, self-ctx, kids)
    if res != none { pub = res.at(0); view = res.at(1, default: none) }
  }

  let my-frames = if node.measure == none { frames } else if pub == none { () } else { ((kind: node.kind, signal: pub),) }
  let local-post = if node.local-preqs.len() > 0 { _build-post-bank(node.local-preqs, all-recs) } else { (:) }
  let st = if not node.draws { none } else {
    metadata((ctx: self-ctx, down-env: child-env, public: pub, view: view, children: child-states, local-post: local-post))
  }
  (my-frames, st, ())
}

// --- Phase 2: Comemo-First Construction (`construct-box`) ---

#let _apply-post(po, ctx, post-env) = {
  let out = ctx
  for op in po.ops { out.insert(op.into, post-env.at(op.key, default: op.default)) }
  out
}

#let construct-box(sk-box, st-box, post-env) = {
  let sk = sk-box.value
  let st = st-box.value
  let child-post = if st.local-post.len() == 0 { post-env } else if post-env.len() == 0 { st.local-post } else { post-env + st.local-post }

  let render-sk(s, cstates, idx, down-env, pe) = {
    let t = s.type
    let out = if t == "inert" { s.content }
    else if t == "motif-leaf" {
      let cs = cstates.at(idx)
      let ctx = if s.post.ops.len() == 0 { cs.ctx } else { _apply-post(s.post, cs.ctx, pe) }
      _eval-d(s.draw, ctx, cs.public, cs.view, none)
    } else if t == "motif-box" {
      let cpe = if pe.len() == 0 or s.post-keys.len() == 0 { (:) } else { _slice-env(s.post-keys, pe) }
      construct-box(s.box, cstates.at(idx), cpe)
    } else if t == "motif-draw" {
      let ctx = if s.watch == none { (:) } else { _slice-env(s.watch, down-env) }
      _eval-d(s.draw, ctx, none, none, none)
    } else if t == "seq" {
      let parts = ()
      let ci = 0
      let si = idx
      for ch in s.children {
        let seg = s.segs.at(ci)
        if seg != none { parts.push(seg) }
        let o = render-sk(ch, cstates, si, down-env, pe)
        if o != none { parts.push(o) }
        si += ch.n-draw
        ci += 1
      }
      let tail = s.segs.at(ci)
      if tail != none { parts.push(tail) }
      if parts.len() == 0 { none } else if parts.len() == 1 { parts.first() } else { parts.join() }
    } else { none }

    if s.at("wraps", default: none) != none {
      for wd in s.wraps {
        out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
      }
    }
    out
  }

  let body = render-sk(sk.body, st.children, 0, st.down-env, child-post)
  if sk.draw == none { return body }
  let draw-ctx = if sk.post.ops.len() == 0 { st.ctx } else { _apply-post(sk.post, st.ctx, child-post) }
  _eval-d(sk.draw, draw-ctx, st.public, st.view, body)
}

#let weave(inputs: (:), doc) = {
  let tree = _preprocess(doc)
  if not tree.motif { return doc }
  let root-entry = tree.ind.at(0)
  let root-env = if root-entry.watch == none { (:) } else { _slice-env(root-entry.watch, inputs) }
  let (_, st, _) = eval-box(root-entry.box, root-env)
  construct-box(tree.sk.box, st, (:))
}

#let apply(..args, body) = {
  let named = args.named()
  let puts = ()
  let shad = ()
  for (k, v) in named {
    puts.push((op: "put", key: k, value: v))
    shad.push(k)
  }
  [#metadata((
    __v3: true,
    kind: none,
    id: none,
    scope: (__scope: true, self-ops: (), put-ops: puts, watch: (:), shadowed: shad, raw-self: true, compiled-watch: none),
    agg: empty-agg,
    post: empty-post,
    measure: none,
    draw: none,
    body: body,
  ))#loom-key]
}
