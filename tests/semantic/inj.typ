// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `inj` (code/scripts/semantic_parity.py).
// Documents the sys.pass convention of the family (a deliberate deviation):
// the injector always gets a context with sys.pass "measure", also for the
// final context, scopes and measures always see "measure", and draw always
// sees "draw". current-release calls the injector, the scopes and the
// measures of its final pass with "draw". The expected result for other
// engines is therefore current-release's with every field except the record
// kind and the pass seen by draw (the last field) replaced by "measure".
// Records: the pass seen by the injector (ip), by the scope (sp), by the
// measure (returned as view) and by draw, for a measuring motif, a scoped
// draw-only motif and a draw-only motif.
// Inputs: engine, mp (max-passes, default 3).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let mp = int(sys.inputs.at("mp", default: "3"))
#let item = (loom.motif.managed)("item", scope: ctx => { ctx.insert("sp", ctx.sys.pass); ctx },
  measure: (ctx, ch) => (1, ctx.sys.pass),
  draw: (ctx, pub, view, b) => [#metadata(("item", ctx.ip, ctx.sp, view, ctx.sys.pass))<out>], none)
#let lz = (loom.motif.content)(scope: ctx => { ctx.insert("sp", ctx.sys.pass); ctx },
  draw: (ctx, b) => [#metadata(("lazy", ctx.ip, ctx.sp, ctx.sys.pass))<out>], none)
#let k1 = (loom.motif.content)(draw: (ctx, b) => [#metadata(("plain", ctx.ip, ctx.sys.pass))<out>], none)
#(loom.weave)(max-passes: mp, injector: (ctx, p) => (global: p, ip: ctx.sys.pass))[#item #lz #k1]
