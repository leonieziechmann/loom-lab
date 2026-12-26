#import "../loom-wrapper.typ": loom, managed-motif, sc, v2
#import "../utils/types.typ"
#import "../utils/coercion.typ"

#let _payment-goal-scope = if v2 {
  (sc.build)(
    (sc.get)("locale", "strings"),
    (sc.get)("locale", "format"),
    (sc.get)("theme", "payment-goal"),
    (sc.get)("global", "total"),
  )
} else { none }

/// Displays the payment deadline and terms for the invoice.
///
/// -> content
#let payment-goal(
  /// The number of days allowed for payment from the invoice date.
  /// -> none | int
  days: none,

  /// A specific fixed date for the payment deadline.
  /// -> none | datetime | string | content
  date: none,
) = {
  types.require(days, "payment-goal::days", none, int)
  types.require(date, "payment-goal::date", none, datetime, str, content)

  if v2 {
    return managed-motif(
      "payment-goal",
      scope: _payment-goal-scope,
      measure: (ctx, _) => {
        let data = (
          days: days,
          date: date,
          total: ctx.at("global", default: (:)).at("total", default: (:)).at("gross", default: 0),
        )
        (data, data)
      },
      draw: (ctx, _, view, ..) => (ctx.theme.payment-goal)(ctx, view),
      none,
    )
  }

  managed-motif(
    "payment-goal",
    scope: ctx => loom.mutator.batch(ctx, {
      import loom.mutator: *

      nest("locale", {
        nest("format", {
          ensure("currency", (..) => panic(
            "locale::format::currency is not provided",
          ))
          ensure("date", (..) => panic("locale::date is not provided"))
        })
      })

      nest("theme", {
        ensure("payment-goal", (..) => panic(
          "theme::payment-goal is not provided",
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
        days: days,
        date: date,
        total: ctx.global.total.gross,
      )

      (data, data)
    },
    draw: (ctx, _, view, ..) => (ctx.theme.payment-goal)(ctx, view),
    none,
  )
}
