// v2-06: Static demand, single-pass fast exit, outer convergence & handle-nonconvergence
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-06>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed

// Part A: Zero global demand -> single-pass fast exit even with max-passes: 10
#let single-pass = weave(
  max-passes: 10,
  injector: (ctx, payload) => {
    let d = (s.demand)(ctx)
    assert(d == (:), message: "expected empty demand, got " + repr(d))
    assert(payload.len() == 0, message: "single-pass doc should only invoke injector once!")
    (:)
  },
  managed(
    "static-calc",
    scope: (),
    measure: (_, _) => (42, 42),
    draw: (_, _, v, _) => [#metadata((single: v))<v2-single>],
    none,
  ),
)

// Part B: Deliberate oscillation -> handle-nonconvergence MUST fire!
#let oscillating = weave(
  max-passes: 3,
  injector: (ctx, payload) => {
    let cur = if payload.len() == 0 { 0 } else { payload.first().signal }
    (tick: cur + 1)
  },
  handle-nonconvergence: (ctx, iters, last, cur) => [
    #metadata((nc: true, iters: iters))<v2-nc>
  ],
  managed(
    "osc",
    scope: s.get("tick", default: 0),
    measure: (ctx, _) => (ctx.tick, ctx.tick),
    draw: (_, _, v, _) => [Tick=#v],
    none,
  ),
)

#single-pass
#oscillating
#context {
  let sp = query(<v2-single>).first().value
  let nc = query(<v2-nc>).first().value
  assert(sp.single == 42)
  assert(nc.nc == true and nc.iters == 3)
  [#metadata((ok: true, single: sp.single, nc-iters: nc.iters))<v2-result>]
}
