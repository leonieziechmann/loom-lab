// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
// Benchmark 06: procedural project cost calculation ("Projektkalkulation").
// The generator lives in generator.typ (knobs, defaults and semantics are
// documented in its header). Knobs are read from sys.inputs with the names
// seed, num-elements, motif-density, max-depth, measure-ratio, draw-ratio,
// motif-complexity, wrapper-chain-max and fixpoint-steps
// (e.g. `typst compile --root <repo> --input num-elements=300 main.typ`).
// Page setup and the weave call happen inside render-bench, so this file
// and the verify runners of verify_generators.py produce identical layouts.
#import "../../active_engine.typ": default-loom, weave
#import "generator.typ": render-bench

#render-bench(default-loom, weave)
