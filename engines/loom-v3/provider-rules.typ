// ==============================================================================
//  Loom v3 · Provider Rules Block-DSL (`import provider.rules as p`)
// ==============================================================================
// Injects synthetic data across all 4 Loom v3 channels for isolated unit testing
// & Storybook-style component previews — with automatic schema validation!

#import "schema.typ": schema-name

/// Composes/inherits rules from one or more existing provider presets.
#let use(..presets) = {
  let out = ()
  for pr in presets.pos() {
    if pr != none and type(pr) == dictionary and "__provider" in pr {
      out += pr.rules
    }
  }
  out
}

/// Simulates the direct parent motif schema (and optional ancestor chain) so
/// `r.parents(...)` and `r.inside(...)` behave realistically in isolated tests!
#let parent(sch, ancestors: ()) = (
  (op: "parent", schema: sch, kind: schema-name(sch), ancestors: ancestors.map(schema-name)),
)

/// Injects downward `scope` context entries (merged deeply in order).
#let scope(values) = (
  (op: "scope", values: values),
)

/// Injects a synthetic sibling/peer link target (`pre.link` / `pre.links`).
/// Validated against `sch`'s `r.public` pattern unless `raw: true`!
/// Set `partial: true` to supply only the subset of fields needed by the test.
#let link(sch, id-val, signal, raw: false, partial: false) = (
  (op: "link", schema: sch, kind: schema-name(sch), id: id-val, signal: signal, raw: raw, partial: partial),
)

/// Injects synthetic `pre` counter / seen-channel initial states.
#let pre(counters: (:), seen: (:)) = (
  (op: "pre", counters: counters, seen: seen),
)

/// Injects a synthetic `post` signal (`post.one`, `post.all`, `post.by-id`, `post.ancestor`, `post.scan`).
/// Validated against `sch`'s `r.public` pattern unless `raw: true`!
/// Set `partial: true` to supply only the fields your component reads (still type-checked!).
#let post(sch, signal, id: none, scope: none, raw: false, partial: false) = (
  (
    op: "post",
    schema: sch,
    kind: schema-name(sch),
    id: id,
    scope: if scope == none { none } else { schema-name(scope) },
    signal: signal,
    raw: raw,
    partial: partial,
  ),
)

/// Injects a synthetic child signal into the container under test (or via `provider.child(...)`).
#let child(sch, signal, id: none, raw: false, partial: false) = (
  (op: "child", schema: sch, kind: schema-name(sch), id: id, signal: signal, raw: raw, partial: partial),
)
