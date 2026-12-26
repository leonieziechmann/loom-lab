#import "../loom-wrapper.typ": loom, managed-motif, sc, v2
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

#let _norm-root-global(gl) = {
  let out = if type(gl) == dictionary { gl } else { (:) }
  out.insert("total", _ensure-defaults(out.at("total", default: (:)), (
    net: decimal(0),
    gross: decimal(0),
  )))
  out.insert("formated-total", _ensure-defaults(out.at("formated-total", default: (:)), (
    net: "0",
    gross: "0",
  )))
  out
}

#let _root-scope = if v2 {
  (sc.build)(
    (sc.derive)("sender", (sc.compute)((sc.from)("sender"), p => _norm-party(p, "sender"))),
    (sc.bind)("recipient", (sc.compute)((sc.from)("recipient"), p => _norm-party(p, "recipient"))),
    (sc.bind)("invoice-date", (sc.from)("invoice-date", default: datetime.today())),
    (sc.bind)("subject", (sc.from)("subject", default: "#subject")),
    (sc.bind)("references", (sc.from)("references", default: ())),
    (sc.bind)("invoice-nr", (sc.from)("invoice-nr", default: "#invoice-nr")),
    (sc.bind)("locale", (sc.compute)((sc.from)("locale"), _norm-root-locale)),
    (sc.bind)("theme", (sc.compute)((sc.from)("theme"), _norm-root-theme)),
    (sc.bind)("zugferd", (sc.from)("zugferd", default: none)),
    (sc.bind)("global", (sc.compute)((sc.from)("global"), _norm-root-global)),
    (sc.put)("__parent", "root"),
  )
} else { none }

/// The internal root container that wraps the invoice body.
/// It initializes the global context and provides the base document structure to the theme.
///
/// -> content
#let root(
  /// The content to be rendered within the document structure.
  /// -> content
  body,
) = {
  managed-motif(
    "root",
    scope: if v2 { _root-scope } else {
      ctx => loom.mutator.batch(ctx, {
        import loom.mutator: *

        nest("sender", {
          ensure("name", "#sender.name")
          ensure("address", "#sender.address")
          ensure("city", "#sender.city")
          ensure("name-inline", "#sender.name-inline")
          ensure("address-inline", "#sender.address-inline")
          ensure("city-inline", "#sender.city-inline")
          ensure("country", "#sender.country")
          ensure("city-name", "#sender.city-name")
          ensure("post-code", "#sender.post-code")
          ensure("state", none)
          ensure("tax-nr", none)
          ensure("vat-id", none)
          ensure("address-lines", ())

          ensure("extra", ())
          update("extra", x => if type(x) == dictionary { x.pairs() } else { x })
        })

        nest("recipient", {
          ensure("name", "#recipient.name")
          ensure("address", "#recipient.address")
          ensure("city", "#recipient.city")
          ensure("name-inline", "#recipient.name-inline")
          ensure("address-inline", "#recipient.address-inline")
          ensure("city-inline", "#recipient.city-inline")
          ensure("country", "#recipient.country")
          ensure("city-name", "#recipient.city-name")
          ensure("post-code", "#recipient.post-code")
          ensure("state", none)
          ensure("tax-nr", none)
          ensure("vat-id", none)
          ensure("address-lines", ())

          ensure("extra", ())
          update("extra", x => if type(x) == dictionary { x.pairs() } else { x })
        })

        ensure("invoice-date", datetime.today())
        ensure("subject", "#subject")
        ensure("references", ())
        ensure("invoice-nr", "#invoice-nr")

        nest("locale", {
          ensure("lang", "de")
          nest("meta", {
            ensure("region", "de")
          })
          nest("format", {
            ensure("date", (..) => panic("locale::format::date is not provided"))
          })
        })

        ensure("theme", "document", (.., body) => body)
        ensure("zugferd", none)

        // Internally Calculated
        nest("global", {
          nest("total", {
            ensure("net", decimal(0))
            ensure("gross", decimal(0))
          })

          nest("formated-total", {
            ensure("net", "0")
            ensure("gross", "0")
          })
        })
      })
    },
    measure: (ctx, children) => {
      let all-line-itmes = loom.query.collect-signals(
        children,
        kind: "line-items",
      )
      assert(
        all-line-itmes.len() <= 1,
        message: "There can only be one `line-items` element in the document!",
      )
      let line-items = all-line-itmes.first(default: (:))

      let bank-signal = loom
        .query
        .collect-signals(
          children,
          kind: "bank-details",
        )
        .first(default: none)

      let all-payment-goals = loom.query.collect-signals(
        children,
        kind: "payment-goal",
      )
      assert(
        all-payment-goals.len() <= 1,
        message: "There can only be one `payment-goal` element in the document!",
      )
      let payment-goal-signal = all-payment-goals.first(default: none)

      let item-data = loom.mutator.batch(
        line-items.at("item-data", default: (:)),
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
        total: line-items.at("total", default: (:)),
        formated-total: line-items.at("formated-total", default: (:)),
        bank: bank-signal,
      )

      let view = (
        item-data: item-data,
        payment-goal: payment-goal-signal,
      )

      return (public, view)
    },
    draw: (ctx, _, view, body) => {
      let region = ctx.locale.meta.at("region", default: none)
      let region-code = if type(region) == str and region.len() == 2 {
        region
      } else { none }
      set text(lang: ctx.locale.lang, region: region-code)

      if ctx.zugferd != none {
        pdf.attach(
          "/factur-x.xml",
          build-zugferd-xml(ctx, view.item-data, view.payment-goal),
          relationship: "alternative",
          mime-type: "text/xml",
          description: "ZUGFeRD / Factur-X invoice data",
        )
      }

      (ctx.theme.document)(ctx, body)
    },
    body,
  )
}
