// v2-03: Local mini-fixpoints (from-store): depth-12 local chain inside max-passes: 2 + nested stores
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-03>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed

#let step-node(idx, dep) = managed(
  "step",
  scope: if dep == none {
    s.get("base", default: 0)
  } else {
    s.get("vals", str(dep), into: "prev", default: 0)
  },
  measure: (ctx, _) => {
    let v = if dep == none { ctx.base + 1 } else { ctx.prev + 1 }
    ((i: idx, v: v), v)
  },
  draw: (ctx, pub, view, body) => [#idx:#view;],
  none,
)

#let local-chain(name, len) = managed(
  name,
  scope: {
    s.put("vals", s.from-store(default: (:)))
    s.put("base", s.from("offset", default: 0))
  },
  measure: (ctx, children) => {
    let vals = (:)
    for c in children { vals.insert(str(c.signal.i), c.signal.v) }
    let last = vals.at(str(len - 1), default: 0)
    // 3-tuple: (signal, view, next-local-store)
    (last, last, vals)
  },
  draw: (ctx, pub, view, body) => [#name=#view (#body)],
  range(len).map(i => step-node(i, if i == 0 { none } else { i - 1 })).join(),
)

// Two chained local fixpoints connected through 1 global link (outer converges in 3 passes,
// while each 12-deep chain converges locally inside eval-box!)
#let chain-b = managed(
  "chain-b-wrap",
  scope: {
    s.put("offset", s.from("a-end", default: 0))
  },
  measure: (ctx, children) => {
    let v = children.first().signal
    (v, v)
  },
  draw: (ctx, pub, view, body) => [#body],
  local-chain("chain-b", 12),
)

#let root = managed(
  "root",
  scope: (),
  measure: (ctx, children) => {
    let a = children.find(c => c.kind == "chain-a").signal
    let b = children.find(c => c.kind == "chain-b-wrap").signal
    ((a: a, b: b), (a: a, b: b))
  },
  draw: (ctx, pub, view, body) => {
    assert(view.a == 112, message: "chain-a expected 112, got " + repr(view.a))
    assert(view.b == 124, message: "chain-b expected 124, got " + repr(view.b))
    [#body #metadata((ok: true, a: view.a, b: view.b))<v2-result>]
  },
  [
    #local-chain("chain-a", 12)
    #chain-b
  ],
)

#weave(
  max-passes: 4,
  inputs: (offset: 100),
  injector: (ctx, payload) => {
    if payload.len() == 0 { return (:) }
    (a-end: payload.first().signal.a)
  },
  root,
)
