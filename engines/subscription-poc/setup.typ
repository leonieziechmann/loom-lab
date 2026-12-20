// Herkunft: neu in der Bachelorarbeit – Prototyp mit Subscriptions für den Vorversuch im Ausblick
//   (Abschnitt 8.3).
/*
 * Engine Setup: dbutt-folding-subscription (experimental proof of concept)
 */
#import "runtime.typ"
#import "motifs.typ" as sub-motifs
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
    // Accepts `subscribe` and passes a local store returned by measure on.
    managed: sub-motifs.managed-motif.with(key: key),
    compute: primitives.compute-motif.with(key: key),
    data: primitives.data-motif.with(key: key),
    content: primitives.content-motif.with(key: key),
  ),
  prebuild-motif: (
    debug: motifs.debug-motif.with(key: key),
    apply: motifs.apply-motif.with(key: key),
    static: motifs.static-motif.with(key: key),
  ),
  // Local stores as in dbutt-folding-escalating; documents can test for this key.
  store: (get: sub-motifs.get),
  // Only this engine understands `subscribe` on managed motifs.
  subscriptions: true,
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
