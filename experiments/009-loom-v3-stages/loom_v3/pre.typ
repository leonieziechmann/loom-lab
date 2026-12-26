// ==============================================================================
//  Loom v3 Prototype · Stage 1 `pre` Signals (Before Intertwine!)
// ==============================================================================
// Runs in 1 pass over the AST before `intertwine`:
//   - `pre.counter(Schema, per: ..., into:)` : 1-based counter (P4 -> resolves P3!)
//   - `pre.seen(name, key, into:)`           : First-Use tracker across entire doc (P4!)
//   - `pre.link(Schema, target-id, into:)`   : Declares a sibling/cross link for Pre-Guided Reordering!
//   - `pre.edges(name, from:, to:)`          : Static bidirectional edge registry (incoming/outgoing!)
//   - `pre.compute(..ops, fn, into:)`        : Free Typst transform over declared pre-signals!

#import "schema.typ": schema-name

#let counter(sch, per: none, into: "nr") = (
  (op: "counter", kind: schema-name(sch), per: if per == none { none } else { schema-name(per) }, into: into),
)

#let seen(channel, key, into: "first") = (
  (op: "seen", channel: channel, key: key, into: into),
)

/// Declares that this motif depends on the `intertwine` result of sibling/peer `target-id` of `sch`.
/// When `reorder: true`, the parent container evaluates `target-id` BEFORE this motif in 1 pass
/// and injects its `public` (or `field`) into `from-link(into)`!
#let link(sch, target-id, field: none, into: "linked", default: none) = (
  (op: "link", kind: schema-name(sch), target: target-id, field: field, into: into, default: default),
)

/// Declares dependencies on multiple sibling/peer `target-ids` (e.g. CPM task predecessors).
/// Injects an array of resolved values (same order as `target-ids`) into `from-link(into)`.
#let links(sch, target-ids, field: none, into: "linked", default: none) = (
  (op: "links", kind: schema-name(sch), targets: target-ids, field: field, into: into, default: default),
)

/// Static edge announcement (gives O(1) backlinks / successors for CPM & Traceability).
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

#let empty = (__pre: true, ops: (), links: ())

#let build(..args) = {
  let ops = ()
  let links = ()
  for item in args.pos() {
    if item == none { continue }
    let list = if type(item) == array { item } else { (item,) }
    for op in list {
      if op == none { continue }
      ops.push(op)
      if op.op == "link" and op.target != none { links.push(op) }
      if op.op == "links" and op.targets.len() > 0 { links.push(op) }
    }
  }
  if ops.len() == 0 { return empty }
  (__pre: true, ops: ops, links: links)
}
