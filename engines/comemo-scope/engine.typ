// ==============================================================================
//  Loom v2 · Bare-Bones Comemo-First Engine (Cold + Watch Optimized)
// ==============================================================================
// Self-contained 3-phase pipeline (zero legacy branches, zero external deps
// outside `tracker.typ`):
//   Phase 0  preprocess(doc, key):
//            - Position-independent `_preprocess(node, key)` (NO slot-base -> comemo sharing!)
//            - Fast leaf-token filter (`text`/`space`/`parbreak`/`linebreak`)
//            - O(1) fast-path for `scope.build(...)` / `scope.empty`
//            - 100% transparent balanced B=8 auto-chunking of flat sequences (>8 motifs)
//            - Pure data-driven skeleton (ZERO assembler or wrapper closures!)
//   Phase 1  eval-root / eval-box(boxed, env, max-local):
//            - Pure Comemo-First at memoized boundaries (3 pure args)
//            - Inner-loop child skip on unchanged `c-env` inside local mini-fixpoints
//              and outer fixpoint passes (no redundant comemo-hit calls!)
//            - Compact `child-states` (no `none` padding for non-drawing motifs)
//   Phase 2  construct-root / construct-box(boxed-skel, boxed-state):
//            - Inline sequence/func/wrapper assembly (zero closure indirection!)
//            - Boxed skeleton + boxed state -> O(1) comemo hits on unchanged subtrees
//            - Pure draw-only motifs evaluated lazily once here (zero Phase-1 cost!)

#import "../../tracker.typ" as tracker
#import "scope.typ": compile-scope, empty as _empty-scope

#let _seq-func = [].func()
#let _space-func = [ ].func()
#let _CHUNK_FANOUT = 8

/// O(1) memoized equality on `metadata(...)` boxes (direct `==` is O(N) in Typst).
#let eq-box(a, b) = a == b

#let _flatten-signals(items) = {
  let out = ()
  for x in items {
    if type(x) == array { out += x } else { out.push(x) }
  }
  out
}

// ----------------------------------------------------------------------------
// STATIC WATCH ALGEBRA (Phase 0 — always concrete, never `auto`)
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
    if spec == true {
      arr.push((k1, none))
    } else {
      arr.push((k1, spec.keys()))
    }
  }
  arr
}

// ----------------------------------------------------------------------------
// TRANSPARENT BALANCED B=8 AUTO-CHUNKING (Phase 0 — data-driven, no closures!)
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

#let _build-chunks(items, trailing-seg) = {
  let n = items.len()
  if n <= _CHUNK_FANOUT {
    let ind = ()
    let sks = ()
    let segs = ()
    let w = (:)
    for it in items {
      let (e, ew, sk, seg) = it
      ind.push(e)
      w = _watch-union(w, ew)
      sks.push(sk)
      segs.push(seg)
    }
    segs.push(trailing-seg)
    return (
      ind: (
        (
          chunk: true,
          leaf: false,
          draws: true,
          watch: _compile-watch(w),
          box: metadata((chunk: true, children: ind)),
        ),
      ),
      sk: (
        type: "skel-chunk",
        n-draw: 1,
        wraps: none,
        box: metadata((chunk: true, segs: segs, children: sks)),
      ),
      watch: w,
    )
  }

  let ranges = _partition-indices(n, _CHUNK_FANOUT)
  let child-inds = ()
  let child-sks = ()
  let child-segs = ()
  let w = (:)
  for (ci, (lo, hi)) in ranges.enumerate() {
    let sub-trailing = if ci == ranges.len() - 1 { trailing-seg } else { none }
    let sub = _build-chunks(items.slice(lo, hi), sub-trailing)
    child-inds.push(sub.ind.at(0))
    child-sks.push(sub.sk)
    child-segs.push(none)
    w = _watch-union(w, sub.watch)
  }
  child-segs.push(none)
  return (
    ind: (
      (
        chunk: true,
        leaf: false,
        draws: true,
        watch: _compile-watch(w),
        box: metadata((chunk: true, children: child-inds)),
      ),
    ),
    sk: (
      type: "skel-chunk",
      n-draw: 1,
      wraps: none,
      box: metadata((chunk: true, segs: child-segs, children: child-sks)),
    ),
    watch: w,
  )
}

// ----------------------------------------------------------------------------
// PHASE 0: POSITION-INDEPENDENT LEAF-SKIPPING TRANSDUCER
// ----------------------------------------------------------------------------

#let _preprocess(node, key) = {
  if type(node) != content { return (motif: false, st: node) }
  let func = node.func()

  // 1. MOTIF
  if func == metadata and node.has("label") and node.label == key {
    let value = node.value
    if type(value) == dictionary and value.at("type", default: none) == "component" {
      let managed = value.at("managed", default: false)
      let name = value.at("name", default: none)
      let has-measure = value.measure != none
      let has-draw = value.draw != none
      let raw-sc = value.at("scope", default: _empty-scope)
      let sc = if type(raw-sc) == dictionary and "__scope" in raw-sc {
        raw-sc
      } else if raw-sc == () or raw-sc == none {
        _empty-scope
      } else {
        compile-scope(raw-sc)
      }

      let body = value.body
      let b = if type(body) != content {
        (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0)
      } else {
        let bf = body.func()
        if bf == text or bf == _space-func or bf == parbreak or bf == linebreak {
          (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0)
        } else {
          let r = _preprocess(body, key)
          if r.motif { r } else {
            (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0)
          }
        }
      }

      let delta = has-draw or b.delta
      let live = has-measure or b.live
      let below-unshadowed = if b.watch.len() == 0 { (:) } else { _watch-subtract(b.watch, sc.shadowed) }
      let my-watch = if below-unshadowed.len() == 0 { sc.watch } else { _watch-union(sc.watch, below-unshadowed) }
      let compiled-watch = if below-unshadowed.len() == 0 { sc.compiled-watch } else { _compile-watch(my-watch) }
      let inherit-below = below-unshadowed.len() > 0

      // Case 1a: Pure draw-only motif (no measure, no measuring descendants)
      // Skipped completely during Phase 1; evaluated once lazily in Phase 2!
      if not live {
        if not delta {
          return (ind: (), dyn: false, delta: false, motif: true, st: b.st, sk: none, watch: (:), live: false, draw-only: false, n-draw: 0)
        }
        let body-sk = if not b.dyn { (type: "inert", content: b.st, wraps: none) } else { b.sk }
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
            draw: value.draw,
            body: body-sk,
          ),
          watch: my-watch,
          live: false,
          draw-only: true,
          n-draw: 0,
        )
      }

      // Case 1b: Live motif (has measure OR wraps live measuring descendants)
      let has-children = b.ind.len() > 0
      let is-leaf = has-measure and not has-children and not b.dyn and not sc.uses-store and sc.put-ops.len() == 0

      let entry = if is-leaf {
        (
          chunk: false,
          leaf: true,
          raw-self: sc.raw-self,
          self-ops: if sc.raw-self { () } else { sc.self-ops },
          draws: delta,
          watch: compiled-watch,
          managed: managed,
          name: name,
          measure: value.measure,
        )
      } else {
        let full = (
          chunk: false,
          self-ops: sc.self-ops,
          put-ops: sc.put-ops,
          uses-store: sc.uses-store,
          inherit-below: inherit-below,
          save-down: b.draw-only,
          managed: managed,
          name: name,
          measure: value.measure,
          draws: delta,
          children: b.ind,
        )
        (
          chunk: false,
          leaf: false,
          draws: delta,
          watch: compiled-watch,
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
        )
      }

      let sk-motif = if is-leaf {
        (
          type: "motif-leaf",
          n-draw: 1,
          wraps: none,
          draw: value.draw,
          body-content: b.st,
        )
      } else {
        let body-sk = if not b.dyn { (type: "inert", content: b.st, wraps: none) } else { b.sk }
        (
          type: "motif-box",
          n-draw: 1,
          wraps: none,
          box: metadata((
            chunk: false,
            draw: value.draw,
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
    let n-draw = 0
    let watch = (:)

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
      let r = _preprocess(c, key)
      if not r.motif {
        run.push(c)
        continue
      }
      motif = true
      if r.watch.len() > 0 { watch = _watch-union(watch, r.watch) }
      let n = r.ind.len()
      if n > 0 { ind += r.ind }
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
      return (ind: ind, dyn: false, delta: false, motif: true, st: folded, sk: none, watch: watch, live: live, draw-only: false, n-draw: 0)
    }

    let trailing = if is-seq {
      if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }
    } else { run }

    // 100% transparent balanced B=8 auto-chunking (works at ANY position in the tree!)
    if can-chunk and chunk-items.len() > _CHUNK_FANOUT {
      let ch = _build-chunks(chunk-items, trailing)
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
      )
    }

    segments.push(trailing)
    let sk = if is-seq {
      (type: "seq", n-draw: n-draw, segs: segments, children: dynamic, wraps: none)
    } else {
      let args = node.fields()
      let _ = args.remove("children")
      (type: "func", n-draw: n-draw, func: func, args: args, segs: segments, children: dynamic, wraps: none)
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
    )
  }

  // 3. SINGLE-CHILD WRAPPERS (data-driven wrapper descriptors, ZERO closures!)
  let is-body = node.has("body")
  if is-body or node.has("child") {
    let x = if is-body { node.body } else { node.child }
    if type(x) != content { return (motif: false, st: node) }
    let xf = x.func()
    if xf == text or xf == _space-func or xf == parbreak or xf == linebreak {
      return (motif: false, st: node)
    }
    if xf == metadata {
      if not x.has("label") or x.label != key { return (motif: false, st: node) }
    } else if not x.has("children") and not x.has("body") and not x.has("child") {
      return (motif: false, st: node)
    }
    let r = _preprocess(x, key)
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

#let preprocess(node, key) = {
  let r = _preprocess(node, key)
  if not r.motif {
    return (
      induced: (),
      live: false,
      draw-only: false,
      demand: (:),
      skeleton: (type: "inert", content: node, wraps: none),
    )
  }
  (
    induced: r.ind,
    live: r.live,
    draw-only: r.draw-only,
    demand: r.watch,
    skeleton: if not r.dyn { (type: "inert", content: r.st, wraps: none) } else { r.sk },
  )
}

// ----------------------------------------------------------------------------
// BYTECODE RUNTIME HELPERS
// ----------------------------------------------------------------------------

#let _eval-source(src, env, local-store) = {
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
  if kind == "store" { return if local-store == none { src.default } else { local-store } }
  if kind == "compute" {
    let vals = ()
    for s in src.sources { vals.push(_eval-source(s, env, local-store)) }
    if vals.len() == 1 { return tracker.eval-scope(src.fn, vals.at(0)) }
    return (src.fn)(..vals)
  }
  src
}

#let _build-self-ctx(self-ops, env, local-store) = {
  if self-ops.len() == 0 { return (:) }
  let v = (:)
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
      } else if val != none {
        let k1 = p.at(0)
        let part = v.at(k1, default: (:))
        part.insert(p.at(1), val)
        v.insert(k1, part)
      }
    } else {
      let src = op.value
      let val = if type(src) != dictionary or "__src" not in src {
        src
      } else if src.__src == "store" {
        if local-store == none { src.default } else { local-store }
      } else if src.__src == "from" and src.path.len() == 1 {
        let x = env.at(src.path.at(0), default: none)
        if x == none { src.default } else { x }
      } else {
        _eval-source(src, env, local-store)
      }
      v.insert(op.key, val)
    }
  }
  v
}

// ----------------------------------------------------------------------------
// PHASE 1: PURE COMEMO-FIRST EVALUATION + LOCAL INNER-LOOP SKIPPING
// ----------------------------------------------------------------------------

#let eval-box(boxed, env, max-local) = {
  let node = boxed.value

  // --- CASE A: TRANSPARENT AUTO-CHUNK BOX ---
  if node.chunk {
    let publics = ()
    let nested = false
    let child-states = ()
    for c in node.children {
      let w = c.watch
      let c-env = if w == none {
        (:)
      } else {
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
      if c.leaf {
        let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, none) }
        let res = tracker.eval-measure(c.measure, leaf-ctx, ())
        let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1)) }
        if c.managed { pub = (type: "frame", kind: c.name, signal: pub) }
        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        if c.draws { child-states.push((ctx: leaf-ctx, public: pub, view: view)) }
      } else {
        let (pub, st) = eval-box(c.box, c-env, max-local)
        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        if c.draws { child-states.push(st) }
      }
    }
    return (if nested { _flatten-signals(publics) } else { publics }, metadata(child-states))
  }

  // --- CASE B1: NON-STORE MOTIF BOX (single pass, zero loop-cache allocation) ---
  let has-kids = node.children.len() > 0
  if not node.uses-store {
    let self-ctx = if node.self-ops.len() == 0 { (:) } else { _build-self-ctx(node.self-ops, env, none) }
    let child-env = if not has-kids and not node.save-down {
      (:)
    } else if node.put-ops.len() == 0 {
      if node.inherit-below { env } else { (:) }
    } else {
      let out = if node.inherit-below { env } else { (:) }
      for op in node.put-ops {
        if op.op == "drop" {
          let _ = out.remove(op.key, default: none)
        } else {
          out.insert(op.key, _eval-source(op.value, env, none))
        }
      }
      out
    }

    let publics = ()
    let nested = false
    let child-states = none
    if has-kids {
      child-states = ()
      for c in node.children {
        let w = c.watch
        let c-env = if w == none {
          (:)
        } else {
          let v = (:)
          for entry in w {
            let k1 = entry.at(0)
            let x = child-env.at(k1, default: none)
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
        if c.leaf {
          let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, none) }
          let res = tracker.eval-measure(c.measure, leaf-ctx, ())
          let (pub, view) = if res == none { (none, none) } else { (res.at(0), res.at(1)) }
          if c.managed { pub = (type: "frame", kind: c.name, signal: pub) }
          if pub != none {
            publics.push(pub)
            if type(pub) == array { nested = true }
          }
          if c.draws { child-states.push((ctx: leaf-ctx, public: pub, view: view)) }
        } else {
          let (pub, st) = eval-box(c.box, c-env, max-local)
          if pub != none {
            publics.push(pub)
            if type(pub) == array { nested = true }
          }
          if c.draws { child-states.push(st) }
        }
      }
    }

    let signals = if nested { _flatten-signals(publics) } else { publics }
    let (pub, view) = if node.measure == none {
      (signals, none)
    } else {
      let res = tracker.eval-measure(node.measure, self-ctx, signals)
      if res == none { (none, none) } else { (res.at(0), res.at(1)) }
    }
    if node.managed and node.measure != none {
      pub = (type: "frame", kind: node.name, signal: pub)
    }

    let st = if node.draws {
      metadata((
        ctx: self-ctx,
        down: if node.save-down { child-env } else { none },
        public: pub,
        view: view,
        children: child-states,
      ))
    } else {
      none
    }
    return (pub, st)
  }

  // --- CASE B2: LOCAL MINI-FIXPOINT MOTIF (`uses-store == true`) ---
  // Pure from outside (same 3 comemo args!), skips unchanged children internally!
  let local-store = none
  let final-pub = none
  let final-view = none
  let final-self = (:)
  let final-down = none
  let final-children = none
  let prev-envs = none
  let prev-pubs = none
  let prev-sts = none

  for r in range(max-local) {
    let self-ctx = if node.self-ops.len() == 0 { (:) } else { _build-self-ctx(node.self-ops, env, local-store) }
    let child-env = if not has-kids and not node.save-down {
      (:)
    } else if node.put-ops.len() == 0 {
      if node.inherit-below { env } else { (:) }
    } else {
      let out = if node.inherit-below { env } else { (:) }
      for op in node.put-ops {
        if op.op == "drop" {
          let _ = out.remove(op.key, default: none)
        } else {
          out.insert(op.key, _eval-source(op.value, env, local-store))
        }
      }
      out
    }

    let publics = ()
    let nested = false
    let child-states = none
    if has-kids {
      child-states = ()
      if r == 0 {
        prev-envs = ()
        prev-pubs = ()
        prev-sts = ()
      }
      let ci = 0
      for c in node.children {
        let w = c.watch
        let c-env = if w == none {
          (:)
        } else {
          let v = (:)
          for entry in w {
            let k1 = entry.at(0)
            let x = child-env.at(k1, default: none)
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

        let pub = none
        let st = none
        if r > 0 and c-env == prev-envs.at(ci) {
          // Unchanged child input inside local loop: skip measure/eval-box call completely!
          pub = prev-pubs.at(ci)
          st = prev-sts.at(ci)
        } else if c.leaf {
          let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, none) }
          let res = tracker.eval-measure(c.measure, leaf-ctx, ())
          let (p, vw) = if res == none { (none, none) } else { (res.at(0), res.at(1)) }
          if c.managed { p = (type: "frame", kind: c.name, signal: p) }
          pub = p
          st = if c.draws { (ctx: leaf-ctx, public: p, view: vw) } else { none }
          if r == 0 {
            prev-envs.push(c-env)
            prev-pubs.push(pub)
            prev-sts.push(st)
          } else {
            prev-envs.at(ci) = c-env
            prev-pubs.at(ci) = pub
            prev-sts.at(ci) = st
          }
        } else {
          (pub, st) = eval-box(c.box, c-env, max-local)
          if r == 0 {
            prev-envs.push(c-env)
            prev-pubs.push(pub)
            prev-sts.push(st)
          } else {
            prev-envs.at(ci) = c-env
            prev-pubs.at(ci) = pub
            prev-sts.at(ci) = st
          }
        }

        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        if c.draws { child-states.push(st) }
        ci += 1
      }
    }

    let signals = if nested { _flatten-signals(publics) } else { publics }
    let (pub, view, next-store) = if node.measure == none {
      (signals, none, none)
    } else {
      let res = tracker.eval-measure(node.measure, self-ctx, signals)
      if res == none { (none, none, none) } else { (res.at(0), res.at(1), res.at(2, default: none)) }
    }
    if node.managed and node.measure != none {
      pub = (type: "frame", kind: node.name, signal: pub)
    }

    final-pub = pub
    final-view = view
    final-self = self-ctx
    if node.save-down { final-down = child-env }
    final-children = child-states

    if next-store == local-store { break }
    local-store = next-store
  }

  let st = if node.draws {
    metadata((
      ctx: final-self,
      down: final-down,
      public: final-pub,
      view: final-view,
      children: final-children,
    ))
  } else {
    none
  }
  (final-pub, st)
}

/// Evaluates root level with optional inner-loop skip against `prev` from the
/// prior outer pass (preserves 100% comemo purity on every child `eval-box`).
#let eval-root(induced, env, max-local, prev) = {
  let publics = ()
  let nested = false
  let states = ()
  let has-prev = prev != none
  let next-envs = if has-prev { prev.envs } else { () }
  let next-pubs = if has-prev { prev.pubs } else { () }
  let next-sts = if has-prev { prev.sts } else { () }
  let ci = 0

  for c in induced {
    let w = c.watch
    let c-env = if w == none {
      (:)
    } else {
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

    let pub = none
    let st = none
    if has-prev and c-env == next-envs.at(ci) {
      pub = next-pubs.at(ci)
      st = next-sts.at(ci)
    } else if c.leaf {
      let leaf-ctx = if c.raw-self { c-env } else { _build-self-ctx(c.self-ops, c-env, none) }
      let res = tracker.eval-measure(c.measure, leaf-ctx, ())
      let (p, vw) = if res == none { (none, none) } else { (res.at(0), res.at(1)) }
      if c.managed { p = (type: "frame", kind: c.name, signal: p) }
      pub = p
      st = if c.draws { (ctx: leaf-ctx, public: p, view: vw) } else { none }
      if has-prev {
        next-envs.at(ci) = c-env
        next-pubs.at(ci) = pub
        next-sts.at(ci) = st
      } else {
        next-envs.push(c-env)
        next-pubs.push(pub)
        next-sts.push(st)
      }
    } else {
      (pub, st) = eval-box(c.box, c-env, max-local)
      if has-prev {
        next-envs.at(ci) = c-env
        next-pubs.at(ci) = pub
        next-sts.at(ci) = st
      } else {
        next-envs.push(c-env)
        next-pubs.push(pub)
        next-sts.push(st)
      }
    }

    if pub != none {
      publics.push(pub)
      if type(pub) == array { nested = true }
    }
    if c.draws { states.push(st) }
    ci += 1
  }
  (
    if nested { _flatten-signals(publics) } else { publics },
    states,
    (envs: next-envs, pubs: next-pubs, sts: next-sts),
  )
}

// ----------------------------------------------------------------------------
// PHASE 2: DATA-DRIVEN COMEMO-FIRST CONSTRUCT (ZERO ASSEMBLER/WRAPPER CLOSURES!)
// ----------------------------------------------------------------------------

#let _render-draw-only(dnode, env, render-container-fn, construct-box-fn) = {
  let w = dnode.watch
  let sliced = if w == none {
    (:)
  } else {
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
  let self-ctx = if dnode.self-ops.len() == 0 { (:) } else { _build-self-ctx(dnode.self-ops, sliced, none) }
  let child-env = if dnode.put-ops.len() == 0 {
    if dnode.inherit-below { sliced } else { (:) }
  } else {
    let out = if dnode.inherit-below { sliced } else { (:) }
    for op in dnode.put-ops {
      if op.op == "drop" {
        let _ = out.remove(op.key, default: none)
      } else {
        out.insert(op.key, _eval-source(op.value, sliced, none))
      }
    }
    out
  }
  let b = dnode.body
  let body = if b.type == "inert" {
    b.content
  } else if b.type == "motif-draw" {
    let inner = _render-draw-only(b, child-env, render-container-fn, construct-box-fn)
    if b.wraps != none {
      for wd in b.wraps {
        inner = if wd.body { (wd.func)(..wd.pos, ..wd.args, inner) } else { (wd.func)(..wd.args, inner, ..wd.pos) }
      }
    }
    inner
  } else {
    render-container-fn(b, none, 0, child-env, construct-box-fn)
  }
  if dnode.draw == none { return body }
  tracker.eval-draw(dnode.draw, self-ctx, none, none, body)
}

#let _render-container(cnode, cstates, base, down-env, construct-box-fn) = {
  let idx = base
  let is-seq = cnode.type == "seq"
  let segs = cnode.segs
  let out = if is-seq {
    let parts = ()
    let i = 0
    for ch in cnode.children {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
      let t = ch.type
      let o = if t == "motif-leaf" {
        let cs = cstates.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box-fn(ch.box, cstates.at(idx))
        idx += 1
        r
      } else if t == "motif-draw" {
        _render-draw-only(ch, down-env, _render-container, construct-box-fn)
      } else if t == "seq" or t == "func" {
        let r = _render-container(ch, cstates, idx, down-env, construct-box-fn)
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
      let o = if t == "motif-leaf" {
        let cs = cstates.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box-fn(ch.box, cstates.at(idx))
        idx += 1
        r
      } else if t == "motif-draw" {
        _render-draw-only(ch, down-env, _render-container, construct-box-fn)
      } else if t == "seq" or t == "func" {
        let r = _render-container(ch, cstates, idx, down-env, construct-box-fn)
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

#let construct-box(boxed-skel, boxed-state) = {
  let sk = boxed-skel.value
  let st = boxed-state.value

  if sk.chunk {
    let parts = ()
    let segs = sk.segs
    let idx = 0
    let i = 0
    for ch in sk.children {
      let seg = segs.at(i)
      if seg != none { parts.push(seg) }
      let t = ch.type
      let o = if t == "motif-leaf" {
        let cs = st.at(idx)
        idx += 1
        if ch.draw == none { ch.body-content } else {
          tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
        }
      } else if t == "motif-box" or t == "skel-chunk" {
        let r = construct-box(ch.box, st.at(idx))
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

  let b = sk.body
  let children-states = st.children
  let down-env = st.down

  let body = if b.type == "inert" {
    b.content
  } else if b.type == "motif-leaf" {
    let cs = children-states.at(0)
    let o = if b.draw == none { b.body-content } else {
      tracker.eval-draw(b.draw, cs.ctx, cs.public, cs.view, b.body-content)
    }
    if b.wraps != none {
      for wd in b.wraps {
        o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
      }
    }
    o
  } else if b.type == "motif-box" or b.type == "skel-chunk" {
    let o = construct-box(b.box, children-states.at(0))
    if b.wraps != none {
      for wd in b.wraps {
        o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
      }
    }
    o
  } else if b.type == "motif-draw" {
    let o = _render-draw-only(b, down-env, _render-container, construct-box)
    if b.wraps != none {
      for wd in b.wraps {
        o = if wd.body { (wd.func)(..wd.pos, ..wd.args, o) } else { (wd.func)(..wd.args, o, ..wd.pos) }
      }
    }
    o
  } else {
    _render-container(b, children-states, 0, down-env, construct-box)
  }

  if sk.draw == none { return body }
  tracker.eval-draw(sk.draw, st.ctx, st.public, st.view, body)
}

#let construct-root(skel, root-states, final-env) = {
  let t = skel.type
  if t == "inert" { return skel.content }
  let out = if t == "motif-leaf" {
    let cs = root-states.at(0)
    if skel.draw == none { skel.body-content } else {
      tracker.eval-draw(skel.draw, cs.ctx, cs.public, cs.view, skel.body-content)
    }
  } else if t == "motif-box" or t == "skel-chunk" {
    construct-box(skel.box, root-states.at(0))
  } else if t == "motif-draw" {
    _render-draw-only(skel, final-env, _render-container, construct-box)
  } else {
    return _render-container(skel, root-states, 0, final-env, construct-box)
  }
  if skel.wraps != none {
    for wd in skel.wraps {
      out = if wd.body { (wd.func)(..wd.pos, ..wd.args, out) } else { (wd.func)(..wd.args, out, ..wd.pos) }
    }
  }
  out
}
