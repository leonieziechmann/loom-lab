// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `lazy2` (code/scripts/semantic_parity.py).
// Checks six small documents with lazy nodes (scoped draw-only nodes and
// drawing containers of measuring motifs): at the root, below a measuring
// motif, inside block, align, strong and stack, nested lazy nodes and a lazy
// node without body. Records: the tag chain and payload sum seen by every
// lazy node; signal, view, debug children and payload sum of every measuring
// motif; the nonconvergence handler call and the debug rect of the loop.
// Inputs: engine, case (0-5, default 0), mp (max-passes, default 5),
// dbg (debug, default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let case = int(sys.inputs.at("case", default: "0"))
#let mp = int(sys.inputs.at("mp", default: "5"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"

#let sig(frames) = frames.map(f => f.signal)
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let total(ctx) = ctx.global.map(f => if type(f.signal) == int { f.signal } else { 0 }).sum(default: 0)
#let lazy(tag, body) = (loom.motif.content)(scope: ctx => { ctx.insert("tag", ctx.at("tag", default: "") + tag); ctx },
  draw: (ctx, b) => [L#tag{#b} #metadata(("lazy", tag, ctx.tag, total(ctx)))<out>], body)
#let m(name, n, body) = (loom.motif.managed)(name,
  measure: (ctx, ch) => (n + ch.map(f => if type(f.signal) == int { f.signal } else { 0 }).sum(default: 0) + calc.min(total(ctx), 30), (tag: ctx.at("tag", default: none))),
  draw: (ctx, pub, view, b) => [M#name=#pub.signal{#b} #metadata(("m", name, pub.signal, view, pub.sys.at("children", default: ()).map(f => f.signal), total(ctx)))<out>], body)
#let d(name, n) = (loom.motif.data)(name, measure: ctx => n)
#let cases = (
  lazy("A", block(m("a", 1, d("x", 2)))),
  m("p", 1, lazy("B", m("q", 2, d("y", 3)))),
  lazy("C", m("r", 1, lazy("D", none))),
  align(center, lazy("E", [#m("s", 1, none) #stack(m("t", 2, none), lazy("F", d("z", 1)))])),
  [#m("u", 1)[#stack(lazy("G", m("v", 2, d("w", 1))), d("k", 5))] #lazy("H", strong(m("x", 3, none)))],
  [#d("r1", 4) #lazy("I", none) #m("after", 1, [#d("a1", 1) #lazy("J", m("jj", 1, none)) #d("a2", 2)])],
)
#(loom.weave)(max-passes: mp, debug: dbg,
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, sig(last), sig(cur), sig(ctx.global)))<out>],
  cases.at(case))
