// ==============================================================================
//  invoice-pro · Pure Loom v3 Wrapper (Zero Legacy Branches, 1-Pass Runtime!)
// ==============================================================================

#import "../../../engines/loom-v3/setup.typ" as _v3
#import "../../../loom/public/mutator.typ" as _mutator

#let loom-key = <invoice-pro:v3>
#let _inst = _v3.construct-loom(loom-key)

#let weave    = _inst.weave
#let motif    = _inst.motif
#let matcher  = _inst.matcher
#let schema   = _inst.schema
#let scope    = _inst.scope
#let agg      = _inst.agg
#let pre      = _inst.pre
#let post     = _inst.post
#let provider = _inst.provider
#let test     = _inst.test
#let debug    = _inst.debug

// Keep `loom.matcher` & `loom.mutator` namespace for existing utils/themes
#let loom = (
  matcher: matcher,
  mutator: _mutator,
  schema: schema,
  scope: scope,
  agg: agg,
  pre: pre,
  post: post,
  provider: provider,
  test: test,
  debug: debug,
)

/// Transparent context wrapper (`#apply(tax: tax.vat(7%))[ ... ]`).
/// Uses `schema: none` so children inherit their semantic parent (`LineItems`/`Bundle`) transparently,
/// while `label:` gives it a clear Dev/Graph/Tree name (e.g. `apply(tax)`) at 0% Release cost!
#let apply(..args, body) = {
  let named = args.named()
  let ops = named.pairs().map(((k, v)) => scope.put(k, v))
  let lbl = if named.len() > 0 { "apply(" + named.keys().join(", ") + ")" } else { "apply" }
  motif(label: lbl, scope: scope.build(..ops), body)
}

/// Evaluates inline modifier content passed to `item(modifier: discount(...))` in 1 pure pass.
#let eval-modifier-content(ctx, content, modifier-schema) = {
  let res = weave(
    max-passes: 1,
    inputs: ctx,
    motif(
      aggregate: {
        import agg: *
        many(modifier-schema, into: "mods")
      },
      measure: (_, kids) => (none, kids.mods),
      draw: (_, _, view, _) => metadata(view),
      content,
    ),
  )
  res.value
}
