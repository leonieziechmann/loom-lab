// Dedicated semantic unit test for engines/comemo-scope Bytecode-DSL features:
// - get (shallow, nested, default, into, sys.relative-id)
// - bind (self-only value)
// - put (static & source-driven child env)
// - derive (both static & auto inheritance)
// - drop (hide inherited keys from children while self can still read them)
// - from / from-store / compute value sources
// - local mini-fixpoint converging inside eval-box even when outer max-passes: 2
// - transparent auto-chunking (> 8 children preserving rel-id & order)
// - static demand propagation via ctx.sys.demand

#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<dsl-test>)
#let managed = loom.motif.managed
#let s = loom.scope

// 1. Test get, bind, put, derive, drop, from, compute, sys.relative-id
#let leaf = managed(
  "leaf",
  scope: {
    s.get("inherited")
    s.get("secret", default: "hidden")
    s.get("derived")
    s.get("computed")
    s.get("shared")
    s.get("sys", "relative-id", into: "rid")
    s.bind("tag", "leaf-self")
  },
  measure: (ctx, children) => {
    assert(ctx.inherited == "from-parent", message: "leaf inherited failed: " + repr(ctx))
    assert(ctx.secret == "hidden", message: "drop did not hide secret: " + repr(ctx))
    assert(ctx.derived == 20, message: "compute/put failed: " + repr(ctx))
    assert(ctx.computed == "ok:10", message: "compute failed: " + repr(ctx))
    assert(ctx.shared == 42, message: "derive failed: " + repr(ctx))
    assert(ctx.tag == "leaf-self", message: "bind failed: " + repr(ctx))
    assert(ctx.rid == 0, message: "sys.relative-id failed: " + repr(ctx))
    let sig = (id: ctx.rid, d: ctx.derived)
    (sig, sig)
  },
  draw: (ctx, public, view, body) => [Leaf(#view.id, #view.d)],
  none,
)

#let wrapper = managed(
  "wrapper",
  scope: {
    s.get("base", "num", into: "n", default: 0)
    s.get("secret", into: "seen-secret", default: none)
    s.put("inherited", "from-parent")
    s.drop("secret")
    s.derive("shared", 42)
    s.put("derived", s.compute(s.from("base", "num", default: 0), n => n * 2))
    s.put("computed", s.compute(s.from("base", "num", default: 0), n => "ok:" + str(n)))
  },
  measure: (ctx, children) => {
    assert(ctx.n == 10, message: "nested get failed: " + repr(ctx))
    assert(ctx.seen-secret == "top-secret", message: "self read of dropped key failed: " + repr(ctx))
    assert(ctx.shared == 42, message: "derive self failed: " + repr(ctx))
    (children.map(c => c.signal), children.len())
  },
  draw: (ctx, public, view, body) => [Wrap(#view): #body],
  leaf,
)

// 2. Test local mini-fixpoint (from-store) + transparent auto-chunking (> 8 children: 12 items!)
#let chain-item(idx, dep) = managed(
  "item",
  scope: {
    s.get("sys", "relative-id", into: "rid")
    if dep == none {
      s.get("offset", default: 0)
    } else {
      s.get("vals", str(dep), into: "prev", default: 0)
    }
  },
  measure: (ctx, children) => {
    let val = if dep == none { ctx.offset + 1 } else { ctx.prev + 1 }
    let r = (idx: idx, rel: ctx.rid, val: val)
    (r, r)
  },
  draw: (ctx, public, view, body) => [#view.idx=#view.val;],
  none,
)

#let local-fp-box = managed(
  "local-fp",
  scope: {
    s.put("vals", s.from-store(default: (:)))
    s.put("offset", s.from("root-off", default: 0))
  },
  measure: (ctx, children) => {
    // Verify auto-chunking (12 children > B=8) preserved exact order and rel-ids 0..11!
    assert(children.len() == 12, message: "chunking lost children: " + str(children.len()))
    let vals = (:)
    for (i, c) in children.enumerate() {
      assert(c.signal.idx == i, message: "order mismatch at " + str(i))
      assert(c.signal.rel == i, message: "rel-id mismatch at " + str(i) + ": got " + str(c.signal.rel))
      vals.insert(str(i), c.signal.val)
    }
    let total = vals.at("11", default: 0)
    // 3-tuple: (signal, view, next-local-store)
    (total, total, vals)
  },
  draw: (ctx, public, view, body) => [FP(#view): #body],
  // 12-step dependency chain (depth 12 -> converges INSIDE eval-box in 1 global pass!)
  range(12).map(i => chain-item(i, if i == 0 { none } else { i - 1 })).join(),
)

#let doc = managed(
  "root",
  scope: (),
  measure: (ctx, children) => {
    let fp = children.find(c => c.kind == "local-fp")
    assert(fp != none, message: "missing local-fp payload")
    assert(fp.signal == 112, message: "local fixpoint did not converge to 112, got " + repr(fp.signal))
    (fp.signal, fp.signal)
  },
  draw: (ctx, public, view, body) => [
    #body
    #metadata((ok: true, fp: view))<dsl-ok>
  ],
  [#wrapper #local-fp-box],
)

#let obs-motif = managed(
  "obs",
  scope: { s.get("base", "num", into: "n", default: 0) },
  measure: (ctx, children) => (ctx.n, ctx.n),
  draw: (ctx, public, view, body) => [#metadata((obs-n: view))<dsl-obs>],
  none,
)

#let injector(ctx, payload) = {
  let d = (loom.scope.demand)(ctx)
  assert(d != auto, message: "ctx.sys.demand should be static dict, got auto")
  assert("base" in d, message: "demand missing 'base': " + repr(d))
  assert("root-off" in d, message: "demand missing 'root-off': " + repr(d))
  assert("secret" in d, message: "demand missing 'secret': " + repr(d))
  assert("sys" not in d, message: "pure static sys.relative-id should not pollute demand: " + repr(d))
  (
    base: (num: 10),
    secret: "top-secret",
    root-off: 100,
    unused-noise: range(50),
  )
}

// Note max-passes: 2! Because local-fp has depth 12, it can ONLY converge to 112
// if local mini-fixpoint runs inside eval-box!
#let res = (loom.weave)(
  doc,
  injector: injector,
  max-passes: 2,
  observer: (obs-motif,),
)
#res.director
#res.observer.at(0)
