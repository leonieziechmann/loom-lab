// Scenario 4 (Ledger Prefix-Scan P3+P4+P5 + Budget Fixpoint P7) — Model D2: First-Class Flows
#import "../engines/model_d2_flows.typ": *

// === Part 1: Running Balance Ledger — ONE single `flow-scan`! ===

#let saldo      = flow-scan("ledger:saldo", init: 0, step: (acc, delta) => acc + delta)
#let month-out  = flow-collect("ledger:months")

#let ledger(start: 1000, body) = component(
  "ledger",
  wire: seed(saldo, start),
  read: (end: final-of(saldo)),
  draw: (r, body) => [=== Kontoauszug (Endsaldo: #r.end €) #body],
  body,
)

#let ledger-head() = component(
  "ledger-head",
  read: (end: final-of(saldo), min: min-of(saldo)),
  draw: (r, _) => [Übersicht: Endsaldo *#r.end €*, Tiefststand *#r.min €*.],
  none,
)

// Month needs ZERO manual wiring to tx or next month — just `entry-of` & `exit-of`!
#let month(name, body) = component(
  "month",
  wire: emit(month-out, derive(s: entry-of(saldo), e: exit-of(saldo), d => (name: name, start: d.s, end: d.e))),
  read: (start: entry-of(saldo), end: exit-of(saldo)),
  draw: (r, body) => [*#name* (Start: #r.start € → Ende: #r.end €) #body],
  body,
)

#let tx(label, amount) = component(
  "tx",
  wire: push(saldo, amount),
  read: (balance: after(saldo)),
  draw: (r, _) => [- #label (#amount €) ⇒ Saldo *#r.balance €*],
  none,
)

// === Part 2: Non-Linear Budget Equilibrium (Explicit `flow-feedback` P7!) ===

#let scale-fb  = flow-feedback("budget:scale", init: 1.0, max-iters: 20)
#let alloc-sum = flow-sum("budget:alloc-sum")
#let sec-out   = flow-collect("budget:secs")

#let budget(target: 300, body) = component(
  "budget",
  wire: solve(scale-fb, sum: subtotal(alloc-sum), (prev-s, d) => {
    if d.sum == 0 { return 1.0 }
    let step = (target / d.sum - 1.0) * 0.5
    calc.round(calc.max(0.2, calc.min(1.5, prev-s * (1.0 + step))), digits: 2)
  }),
  read: (scale: current(scale-fb)),
  draw: (r, body) => [=== Budget-Gleichgewicht (scale: #r.scale) #body],
  body,
)

#let sec(name, ideal: 100, min: 20) = {
  let alloc-expr = derive(s: current(scale-fb), d => calc.max(min, calc.min(ideal, calc.round(ideal * d.s))))
  component(
    "sec",
    wire: (
      emit(alloc-sum, alloc-expr),
      emit(sec-out, derive(a: alloc-expr, d => (name: name, alloc: d.a))),
    ),
    read: (alloc: alloc-expr),
    draw: (r, _) => [- #name: #r.alloc pt / #ideal pt],
    none,
  )
}

// === User Document ===

#let _emit-result() = component(
  "__res",
  read: (
    months:   all-of(month-out),
    balances: all-steps(saldo),
    end:      final-of(saldo),
    min:      min-of(saldo),
    scale:    current(scale-fb),
    allocs:   all-of(sec-out),
  ),
  draw: (r, _) => [#metadata((
    ledger: (months: r.months, balances: r.balances, end: r.end, min: r.min),
    budget: (scale: r.scale, allocs: r.allocs),
  ))<result>],
  none,
)

#weave([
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
  #_emit-result()
])
