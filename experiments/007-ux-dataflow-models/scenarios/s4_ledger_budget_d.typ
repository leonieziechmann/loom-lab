// Scenario 4 (Ledger Prefix-Scan P3+P4+P5 + Budget Fixpoint P7) — Model D: Explicit Algebra
#import "../engines/model_d_algebra.typ": *

// === Part 1: Running Balance Ledger (explicit `scan` + `fold` + `broadcast`) ===

#let ledger(start: 1000, body) = motif(
  "ledger",
  down: (start: start),                                                         // P1
  up: (
    months:   fold("month", "info", xs => xs),                                  // P2
    balances: fold("tx", "balance", bs => bs, deep: true),                      // P2
    end:      combine(field("balances"), bs => if bs.len() == 0 { start } else { bs.last() }),
    min-bal:  combine(field("balances"), bs => bs.fold(start, calc.min)),
  ),
  draw: (ctx, body) => [=== Kontoauszug (Endsaldo: #ctx.end €) #body],
  body,
)

#let ledger-head() = motif(
  "ledger-head",
  view: (
    end:     broadcast("ledger", "end"),                                        // P5
    min-bal: broadcast("ledger", "min-bal"),                                    // P5
  ),
  draw: (ctx, _) => [Übersicht: Endsaldo *#ctx.end €*, Tiefststand *#ctx.min-bal €*.],
  none,
)

#let month(name, body) = motif(
  "month",
  down: (
    start: scan("month", "end", init: inherit("start"), acc => acc),            // P4 nested scan!
  ),
  up: (
    end:  fold("tx", "balance", bs => if bs.len() == 0 { none } else { bs.last() }),
    info: combine(field("start"), field("end"), (s, e) => (name: name, start: s, end: e)),
  ),
  draw: (ctx, body) => [*#name* (Start: #ctx.start € → Ende: #ctx.end €) #body],
  body,
)

#let tx(label, amount) = motif(
  "tx",
  down: (
    balance: scan("tx", "balance", init: inherit("start"), acc => acc + amount), // P4 local scan!
  ),
  draw: (ctx, _) => [- #label (#amount €) ⇒ Saldo *#ctx.balance €*],
  none,
)

// === Part 2: Non-Linear Budget Equilibrium (explicit `iterate` P7!) ===

#let budget(target: 300, body) = motif(
  "budget",
  down: (
    scale: iterate(                                                             // P7 explicit!
      init: 1.0,
      max-iters: 20,
      fold("sec", "alloc", xs => xs.sum(default: 0)),
      (prev-s, sum) => {
        if sum == 0 { return 1.0 }
        let step = (target / sum - 1.0) * 0.5
        calc.round(calc.max(0.2, calc.min(1.5, prev-s * (1.0 + step))), digits: 2)
      },
    ),
  ),
  up: (allocs: fold("sec", "info", xs => xs)),
  draw: (ctx, body) => [=== Budget-Gleichgewicht (scale: #ctx.scale) #body],
  body,
)

#let sec(name, ideal: 100, min: 20) = motif(
  "sec",
  up: (
    alloc: combine(inherit("scale"), s => calc.max(min, calc.min(ideal, calc.round(ideal * s)))),
    info:  combine(field("alloc"), a => (name: name, alloc: a)),
  ),
  draw: (ctx, _) => [- #name: #ctx.alloc pt / #ideal pt],
  none,
)

#let doc-wrap(body) = motif(
  "doc-wrap",
  view: (
    months:   broadcast("ledger", "months", scope: "first"),
    balances: broadcast("ledger", "balances", scope: "first"),
    end:      broadcast("ledger", "end", scope: "first"),
    min-bal:  broadcast("ledger", "min-bal", scope: "first"),
    scale:    broadcast("budget", "scale", scope: "first"),
    allocs:   broadcast("budget", "allocs", scope: "first"),
  ),
  draw: (ctx, body) => [
    #body
    #metadata((
      ledger: (months: ctx.months, balances: ctx.balances, end: ctx.end, min: ctx.min-bal),
      budget: (scale: ctx.scale, allocs: ctx.allocs),
    ))<result>
  ],
  body,
)

// --- User Document ---

#weave(doc-wrap[
  #ledger(start: 1000)[
    #ledger-head()
    #month("Januar")[
      #tx("Gehalt", 500)
      #tx("Miete", -800)
    ]
    #month("Februar")[
      #tx("Strom", -150)
      #tx("Bonus", 450)
    ]
  ]
  #budget(target: 300)[
    #sec("Hero", ideal: 200, min: 80)
    #sec("Metrics", ideal: 180, min: 70)
    #sec("Footer", ideal: 90, min: 30)
  ]
])
