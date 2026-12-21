#import "engines/escalating/setup.typ": *
#import "engines/escalating/setup.typ" as _engine
// Herkunft: neu in der Bachelorarbeit (Messumgebung). Erklärung unten; Zeile 4 nicht verschieben.
#let tracked-weave(fn, ..args) = fn(..args)

// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [benchmark] [neu]
//  Section : Abschnitt 6.3, Anhang D.4
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================

// Selects the engine that the test documents in tests/ are compiled with
// (lines 1-2). run_benchmark.sh and the measurement scripts rewrite these two
// lines (run_benchmark.sh restores the file at the end); the other scripts
// import the engines directly and never touch this file.
//
// Line 4 must stay where it is: parse_timings.py and series_analysis.py measure
// the weave time as the duration of the calls of `tracked-weave`, which they
// find by this line number in the --timings trace.

#let construct-loom(..args) = {
  let inst = (_engine.construct-loom)(..args)
  (
    ..inst,
    weave: (..w-args) => tracked-weave(inst.weave, ..w-args)
  )
}

#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let prebuild-motif = default-loom.at("prebuild-motif", default: none)

#let managed-motif = motif.managed
#let compute-motif = motif.at("compute", default: none)
#let content-motif = motif.at("content", default: none)
#let data-motif = motif.at("data", default: none)
#let plain-motif = motif.plain
