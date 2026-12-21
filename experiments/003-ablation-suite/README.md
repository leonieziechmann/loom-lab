# Experiment 003: ablation-suite

- **Datum:** 2026-12-20
- **Hypothese:** Systematische Ablationsstudie (einzeln & kombiniert) über 4 Bausteine auf Basis einer minimalen `scope`-Bytecode-DSL (`scope.typ`): (1) `+local-fp` (lokaler Mini-Fixpunkt direkt in `eval-box`), (2) `+auto-chunk` (100 % transparentes automatisches $B=8$-Chunking flacher Sequenzen), (3) `+demand` (statische Demand-Maske aus Phase 0 an den `injector`), (4) `+lazy-agg` (Lazy-Closure-Thunks im `injector`). Ziel: Klarer Keep/Drop-Beweis pro Feature ohne Codebase-Bloat.
- **Aufbau:**
  - `probe_closures.py`: Typst-0.15.0-Mikroprobe für Closure-Hashing, Capture-Semantik und Lazy-Thunks.
  - `scope.typ`, `motifs.typ`, `engine.typ`, `runtime.typ`, `local_fixpoint_ablation.typ`, `runner_exp003.typ`: Modulare Engine mit 4 unabhängigen Feature-Flags, 0 manuellen Layern, 0 `b0/b1`-Adressen.
  - `bench_ablation.py`, `plot_ablation.py`: Bit-Parität gegen `escalating`, Kaltstart (ohne `--timings`, Median 5 Läufe) auf 4 Workloads, Watch-X-Ray (`P0/P1/P2/Inj/User/MCall/VmHWM`) auf 3 Workloads (inkl. `tail-1`: Edit eines unverbundenen Teilprojekts) + 4 PNG-Charts in `charts/`.
- **Ergebnis:**
  - **Parität:** Alle 8 Konfigurationen (`0_base` .. `7_all`) erzeugen **bit-identisches PDF** zu `escalating`.
  - **Closure-Probe (`probe_closures.py`):** Typst capturt nur referenzierte Variablen, cacht Closure-Hashes wie `metadata(...)` (`19,3 ms` vs. `21,1 ms`, roh `73,5 ms`), und neu erzeugte Closures mit gleichem Span+Capture treffen `comemo` zu 100 % (`16,2` vs. `191,2 ms`). Aber: Neu-Erzeugen einer Closure über ein großes rohes Dict ist extrem teuer (`112,4 ms`).
  - **Keep/Drop-Bilanz (Kaltstart + `S=160` Watch):**
    1. **`+local-fp` → KLARES KEEP (Haupthebel):** Drückt Watch-Weave um **−71 % bis −83 %** (`S=160, l=0, sig`: `57,7 → 10,4 ms`; `S=160, l=0.3, sig`: `111,8 → 19,5 ms`; `end-1`: `146,7 → 42,6 ms` = **66× schneller** als `escalating` mit `2809,5 ms`!), Kaltstart `S=160, l=0.3` `1850,5 → 1741,1 ms` (−109 ms), RAM `427 → 389 MiB` (vs. `escalating` **1221 MiB** = **−68 % RAM**!).
    2. **`+auto-chunk` (100 % transparent) → KEEP:** Allein **−25 % bis −32 %** im `S=160`-Watch; selbst *obendrauf* auf `+local-fp` noch **−21 % bis −25 %** auf `signal-1` (`19,5 → 14,7 ms`) und `tail-1` (`22,4 → 17,8 ms`) bei ~0 % Usercode-Aufwand.
    3. **`+demand` (statische Demand-Maske) → KEEP:** Praktisch 0 Komplexität (`tree.demand` fällt in Phase 0 ohnehin an) und liefert durchgehend weitere **−3 % bis −9 %** (z. B. `S=160, l=0, sig`: `9,6 → 8,8 ms`; `S=160, l=0.3, tail-1`: `17,8 → 16,4 ms`; `S=40, ctx=500` kalt: `554 → 536 ms`). **`6_loc+chk+dem` ist der Gesamtsieger.**
    4. **`+lazy-agg` (Lazy-Closures) → KLARES DROP:** Allein **+74 % bis +106 % langsamer** im Watch (`S=160, l=0.3, sig`: `111,8 → 213,4 ms`; `end-1`: `146,7 → 269,5 ms`), kalt **+11 % langsamer** (`1851 → 2049 ms`), und auch im kombinierten Stack (`7_all` vs. `6_loc+chk+dem`) überall **+3 % bis +14 % langsamer** + mehr RAM. Statisches `demand` schlägt Lazy-Closures in jeder Dimension.
- **Erkenntnisse für `LEARNINGS.md`:**
  - Closure-Hashing-Frage geklärt (nur referenzierte Captures, gecachter Hash, Span+Capture-Hit, aber teure Re-Creation über große rohe Dicts).
  - Die Gewinn-Architektur ohne Bloat ist: **Minimale `scope`-Bytecode-DSL + lokale Mini-Fixpunkte (`eval-box`) + transparentes $B=8$-Auto-Chunking + statisches Demand-Pruning** — *ohne* Lazy-Closures und *ohne* manuelles Userland-Dirty-Tracking.
