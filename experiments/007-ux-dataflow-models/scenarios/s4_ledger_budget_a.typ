// Scenario 4 (Ledger Prefix-Scan P3+P4+P5 + Budget Fixpoint P7) — Model A: Cells
#import "../engines/model_a_cells.typ": *

// === Part 1: Running Balance Ledger (Nested Prefix Scan P3 + P4 + P5) ===

#let ledger(start: 1000, body) = node(
  "ledger",
  attrs: (
    start:    start,
    months:   cell(children("month", "info"), xs => xs),
    balances: cell(descendants("tx", "balance"), bs => bs),
    end:      cell(self("balances"), bs => if bs.len() == 0 { start } else { bs.last() }),
    min-bal:  cell(self("balances"), bs => bs.fold(start, calc.min)),
  ),
  draw: (self, body) => [=== Kontoauszug (Endsaldo: #self.end €) #body],
  body,
)

#let ledger-head() = node(
  "ledger-head",
  attrs: (
    end:     from(ancestor("ledger", "end")),
    min-bal: from(ancestor("ledger", "min-bal")),
  ),
  draw: (self, _) => [Übersicht: Endsaldo *#self.end €*, Tiefststand *#self.min-bal €*.],
  none,
)

#let month(name, body) = node(
  "month",
  attrs: (
    start: cell(
      prev("month", "end"),
      ancestor("ledger", "start"),
      (prev-end, init) => if prev-end != none { prev-end } else { init },
    ),
    end:   cell(children("tx", "balance"), self("start"), (bs, s) => if bs.len() == 0 { s } else { bs.last() }),
    info:  cell(self("start"), self("end"), (s, e) => (name: name, start: s, end: e)),
  ),
  draw: (self, body) => [*#name* (Start: #self.start € → Ende: #self.end €) #body],
  body,
)

#let tx(label, amount) = node(
  "tx",
  attrs: (
    balance: cell(
      prev("tx", "balance"),
      ancestor("month", "start"),
      (prev-b, m-start) => (if prev-b != none { prev-b } else { m-start }) + amount,
    ),
  ),
  draw: (self, _) => [- #label (#amount €) ⇒ Saldo *#self.balance €*],
  none,
)

// === Part 2: Non-Linear Budget Equilibrium (Explicit Fixpoint P7!) ===

#let budget(target: 300, body) = node(
  "budget",
  attrs: (
    scale: fixpoint(
      init: 1.0,
      max-iters: 20,
      children("sec", "alloc"),
      (prev-s, allocs) => {
        let sum = allocs.sum(default: 0)
        if sum == 0 { return 1.0 }
        let step = (target / sum - 1.0) * 0.5
        calc.round(calc.max(0.2, calc.min(1.5, prev-s * (1.0 + step))), digits: 2)
      },
    ),
    allocs: cell(children("sec", "info"), xs => xs),
  ),
  draw: (self, body) => [=== Budget-Gleichgewicht (scale: #self.scale) #body],
  body,
)

#let sec(name, ideal: 100, min: 20) = node(
  "sec",
  attrs: (
    alloc: cell(ancestor("budget", "scale"), s => calc.max(min, calc.min(ideal, calc.round(ideal * s)))),
    info:  cell(self("alloc"), a => (name: name, alloc: a)),
  ),
  draw: (self, _) => [- #name: #self.alloc pt / #ideal pt],
  none,
)

#let doc-wrap(body) = node(
  "doc-wrap",
  attrs: (
    months:   from(first("ledger", "months")),
    balances: from(first("ledger", "balances")),
    end:      from(first("ledger", "end")),
    min-bal:  from(first("ledger", "min-bal")),
    scale:    from(first("budget", "scale")),
    allocs:   from(first("budget", "allocs")),
  ),
  draw: (self, body) => [
    #body
    #metadata((
      ledger: (months: self.months, balances: self.balances, end: self.end, min: self.min-bal),
      budget: (scale: self.scale, allocs: self.allocs),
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
