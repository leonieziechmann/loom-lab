// ==============================================================================
//  Loom v3 Prototype · Stage 3 `post` Signals (After Intertwine, Before Draw!)
// ==============================================================================
// Runs strictly AFTER `intertwine` (so ALL `public` signals exist -> guaranteed acyclic!):
//   - `post.one(Schema, field, in: ..., into:)`     : Peer broadcast (e.g. LineItems.total -> payment-goal!)
//   - `post.all(Schema, field, in: ..., into:)`     : Scatter-gather list (e.g. all Aufgaben -> Deckblatt!)
//   - `post.ancestor(Schema, field, into:)`         : Feedback into leaves (e.g. Klausur.total -> %!)
//   - `post.by-id(Schema, id, field, into:)`        : Cross-reference lookup by ID
//   - `post.scan(Schema, field, init:, step:, ...)` : Running scan over computed intertwine values (Ledger!)
//   - `post.seen-list(channel, into:)`              : All unique keys recorded by `pre.seen`
//   - `post.compute(..ops, fn, into:)`              : Glass-box sources + free Typst logic!

#import "schema.typ": schema-name

#let _check-field(sch, field) = {
  if field != none and type(sch) == dictionary and sch.at("__schema", default: false) {
    assert(
      field in sch.__fields,
      message: "post: schema `" + sch.__name + "` has no field `" + field + "` (declared: " + repr(sch.__fields.keys()) + ")",
    )
  }
}

#let one(sch, field: none, scope: none, into: auto, default: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "one", kind: name, field: field, scope: if scope == none { none } else { schema-name(scope) }, into: if into == auto { if field != none { field } else { name } } else { into }, default: default),)
}

#let all(sch, field: none, scope: none, only: none, into: auto) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "all", kind: name, field: field, scope: if scope == none { none } else { schema-name(scope) }, only: only, into: if into == auto { name + "s" } else { into }),)
}

#let ancestor(sch, field: none, into: auto, default: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "ancestor", kind: name, field: field, into: if into == auto { if field != none { field } else { name } } else { into }, default: default),)
}

#let by-id(sch, id-val, field: none, into: auto, default: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "by-id", kind: name, id: id-val, field: field, into: if into == auto { if field != none { field } else { name } } else { into }, default: default),)
}

/// Runs an associative/sequential scan over all `sch.field` values produced in `intertwine`.
/// `read:` selects what this node receives: `"after"`, `"before"`, `"entry"`, `"exit"`, `"final"`, `"min"`, `"all"`.
#let scan(sch, field, init: 0, step: (acc, v) => acc + v, read: "after", into: "scan") = {
  _check-field(sch, field)
  ((op: "scan", kind: schema-name(sch), field: field, init: init, step: step, read: read, into: into),)
}

/// Reads the unique list of keys recorded by `pre.seen(channel, ...)`.
#let seen-list(channel, into: "used") = (
  (op: "seen-list", channel: channel, into: into),
)

/// Hybrid `.compute(...)`: declarative glass-box post-sources + arbitrary Typst fn!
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

#let empty = (__post: true, ops: ())

#let build(..args) = {
  let ops = ()
  for item in args.pos() {
    if item == none { continue }
    let list = if type(item) == array { item } else { (item,) }
    for op in list { if op != none { ops.push(op) } }
  }
  if ops.len() == 0 { return empty }
  (__post: true, ops: ops)
}
