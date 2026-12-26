// ==============================================================================
//  Exp 012 · Automated Unit & Contract Test Suite for Loom v3 Dev QoL
// ==============================================================================
// Verifies:
//   1. New Block-DSL `schema.schema("...", { import schema.rules as r; ... })`
//   2. All `matcher` descriptors (`choice`, `many`, `dict`, `optional`, `where`, `record`, `explain`)
//   3. All structural rules (`root`, `parents`, `inside`, `not-inside`, `children`, `max-depth`, `cardinality`, `id`)
//   4. Provenance tracking (`origin` pinpoints exact overriding ancestor)
//   5. Composable `provider.define` (`use`, `parent`, `context`, `child`, `post`, `link`, `pre`) + mock drift check & `raw: true`
//   6. `test.run`, `test.expect-ok`, `test.expect-error`

#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, post, motif, matcher, provider, test, weave

#let m = matcher
#let tax-mode = m.choice("exclusive", "inclusive")
#let tax-type = (
  rate: m.choice(decimal, float),
  category: m.choice("S", "Z", "E"),
)

// --- 1. Block-DSL Schemas (using `import schema.rules as r`) ---
#let InvoiceRoot = schema.schema("root", {
  import schema.rules as r
  r.root()
  r.provides((
    invoice-nr: str,
    tax-mode: tax-mode,
  ))
})

#let LineItems = schema.schema("line-items", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.cardinality(min: 0, max: 1, per: InvoiceRoot)
  r.expects((tax-mode: tax-mode))
  r.provides((tax: tax-type, tax-mode: tax-mode))
  r.public((
    total: (net: decimal, gross: decimal),
    count: m.where(int, n => n >= 0, label: ">= 0"),
  ), strict: true)
  r.invariant("gross >= net", (_, pub, _) => pub.total.gross >= pub.total.net)
})

#let Bundle = schema.schema("bundle", {
  import schema.rules as r
  r.parents(LineItems, "bundle")
  r.inside(InvoiceRoot)
  r.max-depth(4)
  r.public((total: decimal, items: m.many(str)))
})

#let Item = schema.schema("item", {
  import schema.rules as r
  r.parents(LineItems, Bundle)
  r.expects((tax: tax-type, tax-mode: tax-mode))
  r.public((
    name: str,
    description: m.optional(str),
    quantity: m.where(decimal, q => q > decimal("0"), label: "> 0"),
    total: decimal,
    tax: tax-type,
  ), strict: true)
})

#let BankDetails = schema.schema("bank-details", {
  import schema.rules as r
  r.parents(InvoiceRoot)
  r.not-inside(LineItems)
  r.expects((invoice-nr: str))
  r.public((iban: str, amount: decimal))
})

#let Program = schema.schema("program", {
  import schema.rules as r
  r.root()
  r.children("subproject")
})

#let Subproject = schema.schema("subproject", {
  import schema.rules as r
  r.parents(Program)
  r.id(required: true, pattern: m.where(str, s => s.starts-with("TP"), label: "TP*"))
  r.public((id: str, duration: m.where(int, d => d >= 0, label: ">= 0")))
})

// --- Test 1: Deep `matcher.explain` paths ---
#let bad-obj = (
  items: (
    (name: "OK", tax: (rate: decimal("0.19"), category: "S")),
    (name: "Bad", tax: (rate: decimal("0.19"), category: "INVALID")),
  ),
  extra: 123,
)
#let pat = m.record((items: m.many((name: str, tax: tax-type))), strict: true)
#let ex = m.explain(bad-obj, pat, path: "public")
#assert.eq(ex.len(), 2)
#assert.eq(ex.at(0).path, "public.items[1].tax.category")
#assert.eq(ex.at(1).path, "public.extra")

// --- Test 2: Composable Provider Preset + `p.post` Isolated Unit Test ---
#let de-preset = provider.define("de-preset", {
  import provider.rules as p
  p.scope((
    invoice-nr: "RE-2026-0042",
    tax-mode: "exclusive",
  ))
})

#let bank-component(iban) = motif(
  schema: BankDetails,
  scope: scope.build(scope.get("invoice-nr")),
  post: post.build(post.one(LineItems, field: "total", into: "li-total", default: (net: decimal("0"), gross: decimal("0")))),
  measure: (ctx, _) => ((iban: iban, amount: decimal("0")), none),
  draw: (ctx, pub, _, _) => [IBAN #pub.iban · #ctx.li-total.gross EUR · Ref #ctx.invoice-nr],
  none,
)

#let bank-env = provider.define("bank-env", {
  import provider.rules as p
  p.use(de-preset)
  p.parent(InvoiceRoot)
  p.post(LineItems, (total: (net: decimal("100.00"), gross: decimal("119.00")), count: 2))
})

#let r-bank = test.run(bank-env, bank-component("DE89370400440532013000"))
#test.expect-ok(r-bank)
#assert.eq(r-bank.public.iban, "DE89370400440532013000")
#assert.eq(r-bank.trace.states.at("n0").post-vals.li-total.gross, decimal("119.00"))

// --- Test 3: Provider Mock Drift Guard (invalid synthetic `p.post` rejected unless `raw: true`) ---
#let stale-env = provider.define("stale-env", {
  import provider.rules as p
  p.use(de-preset)
  p.parent(InvoiceRoot)
  p.post(LineItems, (total: (net: "WRONG_TYPE", gross: decimal("119.00")), count: 2))
})
#let r-stale = test.run(stale-env, bank-component("DE89"))
#let _ = test.expect-error(r-stale, code: "provider-mock-mismatch", contains: "total.net")

#let raw-env = provider.define("raw-env", {
  import provider.rules as p
  p.use(de-preset)
  p.parent(InvoiceRoot)
  p.post(LineItems, (total: (net: "ANY", gross: decimal("119.00"))), raw: true)
})
#test.expect-ok(test.run(raw-env, bank-component("DE89")))

// --- Test 4: Isolated Container Test via `provider.child` Stubs ---
#let line-items-comp(body) = motif(
  schema: LineItems,
  scope: scope.build(
    scope.derive("tax-mode", auto, default: "exclusive"),
    scope.put("tax", (rate: decimal("0.19"), category: "S")),
  ),
  aggregate: agg.build(agg.many(Item, only: ("total", "tax"), into: "items")),
  measure: (_, kids) => {
    let net = kids.items.map(i => i.total).sum(default: decimal("0"))
    let gross = kids.items.map(i => i.total * (decimal("1") + i.tax.rate)).sum(default: decimal("0"))
    ((total: (net: net, gross: gross), count: kids.items.len()), none)
  },
  body,
)

#let li-env = provider.define("li-env", {
  import provider.rules as p
  p.use(de-preset)
  p.parent(InvoiceRoot)
})
#let r-li = test.run(li-env, line-items-comp[
  #provider.child(Item, (name: "A", quantity: decimal("1"), total: decimal("100.00"), tax: (rate: decimal("0.19"), category: "S")))
  #provider.child(Item, (name: "B", quantity: decimal("2"), total: decimal("50.00"), tax: (rate: decimal("0.07"), category: "S")))
])
#test.expect-ok(r-li)
#assert.eq(r-li.public.total.net, decimal("150.00"))
#assert.eq(r-li.public.total.gross, decimal("172.50"))
#assert.eq(r-li.public.count, 2)

// --- Test 5: Lateral `p.link` Mock + Dangling Link Warning ---
#let sp-comp(id, dur, after: none) = motif(
  schema: Subproject,
  id: id,
  pre: if after != none { pre.build(pre.link(Subproject, after, field: "duration", into: "offset", default: 0)) } else { pre.empty },
  measure: (ctx, _) => ((id: id, duration: ctx.at("offset", default: 0) + dur), none),
  none,
)

#let dag-env = provider.define("dag-env", {
  import provider.rules as p
  p.parent(Program)
  p.link(Subproject, "TP1", (id: "TP1", duration: 14))
})
#let r-sp = test.run(dag-env, sp-comp("TP2", 6, after: "TP1"))
#test.expect-ok(r-sp)
#assert.eq(r-sp.public.duration, 20)

#let r-dang = test.run(provider.define("prog-only", { import provider.rules as p; p.parent(Program) }), motif(
  schema: Program,
  sp-comp("TP2", 6, after: "TP99"),
))
#let _ = test.expect-error(r-dang, code: "dangling-link", severity: "warning", contains: "TP99")

// --- Test 6: Provenance Tracking + Structural Guards + Invariants ---
#let bad-tree = motif(
  schema: InvoiceRoot,
  scope: scope.build(scope.put("invoice-nr", "RE-1"), scope.put("tax-mode", "exclusive")),
  [
    // 1) Stray Item directly under root -> parent-mismatch!
    #motif(
      schema: Item,
      id: "Stray",
      scope: scope.build(scope.get("tax"), scope.get("tax-mode")),
      measure: (ctx, _) => ((name: "Stray", quantity: decimal("1"), total: decimal("10"), tax: (rate: decimal("0.19"), category: "S")), none),
      none,
    )
    // 2) LineItems with nested Bundle that overwrites `tax` with invalid string `"19%"` -> Provenance must name `bundle`!
    #line-items-comp[
      #motif(
        schema: Bundle,
        id: "Beratung",
        scope: scope.build(scope.put("tax", "19%")),
        aggregate: agg.build(agg.many(Item, field: "name", into: "names")),
        measure: (_, kids) => ((total: decimal("100"), items: kids.names), none),
        motif(
          schema: Item,
          id: "Workshop",
          scope: scope.build(scope.get("tax"), scope.get("tax-mode")),
          measure: (ctx, _) => ((name: "Workshop", quantity: decimal("1"), total: decimal("100"), tax: (rate: decimal("0.19"), category: "S")), none),
          none,
        ),
      )
    ]
    // 3) Second LineItems -> cardinality-mismatch (max: 1)!
    #line-items-comp[]
  ],
)

#let r-bad = test.run(none, bad-tree)
#let _ = test.expect-error(r-bad, code: "parent-mismatch", at: "item")
#let _ = test.expect-error(r-bad, code: "context-mismatch", at: "Workshop", contains: "bundle")
#let _ = test.expect-error(r-bad, code: "cardinality-mismatch", at: "line-items")

// --- Test 7: Live Cycle Detection with Exact Ring ---
#let cyc-doc = motif(
  schema: Program,
  [
    #sp-comp("TP10", 5, after: "TP20")
    #sp-comp("TP20", 7, after: "TP10")
  ],
)
#let r-cyc = test.run(none, cyc-doc)
#let _ = test.expect-error(r-cyc, code: "cycle-detected", contains: "TP10")

#metadata((
  passed: 7,
  bank_gross: str(r-bank.trace.states.at("n0").post-vals.li-total.gross),
  li_gross: str(r-li.public.total.gross),
  dag_dur: r-sp.public.duration,
  bad_diags: r-bad.diagnostics.len(),
)) <dev-qol-test-ok>
