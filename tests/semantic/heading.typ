// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `heading` (code/scripts/semantic_parity.py).
// Checks a labelled static heading next to a motif, referenced in the text.
// current-release rebuilds the heading and fails ("unexpected argument:
// label"); the family keeps static content unchanged, as
// dbutt-folding-state-tree does, so that engine's result is the expected one.
// Records: the drawn item; the headings carrying the label and the final
// heading counter.
// Inputs: engine.
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let item(n) = (loom.motif.managed)("item", measure: (ctx, ch) => (n, none),
  draw: (ctx, pub, view, body) => [item#n #metadata(("item", n))<out>], none)
#set heading(numbering: "1.")
#(loom.weave)[
= Kapitel <kap>
#item(1)
Siehe @kap.
]
#context [#metadata(("kap", query(<kap>).map(h => repr(h.func())), counter(heading).final()))<out>]
