// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `k3` (code/scripts/semantic_parity.py).
// Checks a document without stores whose measure-less drawing container (no
// scope) holds measuring and drawing items (kind 3; the review's k3
// document). The items read the injected context, the container cuts their
// signals, so only the counter reaches the payload: 1, 2, 3, 3, ... (the loop
// converges at pass 3, so max-passes 5 and 6 converge and 3 and 4 do not).
// escalating evaluates kind-3 subtrees in its rounds, state-tree once in its
// completion step; the values must be the same. obs=true moves the container
// into an observer. With loop content and an observer current-release fails
// ("cannot join content with dictionary"); ref=fix emulates the fix of the
// family as in obs.typ. Records: the drawn counter, the context the container
// sees, every item (signal, view, and whether the debug decoration added
// sys.children), the nonconvergence handler call and the debug rect of the
// loop.
// Inputs: engine, mp (max-passes, default 6), dbg (debug, default false),
// obs (default false), ref (fix: emulation, default off).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "6"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let obs = sys.inputs.at("obs", default: "false") == "true"
#let emulate = sys.inputs.at("ref", default: "") == "fix"
#let n = 5
#let sig(frames) = frames.map(f => f.signal)
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let counter = (loom.motif.managed)("counter",
  measure: (ctx, ch) => { let g = ctx.at("g", default: 0); (calc.min(g + 1, 3), none) },
  draw: (ctx, p, v, b) => [c=#p.signal #metadata(("counter", p.signal))<out>], none)
// kind 3: no measure, draws, its body contains measuring motifs (signals cut here)
#let box3(body) = (loom.motif.plain)(
  draw: (ctx, p, v, b) => block(stroke: 0.5pt)[#metadata(("box", ctx.at("g", default: none), p, v))<out>#b],
  body)
#let item(i) = (loom.motif.managed)("item",
  measure: (ctx, ch) => (i * ctx.at("g", default: 0), i * ctx.at("g", default: 0)),
  draw: (ctx, p, v, b) => [i#i=#v #metadata(("item", i, p.signal, v, "children" in p.sys))<out>],
  none)
#let items = box3[#for i in range(n) { item(i) }]
#let args = (
  max-passes: mp,
  debug: dbg,
  injector: (ctx, payload) => (g: payload.map(f => f.signal).sum(default: 0)),
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, sig(last), sig(cur), ctx.at("g", default: none)))<out>],
)

#let r = if not obs {
  (loom.weave)(..args)[#counter #items]
} else if emulate {
  let cut(body) = (loom.motif.content)(draw: (ctx, b) => b, body)
  (director: (loom.weave)(..args)[#counter#cut(items)], observer: ())
} else {
  (loom.weave)(..args, observer: (items,))[#counter]
}
#if type(r) == dictionary { r.director; r.observer.join() } else { r }
