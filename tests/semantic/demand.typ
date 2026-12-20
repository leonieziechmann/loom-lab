// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `demand` (code/scripts/semantic_parity.py).
// Checks the demand rule. M has a scope and a measure but no draw, and nothing
// reads its signal while drawing, so its measure is not demanded; the measure
// needs the signal of its data child `a` and fails without it, so an engine
// must either not call it or call it with exactly the children it gets in the
// measure passes. The measure-less drawing motif `d` below M sees M's scope.
// Records: the context value d sees.
// Inputs: engine, mp (max-passes, default 3).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
// producer: measure, no draw
#let a = (loom.motif.data)("a", measure: ctx => 5)
// drawing motif without measure
#let d = (loom.motif.content)(draw: (ctx, b) => [D #metadata(("d", ctx.at("k", default: none)))<out>], none)
// M: measure, no draw; its measure needs exactly the signal of `a`
#let m(body) = (loom.motif.managed)("m", scope: ctx => { ctx.insert("k", 1); ctx },
  measure: (ctx, ch) => (ch.at(0).signal * 2, none), body)
#(loom.weave)(max-passes: mp)[#m[#a #d]]
