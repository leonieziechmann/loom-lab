#import "../loom-wrapper.typ": loom, managed-motif, motif, sc, v2
#import "../utils/types.typ"

#let _signature-scope = if v2 {
  (sc.build)(
    (sc.get)("sender", "name"),
    (sc.get)("locale", "strings"),
    (sc.get)("theme", "signature"),
  )
} else { none }

/// Renders a signature block for the sender.
///
/// -> content
#let signature(
  /// The name to display under the signature line. Defaults to the sender's name.
  /// -> auto | string | content
  name: auto,

  /// The signature content (e.g., an image of a handwritten signature).
  /// -> none | content
  signature: none,
) = {
  types.require(name, "signature::name", none, auto, str, content)
  types.require(signature, "signature::signature", none, content)

  if v2 {
    return motif(
      scope: _signature-scope,
      draw: (ctx, _, _, _) => {
        let data = (
          name: if name == auto {
            ctx.at("sender", default: (:)).at("name", default: "")
          } else { name },
          signature: signature,
        )
        let render = ctx
          .at("theme", default: (:))
          .at("signature", default: (..) => panic("theme::signature is not provided"))
        render(ctx, data)
      },
      none,
    )
  }

  managed-motif(
    "signature",
    scope: ctx => loom.mutator.batch(ctx, {
      import loom.mutator: *

      derive("sender", "name", name, default: "")

      nest("locale", {
        ensure("strings", (:))
      })

      nest("theme", {
        ensure("signature", (..) => panic("theme::signature is not provided"))
      })
    }),
    measure: (ctx, _) => {
      let data = (
        name: if name == auto { ctx.sender.name } else { name },
        signature: signature,
      )

      (none, data)
    },
    draw: (ctx, _, view, ..) => (ctx.theme.signature)(ctx, view),
    none,
  )
}
