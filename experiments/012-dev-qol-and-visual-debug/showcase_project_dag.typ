// ==============================================================================
//  Exp 012 · Project Planner DAG Showcase (WCC Clusters + Live Cycle + Dangling Link)
// ==============================================================================
// Pure-Typst visualization of WCC clusters, acyclic 1-pass Kahn order,
// dangling link warning (`TP99`), and isolated live cycle (`TP10 <-> TP20`)!

#import "../../engines/loom-v3/setup.typ": schema, scope, agg, pre, motif, matcher, weave

#set page(paper: "a4", margin: (left: 22mm, right: 34mm, top: 16mm, bottom: 16mm))
#set text(size: 8.5pt, fill: rgb("#1e293b"))

#let m = matcher
#let Program = schema.schema("program", {
  import schema.rules as r
  r.root()
  r.children("subproject")
})

#let Subproject = schema.schema("subproject", {
  import schema.rules as r
  r.parents(Program)
  r.id(required: true, pattern: m.where(str, s => s.starts-with("TP"), label: "TP*"))
  r.public((
    id: str,
    start: int,
    duration: m.where(int, d => d >= 0, label: ">= 0"),
  ), strict: true)
})

#let sp(id, name, dur, after: none) = motif(
  schema: Subproject,
  id: id,
  pre: if after != none { pre.build(pre.link(Subproject, after, field: "duration", into: "offset", default: 0)) } else { pre.empty },
  measure: (ctx, _) => {
    let off = ctx.at("offset", default: 0)
    let r = (id: id, start: off, duration: off + dur)
    (r, r)
  },
  draw: (_, _, view, _) => block(
    width: 100%, below: 5pt, fill: rgb("#f8fafc"), stroke: 0.5pt + rgb("#cbd5e1"), radius: 4pt, inset: 6pt,
  )[
    *#id: #name* #h(1fr) Tag #(view.start + 1)–#view.duration (#(view.duration - view.start) Tage)#if after != none [ · nach #raw(after)]
  ],
  none,
)

#let doc = motif(
  schema: Program,
  id: "Launch-2026",
  aggregate: agg.build(agg.many(Subproject, only: ("id", "duration"), into: "sps")),
  measure: (_, kids) => (none, kids.sps),
  draw: (_, _, view, body) => [
    = Projektplan · Launch 2026
    Gesamtdauer: *#view.map(x => x.duration).fold(0, calc.max) Tage* über #view.len() Teilprojekte.
    #v(6pt)
    #body
  ],
  [
    // Unlinked subprojects (stay in Windowed-8 chunks!)
    #sp("TP1", "Branding & Typografie", 6)
    #sp("TP2", "Recht & Datenschutz", 4)
    // Acyclic Forward-Link Chain (WCC #1: TP7 -> TP3 -> TP12!)
    #sp("TP12", "Rollout & Release", 5, after: "TP3")
    #sp("TP3", "Integrationstest", 8, after: "TP7")
    #sp("TP7", "Kern-Architektur", 10)
    // Live Cycle while typing (WCC #2: TP10 <-> TP20 -> isolated local fixpoint!)
    #sp("TP10", "API-Vertrag", 4, after: "TP20")
    #sp("TP20", "SDK-Generator", 5, after: "TP10")
    // Dangling Link typo (TP99 does not exist!)
    #sp("TP8", "Dokumentation", 3, after: "TP99")
  ],
)

#weave(
  mode: "dev",
  xray: "gutter",
  report: ("diagnostics", "graph", "tree", "health"),
  doc,
)
