#import "../loom-wrapper.typ": assert-direct-parent, compute-motif, loom, sc, v2, weave
#import "../logic/modifier-applicator.typ": modifier-applicator
#import "../logic/calc-bundle.typ": calculate-bundle
#import "../utils/types.typ"
#import "../utils/coercion.typ"
#import "../data/unit.typ"
#import "../data/tax.typ" as m-tax
#import "../logic/unit.typ" as m-unit

#let _resolve-bundle-tax(param-tax, parent-tax, norm) = {
  let infer-tax = norm.at("infer-tax", default: (..) => panic(
    "item::tax can not be of type `ratio`.",
  ))
  if param-tax != auto {
    if type(param-tax) == ratio { infer-tax(param-tax) } else { m-tax.to-tax(param-tax) }
  } else if parent-tax == none {
    m-tax.zero()
  } else if type(parent-tax) == ratio {
    infer-tax(parent-tax)
  } else {
    parent-tax
  }
}

/// A container used to group multiple items together under a single overarching item.
/// It aggregates the totals and dates of its bundled children and acts as a virtual item
/// within the invoice. If the bundled items have mixed tax brackets, the bundle will
/// automatically distribute modifiers and emit separate virtual items for each tax bracket.
///
/// -> content
#let bundle(
  /// The name or title of the bundle.
  /// -> str | content
  name,
  /// Additional details about the bundle. If set to `auto`, it will automatically generate a description by joining the names of its bundled items.
  /// -> str | content | auto | none
  description: auto,

  /// The quantity of the entire bundle. Automatically defaults to `1`.
  /// -> int | float | decimal | str | auto
  quantity: auto,
  /// The reference quantity for the bundle's price calculation. Automatically defaults to `1`.
  /// -> int | float | decimal | str | auto
  base-quantity: auto,
  /// The unit of measurement for the bundle. For ZUGFeRD compliance, pass a dictionary: `(display: "Std.", code: "HUR")`.
  /// -> str | content | dictionary | auto | none
  unit: auto,

  /// The date or date range for the bundle. If `auto`, it calculates a single date or date range based on the dates of the bundled items.
  /// -> datetime | array | auto | none
  date: auto,

  /// Passed through the context to indicate if the bundle's internal calculations should be treated as gross (inclusive of tax).
  /// -> bool | auto
  input-gross: auto,
  /// Passed through the context to set a default tax rate for the bundle's items. Defaults to a zero tax rate.
  /// -> ratio | dictionary | auto
  tax: auto,

  /// An identifier for the bundle, such as an EAN/GTIN/ISBN string, or a dictionary with `seller`, `buyer`, and `standard` keys.
  /// -> str | dictionary | auto | none
  item-id: auto,
  /// An optional reference string for the bundle.
  /// -> str | auto | none
  reference: auto,

  /// The content block containing the individual `item`s or nested `bundle`s that make up this bundle.
  /// -> content
  body,
) = {
  types.require(name, "bundle::name", types.text-like)
  types.require(description, "bundle::description", none, auto, types.text-like)

  types.require(quantity, "bundle::quantity", auto, types.decimal-like)
  types.require(
    base-quantity,
    "bundle::base-quantity",
    auto,
    types.decimal-like,
  )
  types.require(
    unit,
    "bundle::unit",
    none,
    auto,
    types.text-like,
    types.unit-input-type,
    function,
  )

  types.require(date, "bundle::date", none, auto, types.date-like)

  types.require(input-gross, "bundle::input-gross", auto, bool)
  types.require(tax, "bundle::tax", auto, types.tax-like)

  types.require(item-id, "bundle::item-id", none, auto, str, dictionary)
  types.require(reference, "bundle::reference", none, auto, str)

  types.require(body, "bundle::body", none, content)

  let bundle-scope = if v2 {
    let q-dec = coercion.to-decimal(quantity)
    let bq-dec = coercion.to-decimal(base-quantity)
    let tax-op = if tax != auto and type(tax) != ratio {
      (sc.put)("tax", m-tax.to-tax(tax))
    } else if tax != auto {
      (sc.put)("tax", (sc.compute)((sc.from)("locale", "normalize"), norm => _resolve-bundle-tax(tax, none, norm)))
    } else {
      (sc.put)("tax", (sc.compute)((sc.from)("tax"), (sc.from)("locale", "normalize"), (pt, norm) => _resolve-bundle-tax(auto, pt, norm)))
    }
    (sc.build)(
      (sc.get)("__parent"),
      (sc.put)("__parent", "bundle"),
      (sc.get)("locale", "normalize"),
      (sc.bind)("bundle-description", (sc.from)("description", default: description)),
      (sc.put)("description", if description == auto { (sc.from)("description", default: none) } else { description }),
      (sc.drop)("quantity"),
      (sc.derive)("bundle-quantity", q-dec, default: decimal("1")),
      (sc.drop)("base-quantity"),
      (sc.derive)("bundle-base-quantity", bq-dec, default: decimal("1")),
      (sc.derive)("unit", (sc.compute)((sc.from)("locale", "strings"), ls => m-unit.resolve(unit, ls, default: m-unit.pcs))),
      (sc.bind)("bundle-date", (sc.from)("date", default: date)),
      (sc.put)("date", if date == auto { (sc.from)("date", default: none) } else { date }),
      (sc.put)("input-gross", if input-gross == auto { (sc.from)("input-gross", default: false) } else { input-gross }),
      (sc.derive)("tax-mode", auto, default: "exclusive"),
      tax-op,
      (sc.derive)("item-id", item-id),
      (sc.derive)("reference", reference),
      (sc.drop)("modifier"),
    )
  } else {
    ctx => loom.mutator.batch(ctx, {
      import loom.mutator: *

      derive("description", description)
      put("bundle-description", ctx.at("description", default: description))

      remove("quantity")
      derive(
        "bundle-quantity",
        coercion.to-decimal(quantity),
        default: decimal("1"),
      )
      remove("base-quantity")
      derive(
        "bundle-base-quantity",
        coercion.to-decimal(base-quantity),
        default: decimal("1"),
      )
      derive(
        "unit",
        m-unit.resolve(unit, ctx.locale, default: m-unit.pcs),
      )

      derive("date", date)
      put("bundle-date", ctx.at("date", default: date))

      derive("input-gross", input-gross, default: false)
      ensure("tax-mode", "exclusive")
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

      derive("item-id", item-id)
      derive("reference", reference)

      remove("modifier")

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
    })
  }

  compute-motif(
    name: "bundle",
    scope: bundle-scope,
    measure: (ctx, children) => {
      assert-direct-parent(ctx, "line-items", "bundle")
      return calculate-bundle(ctx, children, name)
    },
    (
      modifier-applicator,
    ).fold(body, (c, f) => f(c)),
  )
}
