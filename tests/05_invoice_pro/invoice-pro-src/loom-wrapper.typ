// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [invoice-pro · angepasst]
//  Section : Anhang D.2 (Testdokument 05)
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../../active_engine.typ" as _engine-loom
#import "../../../loom/public/matcher.typ" as _matcher
#import "../../../loom/public/mutator.typ" as _mutator
#import "../../../loom/public/query.typ" as _query
#import "../../../loom/public/frame.typ" as _frame

#let loom-key = <invoice-pro:0.4.0>
#let _inst = _engine-loom.construct-loom(loom-key)
#let v2 = _inst.at("comemo-scope", default: false)
#let sc = if v2 { _inst.scope } else { none }

// Engine-agnostic utility namespace (preserves legacy imports on v0.1.1/escalating)
#let loom = if v2 {
  (
    matcher: _matcher,
    mutator: _mutator,
    query: _query,
    frame: _frame,
    scope: sc,
    comemo-scope: true,
  )
} else {
  _engine-loom
}

// The Engine
#let weave = _inst.weave

// The Component Constructors
#let managed-motif = _inst.motif.managed
#let motif = _inst.motif.plain
#let compute-motif = if v2 {
  (name: none, scope: sc.empty, measure: none, body) => {
    let m = if measure == none { none } else { (ctx, ch) => (measure(ctx, ch), none) }
    if name == none {
      motif(scope: scope, measure: m, body)
    } else {
      managed-motif(name, scope: scope, measure: m, body)
    }
  }
} else {
  _inst.motif.compute
}
#let content-motif = if v2 {
  (scope: sc.empty, draw: none, ..body) => {
    let d = if draw == none { none } else { (ctx, _, _, b) => draw(ctx, b) }
    motif(scope: scope, draw: d, body.pos().first(default: none))
  }
} else {
  _inst.motif.content
}
#let data-motif = if v2 {
  (name, scope: sc.empty, measure: none) => {
    let m = if measure == none { none } else { (ctx, _) => (measure(ctx), none) }
    managed-motif(name, scope: scope, measure: m, none)
  }
} else {
  _inst.motif.data
}

// Prebuild Motifs & Compatibility Helpers
#let debug = if v2 { (.., body) => body } else { _inst.prebuild-motif.debug }

#let apply(..args, body) = if v2 {
  let ops = args.named().pairs().map(((k, v)) => (sc.put)(k, v))
  motif(scope: (sc.build)(..ops), body)
} else {
  compute-motif(
    scope: ctx => ctx + args.named(),
    measure: (_, children) => children,
    body,
  )
}

#let assert-direct-parent(ctx, ..parents) = if v2 {
  let kinds = parents.pos()
  let parent = ctx.at("__parent", default: none)
  assert(
    parent in kinds,
    message: "Component requires a direct parent of kind "
      + kinds.map(k => "`" + k + "`").join(", ", last: " or ")
      + ".",
  )
} else {
  _engine-loom.guards.assert-direct-parent(ctx, ..parents)
}

#let make-frame(kind, ctx, signal) = if v2 {
  (type: "frame", kind: kind, signal: signal)
} else {
  _engine-loom.frame.new(
    kind: kind,
    key: _engine-loom.path.current(ctx),
    path: _engine-loom.path.get(ctx),
    signal: signal,
  )
}

#let eval-content-signals(ctx, content, parent: "line-items") = if v2 {
  let res = weave(
    max-passes: 1,
    inputs: ctx + (__parent: parent),
    motif(
      measure: (_, ch) => (none, ch),
      draw: (_, _, view, _) => metadata(view),
      content,
    ),
  )
  res.value
} else {
  let (_, frames) = _engine-loom.core.intertwine(
    key: loom-key,
    _engine-loom.path.append(ctx, parent),
    content,
  )
  frames
}
