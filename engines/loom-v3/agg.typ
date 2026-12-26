// ==============================================================================
//  Loom v3 · Pre-Compiled Schema-Based `aggregate` DSL (Bottom-Up!)
// ==============================================================================
// Symmetric counterpart to `scope.build(...)`:
//   - Zero closures in hot evaluation loops (`engine.typ` iterates `ops` directly!)
//   - Static field validation against declared `schema` at build time
//   - Upward field projection (`only: (...)`) -> `comemo` firewall against unrelated child edits!
//   - Static `fold-spec` detection for pure associative `sum`/`max` -> enables B=8 chunk pre-folding!
//   - `.compute(...)` middle ground for arbitrary custom financial/domain logic.

#import "schema.typ": schema-name

#let _check-field(sch, field) = {
  if field != none and type(sch) == dictionary and "__schema" in sch {
    assert(
      field in sch.__fields,
      message: "agg: schema `" + sch.__name + "` has no field `" + field + "` (declared: " + repr(sch.__fields.keys()) + ")",
    )
  }
}

#let one(sch, field: none, into: auto, optional: true, default: none, only: none) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "one", kind: name, field: field, into: if into == auto { name } else { into }, optional: optional, default: default, only: only),)
}

#let many(sch, field: none, into: auto, only: none, tagged: false) = {
  if type(sch) == array {
    for s in sch { _check-field(s, field) }
    let names = sch.map(schema-name)
    let def-into = names.join("-") + "s"
    return ((op: "many", kind: none, kinds: names, field: field, into: if into == auto { def-into } else { into }, only: only, tagged: tagged),)
  }
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "many", kind: name, kinds: none, field: field, into: if into == auto { name + "s" } else { into }, only: only, tagged: tagged),)
}

#let sum(sch, field, into: auto, default: 0) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "sum", kind: name, field: field, into: if into == auto { field } else { into }, default: default),)
}

#let max(sch, field, into: auto, default: 0) = {
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "max", kind: name, field: field, into: if into == auto { field } else { into }, default: default),)
}

#let by-id(sch, key: "id", field: none, into: auto) = {
  _check-field(sch, key)
  _check-field(sch, field)
  let name = schema-name(sch)
  ((op: "by-id", kind: name, key: key, field: field, into: if into == auto { name + "-map" } else { into }),)
}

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

#let empty = (
  __agg: true,
  ops: (),
  kinds: (),
  single-kind: none,
  associative: false,
  fold-ops: (),
  only-by-kind: none,
)

#let _collect-kinds(op, kinds) = {
  if op.op == "compute" {
    let ks = kinds
    for s in op.sources { ks = _collect-kinds(s, ks) }
    return ks
  }
  if op.at("kinds", default: none) != none {
    let ks = kinds
    for k in op.kinds { if k not in ks { ks.push(k) } }
    return ks
  }
  if op.kind not in kinds { return kinds + (op.kind,) }
  kinds
}

/// Pre-compiles `agg.build(...)` once (hoistable to module top-level for O(1) reuse!).
/// Computes `fold-ops` (if all ops are pure associative `sum`/`max` for B=8 chunk pre-folding)
/// and `only-by-kind` (for early upward field projection inside B=8 chunks!).
#let build(..args) = {
  let ops = ()
  let kinds = ()
  for item in args.pos() {
    if item == none { continue }
    let list = if type(item) == array { item } else { (item,) }
    for op in list {
      if op == none { continue }
      ops.push(op)
      kinds = _collect-kinds(op, kinds)
    }
  }
  if ops.len() == 0 { return empty }

  // Detect pure associative reductions (`sum` / `max`) for O(log N) chunk pre-folding!
  let all-assoc = true
  let fold-ops = ()
  for op in ops {
    if op.op == "sum" or op.op == "max" {
      fold-ops.push((op: op.op, kind: op.kind, field: op.field, default: op.default))
    } else {
      all-assoc = false
    }
  }

  // Compute safe upward field projection per kind (if every consumer of `kind` specifies `field` or `only`)
  let proj = (:)
  let check-proj(op, p) = {
    if op.op == "compute" {
      let cur = p
      for s in op.sources { cur = check-proj(s, cur) }
      return cur
    }
    let ks = if op.at("kinds", default: none) != none { op.kinds } else { (op.kind,) }
    let req = if op.op == "by-id" {
      if op.field != none { (op.key, op.field) } else { true }
    } else if op.at("field", default: none) != none {
      (op.field,)
    } else if op.at("only", default: none) != none {
      op.only
    } else {
      true
    }
    let out = p
    for k in ks {
      let cur = out.at(k, default: ())
      if cur == true { continue }
      if req == true {
        out.insert(k, true)
      } else {
        let merged = cur
        for f in req { if f not in merged { merged.push(f) } }
        out.insert(k, merged)
      }
    }
    out
  }
  for op in ops { proj = check-proj(op, proj) }
  // Only retain kinds that actually project a strict subset of fields (array, not `true`)
  let only-by-kind = (:)
  for (k, v) in proj {
    if type(v) == array and v.len() > 0 { only-by-kind.insert(k, v) }
  }

  (
    __agg: true,
    ops: ops,
    kinds: kinds,
    single-kind: if kinds.len() == 1 { kinds.at(0) } else { none },
    associative: all-assoc,
    fold-ops: if all-assoc { fold-ops } else { () },
    only-by-kind: if only-by-kind.len() > 0 { only-by-kind } else { none },
  )
}
