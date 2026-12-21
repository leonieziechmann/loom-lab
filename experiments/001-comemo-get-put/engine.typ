// Experiment 001: Comemo-First Two-Context (`get`/`put`) Engine
//
// Design principles:
//   1. ZERO manual dirty-tracking, ZERO `old` state tree, ZERO `delta`/`diff`,
//      ZERO `round` parameter -> pure functional evaluation so Typst's `comemo`
//      automatically memoizes entire subtrees across rounds AND across watch edits.
//   2. Two distinct contexts per motif:
//        - `self-ctx` (built from `get`) -> tiny input for `measure` and `draw`
//        - `child-env` (built from `env` + `put`) -> sliced to `c.watch` per child
//   3. All non-leaf induced nodes, skeleton nodes, and state levels are boxed in
//      `metadata(...)` so `comemo` hashes them in O(1).
//   4. Leaf motifs are evaluated inline inside their parent loop (no extra call
//      frame / call-depth penalty), relying on `comemo` hitting `eval-measure`.
//   5. Phase 0 transducer uses the fast leaf-skipping path of `pipeline/transducer.typ`.

#import "../../tracker.typ" as tracker
#import "../../pipeline/transducer.typ": seq-assembler, func-assembler, flatten-signals

#let _seq-func = [].func()

// ----------------------------------------------------------------------------
// WATCH ALGEBRA (Phase 0 only)
//
// During Phase 0, a watch set is either:
//   - `auto` (wildcard: depends on everything)
//   - dictionary mapping k1 -> `true` (whole key) or dictionary `(k2: true, ...)`
// At the boundary of each node, `_compile-watch` turns it into a compact array:
//   - `none`  (watches nothing -> empty `(:)`)
//   - `auto`  (watches everything -> pass `env` as-is)
//   - array of `(k1, none | array<str>)` for fast runtime slicing.
// ----------------------------------------------------------------------------

#let _watch-add-path(w, p) = {
  if w == auto { return auto }
  let k1 = p.at(0)
  if p.len() == 1 {
    w.insert(k1, true)
  } else {
    let cur = w.at(k1, default: (:))
    if cur != true {
      cur.insert(p.at(1), true)
      w.insert(k1, cur)
    }
  }
  w
}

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

#let _watch-subtract(w, shadowed-keys) = {
  if w == auto or shadowed-keys.len() == 0 { return w }
  let out = w
  for k in shadowed-keys {
    let _ = out.remove(k, default: none)
  }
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

// Compile `get` specification into `(kind, spec, watch-dict, needs-sys)`.
//   kind == "empty"  : `self-ctx` is `(:)`
//   kind == "all"    : `self-ctx` is `env` (`get: auto`)
//   kind == "paths"  : array of `(k1, none | array<str>)` -> nested dict slice
//   kind == "map"    : array of `(out-key, is-from, path-or-val, default, map-fn)`
#let _compile-get(raw-get) = {
  if raw-get == none or raw-get == () {
    return (kind: "empty", spec: none, watch: (:), needs-sys: false)
  }
  if raw-get == auto {
    return (kind: "all", spec: auto, watch: auto, needs-sys: true)
  }
  if type(raw-get) == array {
    let w = (:)
    let needs-sys = false
    for p in raw-get {
      let np = if type(p) == str { (p,) } else { p }
      if np.at(0) == "sys" { needs-sys = true }
      w = _watch-add-path(w, np)
    }
    return (kind: "paths", spec: _compile-watch(w), watch: w, needs-sys: needs-sys)
  }
  if type(raw-get) == dictionary {
    if raw-get.len() == 0 {
      return (kind: "empty", spec: none, watch: (:), needs-sys: false)
    }
    let w = (:)
    let items = ()
    let needs-sys = false
    for (out-k, v) in raw-get {
      if type(v) == dictionary and v.at("__loom_tag", default: none) == "from" {
        if v.path.at(0) == "sys" { needs-sys = true }
        w = _watch-add-path(w, v.path)
        items.push((out-k, true, v.path, v.default, v.map))
      } else {
        items.push((out-k, false, v, none, none))
      }
    }
    return (kind: "map", spec: items, watch: w, needs-sys: needs-sys)
  }
  panic("invalid get spec: " + repr(raw-get))
}

// Compile `put` specification into `(kind, spec, watch-dict, shadowed-keys)`.
//   kind == "none"   : no child modifications
//   kind == "dict"   : array of ops `(key, op-kind, a, b, c)`
//                        op-kind 0: static value `a`
//                        op-kind 1: from path `a` (len 1 or 2), default `b`, map `c`
//                        op-kind 2: unset
//   kind == "fn"     : `(get-spec, fn)` where `get-spec` is compiled watch array
#let _compile-put(raw-put) = {
  if raw-put == none {
    return (kind: "none", spec: none, watch: (:), shadowed: ())
  }
  if type(raw-put) == dictionary and raw-put.at("__loom_tag", default: none) == "put-fn" {
    let w = (:)
    for p in raw-put.get {
      w = _watch-add-path(w, p)
    }
    return (
      kind: "fn",
      spec: (get: _compile-watch(w), fn: raw-put.fn),
      watch: w,
      shadowed: raw-put.keys,
    )
  }
  if type(raw-put) == dictionary {
    if raw-put.len() == 0 {
      return (kind: "none", spec: none, watch: (:), shadowed: ())
    }
    let ops = ()
    let w = (:)
    let shadowed = ()
    for (k, v) in raw-put {
      shadowed.push(k)
      let tag = if type(v) == dictionary { v.at("__loom_tag", default: none) } else { none }
      if tag == "from" {
        w = _watch-add-path(w, v.path)
        ops.push((k, 1, v.path, v.default, v.map))
      } else if tag == "unset" {
        ops.push((k, 2, none, none, none))
      } else {
        ops.push((k, 0, v, none, none))
      }
    }
    return (kind: "dict", spec: ops, watch: w, shadowed: shadowed)
  }
  panic("invalid put spec: " + repr(raw-put))
}

// ----------------------------------------------------------------------------
// PHASE 0: FAST LEAF-SKIPPING TRANSDUCER + WATCH PROPAGATION + BOXING
// ----------------------------------------------------------------------------

#let _join-run(run) = if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }

#let _preprocess(node, key, rel-id, parent-path) = {
  if type(node) != content { return (motif: false, st: node) }
  let func = node.func()

  // 1. MOTIF
  if func == metadata and node.has("label") and node.label == key {
    let value = node.value
    if type(value) == dictionary and value.at("type", default: none) == "component" {
      let managed = value.at("managed", default: false)
      let name = value.at("name", default: none)
      let my-path = if managed { parent-path + ((name, rel-id),) } else { parent-path }
      let my-key = if managed { (name, rel-id) } else { none }

      let has-measure = value.measure != none
      let has-draw = value.draw != none
      let g = _compile-get(value.at("get", default: ()))
      let p = _compile-put(value.at("put", default: none))

      let body = value.body
      let b = _preprocess(body, key, 0, my-path)
      if not b.motif {
        b = (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, tf: none, watch: (:), has-ind: false)
      }

      let delta = has-draw or b.delta
      let below-unshadowed = _watch-subtract(b.watch, p.shadowed)
      let my-watch = _watch-union(_watch-union(g.watch, p.watch), below-unshadowed)
      let compiled-watch = _compile-watch(my-watch)
      let inherit-below = below-unshadowed == auto or below-unshadowed.len() > 0

      let has-active-children = b.has-ind
      let in-induced = has-measure or has-active-children

      // Build induced entry: leaf (inline in parent) vs non-leaf (boxed in metadata!)
      let ind-entry = if not in-induced {
        none
      } else if not has-active-children and p.kind == "none" and g.kind in ("empty", "all", "paths") {
        // LEAF FAST PATH: no children, no put -> parent evaluates measure directly!
        (
          leaf: true,
          watch: compiled-watch,
          get-kind: g.kind,
          get-spec: g.spec,
          needs-sys: g.needs-sys,
          managed: managed,
          name: name,
          key: my-key,
          path: my-path,
          rel-id: rel-id,
          measure: value.measure,
          draws: delta,
        )
      } else {
        // NON-LEAF (or complex leaf): box the full subtree descriptor in `metadata(...)`!
        let full = (
          get-kind: g.kind,
          get-spec: g.spec,
          needs-sys: g.needs-sys,
          put-kind: p.kind,
          put-spec: p.spec,
          inherit-below: inherit-below,
          managed: managed,
          name: name,
          key: my-key,
          path: my-path,
          rel-id: rel-id,
          measure: value.measure,
          draws: delta,
          children: b.ind,
        )
        (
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
        // Leaf drawing motif: drawn inline in parent container!
        (
          type: "motif-leaf",
          rel-id: rel-id,
          draw: value.draw,
          body-content: body-sk.content,
        )
      } else {
        // Subtree motif: box skeleton in `metadata(...)` so `construct-motif` hits comemo in O(1)!
        (
          type: "motif-box",
          rel-id: rel-id,
          in-induced: in-induced,
          watch: if in-induced { none } else { compiled-watch },
          box: metadata((
            in-induced: in-induced,
            get-kind: g.kind,
            get-spec: g.spec,
            put-kind: p.kind,
            put-spec: p.spec,
            inherit-below: inherit-below,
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

  // 2. MULTI-CHILD CONTAINERS (leaf-skipping fast path)
  if node.has("children") {
    let is-seq = func == _seq-func
    let ind = ()
    let segments = ()
    let dynamic = ()
    let transformers = ()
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

      let r = _preprocess(c, key, rid, parent-path)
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
        segments.push(if is-seq { _join-run(run) } else { run })
        run = ()
        dynamic.push(r.sk)
        transformers.push(r.tf)
      } else if r.st != none {
        run.push(r.st)
      }
    }

    if not dyn {
      if not motif { return (motif: false, st: node) }
      let folded = if is-seq {
        _join-run(run)
      } else {
        let args = node.fields()
        let _ = args.remove("children")
        func(..args, ..run)
      }
      return (
        ind: ind,
        dyn: false,
        delta: false,
        motif: true,
        st: folded,
        sk: none,
        tf: none,
        watch: watch,
        has-ind: has-ind,
      )
    }

    segments.push(if is-seq { _join-run(run) } else { run })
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
    let r = _preprocess(x, key, rel-id, parent-path)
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

    if not r.dyn {
      return (..r, st: wrap(r.st))
    }
    if r.sk.type == "container" {
      let assemble = r.sk.assemble
      return (..r, sk: (type: "container", assemble: outputs => wrap(assemble(outputs)), children: r.sk.children))
    }
    let t = r.tf
    return (..r, tf: if t == none { wrap } else { c => wrap(t(c)) })
  }

  // 4. ATOMIC CONTENT
  (motif: false, st: node)
}

#let preprocess(node, key) = {
  let r = _preprocess(node, key, 0, ())
  if not r.motif {
    return (
      induced: (),
      watch: none,
      has-ind: false,
      skeleton: (type: "inert", content: node),
    )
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
    watch: _compile-watch(r.watch),
    has-ind: r.has-ind,
    skeleton: skeleton,
  )
}

// ----------------------------------------------------------------------------
// PHASE 1: PURE COMEMO-FIRST EVALUATION (ZERO DIRTY TRACKING!)
// ----------------------------------------------------------------------------

// Evaluates one non-leaf motif node.
// Arguments:
//   boxed-node : metadata(full-node-dict)   -> O(1) hash in comemo!
//   env        : tiny sliced dictionary containing ONLY `node.watch`!
// Returns `(public, boxed-state-or-none)`.
#let eval-node(boxed-node, env) = {
  let node = boxed-node.value

  // --- CONTEXT 1: `self-ctx` (for THIS motif's `measure` and `draw`) ---
  let self-ctx = if node.get-kind == "empty" {
    (:)
  } else if node.get-kind == "all" {
    env
  } else if node.get-kind == "paths" {
    let v = (:)
    for entry in node.get-spec {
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
  } else {
    // get-kind == "map"
    let v = (:)
    for item in node.get-spec {
      let (out-k, is-from, p-or-val, def, map-fn) = item
      if not is-from {
        v.insert(out-k, p-or-val)
      } else {
        let raw = if p-or-val.len() == 1 {
          env.at(p-or-val.at(0), default: def)
        } else {
          let x = env.at(p-or-val.at(0), default: none)
          if type(x) == dictionary { x.at(p-or-val.at(1), default: def) } else { def }
        }
        v.insert(out-k, if map-fn != none { tracker.eval-scope(map-fn, raw) } else { raw })
      }
    }
    v
  }

  // --- CONTEXT 2: `child-env` (for THIS motif's children) ---
  let child-env = if node.inherit-below { env } else { (:) }
  if node.put-kind == "dict" {
    for op in node.put-spec {
      let k = op.at(0)
      let kind = op.at(1)
      if kind == 0 {
        child-env.insert(k, op.at(2))
      } else if kind == 1 {
        let path = op.at(2)
        let def = op.at(3)
        let map-fn = op.at(4)
        let raw = if path.len() == 1 {
          env.at(path.at(0), default: def)
        } else {
          let x = env.at(path.at(0), default: none)
          if type(x) == dictionary { x.at(path.at(1), default: def) } else { def }
        }
        child-env.insert(k, if map-fn != none { tracker.eval-scope(map-fn, raw) } else { raw })
      } else {
        // unset
        let _ = child-env.remove(k, default: none)
      }
    }
  } else if node.put-kind == "fn" {
    let pspec = node.put-spec
    let put-ctx = if pspec.get == none {
      (:)
    } else if pspec.get == auto {
      env
    } else {
      let v = (:)
      for entry in pspec.get {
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
    let additions = tracker.eval-scope(pspec.fn, put-ctx)
    if additions != none {
      for (k, v) in additions { child-env.insert(k, v) }
    }
  }

  // --- CHILDREN EVALUATION (inlined slicing, leaf fast path, comemo subtree calls) ---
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
      let (pub, view) = if c.measure == none {
        (none, none)
      } else {
        let res = tracker.eval-measure(c.measure, c-env, ())
        if res == none { (none, none) } else { (res.at(0), res.at(1)) }
      }
      if c.managed {
        pub = (type: "frame", kind: c.name, key: c.key, path: c.path, signal: pub, sys: (:))
      }
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      child-states.push(if c.draws { (ctx: c-env, public: pub, view: view) } else { none })
    } else {
      let (pub, st) = eval-node(c.box, c-env)
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      child-states.push(st)
    }
  }

  // --- MEASURE THIS MOTIF (using tiny `self-ctx`!) ---
  let signals = if nested { flatten-signals(publics) } else { publics }
  let (pub, view) = if node.measure == none {
    (none, none)
  } else {
    let res = tracker.eval-measure(node.measure, self-ctx, signals)
    if res == none { (none, none) } else { (res.at(0), res.at(1)) }
  }
  if node.managed {
    pub = (type: "frame", kind: node.name, key: node.key, path: node.path, signal: pub, sys: (:))
  }

  let st = if node.draws {
    metadata((ctx: self-ctx, public: pub, view: view, children: child-states))
  } else {
    none
  }
  (pub, st)
}

/// Evaluates the root level of `G_ind`.
#let eval-root(induced, env) = {
  let publics = ()
  let nested = false
  let states = ()
  for c in induced {
    if c == none {
      states.push(none)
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
      let (pub, view) = if c.measure == none {
        (none, none)
      } else {
        let res = tracker.eval-measure(c.measure, c-env, ())
        if res == none { (none, none) } else { (res.at(0), res.at(1)) }
      }
      if c.managed {
        pub = (type: "frame", kind: c.name, key: c.key, path: c.path, signal: pub, sys: (:))
      }
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      states.push(if c.draws { (ctx: c-env, public: pub, view: view) } else { none })
    } else {
      let (pub, st) = eval-node(c.box, c-env)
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
// PHASE 2: COMEMO-FIRST CONSTRUCT (BOXED SUBTREE SKELETON + BOXED STATE!)
// ----------------------------------------------------------------------------

#let _render-container(cnode, cstates, construct-motif-fn) = {
  let outputs = ()
  for ch in cnode.children {
    let t = ch.type
    if t == "motif-leaf" {
      let cs = cstates.at(ch.rel-id)
      outputs.push(if ch.draw == none { ch.body-content } else {
        tracker.eval-draw(ch.draw, cs.ctx, cs.public, cs.view, ch.body-content)
      })
    } else if t == "motif-box" {
      outputs.push(construct-motif-fn(ch.box, cstates.at(ch.rel-id)))
    } else if t == "container" {
      outputs.push(_render-container(ch, cstates, construct-motif-fn))
    } else {
      outputs.push(ch.content)
    }
  }
  (cnode.assemble)(outputs)
}

#let construct-motif(boxed-skel, boxed-state) = {
  let sk = boxed-skel.value
  let st = boxed-state.value
  let body-node = sk.body
  let children-states = st.children

  let body = if body-node.type == "inert" {
    body-node.content
  } else if body-node.type == "motif-leaf" {
    let cs = children-states.at(body-node.rel-id)
    if body-node.draw == none { body-node.body-content } else {
      tracker.eval-draw(body-node.draw, cs.ctx, cs.public, cs.view, body-node.body-content)
    }
  } else if body-node.type == "motif-box" {
    construct-motif(body-node.box, children-states.at(body-node.rel-id))
  } else {
    _render-container(body-node, children-states, construct-motif)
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
  if t == "motif-box" {
    return construct-motif(skel.box, root-states.at(skel.rel-id))
  }
  // root container
  let outputs = ()
  for ch in skel.children {
    outputs.push(construct-root(ch, root-states))
  }
  (skel.assemble)(outputs)
}
