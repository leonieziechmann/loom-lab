#import "loom-wrapper.typ": loom, weave
#import "components/root.typ": root
#import "data/tax.typ"
#import "utils/types.typ"
#import "themes/themes.typ"

#import "locale/locale.typ"
#import "locale/lang/base.typ": base-language
#import "locale/region/base.typ": base-region
#import "logic/country.typ": (
  normalize-party, normalize-region-to-string, resolve-country,
)

/// The main entry point for creating an invoice document on Loom v3.
/// Pure 1-Pass architecture (ZERO `injector`, ZERO Pass 2!) with optional
/// built-in Dev QoL (`mode: "dev"`, `xray: "gutter"|"boxes"|"errors"`, `report: true`).
///
/// -> content
#let invoice(
  theme: themes.DIN-5008(),
  locale: locale.de-de,

  sender: (:),
  recipient: (:),

  tax-nr: none,

  date: datetime.today(),
  subject: auto,
  references: none,
  invoice-nr: none,

  tax: auto,
  tax-mode: "exclusive",
  tax-exempt-small-biz: false,

  zugferd: none,

  // --- Loom v3 Dev QoL switches (0% cost in default Release mode!) ---
  mode: "release",
  check: (:),
  xray: "none",
  report: false,
  xray-margins: (left: 25mm, right: 20mm, top: 20mm, bottom: 20mm),

  body,
) = {
  types.require(theme, "invoice::theme", function)
  types.require(locale, "invoice::locale", function)

  types.require(sender, "invoice::sender", dictionary)
  types.require(recipient, "invoice::recipient", dictionary)

  types.require(date, "invoice::date", datetime)
  types.require(subject, "invoice::subject", auto, str, content)
  types.require(
    references,
    "invoice::references",
    none,
    loom.matcher.dict(types.text-like),
    loom.matcher.many((types.text-like, types.text-like)),
  )
  types.require(invoice-nr, "invoice::invoice-nr", none, str, content)
  types.require(tax-nr, "invoice::tax-nr", none, str, content)

  types.require(tax, "invoice::tax", none, auto, types.tax-like)
  types.require(tax-mode, "invoice::tax-mode", "inclusive", "exclusive")
  types.require(tax-exempt-small-biz, "invoice::tax-exempt-small-biz", bool)
  types.require(
    zugferd,
    "invoice::zugferd",
    none,
    "minimum",
    "basic-wl",
    "basic",
    "en16931",
    "xrechnung",
  )

  let eval-theme = theme()
  let eval-locale = locale(base-language, base-region)

  let default-region = eval-locale.meta.region
  let sender = sender
  if tax-nr != none {
    if zugferd != none {
      panic(
        "Top-level 'tax-nr' is not allowed when 'zugferd' (e-invoicing) is enabled. Please specify 'tax-nr' inside the 'sender' dictionary instead.",
      )
    }
    if "tax-nr" in sender and sender.tax-nr != none {
      panic(
        "Both the top-level 'tax-nr' parameter and 'sender.tax-nr' are populated, but they are mutually exclusive.",
      )
    }
    sender.insert("tax-nr", tax-nr)
  }

  let recipient-region = normalize-region-to-string(
    recipient.at("region", default: none),
    default-region,
  )
  let resolved-recipient-country = resolve-country(
    recipient.at("country", default: auto),
    recipient-region,
  )

  let normalized-sender = normalize-party(
    sender,
    default-region,
    recipient-country-code: resolved-recipient-country.code,
  )
  let normalized-recipient = normalize-party(
    recipient,
    default-region,
    is-recipient: true,
    sender-country-code: normalized-sender.country.code,
  )

  if subject == auto { subject = eval-locale.strings.document.invoice }

  let document-subject = (subject, invoice-nr).join(" ")
  let document-tax = if tax != auto { tax } else { eval-locale.tax.default-vat }

  if tax-exempt-small-biz {
    if tax != auto {
      panic(
        "If using invoice::tax-exempt-small-biz then the tax must be set to `auto`",
      )
    }
    document-tax = eval-locale.tax.small-enterprise-special-scheme
  }

  let document-references = ()
  let sender-tax-nr = normalized-sender.tax-nr
  if sender-tax-nr != none and sender-tax-nr != "" {
    document-references.push((
      eval-locale.strings.reference.tax-number,
      sender-tax-nr,
    ))
  }
  let sender-vat-id = normalized-sender.vat-id
  if sender-vat-id != none and sender-vat-id != "" {
    document-references.push((
      eval-locale.strings.reference.vat-id,
      sender-vat-id,
    ))
  }

  if type(references) == array { document-references = references } else if (
    type(references) == dictionary
  ) {
    document-references = references.pairs()
  }

  let inputs = (
    theme: eval-theme,
    locale: eval-locale,
    format: eval-locale.at("format", default: (:)),

    sender: normalized-sender,
    recipient: normalized-recipient,

    invoice-date: date,
    subject: document-subject,
    references: document-references,
    invoice-nr: invoice-nr,

    tax: document-tax,
    tax-mode: tax-mode,
    tax-exempt-small-biz: tax-exempt-small-biz,

    zugferd: zugferd,
  )

  // PURE 1-PASS WEAVE — ZERO `injector`, ZERO Pass 2!
  // `payment-goal` & `bank-details` read `LineItems.total` cleanly via Loom v3 `post.one`!
  weave(
    max-passes: 1,
    inputs: inputs,
    mode: mode,
    check: check,
    xray: xray,
    report: report,
    xray-margins: xray-margins,
    root(body),
  )
}
