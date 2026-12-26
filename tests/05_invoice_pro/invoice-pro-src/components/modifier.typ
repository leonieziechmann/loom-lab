#import "../loom-wrapper.typ": assert-direct-parent, data-motif, loom, sc, v2
#import "../utils/types.typ"
#import "../utils/coercion.typ"

#let _modifier-scope = if v2 {
  (sc.build)(
    (sc.get)("__parent"),
    (sc.get)("locale", "normalize"),
    (sc.get)("modifier-amount"),
    (sc.get)("description"),
    (sc.get)("input-gross"),
  )
} else { none }

/// Represents a modifier, such as a discount or a surcharge, to be applied to an item, a bundle, or the entire invoice.
/// Modifiers can be either relative (percentage-based) or absolute (fixed monetary amount) depending on the data type of the `amount` provided.
///
/// -> content
#let modifier(
  /// The name or label of the modifier (e.g., "Summer Sale Discount", "Shipping Fee").
  /// -> str | content
  name,
  /// Indicates whether the modifier's absolute amount should be treated as a gross value (inclusive of tax). Automatically defaults to `false`.
  // -> bool | auto
  description: auto,
  /// The value of the modifier.
  ///   - If a `ratio` is provided (e.g., `-10%`), it acts as a relative modifier applied to the base total.
  ///   - If a numeric/decimal value is provided (e.g., `-15.50`), it acts as an absolute monetary modifier.
  ///   - Negative values represent discounts, while positive values represent surcharges.
  /// -> ratio | int | float | decimal | str | auto
  amount: auto,
  /// Indicates whether the modifier's absolute amount should be treated as a gross value (inclusive of tax). Automatically defaults to `false`.
  /// -> bool | auto
  input-gross: auto,
) = {
  types.require(name, "modifier::name", types.text-like)
  types.require(
    description,
    "modifier::description",
    none,
    auto,
    description,
    types.text-like,
  )
  types.require(
    amount,
    "modifier::amount",
    auto,
    types.decimal-like,
    types.ratio-like,
  )
  types.require(input-gross, "modifier::input-gross", auto, bool)

  if v2 {
    return data-motif(
      "modifier",
      scope: _modifier-scope,
      measure: ctx => {
        assert-direct-parent(ctx, "line-items", "bundle")
        let normalize = ctx.locale.normalize

        let raw-amount = if amount != auto { amount } else {
          ctx.at("modifier-amount", default: decimal("0"))
        }
        let resolved-desc = if description != auto { description } else {
          ctx.at("description", default: none)
        }
        let resolved-gross = if input-gross != auto { input-gross } else {
          ctx.at("input-gross", default: false)
        }

        let norm-amount = 0
        let amount-type = none

        if type(raw-amount) == ratio {
          norm-amount = coercion.to-ratio(raw-amount)
          amount-type = "relative"
        } else {
          norm-amount = (normalize.money)(raw-amount)
          amount-type = "absolute"
        }

        return (
          name: name,
          description: resolved-desc,

          type: amount-type,
          amount: norm-amount,

          is-gross: resolved-gross,
        )
      },
    )
  }

  data-motif(
    "modifier",
    scope: ctx => loom.mutator.batch(ctx, {
      import loom.mutator: *

      derive("modifier-amount", amount, default: decimal("0"))
      derive("description", description)
      derive("input-gross", input-gross, default: false)

      nest("locale", {
        nest("normalize", {
          ensure("money", (..) => panic(
            "locale::normalize::money is not provided",
          ))
        })
      })
    }),
    measure: ctx => {
      loom.guards.assert-direct-parent(ctx, "line-items", "bundle")
      let normalize = ctx.locale.normalize

      let raw-amount = ctx.modifier-amount

      let amount = 0
      let amount-type = none

      if type(raw-amount) == ratio {
        amount = coercion.to-ratio(raw-amount)
        amount-type = "relative"
      } else {
        amount = (normalize.money)(raw-amount)
        amount-type = "absolute"
      }

      return (
        name: name,
        description: ctx.description,

        type: amount-type,
        amount: amount,

        is-gross: ctx.input-gross,
      )
    },
  )
}

#let discount(
  /// The name or label of the modifier (e.g., "Summer Sale Discount", "Shipping Fee").
  /// -> str | content
  name,
  /// Indicates whether the modifier's absolute amount should be treated as a gross value (inclusive of tax). Automatically defaults to `false`.
  // -> bool | auto
  description: auto,
  /// The value of the modifier.
  /// -> ratio | int | float | decimal | str
  amount: 0,
  /// Indicates whether the modifier's absolute amount should be treated as a gross value (inclusive of tax). Automatically defaults to `false`.
  /// -> bool | auto
  input-gross: auto,
) = {
  types.require(
    amount,
    "discount::amount",
    types.decimal-like,
    types.ratio-like,
  )

  let final-amount = 0
  if type(amount) == ratio {
    assert(amount >= 0%, message: "discount::amount must be positive!")
    final-amount = -amount
  } else {
    let normalized-amount = coercion.to-decimal(amount)
    assert(
      normalized-amount >= 0,
      message: "discount::amount must be positive!",
    )
    final-amount = -normalized-amount
  }

  modifier(
    name,
    description: description,
    amount: final-amount,
    input-gross: input-gross,
  )
}

#let surcharge(
  /// The name or label of the modifier (e.g., "Summer Sale Discount", "Shipping Fee").
  /// -> str | content
  name,
  /// Indicates whether the modifier's absolute amount should be treated as a gross value (inclusive of tax). Automatically defaults to `false`.
  // -> bool | auto
  description: auto,
  /// The value of the modifier.
  /// -> ratio | int | float | decimal | str
  amount: 0,
  /// Indicates whether the modifier's absolute amount should be treated as a gross value (inclusive of tax). Automatically defaults to `false`.
  /// -> bool | auto
  input-gross: auto,
) = {
  types.require(
    amount,
    "surcharge::amount",
    types.decimal-like,
    types.ratio-like,
  )

  let final-amount = 0
  if type(amount) == ratio {
    assert(amount >= 0%, message: "surcharge::amount must be positive!")
    final-amount = amount
  } else {
    let normalized-amount = coercion.to-decimal(amount)
    assert(
      normalized-amount >= 0,
      message: "discount::amount must be positive!",
    )
    final-amount = normalized-amount
  }

  modifier(
    name,
    description: description,
    amount: final-amount,
    input-gross: input-gross,
  )
}
