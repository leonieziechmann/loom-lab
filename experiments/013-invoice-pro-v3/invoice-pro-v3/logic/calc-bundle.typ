// Pure bundle calculation logic returning typed virtual item dicts (no fake frame spoofing!)
#import "../utils/coercion.typ"
#import "group-by-tax.typ": group-by-tax
#import "modifier-applicator.typ": calculate-modifier
#import "../data/tax.typ"

#let create-virtual-tax-item(
  ctx,
  name,
  description,
  date,
  group,
  has-multiple-brackets,
  bracket-discounts,
  bracket-surcharges,
) = {
  let to-dec = coercion.to-decimal
  let norm-money = ctx.locale.normalize.money
  let norm-money-fine = ctx.locale.normalize.money-fine

  let quantity = ctx.bundle-quantity
  let base-quantity = ctx.bundle-base-quantity
  let quantity-modifier = quantity / base-quantity

  let discount-sum = bracket-discounts.map(d => d.absolute).sum(default: decimal("0"))
  let surcharge-sum = bracket-surcharges.map(d => d.absolute).sum(default: decimal("0"))

  let base-price = norm-money-fine(group.total)
  let base-total = norm-money(base-price * quantity-modifier)
  let modified-total = base-total + discount-sum + surcharge-sum

  let virtual-item-name = name
  if has-multiple-brackets {
    let bracket-descriptor = (
      "(" + str(calc.round(group.tax.rate * 100)) + "% " + group.tax.category + ")"
    )
    virtual-item-name = (name, bracket-descriptor).join(" ")
  }

  (
    name: virtual-item-name,
    description: description,
    date: date,

    quantity: to-dec(ctx.bundle-quantity),
    base-quantity: to-dec(ctx.bundle-base-quantity),
    unit: ctx.unit,

    price: base-price,
    total: modified-total,
    unmodified-total: base-total,
    tax: group.tax,

    discounts: bracket-discounts,
    surcharge: bracket-surcharges,

    item-id: coercion.to-item-id(ctx.item-id),
    reference: ctx.reference,
  )
}

#let calculate-description(ctx, items) = {
  let description-groups = (:)
  for item in items {
    let tax-key = tax.to-tax-key(item.tax)
    if tax-key not in description-groups {
      description-groups.insert(tax-key, ())
    }
    description-groups.at(tax-key).push(item.name)
  }
  description-groups
    .pairs()
    .map(((key, names)) => (key, names.join(", ", last: " and ", default: none)))
    .to-dict()
}

/// Computes virtual tax-bracket items for a `bundle` from ordered child `items` + `modifiers`.
#let calculate-bundle(ctx, items, modifiers, name) = {
  if items.len() == 0 { return () }

  let mod-applicator = calculate-modifier(ctx, items, modifiers)
  let bundlable-signals = mod-applicator.items
  let discounts = mod-applicator.tax-split.discounts
  let surcharges = mod-applicator.tax-split.surcharges

  let bundle-date = ctx.bundle-date
  if bundle-date == auto {
    let sorted-dates = bundlable-signals
      .map(item => item.date)
      .filter(date => date != none)
      .flatten()
      .sorted()
      .dedup()
    if sorted-dates.len() == 0 { bundle-date = none }
    else if sorted-dates.len() == 1 { bundle-date = sorted-dates.first() }
    else { bundle-date = (sorted-dates.first(), sorted-dates.last()) }
  }

  let description = ctx.bundle-description
  if description == auto {
    description = calculate-description(ctx, bundlable-signals)
  }

  let tax-groups = group-by-tax(bundlable-signals)
  let has-multiple-brackets = mod-applicator.tax-rates.len() > 1

  tax-groups
    .groups
    .pairs()
    .map(((key, group)) => {
      let bracket-discounts = discounts.at(key, default: ())
      let bracket-surcharges = surcharges.at(key, default: ())
      let item-description = if type(description) == dictionary {
        description.at(key, default: none)
      } else {
        description
      }
      create-virtual-tax-item(
        ctx,
        name,
        item-description,
        bundle-date,
        group,
        has-multiple-brackets,
        bracket-discounts,
        bracket-surcharges,
      )
    })
}
