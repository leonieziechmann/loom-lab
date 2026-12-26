#import "../loom-wrapper.typ": loom, managed-motif, sc, v2
#import "../utils/types.typ"
#import "../utils/coercion.typ"

#let _bank-details-scope = if v2 {
  (sc.build)(
    (sc.get)("sender", "name"),
    (sc.get)("invoice-nr"),
    (sc.get)("theme", "bank-details"),
    (sc.get)("locale", "strings"),
    (sc.get)("locale", "currency"),
    (sc.get)("global", "total"),
  )
} else { none }

/// Defines and renders the bank account information for payments.
///
/// -> content
#let bank-details(
  /// The name of the account holder. Defaults to the sender's name.
  /// -> auto | none | string
  name: auto,

  /// The name of the banking institution.
  /// -> none | string
  bank: none,

  /// The International Bank Account Number (IBAN).
  /// -> none | string
  iban: none,

  /// The Bank Identifier Code (BIC/SWIFT).
  /// -> none | string
  bic: none,

  /// The payment reference to be used by the customer.
  /// -> auto | none | string
  reference: auto,

  /// The specific amount to be paid. If `auto`, it uses the document total.
  /// -> auto | none | decimal | float | int
  payment-amount: auto,

  /// Whether to display the reference field in the output.
  /// -> bool
  show-reference: true,

  /// Optional custom text to label the account holder field.
  /// -> auto
  account-holder-text: auto,

  /// Configuration for a payment QR code (e.g., EPC-QR).
  /// -> dictionary
  qr-code: (:),
) = {
  types.require(name, "bank-details::name", none, auto, str)
  types.require(bank, "bank-details::bank", none, str)
  types.require(iban, "bank-details::iban", none, str)
  types.require(bic, "bank-details::bic", none, str)

  types.require(reference, "bank-details::reference", none, auto, str)
  types.require(
    payment-amount,
    "bank-details::payment-amount",
    none,
    auto,
    types.decimal-like,
  )

  types.require(show-reference, "bank-details::show-reference", bool)

  if name == none { name = "" }
  if iban == none { iban = "" }
  if bank == none { bank = "" }
  if bic == none { bic = "" }
  if payment-amount == none { payment-amount = 0 }
  if payment-amount != auto {
    payment-amount = coercion.to-decimal(payment-amount)
  }

  if v2 {
    return managed-motif(
      "bank-details",
      scope: _bank-details-scope,
      measure: (ctx, _) => {
        let resolved-name = if name != auto { name } else {
          ctx.at("sender", default: (:)).at("name", default: "")
        }
        let resolved-ref = if reference != auto { reference } else {
          ctx.at("invoice-nr", default: none)
        }
        let data = (
          sender: (
            name: resolved-name,
            bank: bank,
            iban: iban,
            bic: bic,
          ),

          qr-code: (
            size: qr-code.at("size", default: 5em),
            display: qr-code.at("display", default: true),
          ),

          reference: resolved-ref,
          show-reference: show-reference,
          payment-amount: if payment-amount == auto {
            ctx.at("global", default: (:)).at("total", default: (:)).at("gross", default: 0)
          } else {
            payment-amount
          },
        )

        let public = (
          iban: iban,
          bic: bic,
          reference: resolved-ref,
        )

        (public, data)
      },
      draw: (ctx, _, view, ..) => (ctx.theme.bank-details)(ctx, view),
      none,
    )
  }

  managed-motif(
    "bank-details",
    scope: ctx => loom.mutator.batch(ctx, {
      import loom.mutator: *

      derive("sender", "name", name, default: "")

      put("reference", ctx.invoice-nr)
      derive("reference", reference)

      nest("theme", {
        ensure("bank-details", (..) => panic(
          "theme::bank-details is not provided",
        ))
      })

      nest("global", {
        nest("total", {
          ensure("gross", 0)
        })
      })
    }),
    measure: (ctx, _) => {
      let data = (
        sender: (
          name: ctx.sender.name,
          bank: bank,
          iban: iban,
          bic: bic,
        ),

        qr-code: (
          size: qr-code.at("size", default: 5em),
          display: qr-code.at("display", default: true),
        ),

        reference: ctx.reference,
        show-reference: show-reference,
        payment-amount: if payment-amount == auto {
          ctx.global.total.gross
        } else {
          payment-amount
        },
      )

      // Expose IBAN/BIC/reference as a public signal so root can embed them in ZUGFeRD XML.
      let public = (
        iban: iban,
        bic: bic,
        reference: ctx.reference,
      )

      (public, data)
    },
    draw: (ctx, _, view, ..) => (ctx.theme.bank-details)(ctx, view),
    none,
  )
}
