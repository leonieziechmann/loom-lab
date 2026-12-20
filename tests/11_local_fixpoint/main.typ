// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
// Benchmark 11: program schedule with local fixpoints ("Programmplanung").
// The generator lives in local_fixpoint.typ (knobs and semantics are
// documented in its header). Knobs are read from sys.inputs with the names
// seed, subprojects, max-depth, deep-ratio, width and mode
// (e.g. `typst compile --root <repo> --input mode=global main.typ`).
// With the default mode=auto the document uses local stores on engines that
// have them (escalating) and the global state otherwise; both
// formulations render the same PDF.
// Thesis IDs (since 2026-11-11; until then benchmark 12): 11 is one
// compilation of this file with the default knobs, 11S the reach sweep
// (incremental_series.py --suite reach), 11T the comparison with the
// plain-Typst version state.typ (subscription_report.py).
#import "../../active_engine.typ": default-loom, weave
#import "local_fixpoint.typ": render-bench

#render-bench(default-loom, weave)
