// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `flag` (code/scripts/semantic_parity.py).
// Checks that the nonconvergence and debug-rect decisions follow the payload
// sequence when the injector output settles one pass before the payload
// repeats (an escalating engine may stop at the unchanged injector output).
// The injector sets `flag` once a signal is positive and the motif measures 2
// with the flag and 1 without, so the payloads are (1), (2), (2), ...:
// current-release converges at pass 2. Records: the drawn signal, the
// nonconvergence handler call and the debug rect of the loop.
// Inputs: engine, mp (max-passes, default 3), dbg (debug, default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]
#let c = (loom.motif.managed)("c", measure: (ctx, ch) => (if ctx.flag { 2 } else { 1 }, none),
  draw: (ctx, pub, view, body) => [v#pub.signal #metadata(("draw", pub.signal))<out>], none)
#(loom.weave)(max-passes: mp, debug: dbg,
  injector: (ctx, p) => (flag: p.map(f => f.signal).sum(default: 0) > 0),
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, last.map(f => f.signal), cur.map(f => f.signal)))<out>],
  [#c])
