// v2-07: Motifs inside all Typst layout wrappers (table, grid, stack, block, box, align, pad, rotate, heading+label, link)
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-07>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed

#let chip(id, n) = managed(
  "chip",
  scope: s.get("k", default: 1),
  measure: (ctx, _) => ((id: id, v: n * ctx.k), n * ctx.k),
  draw: (ctx, _, v, _) => [#id=#v],
  none,
)

#let doc = managed(
  "doc",
  scope: (),
  measure: (ctx, children) => {
    let vals = children.map(c => (c.signal.id, c.signal.v)).to-dict()
    (vals, vals)
  },
  draw: (ctx, _, view, body) => {
    assert(view.len() == 7, message: "expected 7 chips across wrappers, got " + repr(view))
    assert(view.values().sum() == (1 + 2 + 3 + 4 + 5 + 6 + 7) * 2, message: "wrong sum: " + repr(view))
    [#body #metadata((ok: true, count: view.len(), sum: view.values().sum()))<v2-result>]
  },
  [
    = Labelled Heading <sec-one>
    #table(columns: 2, [A], chip("t", 1))
    #grid(columns: 2, box(chip("g", 2)), align(right, chip("a", 3)))
    #stack(dir: ltr, spacing: 4pt, pad(left: 2pt, chip("p", 4)), block(inset: 2pt, chip("b", 5)))
    #rotate(5deg, chip("r", 6))
    #link("https://typst.app", text(weight: "bold", chip("l", 7)))
  ],
)

#weave(inputs: (k: 2), injector: (_, _) => (:), doc)
