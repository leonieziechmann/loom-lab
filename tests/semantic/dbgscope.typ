// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `dbgscope` (code/scripts/semantic_parity.py).
// Checks scope-local debug: a motif that sets sys.debug in its scope gets
// debug frames (sys.children) exactly when its own context after the scope
// says so, and motifs below it inherit that flag, whatever the weave-level
// debug flag is. Records: the flag each group sets and its debug children;
// the debug flag and debug children of a measuring motif below each group.
// Inputs: engine, dbg (weave-level debug, default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let sig(frames) = frames.map(f => f.signal)
#let children(pub) = {
  let c = pub.at("sys", default: (:)).at("children", default: none)
  if c == none { none } else { sig(c) }
}
#let item(n) = (loom.motif.managed)("item", measure: (ctx, ch) => (n, none), none)
#let inner(n) = (loom.motif.managed)("in", measure: (ctx, ch) => (ch.len(), none),
  draw: (ctx, pub, view, b) => [#metadata(("in", ctx.sys.debug, children(pub)))<out>], item(n))
#let grp(on, body) = (loom.motif.managed)("g", scope: ctx => { ctx.sys.insert("debug", on); ctx },
  measure: (ctx, ch) => (ch.len(), none),
  draw: (ctx, pub, view, b) => [#metadata(("g", on, children(pub)))<out>#b], body)
#(loom.weave)(debug: dbg)[#grp(true)[#item(1) #inner(3)] #grp(false)[#item(2) #inner(4)]]
