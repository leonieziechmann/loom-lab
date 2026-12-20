// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [benchmark] [neu]
//  Section : Abschnitt 5.1, Abschnitt 7.2, Anhang D.4
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Not an engine: counts the nodes a pass visits (hardware-independent metric
 * of thesis sections 5.1 and 7.2). code/scripts/node_counts.py compiles the
 * tests through a private copy of code/ whose active_engine.typ points
 * here. `weave` does not evaluate the document; it emits
 * `metadata((nodes, motifs, induced, lazy, skeleton, skeleton-demand)) <node-counts>`:
 *
 *   nodes            content nodes one pass of the v0.1.1 traversal
 *                    (current-release) visits: every content node, motifs with
 *                    their body (N in chapter 4)
 *   motifs           motif nodes among them
 *   induced          entries of the induced subgraph G_ind that a measure pass
 *                    of the engine family visits (kind-0 entries reached through
 *                    kind-0 entries of code/pipeline/transducer.typ)
 *   lazy             lazy entries (measure-less drawing motifs of kinds 2 and 3)
 *                    and the entries below them: the completion step of
 *                    state-tree (escalating evaluates kind 3 in its rounds)
 *   skeleton         nodes of the folded skeleton T_fold (mode "fold": steps
 *                    1-3), which the draw pass of state-tree and escalating visits
 *   skeleton-demand  nodes of the skeleton T_rm of remeasure (mode "demand":
 *                    steps 1-2 plus the demand rule), which its draw pass visits
 *
 * The motif primitives are those of the engine state-tree (the same as in
 * loom), so the documents are built exactly as for the engines. Like an
 * engine's setup.typ, this file re-exports everything of that setup (e.g.
 * `matcher`, which invoice-pro imports through active_engine.typ).
 */
#import "../../engines/state-tree/setup.typ": *
#import "../../engines/state-tree/setup.typ" as base
#import "../../pipeline/transducer.typ" as tr

// (nodes, motifs) of one v0.1.1 pass. Loops instead of `.map` keep the
// recursion at one call frame per content level.
#let _count-full(node, key) = {
  if node == none or type(node) != content { return (0, 0) }
  if node.func() == metadata and node.has("label") and node.label == key {
    let v = node.value
    if type(v) == dictionary and v.at("type", default: none) == "component" {
      let (n, m) = _count-full(v.body, key)
      return (n + 1, m + 1)
    }
  }
  if node.has("children") {
    let (n, m) = (1, 0)
    for c in node.children {
      let (cn, cm) = _count-full(c, key)
      n += cn
      m += cm
    }
    return (n, m)
  }
  if node.has("body") {
    let (n, m) = _count-full(node.body, key)
    return (n + 1, m)
  }
  if node.has("child") {
    let (n, m) = _count-full(node.child, key)
    return (n + 1, m)
  }
  (1, 0)
}

// Kind-0 entries reached through kind-0 entries: what one measure pass visits.
#let _count-induced(level) = {
  let n = 0
  for e in level {
    if e != none and e.kind == 0 { n += 1 + _count-induced(e.children) }
  }
  n
}

#let _count-skeleton(a) = {
  if a == none { return 0 }
  if a.type == "motif" { return 1 + _count-skeleton(a.body) }
  if a.type == "container" {
    let n = 1
    for c in a.children { n += _count-skeleton(c) }
    return n
  }
  1
}

#let construct-loom(key) = {
  let l = base.construct-loom(key)
  l.insert("weave", (..args) => {
    let director = args.pos().last()
    let (nodes, motifs) = _count-full(director, key)
    let fold = tr.preprocess-tree(director, key: key, mode: "fold")
    let demand = tr.preprocess-tree(director, key: key, mode: "demand")
    [#metadata((
        nodes: nodes,
        motifs: motifs,
        induced: _count-induced(fold.induced),
        skeleton: _count-skeleton(fold.skeleton),
        skeleton-demand: _count-skeleton(demand.skeleton),
      ))<node-counts>]
  })
  l
}

#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let prebuild-motif = default-loom.prebuild-motif

#let managed-motif = motif.managed
#let compute-motif = motif.compute
#let content-motif = motif.content
#let data-motif = motif.data
#let plain-motif = motif.plain
