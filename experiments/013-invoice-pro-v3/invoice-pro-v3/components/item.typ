#import "../loom-wrapper.typ": eval-modifier-content, loom, motif, scope
#import "../schemas.typ": Item, Modifier
#import "../logic/calc-item.typ": calculate-item-data
#import "../utils/types.typ"
#import "../utils/coercion.typ"
#import "../data/tax.typ" as m-tax
#import "../public/unit.typ" as m-unit
#import "../logic/unit.typ" as unit-logic

// Module-hoisted Leaf scope -> activates zero-alloc `body == none` leaf fast-path!
#let _item-scope = scope.build({
  import scope: *
  get("locale", "normalize")
  get("locale", "strings")
  get("locale", "tax")
  get("tax-mode")
  get("tax-exempt-small-biz")
  get("input-gross")
  get("tax")
  get("description")
  get("quantity")
  get("base-quantity")
  get("date")
  get("item-price")
  get("item-total")
  get("item-id")
  get("reference")
  get("modifier")
})

#let normalize-modifier(ctx, modifier) = {
  let modifier-type = type(modifier)
  if modifier-type == content {
    let signals = eval-modifier-content(ctx, modifier, Modifier)
    signals.map(s => (
      name: s.name,
      amount: if s.type == "relative" { float(s.amount) * 100% } else { s.amount },
      description: s.description,
    ))
  } else if modifier-type == dictionary {
    modifier
  } else {
    none
  }
}

#let evaluate-modifier(ctx, modifier) = {
  let modifier-type = type(modifier)
  if modifier == auto { return auto }
  if modifier-type == array {
    modifier.map(normalize-modifier.with(ctx)).flatten()
  } else if modifier-type == content {
    (normalize-modifier(ctx, modifier),).flatten()
  } else if modifier-type == dictionary {
    (modifier,)
  } else {
    ()
  }.filter(m => m != none)
}

/// Single billable line item (pure Loom v3 Leaf Motif, zero `__parent` hack!).
#let item(
  name,
  description: auto,
  quantity: auto,
  base-quantity: auto,
  unit: auto,
  date: auto,
  price: auto,
  total: auto,
  input-gross: auto,
  tax: auto,
  item-id: auto,
  reference: auto,
  modifier: auto,
) = {
  types.require(name, "item::name", types.text-like)
  types.require(description, "item::description", none, auto, types.text-like)
  types.require(quantity, "item::quantity", auto, types.decimal-like)
  types.require(base-quantity, "item::base-quantity", auto, types.decimal-like)
  types.require(unit, "item::unit", none, auto, types.text-like, types.unit-input-type, function)
  types.require(date, "item::date", none, auto, types.date-like)
  types.require(price, "item::price", auto, types.decimal-like)
  types.require(total, "item::total", auto, types.decimal-like)
  assert(
    price == auto or total == auto,
    message: "You can only specify the price or the total not both. The other value will be calculated automatically.",
  )
  types.require(input-gross, "item::input-gross", auto, bool)
  types.require(tax, "item::tax", auto, ratio, types.tax-like)
  types.require(item-id, "item::item-id", none, auto, str, dictionary)
  types.require(reference, "item::reference", none, auto, str)
  types.require(
    modifier,
    "item::modifier",
    none,
    auto,
    content,
    loom.matcher.many(loom.matcher.choice(types.modifier-type, content)),
  )

  motif(
    schema: Item,
    id: if type(name) == str { name } else { none },
    scope: _item-scope,
    measure: (ctx, _) => {
      let loc = ctx.at("locale", default: (:))
      let norm = loc.at("normalize", default: (:))
      let infer-tax = norm.at("infer-tax", default: (..) => panic("item::tax can not be of type `ratio`."))

      let resolved-tax = if ctx.at("tax-exempt-small-biz", default: false) {
        loc.tax.small-enterprise-special-scheme
      } else if tax != auto {
        if type(tax) == ratio { infer-tax(tax) } else { m-tax.to-tax(tax) }
      } else {
        let pt = ctx.at("tax", default: none)
        if pt == none { m-tax.zero() }
        else if type(pt) == ratio { infer-tax(pt) }
        else { pt }
      }

      let raw-mod = scope.resolve(modifier, ctx, "modifier")
      let resolved-mod = if raw-mod == none { () } else { evaluate-modifier(ctx, raw-mod) }

      let item-ctx = (
        locale: loc,
        description: scope.resolve(description, ctx, "description"),
        quantity: scope.resolve(quantity, ctx, "quantity", default: decimal("1"), coerce: coercion.to-decimal),
        base-quantity: scope.resolve(base-quantity, ctx, "base-quantity", default: decimal("1"), coerce: coercion.to-decimal),
        unit: unit-logic.resolve(unit, loc, default: m-unit.pc),
        date: scope.resolve(date, ctx, "date", coerce: coercion.to-date),
        item-price: scope.resolve(price, ctx, "item-price", default: auto, coerce: coercion.to-decimal),
        item-total: scope.resolve(total, ctx, "item-total", default: auto, coerce: coercion.to-decimal),
        tax-mode: ctx.at("tax-mode", default: "exclusive"),
        input-gross: scope.resolve(input-gross, ctx, "input-gross"),
        tax: resolved-tax,
        item-id: scope.resolve(item-id, ctx, "item-id"),
        reference: scope.resolve(reference, ctx, "reference"),
        modifier: resolved-mod,
      )
      (calculate-item-data(item-ctx, name), none)
    },
    none,
  )
}
