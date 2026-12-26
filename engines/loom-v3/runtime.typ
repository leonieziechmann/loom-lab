// ==============================================================================
//  Loom v3 · Comemo-First 4-Stage Runtime (`weave`) — Release & Dev Modes!
// ==============================================================================
// - `mode: "release"` (default): 100% pure Pass-2 Comemo-First fast path (0% Dev overhead!)
// - `mode: "dev"`: Full optional type-checking, Provenance tracking, non-invasive
//   Zero-Displacement X-Ray (`xray: "gutter" | "boxes" | "errors"`), and optional
//   in-PDF appendix report (`report: true | ("diagnostics", "graph", "tree", "health")`)!

#import "engine.typ"
#import "dev.typ"
#import "debug.typ" as m-debug

#let weave(
  key: <loom-v3>,
  injector: none,
  inputs: (:),
  provider: none,
  max-passes: 1,
  max-local-passes: 64,
  reorder: true,
  debug: false,
  mode: "release", // "release" | "dev"
  check: (:),
  xray: "none",    // "none" | "gutter" | "boxes" | "errors"
  report: false,   // false | true | array of section names
  xray-margins: (left: 22mm, right: 34mm, top: 16mm, bottom: 16mm),
  doc,
) = {
  // === DEV / X-RAY / REPORT / PROVIDER PATH ===
  if mode == "dev" or provider != none or xray != "none" or report != false {
    let trace = dev.evaluate(
      doc,
      key: key,
      inputs: inputs,
      provider: provider,
      check: check,
      reorder: reorder,
      max-local-passes: max-local-passes,
      xray: xray,
    )
    let out = if xray != "none" {
      m-debug.xray-page(
        mode: xray,
        margin-left: xray-margins.at("left", default: 22mm),
        margin-right: xray-margins.at("right", default: 34mm),
        margin-top: xray-margins.at("top", default: 16mm),
        margin-bottom: xray-margins.at("bottom", default: 16mm),
        trace.content,
      )
    } else {
      trace.content
    }
    if report != false {
      let secs = if type(report) == array { report } else { ("diagnostics", "graph", "tree", "health") }
      return out + m-debug.report(trace, sections: secs, page-break: true)
    }
    return out
  }

  // === RELEASE FAST-PATH (100% UNTOUCHED PASS-2 COMEMO-FIRST SPEED!) ===
  let tree = engine.preprocess(doc, key, reorder: reorder, debug: debug)

  let induced = tree.induced
  let seen-channels = (:)
  if tree.has-pre {
    (induced, seen-channels) = engine.run-pre-root(induced)
  }

  let passes = if max-passes < 1 { 1 } else { max-passes }
  let inj-ctx = inputs + (demand: tree.demand)
  let payload = ()
  let state = none
  let post-recs = ()
  let prev-root = none
  let final-env = inputs
  let prev-inj = none

  for i in range(passes) {
    let inj = if injector == none { (:) } else { injector(inj-ctx, payload) }
    let env = if inj.len() == 0 { inputs } else { inputs + inj }
    final-env = env

    if i > 0 and inj == prev-inj { break }

    let (new-payload, new-state, new-prec, next-root) = if tree.live {
      engine.eval-root(induced, env, max-local-passes, prev-root)
    } else {
      ((), none, (), none)
    }
    state = new-state
    post-recs = new-prec
    prev-root = next-root

    if i == 0 and (injector == none or tree.demand.len() == 0) { break }
    if i > 0 and new-payload == payload { break }
    prev-inj = inj
    payload = new-payload
  }

  let root-post = if tree.post-reqs.len() > 0 {
    engine._build-post-bank(tree.post-reqs, payload, post-recs, none, none, seen-channels)
  } else {
    (:)
  }

  engine.construct-root(tree.skeleton, state, if tree.draw-only { final-env } else { none }, root-post)
}
