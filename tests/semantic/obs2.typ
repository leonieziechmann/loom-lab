// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `obs2` (code/scripts/semantic_parity.py).
// Checks observers together with loop content the document did not ask for:
// the default nonconvergence handler returns none, which current-release
// still wraps into (empty) content, so with an observer it fails ("cannot join
// content with dictionary") whenever the loop does not converge within
// max-passes >= 3, and also when it converges early with debug on. The family
// prepends the loop content to the director. conv=true weaves a constant
// motif (the payload repeats at pass 1), conv=false a counter that never
// converges. ref=fix emulates the fix with current-release as in obs.typ.
// Records: the type of the weave result, the debug rect, the drawn signal,
// the observer's content.
// Inputs: engine, mp (max-passes, default 3), dbg (debug, default false),
// conv (default false), ref (fix: emulation, default off).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let emulate = sys.inputs.at("ref", default: "") == "fix"
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let ctr = (loom.motif.managed)("c", measure: (ctx, ch) => (ctx.global.at(0, default: (signal: 0)).signal + 1, none),
  draw: (ctx, pub, view, body) => [value #pub.signal #metadata(("draw", pub.signal))<out>], none)
#let fix = (loom.motif.managed)("f", measure: (ctx, ch) => (1, none),
  draw: (ctx, pub, view, body) => [f #metadata(("drawf", pub.signal))<out>], none)
#let doc = if sys.inputs.at("conv", default: "false") == "true" { fix } else { ctr }
#let observers = ([X #metadata(("observer", "X"))<out>],)

#let r = if emulate {
  let cut(body) = (loom.motif.content)(draw: (ctx, b) => b, body)
  (director: (loom.weave)(max-passes: mp, debug: dbg, [#doc#observers.map(cut).join()]), observer: ())
} else {
  (loom.weave)(max-passes: mp, debug: dbg, observer: observers, doc)
}
#metadata(("result", str(type(r))))<out>
#if type(r) == dictionary { r.director; r.observer.join() } else { r }
