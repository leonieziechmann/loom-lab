// ==============================================================================
//  Loom v3 · Key-Capturing Setup + Full Dev-QoL Exports (Zero `Func::with`!)
// ==============================================================================

#import "runtime.typ"
#import "matcher.typ" as m-matcher
#import "schema.typ" as m-schema
#import "scope.typ" as m-scope
#import "agg.typ" as m-agg
#import "pre.typ" as m-pre
#import "post.typ" as m-post
#import "provider.typ" as m-provider
#import "test.typ" as m-test
#import "debug.typ" as m-debug

#let _e-scope = m-scope.empty
#let _e-agg   = m-agg.empty
#let _e-pre   = m-pre.empty
#let _e-post  = m-post.empty

#let construct-loom(key) = (
  weave: (
    injector: none,
    inputs: (:),
    provider: none,
    max-passes: 1,
    max-local-passes: 64,
    reorder: true,
    debug: false,
    mode: "release",
    check: (:),
    xray: "none",
    report: false,
    xray-margins: (left: 22mm, right: 34mm, top: 16mm, bottom: 16mm),
    doc,
  ) => runtime.weave(
    key: key,
    injector: injector,
    inputs: inputs,
    provider: provider,
    max-passes: max-passes,
    max-local-passes: max-local-passes,
    reorder: reorder,
    debug: debug,
    mode: mode,
    check: check,
    xray: xray,
    report: report,
    xray-margins: xray-margins,
    doc,
  ),
  motif: (
    schema: none,
    id: none,
    label: none,
    pre: _e-pre,
    scope: _e-scope,
    aggregate: _e-agg,
    post: _e-post,
    measure: none,
    draw: none,
    body,
  ) => [#metadata((
    __v3: true,
    schema: schema,
    kind: m-schema.schema-name(schema),
    id: id,
    label: label,
    pre: if type(pre) == dictionary and "__pre" in pre { pre } else { m-pre.build(pre) },
    scope: scope,
    agg: if type(aggregate) == dictionary and "__agg" in aggregate { aggregate } else { m-agg.build(aggregate) },
    post: if type(post) == dictionary and "__post" in post { post } else { m-post.build(post) },
    measure: measure,
    draw: draw,
    body: body,
  ))#key],
  matcher: m-matcher,
  schema: m-schema,
  scope: m-scope,
  agg: m-agg,
  pre: m-pre,
  post: m-post,
  // Real Typst Modules (supports clean dot-call syntax; `test.run`, `debug.report`,
  // and `provider.child` auto-detect any package `key` via `key: auto`!)
  provider: m-provider,
  test: m-test,
  debug: m-debug,
  loom-v3: true,
)

#let default-loom = construct-loom(<loom-v3>)
#let weave    = default-loom.weave
#let motif    = default-loom.motif
#let matcher  = m-matcher
#let schema   = m-schema
#let scope    = m-scope
#let agg      = m-agg
#let pre      = m-pre
#let post     = m-post
#let provider = m-provider
#let test     = m-test
#let debug    = m-debug
