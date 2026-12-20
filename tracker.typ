#let eval-scope(fn, ctx) = fn(ctx)
#let eval-measure(fn, ctx, children-data) = fn(ctx, children-data)
#let eval-draw(fn, ctx, public, view, body) = fn(ctx, public, view, body)

// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [benchmark] [neu]
//  Section : Abschnitt 6.3, Anhang D.4
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================

// Every engine calls the user functions scope, measure and draw through these
// three wrappers. parse_timings.py and series_analysis.py find their calls by
// file name and line number (lines 1-3) in the --timings trace and attribute
// that time to user code; the rest of the weave is engine overhead. Keep the
// three definitions on lines 1-3.
