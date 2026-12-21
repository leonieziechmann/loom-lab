// Experiment 002: Hierarchical Comemo-First & Layer-Pruned Two-Context Engine
//
// Key capabilities for O(k log N) proportional scaling:
//   1. Arbitrary-depth watch-trie algebra with `box-watch` collapsing:
//      When a layer node owns a `metadata`-boxed sub-bucket (e.g. `("schedules", "g1")`),
//      its watch-trie collapses everything under `("schedules", "g1", ...)` to the
//      single prefix `("schedules", "g1")` -> parent passes that ONE `metadata` box in O(1)!
//      Meanwhile, sparse cross-links (`("ends", "g0", "c0", "TP 1")`) stay leaf-exact
//      so unrelated changes in `g0` cause ZERO false wake-ups!
//   2. Two evaluation modes sharing the exact same Phase 0 & Phase 2:
//      - `eval-comemo`  (Strategy A): Pure stateless Comemo-First recursion.
//      - `eval-pruned`  (Strategy B): Explicit layer-by-layer `changed` intersection
//                       check using O(k log N) Merkle-diff -> aborts untouched subtrees
//                       immediately without slicing or calling `eval-node`.
//   3. All non-leaf induced nodes, skeleton nodes, and state entries are boxed in
//      `metadata(...)` for O(1) hashing in `comemo`.

#import "../../tracker.typ" as tracker
#import "../../pipeline/transducer.typ": seq-assembler, func-assembler, flatten-signals
#import "merkle.typ": eq-box, get-path, project, diff-merkle, intersect-slice

#let _seq-func = [].func()

// ----------------------------------------------------------------------------
// ARBITRARY-DEPTH WATCH-TRIE ALGEBRA (Phase 0)
// ----------------------------------------------------------------------------

#let _trie-add(w, p, idx: 0) = {
  if w == auto or w == true { return w }
  let k = p.at(idx)
  if idx == p.len() - 1 {
    w.insert(k, true)
    return w
  }
  let cur = w.at(k, default: (:))
  if cur == true { return w }
  w.insert(k, _trie-add(cur, p, idx: idx + 1))
  w
}

#let _trie-union(a, b) = {
  if a == auto or b == auto { return auto }
  if a == true or b == true { return true }
  if b.len() == 0 { return a }
  if a.len() == 0 { return b }
  let out = a
  for (k, bv) in b {
    let av = out.at(k, default: none)
    if av == true { continue }
    if bv == true or av == none {
      out.insert(k, bv)
    } else {
      out.insert(k, _trie-union(av, bv))
    }
  }
  out
}

#let _trie-subtract(w, shadowed-keys) = {
  if w == auto or w == true or shadowed-keys.len() == 0 { return w }
  let out = w
  for k in shadowed-keys {
    let _ = out.remove(k, default: none)
  }
  out
}

// Collapses any watched subtree under prefix `p` to `true` (so parent passes the
// `metadata(...)` box at prefix `p` in O(1) instead of slicing every leaf inside `p`!).
#let _trie-collapse-prefix(w, p, idx: 0) = {
  if w == auto or w == true { return w }
  let k = p.at(idx)
  if k not in w { return w }
  if idx == p.len() - 1 {
    w.insert(k, true)
    return w
  }
  let cur = w.at(k)
  if cur == true { return w }
  w.insert(k, _trie-collapse-prefix(cur, p, idx: idx + 1))
  w
}

#let _compile-trie(w) = {
  if w == auto { return auto }
  if w == true { return none }
  if w.len() == 0 { return none }
  let arr = ()
  for (k, v) in w {
    if v == true {
      arr.push((k, none))
    } else {
      arr.push((k, _compile-trie(v)))
    }
  }
  arr
}

#let _compile-get(raw-get) = {
  if raw-get == none or raw-get == () {
    return (kind: "empty", spec: none, watch: (:))
  }
  if raw-get == auto {
    return (kind: "all", spec: auto, watch: auto)
  }
  if type(raw-get) == array {
    let w = (:)
    for p in raw-get {
      let np = if type(p) == str { (p,) } else { p }
      w = _trie-add(w, np)
    }
    return (kind: "paths", spec: _compile-trie(w), watch: w)
  }
  if type(raw-get) == dictionary {
    if raw-get.len() == 0 { return (kind: "empty", spec: none, watch: (:)) }
    let w = (:)
    let items = ()
    for (out-k, v) in raw-get {
      if type(v) == dictionary and v.at("__loom_tag", default: none) == "from" {
        w = _trie-add(w, v.path)
        items.push((out-k, true, v.path, v.default, v.map))
      } else {
        items.push((out-k, false, v, none, none))
      }
    }
    return (kind: "map", spec: items, watch: w)
  }
  panic("invalid get spec: " + repr(raw-get))
}

#let _compile-put(raw-put) = {
  if raw-put == none {
    return (kind: "none", spec: none, watch: (:), shadowed: ())
  }
  if type(raw-put) == dictionary and raw-put.at("__loom_tag", default: none) == "put-fn" {
    let w = (:)
    for p in raw-put.get { w = _trie-add(w, p) }
    return (kind: "fn", spec: (get: _compile-trie(w), fn: raw-put.fn), watch: w, shadowed: raw-put.keys)
  }
  if type(raw-put) == dictionary {
    if raw-put.len() == 0 { return (kind: "none", spec: none, watch: (:), shadowed: ()) }
    let ops = ()
    let w = (:)
    let shadowed = ()
    for (k, v) in raw-put {
      shadowed.push(k)
      let tag = if type(v) == dictionary { v.at("__loom_tag", default: none) } else { none }
      if tag == "from" {
        w = _trie-add(w, v.path)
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
// PHASE 0: FAST LEAF-SKIPPING TRANSDUCER + HIERARCHICAL WATCH COLLAPSING
// ----------------------------------------------------------------------------

#let _join-run(run) = if run.len() == 0 { none } else if run.len() == 1 { run.first() } else { run.join() }

#let _preprocess(node, key, rel-id) = {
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
      let g = _compile-get(value.at("get", default: ()))
      let p = _compile-put(value.at("put", default: none))
      let box-watches = value.at("box-watch", default: ())

      let body = value.body
      let b = _preprocess(body, key, 0)
      if not b.motif {
        b = (ind: (), dyn: false, delta: false, motif: false, st: body, sk: none, tf: none, watch: (:), has-ind: false)
      }

      let delta = has-draw or b.delta
      let below-unshadowed = _trie-subtract(b.watch, p.shadowed)
      let exact-watch = _trie-union(_trie-union(g.watch, p.watch), below-unshadowed)
      // Collapse any owned `box-watch` prefix so parent passes that `metadata` box in O(1)!
      let proj-watch = exact-watch
      for bw in box-watches {
        proj-watch = _trie-collapse-prefix(proj-watch, bw)
      }
      let compiled-watch = _compile-trie(proj-watch)
      let inherit-below = below-unshadowed == auto or below-unshadowed.len() > 0

      let has-active-children = b.has-ind
      let in-induced = has-measure or has-active-children

      let ind-entry = if not in-induced {
        none
      } else if not has-active-children and p.kind == "none" and g.kind in ("empty", "all", "paths") {
        (
          leaf: true,
          watch: compiled-watch,
          watch-dict: exact-watch,
          managed: managed,
          name: name,
          rel-id: rel-id,
          measure: value.measure,
          draws: delta,
        )
      } else {
        let full = (
          get-kind: g.kind,
          get-spec: g.spec,
          put-kind: p.kind,
          put-spec: p.spec,
          inherit-below: inherit-below,
          managed: managed,
          name: name,
          rel-id: rel-id,
          measure: value.measure,
          draws: delta,
          children: b.ind,
        )
        (
          leaf: false,
          watch: compiled-watch,
          watch-dict: proj-watch,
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
          watch: proj-watch,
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
        watch: proj-watch,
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
      let r = _preprocess(c, key, rid)
      if not r.motif {
        run.push(c)
        continue
      }
      motif = true
      watch = _trie-union(watch, r.watch)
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
      let folded = if is-seq { _join-run(run) } else {
        let args = node.fields()
        let _ = args.remove("children")
        func(..args, ..run)
      }
      return (ind: ind, dyn: false, delta: false, motif: true, st: folded, sk: none, tf: none, watch: watch, has-ind: has-ind)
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
    let r = _preprocess(x, key, rel-id)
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

#let preprocess(node, key) = {
  let r = _preprocess(node, key, 0)
  if not r.motif {
    return (induced: (), has-ind: false, skeleton: (type: "inert", content: node))
  }
  let skeleton = if not r.dyn {
    (type: "inert", content: r.st)
  } else if r.tf != none {
    let t = r.tf
    (type: "container", assemble: outputs => t(outputs.at(0)), children: (r.sk,))
  } else {
    r.sk
  }
  (induced: r.ind, has-ind: r.has-ind, skeleton: skeleton)
}

// ----------------------------------------------------------------------------
// HELPERS FOR SELF-CTX & CHILD-ENV
// ----------------------------------------------------------------------------

#let _build-self-ctx(node, env) = {
  if node.get-kind == "empty" { return (:) }
  if node.get-kind == "all" { return env }
  if node.get-kind == "paths" { return project(env, node.get-spec) }
  let v = (:)
  for item in node.get-spec {
    let (out-k, is-from, p-or-val, def, map-fn) = item
    if not is-from {
      v.insert(out-k, p-or-val)
    } else {
      let raw = get-path(env, p-or-val, default: def)
      v.insert(out-k, if map-fn != none { tracker.eval-scope(map-fn, raw) } else { raw })
    }
  }
  v
}

#let _build-child-env(node, env) = {
  let child-env = if node.inherit-below { env } else { (:) }
  if node.put-kind == "dict" {
    for op in node.put-spec {
      let k = op.at(0)
      let kind = op.at(1)
      if kind == 0 {
        child-env.insert(k, op.at(2))
      } else if kind == 1 {
        let raw = get-path(env, op.at(2), default: op.at(3))
        let map-fn = op.at(4)
        child-env.insert(k, if map-fn != none { tracker.eval-scope(map-fn, raw) } else { raw })
      } else {
        let _ = child-env.remove(k, default: none)
      }
    }
  } else if node.put-kind == "fn" {
    let pspec = node.put-spec
    let put-ctx = project(env, pspec.get)
    let additions = tracker.eval-scope(pspec.fn, put-ctx)
    if additions != none {
      for (k, v) in additions { child-env.insert(k, v) }
    }
  }
  child-env
}

// ----------------------------------------------------------------------------
// PHASE 1A: PURE HIERARCHICAL COMEMO-FIRST (`eval-node`)
// ----------------------------------------------------------------------------

#let eval-node(boxed-node, env) = {
  let node = boxed-node.value
  let self-ctx = if node.get-kind == "empty" { (:) } else { _build-self-ctx(node, env) }
  let child-env = if node.put-kind == "none" {
    if node.inherit-below { env } else { (:) }
  } else {
    _build-child-env(node, env)
  }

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
    } else if c.leaf {
      let v = (:)
      for entry in w {
        let k1 = entry.at(0)
        let x = child-env.at(k1, default: none)
        if x == none { continue }
        let sub = entry.at(1)
        if sub == none {
          v.insert(k1, x)
        } else if type(x) == dictionary {
          let part = (:)
          for e2 in sub {
            let k2 = e2.at(0)
            let y = x.at(k2, default: none)
            if y != none { part.insert(k2, y) }
          }
          if part.len() > 0 { v.insert(k1, part) }
        }
      }
      v
    } else {
      project(child-env, w)
    }
    if c.leaf {
      let (pub, view) = if c.measure == none {
        (none, none)
      } else {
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
      let (pub, st) = eval-node(c.box, c-env)
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      child-states.push(st)
    }
  }

  let signals = if nested { flatten-signals(publics) } else { publics }
  let (pub, view) = if node.measure == none {
    (none, none)
  } else {
    let res = tracker.eval-measure(node.measure, self-ctx, signals)
    if res == none { (none, none) } else { (res.at(0), res.at(1)) }
  }
  if node.managed {
    pub = (type: "frame", kind: node.name, key: (node.name, node.rel-id), path: (), signal: pub, sys: (:))
  }

  let st = if node.draws {
    metadata((ctx: self-ctx, public: pub, view: view, children: child-states))
  } else {
    none
  }
  (pub, st)
}

#let eval-root-comemo(induced, env) = {
  let publics = ()
  let nested = false
  let states = ()
  for c in induced {
    if c == none {
      states.push(none)
      continue
    }
    let c-env = project(env, c.watch)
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
// PHASE 1B: HIERARCHICAL EXPLICIT LAYER-PRUNING (`eval-node-pruned`)
//
// In every layer, checks `intersects(changed, c.watch-dict)` in O(|changed|)
// BEFORE slicing or calling into child `c`. If no intersection -> aborts
// the entire subtree immediately and reuses `(prev-pub, prev-st)`!
// When a child IS affected and has no `put` of its own (structural layer),
// recurses with `eval-node-pruned`; once inside a `put`-boundary (subproject),
// switches cleanly to pure stateless `eval-node(c.box, c-env)` so comemo still
// hits across watch edits!
// ----------------------------------------------------------------------------

#let eval-node-pruned(boxed-node, env, prev-state, changed) = {
  let node = boxed-node.value
  // If this node has a `put` (like `subproject`), its internal context is small and
  // transformed: delegate straight to stateless `eval-node` for maximal comemo hits!
  if node.put-kind != "none" or prev-state == none {
    return eval-node(boxed-node, env)
  }

  let prev = prev-state.value
  let prev-children = prev.children
  let self-ctx = _build-self-ctx(node, env)
  let child-env = if node.inherit-below { env } else { (:) }

  let publics = ()
  let nested = false
  let child-states = ()
  let any-child-changed = false

  for (i, c) in node.children.enumerate() {
    if c == none {
      child-states.push(none)
      continue
    }
    let prev-c = prev-children.at(i)

    // HIERARCHICAL LAYER CHECK: can `changed` affect anything inside subtree `c`?
    let sub-changed = if prev-c != none { intersect-slice(changed, c.watch-dict) } else { changed }
    if prev-c != none and sub-changed == none {
      // ABORT SUBTREE IMMEDIATELY in O(|changed|)! Zero slicing, zero comemo call!
      let prev-pub = if c.leaf { prev-c.public } else { prev-c.value.public }
      if prev-pub != none {
        publics.push(prev-pub)
        if type(prev-pub) == array { nested = true }
      }
      child-states.push(prev-c)
      continue
    }

    any-child-changed = true
    let c-env = project(child-env, c.watch)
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
      let (pub, st) = eval-node-pruned(c.box, c-env, prev-c, sub-changed)
      if pub != none {
        publics.push(pub)
        if type(pub) == array { nested = true }
      }
      child-states.push(st)
    }
  }

  let signals = if nested { flatten-signals(publics) } else { publics }
  let (pub, view) = if not any-child-changed and self-ctx == prev.ctx {
    (prev.public, prev.view)
  } else if node.measure == none {
    (none, none)
  } else {
    let res = tracker.eval-measure(node.measure, self-ctx, signals)
    let p = if res == none { none } else { res.at(0) }
    let v = if res == none { none } else { res.at(1) }
    if node.managed {
      p = (type: "frame", kind: node.name, key: (node.name, node.rel-id), path: (), signal: p, sys: (:))
    }
    (p, v)
  }

  let st = if node.draws {
    metadata((ctx: self-ctx, public: pub, view: view, children: child-states))
  } else {
    none
  }
  (pub, st)
}

#let eval-root-pruned(induced, env, prev-states, changed) = {
  if prev-states == none { return eval-root-comemo(induced, env) }
  let publics = ()
  let nested = false
  let states = ()
  for (i, c) in induced.enumerate() {
    if c == none {
      states.push(none)
      continue
    }
    let prev-c = prev-states.at(i)
    let sub-changed = if prev-c != none { intersect-slice(changed, c.watch-dict) } else { changed }
    if prev-c != none and sub-changed == none {
      let prev-pub = if c.leaf { prev-c.public } else { prev-c.value.public }
      if prev-pub != none {
        publics.push(prev-pub)
        if type(prev-pub) == array { nested = true }
      }
      states.push(prev-c)
      continue
    }
    let c-env = project(env, c.watch)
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
      let (pub, st) = eval-node-pruned(c.box, c-env, prev-c, sub-changed)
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
// PHASE 2: HIERARCHICAL BOXED CONSTRUCT (O(k log N) VIA COMEMO!)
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
  let outputs = ()
  for ch in skel.children { outputs.push(construct-root(ch, root-states)) }
  (skel.assemble)(outputs)
}
