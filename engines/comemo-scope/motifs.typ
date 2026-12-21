// ==============================================================================
//  Loom v2 · Bare-Bones Motif Constructors
// ==============================================================================
// Pure data tags — zero closure wrapping, pre-compiled empty scope default.

#import "scope.typ": empty as _empty-scope

#let motif(
  key: <motif>,
  scope: _empty-scope,
  measure: none,
  draw: none,
  body,
) = [#metadata((
    type: "component",
    managed: false,
    name: none,
    scope: scope,
    measure: measure,
    draw: draw,
    body: body,
  ))#key]

#let managed-motif(
  name,
  key: <motif>,
  scope: _empty-scope,
  measure: none,
  draw: none,
  body,
) = [#metadata((
    type: "component",
    managed: true,
    name: name,
    scope: scope,
    measure: measure,
    draw: draw,
    body: body,
  ))#key]
