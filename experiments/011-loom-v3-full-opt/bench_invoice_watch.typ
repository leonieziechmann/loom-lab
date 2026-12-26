// ==============================================================================
//  Exp 011 · Realistic `invoice-pro` Watch Harness on `engines/loom-v3/`
// ==============================================================================
// Benchmarks BOTH Cold & Live `typst watch` on 250 Bundles (1.257 Motifs!):
//   - `draw: none` B=8 Auto-Chunking (`O(log_8 N)` on 250 bundles!)
//   - `agg.only(...)` Upward-Field-Projection -> editing `item.desc` triggers
//     0 misses on financial aggregation, `payment-goal`, and `bank-details` (EPC-QR)!
//   - `post.one` 1-Pass (0 injector!)

#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, post, motif, weave
#import "inv_state.typ": icfg

#let Invoice     = schema.schema("invoice",      total: dictionary, bank: (dictionary, type(none)), payment-goal: (dictionary, type(none)))
#let LineItems   = schema.schema("line-items",   parents: "invoice", total: dictionary, taxes: dictionary, count: int)
#let Bundle      = schema.schema("bundle",       parents: ("line-items", "bundle"), name: str, net: decimal, tax-rate: ratio, tax-cat: str)
#let Item        = schema.schema("item",         parents: ("line-items", "bundle"), name: str, desc: str, net: decimal, tax-rate: ratio, tax-cat: str)
#let Discount    = schema.schema("discount",     parents: ("line-items", "bundle"), name: str, percent: ratio)
#let PaymentGoal = schema.schema("payment-goal", parents: "invoice", days: int)
#let BankDetails = schema.schema("bank-details", parents: "invoice", iban: str, bic: str, reference: str)

#let _item-scope = scope.build(scope.get("tax-rate", default: 19%), scope.get("tax-cat", default: "S"))

// `only: ("net", "tax-rate", "tax-cat")` strips `desc` & `name` AT THE B=8 CHUNK BOUNDARY!
#let _bundle-agg = agg.build(
  agg.many(Item, only: ("net", "tax-rate", "tax-cat"), into: "items"),
  agg.many(Discount, only: ("percent",), into: "discounts"),
)

#let _line-items-agg = agg.build(
  agg.many(Item, only: ("net", "tax-rate", "tax-cat"), into: "items"),
  agg.many(Bundle, only: ("net", "tax-rate", "tax-cat"), into: "bundles"),
  agg.many(Discount, only: ("percent",), into: "discounts"),
)

#let _root-agg = agg.build(
  agg.one(LineItems, optional: false, into: "line-items"),
  agg.one(BankDetails, optional: true, into: "bank"),
  agg.one(PaymentGoal, optional: true, into: "payment-goal"),
)

#let _post-gross = post.build(
  post.one(LineItems, field: "total", scope: Invoice, into: "total"),
)

#let _item-measure(name, desc, qty, price, tax-rate) = (ctx, _) => {
  let rate = if tax-rate == auto { ctx.tax-rate } else { tax-rate }
  let net = calc.round(decimal(qty) * decimal(price), digits: 2)
  ((name: name, desc: desc, net: net, tax-rate: rate, tax-cat: ctx.tax-cat),)
}

#let _disc-measure(name, percent) = (_, _) => ((name: name, percent: percent),)

#let _bundle-measure(name) = (ctx, kids) => {
  let raw-net = decimal("0")
  for it in kids.items { raw-net += it.net }
  let disc = decimal("0")
  for d in kids.discounts { disc += decimal(d.percent / 100%) }
  let net = calc.round(raw-net * (decimal("1") - disc), digits: 2)
  let rate = if kids.items.len() > 0 { kids.items.at(0).tax-rate } else { ctx.tax-rate }
  ((name: name, net: net, tax-rate: rate, tax-cat: ctx.tax-cat),)
}

#let _line-items-measure(_, kids) = {
  let groups = (:)
  let cnt = 0
  for it in kids.items + kids.bundles {
    cnt += 1
    let k = repr(it.tax-rate) + ":" + it.tax-cat
    let cur = groups.at(k, default: (rate: it.tax-rate, cat: it.tax-cat, net: decimal("0")))
    cur.net += it.net
    groups.insert(k, cur)
  }
  for d in kids.discounts {
    let pct = decimal(d.percent / 100%)
    for (k, g) in groups.pairs() {
      g.net -= calc.round(g.net * pct, digits: 2)
      groups.insert(k, g)
    }
  }
  let net-tot = decimal("0")
  let gross-tot = decimal("0")
  let taxes = (:)
  for (k, g) in groups.pairs() {
    let ta = calc.round(g.net * decimal(g.rate / 100%), digits: 2)
    net-tot += g.net
    gross-tot += g.net + ta
    taxes.insert(k, (rate: g.rate, basis: g.net, amount: ta))
  }
  let fin = (total: (net: net-tot, gross: gross-tot), taxes: taxes, count: cnt)
  (fin, fin)
}

// Per-bundle pure builder -> unchanged bundles hit `comemo` in O(1) during `typst watch`!
#let _build-bundle(b, desc-override, price-bump) = {
  let rate = if calc.rem(b, 5) == 0 { 7% } else { 19% }
  let d1 = if desc-override != none { desc-override } else { "Konzeption" }
  let p1 = decimal("120.00") + decimal(price-bump)
  motif(
    schema: Bundle,
    scope: scope.build(scope.derive("tax-rate", rate, default: 19%), scope.get("tax-cat", default: "S")),
    aggregate: _bundle-agg,
    measure: _bundle-measure("Paket " + str(b + 1)),
    [
      #motif(schema: Item, scope: _item-scope, measure: _item-measure("Beratung " + str(b + 1), d1, 2, p1, auto), none)
      #motif(schema: Item, scope: _item-scope, measure: _item-measure("Umsetzung " + str(b + 1), "Entwicklung", 4, decimal("95.50"), auto), none)
      #motif(schema: Item, scope: _item-scope, measure: _item-measure("Review " + str(b + 1), "QA", 1, decimal("80.00"), auto), none)
      #motif(schema: Discount, measure: _disc-measure("Paketrabatt", 5%), none)
    ],
  )
}

#weave(
  inputs: (invoice-nr: "RE-2026-042", currency: "EUR"),
  debug: icfg.debug,
  motif(
    schema: Invoice,
    scope: scope.build(scope.get("invoice-nr"), scope.get("currency")),
    aggregate: _root-agg,
    measure: (ctx, kids) => {
      let li = kids.at("line-items")
      ((total: li.total, bank: kids.bank, payment-goal: kids.at("payment-goal")), li.total)
    },
    draw: (ctx, pub, _, body) => [
      = Rechnung #ctx.invoice-nr (Brutto: *#pub.total.gross #ctx.currency*)
      #body
      #metadata(pub.total)<inv-total>
    ],
    [
      #motif(
        schema: PaymentGoal,
        scope: scope.build(scope.get("currency", default: "EUR")),
        post: _post-gross,
        measure: (_, _) => ((days: 14),),
        draw: (ctx, pub, _, _) => [Zahlbar in #pub.days Tagen: *#ctx.total.gross #ctx.currency*.],
        none,
      )
      #motif(
        schema: LineItems,
        scope: scope.build(scope.put("tax-rate", 19%), scope.get("currency", default: "EUR")),
        aggregate: _line-items-agg,
        measure: _line-items-measure,
        draw: (ctx, _, view, _) => [Positionen: #view.count · Netto: #view.total.net · Brutto: #view.total.gross #ctx.currency],
        [
          #for b in range(icfg.bundles) {
            let d-ov = if b == icfg.edit-idx { icfg.edit-desc } else { none }
            let p-bp = if b == icfg.edit-idx { icfg.edit-price-bump } else { 0 }
            _build-bundle(b, d-ov, p-bp)
          }
          #motif(schema: Item, scope: _item-scope, measure: _item-measure("Setup", "Einrichtung", 1, decimal("250.00"), 19%), none)
          #motif(schema: Discount, measure: _disc-measure("Treuerabatt", 2%), none)
        ],
      )
      #motif(
        schema: BankDetails,
        scope: scope.build(scope.get("invoice-nr"), scope.get("currency", default: "EUR")),
        post: _post-gross,
        measure: (ctx, _) => ((iban: "DE89370400440532013000", bic: "COBADEFFXXX", reference: ctx.invoice-nr),),
        draw: (ctx, pub, _, _) => [IBAN `#pub.iban` · EPC-QR: *#ctx.total.gross #ctx.currency*],
        none,
      )
    ],
  ),
)
