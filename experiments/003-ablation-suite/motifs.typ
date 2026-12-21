// Experiment 003: Motif Constructors using the Minimal `scope` Bytecode-DSL

#let managed-motif(
  name,
  key: <motif>,
  scope: none,
  measure: none,
  draw: none,
  body,
) = {
  [#metadata((
      type: "component",
      managed: true,
      name: name,
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key]
}

#let plain-motif(
  key: <motif>,
  scope: none,
  measure: none,
  draw: none,
  body,
) = {
  [#metadata((
      type: "component",
      managed: false,
      name: none,
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key]
}
