// ==============================================================================
//  Loom v3 · Matcher (By-Example + Descriptors + Deep `explain` Diagnostics)
// ==============================================================================
// Compatible with Loom v0.1.1's `matcher.typ` (`any`, `choice`, `many`, `dict`,
// `exact`, `instance`, `match`, `case`, `switch`, `display`), extended for Dev
// QoL with:
//   - `optional(pattern)`  — allows missing dictionary key OR `none` OR `pattern`
//   - `where(pattern, fn, label:)` — refinement predicate (e.g. `> 0`)
//   - `record(fields, strict: true)` — per-record strictness control
//   - `explain(val, pattern, path:, strict:)` — deep structured error paths!

#let _SIG_KEY = "__loom_matcher_sig__"
#let _SIG_VAL = "loom-matcher-v1-7600d448"

#let _is-desc(x) = type(x) == dictionary and x.at(_SIG_KEY, default: none) == _SIG_VAL

// --- Descriptors ---

#let any() = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-any",
)

#let choice(..options) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-choice",
  options: options.pos(),
)

#let many(schema) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-many",
  schema: schema,
)

#let dict(schema) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-dict",
  schema: schema,
)

#let exact(value) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-exact",
  value: value,
)

#let instance(target) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-instance",
  target: target,
)

/// Allows a dictionary field to be omitted, `none`, or match `schema`.
#let optional(schema) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-optional",
  schema: schema,
)

/// Matches `schema` AND checks a predicate `pred(value) -> bool` (Dev refinement).
#let where(schema, pred, label: "predicate") = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-where",
  schema: schema,
  pred: pred,
  label: label,
)

/// Record pattern with explicit `strict` flag (forbids unknown extra keys when `true`).
#let record(fields, strict: true) = (
  (_SIG_KEY): _SIG_VAL,
  type: "matcher-record",
  fields: fields,
  strict: strict,
)

// --- Human-Readable Display ---

#let display(pattern) = {
  if _is-desc(pattern) {
    let t = pattern.type
    if t == "matcher-any"      { return "*" }
    if t == "matcher-exact"    { return display(pattern.value) }
    if t == "matcher-instance" { return "<" + display(pattern.target) + ">" }
    if t == "matcher-choice"   { return pattern.options.map(display).join(" | ") }
    if t == "matcher-many"     { return "array<" + display(pattern.schema) + ">" }
    if t == "matcher-dict"     { return "dict<" + display(pattern.schema) + ">" }
    if t == "matcher-optional" { return display(pattern.schema) + "?" }
    if t == "matcher-where"    { return display(pattern.schema) + " where " + pattern.label }
    if t == "matcher-record" {
      let pairs = pattern.fields.pairs().map(((k, v)) => k + ": " + display(v))
      return "(" + pairs.join(", ") + (if pattern.strict { " !strict" } else { "" }) + ")"
    }
  }
  if type(pattern) == type { return repr(pattern) }
  if type(pattern) == array {
    return "(" + pattern.map(display).join(", ") + ")"
  }
  if type(pattern) == dictionary {
    let pairs = pattern.pairs().map(((k, v)) => k + ": " + display(v))
    return "(" + pairs.join(", ") + ")"
  }
  repr(pattern)
}

#let _fmt-actual(v) = {
  let t = str(type(v))
  if v == none { return "none" }
  if type(v) in (int, float, decimal, bool, ratio, length, str) {
    return repr(v) + " (" + t + ")"
  }
  if type(v) == array { return "array[len=" + str(v.len()) + "]" }
  if type(v) == dictionary {
    let ks = v.keys()
    let shown = if ks.len() <= 5 { ks.join(", ") } else { ks.slice(0, 5).join(", ") + ", ..." }
    return "dict{" + shown + "}"
  }
  t
}

// --- Fast Boolean Match ---

#let match(value, expected, strict: false) = {
  if _is-desc(expected) {
    let t = expected.type
    if t == "matcher-any"      { return true }
    if t == "matcher-exact"    { return value == expected.value }
    if t == "matcher-instance" { return type(value) == expected.target }
    if t == "matcher-optional" { return value == none or match(value, expected.schema, strict: strict) }
    if t == "matcher-where"    { return match(value, expected.schema, strict: strict) and (expected.pred)(value) }
    if t == "matcher-choice"   { return expected.options.any(opt => match(value, opt, strict: strict)) }
    if t == "matcher-many"     { return type(value) == array and value.all(item => match(item, expected.schema, strict: strict)) }
    if t == "matcher-dict"     { return type(value) == dictionary and value.values().all(v => match(v, expected.schema, strict: strict)) }
    if t == "matcher-record"   { return match(value, expected.fields, strict: expected.strict) }
  }
  if type(expected) == type {
    return type(value) == expected or (type(value) == type and value == expected)
  }
  if type(expected) == array {
    if type(value) != array or value.len() != expected.len() { return false }
    for i in range(expected.len()) {
      if not match(value.at(i), expected.at(i), strict: strict) { return false }
    }
    return true
  }
  if type(expected) == dictionary {
    if type(value) != dictionary { return false }
    for (k, v) in expected {
      if k not in value {
        if _is-desc(v) and v.type == "matcher-optional" { continue }
        return false
      }
      if not match(value.at(k), v, strict: strict) { return false }
    }
    if strict {
      for k in value.keys() { if k not in expected { return false } }
    }
    return true
  }
  value == expected
}

// --- Deep Structured Explanation (`explain`) for Dev Type-Checking ---

/// Returns an array of mismatch objects:
///   `(path: str, expected: str, actual: str, reason: str)`
/// Empty array `()` means full match!
/// When `partial: true`, omitted dictionary keys are allowed while all provided
/// keys are still strictly type-checked (and unknown/misspelled keys are caught!).
#let explain(value, expected, path: "value", strict: false, partial: false) = {
  if _is-desc(expected) {
    let t = expected.type
    if t == "matcher-any" { return () }
    if t == "matcher-exact" {
      if value == expected.value { return () }
      return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "exact value mismatch"),)
    }
    if t == "matcher-instance" {
      if type(value) == expected.target { return () }
      return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "type mismatch"),)
    }
    if t == "matcher-optional" {
      if value == none { return () }
      return explain(value, expected.schema, path: path, strict: strict, partial: partial)
    }
    if t == "matcher-where" {
      let base = explain(value, expected.schema, path: path, strict: strict, partial: partial)
      if base.len() > 0 { return base }
      if not (expected.pred)(value) {
        return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "constraint `" + expected.label + "` failed"),)
      }
      return ()
    }
    if t == "matcher-choice" {
      if expected.options.any(opt => match(value, opt, strict: strict)) { return () }
      if partial and expected.options.any(opt => explain(value, opt, path: path, strict: strict, partial: true).len() == 0) { return () }
      if type(value) == dictionary {
        let rec-opts = expected.options.filter(o => type(o) == dictionary and (not _is-desc(o) or o.type == "matcher-record"))
        if rec-opts.len() == 1 {
          return explain(value, rec-opts.at(0), path: path, strict: strict, partial: partial)
        }
      }
      return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "no option in union matched"),)
    }
    if t == "matcher-many" {
      if type(value) != array {
        return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "expected array"),)
      }
      let errs = ()
      for (i, item) in value.enumerate() {
        let sub = explain(item, expected.schema, path: path + "[" + str(i) + "]", strict: strict, partial: partial)
        errs += sub
        if errs.len() >= 8 { break }
      }
      return errs
    }
    if t == "matcher-dict" {
      if type(value) != dictionary {
        return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "expected dictionary"),)
      }
      let errs = ()
      for (k, v) in value {
        let sub = explain(v, expected.schema, path: path + "." + k, strict: strict, partial: partial)
        errs += sub
        if errs.len() >= 8 { break }
      }
      return errs
    }
    if t == "matcher-record" {
      return explain(value, expected.fields, path: path, strict: expected.strict, partial: partial)
    }
  }

  if type(expected) == type {
    if type(value) == expected or (type(value) == type and value == expected) { return () }
    return ((path: path, expected: repr(expected), actual: _fmt-actual(value), reason: "type mismatch"),)
  }

  if type(expected) == array {
    if type(value) != array {
      return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "expected tuple of length " + str(expected.len())),)
    }
    if value.len() != expected.len() {
      return ((path: path, expected: display(expected), actual: "tuple[len=" + str(value.len()) + "]", reason: "tuple length mismatch"),)
    }
    let errs = ()
    for i in range(expected.len()) {
      errs += explain(value.at(i), expected.at(i), path: path + "[" + str(i) + "]", strict: strict, partial: partial)
    }
    return errs
  }

  if type(expected) == dictionary {
    if type(value) != dictionary {
      return ((path: path, expected: display(expected), actual: _fmt-actual(value), reason: "expected dictionary"),)
    }
    let errs = ()
    for (k, v) in expected {
      if k not in value {
        if partial or (_is-desc(v) and v.type == "matcher-optional") { continue }
        errs.push((
          path: path + "." + k,
          expected: display(v),
          actual: "<missing key>",
          reason: "missing required key `" + k + "`",
        ))
        continue
      }
      errs += explain(value.at(k), v, path: path + "." + k, strict: strict, partial: partial)
    }
    if strict or partial {
      for k in value.keys() {
        if k not in expected {
          errs.push((
            path: path + "." + k,
            expected: "<not declared in schema>",
            actual: _fmt-actual(value.at(k)),
            reason: "unexpected/misspelled key `" + k + "`",
          ))
        }
      }
    }
    return errs
  }

  if value == expected { return () }
  ((path: path, expected: repr(expected), actual: _fmt-actual(value), reason: "literal mismatch"),)
}

// --- Pattern Switch (v0.1.1 compatible) ---

#let case(pattern, transform, strict: false) = (
  (pattern: pattern, transform: transform, strict: strict),
)

#let switch(target, cases) = {
  if type(cases) != array { panic("Switch expects an array of cases.") }
  for c in cases {
    if match(target, c.pattern, strict: c.strict) {
      return if type(c.transform) == function { (c.transform)(target) } else { c.transform }
    }
  }
  none
}
