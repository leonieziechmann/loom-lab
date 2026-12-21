// Experiment 002: Hierarchical Two-Context (`get`/`put`) Motif API
// Supports arbitrary-depth paths (e.g. `("schedules", "g0", "c0", "TP 1")`),
// transparent `metadata(...)` box passing at layer boundaries (`box-watch`),
// and structural `layer-motif` nodes for balanced B-ary hierarchies.

#let _norm-path(p) = {
  if type(p) == str { (p,) } else {
    assert(
      type(p) == array and p.len() >= 1 and p.all(k => type(k) == str),
      message: "path must be a string or non-empty array of strings, got " + repr(p),
    )
    p
  }
}

/// Declares a reactive read from an arbitrary-depth path in `env`.
#let from(path, default: none, map: none) = (
  __loom_tag: "from",
  path: _norm-path(path),
  default: default,
  map: map,
)

/// Declares a dynamic multi-input `put` computation.
#let put-fn(get: (), keys: (), fn) = (
  __loom_tag: "put-fn",
  get: get.map(_norm-path),
  keys: keys,
  fn: fn,
)

#let unset = (__loom_tag: "unset")

/// Managed motif with two-context `get`/`put` scope + optional `box-watch`:
/// `box-watch`: array of prefix paths (e.g. `(("schedules", "g0"),)`) where this
/// subtree owns the entire `metadata`-boxed bucket at that prefix -> parent passes
/// that `metadata(...)` box directly in O(1) without unboxing or slicing individual keys!
#let managed-motif(
  name,
  key: <motif>,
  get: (),
  put: none,
  box-watch: (),
  measure: none,
  draw: none,
  body,
) = {
  [#metadata((
      type: "component",
      managed: true,
      name: name,
      get: get,
      put: put,
      box-watch: box-watch.map(_norm-path),
      measure: measure,
      draw: draw,
      body: body,
    ))#key]
}
