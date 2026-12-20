// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 6.4, Anhang D.3
//  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
// ==============================================================================
// Semantic parity case `kinds` (code/scripts/semantic_parity.py).
// Checks the three kinds of measure-less drawing motifs: (1) plain draw-only
// (no scope, no measuring motif and no kind-2/3 motif below), (2) scoped
// draw-only (scope, no measuring motif below), (3) drawing containers of
// measuring motifs, with (k3) and without (c3) scope. Each kind appears at
// the root, below a measuring and drawing motif, below a measuring motif
// without draw, below the other kinds, in containers and wrappers, and next
// to measuring siblings. case 0: kind 1 (also built with the plain primitive,
// whose draw gets public and view), case 1: kind 2, case 2: kind 3, case 3:
// mixed nesting. weave gets inputs: (tag: "in"), so every tag chain starts
// with a value of the root context. Records: the context every draw sees (tag
// chain built by the scopes, sum of the global payload, debug flag), public
// and view of the plain-primitive motifs, the signal of every measuring and
// drawing motif; the debug rect of the loop.
// Inputs: engine, case (0-3, default 0), mp (max-passes, default 2),
// dbg (debug, default false).
#import "/" + sys.inputs.at("engine-dir", default: "engines") + "/" + sys.inputs.at("engine", default: "current-release") + "/setup.typ": construct-loom
#let loom = construct-loom(<t>)
#let case = int(sys.inputs.at("case", default: "0"))
#let mp = int(sys.inputs.at("mp", default: "2"))
#let dbg = sys.inputs.at("dbg", default: "false") == "true"
#let plain(c) = if c == none { "" } else if type(c) == str { c } else if c.has("text") { c.text } else if c.has("children") { c.children.map(plain).join() } else if c.has("body") { plain(c.body) } else if c.func() == [ ].func() { " " } else { "" }
// The debug rect of the loop ("Converged early at pass i") becomes a record at its position.
#show rect: it => [#metadata(("rect", it.fill == red, plain(it.body)))<out>#it]

#let num(f) = if type(f.signal) == int { f.signal } else { 0 }
#let total(ctx) = ctx.global.map(num).sum(default: 0)
#let seen(ctx) = (tag: ctx.at("tag", default: ""), total: total(ctx), debug: ctx.sys.debug)
#let tagged(name) = ctx => { ctx.insert("tag", ctx.at("tag", default: "") + "/" + name); ctx }

// kind 1: draw only
#let k1(name, body) = (loom.motif.content)(draw: (ctx, b) => [k1 #name{#b}#metadata(("k1", name, seen(ctx)))<out>], body)
// kind 1 built with the plain primitive: draw also gets public and view
#let p1(name, body) = (loom.motif.plain)(
  draw: (ctx, pub, view, b) => [p1 #name{#b}#metadata(("p1", name, pub, view, seen(ctx)))<out>], body)
// kind 2: scope and draw, no measuring motif below
#let k2(name, body) = (loom.motif.content)(scope: tagged(name),
  draw: (ctx, b) => [k2 #name{#b}#metadata(("k2", name, seen(ctx)))<out>], body)
// kind 3: drawing container of measuring motifs, with and without scope
#let k3(name, body) = (loom.motif.content)(scope: tagged(name),
  draw: (ctx, b) => [k3 #name{#b}#metadata(("k3", name, seen(ctx)))<out>], body)
#let c3(name, body) = (loom.motif.content)(draw: (ctx, b) => [c3 #name{#b}#metadata(("c3", name, seen(ctx)))<out>], body)
// measuring and drawing
#let m(name, n, body) = (loom.motif.managed)(name, scope: tagged(name),
  measure: (ctx, ch) => (n + ch.map(num).sum(default: 0) + calc.min(total(ctx), 9), none),
  draw: (ctx, pub, view, b) => [m #name=#pub.signal{#b}#metadata(("m", name, pub.signal, seen(ctx)))<out>], body)
// measuring without draw
#let q(name, n, body) = (loom.motif.managed)(name, scope: tagged(name),
  measure: (ctx, ch) => (n + ch.map(num).sum(default: 0), none), body)
// data leaf
#let d(name, n) = (loom.motif.data)(name, measure: ctx => n + calc.min(total(ctx), 3))

#let cases = (
  [
    #k1("r")[root text]
    #m("a", 1)[#d("x", 1) #k1("in-m")[t] #d("y", 2)]
    #q("b", 2)[#k1("in-q")[u] #d("z", 3)]
    #k2("L")[#k1("in-k2")[v] #k1("in-k2b", none)]
    #k3("C")[#k1("in-k3")[w] #m("c", 1, none)]
    #stack(spacing: 2pt, k1("st", none), m("s", 1, none), [x])
    #block(k1("blk")[y])
    #k1("outer")[#k1("inner")[z]]
    #p1("p")[pp]
    #strong(p1("ps", none))
  ],
  [
    #k2("r")[root #k1("r-k1")[a]]
    #m("a", 1)[#d("x", 1) #k2("in-m")[b] #d("y", 2)]
    #q("b", 2)[#k2("in-q")[#k2("nest")[c]] #d("z", 3)]
    #k2("empty", none)
    #k3("C")[#k2("in-k3")[d] #m("c", 1, none)]
    #grid(columns: 2, k2("g1")[e], m("gm", 2, none), [f], k2("g2", none))
    #align(center, k2("al")[g])
  ],
  [
    #k3("r")[#m("a", 1)[#d("x", 1)] #d("y", 2) text]
    #m("outer", 2)[#d("w", 1) #k3("in-m")[#m("b", 1)[#d("z", 2)] #d("v", 3)] #d("u", 1)]
    #q("qq", 1)[#c3("in-q")[#m("c", 2, none)] #d("t", 1)]
    #k3("n1")[#k3("n2")[#m("e", 1, none)] #c3("n3")[#d("s", 1) #m("f", 1, none)]]
    #c3("only-data")[#d("o", 5)]
    #stack(c3("st")[#m("g", 1, none)], [x], k3("st2")[#d("p", 1)])
    #m("h", 1)[#c3("in-h")[#q("hq", 1)[#m("hm", 1, none)]]]
  ],
  [
    #k2("A")[#k3("B")[#m("a", 1)[#k1("k")[#k2("C")[x]] #d("x", 1)] #k1("k2", none)] #k1("k3")[y]]
    #q("Q", 1)[#k3("D")[#k2("E")[#k1("F")[z]] #m("b", 2)[#c3("G")[#m("c", 1, none)]]]]
    #block(k3("H")[#table(columns: 2, m("t", 1, none), k1("T", none), k2("U")[u], d("v", 1))])
    #m("top", 1)[#p1("P", none) #k2("V")[#p1("W")[w]]]
  ],
)
#(loom.weave)(max-passes: mp, debug: dbg, inputs: (tag: "in"), cases.at(case))
