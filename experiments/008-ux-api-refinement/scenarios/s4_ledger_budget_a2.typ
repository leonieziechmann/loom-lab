// Scenario 4 (Ledger Prefix-Scan P3+P4+P5 + Budget Fixpoint P7) — Model A2: Typed Entities
#import "../engines/model_a2_entities.typ": *

// === Part 1: Running Balance Ledger (`prev(..., fallback: ...)`!) ===

#let Ledger = schema("ledger", "start", "end", "min")
#let Month  = schema("month",  "start", "end", "info")
#let Tx     = schema("tx",     "balance")

#let ledger(start: 1000, body) = entity(
  Ledger,
  attrs: (
    start: start,
    end:   last-of(descendants(Tx.balance), default: start),
    min:   min-of(descendants(Tx.balance), default: start),
  ),
  draw: (self, body) => [=== Kontoauszug (Endsaldo: #self.end €) #body],
  body,
)

#let ledger-head() = view(
  end: ancestor(Ledger.end),
  min: ancestor(Ledger.min),
  d => [Übersicht: Endsaldo *#d.end €*, Tiefststand *#d.min €*.],
)

#let month(name, body) = entity(
  Month,
  attrs: (
    start: prev(Month.end, fallback: ancestor(Ledger.start)),
    end:   last-of(children(Tx.balance), fallback: own("start")),
    info:  compute(s: own("start"), e: own("end"), d => (name: name, start: d.s, end: d.e)),
  ),
  draw: (self, body) => [*#name* (Start: #self.start € → Ende: #self.end €) #body],
  body,
)

#let tx(label, amount) = entity(
  Tx,
  attrs: (
    balance: compute(before: prev(Tx.balance, fallback: ancestor(Month.start)), d => d.before + amount),
  ),
  draw: (self, _) => [- #label (#amount €) ⇒ Saldo *#self.balance €*],
  none,
)

// === Part 2: Non-Linear Budget Equilibrium (Explicit Fixpoint P7!) ===

#let Budget = schema("budget", "scale")
#let Sec    = schema("sec",    "alloc", "info")

#let budget(target: 300, body) = entity(
  Budget,
  attrs: (
    scale: fixpoint(
      init: 1.0, max-iters: 20,
      sum: sum(children(Sec.alloc)),
      (prev-s, d) => {
        if d.sum == 0 { return 1.0 }
        let step = (target / d.sum - 1.0) * 0.5
        calc.round(calc.max(0.2, calc.min(1.5, prev-s * (1.0 + step))), digits: 2)
      },
    ),
  ),
  draw: (self, body) => [=== Budget-Gleichgewicht (scale: #self.scale) #body],
  body,
)

#let sec(name, ideal: 100, min: 20) = entity(
  Sec,
  derive: fields(
    ("alloc", "info"),
    s: ancestor(Budget.scale),
    d => {
      let a = calc.max(min, calc.min(ideal, calc.round(ideal * d.s)))
      (alloc: a, info: (name: name, alloc: a))
    },
  ),
  draw: (self, _) => [- #name: #self.alloc pt / #ideal pt],
  none,
)

// === User Document ===

#let _emit-result() = view(
  months:   all(Month.info),
  balances: all(Tx.balance),
  end:      first(Ledger.end),
  min:      first(Ledger.min),
  scale:    first(Budget.scale),
  allocs:   all(Sec.info),
  d => [#metadata((
    ledger: (months: d.months, balances: d.balances, end: d.end, min: d.min),
    budget: (scale: d.scale, allocs: d.allocs),
  ))<result>],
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
