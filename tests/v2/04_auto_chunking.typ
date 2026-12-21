// v2-04: Transparent B=8 auto-chunking across N = 1, 8, 9, 25, 80 children (1-, 2-, 3-level trees)
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-04>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed

#let item(i) = managed(
  "item",
  scope: s.get("mult", default: 1),
  measure: (ctx, _) => ((i: i, v: i * ctx.mult), i * ctx.mult),
  draw: (ctx, pub, view, body) => [[#i:#view]],
  none,
)

#let group(n) = managed(
  "grp-" + str(n),
  scope: (),
  measure: (ctx, children) => {
    assert(children.len() == n, message: "chunking changed count for n=" + str(n) + ": got " + str(children.len()))
    let sum = 0
    for (idx, c) in children.enumerate() {
      assert(c.signal.i == idx, message: "order mismatch at " + str(idx) + " for n=" + str(n))
      sum += c.signal.v
    }
    ((n: n, sum: sum), sum)
  },
  draw: (ctx, pub, view, body) => [G(#n)=#view: #body],
  // Include static separators + trailing content to test seq-assembler inside chunks!
  [Start-] + range(n).map(i => item(i) + [-]).join() + [End],
)

#let root = managed(
  "root",
  scope: (),
  measure: (ctx, children) => {
    let res = children.map(c => (str(c.signal.n), c.signal.sum)).to-dict()
    (res, res)
  },
  draw: (ctx, pub, view, body) => {
    // sum(0..n-1) * 3
    for n in (1, 8, 9, 25, 80) {
      let exp = calc.quo(n * (n - 1), 2) * 3
      assert(view.at(str(n)) == exp, message: "wrong sum for n=" + str(n))
    }
    [#body #metadata((ok: true, sums: view))<v2-result>]
  },
  (1, 8, 9, 25, 80).map(group).join(),
)

#weave(
  inputs: (mult: 3),
  injector: (ctx, _) => (:),
  root,
)
