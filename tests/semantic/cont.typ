// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `cont` (code/scripts/semantic_parity.py).
// Checks how containers and wrappers are rebuilt around motifs that draw
// content, draw none, draw a string or only measure: stack, grid (with
// grid.cell), table (with table.header), lists, enums, terms, columns, box,
// block, align, pad, rotate, link, figure, heading, quote, place, hide, scale,
// move, strong, emph, underline and styled content. current-release drops
// children that render to none in containers other than sequences. The
// rendered PDF is compared; the records only list the drawn signals.
// Inputs: engine, case (0-17, default 0).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let case = int(sys.inputs.at("case", default: "0"))
#let m(n) = (loom.motif.managed)("m", measure: (ctx, ch) => (n, none),
  draw: (ctx, pub, view, b) => [M#pub.signal#metadata(("m", pub.signal))<out>], none)
#let mn = (loom.motif.managed)("mn", measure: (ctx, ch) => (0, none), draw: (ctx, pub, view, b) => none, none)
#let d = (loom.motif.data)("d", measure: ctx => 1)
#let ms = (loom.motif.managed)("ms", measure: (ctx, ch) => (0, none), draw: (ctx, pub, view, b) => "str", none)
#let c0 = (loom.motif.content)(draw: (ctx, b) => b)[inner #m(3)]
#let plainm = (loom.motif.plain)(scope: ctx => ctx)[a #d b]
#let cases = (
  [#stack(mn, [a], m(1), d, [b])],
  [#grid(columns: 2, m(1), [x], mn, [y], d, [z])],
  [- #m(1)
   - text #mn
   - #d],
  [#block(mn) after],
  [#[#set text(red); #m(1) #d]],
  [#table(columns: 2, table.header([h], m(2)), [a], mn, d, [c])],
  [#stack([ #d ], [x], [ #mn ])],
  [#stack(stack(m(1), mn), [x])],
  [#box[#m(1) text #mn] and #ms],
  [+ #m(1)
   + #d
   / Term: #m(2)],
  [#columns(2)[#m(1) #colbreak() #m(2)]],
  [#align(center)[#m(1)] #pad(x: 1em, m(2)) #rotate(10deg, m(3)) #link("https://x.org")[#m(4)] #figure(m(5), caption: [c #m(6)])],
  [#stack(dir: ltr, spacing: 1em, c0, plainm, [q])],
  [#grid(m(1), grid.cell(colspan: 1, m(2)), mn)],
  [#strong[#m(1)] #emph[#d x] #underline[#mn y]],
  [#heading(level: 2)[H #m(1)] #quote(block: true)[#m(2)]],
  [#place(top + right, m(1)) #hide(m(2)) #scale(50%, m(3)) #move(dx: 1pt, m(4)) #box(width: 3cm, m(5))],
  [#stack(mn, mn) #stack(d, d) #grid(mn)],
)
#(loom.weave)(cases.at(case))
