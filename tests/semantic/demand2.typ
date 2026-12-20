// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `demand2` (code/scripts/semantic_parity.py).
// Variants of demand.typ. M is a measuring motif without draw whose scope sets
// a context value and whose measure needs the signal of its first child; the
// data motif `a` measures 5 plus the context value `k`.
// case 0: M below a motif that measures and draws M's signal, so M's measure
//         is demanded and `a` must be kept;
// case 1: M with a draw, so its own measure is needed for drawing;
// case 2: two nested Ms, neither demanded; the draw-only motif at the bottom
//         sees both scopes;
// case 3: M inside a lazy node (scope and draw, no measure), not demanded;
// case 4: a motif that draws the sum of its children's signals, one of them an
//         M whose subtree does not draw (kept only because it is demanded);
// case 5: an undemanded M at the root whose signal reaches the global payload,
//         which a draw-only motif reads.
// Records: drawn signals and the context values the drawing motifs see.
// Inputs: engine, case (0-5, default 0), mp (max-passes, default 3).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let case = int(sys.inputs.at("case", default: "0"))
#let mp = int(sys.inputs.at("mp", default: "3"))
#let total(ctx) = ctx.global.map(f => if type(f.signal) == int { f.signal } else { 0 }).sum(default: 0)
#let a = (loom.motif.data)("a", measure: ctx => 5 + ctx.at("k", default: 0))
#let d(tag) = (loom.motif.content)(
  draw: (ctx, b) => [D#tag #metadata(("d", tag, ctx.at("k", default: none), ctx.at("k2", default: none), ctx.at("lz", default: none)))<out>], none)
#let M(key, val, body, draw: none) = (loom.motif.managed)("m", scope: ctx => { ctx.insert(key, val); ctx },
  measure: (ctx, ch) => (ch.at(0).signal * 2, none), draw: draw, body)
#let P(body) = (loom.motif.managed)("p", measure: (ctx, ch) => (ch.map(f => f.signal).sum(default: 0) + 1, none),
  draw: (ctx, pub, view, b) => [P#pub.signal{#b} #metadata(("p", pub.signal))<out>], body)
#let lz(body) = (loom.motif.content)(scope: ctx => { ctx.insert("lz", true); ctx },
  draw: (ctx, b) => [L{#b} #metadata(("lz", ctx.at("k", default: none)))<out>], body)
#let tot = (loom.motif.content)(draw: (ctx, b) => [T #metadata(("total", total(ctx)))<out>], none)
#let drawn-m = (ctx, pub, view, b) => [M#pub.signal{#b} #metadata(("m", pub.signal))<out>]
#let cases = (
  [#P[#M("k", 1)[#a #d("0")]]],
  [#M("k", 1, draw: drawn-m)[#a #d("1")]],
  [#M("k", 1)[#M("k2", 2)[#a #d("2")]]],
  [#lz[#M("k", 1)[#a #d("3")]]],
  [#P[#M("k", 1)[#a] #a]],
  [#M("k", 1)[#a #d("5")] #tot],
)
#(loom.weave)(max-passes: mp, cases.at(case))
