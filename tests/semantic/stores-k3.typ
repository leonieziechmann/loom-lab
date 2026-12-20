// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `stores-k3` (code/scripts/semantic_parity.py),
// for engines with local stores; the reference is dbutt-folding-escalating.
// Checks local stores below measure-less drawing motifs (kind 3), whose
// bodies must be evaluated completely in the rounds, and controls:
//   0  stores that change for a few rounds: a local ticker (constant public),
//      a store-driven public that bubbles up through a parent without store,
//      a top-level store-driven public of kind "g" that the injector reads
//      (it escalates to the whole document), readers of g
//   1  stores read by the scope and passed to the children: nested sections
//      whose entries read the section's previous total
//   2  stores inside kind-3 subtrees (with and without scope): a store holder
//      with draw, and store holders without draw that pass their store down
//      to drawing readers (measuring readers and kind-1 readers), one of them
//      in a nested kind-3 body
//   3  the holders of case 2 at the top level and below a measuring motif
//      (no kind 3)
//   4  minimal: a store holder without draw that passes its store down,
//      inside a draw-only box
//   5  the same next to a measuring and drawing sibling
// Records: what every draw sees, the nonconvergence handler call and the
// debug rect of the loop (both are left out of the comparison: the family
// keeps the loop bookkeeping of v0.1.1, dbutt-folding-escalating does not).
// Inputs: engine, case (0-5), mp (max-passes, default 8), dbg (debug,
// default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "escalating") + "/setup.typ": construct-loom
#let loom = construct-loom(<vs>)
#let case = int(sys.inputs.at("case", default: "0"))
#let mp = int(sys.inputs.at("mp", default: "8"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let get = (loom.store.get)
#let managed = loom.motif.managed
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]
#let num(f) = if type(f) == dictionary and type(f.at("signal", default: none)) == int { f.signal } else { 0 }
#let nc = (ctx, it, last, cur) => [NC #metadata(("nc", it, last.map(num), cur.map(num), ctx.at("g", default: none)))<out>]

// case 0
#let ticker(name, limit) = managed(name,
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (1, s, calc.min(s + 1, limit)) },
  draw: (ctx, p, v, b) => [#metadata(("ticker", name, v, repr(get(ctx)), ctx.at("g", default: none)))<out> #name=#v ], none)
#let esc(name, limit) = managed(name,
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (s, s, calc.min(s + 1, limit)) },
  draw: (ctx, p, v, b) => [#metadata(("esc", name, v, ctx.at("g", default: none)))<out> #name=#v ], none)
#let greader(name) = managed(name, measure: (ctx, ch) => (ctx.at("g", default: 0) * 10, none),
  draw: (ctx, p, v, b) => [#metadata(("greader", name, p.signal))<out> #name=#p.signal ], none)
#let agg(name, body) = managed(name,
  measure: (ctx, ch) => { let t = ch.map(num).sum(default: 0); (t, t) },
  draw: (ctx, p, v, b) => [#metadata(("agg", name, v, if type(p) == dictionary { p.sys.at("children", default: ()).len() } else { -1 }))<out> A#v #b], body)

// case 1
#let section(name, body) = managed(name,
  scope: ctx => ctx + (sec: get(ctx, default: 0), secname: name),
  measure: (ctx, ch) => {
    let total = ch.map(num).sum(default: 0)
    (total, (total: total), calc.min(total, 40))
  },
  draw: (ctx, p, v, b) => [#metadata(("section", name, v.total, ctx.sec, repr(get(ctx))))<out> == #name #v.total #b],
  body)
#let entry(name, n) = managed(name,
  measure: (ctx, ch) => (n + calc.min(ctx.at("sec", default: 0), 5), none),
  draw: (ctx, p, v, b) => [#metadata(("entry", name, p.signal, ctx.at("sec", default: none), ctx.at("secname", default: none), repr(get(ctx))))<out> #name=#p.signal ],
  none)
#let silent(name, body) = managed(name,
  scope: ctx => ctx + (sec: get(ctx, default: 0), secname: name),
  measure: (ctx, ch) => { let t = ch.map(num).sum(default: 0); (none, none, calc.min(t, 9)) },
  body)

// cases 2 and 3
#let box3(name, body) = (loom.motif.plain)(
  draw: (ctx, p, v, b) => [#metadata(("box", name, ctx.at("lvl", default: none), repr(get(ctx))))<out> #block(stroke: 0.5pt, inset: 2pt, b)],
  body)
#let box3s(name, body) = (loom.motif.plain)(scope: ctx => ctx + (boxed: name),
  draw: (ctx, p, v, b) => [#metadata(("boxs", name, ctx.at("g", default: none), ctx.at("lvl", default: none)))<out> #block(stroke: 0.5pt, inset: 2pt, b)],
  body)
#let keeper(name, limit, body) = managed(name,
  scope: ctx => ctx + (lvl: get(ctx, default: 0)),
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (none, none, calc.min(s + 1, limit)) },
  body)
#let dkeeper(name, limit, body) = managed(name,
  scope: ctx => ctx + (lvl: get(ctx, default: 0)),
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (s, s, calc.min(s + 1, limit)) },
  draw: (ctx, p, v, b) => [#metadata(("dkeeper", name, v, ctx.lvl))<out> K#v #b], body)
#let lreader(name) = managed(name, measure: (ctx, ch) => (ctx.at("lvl", default: -1), none),
  draw: (ctx, p, v, b) => [#metadata(("lreader", name, p.signal))<out> r=#p.signal ], none)
#let lk1(name) = (loom.motif.content)(
  draw: (ctx, b) => [#metadata(("lk1", name, ctx.at("lvl", default: -1), repr(get(ctx))))<out> k1 ], none)

// cases 4 and 5: a store holder without draw that passes its store down (1, 2, 3 over the rounds)
// inside a draw-only box, alone (4) and next to a measuring and drawing sibling (5).
#let kholder(body) = (loom.motif.plain)(
  scope: ctx => { ctx.insert("held", get(ctx, default: 0)); ctx },
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (none, none, calc.min(s + 1, 3)) },
  body)
#let kreader = (loom.motif.plain)(draw: (ctx, p, v, b) => [held=#ctx.at("held", default: none) #metadata(("kreader", ctx.at("held", default: none)))<out>], none)
#let kmeasure = (loom.motif.plain)(measure: (ctx, ch) => (1, none), draw: (ctx, p, v, b) => [m #metadata(("kmeasure", p))<out>], none)

#let cases = (
  // 0
  [#ticker("t1", 3) #agg("a")[#ticker("t2", 2) #esc("e1", 2) #greader("r")] #esc("g", 3) #greader("r2")],
  // 1
  [
    #section("S1")[#entry("a", 1) #entry("b", 2) #section("S2")[#entry("c", 3) #block(entry("d", 1))]]
    #section("S3")[#entry("e", 0)]
    #silent("Q")[#entry("f", 2) #stack(entry("h", 1), section("S4")[#entry("i", 1)])]
  ],
  // 2
  [
    #box3("B1")[#dkeeper("K1", 3)[#lreader("r1") #lk1("k1a")] #keeper("K2", 2)[#lreader("r2") #block(lk1("k1b"))]]
    #box3s("B2")[#box3("B3")[#keeper("K3", 4)[#lk1("k1c")]] #esc("g", 2)]
  ],
  // 3
  [
    #keeper("T1", 2)[#lreader("t1r") #lk1("t1k")]
    #agg("P")[#keeper("T2", 3)[#lreader("t2r")] #esc("e3", 2)]
  ],
  // 4
  [#box3("B4")[#kholder[#kreader]]],
  // 5
  [#box3("B5")[#kmeasure #kholder[#kreader]]],
)
#(loom.weave)(max-passes: mp, debug: dbg, handle-nonconvergence: nc,
  injector: (ctx, payload) => (g: payload.filter(f => type(f) == dictionary and f.at("kind", default: none) == "g").map(f => f.signal).sum(default: 0)),
  cases.at(case))
