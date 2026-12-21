# Experiment 004: `engines/comemo-scope/` vs. `escalating` vs. natives Typst `state`

- **Datum:** 2026-12-20
- **Hypothese:** Die produktive `comemo-scope`-Engine (Gewinner-Architektur aus Exp 003: minimale `scope`-Bytecode-DSL + lokale Mini-Fixpunkte + transparentes $B=8$-Auto-Chunking + statisches `demand`) schlägt nicht nur `escalating`, sondern ist im inkrementellen `typst watch` und bei komplexen/größeren Dokumenten auch schneller, speichersparsamer und zuverlässiger als natives Typst `state` + `context`.
- **Aufbau:**
  - `test_dsl.typ`: Dedizierter Unit-Test für alle Bytecode-Instruktionen, lokalen Mini-Fixpunkt (Tiefe 12 bei `max-passes: 2`), transparentes Auto-Chunking (12 Kinder), `demand` und `observer`.
  - `verify_engine.sh`: DSL-Test + alle 20 Loom-Semantiksuiten (577 Läufe) + Legacy-Tests `01`–`10` + Test-11-Parität.
  - `bench_vs_state.py`: Vergleich von `loom:comemo-scope:scope`, `loom:escalating:local`, `typst:subproject` und `typst:document` auf Test 11 (Cold Compile ohne `--timings` über 8 Szenarien + Konvergenzprüfung + `--timings`-Phasenzerlegung + inkrementelles `typst watch` inkl. `VmHWM`).
  - `plot_vs_state.py`: Generiert `charts/01_cold_compile_convergence.png` bis `charts/04_memory_and_scaling.png`.
- **Ergebnis:**
  - **Parität:** 577/577 Semantikläufe OK (`DIFF 0, ERR 0`), Tests `01`–`10` und Test 11 **100 % bit-identisches PDF**.
  - **Konvergenz:** `comemo-scope` 8/8 OK; `typst:subproject` scheitert (`NC`) auf `S40_back05`, `S40_fwd07`, `S160_back03`; `typst:document` scheitert (`NC`, 5 falsche SPs) auf `S40_fwd07`.
  - **Watch (`S160_back03`):** `comemo-scope` `264–355 ms` (Weave `11–45 ms`, **709 MB** RAM) vs. `escalating` `545–3090 ms` (1577 MB) vs. `typst:subproject` `710–839 ms` (NC, 1759 MB) vs. `typst:document` `941–1160 ms` (2259 MB).
  - **Cold Compile (`S160_back03`):** `comemo-scope` **1925 ms** schlägt sogar `typst:document` (**2146 ms**, −10,3 %) wegen massiv kleinerer Layout-Last (`781` vs. `1813 ms`).
- **Erkenntnisse für `LEARNINGS.md`:** Befund 14 eingetragen (Eval-Reaktivität via `comemo` hält Typsts Layout-Engine frei von `context`-Introspection-Bloat und 5-Iterationen-Grenze).
