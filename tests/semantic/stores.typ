// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `stores` (code/scripts/semantic_parity.py), for
// engines with local stores; the reference is dbutt-folding-escalating.
// Checks the local store (a measure returns (public, view, store); the store
// of round r is visible to the motif's own scope, measure and draw in round
// r + 1, not to its children) and the rounds with dirty marking:
//   0  sections keep their total in the store and pass it to their items
//      (the example of sections/06-evaluation/entwicklung/escalating.md)
//   1  kind-1 and kind-2 motifs below a motif with a store (they must not
//      see it)
//   2  measure-less drawing motifs (kind 3) around counters with stores, and
//      a counter that changes the root context
//   3  inside a kind-3 body: a measuring motif without draw keeps a store and
//      passes it to drawing readers in its scope, and a store holder without
//      any draw (both need the complete kind-3 body in the rounds)
//   4  a store that keeps changing (nonconvergence with stores) and one that
//      settles
//   5  a settling store alone (loop content and debug rect)
//   6  bubble-up: a child's store changes its public, the parent (no store)
//      measures again
//   7  a store that disappears (a store for two rounds, then none)
//   8  a store that the scope does not pass down (the children stay clean)
//   9  kind-3 with nested kind-2 and kind-1 motifs below a store holder
//   10 debug with stores and array publics
// Records: what every draw sees, the nonconvergence handler call and the
// debug rect of the loop (both are left out of the comparison: the family
// keeps the loop bookkeeping of v0.1.1, dbutt-folding-escalating does not).
// Inputs: engine, case (0-10), mp (max-passes, default 8), dbg (debug,
// default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "escalating") + "/setup.typ": construct-loom
#let loom = construct-loom(<s>)
#let case = int(sys.inputs.at("case", default: "0"))
#let mp = int(sys.inputs.at("mp", default: "8"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let get = (loom.store.get)
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]
#let managed = loom.motif.managed
#let nc = (ctx, it, last, cur) => [NC #metadata(("nc", it, repr(last), repr(cur)))<out>]
#let sig(p) = if type(p) == dictionary { p.signal } else { p }
#let dbgc(p) = if type(p) == dictionary { p.at("sys", default: (:)).at("children", default: none) } else { none }

// 0: README example: sections keep their total in the store and pass it to their items.
#let section(title, body) = managed("section",
  scope: ctx => ctx + (section-total: get(ctx, default: 0)),
  measure: (ctx, children) => {
    let total = children.map(c => c.signal).sum(default: 0)
    (total, (total: total), total)
  },
  draw: (ctx, p, v, body) => [#metadata(("section", title, v.total, ctx.section-total, repr(get(ctx))))<out> == #title (#v.total) #body],
  body)
#let item(n) = managed("item",
  measure: (ctx, ch) => (n + calc.min(ctx.section-total, 3), none),
  draw: (ctx, p, v, b) => [#metadata(("item", p.signal, ctx.section-total, repr(get(ctx))))<out> item #p.signal ],
  none)

// 1: kind-1 and kind-2 motifs below a motif with a store (they must not see it).
#let holder(name, body) = managed(name,
  scope: ctx => ctx + (seen: get(ctx, default: 0)),
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (none, s, calc.min(s + 1, 3)) },
  draw: (ctx, p, v, body) => [#metadata(("holder", name, v, ctx.seen, repr(get(ctx))))<out> H#v #body],
  body)
#let k1(name) = (loom.motif.content)(draw: (ctx, b) => [#metadata(("k1", name, ctx.at("seen", default: "-"), repr(get(ctx))))<out> k1 ], none)
#let k2(name, body) = (loom.motif.content)(
  scope: ctx => ctx + (k2: name + "/" + str(ctx.at("seen", default: "-")) + "/" + repr(get(ctx))),
  draw: (ctx, b) => [#metadata(("k2", ctx.k2, repr(get(ctx))))<out> k2 #b], body)

// 2: kind-3 motifs (measure-less, drawing) around counters with stores.
#let counter(name, limit) = managed(name,
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (s, s, calc.min(s + 1, limit)) },
  draw: (ctx, p, v, b) => [#metadata(("counter", name, v, ctx.at("boxed", default: false)))<out> #name=#v ], none)
#let box3(body) = (loom.motif.plain)(draw: (ctx, p, v, b) => block(stroke: 0.5pt, inset: 2pt, b), body)
#let box3s(name, body) = (loom.motif.plain)(scope: ctx => ctx + (boxed: name),
  draw: (ctx, p, v, b) => [#metadata(("box", name, ctx.at("g", default: none)))<out> #block(stroke: 0.5pt, inset: 2pt, b)], body)
#let global-counter = managed("g",
  measure: (ctx, ch) => { let g = ctx.at("g", default: 0); (calc.min(g + 1, 2), none) },
  draw: (ctx, p, v, b) => [#metadata(("g", p.signal, ctx.at("g", default: 0)))<out> g=#p.signal ], none)

// 3: inside a kind-3 body, a measuring motif without draw keeps a store and passes it to drawing
// children (a demand-pruned body would drop its measure), and a store motif without any draw below.
#let passer(body) = managed("passer",
  scope: ctx => ctx + (passed: get(ctx, default: 0)),
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (none, none, calc.min(s + 1, 3)) },
  body)
#let reader(name) = managed(name, measure: (ctx, ch) => (ctx.at("passed", default: -1), none),
  draw: (ctx, p, v, b) => [#metadata(("reader", name, p.signal))<out> r=#p.signal ], none)
#let hidden = managed("hidden", measure: (ctx, ch) => { let s = get(ctx, default: 0); (s, none, calc.min(s + 1, 5)) }, none)

// 4: a store that keeps changing (NC with stores) and one that settles.
#let runner(name, limit) = managed(name,
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (1, s, calc.min(s + 1, limit)) },
  draw: (ctx, p, v, b) => [#metadata(("runner", name, v))<out> #name=#v ], none)

// 6: bubble-up: a child's store changes its public, the parent (no store) re-measures.
#let parent(body) = managed("parent",
  measure: (ctx, ch) => { let t = ch.map(c => c.signal).sum(default: 0); (t, t) },
  draw: (ctx, p, v, b) => [#metadata(("parent", v))<out> P=#v #b], body)
#let grower(name, limit) = managed(name,
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (calc.min(s, limit), none, calc.min(s + 1, limit)) },
  draw: (ctx, p, v, b) => [#metadata(("grower", name, p.signal))<out> #name=#p.signal ], none)
#let stable(name) = managed(name, measure: (ctx, ch) => (7, none),
  draw: (ctx, p, v, b) => [#metadata(("stable", name, p.signal))<out> #name ], none)

// 7: a store that disappears (store for two rounds, then none).
#let blinker = managed("blinker",
  scope: ctx => ctx + (had: get(ctx, default: "no")),
  measure: (ctx, ch) => {
    let s = get(ctx, default: 0)
    if type(s) == int and s < 2 { (s, s, s + 1) } else { (-1, "gone") }
  },
  draw: (ctx, p, v, b) => [#metadata(("blinker", repr(v), repr(ctx.had), repr(get(ctx))))<out> #b],
  [#reader("under-blinker")])

// 8: a store the scope does not pass down: the children stay clean (context comparison).
#let quiet(body) = managed("quiet",
  measure: (ctx, ch) => { let s = get(ctx, default: 0); (none, s, calc.min(s + 1, 4)) },
  draw: (ctx, p, v, b) => [#metadata(("quiet", v))<out> Q#v #b], body)
#let leaf(name) = managed(name, measure: (ctx, ch) => (1, none),
  draw: (ctx, p, v, b) => [#metadata(("leaf", name))<out> #name ], none)

#let cases = (
  // 0
  [
    #section("A")[#item(1) #item(2)]
    #section("B")[#item(5) #block(item(0))]
  ],
  // 1
  [
    #holder("h1")[#k1("a") #k2("b", k1("c")) #stack(k1("d"), k2("e", none))]
    #k1("root")
    #k2("root2", k1("root2-k1"))
  ],
  // 2
  [
    #global-counter
    #box3[#counter("a", 3) #counter("b", 1)]
    #box3s("s")[#counter("c", 4) #box3[#counter("d", 2)]]
    #counter("top", 2)
  ],
  // 3
  [
    #box3[#passer[#reader("x") #block(reader("y"))] #hidden]
    #reader("outside")
  ],
  // 4
  [#runner("r1", 100) #runner("r2", 2)],
  // 5: settling store, loop content and debug decisions
  [#runner("r3", 2)],
  // 6
  [#parent[#grower("gr", 3) #stable("st")] #parent[#stable("st2")]],
  // 7
  [#blinker],
  // 8
  [#quiet[#leaf("l1") #leaf("l2")] #leaf("l3")],
  // 9: kind-3 with nested kind-2 and kind-1, below a store holder
  [#holder("h2")[#box3[#counter("n", 2) #k2("in-k3", k1("deep"))] #k1("side")]],
  // 10: debug with stores and array publics
  [#managed("arr", measure: (ctx, ch) => { let s = get(ctx, default: 0); ((s, (s + 1,)), none, calc.min(s + 1, 2)) }, draw: (ctx, p, v, b) => [#metadata(("arr", p.signal, repr(dbgc(p))))<out> #b], [#counter("in-arr", 2)])],
)
#(loom.weave)(max-passes: mp, debug: dbg, handle-nonconvergence: nc,
  injector: (ctx, payload) => (g: payload.filter(f => type(f) == dictionary and f.at("kind", default: none) == "g").map(f => f.signal).sum(default: 0)),
  cases.at(case))
