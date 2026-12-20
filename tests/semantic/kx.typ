// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `kx` (code/scripts/semantic_parity.py).
// Checks a scope-less, measure-less drawing motif whose body holds only a
// scoped draw-only motif (the review's kx document): the engine family
// classifies the outer motif as kind 2 (lazy, no measuring motif below)
// because a kind-2 motif is in its body. The inner scope's value must reach
// the inner draw, and both draws see the final context. A measure-only
// provider at the top level feeds the injector (payload 1, 2, 2, ...: the loop
// converges at pass 2). obs=true moves the outer motif into an observer (then
// the director holds only the provider; the observer path of the lazy kinds).
// With loop content and an observer current-release fails ("cannot join
// content with dictionary"); ref=fix emulates the fix of the family as in
// obs.typ. Records: what the draws see (g, tag), the nonconvergence handler
// call and the debug rect of the loop.
// Inputs: engine, mp (max-passes, default 5), dbg (debug, default false),
// obs (default false), ref (fix: emulation, default off).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "5"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let obs = sys.inputs.at("obs", default: "false") == "true"
#let emulate = sys.inputs.at("ref", default: "") == "fix"
#let sig(frames) = frames.map(f => f.signal)
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let outer(body) = (loom.motif.plain)(
  draw: (ctx, p, v, b) => block(stroke: 0.5pt, inset: 2pt)[outer g=#ctx.at("g", default: none) #metadata(("outer", ctx.at("g", default: none), ctx.at("tag", default: none)))<out> #b],
  body)
#let inner = (loom.motif.plain)(scope: ctx => ctx + (tag: "set-by-inner-scope"),
  draw: (ctx, p, v, b) => [inner tag=#ctx.at("tag", default: none) g=#ctx.at("g", default: none) #metadata(("inner", ctx.at("tag", default: none), ctx.at("g", default: none)))<out>],
  none)
#let src = (loom.motif.managed)("src", measure: (ctx, ch) => (calc.min(ctx.at("g", default: 0) + 1, 2), none), none)
#let args = (
  max-passes: mp,
  debug: dbg,
  injector: (ctx, payload) => (g: payload.map(f => f.signal).sum(default: 0)),
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, sig(last), sig(cur), ctx.at("g", default: none)))<out>],
)

#let r = if not obs {
  (loom.weave)(..args)[#src #outer[#inner]]
} else if emulate {
  let cut(body) = (loom.motif.content)(draw: (ctx, b) => b, body)
  (director: (loom.weave)(..args)[#src#cut(outer[#inner])], observer: ())
} else {
  (loom.weave)(..args, observer: (outer[#inner],))[#src]
}
#if type(r) == dictionary { r.director; r.observer.join() } else { r }
