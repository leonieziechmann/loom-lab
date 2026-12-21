// ==============================================================================
//  Loom v2 · Minimal Declarative `scope` Bytecode-DSL (with `scope.build`)
// ==============================================================================
// Each motif declares a pre-compiled bytecode program (`scope.build({ ... })`)
// producing two distinct contexts:
//   - `self-ctx`  : minimal context for this motif's own `measure` & `draw`
//   - `child-env` : context passed to children (shadowed keys stripped upward)
//
// Instructions return 1-element arrays so `{ op1; op2; ... }` joins cleanly.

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

/// Reads `path` from the incoming parent/global environment.
#let from(..path, default: none) = (
  __src: "from",
  path: _norm-path(path.pos()),
  default: default,
)

/// Reads this motif's local store (enables local mini-fixpoint inside `eval-box`).
#let from-store(default: none) = (
  __src: "store",
  default: default,
)

/// Derives a value from declared tiny sources via trailing `fn(..vals)`.
#let compute(..args) = {
  let pos = args.pos()
  assert(
    pos.len() >= 2 and type(pos.last()) == function,
    message: "scope.compute expects (..sources, fn), got " + repr(pos),
  )
  (
    __src: "compute",
    sources: pos.slice(0, -1),
    fn: pos.last(),
  )
}

/// Reads the static document-wide demand map passed to `injector`.
#let demand(ctx) = ctx.at("demand", default: (:))

// --- Bytecode Instructions ---

/// Reads `path` from incoming env into `self-ctx`.
#let get(..path, into: auto, default: none) = {
  let p = _norm-path(path.pos())
  ((op: "get", path: p, into: into, default: default),)
}

/// Binds a static or source-driven key in `self-ctx` only.
#let bind(key, value) = (
  (op: "bind", key: key, value: value),
)

/// Sets a static or source-driven key in `child-env` only (shadows `key` upward).
#let put(key, value) = (
  (op: "put", key: key, value: value),
)

/// Removes `key` from `child-env` and blocks watching `key` upward.
#let drop(key) = (
  (op: "drop", key: key),
)

/// Sets `key` in both `self-ctx` and `child-env`.
/// `value: auto` inherits `key` from parent env; any other value creates zero upward watch.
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

/// Pre-compiled empty scope constant (zero Phase-0 compilation cost).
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
  if type(src) != dictionary or "__src" not in src {
    return (w, uses-store)
  }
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
    if spec == true {
      arr.push((k1, none))
    } else {
      arr.push((k1, spec.keys()))
    }
  }
  arr
}

#let _compile-ops(raw) = {
  if raw == none or raw == () { return empty }
  if type(raw) == dictionary and "__scope" in raw { return raw }
  assert(
    type(raw) == array or (type(raw) == dictionary and "op" in raw),
    message: "comemo-scope expects a scope.build(...) or bytecode block (no closure scopes), got " + repr(type(raw)),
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
      if op.into != auto or op.default != none { raw-self = false }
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
      panic("comemo-scope: unknown scope bytecode op " + repr(op))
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

/// Builds and pre-compiles a declarative scope once for zero-cost reuse across
/// motif instances:
///   `let sc = scope.build({ scope.get("scale"); scope.get("discount") })`
///   `scope.build(scope.get("a"), scope.put("b", 1))`
///   `scope.build()` -> `scope.empty`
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

/// Internal Phase-0 fallback (fast-paths already-built scopes in O(1)).
#let compile-scope(raw-scope) = _compile-ops(raw-scope)
