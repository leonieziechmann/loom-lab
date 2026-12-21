// ==============================================================================
//  Loom v2 · Bare-Bones Setup (`comemo-scope`)
// ==============================================================================
// Motif constructors use key-capturing closures (`Arc<LazyHash<Closure>>`) rather
// than `Func::with(key: key)` to avoid per-call `Args` cloning & double dispatch.
// `scope` stays a real `Module` so `s.build(s.get(...))` dot-syntax works cleanly.

#import "runtime.typ"
#import "scope.typ" as sc

#let _empty-scope = sc.empty

#let construct-loom(key) = (
  weave: runtime.weave.with(key: key),
  motif: (
    plain: (scope: _empty-scope, measure: none, draw: none, body) => [#metadata((
      type: "component",
      managed: false,
      name: none,
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key],
    managed: (name, scope: _empty-scope, measure: none, draw: none, body) => [#metadata((
      type: "component",
      managed: true,
      name: name,
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key],
  ),
  scope: sc,
  comemo-scope: true,
)

#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let scope = sc

#let managed-motif = motif.managed
#let plain-motif = motif.plain
