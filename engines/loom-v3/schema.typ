// ==============================================================================
//  Loom v3 · Typed Schemas (Block-DSL + Matcher Integration + Zero Release Cost)
// ==============================================================================
// Preferred Dev-QoL syntax:
//   #let LineItems = schema.schema("line-items", {
//     import schema.rules as r
//     r.parents(InvoiceRoot)
//     r.cardinality(max: 1, per: InvoiceRoot)
//     r.public((total: (net: decimal, gross: decimal)), strict: true)
//   })
//
// Also stays 100% backward-compatible with legacy kwargs `schema("x", parents: ..., f: int)`
// and exposes `__fields` so `agg` / `post` keep static compile-time field checking.

#import "schema-rules.typ" as rules
#import "matcher.typ" as m

#let _extract-record-fields(pat) = {
  if type(pat) != dictionary { return (:) }
  if pat.at("__loom_matcher_sig__", default: none) == "loom-matcher-v1-7600d448" {
    if pat.type == "matcher-record" and type(pat.fields) == dictionary {
      return pat.fields
    }
    return (:)
  }
  pat
}

#let schema(name, ..args) = {
  let pos = args.pos()
  let named = args.named()

  let is-root = false
  let parents = none
  let inside = ()
  let not-inside = ()
  let allowed-children = none
  let max-depth = none
  let cardinalities = ()
  let id-rule = none
  let public-rule = none
  let view-rule = none
  let context-rule = none
  let provides-rule = none
  let invariants = ()
  let doc-text = none
  let fspecs = (:)

  // 1. Block-DSL rules array: `schema("name", { import schema.rules as r; ... })`
  if pos.len() > 0 {
    let raw = ()
    for item in pos {
      if item == none { continue }
      if type(item) == array { raw += item } else { raw.push(item) }
    }
    for rl in raw {
      if rl == none { continue }
      let op = rl.op
      if op == "root"        { is-root = true }
      else if op == "parents" {
        parents = if parents == none { rl.kinds } else { parents + rl.kinds }
      }
      else if op == "inside"      { inside += rl.kinds }
      else if op == "not-inside"  { not-inside += rl.kinds }
      else if op == "children" {
        allowed-children = if allowed-children == none { rl.kinds } else { allowed-children + rl.kinds }
      }
      else if op == "max-depth"   { max-depth = rl.max }
      else if op == "cardinality" { cardinalities.push(rl) }
      else if op == "id"          { id-rule = rl }
      else if op == "public" {
        public-rule = rl
        fspecs = _extract-record-fields(rl.pattern)
      }
      else if op == "view"        { view-rule = rl }
      else if op == "expects"     { context-rule = rl }
      else if op == "provides"    { provides-rule = rl }
      else if op == "invariant"   { invariants.push(rl) }
      else if op == "doc"         { doc-text = rl.text }
      else { panic("schema `" + name + "`: unknown rule op `" + repr(op) + "`") }
    }
  }

  // 2. Legacy named-arg compatibility: `schema("x", parents: ..., a: int)`
  if named.len() > 0 {
    let np = named.at("parents", default: none)
    if np != none {
      let arr = if type(np) == array { np } else { (np,) }
      let ks = arr.map(x => if type(x) == dictionary and "__schema" in x { x.__name } else { x })
      parents = if parents == none { ks } else { parents + ks }
    }
    let lf = (:)
    for (k, v) in named {
      if k != "parents" { lf.insert(k, v) }
    }
    if lf.len() > 0 {
      fspecs = fspecs + lf
      if public-rule == none {
        public-rule = (op: "public", pattern: lf, strict: false, optional: true)
      }
    }
  }

  let out = (
    __schema: true,
    __name: name,
    __root: is-root,
    __parents: parents,
    __inside: inside,
    __not-inside: not-inside,
    __children: allowed-children,
    __max-depth: max-depth,
    __cardinalities: cardinalities,
    __id: id-rule,
    __public: public-rule,
    __view: view-rule,
    __context: context-rule,
    __provides: provides-rule,
    __invariants: invariants,
    __doc: doc-text,
    __fields: fspecs,
  )
  for fname in fspecs.keys() {
    if not fname.starts-with("__") {
      out.insert(fname, (__sfield: true, schema: name, field: fname))
    }
  }
  out
}

#let schema-name(x) = {
  if x == none { return none }
  if type(x) == dictionary and "__schema" in x { return x.__name }
  if type(x) == str { return x }
  panic("Expected a schema or kind string, got " + repr(x))
}

#let schema-parents(x) = {
  if x == none or type(x) != dictionary or "__schema" not in x { return none }
  x.__parents
}

/// Validates a motif's `public` signal against its schema using `matcher.explain`.
/// Returns an array of formatted error strings (used by fast `engine.typ` debug mode).
#let validate-public(sch, pub) = {
  if sch == none or type(sch) != dictionary or "__schema" not in sch { return () }
  let rule = sch.at("__public", default: none)
  if rule == none { return () }
  if pub == none {
    if rule.at("optional", default: true) { return () }
    return ("Schema `" + sch.__name + "` requires a `public` signal, got `none`",)
  }
  let errs = m.explain(pub, rule.pattern, path: sch.__name + ".public", strict: rule.strict)
  errs.map(e => e.path + ": " + e.reason + " (expected " + e.expected + ", got " + e.actual + ")")
}
