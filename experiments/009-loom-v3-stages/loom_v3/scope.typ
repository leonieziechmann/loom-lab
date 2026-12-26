// ==============================================================================
//  Loom v3 Prototype · Declarative Two-Context `scope` DSL (extended with Pre & Link)
// ==============================================================================

#let _norm-path(args) = {
  if args.len() == 1 and type(args.at(0)) == array { return args.at(0) }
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

// --- Instructions ---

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

#let empty = (__scope: true, self-ops: (), put-ops: (), uses-store: false)

#let _uses-store-src(src) = {
  if type(src) != dictionary or "__src" not in src { return false }
  if src.__src == "store" { return true }
  if src.__src == "compute" { return src.sources.any(_uses-store-src) }
  false
}

#let build(..args) = {
  let flat = ()
  for item in args.pos() {
    if item == none { continue }
    if type(item) == array { flat += item } else { flat.push(item) }
  }
  if flat.len() == 0 { return empty }
  let self-ops = ()
  let put-ops = ()
  let uses-store = false
  for op in flat {
    if op == none { continue }
    if op.op == "get" {
      self-ops.push(op)
    } else if op.op == "bind" {
      if _uses-store-src(op.value) { uses-store = true }
      self-ops.push(op)
    } else if op.op == "put" {
      if _uses-store-src(op.value) { uses-store = true }
      put-ops.push(op)
    } else if op.op == "drop" {
      put-ops.push(op)
    }
  }
  (__scope: true, self-ops: self-ops, put-ops: put-ops, uses-store: uses-store)
}
