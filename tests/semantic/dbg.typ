// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `dbg` (code/scripts/semantic_parity.py).
// Checks the debug output of the loop and the frames. With debug on,
// current-release emits rect(fill: red)[Converged early at pass i] before the
// director when the loop converges at pass i (1 <= i <= max-passes - 2), and
// every measuring motif gets the signals of its children as sys.children. A
// counter capped at `cap` makes the payload repeat first at pass `cap`.
// Records: the debug rect, the nonconvergence handler call, signal and debug
// children of the group, the counter value.
// Inputs: engine, mp (max-passes, default 3), cap (default 1).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
#let cap = int(sys.inputs.at("cap", default: "1"))

#let sig(frames) = frames.map(f => f.signal)
#let children(pub) = {
  let c = pub.at("sys", default: (:)).at("children", default: none)
  if c == none { none } else { sig(c) }
}
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let item(n) = (loom.motif.managed)("item", measure: (ctx, ch) => (n, none), none)
#let group(body) = (loom.motif.managed)("group", measure: (ctx, ch) => (ch.len(), none),
  draw: (ctx, pub, view, body) => [#metadata(("group", pub.signal, children(pub)))<out> G #body], body)
#let ctr = (loom.motif.managed)("ctr",
  measure: (ctx, ch) => {
    let prev = ctx.global.filter(f => f.kind == "ctr").map(f => f.signal).at(0, default: 0)
    (calc.min(prev + 1, cap), none)
  },
  draw: (ctx, pub, view, body) => [C#pub.signal #metadata(("ctr", pub.signal, children(pub)))<out>], none)
#(loom.weave)(max-passes: mp, debug: true,
  handle-nonconvergence: (ctx, it, last, cur) => [NC #metadata(("nc", it, sig(last), sig(cur)))<out>],
  [A #group[#item(1) #item(2)] #ctr B])
