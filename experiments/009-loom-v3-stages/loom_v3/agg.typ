// ==============================================================================
//  Loom v3 Prototype · Declarative Schema-Based `aggregate` DSL (Bottom-Up!)
// ==============================================================================
// Symmetric counterpart to `scope.build(...)`:
//   - Filters children strictly by Schema (eliminates foreign package interference Q!)
//   - Validates cardinality (`one` asserts len <= 1, `optional: false` asserts len == 1)
//   - Projects only requested fields (`only:` -> better comemo caching on parent!)
//   - Supports associative reductions (`sum`, `max`) -> directly maps to B=8 chunk folding!
//   - Supports `.compute(...)` middle ground for arbitrary custom aggregation!

#import "schema.typ": schema-name

#let _check-field(sch, field) = {
  if field != none and type(sch) == dictionary and sch.at("__schema", default: false) {
    assert(
      field in sch.__fields,
      message: "agg: schema `" + sch.__name + "` has no field `" + field + "` (declared: " + repr(sch.__fields.keys()) + ")",
    )
  }
}

/// Expects at most 1 child signal of `sch` (asserts `len <= 1`, or `== 1` if `optional: false`).
#let one(sch, field: none, into: auto, optional: true, default: none, only: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "one", kind: name, field: field, into: if into == auto { name } else { into }, optional: optional, default: default, only: only),)
}

/// Collects all child signals of `sch` (optionally projecting `field` or `only: (...)` fields).
#let many(sch, field: none, into: auto, only: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "many", kind: name, field: field, into: if into == auto { name + "s" } else { into }, only: only),)
}

/// Associative sum over `sch.field` (candidate for O(log N) B=8 chunk pre-reduction!).
#let sum(sch, field, into: auto, default: 0) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "sum", kind: name, field: field, into: if into == auto { field } else { into }, default: default),)
}

/// Associative max over `sch.field` (candidate for O(log N) B=8 chunk pre-reduction!).
#let max(sch, field, into: auto, default: 0) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "max", kind: name, field: field, into: if into == auto { field } else { into }, default: default),)
}

/// Indexes child signals of `sch` into a dictionary keyed by `key-field` (optional value `field`).
#let by-id(sch, key: "id", field: none, into: auto) = {
  _check-field(sch, key)
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "by-id", kind: name, key: key, field: field, into: if into == auto { name + "-map" } else { into }),)
}

/// Hybrid `.compute(...)`: declarative schema source(s) + arbitrary Typst function!
#let compute(..args, into: none) = {
  let pos = args.pos()
  assert(pos.len() >= 2 and type(pos.last()) == function, message: "agg.compute expects (..ops, fn, into: name)")
  assert(into != none, message: "agg.compute requires `into: \"key\"`")
  let srcs = ()
  for item in pos.slice(0, -1) {
    if type(item) == array { srcs += item } else { srcs.push(item) }
  }
  ((op: "compute", sources: srcs, fn: pos.last(), into: into),)
}

#let empty = (__agg: true, ops: (), kinds: ())

#let build(..args) = {
  let ops = ()
  let kinds = ()
  for item in args.pos() {
    if item == none { continue }
    let list = if type(item) == array { item } else { (item,) }
    for op in list {
      if op == none { continue }
      ops.push(op)
      if op.op == "compute" {
        for s in op.sources { if s.kind not in kinds { kinds.push(s.kind) } }
      } else if op.kind not in kinds {
        kinds.push(op.kind)
      }
    }
  }
  if ops.len() == 0 { return empty }
  (__agg: true, ops: ops, kinds: kinds)
}
