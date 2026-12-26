// ==============================================================================
//  Loom v3 · Pre-Compiled Two-Context `scope` Bytecode-DSL
// ==============================================================================
// Extends `comemo-scope` v2 with:
//   - `from-pre(key)` & `from-link(key)` sources (for Pre-Signals & WCC Links)
//   - Full 3+-level `get(a, b, c, into: auto)` nested dict construction (fixes v2 Befund 19!)
//   - Static `watch`, `shadowed`, `raw-self`, `uses-store`, `compiled-watch`

#let _norm-path(args) = {
  let n = args.len()
  if n == 1 {
    let a = args.at(0)
    if type(a) == str { return args }
    if type(a) == array {
      assert(a.len() >= 1, message: "scope path must be non-empty strings, got ()")
      for k in a {
        assert(type(k) == str, message: "scope path must be non-empty strings, got " + repr(a))
      }
      return a
    }
    panic("scope path must be non-empty strings, got " + repr(args))
  }
  assert(n >= 1, message: "scope path must be non-empty strings, got ()")
  for k in args {
    assert(type(k) == str, message: "scope path must be non-empty strings, got " + repr(args))
  }
  args
}

// --- Value Sources ---

#let from(..path, default: none) = (__src: "from", path: _norm-path(path.pos()), default: default)
#let from-pre(key, default: none) = (__src: "pre", key: key, default: default)
#let from-link(key, default: none) = (__src: "link", key: key, default: default)
#let from-store(default: none) = (__src: "store", default: default)

#let compute(..args) = {
  let pos = args.pos()
  assert(pos.len() >= 2 and type(pos.last()) == function, message: "scope.compute expects (..sources, fn)")
  (__src: "compute", sources: pos.slice(0, -1), fn: pos.last())
}

#let demand(ctx) = ctx.at("demand", default: (:))

/// Zero-boilerplate Leaf parameter resolver:
///   - When `param != auto`: returns `coerce(param)` (or `param`)
///   - When `param == auto`: inherits `ctx.at(key)` (or nested path `("a", "b")`), falling back to `default` on `none`
#let resolve(param, ctx, key, default: none, coerce: none) = {
  if param != auto {
    if coerce != none { coerce(param) } else { param }
  } else {
    let v = if type(key) == array {
      let cur = ctx
      for k in key {
        if type(cur) == dictionary { cur = cur.at(k, default: none) } else { cur = none; break }
      }
      cur
    } else {
      ctx.at(key, default: none)
    }
    if v == none { default } else { v }
  }
}

// --- Bytecode Instructions ---

#let get(..path, into: auto, default: none) = ((op: "get", path: _norm-path(path.pos()), into: into, default: default),)
#let bind(key, value) = ((op: "bind", key: key, value: value),)
#let put(key, value) = ((op: "put", key: key, value: value),)
#let drop(key) = ((op: "drop", key: key),)

#let derive(key, value, default: none) = {
  if value == auto {
    (
      (op: "get", path: (key,), into: key, default: default),
      (op: "put", key: key, value: from(key, default: default)),
    )
  } else {
    (
      (op: "bind", key: key, value: value),
      (op: "put", key: key, value: value),
    )
  }
}

// --- Static Bytecode Compiler (`scope.build` / `scope.empty`) ---

#let empty = (
  __scope: true,
  self-ops: (),
  put-ops: (),
  watch: (:),
  shadowed: (),
  uses-store: false,
  raw-self: true,
  compiled-watch: none,
)

#let _add-path(w, p) = {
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

#let _scan-source(src, w, uses-store) = {
  if type(src) != dictionary or "__src" not in src { return (w, uses-store) }
  let kind = src.__src
  if kind == "from" { return (_add-path(w, src.path), uses-store) }
  if kind == "store" { return (w, true) }
  if kind == "compute" {
    let ww = w
    let us = uses-store
    for s in src.sources { (ww, us) = _scan-source(s, ww, us) }
    return (ww, us)
  }
  (w, uses-store)
}

#let _compile-watch-map(w) = {
  if w.len() == 0 { return none }
  let arr = ()
  for (k1, spec) in w {
    if spec == true { arr.push((k1, none)) } else { arr.push((k1, spec.keys())) }
  }
  arr
}

#let _compile-ops(raw) = {
  if raw == none or raw == () { return empty }
  if type(raw) == dictionary and "__scope" in raw { return raw }
  assert(
    type(raw) == array or (type(raw) == dictionary and "op" in raw),
    message: "loom-v3 expects scope.build(...) or bytecode block, got " + repr(type(raw)),
  )
  let ops = if type(raw) == array { raw } else { (raw,) }
  let self-ops = ()
  let put-ops = ()
  let watch = (:)
  let shadowed = ()
  let uses-store = false
  let raw-self = true

  for op in ops {
    if op == none { continue }
    let kind = op.op
    if kind == "get" {
      watch = _add-path(watch, op.path)
      if op.into != auto or op.default != none or op.path.len() > 2 { raw-self = false }
      self-ops.push(op)
    } else if kind == "bind" {
      raw-self = false
      (watch, uses-store) = _scan-source(op.value, watch, uses-store)
      self-ops.push(op)
    } else if kind == "put" {
      shadowed.push(op.key)
      (watch, uses-store) = _scan-source(op.value, watch, uses-store)
      put-ops.push(op)
    } else if kind == "drop" {
      shadowed.push(op.key)
      put-ops.push(op)
    } else {
      panic("loom-v3: unknown scope bytecode op " + repr(op))
    }
  }

  (
    __scope: true,
    self-ops: self-ops,
    put-ops: put-ops,
    watch: watch,
    shadowed: shadowed,
    uses-store: uses-store,
    raw-self: raw-self,
    compiled-watch: _compile-watch-map(watch),
  )
}

#let build(..args) = {
  let pos = args.pos()
  let n = pos.len()
  if n == 0 { return empty }
  if n == 1 { return _compile-ops(pos.at(0)) }
  let flat = ()
  for item in pos {
    if item == none { continue }
    if type(item) == array { flat += item } else { flat.push(item) }
  }
  _compile-ops(flat)
}

#let compile-scope(raw-scope) = _compile-ops(raw-scope)
