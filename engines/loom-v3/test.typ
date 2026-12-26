// ==============================================================================
//  Loom v3 · Test Harness & Storybook Preview (`test.run`, `test.expect-error`)
// ==============================================================================
// Executes any motif or subtree in isolation with a composable `provider`,
// returning structured `(public, view, content, diagnostics, trace)` for unit
// assertions and negative schema tests!

#import "dev.typ"
#import "provider.typ" as m-prov

/// Evaluates `target` under `prov` (a `provider.define(...)` or `none`) in Dev mode
/// with `on-error: "collect"`, returning `(public, view, content, diagnostics, trace)`.
#let run(
  prov,
  target,
  key: auto,
  inputs: (:),
  check: (:),
  reorder: true,
) = {
  let merged-check = check + (on-error: "collect")
  let trace = dev.evaluate(
    target,
    key: key,
    inputs: inputs,
    provider: prov,
    check: merged-check,
    reorder: reorder,
    xray: "none",
  )
  (
    public: trace.public,
    view: trace.view,
    content: trace.content,
    diagnostics: trace.diagnostics,
    errors: trace.diagnostics.filter(d => d.severity == "error"),
    warnings: trace.diagnostics.filter(d => d.severity == "warning"),
    trace: trace,
  )
}

/// Renders a component directly inside a documentation/Storybook PDF using a provider!
#let render(
  prov,
  target,
  key: auto,
  inputs: (:),
  check: (:),
  xray: "none",
) = {
  let trace = dev.evaluate(
    target,
    key: key,
    inputs: inputs,
    provider: prov,
    check: check + (on-error: "collect"),
    xray: xray,
  )
  trace.content
}

/// Asserts that `result` (from `test.run`) has ZERO errors.
#let expect-ok(result) = {
  let errs = result.errors
  assert(
    errs.len() == 0,
    message: "test.expect-ok failed with " + str(errs.len()) + " error(s):\n"
      + errs.map(e => "  - [" + e.code + "] " + e.path + ": " + e.title + " (expected " + e.expected + ", got " + e.actual + ")").join("\n"),
  )
}

/// Asserts that `result` contains at least one diagnostic matching `code`, optional `at`, and `contains`.
#let expect-error(result, code: none, at: none, contains: none, severity: none) = {
  let matched = result.diagnostics.filter(d => {
    if code != none and d.code != code { return false }
    if severity != none and d.severity != severity { return false }
    if at != none and not d.path.contains(at) and d.schema != at { return false }
    if contains != none {
      let blob = d.path + " " + d.title + " " + d.expected + " " + d.actual + " " + d.origin + " " + d.fix
      if not blob.contains(contains) { return false }
    }
    true
  })
  assert(
    matched.len() > 0,
    message: "test.expect-error did not match (code=" + repr(code) + ", at=" + repr(at) + ", contains=" + repr(contains) + ").\nActual diagnostics:\n"
      + if result.diagnostics.len() == 0 { "  (none)" } else {
        result.diagnostics.map(d => "  - [" + d.code + "/" + d.severity + "] " + d.path + ": " + d.title).join("\n")
      },
  )
  matched.first()
}
