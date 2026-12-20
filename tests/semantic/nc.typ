// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `nc` (code/scripts/semantic_parity.py).
// Checks the nonconvergence handler. With m = max-passes, current-release
// runs measure passes 0 .. m-2 and calls the handler iff m >= 3 and pass m-2
// did not converge, with the context of pass m-2, m-1 and the payloads of
// passes m-3 and m-2; its content comes before the director. The counter
// motif grows by one per pass up to `limit`, so the payload first repeats at
// pass `limit`. max-passes below 1 behaves like 1. Records: the handler call
// (iterations, both payloads, global payload of the handler's context) and the
// drawn counter value.
// Inputs: engine, mp (max-passes, default 3), limit (default 100).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
#let limit = int(sys.inputs.at("limit", default: "100"))
#let sig(frames) = frames.map(f => f.signal)
#let ctr = (loom.motif.managed)("c",
  measure: (ctx, ch) => {
    let prev = ctx.global.at(0, default: (signal: 0)).signal
    (calc.min(prev + 1, limit), none)
  },
  draw: (ctx, pub, view, body) => [value #pub.signal #metadata(("draw", pub.signal))<out>], none)
#(loom.weave)(max-passes: mp,
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, sig(last), sig(cur), sig(ctx.global)))<out>],
  [A #ctr B])
