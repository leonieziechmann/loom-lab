#import "../loom-wrapper.typ": agg, loom, motif, scope
#import "../schemas.typ": Bundle, Item, LineItems, Modifier
#import "../logic/modifier-applicator.typ": calculate-modifier
#import "../logic/tax-applicator.typ": calculate-taxes
#import "../utils/types.typ"
#import "../data/tax.typ" as m-tax

// Ordered multi-schema aggregation preserves exact document order of interleaved
// `item`s and `bundle`s AND unlocks automatic B=8 Merkle-Chunking on `draw: none` children!
#let _line-items-agg = agg.build({
  import agg: *
  many((Item, Bundle), tagged: true, into: "entries")
  many(Modifier, into: "modifiers")
})

#let _flatten-entries(entries) = {
  let out = ()
  for e in entries {
    if e.kind == "bundle" {
      out += e.signal.items
    } else {
      out.push(e.signal)
    }
  }
  out
}

/// The root container for all invoice items, bundles, and modifiers.
/// Pure Loom v3: no wrapper motifs, no `__parent` hack, automatic B=8 chunking!
#let line-items(
  input-gross: auto,
  tax: auto,
  tax-mode: auto,
  show-column: auto,
  show-total: auto,
  show-information: auto,
  body,
) = {
  types.require(input-gross, "line-items::input-gross", auto, bool)
  types.require(tax, "line-items::tax", auto, types.tax-like)
  types.require(tax-mode, "line-items::tax-mode", auto, "exclusive", "inclusive")
  types.require(
    show-column,
    "line-items::show-column",
    auto,
    (),
    loom.matcher.dict(loom.matcher.choice(auto, bool)),
  )
  types.require(show-total, "line-items::show-total", auto, bool)

  let show-column-default = (
    pos: auto,
    description: auto,
    modifier: auto,
    date: auto,
    quantity: auto,
    unit: auto,
    unit-price: auto,
    total-price: auto,
    tax-rate: auto,
  )
  let show-column = if type(show-column) == dictionary {
    show-column-default + show-column
  } else {
    show-column-default
  }

  let line-items-scope = scope.build({
    import scope: *
    put("input-gross", if input-gross == auto { from("input-gross", default: tax-mode == "inclusive") } else { input-gross })
    put("tax", if tax == auto { from("tax", default: m-tax.zero()) } else { tax })
    derive("tax-mode", tax-mode, default: "exclusive")
    derive("tax-exempt-small-biz", auto, default: false)
    bind("show-column", compute(
      from("show-column", default: (:)),
      base-col => if type(base-col) == dictionary { base-col + show-column } else { show-column },
    ))
    bind("show-total", if show-total == auto { from("show-total", default: true) } else { show-total })
    bind("show-information", if show-information == auto { from("show-information", default: true) } else { show-information })
    get("locale", "normalize")
    get("locale", "format")
    get("locale", "strings")
    get("locale", "meta")
    get("locale", "tax")
    get("theme", "line-items")
  })

  motif(
    schema: LineItems,
    scope: line-items-scope,
    aggregate: _line-items-agg,
    measure: (ctx, kids) => {
      let flat-items = _flatten-entries(kids.entries)
      let modifier-applicator = calculate-modifier(ctx, flat-items, kids.modifiers)
      let tax-applicator = calculate-taxes(ctx, modifier-applicator)
      let items = modifier-applicator.items

      let format = ctx.locale.format

      let formated-items = items.map(item => loom.mutator.batch(item, {
        import loom.mutator: *

        update("name", x => [#x])
        put("has-description", item.description != none)
        update("description", x => [#x])

        put("has-date", item.date != none)
        update("date", format.date)

        update("quantity", format.number)
        update("base-quantity", format.number)

        update("unit", x => if type(x) == dictionary and "display" in x {
          [#(x.display)]
        } else { [#x] })

        update("price", format.currency-fine)
        update("total", format.currency)
        update("unmodified-total", format.currency)

        update("tax", x => (
          rate: (format.percent)(x.rate),
          category: x.category,
        ))

        put("has-discounts", item.discounts.len() >= 1)
        update("discounts", discounts => discounts.map(d => {
          let display-format = if d.type == "relative" { format.percent } else { format.currency }
          (
            name: [#d.name],
            description: [#d.description],
            display: display-format(calc.abs(d.display)),
            absolute: (format.currency)(calc.abs(d.absolute)),
            is-percent: d.type == "relative",
            has-description: d.description != none,
          )
        }))

        put("has-surcharge", item.surcharge.len() >= 1)
        update("surcharge", surcharges => surcharges.map(s => {
          let display-format = if s.type == "relative" { format.percent } else { format.currency }
          (
            name: [#s.name],
            description: [#s.description],
            display: display-format(calc.abs(s.display)),
            absolute: (format.currency)(calc.abs(s.absolute)),
            is-percent: s.type == "relative",
            has-description: s.description != none,
          )
        }))

        put("has-item-id", item.item-id != none)
        put("has-reference", item.reference != none)
      }))

      let formated-taxes = tax-applicator
        .taxes
        .pairs()
        .map(((_, tax)) => (
          rate: [#(format.percent)(tax.rate)],
          category: [#tax.category],
          amount: [#(format.currency)(tax.absolute)],
        ))

      let formated-total = (
        net: (format.currency)(tax-applicator.net-total),
        gross: (format.currency)(tax-applicator.gross-total),
      )

      let unmodified-formated-total = (
        net: (format.currency)(tax-applicator.unmodified-net-total),
        gross: (format.currency)(tax-applicator.unmodified-gross-total),
      )

      let fmt-mod(m) = loom.mutator.batch(m, {
        import loom.mutator: *
        update("name", x => [#x])
        update("description", x => [#x])
        remove("type")
        put("is-percent", m.type == "relative")
        update("display", d => {
          if m.type == "absolute" [#(format.currency)(calc.abs(d))] else [#(format.percent)(calc.abs(d))]
        })
        update("absolute", x => (format.currency)(calc.abs(x)))
        if m.type == "relative" { put("split", (:)) }
        update("split", split => split
          .pairs()
          .map(((_, group)) => (
            tax: (
              rate: [#(format.percent)(group.tax.rate)],
              category: [#group.tax.category],
            ),
            amount: [#(format.currency)(calc.abs(group.absolute))],
          )))
      })

      let formated-discounts = modifier-applicator.modifier.discounts.map(fmt-mod)
      let formated-surcharges = modifier-applicator.modifier.surcharges.map(fmt-mod)

      let item-dates = items.map(i => i.date).filter(i => i != none).dedup()

      let item-information = (
        has-dates: item-dates.len() != 0,
        multiple-dates: item-dates.len() > 1,
        multiple-quantities: items.map(i => i.quantity).dedup().len() > 1,
        multiple-units: items.map(i => i.unit).dedup().len() > 1,
        multiple-tax-rates: items.map(i => i.tax).dedup().len() > 1,
        has-global-modifier: formated-discounts.len() + formated-surcharges.len() > 0,
      )

      let layout-information = (
        show-pos: if ctx.show-column.pos == auto { true } else { ctx.show-column.pos },
        show-descriptions: if ctx.show-column.description == auto { true } else { ctx.show-column.description },
        show-modifier: if ctx.show-column.modifier == auto { true } else { ctx.show-column.modifier },
        show-dates: if ctx.show-column.date == auto { item-information.has-dates } else { ctx.show-column.date },
        show-quantity: if ctx.show-column.quantity == auto {
          item-information.multiple-quantities or item-information.multiple-units
        } else { ctx.show-column.quantity },
        show-units: if ctx.show-column.unit == auto {
          item-information.multiple-units or item-information.multiple-quantities
        } else { ctx.show-column.unit },
        show-unit-price: if ctx.show-column.unit-price == auto {
          item-information.multiple-quantities
        } else { ctx.show-column.unit-price },
        show-total-price: if ctx.show-column.total-price == auto { true } else { ctx.show-column.total-price },
        show-tax-rates: if ctx.show-column.tax-rate == auto {
          item-information.multiple-tax-rates
        } else { ctx.show-column.tax-rate },
        show-total: ctx.show-total,
        show-global-information: ctx.show-information,
        ..item-information,
      )

      let view = (
        items: formated-items,
        discounts: formated-discounts,
        surcharges: formated-surcharges,
        taxes: formated-taxes,
        total: formated-total,
        unmodified-total: unmodified-formated-total,
        layout-information: layout-information,
        tax-mode: ctx.tax-mode,
        tax-exempt-small-biz: ctx.tax-exempt-small-biz,
      )

      let public = (
        total: (
          net: tax-applicator.net-total,
          gross: tax-applicator.gross-total,
        ),
        formated-total: formated-total,
        item-data: (
          items: items,
          taxes: tax-applicator.taxes,
          net-total: tax-applicator.net-total,
          gross-total: tax-applicator.gross-total,
          unmodified-net-total: tax-applicator.unmodified-net-total,
          tax-mode: ctx.tax-mode,
          discounts: modifier-applicator.modifier.discounts,
          surcharges: modifier-applicator.modifier.surcharges,
        ),
      )

      (public, view)
    },
    draw: (ctx, _, view, body) => {
      let render = ctx.at("theme", default: (:)).at("line-items", default: (..) => [Line Items])
      render(ctx, view, body)
    },
    body,
  )
}
