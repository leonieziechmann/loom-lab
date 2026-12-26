#import "../loom-wrapper.typ": assert-direct-parent, data-motif, eval-content-signals, loom, loom-key, sc, v2
#import "../logic/calc-item.typ": calculate-item-data
#import "../utils/types.typ"
#import "../utils/coercion.typ"
#import "../data/tax.typ" as m-tax
#import "../public/unit.typ" as m-unit
#import "../logic/unit.typ" as unit-logic

#let _item-scope = if v2 {
  (sc.build)(
    (sc.get)("__parent"),
    (sc.get)("locale", "normalize"),
    (sc.get)("locale", "strings"),
    (sc.get)("locale", "tax"),
    (sc.get)("tax-mode"),
    (sc.get)("tax-exempt-small-biz"),
    (sc.get)("input-gross"),
    (sc.get)("tax"),
    (sc.get)("description"),
    (sc.get)("quantity"),
    (sc.get)("base-quantity"),
    (sc.get)("date"),
    (sc.get)("item-price"),
    (sc.get)("item-total"),
    (sc.get)("item-id"),
    (sc.get)("reference"),
    (sc.get)("modifier"),
  )
} else { none }

/// Normalizes a modifier input (content, dictionary, or signal) into a structured modifier object.
///
/// -> dictionary | none
#let normalize-modifier(
  /// The loom context.
  /// -> dictionary
  ctx,
  /// The modifier to normalize.
  /// -> content | dictionary
  modifier,
) = {
  let modifier-type = type(modifier)
  if modifier-type == content {
    let frames = eval-content-signals(ctx, modifier, parent: "line-items")

    let signals = loom.query.collect-signals(frames, kind: "modifier")

    signals.map(s => (
      name: s.name,
      amount: if s.type == "relative" { float(s.amount) * 100% } else {
        s.amount
      },
      description: s.description,
    ))
  } else if modifier-type == dictionary {
    modifier
  } else {
    none
  }
}

/// Evaluates a collection of modifiers, flattening arrays and resolving content signals.
///
/// -> array
#let evaluate-modifier(
  /// The loom context.
  /// -> dictionary
  ctx,
  /// The modifier(s) to evaluate.
  /// -> auto | array | content | dictionary
  modifier,
) = {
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

/// Represents a single line item, product, or service on the invoice.
/// It integrates with the loom data model to automatically calculate base prices,
/// totals, and apply relevant taxes and modifiers.
///
/// -> content
#let item(
  /// The name or title of the item.
  /// -> str | content
  name,
  /// Additional details or description about the item.
  /// -> str | content | auto | none
  description: auto,

  /// The amount being billed. Automatically defaults to `1`.
  /// -> int | float | decimal | str | auto
  quantity: auto,
  /// The reference quantity for the price, useful for calculating price-per-unit ratios. Automatically defaults to `1`.
  /// -> int | float | decimal | str | auto
  base-quantity: auto,
  /// The unit of measurement. For ZUGFeRD compliance, pass a dictionary: `(display: "Std.", code: "HUR")`.
  /// -> str | content | dictionary | auto | none
  unit: auto,

  /// The date or a date range `(datetime, datetime)` the item or service was provided.
  /// -> datetime | array | auto | none
  date: auto, // none | datetime | (datetime, datetime)

  /// The price per unit. *Note: You must specify either `price` or `total`, but not both*.
  /// -> int | float | decimal | str | auto
  price: auto,
  /// The total price for the item. *Note: You must specify either `price` or `total`, but not both*.
  /// -> int | float | decimal | str | auto
  total: auto,

  /// Indicates if the provided price/total already includes tax.
  /// -> bool | auto
  input-gross: auto,

  /// The specific tax rate or tax dictionary for this item. Defaults to a zero tax rate.
  /// -> ratio | dictionary | auto
  tax: auto,

  /// An identifier for the item, such as an EAN/GTIN/ISBN string, or a dictionary with `seller`, `buyer`, and `standard` keys.
  /// -> str | dictionary | auto | none
  item-id: auto,
  /// An optional reference string for the item.
  /// -> str | auto | none
  reference: auto, // str optional

  /// An array of specific modifiers (discounts or surcharges) applied specifically to this item.
  /// -> array | auto | none
  modifier: auto,
) = {
  types.require(name, "item::name", types.text-like)
  types.require(description, "item::description", none, auto, types.text-like)

  types.require(quantity, "item::quantity", auto, types.decimal-like)
  types.require(base-quantity, "item::base-quantity", auto, types.decimal-like)
  types.require(
    unit,
    "item::unit",
    none,
    auto,
    types.text-like,
    types.unit-input-type,
    function,
  )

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
    loom.matcher.many(loom.matcher.choice(
      types.modifier-type,
      content,
    )),
  )

  if v2 {
    return data-motif(
      "item",
      scope: _item-scope,
      measure: ctx => {
        assert-direct-parent(ctx, "line-items", "bundle")
        let loc = ctx.at("locale", default: (:))
        let norm = loc.at("normalize", default: (:))
        let infer-tax = norm.at("infer-tax", default: (..) => panic(
          "item::tax can not be of type `ratio`.",
        ))

        let resolved-tax = if ctx.at("tax-exempt-small-biz", default: false) {
          loc.tax.small-enterprise-special-scheme
        } else if tax != auto {
          if type(tax) == ratio { infer-tax(tax) } else { m-tax.to-tax(tax) }
        } else {
          let pt = ctx.at("tax", default: none)
          if pt == none {
            m-tax.zero()
          } else if type(pt) == ratio {
            infer-tax(pt)
          } else {
            pt
          }
        }

        let raw-mod = if modifier != auto { modifier } else {
          ctx.at("modifier", default: none)
        }
        let resolved-mod = if raw-mod == none { () } else {
          evaluate-modifier(ctx, raw-mod)
        }

        let q = if quantity != auto { coercion.to-decimal(quantity) } else {
          let cq = ctx.at("quantity", default: none)
          if cq == none { decimal("1") } else { cq }
        }
        let bq = if base-quantity != auto { coercion.to-decimal(base-quantity) } else {
          let cbq = ctx.at("base-quantity", default: none)
          if cbq == none { decimal("1") } else { cbq }
        }

        let item-ctx = (
          locale: loc,
          description: if description != auto { description } else {
            ctx.at("description", default: none)
          },
          quantity: q,
          base-quantity: bq,
          unit: unit-logic.resolve(unit, loc, default: m-unit.pc),
          date: if date != auto { coercion.to-date(date) } else {
            ctx.at("date", default: none)
          },
          item-price: if price != auto { coercion.to-decimal(price) } else {
            ctx.at("item-price", default: auto)
          },
          item-total: if total != auto { coercion.to-decimal(total) } else {
            ctx.at("item-total", default: auto)
          },
          tax-mode: ctx.at("tax-mode", default: "exclusive"),
          input-gross: if input-gross != auto { input-gross } else {
            ctx.at("input-gross", default: none)
          },
          tax: resolved-tax,
          item-id: if item-id != auto { item-id } else {
            ctx.at("item-id", default: none)
          },
          reference: if reference != auto { reference } else {
            ctx.at("reference", default: none)
          },
          modifier: resolved-mod,
        )
        return calculate-item-data(item-ctx, name)
      },
    )
  }

  data-motif(
    "item",
    scope: ctx => loom.mutator.batch(ctx, {
      import loom.mutator: *

      derive("description", description)

      derive("quantity", coercion.to-decimal(quantity), default: decimal("1"))
      derive(
        "base-quantity",
        coercion.to-decimal(base-quantity),
        default: decimal("1"),
      )
      derive(
        "unit",
        unit-logic.resolve(unit, ctx.locale, default: m-unit.pc),
      )

      derive("date", coercion.to-date(date))

      derive("item-price", coercion.to-decimal(price), default: auto)
      derive("item-total", coercion.to-decimal(total), default: auto)

      ensure("tax-mode", "exclusive")
      derive("input-gross", input-gross)
      update("tax", t => if type(t) != ratio { t } else {
        let infer-tax = ctx
          .at("locale", default: (:))
          .at("normalize", default: (:))
          .at("infer-tax", default: (..) => panic(
            "item::tax can not be of type `ratio`.",
          ))
        infer-tax(t)
      })
      derive(
        "tax",
        {
          if type(tax) == ratio {
            let infer-tax = ctx
              .at("locale", default: (:))
              .at("normalize", default: (:))
              .at("infer-tax", default: (..) => panic(
                "item::tax can not be of type `ratio`.",
              ))
            infer-tax(tax)
          } else {
            m-tax.to-tax(tax)
          }
        },
        default: m-tax.zero(),
      )

      if ctx.at("tax-exempt-small-biz", default: false) {
        put("tax", ctx.locale.tax.small-enterprise-special-scheme)
      }

      derive("item-id", item-id)
      derive("reference", reference)

      derive("modifier", evaluate-modifier(ctx, modifier), default: ())
      update("modifier", evaluate-modifier.with(ctx))

      nest("locale", {
        nest("normalize", {
          ensure("money", (..) => panic(
            "locale::normalize::money is not provided",
          ))
          ensure("money-fine", (..) => panic(
            "locale::normalize::money-fine is not provided",
          ))
        })
      })
    }),
    measure: ctx => {
      loom.guards.assert-direct-parent(ctx, "line-items", "bundle")
      return calculate-item-data(ctx, name)
    },
  )
}
