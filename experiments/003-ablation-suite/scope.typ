// Experiment 003: Minimal `scope` Bytecode-Builder DSL (Two Contexts: `self` & `children`)
//
// Every builder function returns a 1-element array of pure data instructions so
// Typst `{ op1; op2; ... }` blocks compose cleanly into an instruction array —
// statically analyzable in Phase 0 with zero opaque closures for normal ops!

#let _norm-path(args) = {
  let p = if type(args) == array { args } else { (args,) }
  if p.len() == 1 and type(p.at(0)) == array { p = p.at(0) }
  assert(
    p.len() >= 1 and p.all(k => type(k) == str),
    message: "scope path must be non-empty strings, got " + repr(p),
  )
  p
}

// --- Value Sources (pure data descriptors) ---

/// Reads a path from the incoming parent/global environment.
#let from(..path, default: none) = (
  __src: "from",
  path: _norm-path(path.pos()),
  default: default,
)

/// Reads this motif's local store (enables local mini-fixpoint automatically!).
#let from-store(default: none) = (
  __src: "store",
  default: default,
)

/// Computes a value from one or more tiny declared sources via `fn(..vals)`.
#let compute(..sources, fn) = (
  __src: "compute",
  sources: sources.pos(),
  fn: fn,
)

/// Wraps a lazy thunk for Feature 3b (`lazy-agg`).
#let lazy(fn) = (
  __loom_lazy: true,
  fn: fn,
)

// --- Bytecode Instructions (return `(op,)` arrays for `{ ... }` composition) ---

/// Reads `path` from incoming env into `self-ctx`.
/// If `into == auto`: preserves nested path structure `(k1: (k2: val))`.
/// If `into` is a string: binds directly under `self-ctx.at(into)`.
#let get(..path, into: auto, default: none) = {
  let p = _norm-path(path.pos())
  ((op: "get", path: p, into: into, default: default),)
}

/// Binds a static or source-driven key in `self-ctx` only.
#let bind(key, value) = (
  (op: "bind", key: key, value: value),
)

/// Sets a static or source-driven key in `child-ctx` only (shadows `key` upward!).
#let put(key, value) = (
  (op: "put", key: key, value: value),
)

/// Removes `key` from `child-ctx` and blocks watching `key` upward!
#let drop(key) = (
  (op: "drop", key: key),
)

/// Sets `key` in BOTH `self-ctx` and `child-ctx`.
/// Static optimization: if `value != auto`, emits a pure static value with ZERO upward dependency!
/// If `value == auto`, inherits `key` from parent env (with `default`).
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

// --- Static Bytecode Compiler (runs ONCE per motif in Phase 0) ---

#let _add-path(w, p) = {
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

#let _scan-source(src, w, uses-store) = {
  if type(src) != dictionary or "__src" not in src {
    return (w, uses-store)
  }
  let kind = src.__src
  if kind == "from" {
    return (_add-path(w, src.path), uses-store)
  }
  if kind == "store" {
    return (w, true)
  }
  if kind == "compute" {
    let ww = w
    let us = uses-store
    for s in src.sources {
      (ww, us) = _scan-source(s, ww, us)
    }
    return (ww, us)
  }
  (w, uses-store)
}

/// Compiles a raw `scope` bytecode array (or `none` / `auto`) into a Phase-0 descriptor.
#let compile-scope(raw-scope) = {
  if raw-scope == none or raw-scope == () {
    return (
      self-ops: (),
      put-ops: (),
      watch: (:),
      shadowed: (),
      uses-store: false,
      read-all: false,
    )
  }
  if raw-scope == auto {
    return (
      self-ops: (),
      put-ops: (),
      watch: auto,
      shadowed: (),
      uses-store: false,
      read-all: true,
    )
  }
  let ops = if type(raw-scope) == array { raw-scope } else { (raw-scope,) }
  let self-ops = ()
  let put-ops = ()
  let watch = (:)
  let shadowed = ()
  let uses-store = false

  for op in ops {
    if op == none { continue }
    let kind = op.op
    if kind == "get" {
      watch = _add-path(watch, op.path)
      self-ops.push(op)
    } else if kind == "bind" {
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
      panic("unknown scope bytecode op: " + repr(op))
    }
  }

  (
    self-ops: self-ops,
    put-ops: put-ops,
    watch: watch,
    shadowed: shadowed,
    uses-store: uses-store,
    read-all: false,
  )
}
