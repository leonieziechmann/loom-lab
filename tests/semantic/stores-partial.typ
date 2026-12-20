// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `stores-partial` (code/scripts/semantic_parity.py),
// for engines with local stores; the reference is dbutt-folding-escalating.
// Checks partial rounds next to motifs whose subtree neither draws nor holds
// a store: after the first store appeared, a partial round reuses them as
// clean subtrees and needs their public signals.
//   0  a store holder with draw that does not pass its store down, over data
//      motifs (its clean body level holds only such motifs; it measures
//      again with their signals)
//   1  the same holder next to data motifs at the root (the payload needs
//      their signals in every partial round)
//   2  a store holder without draw that passes its store down to data motifs
//      and a reader (the children context changes: a full evaluation below
//      it)
//   3  nested: a holder whose body has a measuring motif without draw over
//      data motifs, next to a drawing reader; array publics
//   4  a store that appears only in round 1 (round 0 has no store; the store
//      appears in a full round, partial rounds follow)
//   5  the root context changes once (in round 1) while a holder over data
//      motifs keeps a store from round 0 on (a full round with stores, then
//      partial rounds)
// Records: what every draw sees, the nonconvergence handler call and the
// debug rect of the loop (both are left out of the comparison).
// Inputs: engine, case (0-5), mp (max-passes, default 8), dbg (debug,
// default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "escalating") + "/setup.typ": construct-loom
#let loom = construct-loom(<sp>)
#let case = int(sys.inputs.at("case", default: "0"))
#let mp = int(sys.inputs.at("mp", default: "8"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let get(ctx) = (loom.store.get)(ctx, default: 0)
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]
#let num(f) = if type(f) == dictionary and type(f.at("signal", default: none)) == int { f.signal } else if type(f) == int { f } else { 0 }
#let tot(ch) = ch.map(num).sum(default: 0)
#let D(k) = (loom.motif.plain)(measure: (ctx, ch) => (k + tot(ch), none), none)
#let DA(k) = (loom.motif.plain)(measure: (ctx, ch) => ((k, (k + 1,)), none), none)
#let Q(name, cap, body) = (loom.motif.plain)(
  measure: (ctx, ch) => { let s = get(ctx); (s + tot(ch), s, calc.min(s + 1, cap)) },
  draw: (ctx, p, v, b) => [Q#name{#b}#metadata(("Q", name, p, v, get(ctx)))<out>],
  body)
#let H(name, cap, body) = (loom.motif.plain)(
  scope: ctx => { ctx.insert("held", get(ctx)); ctx },
  measure: (ctx, ch) => { let s = get(ctx); (tot(ch), none, calc.min(s + 1, cap)) },
  body)
#let HD(k) = (loom.motif.plain)(measure: (ctx, ch) => (k + ctx.at("held", default: 0), none), none)
#let R(name) = (loom.motif.plain)(measure: (ctx, ch) => (ctx.at("held", default: -1), none),
  draw: (ctx, p, v, b) => [R#name=#p#metadata(("R", name, p, ctx.at("held", default: -1)))<out>], none)
#let M(name, body) = (loom.motif.plain)(measure: (ctx, ch) => (tot(ch), none), body)
#let G = (loom.motif.plain)(measure: (ctx, ch) => (calc.min(ctx.at("g", default: 0) + 1, 3), none),
  draw: (ctx, p, v, b) => [G#p#metadata(("G", p, ctx.at("g", default: 0)))<out>], none)
#let late(name, body) = (loom.motif.plain)(
  measure: (ctx, ch) => { let s = get(ctx); let r = ctx.at("g", default: 0); (tot(ch), s, if r >= 2 { calc.min(s + 1, 3) } else { none }) },
  draw: (ctx, p, v, b) => [L#name{#b}#metadata(("late", name, p, v, get(ctx)))<out>],
  body)
#let T = (loom.motif.plain)(measure: (ctx, ch) => (calc.min(ctx.at("g", default: 0) + 1, 3), none), none)
#let cases = (
  [#Q("a", 3)[#D(1) #D(2) #block(D(3))]],
  [#D(5) #Q("b", 2)[#D(1)] #D(7) #stack(D(1), D(2))],
  [#H("h", 3)[#HD(1) #HD(2) #R("r") #D(4)] #D(1)],
  [#Q("n", 2)[#M("m")[#D(1) #DA(2)] #R("x") #D(3)] #DA(5)],
  [#T #late("l")[#D(1) #D(2)] #D(3)],
  [#G #Q("c", 3)[#D(1) #M("m2")[#D(2)]] #D(9)],
)
#(loom.weave)(max-passes: mp, debug: dbg,
  injector: (ctx, payload) => (g: if case == 4 or case == 5 { calc.min(payload.len(), 3) } else { 0 }),
  handle-nonconvergence: (ctx, it, last, cur) => [#metadata(("nc", it))<out>],
  cases.at(case))
