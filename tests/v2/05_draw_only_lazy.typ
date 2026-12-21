// v2-05: Pure draw-only lazy motifs + draw-only scope-provider wrappers around live subtrees
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-05>)
#let (weave, scope: s) = loom
#let (plain, managed) = (loom.motif.plain, loom.motif.managed)

// Pure draw-only badge (no measure, no live descendants -> evaluated ONCE in Phase 2!)
#let summary-badge = plain(
  scope: s.get("total", default: -1),
  draw: (ctx, _, _, _) => [Total=#ctx.total #metadata((badge: ctx.total))<v2-badge>],
  none,
)

// Pure scope+draw wrapper around live measuring children (no measure -> signals pass through!)
#let multiplier-box(factor, body) = plain(
  scope: {
    s.derive("factor", factor)
    s.get("total", default: 0)
  },
  draw: (ctx, _, _, b) => [Box(x#ctx.factor, tot=#ctx.total): #b],
  body,
)

#let leaf(val) = managed(
  "leaf",
  scope: s.get("factor", default: 1),
  measure: (ctx, _) => (val * ctx.factor, val * ctx.factor),
  draw: (ctx, pub, view, _) => [#view],
  none,
)

// Nested draw-only inside a live measuring motif (tests `save-down: true`!)
#let section = managed(
  "section",
  scope: {
    s.put("accent", "emerald")
  },
  measure: (ctx, children) => {
    let sum = children.map(c => c.signal).sum(default: 0)
    (sum, sum)
  },
  draw: (ctx, pub, view, body) => [Sec(#view): #body],
  [
    #plain(
      scope: s.get("accent", default: "none"),
      draw: (ctx, _, _, _) => {
        assert(ctx.accent == "emerald", message: "nested draw-only missed parent put: " + repr(ctx))
        [Accent=#ctx.accent #metadata((accent: ctx.accent))<v2-accent>]
      },
      none,
    )
    #multiplier-box(10)[
      #leaf(2)
      #leaf(5)
    ]
  ],
)

#weave(
  max-passes: 4,
  injector: (ctx, payload) => {
    let total = payload.map(p => p.signal).sum(default: 0)
    (total: total)
  },
  [
    #summary-badge
    #section
    #plain(
      scope: s.get("total", default: 0),
      draw: (ctx, _, _, _) => {
        assert(ctx.total == 70, message: "expected total 70, got " + repr(ctx.total))
        [#metadata((ok: true, total: ctx.total))<v2-result>]
      },
      none,
    )
  ],
)
