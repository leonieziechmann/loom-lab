// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Abschnitt 7.4, Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
// Benchmark 11 in plain Typst (state and context instead of Loom), for the
// comparison with the Loom engines (thesis ID 11T). Same knobs as main.typ plus
// `granularity` (subproject | document); see typst_state.typ.
// Not part of run_benchmark.sh (it has no engine); compile it directly:
//   typst compile --root <repo> --input links=0.5 code/tests/11_local_fixpoint/state.typ
#import "typst_state.typ": render-state

#render-state()
