// ==============================================================================
//  Model C: Layered Domains (Extract -> Pure Domain Solvers -> Render)
// ==============================================================================
// Mental Model:
//   Radically separates Markup from Computation:
//     1. Markup nodes are ultra-thin declarative facts: `mark(domain, kind, data, draw)`.
//     2. Each package / domain registers a pure Typst `layer(domain, solve)`.
//        The engine projects the AST onto ONLY that domain's nodes (foreign packages
//        in between vanish completely -> 100% composability Q!).
//     3. Layers execute in explicit pipeline order: Layer B may read finished results
//        from Layer A (`prev.at("plan")`) -> guaranteed acyclic cross-domain bridges!
//     4. Inside `solve(dom, prev)`, authors just write normal Typst (loops, dicts,
//        forward/backward passes, relaxation) — zero engine gymnastics!

#import "../ast.typ" as ast

/// Thin markup marker: carries domain, kind, optional id, static data, and draw fn.
#let mark(domain, kind, id: none, data: (:), draw: (state, layers, body) => body, body) = {
  ast.tag-node(kind, domain: domain, id: id, payload: (data: data, draw: draw), body)
}

/// Declares a domain solver layer.
/// `solve(dom, prev)` receives:
///   - `dom`: projected domain tree (`order`, `roots`, `nodes`, `by-kind`, `by-id`)
///   - `prev`: dictionary of results returned by earlier layers
/// Returns a dict with optional `nodes: (str(nid): state, ...)` and any domain globals!
#let layer(domain, solve) = (
  domain: domain,
  solve: solve,
)

/// Runs all layers in declared order over their projected domain trees, then renders.
#let weave(layers: (), doc) = {
  let tree = ast.extract(doc)
  let results = (:)

  for l in layers {
    let dom = ast.project-domain(tree, l.domain)
    let out = (l.solve)(dom, results)
    results.insert(l.domain, out)
  }

  ast.render(doc, (nid, body) => {
    let n = tree.nodes.at(nid)
    let draw = n.payload.draw
    if draw == none { return body }
    let dom-res = results.at(n.domain, default: (:))
    let node-state = dom-res.at("nodes", default: (:)).at(str(nid), default: n.payload.data)
    draw(node-state, results, body)
  })
}
