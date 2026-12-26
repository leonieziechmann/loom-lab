// ==============================================================================
//  Loom v3 Demo 1 · `invoice-pro` Architektur in Loom v3
// ==============================================================================
// Zeigt die 4 zentralen v3-Hebel direkt am echten `invoice-pro`-Datenfluss:
//   1. Typisierte `schema(...)` inkl. `parents:`-Regeln (ersetzt `__parent`-Hack)
//   2. Deklaratives `agg.one`/`agg.many` (ersetzt 27 Zeilen `collect-signals` + `assert`)
//   3. `post.one(LineItems, field: "total")` -> **1 Pass, NULL `injector`, NULL Pass 2!**
//   4. `agg.compute` als Mittelweg fuer echte Rabatt-/Steuergruppen-Logik
//
// Knobs via `--input`: `bundles` (default 25 -> ~160 Motifs wie `05_invoice_pro`), `debug` (true|false)

#import "../loom_v3/lib.typ": schema, scope, agg, pre, post, motif, weave

// --- 1. Typisierte Schemas (Vertrag + Debugging + Parent-Validierung) ---
#let Invoice     = schema.schema("invoice",      total: dictionary, bank: (dictionary, type(none)), payment-goal: (dictionary, type(none)))
#let LineItems   = schema.schema("line-items",   parents: "invoice", total: dictionary, taxes: dictionary, items: array, discounts: array)
#let Bundle      = schema.schema("bundle",       parents: ("line-items", "bundle"), name: str, net: decimal, tax-rate: ratio, tax-cat: str, qty: int)
#let Item        = schema.schema("item",         parents: ("line-items", "bundle"), name: str, desc: str, net: decimal, tax-rate: ratio, tax-cat: str, qty: int)
#let Discount    = schema.schema("discount",     parents: ("line-items", "bundle"), name: str, percent: ratio)
#let PaymentGoal = schema.schema("payment-goal", parents: "invoice", days: int)
#let BankDetails = schema.schema("bank-details", parents: "invoice", iban: str, bic: str, reference: str)

// --- 2. Gehoistete Scopes & Aggregatoren (O(1) einmalig erstellt!) ---
#let _item-scope = scope.build(
  scope.get("tax-rate", default: 19%),
  scope.get("tax-cat", default: "S"),
  scope.get("tax-mode", default: "exclusive"),
)

#let _bundle-agg = agg.build(
  agg.many(Item, only: ("name", "net", "tax-rate", "tax-cat", "qty"), into: "items"),
  agg.many(Bundle, into: "sub-bundles"),
  agg.many(Discount, into: "discounts"),
)

// Finanz-Aggregation (Steuergruppen + globale Rabatte) via `.compute` Mittelweg
#let _calc-financials(items, bundles, discounts, tax-mode) = {
  let all-lines = items + bundles
  let groups = (:)
  for it in all-lines {
    let k = repr(it.tax-rate) + ":" + it.tax-cat
    let cur = groups.at(k, default: (rate: it.tax-rate, cat: it.tax-cat, net: decimal("0")))
    cur.net += it.net
    groups.insert(k, cur)
  }
  let applied-disc = ()
  for d in discounts {
    let d-total = decimal("0")
    let pct = decimal(d.percent / 100%)
    for (k, g) in groups.pairs() {
      let delta = calc.round(g.net * pct, digits: 2)
      g.net -= delta
      d-total += delta
      groups.insert(k, g)
    }
    applied-disc.push((name: d.name, percent: d.percent, amount: d-total))
  }
  let net-total = decimal("0")
  let gross-total = decimal("0")
  let taxes = (:)
  for (k, g) in groups.pairs() {
    let tax-amt = calc.round(g.net * decimal(g.rate / 100%), digits: 2)
    net-total += g.net
    gross-total += g.net + tax-amt
    taxes.insert(k, (rate: g.rate, cat: g.cat, basis: g.net, amount: tax-amt))
  }
  (
    items: all-lines,
    discounts: applied-disc,
    taxes: taxes,
    total: (net: net-total, gross: gross-total),
  )
}

#let _line-items-agg = agg.build(
  agg.many(Item, into: "items"),
  agg.many(Bundle, into: "bundles"),
  agg.many(Discount, into: "discounts"),
)

#let _root-agg = agg.build(
  agg.one(LineItems, into: "line-items", optional: false),
  agg.one(BankDetails, into: "bank", optional: true),
  agg.one(PaymentGoal, into: "payment-goal", optional: true),
)

// Peer-Broadcast per `post.one`: kein Pass 2, kein `injector`!
#let _post-gross = post.build(
  post.one(LineItems, field: "total", scope: Invoice, into: "total"),
)

// --- 3. Komponenten (100 % typisches Loom `scope -> agg -> measure -> post -> draw`) ---
#let item(name, desc: "", qty: 1, price: decimal("0"), tax-rate: auto) = motif(
  schema: Item,
  scope: _item-scope,
  measure: (ctx, _) => {
    let rate = if tax-rate == auto { ctx.tax-rate } else { tax-rate }
    let net = calc.round(decimal(qty) * decimal(price), digits: 2)
    ((name: name, desc: desc, net: net, tax-rate: rate, tax-cat: ctx.tax-cat, qty: qty),)
  },
  none,
)

#let discount(name, percent) = motif(
  schema: Discount,
  measure: (_, _) => ((name: name, percent: percent),),
  none,
)

#let bundle(name, qty: 1, tax-rate: auto, body) = motif(
  schema: Bundle,
  scope: scope.build(
    scope.derive("tax-rate", tax-rate, default: 19%),
    scope.get("tax-cat", default: "S"),
  ),
  aggregate: _bundle-agg,
  measure: (ctx, kids) => {
    let sub = kids.items + kids.sub-bundles
    let raw-net = sub.map(x => x.net).sum(default: decimal("0"))
    let disc-factor = decimal("1") - kids.discounts.map(d => decimal(d.percent / 100%)).sum(default: decimal("0"))
    let net = calc.round(raw-net * disc-factor * decimal(qty), digits: 2)
    let rate = if sub.len() > 0 { sub.at(0).tax-rate } else { ctx.tax-rate }
    ((name: name, net: net, tax-rate: rate, tax-cat: ctx.tax-cat, qty: qty),)
  },
  body,
)

#let line-items(tax-rate: 19%, tax-mode: "exclusive", body) = motif(
  schema: LineItems,
  scope: scope.build(
    scope.put("tax-rate", tax-rate),
    scope.derive("tax-mode", tax-mode, default: "exclusive"),
    scope.get("currency", default: "EUR"),
  ),
  aggregate: _line-items-agg,
  measure: (ctx, kids) => {
    let fin = _calc-financials(kids.items, kids.bundles, kids.discounts, ctx.tax-mode)
    (fin, fin)
  },
  draw: (ctx, _, view, _) => [
    == Positionen (#view.items.len() Zeilen)
    Netto: #view.total.net #ctx.currency | Brutto: *#view.total.gross #ctx.currency*
  ],
  body,
)

#let payment-goal(days: 14) = motif(
  schema: PaymentGoal,
  scope: scope.build(scope.get("currency", default: "EUR")),
  post: _post-gross,
  measure: (_, _) => ((days: days),),
  draw: (ctx, pub, _, _) => [
    Zahlbar binnen #pub.days Tagen: *#ctx.total.gross #ctx.currency* (via `post.one`, 1 Pass!).
  ],
  none,
)

#let bank-details(iban: "", bic: "", reference: auto) = motif(
  schema: BankDetails,
  scope: scope.build(
    scope.get("invoice-nr", default: "INV-000"),
    scope.get("currency", default: "EUR"),
  ),
  post: _post-gross,
  measure: (ctx, _) => {
    let ref = if reference == auto { ctx.invoice-nr } else { reference }
    ((iban: iban, bic: bic, reference: ref),)
  },
  draw: (ctx, pub, _, _) => [
    Überweisung an `#pub.iban` (Ref: `#pub.reference`, EPC-QR-Betrag: *#ctx.total.gross #ctx.currency*).
  ],
  none,
)

#let invoice-doc(invoice-nr: "2026-001", currency: "EUR", debug: true, body) = weave(
  inputs: (invoice-nr: invoice-nr, currency: currency),
  max-passes: 1, // <-- 1 PASS! Kein injector!
  debug: debug,
  motif(
    schema: Invoice,
    scope: scope.build(scope.get("invoice-nr"), scope.get("currency")),
    aggregate: _root-agg,
    measure: (ctx, kids) => {
      let li = kids.at("line-items")
      let pub = (
        total: li.total,
        bank: kids.bank,
        payment-goal: kids.at("payment-goal"),
      )
      let zugferd = (
        nr: ctx.invoice-nr,
        net: li.total.net,
        gross: li.total.gross,
        iban: if kids.bank != none { kids.bank.iban } else { none },
        due-days: if kids.at("payment-goal") != none { kids.at("payment-goal").days } else { none },
      )
      (pub, zugferd)
    },
    draw: (ctx, pub, view, body) => [
      = Rechnung #ctx.invoice-nr (Gesamt: #pub.total.gross #ctx.currency)
      #body
      #metadata(view)<invoice-zugferd>
    ],
    body,
  ),
)

// --- 4. Benchmark-Dokument (default: 25 Bundles x 3 Items + Rabatt + Einzelpositionen = ~160 Motifs) ---
#let n-bundles = int(sys.inputs.at("bundles", default: "25"))
#let do-debug  = sys.inputs.at("debug", default: "true") == "true"

#invoice-doc(invoice-nr: "RE-2026-042", debug: do-debug)[
  #payment-goal(days: 14)
  #line-items(tax-rate: 19%)[
    #for b in range(n-bundles) {
      let rate = if calc.rem(b, 5) == 0 { 7% } else { 19% }
      bundle("Paket " + str(b + 1), tax-rate: rate)[
        #item("Beratung " + str(b + 1), desc: "Konzeption", qty: 2, price: decimal("120.00"))
        #item("Umsetzung " + str(b + 1), desc: "Entwicklung", qty: 4, price: decimal("95.50"))
        #item("Review " + str(b + 1), desc: "QA", qty: 1, price: decimal("80.00"))
        #discount("Paketrabatt", 5%)
      ]
    }
    #item("Pauschale Einrichtung", desc: "Setup", qty: 1, price: decimal("250.00"), tax-rate: 19%)
    #item("Fachliteratur", desc: "Handbuch", qty: 3, price: decimal("29.90"), tax-rate: 7%)
    #discount("Treuerabatt", 2%)
  ]
  #bank-details(iban: "DE89370400440532013000", bic: "COBADEFFXXX")
]
