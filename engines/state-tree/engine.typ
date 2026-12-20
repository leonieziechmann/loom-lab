// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.2, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Engine: state-tree (Phase 0 mode "fold", Phase 1 eval-level/complete, Phase 2 construct)
 * Implementation lives in pipeline/transducer.typ and pipeline/state-tree.typ.
 */
#import "../../pipeline/transducer.typ": preprocess-tree, prune-level
#import "../../pipeline/state-tree.typ": eval-level, eval-pruned, complete, construct

/// Phase 0 of this engine.
///
/// -> dictionary
#let preprocess(node, key) = preprocess-tree(node, key: key, mode: "fold")
