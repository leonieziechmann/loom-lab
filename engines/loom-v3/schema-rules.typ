// ==============================================================================
//  Loom v3 · Schema Rules Block-DSL (`import schema.rules as r`)
// ==============================================================================
// Every rule returns a 1-element array `((op: ...),)` so Typst joins them
// seamlessly inside `{ ... }` blocks without commas (same idiom as `mutator`).

#let _to-name(x) = {
  if x == none { return none }
  if type(x) == dictionary and "__schema" in x { return x.__name }
  if type(x) == str { return x }
  panic("schema.rules: expected schema or kind string, got " + repr(x))
}

#let _to-names(xs) = xs.map(_to-name).filter(x => x != none)

// --- Structural & Hierarchy Rules (unifies all Loom v0.1.1 guards!) ---

/// Motif must be at the root of the Loom tree (no parent motif).
#let root() = ((op: "root"),)

/// Allowed direct parent schemas/kinds (replaces `assert-direct-parent` & `__parent` hack).
#let parents(..xs) = ((op: "parents", kinds: _to-names(xs.pos())),)

/// Motif must be nested somewhere inside at least one of these ancestor schemas.
#let inside(..xs) = ((op: "inside", kinds: _to-names(xs.pos())),)

/// Motif must NOT be nested inside any of these ancestor schemas.
#let not-inside(..xs) = ((op: "not-inside", kinds: _to-names(xs.pos())),)

/// Whitelist of allowed direct child motif schemas.
#let children(..xs) = ((op: "children", kinds: _to-names(xs.pos())),)

/// Maximum allowed nesting depth in the motif tree (root = 0).
#let max-depth(n) = ((op: "max-depth", max: n),)

/// Cardinality constraint per enclosing scope (or whole document when `per: none`).
/// Example: `r.cardinality(max: 1, per: InvoiceRoot)`
#let cardinality(min: 0, max: none, per: none) = (
  (op: "cardinality", min: min, max: max, per: _to-name(per)),
)

/// ID requirement & optional matcher pattern (e.g. `r.id(required: true, str)`).
#let id(pattern: str, required: true, unique: true) = (
  (op: "id", pattern: pattern, required: required, unique: unique),
)

// --- Matcher-Based Data Contract Rules ---

/// Matcher pattern for the motif's upward `public` signal.
#let public(pattern, strict: false, optional: false) = (
  (op: "public", pattern: pattern, strict: strict, optional: optional),
)

/// Matcher pattern for the motif's private `view` (`measure -> draw`).
#let view(pattern, strict: false) = (
  (op: "view", pattern: pattern, strict: strict),
)

/// Matcher pattern for the motif's incoming `self-ctx` (replaces manual `ensure(..., panic)`).
#let expects(pattern, strict: false) = (
  (op: "expects", pattern: pattern, strict: strict),
)

/// Matcher pattern documenting & checking context keys guaranteed to children (`child-env`).
#let provides(pattern, strict: false) = (
  (op: "provides", pattern: pattern, strict: strict),
)

/// Domain invariant checked in Dev mode: `fn(ctx, pub, view) -> bool`.
#let invariant(name, fn) = (
  (op: "invariant", name: name, fn: fn),
)

/// Optional documentation description shown in Dev Inspector & Graph legends.
#let doc(text) = ((op: "doc", text: text),)
