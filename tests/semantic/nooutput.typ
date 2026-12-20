// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `nooutput` (code/scripts/semantic_parity.py).
// Checks motifs that render nothing as direct children of stack, grid and
// table. current-release drops children that render to none in containers
// other than sequences, so a stack loses such a child and the spacing next to
// it, while the children of grid and table are cells, which stay. Each case is
// one container layout, instantiated once per motif without output: data and
// compute motifs, a managed and a draw-only motif whose draw returns none, a
// scoped draw-only motif and a drawing container of a measuring motif that
// draw none, a scope-only plain motif, a measuring motif without draw around a
// data motif; plus a motif that draws empty content (kept by every engine).
// The rendered PDF is compared; the record is the sum of the global payload.
// Inputs: engine, case (0-6, default 0).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let case = int(sys.inputs.at("case", default: "0"))
#let xs = (
  (loom.motif.data)("d", measure: ctx => 1),
  (loom.motif.compute)(measure: (ctx, ch) => 2, none),
  (loom.motif.managed)("mn", measure: (ctx, ch) => (3, none), draw: (ctx, pub, view, b) => none, none),
  (loom.motif.content)(draw: (ctx, b) => none, none),
  (loom.motif.content)(scope: ctx => ctx, draw: (ctx, b) => none, none),
  (loom.motif.content)(scope: ctx => ctx, draw: (ctx, b) => none, (loom.motif.data)("kd", measure: ctx => 4)),
  (loom.motif.plain)(scope: ctx => ctx, none),
  (loom.motif.managed)("qn", measure: (ctx, ch) => (ch.len(), none), (loom.motif.data)("qd", measure: ctx => 5)),
  (loom.motif.content)(draw: (ctx, b) => [], none),
)
#let layouts = (
  x => stack(spacing: 1em, x, [a], [b]),
  x => stack(dir: ltr, spacing: 5pt, [a], x, [b]),
  x => stack(spacing: 1em, [a], x, x, [b]),
  x => stack(spacing: 1em, x),
  x => grid(columns: 2, x, [a], [b], [c]),
  x => table(columns: 2, x, [a], [b], [c]),
  x => grid(columns: 2, grid.cell(x), [a], stack(spacing: 1em, x, [b]), table(columns: 1, x, [c])),
)
#let num(f) = if type(f) == dictionary { f.signal } else { f }
#let sum = (loom.motif.content)(draw: (ctx, b) => [sum #metadata(("sum", ctx.global.map(num).sum(default: 0)))<out>], none)
#(loom.weave)([#xs.map(layouts.at(case)).join(parbreak()) #sum])
