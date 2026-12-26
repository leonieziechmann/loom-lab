// Pure tax-calculation logic (no fake wrapper motif needed in Loom v3!)

#let calculate-taxes(ctx, modifier-applicator) = {
  let norm-money = ctx.locale.normalize.money
  let tax-groups = modifier-applicator.tax-groups
  let is-net-based = ctx.tax-mode == "exclusive"

  let modifier-groups = tax-groups
    .groups
    .keys()
    .map(key => {
      let discount-total = modifier-applicator
        .tax-split
        .discounts
        .at(key, default: ())
        .map(d => d.absolute)
        .sum(default: decimal("0"))
      let surcharges-total = modifier-applicator
        .tax-split
        .surcharges
        .at(key, default: ())
        .map(d => d.absolute)
        .sum(default: decimal("0"))
      (key, discount-total + surcharges-total)
    })
    .to-dict()

  let net-total = decimal("0")
  let gross-total = decimal("0")
  let unmodified-net-total = decimal("0")
  let unmodified-gross-total = decimal("0")
  let taxes = (:)

  for (key, group) in tax-groups.groups.pairs() {
    let scope-modifier-totals = modifier-groups.at(key)
    let unmodified-group-total = group.total
    let group-total = group.total + scope-modifier-totals

    let tax = (
      rate: group.tax.rate,
      category: group.tax.category,
      grounds: group.tax.at("grounds", default: none),
      absolute: decimal("0"),
      basis: decimal("0"),
    )

    if is-net-based {
      let tax-amount = norm-money(group-total * tax.rate)
      tax.absolute = tax-amount
      tax.basis = group-total
      net-total += group-total
      gross-total += group-total + tax-amount

      let unmodified-tax-amount = norm-money(unmodified-group-total * tax.rate)
      unmodified-net-total += unmodified-group-total
      unmodified-gross-total += unmodified-group-total + unmodified-tax-amount
    } else {
      let net = norm-money(group-total / (1 + tax.rate))
      tax.absolute = group-total - net
      tax.basis = net
      net-total += net
      gross-total += group-total

      let unmodified-net = norm-money(unmodified-group-total / (1 + tax.rate))
      unmodified-net-total += unmodified-net
      unmodified-gross-total += unmodified-group-total
    }

    taxes.insert(key, tax)
  }

  (
    unmodified-net-total: unmodified-net-total,
    unmodified-gross-total: unmodified-gross-total,
    net-total: net-total,
    gross-total: gross-total,
    taxes: taxes,
  )
}
