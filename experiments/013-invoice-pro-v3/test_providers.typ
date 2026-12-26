// ==============================================================================
//  Exp 013 · Real Provider-Pattern Unit-Test Suite for `invoice-pro-v3`!
// ==============================================================================
// Demonstrates testing REAL `invoice-pro` components (`bank-details`, `payment-goal`,
// `bundle`, `line-items`, `item`) in total isolation using composable `provider`s:
//   - ZERO repeated `key: <invoice-pro:v3>` (`test.run` & `provider.child` auto-detect!)
//   - Minimal `partial: true` mocks that STILL strictly type-check provided fields
//     and immediately reject misspelled/unknown keys!

#import "invoice-pro-v3/lib.typ": *
#import "invoice-pro-v3/locale/lang/base.typ": base-language
#import "invoice-pro-v3/locale/region/base.typ": base-region

#let eval-loc   = (locale.de-de)(base-language, base-region)
#let eval-theme = ((themes.DIN-5008)())()
#let tax-19 = (rate: decimal("0.19"), category: "S", label: [19%], grounds: none)
#let tax-7  = (rate: decimal("0.07"), category: "S", label: [7%], grounds: none)

// 1. Reusable `invoice-pro` test preset (write ONCE, compose everywhere!)
#let de-invoice-env = provider.define("de-invoice-env", {
  import provider.rules as p
  p.scope((
    invoice-nr: "RE-2026-UNIT-01",
    sender: (name: "Jane Doe Consulting"),
    locale: eval-loc,
    theme: eval-theme,
    tax: tax-19,
    tax-mode: "exclusive",
    tax-exempt-small-biz: false,
    input-gross: false,
  ))
})

// --- Test 1: Isolated `bank-details` via 1-line `partial: true` `p.post` ---
#let bank-env = provider.define("bank-unit-env", {
  import provider.rules as p
  p.use(de-invoice-env)
  p.parent(schemas.InvoiceRoot)
  p.post(schemas.LineItems, (total: (net: decimal("100.00"), gross: decimal("119.00"))), partial: true)
})
#let r-bank = test.run(bank-env, bank-details(
  bank: "Musterbank AG",
  iban: "DE89370400440532013000",
  bic: "COBADEFFXXX",
))
#test.expect-ok(r-bank)
#assert.eq(r-bank.public.iban, "DE89370400440532013000")
#assert.eq(r-bank.public.reference, "RE-2026-UNIT-01")
#assert.eq(r-bank.trace.states.at("n0").post-vals.li-total.gross, decimal("119.00"))

// --- Test 2: Isolated `payment-goal` via `p.post` ---
#let r-pg = test.run(bank-env, payment-goal(days: 14))
#test.expect-ok(r-pg)
#assert.eq(r-pg.public.days, 14)
#assert.eq(r-pg.trace.states.at("n0").post-vals.li-total.gross, decimal("119.00"))

// --- Test 3: Isolated `bundle` mixed-tax-bracket split via `provider.child(Item, ...)` ---
#let bundle-env = provider.define("bundle-unit-env", {
  import provider.rules as p
  p.use(de-invoice-env)
  p.parent(schemas.LineItems, ancestors: (schemas.InvoiceRoot,))
})
#let mk-stub-item(name, total, tx) = provider.child(
  schemas.Item,
  (
    name: name, description: none, date: none,
    quantity: decimal("1"), base-quantity: decimal("1"), unit: unit.pcs,
    price: total, total: total, unmodified-total: total, tax: tx,
    discounts: (), surcharge: (), item-id: none, reference: none,
  ),
)
#let r-bun = test.run(bundle-env, bundle("Workshop-Paket")[
  #mk-stub-item("Beratung", decimal("200.00"), tax-19)
  #mk-stub-item("Fachbuch", decimal("50.00"), tax-7)
  #provider.child(
    schemas.Modifier,
    (name: "Rabatt", description: none, type: "absolute", amount: decimal("-25.00"), is-gross: false),
  )
])
#test.expect-ok(r-bun)
// Mixed 19% + 7% bundle MUST split into exactly 2 virtual items with proportional discount (-20 / -5)!
#assert.eq(r-bun.public.items.len(), 2)
#assert.eq(r-bun.public.items.at(0).total, decimal("180.00"))
#assert.eq(r-bun.public.items.at(1).total, decimal("45.00"))

// --- Test 4: Isolated `line-items` tax aggregation via `provider.child(Item, ...)` ---
#let li-env = provider.define("li-unit-env", {
  import provider.rules as p
  p.use(de-invoice-env)
  p.parent(schemas.InvoiceRoot)
})
#let r-li = test.run(li-env, line-items[
  #mk-stub-item("Cloud", decimal("100.00"), tax-19)
  #mk-stub-item("Buch", decimal("100.00"), tax-7)
])
#test.expect-ok(r-li)
#assert.eq(r-li.public.total.net, decimal("200.00"))
#assert.eq(r-li.public.total.gross, decimal("226.00"))

// --- Test 5: Negative Schema Guards (Parent, Not-Inside, Mock-Drift & Partial Typo-Guard!) ---
// 5a) Stray `item` directly under `InvoiceRoot` -> `parent-mismatch`
#let root-only = provider.define("root-only", {
  import provider.rules as p
  p.use(de-invoice-env)
  p.parent(schemas.InvoiceRoot)
})
#let r-err1 = test.run(root-only, item("Stray", price: 10))
#let _ = test.expect-error(r-err1, code: "parent-mismatch", at: "item", contains: "line-items")

// 5b) `bank-details` placed inside `line-items` -> `not-inside-mismatch` + `parent-mismatch`
#let r-err2 = test.run(bundle-env, bank-details(iban: "DE89370400440532013000"))
#let _ = test.expect-error(r-err2, code: "not-inside-mismatch", at: "bank-details", contains: "line-items")

// 5c) Wrong field type inside a `partial: true` mock is STILL caught by Mock-Drift Guard!
#let stale-type-env = provider.define("stale-partial-type", {
  import provider.rules as p
  p.use(de-invoice-env)
  p.parent(schemas.InvoiceRoot)
  p.post(schemas.LineItems, (total: (net: "WRONG")), partial: true)
})
#let r-err3 = test.run(stale-type-env, payment-goal(days: 7))
#let _ = test.expect-error(r-err3, code: "provider-mock-mismatch", contains: "total.net")

// 5d) Misspelled/unknown key inside a `partial: true` mock is ALSO caught immediately!
#let typo-env = provider.define("stale-partial-typo", {
  import provider.rules as p
  p.use(de-invoice-env)
  p.parent(schemas.InvoiceRoot)
  p.post(schemas.LineItems, (totla: (net: decimal("10"))), partial: true)
})
#let r-err4 = test.run(typo-env, payment-goal(days: 7))
#let _ = test.expect-error(r-err4, code: "provider-mock-mismatch", contains: "totla")

#metadata((
  all_passed: true,
  tests: 6,
  bank_gross: str(r-bank.trace.states.at("n0").post-vals.li-total.gross),
  bundle_split: r-bun.public.items.map(i => str(i.total)),
  li_gross: str(r-li.public.total.gross),
)) <invoice-v3-provider-tests>
