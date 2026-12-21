// Experiment 003: Modular Comemo-First Ablation Engine
//
// Feature flags (independent, combinable for clean ablation testing):
//   - local-fp    (bool): local mini-fixpoint loop inside `eval-node` when a motif uses `from-store`
//   - auto-chunk  (bool): 100% transparent balanced B=8 chunking of flat motif sequences in P0/P1/P2
//   - demand-mask (bool): Phase 0 exposes static document-wide `demand` watch-dict to `injector`
//   - lazy-agg    (bool): transparent forcing of `__loom_lazy` closure thunks ONLY when read!

#import "../../tracker.typ" as tracker
#import "../../pipeline/transducer.typ": seq-assembler, func-assembler, flatten-signals
#import "scope.typ": compile-scope

#let _seq-func = [].func()
#let _CHUNK_FANOUT = 8

/// O(1) memoized equality check on `metadata(...)` boxes (from Exp 002 discovery).
#let eq-box(a, b) = a == b

// ----------------------------------------------------------------------------
// WATCH ALGEBRA (Phase 0)
// ----------------------------------------------------------------------------

#let _watch-union(a, b) = {
  if a == auto or b == auto { return auto }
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
  if w == auto or shadowed.len() == 0 { return w }
  let out = w
  for k in shadowed { let _ = out.remove(k, default: none) }
  out
}

#let _compile-watch(w) = {
  if w == auto { return auto }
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
// AUTOMATIC TRANSPARENT B=8 CHUNKING (Phase 0, when `auto-chunk: true`)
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

// Re-builds a flat list of single-motif items `((ind-entry, watch-dict, sk-item, tf, seg-before), ...)`
// into a balanced B=8 tree of transparent `chunk` (G_ind) & `skel-chunk` (skeleton) nodes!
// Returns `(chunked-ind, chunked-sk, total-watch)`.
#let _build-chunks(items, trailing-seg) = {
  let n = items.len()
  if n <= _CHUNK_FANOUT {
    let ind = ()
    let sks = ()
    let tfs = ()
    let segs = ()
    let w = (:)
    for (local-id, it) in items.enumerate() {
      let (e, ew, sk, tf, seg) = it
      ind.push(e)
      w = _watch-union(w, ew)
      // Rebind skeleton item's rel-id to its local chunk index `0..7`!
      let sk2 = sk
      sk2.insert("rel-id", local-id)
      sks.push(sk2)
      tfs.push(tf)
      segs.push(seg)
    }
    segs.push(trailing-seg)
    let asm = seq-assembler(segs, tfs)
    return (
      ind: (
        (
          chunk: true,
          leaf: false,
          watch: _compile-watch(w),
          box: metadata((children: ind)),
        ),
      ),
      sk: (
        type: "skel-chunk",
        rel-id: 0,
        box: metadata((assemble: asm, children: sks)),
      ),
      watch: w,
    )
  }

  let ranges = _partition-indices(n, _CHUNK_FANOUT)
  let child-inds = ()
  let child-sks = ()
  let child-tfs = ()
  let child-segs = ()
  let w = (:)
  for (ci, (lo, hi)) in ranges.enumerate() {
    let sub-trailing = if ci == ranges.len() - 1 { trailing-seg } else { none }
    let sub = _build-chunks(items.slice(lo, hi), sub-trailing)
    child-inds.push(sub.ind.at(0))
    let csk = sub.sk
    csk.insert("rel-id", ci)
    child-sks.push(csk)
    child-tfs.push(none)
    child-segs.push(none)
    w = _watch-union(w, sub.watch)
  }
  child-segs.push(none)
  let asm = seq-assembler(child-segs, child-tfs)
  return (
    ind: (
      (
        chunk: true,
        leaf: false,
        watch: _compile-watch(w),
        box: metadata((children: child-inds)),
      ),
    ),
    sk: (
      type: "skel-chunk",
      rel-id: 0,
      box: metadata((assemble: asm, children: child-sks)),
    ),
    watch: w,
  )
}

// ----------------------------------------------------------------------------
// PHASE 0: FAST LEAF-SKIPPING TRANSDUCER
// ----------------------------------------------------------------------------

#let _join-run(run) = if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }

#let _preprocess(node, key, rel-id, auto-chunk) = {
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
      let sc = compile-scope(value.at("scope", default: none))

      let body = value.body
      let b = _preprocess(body, key, 0, auto-chunk)
      if not b.motif {
        b = (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, tf: none, watch: (:), has-ind: false)
      }

      let delta = has-draw or b.delta
      let below-unshadowed = _watch-subtract(b.watch, sc.shadowed)
      let my-watch = _watch-union(sc.watch, below-unshadowed)
      let compiled-watch = _compile-watch(my-watch)
      let inherit-below = below-unshadowed == auto or below-unshadowed.len() > 0

      let has-active-children = b.has-ind
      let in-induced = has-measure or has-active-children

      // Can this leaf use the inline fast path (no children, no put, no store, simple path-only `get`)?
      let is-pure-path-leaf = not has-active-children and not sc.uses-store and sc.put-ops.len() == 0 and (
        sc.read-all or sc.self-ops.all(op => op.op == "get" and op.into == auto)
      )

      let ind-entry = if not in-induced {
        none
      } else if is-pure-path-leaf {
        (
          chunk: false,
          leaf: true,
          watch: compiled-watch,
          managed: managed,
          name: name,
          rel-id: rel-id,
          measure: value.measure,
          draws: delta,
        )
      } else {
        let full = (
          read-all: sc.read-all,
          self-ops: sc.self-ops,
          put-ops: sc.put-ops,
          uses-store: sc.uses-store,
          inherit-below: inherit-below,
          managed: managed,
          name: name,
          rel-id: rel-id,
          measure: value.measure,
          draws: delta,
          children: b.ind,
        )
        (
          chunk: false,
          leaf: false,
          watch: compiled-watch,
          box: metadata(full),
        )
      }

      if not delta {
        return (
          ind: (ind-entry,),
          dyn: false,
          delta: false,
          motif: true,
          st: b.st,
          sk: none,
          tf: none,
          watch: my-watch,
          has-ind: in-induced,
        )
      }

      let body-sk = if not b.dyn {
        (type: "inert", content: b.st)
      } else if b.tf != none {
        let t = b.tf
        (type: "container", assemble: outputs => t(outputs.at(0)), children: (b.sk,))
      } else {
        b.sk
      }

      let sk-motif = if not has-active-children and in-induced and body-sk.type == "inert" {
        (
          type: "motif-leaf",
          rel-id: rel-id,
          draw: value.draw,
          body-content: body-sk.content,
        )
      } else {
        (
          type: "motif-box",
          rel-id: rel-id,
          box: metadata((
            draw: value.draw,
            body: body-sk,
          )),
        )
      }

      return (
        ind: (ind-entry,),
        dyn: true,
        delta: true,
        motif: true,
        st: none,
        sk: sk-motif,
        tf: none,
        watch: my-watch,
        has-ind: in-induced,
      )
    }
  }

  // 2. MULTI-CHILD CONTAINERS
  if node.has("children") {
    let is-seq = func == _seq-func
    let ind = ()
    let segments = ()
    let dynamic = ()
    let transformers = ()
    let chunk-items = ()
    let can-chunk = auto-chunk and is-seq
    let run = ()
    let rid = rel-id
    let dyn = false
    let delta = false
    let motif = false
    let watch = (:)
    let has-ind = false

    for c in node.children {
      if type(c) != content {
        if c != none { run.push(c) }
        continue
      }
      if c.func() != metadata and not c.has("children") and not c.has("body") and not c.has("child") {
        run.push(c)
        continue
      }
      let r = _preprocess(c, key, rid, auto-chunk)
      if not r.motif {
        run.push(c)
        continue
      }
      motif = true
      watch = _watch-union(watch, r.watch)
      if r.has-ind { has-ind = true }
      let n = r.ind.len()
      if n > 0 {
        ind += r.ind
        rid += n
      }
      if r.delta { delta = true }
      if r.dyn {
        dyn = true
        let seg = if is-seq { _join-run(run) } else { run }
        segments.push(seg)
        run = ()
        dynamic.push(r.sk)
        transformers.push(r.tf)
        if can-chunk {
          if n == 1 and r.ind.at(0) != none and r.sk.type in ("motif-leaf", "motif-box") {
            chunk-items.push((r.ind.at(0), r.watch, r.sk, r.tf, seg))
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
      let folded = if is-seq { _join-run(run) } else {
        let args = node.fields()
        let _ = args.remove("children")
        func(..args, ..run)
      }
      return (ind: ind, dyn: false, delta: false, motif: true, st: folded, sk: none, tf: none, watch: watch, has-ind: has-ind)
    }

    let trailing = if is-seq { _join-run(run) } else { run }

    // 100% TRANSPARENT AUTO-CHUNKING: if a flat sequence has > 8 direct motifs,
    // build a balanced B=8 chunk tree in BOTH G_ind and skeleton!
    if can-chunk and chunk-items.len() > _CHUNK_FANOUT and rel-id == 0 {
      let ch = _build-chunks(chunk-items, trailing)
      return (
        ind: ch.ind,
        dyn: true,
        delta: delta,
        motif: true,
        st: none,
        sk: ch.sk,
        tf: none,
        watch: ch.watch,
        has-ind: has-ind,
      )
    }

    segments.push(trailing)
    let assemble = if is-seq {
      seq-assembler(segments, transformers)
    } else {
      let args = node.fields()
      let _ = args.remove("children")
      func-assembler(func, args, segments, transformers)
    }
    return (
      ind: ind,
      dyn: true,
      delta: delta,
      motif: true,
      st: none,
      sk: (type: "container", assemble: assemble, children: dynamic),
      tf: none,
      watch: watch,
      has-ind: has-ind,
    )
  }

  // 3. SINGLE-CHILD WRAPPERS
  let is-body = node.has("body")
  if is-body or node.has("child") {
    let x = if is-body { node.body } else { node.child }
    if type(x) != content or (x.func() != metadata and not x.has("children") and not x.has("body") and not x.has("child")) {
      return (motif: false, st: node)
    }
    let r = _preprocess(x, key, rel-id, auto-chunk)
    if not r.motif { return (motif: false, st: node) }
    let args = node.fields()
    let wrap = if is-body {
      let _ = args.remove("body")
      let pos-args = ()
      if "alignment" in args { pos-args.push(args.remove("alignment")) }
      if "angle" in args { pos-args.push(args.remove("angle")) }
      if "dest" in args { pos-args.push(args.remove("dest")) }
      if "count" in args { pos-args.push(args.remove("count")) }
      c => func(..pos-args, ..args, c)
    } else {
      let _ = args.remove("child")
      let pos-args = ()
      if "styles" in args { pos-args.push(args.remove("styles")) }
      c => func(..args, c, ..pos-args)
    }
    if not r.dyn { return (..r, st: wrap(r.st)) }
    if r.sk.type == "container" {
      let assemble = r.sk.assemble
      return (..r, sk: (type: "container", assemble: outputs => wrap(assemble(outputs)), children: r.sk.children))
    }
    let t = r.tf
    return (..r, tf: if t == none { wrap } else { c => wrap(t(c)) })
  }

  (motif: false, st: node)
}

#let preprocess(node, key, auto-chunk: false) = {
  let r = _preprocess(node, key, 0, auto-chunk)
  if not r.motif {
    return (induced: (), demand: (:), has-ind: false, skeleton: (type: "inert", content: node))
  }
  let skeleton = if not r.dyn {
    (type: "inert", content: r.st)
  } else if r.tf != none {
    let t = r.tf
    (type: "container", assemble: outputs => t(outputs.at(0)), children: (r.sk,))
  } else {
    r.sk
  }
  (
    induced: r.ind,
    demand: r.watch, // Static document-wide demand dict for Feature 3a!
    has-ind: r.has-ind,
    skeleton: skeleton,
  )
}

// ----------------------------------------------------------------------------
// PHASE 1: BYTECODE EXECUTION + LAZY FORCING + LOCAL MINI-FIXPOINT + AUTO-CHUNK
// ----------------------------------------------------------------------------

// Transparently forces a `__loom_lazy` thunk ONLY when actually read!
#let _force(v) = {
  if type(v) == dictionary and v.at("__loom_lazy", default: false) {
    (v.fn)()
  } else {
    v
  }
}

#let _read-path(env, p, default) = {
  let cur = env
  for k in p {
    cur = _force(cur)
    if type(cur) != dictionary { return default }
    cur = cur.at(k, default: none)
    if cur == none { return default }
  }
  let val = _force(cur)
  if val == none { default } else { val }
}

#let _eval-source(src, env, local-store) = {
  if type(src) != dictionary or "__src" not in src { return src }
  let kind = src.__src
  if kind == "from" {
    return _read-path(env, src.path, src.default)
  }
  if kind == "store" {
    return if local-store == none { src.default } else { local-store }
  }
  if kind == "compute" {
    let vals = ()
    for s in src.sources { vals.push(_eval-source(s, env, local-store)) }
    return tracker.eval-scope(src.fn, ..vals)
  }
  src
}

// Inlined slicing helper (also forces lazy thunks at watched leaves when `lazy-agg` is active!).
#let _slice-env(env, w, lazy-agg) = {
  if w == none { return (:) }
  if w == auto { return env }
  let v = (:)
  for entry in w {
    let k1 = entry.at(0)
    let x = env.at(k1, default: none)
    if x == none { continue }
    if lazy-agg { x = _force(x) }
    let k2s = entry.at(1)
    if k2s == none {
      v.insert(k1, x)
    } else if type(x) == dictionary {
      let part = (:)
      for k2 in k2s {
        let y = x.at(k2, default: none)
        if y != none {
          if lazy-agg { y = _force(y) }
          if y != none { part.insert(k2, y) }
        }
      }
      if part.len() > 0 { v.insert(k1, part) }
    }
  }
  v
}

// Forward-declared mutual evaluation: `eval-chunk` and `eval-node`.
// To avoid passing closures around, we implement one unified `eval-box(boxed, env, lazy-agg, max-local)`
// handling BOTH transparent `chunk` boxes and `motif` boxes!
#let eval-box(boxed, env, lazy-agg, max-local) = {
  let node = boxed.value

  // --- CASE A: TRANSPARENT AUTO-CHUNK NODE (<= 8 children, no scope/measure!) ---
  if node.at("children", default: none) != none and "self-ops" not in node {
    let publics = ()
    let nested = false
    let child-states = ()
    for c in node.children {
      if c == none {
        child-states.push(none)
        continue
      }
      let w = c.watch
      let c-env = if w == none {
        (:)
      } else if w == auto {
        env
      } else {
        let v = (:)
        for entry in w {
          let k1 = entry.at(0)
          let x = env.at(k1, default: none)
          if x == none { continue }
          if lazy-agg { x = _force(x) }
          let k2s = entry.at(1)
          if k2s == none {
            v.insert(k1, x)
          } else if type(x) == dictionary {
            let part = (:)
            for k2 in k2s {
              let y = x.at(k2, default: none)
              if y != none {
                if lazy-agg { y = _force(y) }
                if y != none { part.insert(k2, y) }
              }
            }
            if part.len() > 0 { v.insert(k1, part) }
          }
        }
        v
      }

      if c.leaf {
        let (pub, view) = if c.measure == none { (none, none) } else {
          let res = tracker.eval-measure(c.measure, c-env, ())
          if res == none { (none, none) } else { (res.at(0), res.at(1)) }
        }
        if c.managed {
          pub = (type: "frame", kind: c.name, key: (c.name, c.rel-id), path: (), signal: pub, sys: (:))
        }
        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        child-states.push(if c.draws { (ctx: c-env, public: pub, view: view) } else { none })
      } else {
        let (pub, st) = eval-box(c.box, c-env, lazy-agg, max-local)
        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        child-states.push(st)
      }
    }
    let flat = if nested { flatten-signals(publics) } else { publics }
    return (flat, metadata(child-states))
  }

  // --- CASE B: MOTIF NODE (supports optional local mini-fixpoint loop!) ---
  let passes = if node.uses-store { max-local } else { 1 }
  let local-store = none
  let final-pub = none
  let final-view = none
  let final-self = (:)
  let final-children = ()

  for r in range(passes) {
    // 1. Build Context 1: `self-ctx` from bytecode `self-ops`
    let self-ctx = if node.read-all {
      env
    } else if node.self-ops.len() == 0 {
      (:)
    } else {
      let v = (:)
      for op in node.self-ops {
        if op.op == "get" {
          let val = _read-path(env, op.path, op.default)
          if op.into != auto {
            v.insert(op.into, val)
          } else if op.path.len() == 1 {
            if val != none { v.insert(op.path.at(0), val) }
          } else if val != none {
            let k1 = op.path.at(0)
            let part = v.at(k1, default: (:))
            part.insert(op.path.at(1), val)
            v.insert(k1, part)
          }
        } else {
          // op == "bind"
          v.insert(op.key, _eval-source(op.value, env, local-store))
        }
      }
      v
    }

    // 2. Build Context 2: `child-env` from bytecode `put-ops`
    let child-env = if node.inherit-below { env } else { (:) }
    for op in node.put-ops {
      if op.op == "drop" {
        let _ = child-env.remove(op.key, default: none)
      } else {
        child-env.insert(op.key, _eval-source(op.value, env, local-store))
      }
    }

    // 3. Evaluate children (inlined leaf slicing + recursive eval-box for non-leaves/chunks!)
    let publics = ()
    let nested = false
    let child-states = ()
    for c in node.children {
      if c == none {
        child-states.push(none)
        continue
      }
      let w = c.watch
      let c-env = if w == none {
        (:)
      } else if w == auto {
        child-env
      } else {
        let v = (:)
        for entry in w {
          let k1 = entry.at(0)
          let x = child-env.at(k1, default: none)
          if x == none { continue }
          if lazy-agg { x = _force(x) }
          let k2s = entry.at(1)
          if k2s == none {
            v.insert(k1, x)
          } else if type(x) == dictionary {
            let part = (:)
            for k2 in k2s {
              let y = x.at(k2, default: none)
              if y != none {
                if lazy-agg { y = _force(y) }
                if y != none { part.insert(k2, y) }
              }
            }
            if part.len() > 0 { v.insert(k1, part) }
          }
        }
        v
      }

      if c.leaf {
        let (pub, view) = if c.measure == none { (none, none) } else {
          let res = tracker.eval-measure(c.measure, c-env, ())
          if res == none { (none, none) } else { (res.at(0), res.at(1)) }
        }
        if c.managed {
          pub = (type: "frame", kind: c.name, key: (c.name, c.rel-id), path: (), signal: pub, sys: (:))
        }
        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        child-states.push(if c.draws { (ctx: c-env, public: pub, view: view) } else { none })
      } else {
        let (pub, st) = eval-box(c.box, c-env, lazy-agg, max-local)
        if pub != none {
          publics.push(pub)
          if type(pub) == array { nested = true }
        }
        child-states.push(st)
      }
    }

    // 4. Measure this motif
    let signals = if nested { flatten-signals(publics) } else { publics }
    let (pub, view, next-store) = if node.measure == none {
      (none, none, none)
    } else {
      let res = tracker.eval-measure(node.measure, self-ctx, signals)
      if res == none {
        (none, none, none)
      } else {
        (res.at(0), res.at(1), res.at(2, default: none))
      }
    }
    if node.managed {
      pub = (type: "frame", kind: node.name, key: (node.name, node.rel-id), path: (), signal: pub, sys: (:))
    }

    final-pub = pub
    final-view = view
    final-self = self-ctx
    final-children = child-states

    if not node.uses-store or next-store == local-store { break }
    local-store = next-store
  }

  let st = if node.draws {
    metadata((ctx: final-self, public: final-pub, view: final-view, children: final-children))
  } else {
    none
  }
  (final-pub, st)
}

#let eval-root(induced, env, lazy-agg, max-local) = {
  let publics = ()
  let nested = false
  let states = ()
  for c in induced {
    if c == none {
      states.push(none)
      continue
    }
    let c-env = _slice-env(env, c.watch, lazy-agg)
    if c.leaf {
      let (pub, view) = if c.measure == none { (none, none) } else {
        let res = tracker.eval-measure(c.measure, c-env, ())
        if res == none { (none, none) } else { (res.at(0), res.at(1)) }
      }
      if c.managed {
        pub = (type: "frame", kind: c.name, key: (c.name, c.rel-id), path: (), signal: pub, sys: (:))
      }
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      states.push(if c.draws { (ctx: c-env, public: pub, view: view) } else { none })
    } else {
      let (pub, st) = eval-box(c.box, c-env, lazy-agg, max-local)
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      states.push(st)
    }
  }
  (if nested { flatten-signals(publics) } else { publics }, states)
}

// ----------------------------------------------------------------------------
// PHASE 2: COMEMO-FIRST CONSTRUCT (WITH TRANSPARENT `skel-chunk` SUPPORT!)
// ----------------------------------------------------------------------------

#let _render-container(cnode, cstates, construct-box-fn) = {
  let outputs = ()
  for ch in cnode.children {
    let t = ch.type
    if t == "motif-leaf" {
      let cs = cstates.at(ch.rel-id)
      outputs.push(if ch.draw == none { ch.body-content } else {
        tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
      })
    } else if t == "motif-box" or t == "skel-chunk" {
      outputs.push(construct-box-fn(ch.box, cstates.at(ch.rel-id)))
    } else if t == "container" {
      outputs.push(_render-container(ch, cstates, construct-box-fn))
    } else {
      outputs.push(ch.content)
    }
  }
  (cnode.assemble)(outputs)
}

/// Unified Phase-2 boxed constructor for BOTH `motif-box` and transparent `skel-chunk`!
/// Takes TWO `metadata` boxes -> O(1) comemo hit on unchanged subtrees & chunks!
#let construct-box(boxed-skel, boxed-state) = {
  let sk = boxed-skel.value
  let st = boxed-state.value

  // Transparent `skel-chunk`: `st` is the array of child states!
  if "assemble" in sk {
    let outputs = ()
    for ch in sk.children {
      let t = ch.type
      if t == "motif-leaf" {
        let cs = st.at(ch.rel-id)
        outputs.push(if ch.draw == none { ch.body-content } else {
          tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
        })
      } else if t == "motif-box" or t == "skel-chunk" {
        outputs.push(construct-box(ch.box, st.at(ch.rel-id)))
      } else if t == "container" {
        outputs.push(_render-container(ch, st, construct-box))
      } else {
        outputs.push(ch.content)
      }
    }
    return (sk.assemble)(outputs)
  }

  // Regular `motif-box`
  let body-node = sk.body
  let children-states = st.children
  let body = if body-node.type == "inert" {
    body-node.content
  } else if body-node.type == "motif-leaf" {
    let cs = children-states.at(body-node.rel-id)
    if body-node.draw == none { body-node.body-content } else {
      tracker.eval-draw(body-node.draw, cs.ctx, cs.public, cs.view, body-node.body-content)
    }
  } else if body-node.type == "motif-box" or body-node.type == "skel-chunk" {
    construct-box(body-node.box, children-states.at(body-node.rel-id))
  } else {
    _render-container(body-node, children-states, construct-box)
  }

  if sk.draw == none { return body }
  tracker.eval-draw(sk.draw, st.ctx, st.public, st.view, body)
}

#let construct-root(skel, root-states) = {
  let t = skel.type
  if t == "inert" { return skel.content }
  if t == "motif-leaf" {
    let cs = root-states.at(skel.rel-id)
    if skel.draw == none { return skel.body-content }
    return tracker.eval-draw(skel.draw, cs.ctx, cs.public, cs.view, skel.body-content)
  }
  if t == "motif-box" or t == "skel-chunk" {
    return construct-box(skel.box, root-states.at(skel.rel-id))
  }
  let outputs = ()
  for ch in skel.children { outputs.push(construct-root(ch, root-states)) }
  (skel.assemble)(outputs)
}
