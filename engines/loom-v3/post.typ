// ==============================================================================
//  Loom v3 · Pre-Compiled Stage-3 `post` DSL (After Intertwine, Before Draw!)
// ==============================================================================
// Guaranteed acyclic! Compiles static `post-watch` descriptors at build time so
// Phase 2 (`construct-box`) slices `post-env` per subtree — preserving 100% O(1)
// `comemo` hits on unrelated subtrees & peers during `typst watch`!

#import "schema.typ": schema-name

#let _check-field(sch, field) = {
  if field != none and type(sch) == dictionary and "__schema" in sch {
    assert(
      field in sch.__fields,
      message: "post: schema `" + sch.__name + "` has no field `" + field + "` (declared: " + repr(sch.__fields.keys()) + ")",
    )
  }
}

#let one(sch, field: none, scope: none, into: auto, default: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  let sc = if scope == none { none } else { schema-name(scope) }
  let key = "one:" + name + ":" + (if field == none { "*" } else { field }) + ":" + (if sc == none { "*" } else { sc })
  ((op: "one", kind: name, field: field, scope: sc, key: key, into: if into == auto { if field != none { field } else { name } } else { into }, default: default),)
}

#let all(sch, field: none, scope: none, only: none, into: auto) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  let sc = if scope == none { none } else { schema-name(scope) }
  let key = "all:" + name + ":" + (if field == none { "*" } else { field }) + ":" + (if sc == none { "*" } else { sc })
  ((op: "all", kind: name, field: field, scope: sc, only: only, key: key, into: if into == auto { name + "s" } else { into }),)
}

#let ancestor(sch, field: none, into: auto, default: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  let key = "anc:" + name + ":" + (if field == none { "*" } else { field })
  ((op: "ancestor", kind: name, field: field, scope: name, key: key, into: if into == auto { if field != none { field } else { name } } else { into }, default: default),)
}

#let by-id(sch, id-val, field: none, scope: none, into: auto, default: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  let sc = if scope == none { none } else { schema-name(scope) }
  let key = "id:" + name + ":" + str(id-val) + ":" + (if field == none { "*" } else { field })
  ((op: "by-id", kind: name, id: id-val, field: field, scope: sc, key: key, into: if into == auto { if field != none { field } else { name } } else { into }, default: default),)
}

#let scan(sch, field, init: 0, step: (acc, v) => acc + v, read: "after", scope: none, into: "scan") = {
  _check-field(sch, field)
  let name = schema-name(sch)
  let sc = if scope == none { none } else { schema-name(scope) }
  let key = "scan:" + name + ":" + field + ":" + (if sc == none { "*" } else { sc })
  ((op: "scan", kind: name, field: field, init: init, step: step, read: read, scope: sc, key: key, into: into),)
}

#let seen-list(channel, into: "used") = (
  (op: "seen-list", channel: channel, key: "seen:" + channel, into: into),
)

#let compute(..args, into: none) = {
  let pos = args.pos()
  assert(pos.len() >= 2 and type(pos.last()) == function, message: "post.compute expects (..ops, fn, into: name)")
  assert(into != none, message: "post.compute requires `into: \"key\"`")
  let srcs = ()
  for item in pos.slice(0, -1) {
    if type(item) == array { srcs += item } else { srcs.push(item) }
  }
  ((op: "compute", sources: srcs, fn: pos.last(), into: into),)
}

#let empty = (
  __post: true,
  ops: (),
  reqs: (:),
  keys: (),
  has-scan: false,
)

#let _collect-reqs(op, reqs) = {
  if op.op == "compute" {
    let r = reqs
    for s in op.sources { r = _collect-reqs(s, r) }
    return r
  }
  let r = reqs
  r.insert(op.key, op)
  r
}

#let build(..args) = {
  let ops = ()
  let reqs = (:)
  let has-scan = false
  for item in args.pos() {
    if item == none { continue }
    let list = if type(item) == array { item } else { (item,) }
    for op in list {
      if op == none { continue }
      ops.push(op)
      reqs = _collect-reqs(op, reqs)
      if op.op == "scan" { has-scan = true }
      if op.op == "compute" {
        for s in op.sources { if s.op == "scan" { has-scan = true } }
      }
    }
  }
  if ops.len() == 0 { return empty }
  (
    __post: true,
    ops: ops,
    reqs: reqs,
    keys: reqs.keys(),
    has-scan: has-scan,
  )
}
