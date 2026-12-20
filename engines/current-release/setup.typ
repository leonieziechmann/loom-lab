// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 6.1
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Engine Setup: current-release (Pure Loom v0.1.1 unoptimized recursive AST engine with benchmark hooks)
 */
#import "runtime.typ"
#import "../../loom/data/primitives.typ"
#import "../../loom/lib/motifs.typ"

// Public Loom Utilities
#import "../../loom/public/matcher.typ" as matcher
#import "../../loom/public/mutator.typ" as mutator
#import "../../loom/public/guards.typ" as guards
#import "../../loom/public/query.typ" as query
#import "../../loom/public/frame.typ" as frame
#import "../../loom/public/path.typ" as path
#import "../../loom/public/collection.typ" as collection

#let construct-loom(key) = (
  weave: runtime.weave.with(key: key),
  motif: (
    plain: primitives.motif.with(key: key),
    managed: primitives.managed-motif.with(key: key),
    compute: primitives.compute-motif.with(key: key),
    data: primitives.data-motif.with(key: key),
    content: primitives.content-motif.with(key: key),
  ),
  prebuild-motif: (
    debug: motifs.debug-motif.with(key: key),
    apply: motifs.apply-motif.with(key: key),
    static: motifs.static-motif.with(key: key),
  ),
)

#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let prebuild-motif = default-loom.prebuild-motif

#let managed-motif = motif.managed
#let compute-motif = motif.compute
#let content-motif = motif.content
#let data-motif = motif.data
#let plain-motif = motif.plain
