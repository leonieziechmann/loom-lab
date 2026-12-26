#import "../loom-wrapper.typ": agg, motif, scope
#import "../schemas.typ": Bundle, Item, Modifier
#import "../logic/calc-bundle.typ": calculate-bundle
#import "../utils/types.typ"
#import "../utils/coercion.typ"
#import "../data/unit.typ"
#import "../data/tax.typ" as m-tax
#import "../logic/unit.typ" as m-unit

#let _resolve-bundle-tax(param-tax, parent-tax, norm) = {
  let infer-tax = norm.at("infer-tax", default: (..) => panic("item::tax can not be of type `ratio`."))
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

#let _bundle-agg = agg.build({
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

/// Groups multiple `item`s or nested `bundle`s into virtual items split by tax bracket.
/// Pure Loom v3: declarative `schema: Bundle` + `agg.build(...)`, zero `__parent` hack!
#let bundle(
  name,
  description: auto,
  quantity: auto,
  base-quantity: auto,
  unit: auto,
  date: auto,
  input-gross: auto,
  tax: auto,
  item-id: auto,
  reference: auto,
  body,
) = {
  types.require(name, "bundle::name", types.text-like)
  types.require(description, "bundle::description", none, auto, types.text-like)
  types.require(quantity, "bundle::quantity", auto, types.decimal-like)
  types.require(base-quantity, "bundle::base-quantity", auto, types.decimal-like)
  types.require(unit, "bundle::unit", none, auto, types.text-like, types.unit-input-type, function)
  types.require(date, "bundle::date", none, auto, types.date-like)
  types.require(input-gross, "bundle::input-gross", auto, bool)
  types.require(tax, "bundle::tax", auto, types.tax-like)
  types.require(item-id, "bundle::item-id", none, auto, str, dictionary)
  types.require(reference, "bundle::reference", none, auto, str)
  types.require(body, "bundle::body", none, content)

  let q-dec = coercion.to-decimal(quantity)
  let bq-dec = coercion.to-decimal(base-quantity)

  let bundle-scope = scope.build({
    import scope: *
    get("locale", "normalize")
    bind("bundle-description", from("description", default: description))
    put("description", if description == auto { from("description", default: none) } else { description })
    drop("quantity")
    derive("bundle-quantity", q-dec, default: decimal("1"))
    drop("base-quantity")
    derive("bundle-base-quantity", bq-dec, default: decimal("1"))
    derive("unit", compute(from("locale", "strings"), ls => m-unit.resolve(unit, ls, default: m-unit.pcs)))
    bind("bundle-date", from("date", default: date))
    put("date", if date == auto { from("date", default: none) } else { date })
    put("input-gross", if input-gross == auto { from("input-gross", default: false) } else { input-gross })
    derive("tax-mode", auto, default: "exclusive")
    if tax != auto and type(tax) != ratio {
      put("tax", m-tax.to-tax(tax))
    } else if tax != auto {
      put("tax", compute(from("locale", "normalize"), norm => _resolve-bundle-tax(tax, none, norm)))
    } else {
      put("tax", compute(from("tax"), from("locale", "normalize"), (pt, norm) => _resolve-bundle-tax(auto, pt, norm)))
    }
    derive("item-id", item-id)
    derive("reference", reference)
    drop("modifier")
  })

  motif(
    schema: Bundle,
    id: if type(name) == str { name } else { none },
    scope: bundle-scope,
    aggregate: _bundle-agg,
    measure: (ctx, kids) => {
      let flat = _flatten-entries(kids.entries)
      ((items: calculate-bundle(ctx, flat, kids.modifiers, name)), none)
    },
    body,
  )
}
