#import "../loom-wrapper.typ": agg, loom, motif, scope
#import "../schemas.typ": BankDetails, InvoiceRoot, LineItems, PaymentGoal
#import "../zugferd/build.typ": build-zugferd-xml

#let _ensure-defaults(d, defs) = {
  let out = if type(d) == dictionary { d } else { (:) }
  for (k, v) in defs {
    if out.at(k, default: none) == none { out.insert(k, v) }
  }
  out
}

#let _norm-party(p, pfx) = {
  let out = _ensure-defaults(p, (
    name: "#" + pfx + ".name",
    address: "#" + pfx + ".address",
    city: "#" + pfx + ".city",
    name-inline: "#" + pfx + ".name-inline",
    address-inline: "#" + pfx + ".address-inline",
    city-inline: "#" + pfx + ".city-inline",
    country: "#" + pfx + ".country",
    city-name: "#" + pfx + ".city-name",
    post-code: "#" + pfx + ".post-code",
    state: none,
    tax-nr: none,
    vat-id: none,
    address-lines: (),
    extra: (),
  ))
  let ex = out.extra
  if type(ex) == dictionary { out.insert("extra", ex.pairs()) }
  out
}

#let _norm-root-locale(loc) = {
  let out = _ensure-defaults(loc, (lang: "de"))
  out.insert("meta", _ensure-defaults(out.at("meta", default: (:)), (region: "de")))
  out.insert("format", _ensure-defaults(out.at("format", default: (:)), (
    date: (..) => panic("locale::format::date is not provided"),
  )))
  out
}

#let _norm-root-theme(th) = _ensure-defaults(th, (document: (.., body) => body))

#let _root-scope = scope.build({
  import scope: *
  derive("sender", compute(from("sender"), p => _norm-party(p, "sender")))
  bind("recipient", compute(from("recipient"), p => _norm-party(p, "recipient")))
  bind("invoice-date", from("invoice-date", default: datetime.today()))
  bind("subject", from("subject", default: "#subject"))
  bind("references", from("references", default: ()))
  derive("invoice-nr", from("invoice-nr", default: "#invoice-nr"))
  derive("locale", compute(from("locale"), _norm-root-locale))
  derive("theme", compute(from("theme"), _norm-root-theme))
  bind("zugferd", from("zugferd", default: none))
})

#let _root-agg = agg.build({
  import agg: *
  one(LineItems, into: "line-items", default: (:))
  one(BankDetails, into: "bank", default: none)
  one(PaymentGoal, into: "payment-goal", default: none)
})

/// The internal root container wrapping the invoice body (pure 1-Pass Loom v3!).
#let root(body) = motif(
  schema: InvoiceRoot,
  scope: _root-scope,
  aggregate: _root-agg,
  measure: (_, kids) => {
    let li = kids.line-items
    let item-data = loom.mutator.batch(
      li.at("item-data", default: (:)),
      {
        import loom.mutator: *
        ensure("items", ())
        ensure("taxes", (:))
        ensure("net-total", decimal("0"))
        ensure("gross-total", decimal("0"))
        ensure("unmodified-net-total", decimal("0"))
        ensure("discounts", ())
        ensure("surcharges", ())
      },
    )

    let public = (
      total: li.at("total", default: (:)),
      formated-total: li.at("formated-total", default: (:)),
      bank: kids.bank,
    )

    let view = (
      item-data: item-data,
      payment-goal: kids.payment-goal,
    )

    (public, view)
  },
  draw: (ctx, pub, view, body) => {
    let region = ctx.locale.meta.at("region", default: none)
    let region-code = if type(region) == str and region.len() == 2 { region } else { none }
    set text(lang: ctx.locale.lang, region: region-code)

    // Supply `global: pub` directly in 1 Pass (for ZUGFeRD & any custom themes)!
    let draw-ctx = ctx + (global: pub)
    if ctx.zugferd != none {
      pdf.attach(
        "/factur-x.xml",
        build-zugferd-xml(draw-ctx, view.item-data, view.payment-goal),
        relationship: "alternative",
        mime-type: "text/xml",
        description: "ZUGFeRD / Factur-X invoice data",
      )
    }

    (ctx.theme.document)(draw-ctx, body)
  },
  body,
)
