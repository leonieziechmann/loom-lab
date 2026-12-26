// ==============================================================================
//  Exp 011 · Complete Feature Verification Suite for `engines/loom-v3/`
// ==============================================================================
// Tests every Loom v3 feature + fixes from `LEARNINGS.md` Befund 19:
//   1. 3-level `scope.get("a", "b", "c", into: auto)` nested dict reconstruction
//   2. `agg.sum` + `agg.max` with associative B=8 `draw: none` chunk pre-folding (30 items!)
//   3. `agg.only(...)` upward field projection
//   4. `pre.counter(per: Klausur)` + `post.ancestor` + `post.all` (1 Pass!)
//   5. `pre.seen` + `post.seen-list`
//   6. `post.one` peer broadcast (invoice-pro pattern: 1 Pass, 0 injector!)
//   7. `post.scan` (`before`/`after`/`final`/`min`)
//   8. Pure `draw-only` lazy motif
//   9. `debug: true` schema field & parent validation

#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, post, motif, weave

// --- Test 1: 3-level `scope.get` + associative B=8 chunk pre-folding + `post.one` ---
#let Root  = schema.schema("root",  sum-val: int, max-val: int, deep-ok: bool)
#let Group = schema.schema("group", parents: "root", sum-val: int, max-val: int)
#let Leaf  = schema.schema("leaf",  parents: "group", v: int, desc: str)
#let Peer  = schema.schema("peer",  parents: "root")

#let t1 = weave(
  inputs: (a: (b: (c: 42))),
  debug: true,
  motif(
    schema: Root,
    scope: scope.build(scope.get("a", "b", "c")),
    aggregate: agg.build(agg.one(Group, optional: false, into: "g")),
    measure: (ctx, kids) => ((sum-val: kids.g.sum-val, max-val: kids.g.max-val, deep-ok: ctx.a.b.c == 42),),
    draw: (_, pub, _, body) => [
      #body
      #metadata(pub)<t1-root>
    ],
    [
      #motif(
        schema: Peer,
        post: post.build(post.one(Group, field: "sum-val", scope: Root, into: "g-sum")),
        draw: (ctx, _, _, _) => [#metadata(ctx.g-sum)<t1-peer>],
        none,
      )
      #motif(
        schema: Group,
        aggregate: agg.build(
          agg.sum(Leaf, "v", into: "s"),
          agg.max(Leaf, "v", into: "m"),
        ),
        measure: (_, kids) => ((sum-val: kids.s, max-val: kids.m),),
        {
          // 30 draw:none leaves -> triggers balanced B=8 data chunking + associative pre-folding!
          for i in range(1, 31) {
            motif(schema: Leaf, measure: (_, _) => ((v: i, desc: "item-" + str(i)),), none)
          }
        },
      )
    ],
  ),
)

// --- Test 2: Klausur (`pre.counter` + `agg.sum` + `post.ancestor` + `post.all` + `pre.seen` + `post.seen-list`) ---
#let Klausur = schema.schema("klausur", total: int)
#let Aufgabe = schema.schema("aufgabe", parents: "klausur", nr: int, pts: int, first-tag: bool)
#let Teil    = schema.schema("teil",    parents: "aufgabe", pts: int)
#let Deck    = schema.schema("deck",    parents: "klausur")

#let t2 = weave(
  debug: true,
  motif(
    schema: Klausur,
    aggregate: agg.build(agg.sum(Aufgabe, "pts", into: "tot")),
    measure: (_, kids) => ((total: kids.tot),),
    draw: (_, pub, _, body) => [#body],
    [
      #motif(
        schema: Deck,
        post: post.build(
          post.ancestor(Klausur, field: "total", into: "tot"),
          post.all(Aufgabe, scope: Klausur, into: "aufgaben"),
          post.seen-list("tags", into: "used-tags"),
        ),
        draw: (ctx, _, _, _) => [#metadata((tot: ctx.tot, aufgaben: ctx.aufgaben, used-tags: ctx.used-tags))<t2-deck>],
        none,
      )
      #motif(
        schema: Aufgabe,
        pre: pre.build(pre.counter(Aufgabe, per: Klausur, into: "nr"), pre.seen("tags", "DP", into: "first")),
        aggregate: agg.build(agg.sum(Teil, "pts", into: "pts")),
        post: post.build(post.ancestor(Klausur, field: "total", into: "ktot")),
        measure: (ctx, kids) => ((nr: ctx.nr, pts: kids.pts, first-tag: ctx.first),),
        draw: (ctx, pub, _, _) => [#metadata((nr: pub.nr, ktot: ctx.ktot))<t2-a1>],
        [
          #motif(schema: Teil, measure: (_, _) => ((pts: 4),), none)
          #motif(schema: Teil, measure: (_, _) => ((pts: 6),), none)
        ],
      )
      #motif(
        schema: Aufgabe,
        pre: pre.build(pre.counter(Aufgabe, per: Klausur, into: "nr"), pre.seen("tags", "DP", into: "first")),
        aggregate: agg.build(agg.sum(Teil, "pts", into: "pts")),
        measure: (ctx, kids) => ((nr: ctx.nr, pts: kids.pts, first-tag: ctx.first),),
        [#motif(schema: Teil, measure: (_, _) => ((pts: 15),), none)],
      )
    ],
  ),
)

// --- Test 3: `post.scan` (`after`/`final`/`min`) ---
#let Ledger = schema.schema("ledger", n: int)
#let Entry  = schema.schema("entry",  parents: "ledger", id: str, delta: int)

#let t3 = weave(
  debug: true,
  motif(
    schema: Ledger,
    aggregate: agg.build(agg.many(Entry, into: "es")),
    post: post.build(
      post.scan(Entry, "delta", init: 100, read: "final", scope: Ledger, into: "end"),
      post.scan(Entry, "delta", init: 100, read: "min",   scope: Ledger, into: "low"),
    ),
    measure: (_, kids) => ((n: kids.es.len()),),
    draw: (ctx, _, _, body) => [
      #body
      #metadata((end: ctx.end, low: ctx.low))<t3-ledger>
    ],
    [
      #motif(schema: Entry, id: "e1", post: post.build(post.scan(Entry, "delta", init: 100, read: "after", scope: Ledger, into: "bal")), measure: (_, _) => ((id: "e1", delta: 50),), draw: (ctx, _, _, _) => [#metadata(ctx.bal)<t3-e1>], none)
      #motif(schema: Entry, id: "e2", post: post.build(post.scan(Entry, "delta", init: 100, read: "after", scope: Ledger, into: "bal")), measure: (_, _) => ((id: "e2", delta: -180),), draw: (ctx, _, _, _) => [#metadata(ctx.bal)<t3-e2>], none)
      #motif(schema: Entry, id: "e3", post: post.build(post.scan(Entry, "delta", init: 100, read: "after", scope: Ledger, into: "bal")), measure: (_, _) => ((id: "e3", delta: 70),), draw: (ctx, _, _, _) => [#metadata(ctx.bal)<t3-e3>], none)
    ],
  ),
)

#t1
#t2
#t3
