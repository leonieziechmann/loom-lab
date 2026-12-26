# Experiment 010 — Live `typst watch` & Topologie-Stresstest (`WCC-Merkle-Reorder` vs. `Fixpoint-Merkle` vs. `Naive-Reorder`)

Direkter Live-`typst watch`-Vergleich (gestaged in `/dev/shm`, inkl. `--timings` und `/proc/<pid>/status` `VmHWM`-RAM) über **11 kausal isolierte Edit-Schritte** auf S=80 Teilprojekten (~911 Motifs, 795 Kanten):

1. `fixpoint` (`engine_wcc.typ`, `mode: "fixpoint"`): Comemo-First B=8 Merkle-Chunking mit ge-slicetem Jacobi-Fixpunkt (Loom-v2-Äquivalent).
2. `naive` (`../009-loom-v3-stages/loom_v3/engine.typ`): Exp-009-Prototyp mit globaler `nodes-box` + `pre-box`.
3. `wcc` (`engine_wcc.typ`, `mode: "wcc"`): Comemo-First **WCC-Merkle-Reordering** — Windowed-8 B=8-Chunks für unverlinkte Geschwister + Weakly Connected Components (WCCs) mit isoliertem Kahn-Toposort pro WCC + lokalem Zyklus-Fallback.

## Reproduktion (in WSL innerhalb von `nix develop`)
```sh
python3 -u experiments/010-watch-topology-stress/run_watch_stress.py
```
Alle Rohdaten liegen in `watch_stress_results.json`.
