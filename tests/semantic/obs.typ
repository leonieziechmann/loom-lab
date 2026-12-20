// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `obs` (code/scripts/semantic_parity.py).
// Checks observers: they are evaluated once with the final context (a plain
// reader with scope and draw, and a measuring motif with a data child), and
// weave returns (director: ..., observer: ...). With loop content (a result of
// the nonconvergence handler or the debug rect) current-release fails
// ("cannot join content with dictionary"); the family prepends the loop
// content to the director instead (documented fix of v0.1.1).
// ref=fix emulates that fix with current-release: the observers are woven
// inside the director, each wrapped in a measure-less drawing motif so that
// their signals stay out of the payload; they see the final context and their
// records follow the director's, as with the fix. Paths and relative ids differ
// in the emulation, so none are recorded.
// Records: the type of the weave result, the handler call, the debug rect,
// the counter value, what the observers see (payload signals; own signal and
// debug children of the measuring observer).
// Inputs: engine, mp (max-passes, default 3), dbg (debug, default false),
// limit (cap of the counter, default 100), ref (fix: emulation, default off).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let limit = int(sys.inputs.at("limit", default: "100"))
#let emulate = sys.inputs.at("ref", default: "") == "fix"

#let sig(frames) = frames.map(f => f.signal)
#let children(pub) = {
  let c = pub.at("sys", default: (:)).at("children", default: none)
  if c == none { none } else { sig(c) }
}
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let ctr = (loom.motif.managed)("c",
  measure: (ctx, ch) => {
    let prev = ctx.global.at(0, default: (signal: 0)).signal
    (calc.min(prev + 1, limit), none)
  },
  draw: (ctx, pub, view, body) => [value #pub.signal #metadata(("draw", pub.signal))<out>], none)
#let reader = (loom.motif.plain)(scope: ctx => { ctx.insert("seen", sig(ctx.global)); ctx },
  draw: (ctx, pub, view, body) => [obs #metadata(("obs", ctx.seen))<out>], none)
#let probe = (loom.motif.managed)("p", measure: (ctx, ch) => (sig(ctx.global).sum(default: 0) + ch.len(), none),
  draw: (ctx, pub, view, body) => [probe #metadata(("probe", pub.signal, children(pub)))<out>],
  (loom.motif.data)("pd", measure: ctx => 1))
#let observers = ([X #reader], reader, probe)
#let nc(ctx, it, last, cur) = [NC #metadata(("nc", it, sig(last), sig(cur)))<out>]
#let doc = [A #ctr B]

#let r = if emulate {
  let cut(body) = (loom.motif.content)(draw: (ctx, b) => b, body)
  (director: (loom.weave)(max-passes: mp, debug: dbg, handle-nonconvergence: nc, [#doc#observers.map(cut).join()]), observer: ())
} else {
  (loom.weave)(max-passes: mp, debug: dbg, observer: observers, handle-nonconvergence: nc, doc)
}
#metadata(("result", str(type(r))))<out>
#if type(r) == dictionary { r.director; r.observer.join() } else { r }
