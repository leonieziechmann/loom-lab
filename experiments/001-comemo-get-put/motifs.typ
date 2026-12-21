// Experiment 001: Comemo-First `get`/`put` Two-Context Motif API
//
// Replaces the monolithic `scope: ctx => ctx` transformation function with
// explicit, statically analyzable `get` (for the motif's own `self-ctx`) and
// `put` (for the motif's children `child-ctx`).

#let _norm-path(p) = {
  if type(p) == str { (p,) } else {
    assert(
      type(p) == array and p.len() in (1, 2) and p.all(k => type(k) == str),
      message: "path must be a string or an array of 1-2 strings, got " + repr(p),
    )
    p
  }
}

/// Declares a reactive read from the incoming environment `env`, optionally
/// with a `default` and a tiny transform `map: val => new-val`.
///
/// Can be used inside `put: (child-key: from(...))` or `get: (self-key: from(...))`.
#let from(path, default: none, map: none) = (
  __loom_tag: "from",
  path: _norm-path(path),
  default: default,
  map: map,
)

/// Declares a dynamic multi-input `put` computation that receives ONLY the tiny
/// `get` slice of `env` (never the whole context!) and returns a dictionary of
/// child context additions covering `keys`.
#let put-fn(get: (), keys: (), fn) = (
  __loom_tag: "put-fn",
  get: get.map(_norm-path),
  keys: keys,
  fn: fn,
)

/// Sentinel for `put: (key: unset)` to remove a key from the children's context
/// and block watching it above this motif.
#let unset = (__loom_tag: "unset")

/// Plain motif with two-context `get`/`put` scope.
#let motif(
  key: <motif>,
  get: (),
  put: none,
  measure: none,
  draw: none,
  body,
) = {
  [#metadata((
      type: "component",
      managed: false,
      name: none,
      get: get,
      put: put,
      measure: measure,
      draw: draw,
      body: body,
    ))#key]
}

/// Managed motif with two-context `get`/`put` scope and engine-side path/frame
/// construction (no dummy `ctx => path.append(ctx, name)` scope closure!).
#let managed-motif(
  name,
  key: <motif>,
  get: (),
  put: none,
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
      measure: measure,
      draw: draw,
      body: body,
    ))#key]
}
