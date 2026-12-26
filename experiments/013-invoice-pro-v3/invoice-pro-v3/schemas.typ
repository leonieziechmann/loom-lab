// ==============================================================================
//  invoice-pro · Typed Loom v3 Schemas (Block-DSL + `loom.matcher`)
// ==============================================================================
// Single source of truth for hierarchy, cardinality, context contracts, upward
// signals, and domain invariants — 0% runtime cost in Release mode, full
// Provenance + Matcher-Diff diagnostics in Dev mode & Provider unit tests!

#import "loom-wrapper.typ": schema, matcher as m
#import "utils/types.typ"

// --- Reusable Matcher Patterns for Internal Signals ---

#let resolved-tax = (
  rate: types.ratio-like,
  category: types.tax-code,
  label: m.optional(types.text-like),
  grounds: m.optional(types.text-like),
)

#let applied-item-modifier = (
  name: types.text-like,
  description: m.optional(types.text-like),
  type: m.choice("relative", "absolute"),
  display: m.choice(decimal, float, int, ratio),
  absolute: decimal,
)

#let item-signal = (
  name: types.text-like,
  description: m.optional(types.text-like),
  date: m.optional(types.date-like),
  quantity: decimal,
  base-quantity: decimal,
  unit: m.any(),
  price: decimal,
  total: decimal,
  unmodified-total: decimal,
  tax: resolved-tax,
  discounts: m.many(applied-item-modifier),
  surcharge: m.many(applied-item-modifier),
  item-id: m.any(),
  reference: m.optional(str),
)

#let modifier-signal = (
  name: types.text-like,
  description: m.optional(types.text-like),
  type: m.choice("relative", "absolute"),
  amount: m.choice(decimal, float, int),
  is-gross: bool,
)

#let money-pair = (
  net: decimal,
  gross: decimal,
)

// --- Motif Schemas ---

#let InvoiceRoot = schema.schema("root", {
  import schema.rules as r
  r.root()
  r.provides((
    invoice-nr: m.optional(types.text-like),
    sender: dictionary,
    locale: dictionary,
    theme: dictionary,
  ))
  r.public((
    total: m.choice((:), money-pair),
    formated-total: dictionary,
    bank: m.optional((iban: str, bic: str, reference: m.optional(types.text-like))),
  ))
})

#let LineItems = schema.schema("line-items", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.cardinality(max: 1, per: InvoiceRoot)
  r.expects((
    locale: (
      format: (
        currency: function,
        currency-fine: function,
        percent: function,
        number: function,
        date: function,
      ),
      strings: dictionary,
    ),
    theme: (line-items: function),
  ))
  r.provides((
    input-gross: bool,
    tax: types.tax-like,
    tax-mode: types.tax-mode,
    tax-exempt-small-biz: bool,
  ))
  r.public((
    total: money-pair,
    formated-total: (net: types.text-like, gross: types.text-like),
    item-data: (
      items: m.many(item-signal),
      taxes: dictionary,
      net-total: decimal,
      gross-total: decimal,
      unmodified-net-total: decimal,
      tax-mode: types.tax-mode,
      discounts: array,
      surcharges: array,
    ),
  ), strict: true)
  r.invariant("gross >= net", (_, pub, _) => pub.total.gross >= pub.total.net)
})

#let Bundle = schema.schema("bundle", {
  import schema.rules as r
  r.parents(LineItems, "bundle")
  r.inside(InvoiceRoot)
  r.expects((
    locale: (normalize: (money: function, money-fine: function)),
    tax-mode: types.tax-mode,
  ))
  r.provides((
    input-gross: bool,
    tax: resolved-tax,
    tax-mode: types.tax-mode,
  ))
  r.public((
    items: m.many(item-signal),
  ), strict: true)
})

#let Item = schema.schema("item", {
  import schema.rules as r
  r.parents(LineItems, Bundle)
  r.expects((
    locale: (normalize: (money: function, money-fine: function)),
    tax-mode: types.tax-mode,
  ))
  r.public(item-signal, strict: true)
})

#let Modifier = schema.schema("modifier", {
  import schema.rules as r
  r.parents(LineItems, Bundle)
  r.expects((
    locale: (normalize: (money: function)),
  ))
  r.public(modifier-signal, strict: true)
})

#let BankDetails = schema.schema("bank-details", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.not-inside(LineItems)
  r.expects((
    theme: (bank-details: function),
    locale: (strings: dictionary, currency: dictionary),
  ))
  r.public((
    iban: str,
    bic: str,
    reference: m.optional(types.text-like),
  ), strict: true)
})

#let PaymentGoal = schema.schema("payment-goal", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.cardinality(max: 1, per: InvoiceRoot)
  r.not-inside(LineItems)
  r.expects((
    locale: (strings: dictionary, format: (currency: function, date: function)),
    theme: (payment-goal: function),
  ))
  r.public((
    days: m.optional(int),
    date: m.optional(m.choice(datetime, str, content)),
  ), strict: true)
})

#let Signature = schema.schema("signature", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.not-inside(LineItems)
  r.expects((
    theme: (signature: function),
    locale: (strings: dictionary),
  ))
})
