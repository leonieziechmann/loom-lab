# Lab Log

Kontinuierliches, knappes Forschungsprotokoll für `loom-lab` (neueste Einträge oben).
Kein Prosatext — kurze Stichpunkte reichen: **Idee**, **Umsetzung**, **Ergebnis/Zahlen**, **Fazit/Nächster Schritt**.

<!-- Vorlage für neue Einträge:
### YYYY-MM-DD — Kurztitel (`Idee` | `Läuft` | `Teilweise` | `Verworfen` | `Übernommen`)
- **Idee:** ...
- **Umsetzung:** `experiments/NNN-...` oder `engines/...`
- **Ergebnis:** ...
- **Fazit / Nächster Schritt:** ...
-->

---

### 2026-12-21 — Ablation der Compiler-Mikrooptimierungen aus Exp 005 (`Teilweise`)
- **Idee:** Alle aus Exp 005 abgeleiteten Engine-Mikrooptimierungen einzeln gegen `baseline` testen (`A_boxed_scope`, `B_unified_spans` / `B2_p2_seq`, `C_inline_hotpath` / `C1_readpath`, `D_setup_closure` / `D1_motif_clos`) und nur echte, bloat-freie Gewinner nach `engines/comemo-scope/` übernehmen.
- **Umsetzung:** `experiments/006-compiler-micro-opts/{run_ablation.py,run_weave_and_micros.py,run_refined.py,run_combined.py,README.md}` (interleaved Clean Cold Compile auf `06_gen`, `07_real`, `11_S40`, `11_S160`, `--timings`-Weave, Watch `11_S160`, 8→9-Chunk-Boundary-Watch `4a`, 2000× Motif-Micro `4b`), Übernahme nach `engines/comemo-scope/{engine.typ,setup.typ}` + `./lab.sh v2`.
- **Ergebnis:**
  - **Verworfen (durch Einzelablation entlarvt):**
    - `A_boxed_scope` (`metadata`-Box um `scope.build`): im 5-Op-Micro `4b` −2,8 %, aber auf realen Docs (`06_gen` +0,2 %, `07_real` +1,2 %, `11_S160` +3,7 %) langsamer durch `.value`-Unpacking auf kleinen 1–2-Op-Scopes.
    - `B1` (`eval-box`-Loop-Merge): **+19,0 % Weave-Regression** auf `07_real` (+184 ms kalt) durch Extra-Branches auf Nicht-Store-Knoten; im 8→9-Chunk-Boundary-Watch (`4a`) landete selbst `baseline` bereits bei **48,0 ms** (8/8 Hits), weil `tracker.typ` die schweren `measure`-Closures span-unabhängig schützt.
    - `B2_p2_seq` (`seq`-Loop in `construct-box` duplizieren): −2,0 % auf `07_real`/`11_S160`, aber 45 Zeilen duplizierter Code und +0,7..+1,5 % Rauschen auf `06_gen`/`11_S40` → abgelehnt wegen Code-Bloat.
    - `C2` (`_preprocess`-Watch-Guards): +5,4 % Weave-Regression auf `07_real` wegen größerer AST-Ausdrücke in `_preprocess`.
    - `D2` (`scope: sc` `Module` → `Dict`): bricht Typsts Punkt-Aufrufsyntax `s.build(s.get(...))` (`cannot directly call dictionary keys as functions`).
  - **Übernommen (sauber & bloat-frei):**
    - **`C1_readpath`** (`engine.typ`): `_read-path` entfernt und 1-Key-Fast-Path direkt in `_eval-source`/`_build-self-ctx` geinlined (−1 `Route`-Frame; **−2,50 % / −175 ms** auf `07_real`, −0,78 % auf `11_S160`).
    - **`D1_motif_clos`** (`setup.typ`): direkte Key-capturing Closures statt `m.motif.with(key: key)` (eliminiert `FuncInner::With` `Args`-Cloning, **−6,88 %** in `4b`, −1,16 % auf `07_real`; `scope: sc` bleibt `Module`).
  - **Verifikation:** `./lab.sh v2` **22/22 OK in 35 s** (alle 11 PDFs bit-identisch, `watch_locality` `1634 → 9` Misses = −99,4 %).
- **Fazit / Nächster Schritt:** `engines/comemo-scope/` ist auf Evaluationsebene praktisch ausgereizt — weitere Mikro-Tweaks liefern nur noch Rauschen oder Bloat. Der nächste große Hebel liegt bei UX/Design der finalen `scope`-Bytecode-DSL (oder dem Upstream-Fix für Typsts `Route::within`-Bug).

---

### 2026-12-21 — `comemo` & Typst 0.15.0 Internals: Eviction, RAM-Plateau & `Tracked<...>` (`Übernommen`)
- **Idee:** Die letzten beiden offenen Research-Fragen aus `LEARNINGS.md` quellcode-basiert (`typst` `3ae52774` + `comemo`) und empirisch klären: (1) exaktes `evict(10)`-Verhalten & RAM-Plateau über 22 Watch-Edits, (2) Funktionsweise & Ausnutzbarkeit von `comemo::Tracked<T>` sowie `LazyHash`/`Span`/`Route::within` für Loom v2.
- **Umsetzung:** `experiments/005-comemo-internals/{probe_eviction_ram.py,probe_rust_internals.py,probe_followups.py,plot_eviction_ram.py,run_all.sh,README.md}` + Charts `charts/{01_eviction_and_ram_plateau,02_value_hash_matrix}.png`.
- **Ergebnis:**
  - **Eviction & RAM-Plateau (`watch.rs:82` `evict(10)`, `memoize.rs:144` `*age += 1; *age <= 10`):**
    - Exakte Cliff bewiesen: `gap = 9` → **`0,96 ms` HIT**; `gap = 10` (`age = 11 > 10`) → **`75,25 ms` MISS**.
    - Pure `comemo` 22-Edit-Kurve: Anstieg Edit `0..11` (`40,0 → 208,5 MiB`), danach hartes Plateau (`VmHWM = 212,7 MiB` ab Edit 11 eingefroren; `+0,3 MiB/Edit` RSS-Drift wegen fehlendem `shrink_to_fit()` in `Slab`/`FxHashMap`).
    - Test 11 (`S=80, links=0.3`, 22 distinkte SP-Edits): `comemo-scope` **`144,7 → 377,0 → 382,9 MiB`** (`120–150 ms`/Edit) vs. `typst:document` **`205,4 → 1141,9 → 1195,5 MiB`** (**3,1×** RAM) vs. `escalating` **`268,0 → 1819,8 MiB` RSS / `1977,1 MiB` Peak** (**5,2×** Peak-RAM).
  - **`Tracked<T>` & Compiler-Grenzen (`call.rs:593` `eval_closure`):**
    - Userland-`args: Args` sind **nie `Tracked`** (immer eager `SipHasher13`), nur `world`, `introspector`, `traced`, `sink`, `route`, `context` sind `Tracked`.
    - **Hash-Caching-Matrix (2000 Calls × 2000er-Payload):** O(1) = `metadata` (`21,0 ms`), `Closure` (`21,2 ms`), `Bytes` (`20,2 ms`), `metadata(Module)` (`20,3 ms`); **Uncached-Fallen** = `raw Module` (`49,6 ms`), `raw Dict` (`73,2 ms`), **`fn.with(Dict)` (`74,0 ms` Pass / `119,2 ms` Call = 4,9× langsamer als Closure-Capture `24,5 ms`!)**, `raw Array` (`136,5 ms`).
    - **Span-Sensitivität (`Args::Hash`):** 4 direkte Zeilen `heavy(42)` = `343,5 ms` (4 Misses) vs. 1-Zeilen-Wrapper `call1(heavy, 42)` = `102,8 ms` (1 Miss + 3 Hits).
    - **Entdeckter Typst-0.15.0-Bug in `Route::within` (`engine.rs:411,422`):** Speichert `depth` statt `depth - self.len` in `upper` → `upper + len <= depth` (`81 <= 80`) immer `false`! Kostet ~65 ns × Tiefe auf **jedem** Funktionsaufruf (selbst `calc.rem`: 1× `heavy` bei Tiefe 2 = `157,6 ms`, Tiefe 55 = **`489,2 ms`**, Tiefe 65 = **`559,4 ms`**).
    - **Nutzbare `Tracked`-Patterns:** `Tracked<dyn World>` File-Split (`1,47` vs. `92,91 ms` = **63×**); `Tracked<Context>`-Firewall `#context helper(text.size)` (`6,25` vs. `87,66 ms` bei unverwandtem `#set par(leading: ...)` = **14×**).
- **Fazit / Nächster Schritt:** Alle 6 offenen `comemo`-Fragen in `LEARNINGS.md` sind vollständig geklärt und abgehakt. Loom v2s Architektur (`scope`-Slicing, `metadata`-Boxing, flaches $B=8$-Chunking, Inline-Leaves) ist durch Typsts Compiler-Interna exakt bestätigt — inklusive direkter Best Practices (`fn.with` & `Module` vermeiden, Dateien splitten, `context`-Firewall).

---

### 2026-12-21 — Cold-Compile-Optimierungen (`scope.build`, positionsunabhängige P0, Data-Driven-P2, P1-Inner-Loop-Skip) (`Übernommen`)
- **Idee:** Die im Kaltstart-Profil (`profile_cold.py`) identifizierten Engine-Overhead-Hotspots gezielt beseitigen — ohne `loom.static`-Trick und ohne Watch-Regression: (1) `scope.build(...)` + `scope.empty` (Vorkompilierung statt Compile pro Instanz, closure-freies `_norm-path`), (2) positionsunabhängiges `_preprocess(node, key)` ohne `slot-base` + schneller `text`/`space`/`parbreak`/`linebreak`-Filter, (3) rein datengetriebenes Skeleton (null `_seq-assembler`/`_func-assembler`/Wrapper-Closures, kein `_join-run`, kompakte `child-states` ohne `none`-Lücken), (4) Inner-Loop-Child-Skipping bei unverändertem `c-env` innerhalb lokaler Mini-Fixpunkte & äußerer Passes (bei unverändert puren 3 `comemo`-Parametern an `eval-box`).
- **Umsetzung:** `engines/comemo-scope/{scope,motifs,engine,runtime}.typ`, Hoisting mit `scope.build(...)` in `06_generator`, `07_realistic_generator`, `11_local_fixpoint`, `tests/v2/01_scope_ops.typ`; gemessen mit `experiments/004-vs-typst-state/{bench_cold_compare.py,profile_cold.py,check_watch_after.py}` + `./lab.sh v2`.
- **Ergebnis:** `./lab.sh v2` **22/22 OK**, überall **bit-identisches PDF**.
  - **Clean Cold Compile (ohne `--timings`, Median 3 Läufe) & Weave-Split (`P0 / P1 / P2`):**
    - `06_generator (5k)`: **`5577 → 5294 ms`** (−283 ms); Weave **`1012 → 802 ms` (−20,8 %)**, `P0` **`738 → 540 ms` (−26,8 %)** (`_preprocess`-Hit-Rate `15,0 % → 28,3 %`, `compile-scope` 0 Calls).
    - `07_realistic (12k)`: **`7331 → 7042 ms`** (−289 ms); Weave **`2403 → 2177 ms` (−9,4 %)**, `P2` **`695 → 550 ms` (−20,9 %)** (`_render-container` Self `145 → 71 ms`, `_join-run`/`_seq-assembler`/`compile-scope` komplett eliminiert).
    - `11_lf (S=40, l=0.3)`: **`557 → 550 ms`** (jetzt auf Augenhöhe mit `typst:document` 549 ms!); `P0` **`69,2 → 53,7 ms` (−22,4 %)**, `eval-measure`-Calls `4338 → 2316` (**−46,6 %**).
    - `11_lf (S=160, l=0.3)`: **`1718 → 1670 ms`** (−49 ms, **−22 % schneller als `typst:document` 2146 ms**); Weave **`666 → 572 ms` (−14,1 %)** (`P0` −20 %, `P1` −12,5 %, `eval-measure`-Calls `13386 → 7234` = **−46,0 %**).
  - **Inkrementelles `typst watch` (ebenfalls schneller, keine Regression!):**
    - `S=40, l=0` (`watch_locality`): `37 → 22` Calls, `77,4 → 68,7 ms` (**−11,2 %**).
    - `S=160, l=0.3`: `init 1910 → 1730 ms`, `static 271 → 247 ms`, `tail 268 → 251 ms`, `signal 264 → 256 ms`, `end 355 → 333 ms`, Peak RAM `709 → 697 MB`.
- **Fazit / Nächster Schritt:** Alle vier Kaltstart-Optimierungen haben messbar gezündet und sogar `typst watch` + RAM weiter verbessert. `weave` liegt jetzt bei nur noch 14–31 % der gesamten Cold-Compile-Zeit; der verbleibende Hauptanteil ist Typsts eigenes Layout (41–67 %).

---

### 2026-12-21 — Bare-Bones Loom v2 (`engines/comemo-scope/`) + Umbau der Test-Suiten (`Übernommen`)
- **Idee:** Alle Legacy-/Backwards-Compatibility-Pfade (`legacy`, `watch == auto`, `Kind 0/1/2/3`, `prune-level`, `complete-level`, `loom/*`-/`pipeline/*`-Imports) komplett rauswerfen, `engines/comemo-scope/` bare-bones neu aufbauen und sowohl die Benchmark-Dokumente (`01`–`04`, `06`–`11`) als auch eine eigene v2-Testsuite (`tests/v2/`) darauf umbauen.
- **Umsetzung:** `engines/comemo-scope/{scope,motifs,engine,runtime,setup}.typ` (komplett eigenständig bis auf `tracker.typ`; `motifs.typ` 37 Z., `runtime.typ` 57 Z., `setup.typ` 25 Z.; `draw-only`-Motifs werden lazy in Phase 2 gerendert, `save-down` speichert `down` nur bei echten `draw-only`-Kindern); `tests/v2/01..08` + `scripts/verify_v2.py` (`./lab.sh v2`); `01`, `03`, `06_generator`, `07_realistic_generator`, `08`, `09`, `10` auf deklarative `scope`-DSL umgestellt (`active_engine.typ` Zeilen 33–38 defensiv via `.at(..., default: none)`, Zeile 4 unberührt).
- **Ergebnis:**
  - **`./lab.sh v2`:** **22 / 22 Checks OK in 31 s** (7 v2-Unit-Tests, 3 Error-Guards lehnen Legacy-Closures/ungültige Ops ab, 11 Benchmark-/Generator-Dokumente **100 % bit-identisches PDF** + `actual == expected`, `typst watch`-Lokalitäts-Guard: `1634 → 9` Measure-Misses bei `k=1` = **−99,4 %**).
  - **10/10-Sweep gegen `current-release` & `escalating` (`./lab.sh bench`, 3 Läufe, Weave ms, alle `IDENTICAL 🟢`):**
    - `01_showcase`: `4,73` / `3,44` → **`2,19 ms`** (−53,7 % / −36,3 %)
    - `02_static_pruning`: `153,08` / `31,08` → **`28,65 ms`** (−81,3 % / −7,8 %)
    - `03_dense_motifs`: `162,40` / `46,08` → **`23,96 ms`** (**−85,2 % / −48,0 %**)
    - `04_deep_nesting`: `9,35` / `4,91` → **`2,56 ms`** (−72,6 % / −47,9 %)
    - **`06_generator` (5000 Elem.):** `11555` / `1669` → **`994 ms`** (**11,6× / −40,4 %**, Calls `13252 → 3851` = **−70,9 %**)
    - **`07_realistic_generator` (12000 Elem.):** `11046` / `3632` → **`2170 ms`** (**5,1× / −40,3 %**, Calls `64869 → 14009` = **−78,4 %**)
    - `08_fixpoint_relaxation`: `10,24` / `3,75` → **`2,59 ms`** (−74,7 % / −30,9 %)
    - `09_fixpoint_dag`: `24,65` / `9,76` → **`6,11 ms`** (−75,2 % / −37,4 %)
    - `10_fixpoint_complex_layout`: `25,89` / `12,26` → **`10,68 ms`** (−58,7 % / −12,9 %)
    - `11_local_fixpoint`: `2360` / `280,5` → **`165,9 ms`** (**14,2× / −40,9 %**)
- **Fazit / Nächster Schritt:** Der Legacy-Kahlschlag hat nicht nur den Code radikal entschlackt, sondern `comemo-scope` auf **allen 10 Testdokumenten** (inkl. der großen Real-World-Generatoren `06` & `07`) klar vor `escalating` gesetzt. Offen als nächster Schritt: `scope`-DSL weiter feinschleifen und optional `05_invoice_pro` auf Loom v2 migrieren.

---

### 2026-12-20 — Produktions-Engine `engines/comemo-scope/` & Benchmark vs. natives `typst state` (`Übernommen`)
- **Idee:** Sieger-Architektur aus Exp 003 (`scope`-Bytecode-DSL + lokale Mini-Fixpunkte + transparentes $B=8$-Auto-Chunking + statisches `demand`) als vollständige Loom-Engine bauen (inkl. 100 % Legacy-Parität für `scope: auto`/Closure), in Test 11 (`mode=scope`) verdrahten und systematisch gegen `escalating (local)` sowie natives Typst `state` (`typst:subproject` & `typst:document`) vergleichen.
- **Umsetzung:** `engines/comemo-scope/{scope,motifs,engine,runtime,setup}.typ` (`scope` als Modul für saubere `s.get(...)`-Punkt-Syntax), `tests/11_local_fixpoint/local_fixpoint.typ` (`mode=scope`), `experiments/004-vs-typst-state/{test_dsl.typ,bench_vs_state.py,plot_vs_state.py,results.json,charts/01..04.png}`.
- **Ergebnis:**
  - **Korrektheit & Parität:** DSL-Unit-Test (`get`/`bind`/`put`/`drop`/`derive`/`from-store`/`compute`/Auto-Chunking/`demand`/Observer) grün; alle 20 Loom-Semantik-Suiten **577/577 OK (`DIFF 0, ERR 0`)**; Tests `01`–`10` **100 % bit-identisches PDF** (−43 % bis −75,5 % schneller als `current-release`); Test 11 **bit-identisches PDF** über alle konvergierenden Varianten.
  - **Konvergenz (Cold Compile, 8 Szenarien):** `comemo-scope` **8/8 OK** (2 Layout-Iters für Seitenzahlen). `typst:subproject` scheitert (**NC**, falsche Werte!) in 3 Szenarien (`S40_back05`, `S40_fwd07`, `S160_back03`); `typst:document` scheitert in `S40_fwd07` (5 falsche SPs, 1562 ms vs. `comemo-scope` **768 ms**).
  - **Cold Compile (ohne `--timings`):** Bei `S40` ohne/mit Back-Links liegt `typst:document` 15–22 % vorn (`541–557` vs. `633–713 ms`). Bei **Forward-Links (`S40_fwd03/05/07`)** schlägt `comemo-scope` (`685/710/768 ms`) `typst:document` um **1,55–2,03×**. Bei **`S160_back03`** schlägt `comemo-scope` (**1925 ms**) selbst `typst:document` (**2146 ms**, −10,3 %), `typst:subproject` (**2552 ms, NC**) und `escalating` (**4131 ms**, **2,15×**). Bei `S40_ctx500`: `739` vs. `escalating` `2844 ms` (**3,85×**).
  - **Inkrementelles `typst watch` (ohne `--timings`) & Peak RAM (`VmHWM`):** `comemo-scope` **schlägt alle 3 Vergleichsgegner in jedem Szenario und jedem Edit-Typ**:
    - `S40_nolink` (Static/Tail/Signal/End): **`66,9 / 70,6 / 70,4 / 77,3 ms`** (220 MB) vs. `typst:subproject` `84,3 / 82,3 / 87,9 / 95,8 ms` (263 MB) vs. `typst:document` `246,7 / 232,9 / 266,9 / 274,1 ms` (517 MB).
    - `S40_back03`: **`69,5 / 71,6 / 70,7 / 99,7 ms`** (Weave `4,8–16,2 ms`, **232 MB**) vs. `escalating` `123,8 / 134,2 / 135,9 / 600,0 ms` (445 MB) vs. `typst:subproject` `137,2 / 149,5 / 158,3 / 194,1 ms` (5 Iters, 502 MB) vs. `typst:document` `241,8 / 239,6 / 263,4 / 262,1 ms` (522 MB).
    - `S160_back03`: **`271,3 / 267,6 / 264,1 / 354,9 ms`** (Weave `11,4–45,0 ms`, **709 MB**) vs. `escalating` `545 / 556 / 558 / 3090 ms` (1577 MB, **8,7× End / 62,6× Weave**) vs. `typst:subproject` `710 / 723 / 722 / 839 ms` (NC, 1759 MB, **2,4–2,7×**) vs. `typst:document` `941 / 944 / 1130 / 1160 ms` (**2259 MB**, **3,3–4,3× langsamer, 3,2× mehr RAM!**).
- **Fazit / Nächster Schritt:** `comemo-scope` übertrifft natives `typst state` nicht nur bei Korrektheit/Konvergenz, sondern im realen `typst watch`-Alltag um das **2–4×** bei **2,5–3,2× weniger RAM**, weil Reaktivität komplett in `eval` + `comemo` gelöst wird statt tausende `context`-Boxen durch 2–5 Typst-Layout-Iterationen zu schleifen. Nächster Schritt: `scope`-DSL-Polishing (ergonomische Kurzformen / Fehlermeldungen) und Migration weiterer komplexer Tests (z. B. `05_invoice_pro`) auf die DSL.

---

### 2026-12-20 — Ablationsstudie & Closure-Probe: Minimale `scope`-DSL, `+local-fp`, `+auto-chunk`, `+demand`, `+lazy-agg` (`Übernommen` / `lazy-agg Verworfen`)
- **Idee:** Alle 4 besprochenen Bausteine sauber einzeln und kombiniert testen (mit minimaler `scope`-Bytecode-DSL und 100 % transparentem Auto-Chunking ohne manuelle Layer), um genau zu belegen, was bleibt und was rausfliegt — plus `comemo`-Closure-Hashing klären und Charts erzeugen.
- **Umsetzung:** `experiments/003-ablation-suite/` (`probe_closures.py`, `scope.typ`, `engine.typ`, `runtime.typ`, `local_fixpoint_ablation.typ`, `bench_ablation.py`, `plot_ablation.py`, `charts/01..04.png`).
- **Ergebnis:** Alle 8 Konfigurationen **bit-identisches PDF** zu `escalating`.
  - **Closure-Probe:** Typst capturt nur referenzierte Variablen und cacht Closure-Hashes wie `metadata` (`19,3` vs. `21,1 ms`); neu gebaute Closures mit gleichem Span+Capture treffen `comemo` zu 100 % (`16,2` vs. `191,2 ms`). Aber: Re-Creation über großes rohes Dict kostet `112,4 ms` (> roh `73,5 ms`).
  - **Ablation (`S=160, links=0.3`, Watch Weave `signal-1` / `end-1` / `tail-1`, Kaltstart ohne `--timings`, RAM):**
    - `escalating`: Kalt **4130,8 ms**, Watch `336,1 / 2809,5 / 2809,7 ms`, RAM **1221,0 MiB**.
    - `0_base` (DSL + Comemo-First): Kalt **1850,5 ms**, Watch `111,8 / 146,7 / 103,4 ms`, RAM `426,7 MiB`.
    - `1_+local` (**KEEP**, Haupthebel): Kalt **1741,1 ms** (−109 ms), Watch **`19,5 / 42,6 / 22,4 ms`** (**−71 % bis −83 %**, **66–125× schneller** als `escalating`!), RAM **`388,8 MiB`** (−68 % vs. `escalating`).
    - `2_+chunk` (**KEEP**, 100 % transparent): Allein Watch `81,7 / 148,8 / 77,9 ms` (−25 % bis −27 %); auf `+local` (`5_local+chunk`): **`14,7 / 41,7 / 17,8 ms`** (weitere **−21 % bis −25 %**!).
    - `3_+demand` (**KEEP**, quasi 0 Code-Overhead): Im Gesamtpaket `6_loc+chk+dem` **Gesamtsieger**: `S=160, l=0` `signal-1` **8,8 ms** (vs. `escalating` 99,6 ms), `S=160, l=0.3` **`14,3 / 42,1 / 16,4 ms`** (`basis` 658 vs. 691 ms), `S=40, ctx=500` kalt **535,6 ms** (vs. `escalating` 2405,6 ms).
    - `4_+lazy` & `7_all` (**DROP**): Allein **+74 % bis +106 % langsamer** im Watch (`213,4 / 269,5 / 213,0 ms`), kalt **+198 ms**; auch im Stack (`7_all`) überall **+3 % bis +14 % langsamer** als `6_loc+chk+dem`.
- **Fazit / Nächster Schritt:** Klare Sieger-Architektur ohne Bloat steht fest: **`scope`-Bytecode-DSL + lokale Mini-Fixpunkte + 100 % transparentes $B=8$-Auto-Chunking + statisches Demand-Pruning** (Lazy-Closures verworfen). Nächster Schritt: `scope`-DSL-UX feinschleifen und eine vollwertige Engine unter `engines/` auf `05_invoice_pro`, `07_realistic_generator` und den 23 Semantiktests validieren.

---

### 2026-12-20 — Hierarchisches $O(k \log N)$-Scaling: Merkle-Kontext + `hier-comemo` vs. `hier-pruned` (`Übernommen`)
- **Idee:** Proportionale Skalierung mit Änderungsreichweite $k$ statt AST-Größe $N$ durch balancierte $B=8$-Baumhierarchie, `metadata`-geboxten Merkle-Kontext (`box-watch`-Collapsing für eigene Sub-Buckets in O(1), blattgenaue Slices für fremde Cross-Links) sowie direkter Vergleich: reines `hier-comemo` vs. expliziter schichtweiser Change-Abbruch (`hier-pruned` mit Merkle-Diff + `intersect-slice`).
- **Umsetzung:** `experiments/002-hierarchical-scaling/` (`diag_s320_v2.py`, `merkle.typ`, `motifs.typ`, `engine_hier.typ`, `runtime_hier.typ`, `local_fixpoint_hier.typ`, `bench_scaling.py`).
- **Ergebnis:** Alle 4 Varianten **bit-identisches PDF** zu `escalating`.
  - **Typst-Entdeckung (`diag_s320_v2.py`):** Direktes `metadata(a) == metadata(b)` ist **O(N)** (86,4 ms / 2000 Checks); verpackt als `#let eq(a, b) = a == b` nutzt `comemo` den gecachten Hash → **O(1)** (17,7 ms total / ~3,5 ms netto = **~20× schneller**).
  - **AST-Skalierung bei festem `k=1` (`S = 20 → 320`, 16× größer):**
    - `links=0`, `signal-1` Weave: `flat (exp001)` **7,4 → 110,5 ms** (15× Anstieg, `P1` 85,8 ms) vs. **`hier-comemo` 6,1 → 15,1 ms** (**7,3× schneller**, `P0=1,4 / P1=10,8 / P2=2,1 / Inj=0,8 ms`; `text-1` 5,7 vs. 85,2 ms = **15× schneller**).
    - `links=0.3`, `signal-1` Weave (`S = 40 → 160 → 320`): `flat` **20,9 → 97,1 → 210,2 ms** vs. **`hier-comemo` 14,1 → 19,0 → 22,2 ms** (**9,5× schneller** bei `S=320` trotz ~100 zufälliger Cross-Links!). `end-1` bei `S=320`: 166,4 vs. 266,7 ms.
  - **Reichweiten-Skalierung (`S=160`, `links=0`, `reach k = 1..80`):** `hier-comemo` Weave skaliert sauber proportional zu $k$/MCalls: `k=1` **12,1 ms** (64) → `k=5` **19,3 ms** (189) → `k=10` **41,9 ms** (623) → `k=20` **74,8 ms** (1332) → `k=40` **228,8 ms** (3306) → `k=80` **314,4 ms** (5123).
  - **`hier-comemo` vs. `hier-pruned`:** Identische `measure`-Aufrufzahl in jedem Schritt, aber **`hier-comemo` gewinnt in jedem einzelnen Messpunkt um 15–64 %** (`S=320 links=0.3 signal-1`: 22,2 vs. 36,3 ms; `basis`: 1700 vs. 1990 ms), weil der native ~2-µs-`comemo`-Hit auf `metadata`-Boxen in Rust schneller ist als Userland-`diff-merkle` + `intersect-slice`.
- **Fazit / Nächster Schritt:** Hierarchisches `hier-comemo` liefert echtes $O(k \log N)$-Scaling ganz ohne explizite Change-Buchführung. Offene Optimierung: rekursives `project(...)` auf tiefen Cross-Link-Pfaden inlinen (senkt `basis`-`P1` bei `links=0.3` weiter), und das `get`/`put` + Merkle-Layer-Design als allgemeine, benutzerfreundliche Loom-Engine in `engines/` (inkl. `05_invoice_pro`, `07_realistic_generator` und 23 Semantiktests) ausbauen.

---

### 2026-12-20 — Durchbruch: Comemo-First `get`/`put` Zwei-Kontext-Engine (`Übernommen` als Kern-Richtung)
- **Idee:** Weg vom manuellen Einsparen von Aufrufen (Dirty-Tracking, `old`-State-Tree, `delta`/`diff`), hin zu winzigen Parametern für `comemo`: `scope` wird durch `get` (Kontext für das Motif selbst) und `put` (Kontext für die Kinder) ersetzt; Nicht-Blatt-Knoten (`eval-node`, `construct-motif`) werden in `metadata(...)` geboxt und erhalten nur ihren statisch berechneten `watch`-Slice (abzüglich geschadowter `put`-Keys).
- **Umsetzung:** `experiments/001-comemo-get-put/` (`micro_probe.py`, `motifs.typ`, `engine.typ`, `runtime.typ` — 56 Zeilen Fixpunktschleife ohne Dirty-Tracking, `local_fixpoint_gp.typ`, `bench_watch.py`, `bench_cold_and_ctx.py`), verglichen gegen `escalating (mode=local)` und `subscription-poc (mode=subscribe)` auf Test 11 (`links=0`, `links=0.3`, `context-entries=500`).
- **Ergebnis:** Alle Läufe **bit-identisches PDF** und `actual == expected`.
  - **Mikro-Probe (15 Runden, 40×15 Knoten):** BigCtx 55,4 ms → TinyCtx 24,1 ms → Boxed+TinyCtx 20,2 ms (~7× weniger Nettozeit); 1 Slice ~8 µs; Boxing lohnt bei wiederholter Übergabe schon ab 5 Dict-Keys (`N=200`: >3× schneller netto).
  - **Erstkompilierung (ohne `--timings`, Median 5 Läufe):**
    - `links=0, ctx=0`: `escalating` 599,2 ms, `sub-poc` 686,1 ms → **`exp001` 515,0 ms (decl) / 517,3 ms (fn)** (−14 % vs. `escalating` ohne lokale Stores!).
    - `links=0.3, ctx=0`: `escalating` 940,6 ms, `sub-poc` 795,7 ms → **`exp001` 560,1 / 556,0 ms** (**1,69× schneller** als `escalating`).
    - `links=0.3, ctx=500`: `escalating` 2355,3 ms, `sub-poc` 815,9 ms → **`exp001` 556,8 / 567,1 ms** (**4,23× schneller**, +0 ms durch 500 ungenutzte Kontext-Einträge!).
  - **Watch X-Ray (`links=0.3`, `ctx=0`):**
    - `basis` Weave: `escalating` 740,3 ms, `sub-poc` 558,2 ms → **`exp001` 241,2 ms (decl) / 301,4 ms (fn)**.
    - `text-2` Weave: `escalating` 45,5 ms, `sub-poc` 74,4 ms → **`exp001` 14,8 / 15,6 ms**.
    - `signal-1` Weave: `escalating` 76,8 ms, `sub-poc` 87,5 ms → **`exp001` 20,0 / 20,0 ms**.
    - `end-1` Watch / Weave: `escalating` 657,3 / 575,1 ms (7218 M-Calls, 45 Hits), `sub-poc` 223,5 / 130,5 ms (573 M-Calls) → **`exp001` 116,0 / 36,5 ms** (484 M-Calls, 80 D-Calls — **15,8× schnellerer Weave** als `escalating`, **3,6×** als `sub-poc`!).
    - `end-1` bei `ctx=500`: `escalating` 1960,0 / 1860,8 ms → **`exp001` 125,9 / 38,5 ms** (**48,3× schnellerer Weave!**).
    - `links=0` Watch: `text-2` 10,0 vs. 19,0 ms, `signal-1` 11,6 vs. 25,6 ms; RAM (`VmHWM`): 160 vs. 179 MiB (`links=0`), **169,4 vs. 303,9 MiB** (`links=0.3`, −44 % RAM!).
- **Fazit / Nächster Schritt:** Der Ansatz trägt voll — `put-mode=decl` und `put-mode=fn` sind praktisch gleich schnell, der Hauptgewinn ist die Comemo-First-Architektur (winzige Parameter + geboxte Subtrees + Zwei-Kontext-Trennung). Nächste Schritte: (1) Semantik für Draw-only/Lazy-Motifs, `sys`-Opt-in, `observer` und „get+put teilen denselben abgeleiteten Wert“ (z. B. `recipe`/`bundle` aus Test 05/07) sauber ausdesignen; (2) vollwertige Engine in `engines/` bauen und auf `05_invoice_pro`, `07_realistic_generator` und den 23 Semantiktests prüfen; (3) Root-Level-Slicing (`program.watch`) weiter optimieren.

---

### 2026-12-20 — Erster Watch-X-Ray: `escalating` vs. `subscription-poc` (Test 11, ohne Links) (`Läuft`)
- **Idee:** Erstmalig direkt messen, was unter `typst watch` im Vergleich zwischen `escalating` (`mode=local`) und `subscription-poc` (`mode=subscribe`) passiert — inklusive `comemo`-Cache-Hits und User- vs. Engine-Overhead.
- **Umsetzung:** `./lab.sh watch --engine <...> --test 11_local_fixpoint --input mode=<...>` (auf `/dev/shm`, 1 Session mit `basis`, `text-1/2`, `signal-1/2`, `end-1`).
- **Ergebnis:**
  - `escalating (local)`: `basis` Weave **290,4 ms** (`User 144,4`, `Ovh 145,9`; Scope-Hits 2817/3171); `text-2` Weave **19,0 ms** (`Ovh 14,4`); `signal-1` Total **103,8 ms** / Weave **25,6 ms** (`User 7,4`, `Ovh 18,2`; Calls 233/241/50, Hits 227/200/48); RAM 137 → 179 MiB.
  - `subscription-poc (subscribe)`: `basis` Weave **363,4 ms** (**`User 92,6` = −36 %**, aber **`Ovh 270,8` = +86 %**; Calls 1689/1697/512); `text-2` Weave **53,4 ms** (`Ovh 47,9` — **3,3×** Overhead von `escalating`!); `signal-1` Total **134,6 ms** / Weave **63,1 ms** (`User 8,0`, `Ovh 55,1`; Calls 216/224/50, Hits 208/206/48); RAM 142 → 186 MiB.
- **Fazit / Nächster Schritt:** Selbst bei einem reinen Text-Edit zahlt `subscription-poc` 48 ms statt 14 ms Engine-Overhead — das Problem liegt fast vollständig im **unmemoisierten / hash-teuren Engine-Overhead**, nicht im Nutzercode (der bei `basis` sogar 36 % schneller wird!). Nächste Schritte: (1) Dasselbe mit `links=0.3` messen (wo `escalating` über die Wurzel muss), (2) im Detail verstehen, *wo* die 48 ms Overhead im `comemo`/Typst-Trace stecken.

---

### 2026-12-20 — Start von `loom-lab` (`Übernommen`)
- **Idee:** Sauberes R&D-Repository getrennt vom archivierten BA-Repo (`bachelor-thesis`, Tag `ba-abschluss`) und vom Produktions-Repo (`loom`). Zentraler Ansatzpunkt: **Subscriptions** + tiefes Verständnis von **`comemo`** als Kern aller Laufzeit- und Inkrementalitätsgewinne.
- **Umsetzung:** Baseline aus BA-Code-Abgabe + `tests/11_local_fixpoint/local_fixpoint.typ` (`mode=subscribe`) + `engines/subscription-poc/` + `micro-benchmarks/` + Watch-Profiler `scripts/trace_watch.py` (`comemo` Cache-Hits pro Edit) + `lab.sh`.
- **Ergebnis:** Arbeitsfähiges R&D-Setup mit einheitlicher CLI, `LAB_LOG.md` und `LEARNINGS.md`.
- **Fazit / Nächster Schritt:** Als Erstes `comemo` im Detail sezieren (Hashing, Boxing-Break-even, Closure-Captures, Watch-Eviction) und messen, wie sich `subscription-poc` im *inkrementellen* `typst watch` gegenüber `escalating` verhält (in der BA lag der Fokus des Vorversuchs auf Erstkompilierungs-Rechenzeit).

---

### 2026-11-01 — BA-Vorversuch: Explizite Subscriptions (`Teilweise` / Ausgangspunkt für R&D)
- **Idee:** Motifs deklarieren über `subscribe: (("schedules", sp.id), ...)` explizit, welche Pfade des injizierten Kontexts sie lesen. Nur betroffene Subscriber werden neu markiert und erhalten nur ihre abonnierten Ausschnitte.
- **Umsetzung:** `engines/subscription-poc/` (in der BA: `dbutt-folding-subscription`, Abschnitt 8.3; noch früherer `subscribe`/`expose`-Ansatz im BA-Tag `archive/exp-dependency-graph`).
- **Ergebnis (Programmplanung 11, Erstkompilierung, BA-Messreihe 01.11.2026):**
  - Auswertungen (Scope + Measure) fast halbiert: **1698** statt **3180** (`escalating` lokal) — praktisch am theoretischen Minimum (**1697**).
  - **Aber Rechenzeit langsamer:** erste Fassung **779 ms**, optimierte Fassung ohne Vergleichs-Hilfsfunktionen **614 ms** vs. **565 ms** bei `escalating` (lokaler Store).
- **Fazit / Nächster Schritt:** Weniger Auswertungen gewinnen nichts, wenn die Buchführung im Typst-Userland teures `comemo`-Argument-Hashing oder Re-Allokation verursacht. Zu klären: (1) Wie schnell ist `subscription-poc` unter `typst watch` bei kleinen & cross-subproject Edits? (2) Wie baut man Subscription-Buchführung **comemo-freundlich** (minimaler Hash-Aufwand, maximale Cache-Wiederverwendung)?

---

### 2026-11-01 — BA-Baseline: Statisches Pruning + Lokaler Store (`Übernommen` als Baseline)
- **Idee:** Phase 0 (DBUT-Pruning & Skeleton-Folding) entfernt statische Knoten vor der Fixpunktschleife; `escalating` kapselt lokale Fixpunkte im `store` und eskaliert nur bei Änderungen nach oben.
- **Umsetzung:** `pipeline/transducer.typ`, `pipeline/state-tree.typ`, `engines/{remeasure,state-tree,escalating}/`.
- **Ergebnis (BA-Messreihe 01.11.2026, Typst 0.15.0):**
  - **Erstkompilierung:** −45 % bis −66 % Gesamtlatenz gegenüber v0.1.1 in fünf Testdokumenten; Engine-Zeit auf 9–74 % reduziert.
  - **Inkrementell (`typst watch`, Ziel < 400 ms Doherty-Schwelle):**
    - Programmplanung (11), lokale Signaländerung: **101 ms** (`escalating` lokal) vs. **508 ms** (global); Speicher unter `typst watch`: **258 MiB** statt **1,6 GiB** (v0.1.1).
    - **Offene Grenze:** Sobald eine Änderung über Teilprojektgrenzen / Wurzel läuft, steigen die Latenzen wieder deutlich über 400 ms (**632–745 ms** bei verlinkter Programmplanung; **1,1–2,1 s** bei großen Generator-Dokumenten 06/07).
- **Fazit / Nächster Schritt:** Ohne Wissen darüber, welche Werte ein Motif tatsächlich liest, bleiben globale/grenzüberschreitende Änderungen teuer. `escalating` (lokal) + `state-tree` sind die Messlatte, die jeder neue Ansatz schlagen muss.
