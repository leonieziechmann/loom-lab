// v2-01: Bytecode-DSL instructions (get, bind, put, drop, derive, from, compute)
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-01>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed

#let leaf-scope = s.build({
  s.get("a", default: "missing")
  s.get("nested", "x", into: "nx", default: -1)
  s.get("nested", "y")
  s.get("secret", default: "dropped")
  s.get("shared")
  s.get("inherited")
  s.get("computed")
  s.bind("local-only", 99)
})

#let leaf = managed(
  "leaf",
  scope: leaf-scope,
  measure: (ctx, _) => {
    assert(ctx.a == "put-a", message: "put failed: " + repr(ctx))
    assert(ctx.nx == 10, message: "nested get+into failed: " + repr(ctx))
    assert(ctx.nested.y == 20, message: "nested raw get failed: " + repr(ctx))
    assert(ctx.secret == "dropped", message: "drop did not hide secret: " + repr(ctx))
    assert(ctx.shared == "both", message: "static derive failed: " + repr(ctx))
    assert(ctx.inherited == "from-root", message: "auto derive failed: " + repr(ctx))
    assert(ctx.computed == 30, message: "multi-source compute failed: " + repr(ctx))
    assert(ctx.local-only == 99, message: "bind failed: " + repr(ctx))
    assert("noise" not in ctx, message: "undeclared key leaked: " + repr(ctx))
    let r = (nx: ctx.nx, ny: ctx.nested.y, comp: ctx.computed, loc: ctx.local-only)
    (r, r)
  },
  draw: (ctx, pub, view, body) => [Leaf(#view.nx,#view.ny,#view.comp,#view.loc)],
  none,
)

#let parent = managed(
  "parent",
  scope: s.build({
    s.get("secret", into: "own-secret")
    s.drop("secret")
    s.put("a", "put-a")
    s.derive("shared", "both")
    s.derive("inherited", auto, default: "none")
    s.put("computed", s.compute(
      s.from("nested", "x", default: 0),
      s.from("nested", "y", default: 0),
      (x, y) => x + y,
    ))
  }),
  measure: (ctx, children) => {
    assert(ctx.own-secret == "top-secret", message: "self lost dropped key: " + repr(ctx))
    assert(ctx.shared == "both", message: "derive self failed: " + repr(ctx))
    assert(ctx.inherited == "from-root", message: "derive auto self failed: " + repr(ctx))
    assert("a" not in ctx, message: "put leaked into self-ctx: " + repr(ctx))
    assert("computed" not in ctx, message: "put leaked into self-ctx: " + repr(ctx))
    (children.first().signal, children.first().signal)
  },
  draw: (ctx, pub, view, body) => [Parent: #body #metadata((ok: true, view: view))<v2-result>],
  leaf,
)

#weave(
  inputs: (
    nested: (x: 10, y: 20),
    secret: "top-secret",
    inherited: "from-root",
    noise: (huge: range(50)),
  ),
  injector: (ctx, _) => (:),
  parent,
)
