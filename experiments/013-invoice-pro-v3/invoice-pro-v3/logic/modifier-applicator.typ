// Pure modifier-distribution logic (no fake wrapper motif needed in Loom v3!)
#import "group-by-tax.typ": group-by-tax

#let apply-mod(ctx, tax-groups, modifier) = {
  let normalize = ctx.locale.normalize
  let modifier-total = decimal("0")
  let tax-split = (:)

  let is-net-based = ctx.tax-mode == "exclusive"
  let mod-is-gross = modifier.is-gross
  let needs-adjustment = (
    (is-net-based and mod-is-gross) or (not is-net-based and not mod-is-gross)
  )

  let effective-amount = modifier.amount

  if modifier.type == "absolute" and needs-adjustment {
    let scope-net-total = decimal("0")
    let scope-gross-total = decimal("0")

    if is-net-based {
      for (key, group) in tax-groups.groups {
        scope-net-total += group.total
        scope-gross-total += group.total * (1 + group.tax.rate)
      }
    } else {
      for (key, group) in tax-groups.groups {
        scope-net-total += group.total / (1 + group.tax.rate)
        scope-gross-total += group.total
      }
    }

    if is-net-based and mod-is-gross {
      if scope-gross-total > decimal("0") {
        effective-amount = (normalize.money)(
          modifier.amount * (scope-net-total / scope-gross-total),
        )
      } else {
        effective-amount = decimal("0")
      }
    } else if not is-net-based and not mod-is-gross {
      if scope-net-total > decimal("0") {
        effective-amount = (normalize.money)(
          modifier.amount * (scope-gross-total / scope-net-total),
        )
      } else {
        effective-amount = decimal("0")
      }
    }
  }

  if modifier.type == "relative" {
    for (key, group) in tax-groups.groups {
      let group-modifier = (normalize.money)(group.total * effective-amount)
      modifier-total += group-modifier
      tax-split.insert(key, (
        tax: (
          rate: group.tax.rate,
          category: group.tax.category,
          absolute: group.tax.rate * group-modifier,
        ),
        absolute: group-modifier,
      ))
    }
  } else {
    let left-over-total = effective-amount
    let base-total = tax-groups.total
    if base-total <= 0 { return none }

    let largest-group = none
    let largest-group-total = decimal("0")

    for (key, group) in tax-groups.groups {
      let group-total = group.total
      let group-proportion = group-total / base-total
      let group-modifier = (normalize.money)(effective-amount * group-proportion)

      tax-split.insert(key, (
        tax: (
          rate: group.tax.rate,
          category: group.tax.category,
        ),
        absolute: group-modifier,
      ))

      if calc.abs(group-total) > calc.abs(largest-group-total) {
        largest-group = key
        largest-group-total = group-total
      }

      modifier-total += group-modifier
      left-over-total -= group-modifier
    }

    if calc.abs(left-over-total) > decimal("0") and largest-group != none {
      tax-split.at(largest-group).absolute += left-over-total
      modifier-total += left-over-total
    }
  }

  (
    name: modifier.name,
    description: modifier.description,
    type: modifier.type,
    display: effective-amount,
    absolute: modifier-total,
    split: tax-split,
  )
}

#let modifiers-by-tax(modifiers, tax-rates) = {
  tax-rates
    .keys()
    .map(key => (
      key,
      modifiers.map(mod => (
        name: mod.name,
        description: mod.description,
        type: mod.type,
        display: if mod.type == "relative" { mod.display } else { mod.split.at(key).absolute },
        absolute: mod.split.at(key).absolute,
      )),
    ))
    .to-dict()
}

/// Pure function replacing the legacy `modifier-applicator` compute-motif wrapper.
#let calculate-modifier(ctx, items, modifiers) = {
  let tax-groups = group-by-tax(items)
  let tax-rates = tax-groups
    .groups
    .pairs()
    .map(((key, group)) => (key, (rate: group.tax.rate, category: group.tax.category)))
    .to-dict()

  let discounts = ()
  let surcharges = ()
  for mod in modifiers {
    let applied-mod = apply-mod(ctx, tax-groups, mod)
    if applied-mod == none { continue }
    if applied-mod.absolute < 0 { discounts.push(applied-mod) }
    if applied-mod.absolute > 0 { surcharges.push(applied-mod) }
  }

  (
    tax-rates: tax-rates,
    modifier: (
      discounts: discounts,
      surcharges: surcharges,
    ),
    tax-split: (
      discounts: modifiers-by-tax(discounts, tax-rates),
      surcharges: modifiers-by-tax(surcharges, tax-rates),
    ),
    items: items,
    tax-groups: tax-groups,
  )
}
