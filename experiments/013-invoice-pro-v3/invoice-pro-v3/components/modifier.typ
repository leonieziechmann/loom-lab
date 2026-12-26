#import "../loom-wrapper.typ": motif, scope
#import "../schemas.typ": Modifier
#import "../utils/types.typ"
#import "../utils/coercion.typ"

#let _modifier-scope = scope.build({
  import scope: *
  get("locale", "normalize")
  get("modifier-amount")
  get("description")
  get("input-gross")
})

/// Discount or surcharge modifier (pure Loom v3 Leaf Motif, zero `__parent` hack!).
#let modifier(
  name,
  description: auto,
  amount: auto,
  input-gross: auto,
) = {
  types.require(name, "modifier::name", types.text-like)
  types.require(description, "modifier::description", none, auto, types.text-like)
  types.require(amount, "modifier::amount", auto, types.decimal-like, types.ratio-like)
  types.require(input-gross, "modifier::input-gross", auto, bool)

  motif(
    schema: Modifier,
    id: if type(name) == str { name } else { none },
    scope: _modifier-scope,
    measure: (ctx, _) => {
      let normalize = ctx.locale.normalize
      let raw-amount = scope.resolve(amount, ctx, "modifier-amount", default: decimal("0"))
      let resolved-desc = scope.resolve(description, ctx, "description")
      let resolved-gross = scope.resolve(input-gross, ctx, "input-gross", default: false)

      let (amount-type, norm-amount) = if type(raw-amount) == ratio {
        ("relative", coercion.to-ratio(raw-amount))
      } else {
        ("absolute", (normalize.money)(raw-amount))
      }

      (
        (
          name: name,
          description: resolved-desc,
          type: amount-type,
          amount: norm-amount,
          is-gross: resolved-gross,
        ),
        none,
      )
    },
    none,
  )
}

#let discount(name, description: auto, amount: 0, input-gross: auto) = {
  types.require(amount, "discount::amount", types.decimal-like, types.ratio-like)
  let final-amount = if type(amount) == ratio {
    assert(amount >= 0%, message: "discount::amount must be positive!")
    -amount
  } else {
    let normalized-amount = coercion.to-decimal(amount)
    assert(normalized-amount >= 0, message: "discount::amount must be positive!")
    -normalized-amount
  }
  modifier(name, description: description, amount: final-amount, input-gross: input-gross)
}

#let surcharge(name, description: auto, amount: 0, input-gross: auto) = {
  types.require(amount, "surcharge::amount", types.decimal-like, types.ratio-like)
  let final-amount = if type(amount) == ratio {
    assert(amount >= 0%, message: "surcharge::amount must be positive!")
    amount
  } else {
    let normalized-amount = coercion.to-decimal(amount)
    assert(normalized-amount >= 0, message: "surcharge::amount must be positive!")
    normalized-amount
  }
  modifier(name, description: description, amount: final-amount, input-gross: input-gross)
}
