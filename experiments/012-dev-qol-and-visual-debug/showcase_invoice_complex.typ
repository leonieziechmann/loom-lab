// ==============================================================================
//  Exp 012 · Complex Multi-Page Invoice Showcase (Zero-Displacement X-Ray + Report)
// ==============================================================================
// Demonstrates:
//   - Realistic complex layout: 2-column header grid, multi-page item table,
//     inline badge motifs inside table cells, nested bundles, payment-goal,
//     bank-details with QR box, and footer!
//   - Switchable via `--input xray=none|gutter|boxes|errors`, `--input buggy=true|false`,
//     `--input report=true|false`
//   - Emits `<layout-probe>` metadata markers to mathematically prove 0.00pt shift!

#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, post, motif, matcher, weave

#let xray-mode  = sys.inputs.at("xray", default: "gutter")
#let is-buggy   = sys.inputs.at("buggy", default: "true") == "true"
#let add-report = sys.inputs.at("report", default: "true") == "true"
#let run-mode   = if xray-mode != "none" or add-report { "dev" } else { "release" }

#set page(
  paper: "a4",
  margin: (left: 22mm, right: 34mm, top: 16mm, bottom: 16mm),
)
#set text(size: 8.5pt, fill: rgb("#1e293b"))

// --- Block-DSL Schemas using `matcher` ---
#let m = matcher
#let tax-mode-pat = m.choice("exclusive", "inclusive")
#let tax-pat = (rate: decimal, category: m.choice("S", "Z", "E"))

#let InvoiceRoot = schema.schema("root", {
  import schema.rules as r
  r.root()
  r.provides((invoice-nr: str, tax-mode: tax-mode-pat))
})

#let HeaderBlock = schema.schema("header-block", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.expects((invoice-nr: str, sender: (name: str, city: str)))
})

#let LineItems = schema.schema("line-items", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.cardinality(max: 1, per: InvoiceRoot)
  r.expects((tax-mode: tax-mode-pat, currency: str))
  r.provides((tax: tax-pat, tax-mode: tax-mode-pat))
  r.public((
    net: decimal,
    tax-total: decimal,
    gross: decimal,
    item-count: m.where(int, n => n >= 1, label: ">= 1"),
  ), strict: true)
  r.invariant("gross >= net", (_, pub, _) => pub.gross >= pub.net)
})

#let Bundle = schema.schema("bundle", {
  import schema.rules as r
  r.parents(LineItems, "bundle")
  r.public((name: str, net: decimal, tax: tax-pat, rows: m.many(m.any())))
})

#let Item = schema.schema("item", {
  import schema.rules as r
  r.parents(LineItems, Bundle)
  r.expects((tax: tax-pat, tax-mode: tax-mode-pat))
  r.public((
    name: str,
    desc: m.optional(str),
    qty: m.where(int, q => q >= 1, label: ">= 1"),
    price: decimal,
    net: decimal,
    tax: tax-pat,
  ), strict: true)
})

#let InlineTaxBadge = schema.schema("tax-badge", {
  import schema.rules as r
  r.inside(InvoiceRoot)
})

#let PaymentGoal = schema.schema("payment-goal", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.cardinality(max: 1, per: InvoiceRoot)
  r.public((days: int))
})

#let BankDetails = schema.schema("bank-details", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.not-inside(LineItems)
  r.expects((invoice-nr: str))
  r.public((iban: str, bic: str))
})

// --- Format helper ---
#let eur(d) = {
  let cents = calc.round(float(d) * 100)
  let whole = calc.quo(cents, 100)
  let rem = calc.rem(cents, 100)
  let rs = if rem < 10 { "0" + str(rem) } else { str(rem) }
  str(whole) + "," + rs + " €"
}

// --- Components ---
#let make-item(name, desc: none, qty: 1, price: decimal("100.00")) = motif(
  schema: Item,
  id: name,
  scope: scope.build(scope.get("tax"), scope.get("tax-mode")),
  measure: (ctx, _) => {
    let t = ctx.at("tax", default: (rate: decimal("0.19"), category: "S"))
    let safe-t = if type(t) == dictionary and "rate" in t { t } else { (rate: decimal("0.19"), category: "S") }
    let net = decimal(qty) * price
    ((name: name, desc: desc, qty: qty, price: price, net: net, tax: safe-t), none)
  },
  none,
)

#let make-bundle(name, tax-override: none, body) = motif(
  schema: Bundle,
  id: name,
  scope: if tax-override != none {
    scope.build(scope.put("tax", tax-override))
  } else { scope.empty },
  aggregate: agg.build(agg.many(Item, only: ("name", "qty", "price", "net", "tax"), into: "items")),
  measure: (_, kids) => {
    let net = kids.items.map(i => i.net).sum(default: decimal("0"))
    let first-t = if kids.items.len() > 0 { kids.items.at(0).tax } else { (rate: decimal("0.19"), category: "S") }
    ((name: name, net: net, tax: first-t, rows: kids.items), none)
  },
  body,
)

#let inline-badge(code) = motif(
  schema: InlineTaxBadge,
  id: code,
  draw: (_, _, _, _) => box(
    fill: rgb("#eff6ff"), stroke: 0.4pt + rgb("#93c5fd"), radius: 2pt, inset: (x: 3pt, y: 1pt),
    text(size: 6.5pt, fill: rgb("#1d4ed8"), weight: "bold")[#code],
  ),
  none,
)

#let make-header() = motif(
  schema: HeaderBlock,
  scope: scope.build(scope.get("invoice-nr"), scope.get("sender"), scope.get("recipient")),
  measure: (ctx, _) => (none, (nr: ctx.invoice-nr, sender: ctx.sender, rec: ctx.recipient)),
  draw: (_, _, view, _) => [
    #metadata("header-top")<layout-probe>
    #grid(
      columns: (1.2fr, 1fr),
      gutter: 12pt,
      [
        #text(size: 13pt, weight: "bold", fill: rgb("#0f172a"))[#view.sender.name] \
        #text(size: 7.5pt, fill: rgb("#64748b"))[#view.sender.street · #view.sender.city]
        #v(8pt)
        #text(size: 7pt, fill: rgb("#64748b"))[Empfänger] \
        *#view.rec.name* \ #view.rec.street \ #view.rec.city
      ],
      align(right, block(
        width: 100%, fill: rgb("#f8fafc"), stroke: 0.6pt + rgb("#cbd5e1"), radius: 5pt, inset: 8pt,
      )[
        #align(left)[
          #text(size: 11pt, weight: "bold", fill: rgb("#1d4ed8"))[RECHNUNG] \
          #v(3pt)
          #grid(
            columns: (auto, 1fr), row-gutter: 3pt, column-gutter: 8pt,
            text(size: 7.5pt, fill: rgb("#64748b"))[Nr.:], text(size: 7.5pt, weight: "bold")[#view.nr],
            text(size: 7.5pt, fill: rgb("#64748b"))[Datum:], text(size: 7.5pt)[25.12.2026],
            text(size: 7.5pt, fill: rgb("#64748b"))[Steuer:], text(size: 7.5pt)[Exkl. MwSt.],
          )
        ]
      ]),
    )
    #v(10pt)
  ],
  none,
)

#let make-line-items(body) = motif(
  schema: LineItems,
  scope: scope.build(
    scope.derive("tax-mode", auto, default: "exclusive"),
    scope.get("currency"),
    scope.put("tax", (rate: decimal("0.19"), category: "S")),
  ),
  aggregate: agg.build(
    agg.many(Item, only: ("name", "qty", "price", "net", "tax"), into: "items"),
    agg.many(Bundle, into: "bundles"),
  ),
  measure: (_, kids) => {
    let all-rows = ()
    for b in kids.bundles {
      all-rows.push((is-bundle: true, name: b.name, qty: 1, price: b.net, net: b.net, rate: b.tax.rate, cat: b.tax.category))
      for it in b.rows {
        all-rows.push((is-bundle: false, name: "  · " + it.name, qty: it.qty, price: it.price, net: it.net, rate: it.tax.rate, cat: it.tax.category))
      }
    }
    for it in kids.items {
      all-rows.push((is-bundle: false, name: it.name, qty: it.qty, price: it.price, net: it.net, rate: it.tax.rate, cat: it.tax.category))
    }
    let net = all-rows.filter(r => not r.is-bundle).map(r => r.net).sum(default: decimal("0"))
    let tax-t = all-rows.filter(r => not r.is-bundle).map(r => r.net * r.rate).sum(default: decimal("0"))
    let gross = net + tax-t
    let pub = (net: net, tax-total: tax-t, gross: gross, item-count: all-rows.filter(r => not r.is-bundle).len())
    (pub, (rows: all-rows, ..pub))
  },
  draw: (_, _, view, body) => [
    #metadata("table-top")<layout-probe>
    #block(above: 0pt, below: 4pt)[#text(size: 10pt, weight: "bold")[Leistungsübersicht (#view.item-count Positionen)]]
    #table(
      columns: (auto, 1fr, auto, auto, auto, auto),
      stroke: (x: none, y: 0.4pt + rgb("#cbd5e1")),
      inset: (x: 5pt, y: 4.5pt),
      fill: (_, y) => if y == 0 { rgb("#f1f5f9") } else { none },
      table.header([*Pos*], [*Leistung*], [*Menge*], [*Steuer*], [*Einzel*], [*Netto*]),
      ..view.rows.enumerate().map(((idx, r)) => (
        text(size: 7.5pt, fill: rgb("#64748b"))[#(idx + 1)],
        if r.is-bundle { text(weight: "bold")[#r.name] } else { [#r.name] },
        align(right)[#r.qty],
        align(center)[#if r.is-bundle [—] else {
          box(
            fill: rgb("#eff6ff"), stroke: 0.4pt + rgb("#93c5fd"), radius: 2pt, inset: (x: 3pt, y: 1pt),
            text(size: 6.5pt, fill: rgb("#1d4ed8"), weight: "bold")[#(str(calc.round(float(r.rate) * 100)) + "% " + r.cat)],
          )
        }],
        align(right)[#eur(r.price)],
        align(right)[#if r.is-bundle { text(weight: "bold")[#eur(r.net)] } else { eur(r.net) }],
      )).flatten(),
    )
    #v(4pt)
    #metadata("totals-pos")<layout-probe>
    #align(right, block(width: 62%, fill: rgb("#f8fafc"), stroke: 0.6pt + rgb("#cbd5e1"), radius: 4pt, inset: 7pt)[
      #grid(
        columns: (1fr, auto), row-gutter: 3pt, column-gutter: 10pt,
        [Zwischensumme Netto:], align(right)[#eur(view.net)],
        [MwSt. gesamt:], align(right)[#eur(view.tax-total)],
        text(weight: "bold", size: 9.5pt)[Gesamtbetrag Brutto:], align(right, text(weight: "bold", size: 9.5pt, fill: rgb("#1d4ed8"))[#eur(view.gross)]),
      )
    ])
    #v(8pt)
    #body
  ],
  body,
)

#let make-payment-goal(days: 14) = motif(
  schema: PaymentGoal,
  post: post.build(post.one(LineItems, field: "gross", into: "gross", default: decimal("0"))),
  measure: (_, _) => ((days: days), (days: days)),
  draw: (ctx, _, view, _) => [
    #metadata("payment-goal-pos")<layout-probe>
    #block(width: 100%, fill: rgb("#f8fafc"), stroke: (left: 2.5pt + rgb("#7c3aed"), rest: 0.4pt + rgb("#cbd5e1")), radius: 3pt, inset: 7pt)[
      Bitte überweisen Sie den Bruttobetrag von *#eur(ctx.gross)* innerhalb von *#view.days Tagen* unter Angabe der Rechnungsnummer.
    ]
    #v(6pt)
  ],
  none,
)

#let make-bank-details(iban: "DE89 3704 0044 0532 0130 00", bic: "COBADEFFXXX") = motif(
  schema: BankDetails,
  scope: scope.build(scope.get("invoice-nr"), scope.get("sender")),
  post: post.build(post.one(LineItems, field: "gross", into: "gross", default: decimal("0"))),
  measure: (_, _) => ((iban: iban, bic: bic), (iban: iban, bic: bic)),
  draw: (ctx, _, view, _) => [
    #metadata("bank-pos")<layout-probe>
    #block(width: 100%, stroke: 0.6pt + rgb("#cbd5e1"), radius: 4pt, inset: 8pt)[
      #grid(
        columns: (1fr, auto), gutter: 10pt, align: horizon,
        [
          *Bankverbindung* \
          Empfänger: #ctx.sender.name · IBAN: #raw(view.iban) · BIC: #raw(view.bic) \
          Verwendungszweck: *#ctx.invoice-nr* · Betrag: *#eur(ctx.gross)*
        ],
        box(width: 34pt, height: 34pt, fill: rgb("#f1f5f9"), stroke: 0.6pt + rgb("#94a3b8"), radius: 3pt,
          align(center + horizon, text(size: 6.5pt, weight: "bold")[EPC\ QR])),
      )
    ]
  ],
  none,
)

// --- Build Realistic Multi-Page Invoice Document (24 items spanning Page 1 -> Page 2!) ---
#let invoice-doc = motif(
  schema: InvoiceRoot,
  id: "RE-2026-0042",
  scope: scope.build(
    scope.put("invoice-nr", "RE-2026-0042"),
    scope.put("tax-mode", "exclusive"),
    scope.put("currency", "EUR"),
    scope.put("sender", (name: "Loom Engineering GmbH", street: "Forschungsweg 7", city: "03046 Cottbus")),
    scope.put("recipient", (name: "Nordstern Design AG", street: "Alsterufer 18", city: "20354 Hamburg")),
  ),
  aggregate: agg.build(agg.one(LineItems, into: "li"), agg.one(BankDetails, into: "bank")),
  measure: (_, kids) => (none, kids),
  draw: (_, _, _, body) => body,
  [
    #make-header()

    // Intentional Bug #1 when `is-buggy`: stray Item directly under Root!
    #if is-buggy {
      make-item("Verirrtes Express-Item", price: decimal("45.00"))
    }

    #make-line-items[
      // Intentional Bug #2 when `is-buggy`: Bundle overwrites `tax` with string `"19%"`!
      #make-bundle("Architektur-Workshop", tax-override: if is-buggy { "19%" } else { none })[
        #make-item("Anforderungsanalyse & Datenfluss-Design", qty: 2, price: decimal("180.00"))
        #make-item("Comemo-Cache Profiling & Optimierung", qty: 3, price: decimal("195.00"))
      ]
      #make-bundle("Umsetzung & Qualitätssicherung")[
        #make-item("Schema-DSL & Matcher-Integration", qty: 2, price: decimal("165.00"))
        #make-item("Provider-Testsuite & Isolierte Fixtures", qty: 2, price: decimal("155.00"))
      ]
      // Enough items to naturally cross from Page 1 onto Page 2 (tests multi-page X-Ray brackets!)
      #for i in range(1, 29) {
        make-item("Arbeitspaket #" + str(i) + " · Komponenten-Review & Doku", qty: 1, price: decimal("85.00"))
      }
    ]

    #block(below: 6pt)[Hinweis zur Steuerregelung: Es gilt der reguläre Satz #inline-badge("19% USt (S)") gemäß § 12 UStG.]
    #make-payment-goal(days: 14)
    #make-bank-details()
  ],
)

#weave(
  mode: run-mode,
  xray: xray-mode,
  report: add-report,
  xray-margins: (left: 22mm, right: 34mm, top: 16mm, bottom: 16mm),
  invoice-doc,
)
