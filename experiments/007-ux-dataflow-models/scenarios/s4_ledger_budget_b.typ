// Scenario 4 (Ledger Prefix-Scan P3+P4+P5 + Budget Fixpoint P7) — Model B: Pull (`ask`)
#import "../engines/model_b_pull.typ": *

// === Part 1: Running Balance Ledger ===

#let ledger(start: 1000, body) = node(
  "ledger",
  attrs: (
    start:   start,
    end:     ask => ask("balance", of: descendants("tx")).at(-1, default: start),
    min-bal: ask => ask("balance", of: descendants("tx")).fold(start, calc.min),
  ),
  draw: (ask, body) => [=== Kontoauszug (Endsaldo: #ask("end") €) #body],
  body,
)

#let ledger-head() = node(
  "ledger-head",
  draw: (ask, _) => [
    Übersicht: Endsaldo *#ask("end", of: ancestor("ledger")) €*,
    Tiefststand *#ask("min-bal", of: ancestor("ledger")) €*.
  ],
  none,
)

#let month(name, body) = node(
  "month",
  attrs: (
    start: ask => {
      let prev-end = ask("end", of: prev("month"))
      if prev-end != none { prev-end } else { ask("start", of: ancestor("ledger")) }
    },
    end:   ask => ask("balance", of: children("tx")).at(-1, default: ask("start")),
    info:  ask => (name: name, start: ask("start"), end: ask("end")),
  ),
  draw: (ask, body) => [*#name* (Start: #ask("start") € → Ende: #ask("end") €) #body],
  body,
)

#let tx(label, amount) = node(
  "tx",
  attrs: (
    balance: ask => {
      let before = ask("balance", of: prev("tx"))
      (if before != none { before } else { ask("start", of: ancestor("month")) }) + amount
    },
  ),
  draw: (ask, _) => [- #label (#amount €) ⇒ Saldo *#ask("balance") €*],
  none,
)

// === Part 2: Non-Linear Budget Equilibrium (Explicit Fixpoint P7!) ===

#let budget(target: 300, body) = node(
  "budget",
  attrs: (
    scale: fixpoint(init: 1.0, max-iters: 20, (prev-s, ask) => {
      let sum = ask("alloc", of: children("sec")).sum(default: 0)
      if sum == 0 { return 1.0 }
      let step = (target / sum - 1.0) * 0.5
      calc.round(calc.max(0.2, calc.min(1.5, prev-s * (1.0 + step))), digits: 2)
    }),
  ),
  draw: (ask, body) => [=== Budget-Gleichgewicht (scale: #ask("scale")) #body],
  body,
)

#let sec(name, ideal: 100, min: 20) = node(
  "sec",
  attrs: (
    alloc: ask => calc.max(min, calc.min(ideal, calc.round(ideal * ask("scale", of: ancestor("budget"))))),
    info:  ask => (name: name, alloc: ask("alloc")),
  ),
  draw: (ask, _) => [- #name: #ask("alloc") pt / #ideal pt],
  none,
)

#let doc-wrap(body) = node(
  "doc-wrap",
  draw: (ask, body) => [
    #body
    #metadata((
      ledger: (
        months:   ask("info", of: all("month")),
        balances: ask("balance", of: all("tx")),
        end:      ask("end", of: first("ledger")),
        min:      ask("min-bal", of: first("ledger")),
      ),
      budget: (
        scale:  ask("scale", of: first("budget")),
        allocs: ask("info", of: all("sec")),
      ),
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
