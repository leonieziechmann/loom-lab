// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `lazy` (code/scripts/semantic_parity.py).
// Checks lazy nodes: measure-less motifs with a scope whose subtree draws
// (scoped draw-only nodes and drawing containers of measuring motifs), nested
// in each other, below measuring motifs, at the root level and in a stack.
// Records: every draw with the context it sees (scope depth, innermost tag,
// sum of the global payload), every measuring motif with its signal and, with
// debug, the signals of its children; the nonconvergence handler call and the
// debug rect of the loop. Paths, relative ids and sys.pass are not recorded.
// Inputs: engine, mp (max-passes, default 4), dbg (debug, default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "4"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"

#let sig(frames) = frames.map(f => f.signal)
#let children(pub) = {
  let c = pub.at("sys", default: (:)).at("children", default: none)
  if c == none { none } else { sig(c) }
}
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let total(ctx) = ctx.global.map(f => if type(f.signal) == int { f.signal } else { 0 }).sum(default: 0)
#let info(ctx) = (depth: ctx.at("depth", default: 0), tag: ctx.at("tag", default: none), total: total(ctx))
// lazy node: scope and draw, no measure
#let lazy(tag, body) = (loom.motif.content)(
  scope: ctx => { ctx.insert("depth", ctx.at("depth", default: 0) + 1); ctx.insert("tag", tag); ctx },
  draw: (ctx, b) => [L#tag{#b} #metadata(("lazy", tag, info(ctx)))<out>], body)
// scope only (no measure, no draw); its subtree draws
#let scoper(tag, body) = (loom.motif.plain)(scope: ctx => { ctx.insert("tag", tag); ctx }, body)
// measuring and drawing
#let m(name, n, body) = (loom.motif.managed)(name,
  measure: (ctx, ch) => (n + ch.map(f => if type(f.signal) == int { f.signal } else { 0 }).sum(default: 0) + calc.min(total(ctx), 50), none),
  draw: (ctx, pub, view, b) => [M#name=#pub.signal{#b} #metadata(("m", name, pub.signal, children(pub), info(ctx)))<out>], body)
// measuring only
#let d(name, n) = (loom.motif.data)(name, measure: ctx => n + calc.min(total(ctx), 7))

#(loom.weave)(max-passes: mp, debug: dbg,
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, sig(last), sig(cur), sig(ctx.global)))<out>],
  [
  #lazy("root")[#m("a", 1)[#d("x", 1) #d("y", 2)] text]
  #lazy("n1")[#lazy("n2")[#m("b", 2)[#d("z", 3)] #scoper("s")[#m("c", 1, none)]]]
  #m("outer", 10)[#d("w", 1) #lazy("in")[#m("inner", 5)[#d("v", 4)] #lazy("in2")[#m("deep", 1, none)]] #d("u", 2)]
  #lazy("e")[#m("f", 1)[#lazy("g")[#m("h", 3)[#d("q", 1)]]]]
  #stack(dir: ltr, lazy("st", none), m("sm", 1, none), (loom.motif.content)(draw: (ctx, b) => none, none), [x])
  ]
)
