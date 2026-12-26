// ==============================================================================
//  Loom v3 · Composable Provider Pattern (Testing & Component Previews)
// ==============================================================================
// Lets package authors supply synthetic data for ALL 4 Loom v3 channels:
//   - Downward `scope` context + simulated parent/ancestors
//   - Upward synthetic child signals (`provider.child(Item, (...))`)
//   - Lateral sibling links & pre-state (`p.link`, `p.pre`)
//   - Post-stage broadcasts (`p.post(LineItems, (...))`)
// Validates mock payloads against the real Schemas by default (preventing
// silent mock drift — opt out with `raw: true` for negative tests).

#import "provider-rules.typ" as rules
#import "schema.typ": schema-name
#import "matcher.typ" as m

#let _deep-merge(a, b) = {
  if type(a) != dictionary or type(b) != dictionary { return b }
  let out = a
  for (k, v) in b {
    if k in out and type(out.at(k)) == dictionary and type(v) == dictionary {
      out.insert(k, _deep-merge(out.at(k), v))
    } else {
      out.insert(k, v)
    }
  }
  out
}

#let _compile-provider(name, raw-rules) = {
  let parent-schema = none
  let parent-kind = none
  let ancestors = ()
  let ctx = (:)
  let links = ()
  let pre-counters = (:)
  let pre-seen = (:)
  let posts = ()
  let children = ()

  for rl in raw-rules {
    if rl == none { continue }
    let op = rl.op
    if op == "parent" {
      parent-schema = rl.schema
      parent-kind = rl.kind
      ancestors = rl.ancestors
    } else if op == "scope" {
      ctx = _deep-merge(ctx, rl.values)
    } else if op == "link" {
      links.push(rl)
    } else if op == "pre" {
      pre-counters = pre-counters + rl.counters
      pre-seen = pre-seen + rl.seen
    } else if op == "post" {
      posts.push(rl)
    } else if op == "child" {
      children.push(rl)
    } else {
      panic("provider `" + name + "`: unknown rule op `" + repr(op) + "`")
    }
  }

  (
    __provider: true,
    name: name,
    rules: raw-rules,
    parent-schema: parent-schema,
    parent-kind: parent-kind,
    ancestors: ancestors,
    scope-env: ctx,
    links: links,
    pre-counters: pre-counters,
    pre-seen: pre-seen,
    posts: posts,
    children: children,
  )
}

#let define(name, ..body) = {
  let raw = ()
  for item in body.pos() {
    if item == none { continue }
    if type(item) == array { raw += item } else { raw.push(item) }
  }
  _compile-provider(name, raw)
}

#let empty = _compile-provider("empty", ())

#let compose(..presets) = {
  let raw = ()
  let names = ()
  for pr in presets.pos() {
    if pr != none and type(pr) == dictionary and "__provider" in pr {
      raw += pr.rules
      names.push(pr.name)
    }
  }
  _compile-provider(names.join(" + "), raw)
}

/// Validates all non-`raw` synthetic mock signals in a provider against their declared Schemas.
#let validate-provider(prov) = {
  if prov == none or type(prov) != dictionary or "__provider" not in prov { return () }
  let errs = ()
  let check-entry(kind-label, entry) = {
    if entry.raw { return () }
    let sch = entry.schema
    if sch == none or type(sch) != dictionary or "__schema" not in sch { return () }
    let pr = sch.at("__public", default: none)
    if pr == none { return () }
    let ex = m.explain(
      entry.signal,
      pr.pattern,
      path: "provider." + kind-label + "(" + sch.__name + ")",
      strict: false,
      partial: entry.at("partial", default: false),
    )
    ex.map(e => (
      code: "provider-mock-mismatch",
      severity: "error",
      node-id: "provider:" + prov.name,
      path: "provider(" + prov.name + ") > " + e.path,
      schema: sch.__name,
      title: "Synthetic `" + kind-label + "` payload violates schema `" + sch.__name + "`",
      expected: e.expected,
      actual: e.actual,
      origin: "provider `" + prov.name + "` (pass `raw: true` to bypass for negative tests)",
      fix: "Update mock payload in `" + prov.name + "` to match `" + sch.__name + "`'s `r.public(...)` contract.",
    ))
  }
  for e in prov.links    { errs += check-entry("link", e) }
  for e in prov.posts    { errs += check-entry("post", e) }
  for e in prov.children { errs += check-entry("child", e) }
  errs
}

/// Emits a lightweight synthetic child motif directly inside a container's body!
/// Example:
///   bundle("Workshop")[
///     #provider.child(Item, (name: "Beratung", total: decimal("200"), tax: tax-19))
///   ]
#let child(sch, signal, id: none, key: <loom-v3>, raw: false, partial: false) = {
  let k = schema-name(sch)
  [#metadata((
    __v3: true,
    __synthetic: true,
    __raw: raw,
    __partial: partial,
    schema: sch,
    kind: k,
    id: id,
    label: none,
    pre: (__pre: true, ops: (), links: (), needed-keys: (), has-ops: false, has-links: false),
    scope: (__scope: true, self-ops: (), put-ops: (), watch: (:), shadowed: (), uses-store: false, raw-self: true, compiled-watch: none),
    agg: (__agg: true, ops: (), kinds: (), single-kind: none, associative: false, fold-ops: (), only-by-kind: none),
    post: (__post: true, ops: (), reqs: (:), keys: (), has-scan: false),
    measure: (_, _) => (signal, signal),
    draw: none,
    body: none,
  ))#key]
}
