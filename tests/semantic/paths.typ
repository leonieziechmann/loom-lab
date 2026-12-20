// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `paths` (code/scripts/semantic_parity.py).
// Checks paths and relative ids. The family numbers them like
// dbutt-folding-state-tree (relative id = index of the induced entry on its
// level, placeholders of measure-less motifs included, written after the
// motif's scope), a deliberate deviation from current-release (thesis section
// 4.2.7), so dbutt-folding-state-tree's result is the expected one.
// doc=0: groups of items. doc=1: measure-less motifs of all three kinds
// (draw-only, scoped draw-only, drawing container of measuring motifs)
// between measuring siblings, in a stack and below a measuring motif without
// draw. Records: path and relative id seen by every draw.
// Inputs: engine, doc (0 or 1, default 0).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let doc = int(sys.inputs.at("doc", default: "0"))
#let item(n) = (loom.motif.managed)("item", measure: (ctx, ch) => (n, none),
  draw: (ctx, pub, view, body) => [item#n: #repr(pub.path) #metadata(("item", n, pub.path, ctx.sys.relative-id))<out>], none)
#let group(tag, body) = (loom.motif.managed)("group", measure: (ctx, ch) => (ch.len(), none),
  draw: (ctx, pub, view, body) => [group#repr(pub.path) {#body} #metadata(("group", tag, pub.path, ctx.sys.relative-id))<out>], body)
// measuring, no draw
#let quiet(body) = (loom.motif.managed)("quiet", measure: (ctx, ch) => (ch.len(), none), body)
// draw only
#let k1(tag) = (loom.motif.content)(draw: (ctx, b) => [#metadata(("k1", tag, ctx.sys.path, ctx.sys.relative-id))<out>], none)
// scoped draw-only
#let k2(tag, body) = (loom.motif.content)(scope: ctx => ctx,
  draw: (ctx, b) => [#metadata(("k2", tag, ctx.sys.path, ctx.sys.relative-id))<out>#b], body)
// drawing container of measuring motifs
#let k3(tag, body) = (loom.motif.content)(scope: ctx => ctx,
  draw: (ctx, b) => [#metadata(("k3", tag, ctx.sys.path, ctx.sys.relative-id))<out>#b], body)
#let docs = (
  [#group("g1")[#item(1)] #group("g2")[#item(2) #item(3)]],
  [
    #item(1) #k1("a") #item(2)
    #k2("b")[#k1("c") text]
    #group("g")[#k1("d") #item(3) #k3("e")[#item(4) #k1("f") #item(5)] #item(6)]
    #quiet[#k1("h") #item(7)]
    #stack(item(8), k1("i"), item(9))
    #k3("j")[#k2("k")[#k1("l")] #group("m")[#item(10)]]
  ],
)
#(loom.weave)(docs.at(doc))
