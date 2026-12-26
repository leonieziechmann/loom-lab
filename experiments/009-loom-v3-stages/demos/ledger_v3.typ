// ==============================================================================
//  Loom v3 Demo 3 · Kontoauszug (Scope-Vererbung ↓ + Post-Scan Laufender Saldo!)
// ==============================================================================
// Zeigt das Zusammenspiel:
//   Intertwine: `scope` vererbt Wechselkurs/Waehrung ↓ -> `buchung` berechnet `eur`
//   Post:       `post.scan(Buchung, "eur")` berechnet laufenden Saldo (before/after/entry/exit/min/final) in 1 Pass!

#import "../loom_v3/lib.typ": schema, scope, agg, pre, post, motif, weave

#let Auszug  = schema.schema("auszug",  count: int)
#let Monat   = schema.schema("monat",   parents: "auszug", name: str, delta: float)
#let Buchung = schema.schema("buchung", parents: "monat",  label: str, eur: float)

#let buchung(label, amount, rate: auto) = motif(
  schema: Buchung,
  scope: scope.build(scope.get("rate", default: 1.0)),
  post: post.build(
    post.scan(Buchung, "eur", init: 1000.0, read: "after", into: "saldo"),
  ),
  measure: (ctx, _) => {
    let r = if rate == auto { ctx.rate } else { rate }
    ((label: label, eur: calc.round(amount * r, digits: 2)),)
  },
  draw: (ctx, pub, _, _) => [
    - #pub.label: #pub.eur EUR -> Saldo: *#calc.round(ctx.saldo, digits: 2) EUR*
  ],
  none,
)

#let monat(name, rate: auto, body) = motif(
  schema: Monat,
  scope: scope.build(scope.derive("rate", rate, default: 1.0)),
  aggregate: agg.build(agg.sum(Buchung, "eur", into: "delta", default: 0.0)),
  post: post.build(
    post.scan(Buchung, "eur", init: 1000.0, read: "entry", into: "anfang"),
    post.scan(Buchung, "eur", init: 1000.0, read: "exit",  into: "ende"),
  ),
  measure: (_, kids) => ((name: name, delta: calc.round(kids.delta, digits: 2)),),
  draw: (ctx, pub, _, body) => [
    == #pub.name (Anfang: #calc.round(ctx.anfang, digits: 2) -> Ende: *#calc.round(ctx.ende, digits: 2) EUR*, Delta: #pub.delta)
    #body
  ],
  body,
)

#let kontoauszug(body) = weave(
  max-passes: 1,
  debug: true,
  motif(
    schema: Auszug,
    aggregate: agg.build(agg.many(Monat, into: "monate")),
    post: post.build(
      post.scan(Buchung, "eur", init: 1000.0, read: "final", into: "end-saldo"),
      post.scan(Buchung, "eur", init: 1000.0, read: "min",   into: "min-saldo"),
    ),
    measure: (_, kids) => ((count: kids.monate.len()),),
    draw: (ctx, _, _, body) => [
      = Kontoauszug (Endsaldo: *#calc.round(ctx.end-saldo, digits: 2) EUR*, Tiefststand: #calc.round(ctx.min-saldo, digits: 2) EUR)
      #body
      #metadata((end: calc.round(ctx.end-saldo, digits: 2), min: calc.round(ctx.min-saldo, digits: 2)))<ledger-result>
    ],
    body,
  ),
)

#kontoauszug[
  #monat("Januar")[
    #buchung("Gehalt", 2500)
    #buchung("Miete", -1200)
    #buchung("Cloud USD", -200, rate: 0.92)
  ]
  #monat("Februar", rate: 0.90)[
    #buchung("US-Kunde", 1000)
    #buchung("Steuernachzahlung", -3200, rate: 1.0)
    #buchung("Bonus", 600, rate: 1.0)
  ]
]
