// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
// Benchmark 07: "Rezeptsammlung" (procedural German cookbook with shopping
// list and menu calculation). The generator, its knobs (sys.inputs: seed,
// num-elements, motif-density, max-depth, measure-ratio, draw-ratio,
// motif-complexity, wrapper-chain-max, fixpoint-steps) and the chosen
// defaults (num-elements 12000, max-depth 7) are documented in the header of
// realistic_generator.typ. Page setup, weave call and the <bench-expected> /
// <bench-actual> metadata are emitted by render-bench.
#import "../../active_engine.typ": default-loom, weave
#import "realistic_generator.typ": render-bench

#render-bench(default-loom, weave)
