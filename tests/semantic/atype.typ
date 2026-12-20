// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `atype` (code/scripts/semantic_parity.py).
// Checks the argument checks of weave: current-release asserts
// assert-types(director, none, content) and assert-types(observer, none,
// array) (loom/lib/assert.typ), so a string director or a content
// observer fails with its message; a none director gives none.
// Records: repr of the weave result when there is no error.
// Inputs: engine, arg (director, observer or none; default director).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let arg = sys.inputs.at("arg", default: "director")
#let r = if arg == "director" {
  (loom.weave)("abc")
} else if arg == "observer" {
  (loom.weave)(observer: [x], [a])
} else {
  (loom.weave)(none)
}
#metadata(("result", repr(r)))<out>
