// ==============================================================================
//  Loom v3 · Pre-Compiled Stage-1 `pre` DSL (Before Intertwine + WCC Reordering!)
// ==============================================================================
// Pre-computes `needed-keys` (sibling link targets) and `has-ops` flags once at
// build time so Phase 0 skips unused features in O(1)!

#import "schema.typ": schema-name

#let counter(sch, per: none, into: "nr") = (
  (op: "counter", kind: schema-name(sch), per: if per == none { none } else { schema-name(per) }, into: into),
)

#let seen(channel, key, into: "first") = (
  (op: "seen", channel: channel, key: key, into: into),
)

/// Declares dependency on a single sibling/peer's `intertwine` result.
/// Activates Comemo-First WCC-Merkle Reordering in the owning container!
#let link(sch, target-id, field: none, into: "linked", default: none) = (
  (op: "link", kind: schema-name(sch), target: target-id, field: field, into: into, default: default),
)

/// Declares dependencies on multiple sibling/peer `target-ids` (e.g., CPM predecessors).
#let links(sch, target-ids, field: none, into: "linked", default: none) = (
  (op: "links", kind: schema-name(sch), targets: target-ids, field: field, into: into, default: default),
)

#let edges(channel, from: (), to: ()) = {
  let fs = if type(from) == array { from } else if from == none { () } else { (from,) }
  let ts = if type(to) == array { to } else if to == none { () } else { (to,) }
  ((op: "edges", channel: channel, from: fs, to: ts),)
}

#let compute(..args, into: none) = {
  let pos = args.pos()
  assert(pos.len() >= 2 and type(pos.last()) == function, message: "pre.compute expects (..ops, fn, into: name)")
  assert(into != none, message: "pre.compute requires `into: \"key\"`")
  let srcs = ()
  for item in pos.slice(0, -1) {
    if type(item) == array { srcs += item } else { srcs.push(item) }
  }
  ((op: "compute", sources: srcs, fn: pos.last(), into: into),)
}

#let empty = (
  __pre: true,
  ops: (),
  links: (),
  needed-keys: (),
  has-ops: false,
  has-links: false,
)

#let build(..args) = {
  let ops = ()
  let link-ops = ()
  let needed = ()
  let has-non-link-ops = false

  for item in args.pos() {
    if item == none { continue }
    let list = if type(item) == array { item } else { (item,) }
    for op in list {
      if op == none { continue }
      if op.op == "link" {
        if op.target != none {
          link-ops.push(op)
          let tk = op.kind + ":" + str(op.target)
          if tk not in needed { needed.push(tk) }
        }
      } else if op.op == "links" {
        if op.targets.len() > 0 {
          link-ops.push(op)
          for t in op.targets {
            let tk = op.kind + ":" + str(t)
            if tk not in needed { needed.push(tk) }
          }
        }
      } else {
        ops.push(op)
        has-non-link-ops = true
      }
    }
  }
  if not has-non-link-ops and link-ops.len() == 0 { return empty }
  (
    __pre: true,
    ops: ops,
    links: link-ops,
    needed-keys: needed,
    has-ops: has-non-link-ops,
    has-links: link-ops.len() > 0,
  )
}
