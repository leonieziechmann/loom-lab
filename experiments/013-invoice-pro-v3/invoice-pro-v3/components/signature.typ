#import "../loom-wrapper.typ": motif, scope
#import "../schemas.typ": Signature
#import "../utils/types.typ"

#let _signature-scope = scope.build({
  import scope: *
  get("sender", "name")
  get("locale", "strings")
  get("theme", "signature")
})

/// Renders a signature block (pure `draw-only` Loom v3 Motif, 0 Phase-1 cost!).
#let signature(
  name: auto,
  signature: none,
) = {
  types.require(name, "signature::name", none, auto, str, content)
  types.require(signature, "signature::signature", none, content)

  motif(
    schema: Signature,
    scope: _signature-scope,
    draw: (ctx, _, _, _) => {
      let data = (
        name: scope.resolve(name, ctx, ("sender", "name"), default: ""),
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
