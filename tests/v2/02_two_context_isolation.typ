// v2-02: Strict two-context isolation (self-ctx vs child-env) + shadowing subtraction
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-02>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed

#let child = managed(
  "child",
  scope: {
    s.get("color", default: "none")
    s.get("only-parent", default: "absent")
    s.get("shadowed", default: "absent")
  },
  measure: (ctx, _) => {
    assert(ctx.color == "blue", message: "expected shadowed color=blue: " + repr(ctx))
    assert(ctx.only-parent == "absent", message: "parent bind leaked to child: " + repr(ctx))
    assert(ctx.shadowed == "inner", message: "shadowed put failed: " + repr(ctx))
    (ctx, ctx)
  },
  draw: (ctx, pub, view, body) => [Child(#view.color,#view.shadowed)],
  none,
)

#let mid = managed(
  "mid",
  scope: {
    s.get("color", default: "root")
    s.bind("only-parent", "secret-to-self")
    s.put("color", "blue")
    s.put("shadowed", "inner")
  },
  measure: (ctx, children) => {
    // Mid sees root's color ("red"), NOT its own put ("blue")!
    assert(ctx.color == "red", message: "put polluted self-ctx: " + repr(ctx))
    assert(ctx.only-parent == "secret-to-self", message: "bind missing in self-ctx")
    assert("shadowed" not in ctx, message: "put leaked into self-ctx")
    let out = (mid-color: ctx.color, child: children.first().signal)
    (out, out)
  },
  draw: (ctx, pub, view, body) => [#body #metadata((ok: true, view: view))<v2-result>],
  child,
)

#weave(
  inputs: (color: "red", shadowed: "outer"),
  injector: (ctx, _) => {
    let d = (s.demand)(ctx)
    // "shadowed" is shadowed by `mid`, so root demand MUST NOT contain "shadowed"!
    assert("shadowed" not in d, message: "shadowed key leaked into root demand: " + repr(d))
    assert("color" in d, message: "mid's own get(color) missing from demand: " + repr(d))
    (:)
  },
  mid,
)
