// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `heading2` (code/scripts/semantic_parity.py).
// Checks a labelled heading that contains a motif: every engine has to
// rebuild this heading, and current-release fails on it ("unexpected
// argument: label"); an engine that also fails with the same error is in
// parity. Records as in heading.typ.
// Inputs: engine.
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let item(n) = (loom.motif.managed)("item", measure: (ctx, ch) => (n, none),
  draw: (ctx, pub, view, body) => [item#n #metadata(("item", n))<out>], none)
#set heading(numbering: "1.")
#(loom.weave)[
= Kapitel #item(1) <kap>
Siehe @kap.
]
#context [#metadata(("kap", query(<kap>).map(h => repr(h.func())), counter(heading).final()))<out>]
