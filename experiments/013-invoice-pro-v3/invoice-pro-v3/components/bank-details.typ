#import "../loom-wrapper.typ": motif, post, scope
#import "../schemas.typ": BankDetails, InvoiceRoot, LineItems
#import "../utils/types.typ"
#import "../utils/coercion.typ"

#let _bank-details-scope = scope.build({
  import scope: *
  get("sender", "name")
  get("invoice-nr")
  get("theme", "bank-details")
  get("locale", "strings")
  get("locale", "currency")
})

// Pure 1-Pass `post.one`: reads `LineItems.total` cleanly after Intertwine, before Draw!
#let _bank-details-post = post.build({
  import post: *
  one(LineItems, field: "total", scope: InvoiceRoot, into: "li-total", default: (net: decimal(0), gross: decimal(0)))
})

/// Bank details + EPC-QR code (pure 1-Pass Loom v3 via `post.one`!).
#let bank-details(
  name: auto,
  bank: none,
  iban: none,
  bic: none,
  reference: auto,
  payment-amount: auto,
  show-reference: true,
  account-holder-text: auto,
  qr-code: (:),
) = {
  types.require(name, "bank-details::name", none, auto, str)
  types.require(bank, "bank-details::bank", none, str)
  types.require(iban, "bank-details::iban", none, str)
  types.require(bic, "bank-details::bic", none, str)
  types.require(reference, "bank-details::reference", none, auto, str)
  types.require(payment-amount, "bank-details::payment-amount", none, auto, types.decimal-like)
  types.require(show-reference, "bank-details::show-reference", bool)

  let name = if name == none { "" } else { name }
  let iban = if iban == none { "" } else { iban }
  let bank = if bank == none { "" } else { bank }
  let bic  = if bic  == none { "" } else { bic }
  let resolved-amount = if payment-amount == none { 0 }
    else if payment-amount != auto { coercion.to-decimal(payment-amount) }
    else { auto }

  motif(
    schema: BankDetails,
    scope: _bank-details-scope,
    post: _bank-details-post,
    measure: (ctx, _) => {
      let resolved-name = scope.resolve(name, ctx, ("sender", "name"), default: "")
      let resolved-ref = scope.resolve(reference, ctx, "invoice-nr")
      let base-view = (
        sender: (name: resolved-name, bank: bank, iban: iban, bic: bic),
        qr-code: (
          size: qr-code.at("size", default: 5em),
          display: qr-code.at("display", default: true),
        ),
        reference: resolved-ref,
        show-reference: show-reference,
      )
      let public = (iban: iban, bic: bic, reference: resolved-ref)
      (public, base-view)
    },
    draw: (ctx, _, view, ..) => {
      let amount = if resolved-amount == auto {
        ctx.at("li-total", default: (:)).at("gross", default: 0)
      } else {
        resolved-amount
      }
      let render = ctx.at("theme", default: (:)).at("bank-details", default: (..) => [Bank Details])
      render(ctx, view + (payment-amount: amount))
    },
    none,
  )
}
