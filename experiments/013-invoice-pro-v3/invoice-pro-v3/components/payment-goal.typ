#import "../loom-wrapper.typ": motif, post, scope
#import "../schemas.typ": InvoiceRoot, LineItems, PaymentGoal
#import "../utils/types.typ"

#let _payment-goal-scope = scope.build({
  import scope: *
  get("locale", "strings")
  get("locale", "format")
  get("theme", "payment-goal")
})

// Pure 1-Pass `post.one`: reads `LineItems.total` cleanly without Pass 2 / `injector`!
#let _payment-goal-post = post.build({
  import post: *
  one(LineItems, field: "total", scope: InvoiceRoot, into: "li-total", default: (net: decimal(0), gross: decimal(0)))
})

/// Displays the payment deadline and terms (pure 1-Pass Loom v3 via `post.one`!).
#let payment-goal(
  days: none,
  date: none,
) = {
  types.require(days, "payment-goal::days", none, int)
  types.require(date, "payment-goal::date", none, datetime, str, content)

  motif(
    schema: PaymentGoal,
    scope: _payment-goal-scope,
    post: _payment-goal-post,
    measure: (_, _) => {
      let data = (days: days, date: date)
      (data, data)
    },
    draw: (ctx, _, view, ..) => {
      let gross = ctx.at("li-total", default: (:)).at("gross", default: 0)
      let render = ctx.at("theme", default: (:)).at("payment-goal", default: (..) => [Payment Goal])
      render(ctx, view + (total: gross))
    },
    none,
  )
}
