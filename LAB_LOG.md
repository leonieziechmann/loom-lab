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

### 2026-12-26 — `invoice-pro-turbo`: End-to-End-Performance-Limit mit allen `loom-lab`-Erkenntnissen (`Übernommen`)
- **Idee:** Alle erarbeiteten `comemo`-, Compiler- & Architektur-Hebel (`LEARNINGS.md` 1–25) systematisch per `--timings`-Profiling in 3 Durchläufen auf das volle `invoice-pro`-Szenario anwenden (25, 100 und 250 Sprints) und in 3 Ablationsstufen (`turbo-table`, `turbo-chunked`, `turbo-max`) gegen `v0.1.1`/`v1`/`v2`/`v3` messen.
- **Umsetzung:** `experiments/014-invoice-pro-turbo/` (`engine-slim.typ` ~260 LOC Release-only 1-Pass Loom v3, `core.typ`, `lib-{table,chunked,max}.typ`, `bench_turbo.py`, `bench_results.json`, `out/turbo_*.pdf`). Kernhebel: (1) Import-Cut **91 → 6 Dateien** (`−55 ms` Cold / `−3,6 ms` Watch, kein eagerly importiertes `@preview/sepay`/`ibanator`/`rustycure`/`dev`/`debug`), (2) Zero `Func::with` / `mutator.batch` / `types.require`-Rekursion / `motif()`-Wrapper + inlined `item`/`bundle`-Mathematik + schneller Zifferngruppierer, (3) `metadata`-geboxte `locale`/`theme`/`scope`/`agg`/`item`-Handles + getrennte `(money, meta, box)`-Signale (Text-Edit-Firewall + O(1)-Per-Item-Formatting), (4) Eliminierung der ~900 Spacer-/Dummy-Zellen in `table.typ` (`→ ~180` Zellen, `hyphenate: false`) und optional **B=8-Chunked Fixed-Column Layout Rows** (bricht Typsts monolithisches `layout_table`!).
- **Ergebnis (100 % exakte Finanz-Parität `98.224,50 €` netto / `116.863,24 €` brutto; symmetrisches `/dev/shm`):**
  - **25 Sprints (`05_invoice_pro`):**
    - **Clean Cold:** `v0.1.1 445,6` | `v1 313,2` | `v2 230,6` | `v3 226,4` → **`turbo-table 85,3 ms` (`2,65×` vs. `v3`)** | **`turbo-chunked 79,1 ms`** | **`turbo-max 75,2 ms` (`5,93×` vs. `v0.1.1`, `3,01×` vs. `v3`!)**.
    - **Live Watch (Preis / Text):** `v0.1.1 189,9 / 41,4` | `v3 35,1 / 30,5` → **`turbo-table 13,2 / 12,2 ms`** | **`turbo-chunked 10,4 / 9,2 ms`** | **`turbo-max 9,9 / 9,0 ms` (`19,2×` vs. `v0.1.1`, `3,55×` vs. `v3`; `compile` nur `5,2 ms`, Layout `0,78 ms`!)**; Peak-RAM **`42,1`** vs. `91,1` (`v3`) / `173,0 MiB` (`v0.1.1`, **4,11× weniger!**).
  - **250 Sprints (~1.010 Motifs, ~35 Seiten):** `v3` `1345,4 ms` Cold / `219,4 ms` Watch / `373,3 MiB` → **`turbo-table` `527,1 / 70,0 ms / 163,8 MiB`** → **`turbo-chunked` `463,4 / 41,3 ms / 92,1 MiB`** → **`turbo-max` `450,4 ms` (`2,99×`) / `39,3 ms` Preis / `38,4 ms` Text (`5,78×`!) / `90,0 MiB` (`4,15×` weniger RAM!)**.
- **Fazit / Nächster Schritt:** In realen Typst-Paketen liegen nach Optimierung der Reaktivitäts-Engine (`v3`) weitere **3× Cold / 3,5–5,8× Watch / 2–4× RAM** allein im Paket- & Layout-Design (`Tracked<dyn World>`-Import-Budget, Zero-`Func::with`, `metadata`-Boxed-Context und **B=8-Layout-Chunking** gegen monolithisches `layout_table`!).

---

### 2026-12-26 — Loom v3 Dev-QoL Ergonomie-Pass: Alle 5 Real-World-Pain-Points gelöst (`Übernommen`)
- **Idee:** Alle 5 bei der `invoice-pro`-Migration aufgetretenen Ergonomie-Reibungspunkte direkt in `engines/loom-v3/` lösen und `invoice-pro-v3` darauf umziehen: (1) kein wiederholtes `key:` in Tests/Reports, (2) minimale `partial: true`-Mocks mit Typ- & Tippfehler-Prüfung, (3) einheitliche kommalose Block-DSL für `scope`/`agg`/`pre`/`post`, (4) benannte transparente Wrapper (`motif(label: ...)`) + 2D-kollisionsfreier 4-Kanal-Graph (`channels:`-Filter), (5) `scope.resolve(...)` für Leaf-Parameter.
- **Umsetzung:** `engines/loom-v3/{matcher,provider-rules,provider,scope,setup,test,dev,debug}.typ` + Refactor von `experiments/013-invoice-pro-v3/invoice-pro-v3/{loom-wrapper,components/{root,line-items,bundle,item,modifier,bank-details,payment-goal,signature}}.typ` & `test_providers.typ`. Wichtig: `provider`/`test`/`debug` blieben echte Typst-Module (statt Dicts) durch `key: auto` + `__synthetic`-Matching in `dev.typ`; im 2D-Graph-Placer Typst-By-Value-Closure-Capture (`find-free-pos(placed, ...)`) + Fan-Out-Ports behoben.
- **Ergebnis:**
  - **Alle 3 Suiten 100 % grün:** Exp 011 Release-Kompatibilität PASS; Exp 012 `7/7` + `0.0000pt` X-Ray-Shift PASS; Exp 013 **4/4 100 % SHA-256 bit-identische PDFs & ZUGFeRD PDF/A-3b** + **6/6 Provider-Tests** (0 `key:`-Args, 1-Zeilen-`partial: true`-`p.post`, inkl. Typ- & Tippfehler-Guard!).
  - **Null Performance-Regression (`05_invoice_pro`, `/dev/shm`):** Cold `v3 224,3 ms` (`eval 152,8`) vs. `v2 232,5 ms` / `v0.1.1 439,4 ms`; Live-Watch `signal-2` `v3 31,4 ms` (`eval 13,3 ms`) vs. `v2 35,8 ms` (`17,7 ms`) / `v0.1.1 167,2 ms` (`148,0 ms`).
  - **Visuelle PDF-Prüfung (`out/invoice_pro_v3_dev_clean.pdf`, S. 4–6):** `apply(tax)` statt anonymem `motif` in Graph, Baum & Health; **0 überlappende Kanten-Labels** auf allen 9 Knoten & 18 Kanten.
- **Fazit / Nächster Schritt:** Alle 5 Praxis-Reibungspunkte sind sauber und ohne Release-Overhead gelöst.

---

### 2026-12-26 — Echte Real-World-Migration: `invoice-pro` (65 Dateien, ZUGFeRD & DIN-5008) auf Loom v3 (`Übernommen`)
- **Idee:** Das komplette reale `invoice-pro`-Paket (`v0.4.0`, 65 Dateien / 8.346 LOC) sauber ohne Legacy-Zweige auf `engines/loom-v3/` portieren — inkl. neuer Block-DSL-`schemas.typ`, reinem **1-Pass** ohne `injector`, Provider-Unit-Tests, DIN-5008 Dev-X-Ray + Report und direktem Cold-/Watch-Benchmark gegen `v0.1.1`, `v1` und `v2`.
- **Umsetzung:** `agg.many((Item, Bundle), tagged: true)` (geordnete Multi-Schema-Aggregation) in `engines/loom-v3/{agg,engine}.typ` ergänzt + 20-mm-Narrow-Margin-Support in `debug.typ`; sauberer Port in `experiments/013-invoice-pro-v3/invoice-pro-v3/` (`schemas.typ`, `loom-wrapper.typ`, `invoice.typ`, 8 `components/`, 3 pure `logic/`-Module ohne Wrapper-Motifs, `utils/types.typ`; `display-matcher.typ` gelöscht; **49 / 65 Dateien komplett unberührt**); `test_providers.typ`, `showcase_dev_invoice.typ`, `verify_and_bench.py`.
- **Ergebnis:**
  - **Code-Reduktion:** Portierte Dateien schrumpfen inkl. neuer 191-Zeilen-`schemas.typ` von **`2.870 → 1.810` LOC (−1.060 LOC = −36,9 %)**; alle `__parent`-Hacks, `assert-direct-parent`, manuelle `assert(len <= 1)` und der Pass-2-`injector` entfallen komplett.
  - **100 % Bit-Identische SHA-256 PDF- & ZUGFeRD-Parität (4/4 Fixtures):** `main.typ` (`027ee19edb449c65`), `zugferd_en16931` PDF/A-3b inkl. `/factur-x.xml` (`52dd942b41ae4071`), `edge_full` mit nested Bundles/Misch-MwSt/`inclusive`/inline-Modifier/EPC-QR (`a9051116db2437f1`), `small_biz` (`9484421c7ecd3870`).
  - **Provider-Unit-Tests & Dev-PDFs:** `test_providers.typ` **5/5 PASSED** (isolierte Tests für `bank-details`/`payment-goal` via `p.post`, `bundle`-Mischsatz-Split via `provider.child`, Negativ-Guards; `matcher.explain` deckte dabei real auf, dass `group-by-tax` `tax.label` bei virtuellen Bundle-Items weglässt!). DIN-5008 Dev-PDFs (`out/invoice_pro_v3_dev_{clean,bugs}.pdf`) rendern Falt-/Lochmarken, EPC-QR, Zero-Displacement-X-Ray & 4-Seiten-Report sauber.
  - **Performance (`05_invoice_pro`, 25 Sprints, symmetrisches `/dev/shm`):**
    - **Clean Cold (Median 5×):** `v0.1.1` `435,6` | `v1` `308,1` | `v2` `233,7` (`eval 156,6`) → **`v3` `224,0 ms` (`eval 147,0 ms`)** (**1,94×** vs. `v0.1.1`, **−4,2 % / −6,1 % Eval** vs. `v2`!).
    - **Live Watch `signal-2` (1 Item):** `v0.1.1` `228,2` (`eval 203,0`, `138,3 MiB`) | `v1` `96,1` (`77,6`, `99,3 MiB`) | `v2` `37,8` (`18,8`, `76,9 MiB`) → **`v3` `31,9 ms` (`eval 13,7 ms`, `76,9 MiB`)** (**−27,1 % Eval vs. `v2`**, **7,15× schnellerer Watch / 14,8× weniger Eval vs. `v0.1.1`**!).
- **Fazit / Nächster Schritt:** `invoice-pro` läuft auf Loom v3 schneller, sauberer (−1.060 LOC), typgeprüft, isoliert testbar und mit integriertem pure-Typst X-Ray/Dev-Report bei 100 % bit-identischer PDF- & ZUGFeRD-Ausgabe.

---

### 2026-12-26 — Loom v3 Dev QoL: Block-DSL Schema (`matcher`), Provider-Testing & 100 % Pure-Typst Visual Debugging (`Übernommen`)
- **Idee:** Dev-Erfahrung für Paketautoren auf Produktionsniveau heben — komplett intern in Typst ohne externe Pakete und mit **0 % Overhead im Release-Build**: (1) Block-DSL `schema.schema("...", { import schema.rules as r; ... })` auf Basis von `loom.matcher`, (2) optionales Dev-Type-Checking mit Per-Key-Provenance, (3) komponierbares Provider-Pattern für isolierte Unit-Tests aller 4 Kanäle, (4) pure-Typst Visualisierungs-Seiten + non-invasives **Zero-Displacement X-Ray** für komplexe Layouts.
- **Umsetzung:** `engines/loom-v3/{matcher,schema-rules,schema,provider-rules,provider,test,dev,debug,runtime,setup}.typ` + `experiments/012-dev-qol-and-visual-debug/{test_dev_qol.typ,showcase_invoice_complex.typ,showcase_project_dag.typ,verify_all.py}` + visuelle Prüfung aller gerenderten Showcase-PDFs (`out/*.pdf`).
- **Ergebnis:**
  - **Korrektheit:** Exp 011 `test_features.typ` **PASSED** (100 % Release-kompatibel); Exp 012 `test_dev_qol.typ` **7/7 Testgruppen PASSED** (alle 13 `schema.rules`, tiefe `matcher.explain`-Pfadfehler, Provenance über überschriebene Keys, Mock-Drift-Guard + `raw: true`, `provider.child`/`p.post`/`p.link`, Dangling-Link & exakter Zyklusring).
  - **Zero-Displacement X-Ray mathematisch bewiesen:** Auf mehrseitiger komplexer Rechnung (2-Spalten-Header, 32-Zeilen-Tabelle über Seite 1→2, Inline-Motifs im Fließtext, verschachtelte Bundles) liefern **alle 3 X-Ray-Modi** (`gutter`, `boxes`, `errors`) über `<loom-xray>`-Anker + `page(foreground/background)` + 1D-kollisionsfreie Rand-Badges exakt **`max_dx = 0.0000pt, max_dy = 0.0000pt`** bei unveränderten Seitenumbrüchen!
  - **100 % Pure-Typst Debug-Seiten:** `debug.diagnostics` (Matcher-Diff- & Provenance-Cards), `debug.graph` (Vektor-4-Kanal-Schema- & WCC-Cluster-Graph inkl. Kahn-Reihenfolge & rotem Zyklusring), `debug.tree` (einklappender Baum + 5-Schichten-Inspektor), `debug.health` (B=8 / `agg.only` / Post / Performance-Lints).
- **Fazit / Nächster Schritt:** Alle Dev-QoL-Bausteine sind voll lauffähig, rein Typst-nativ und nachweislich layout-neutral. Nächster Schritt: Rückmeldung zur API/Visualisierung einholen und bei Bedarf echtes `05_invoice_pro` darauf portieren.

---

### 2026-12-25 — Loom v3 Voll-Optimierung (`engines/loom-v3/`) & Voller Test-11 Head-to-Head (`Übernommen`)
- **Idee:** Komplette produktionsreife Comemo-First Loom-v3-Engine (`schema`, `pre`, `scope`, `agg`, `post`, `WCC-Merkle`, `debug`) bauen, per `--timings`-Profiling in zwei Durchläufen maximal durchoptimieren und gegen `v0.1.1`, `v1`, `v2 (comemo-scope)` sowie natives `typst state` (Kaltstart + echtes `typst watch` + `SHA-256`-PDF-Parität + `VmHWM`-RAM) messen.
- **Umsetzung:** `engines/loom-v3/{schema,scope,agg,pre,post,engine,runtime,setup}.typ` + `experiments/011-loom-v3-full-opt/{test_features.typ,bench_watch_stress_v3.typ,bench_invoice_watch.typ,bench_test11_real.typ,run_v3_suite.py,bench_head_to_head.py,v3_opt_pass1.json,v3_opt_pass2.json,head_to_head_results.json}`. Pass-2-Tuning: Zero-Alloc `body == none`-Leaf-Fast-Path in `_preprocess`, inlined Container-Planung, **Topology-vs.-Payload-Split** (`_kahn-small` `n <= 32`, `_plan-wcc-topo` `n > 32`), `draw: none` B=8 Auto-Chunking + op-getaggtes assoziatives `__fold:sum/max` + `agg.only`-Firewall am Blatt-Chunk, inlined Link-Resolver & Single-Pass-Aggregator (kein rohes `cur-pubs`/`frames`-Hashing), gescopte `post-bank`/geslicte `post-env`, 3+-Level-`scope.get`-Fix.
- **Ergebnis:**
  - **Korrektheit:** `test_features.typ` **4/4 OK** (inkl. negativem `schema.parents`-Guard); **5/5 SHA-256 bit-identisches PDF (`v2 == v3`)** auf vollem Test 11.
  - **Pass 1 → Pass 2 Sprung (11-Edit Stresstest, S=80 / ~911 Motifs):** `0_init` Weave `329,0 ms` (`fixpoint`) → `251,9 ms` (Exp 010 `wcc`) → `192,1 ms` (Pass 1) → **`88,5 ms`** (Pass 2 = **3,72×** vs. `fixpoint`, `eval_box` **7,94×**, `prep` `−66 %`, `kahn` `−70 %`). Topology-Split hält `kahn = 0,01–0,02 ms` bei Wert-Edits (`10_val_in_giant` **`24,4`** vs. `97,2 ms` = **3,98×**); `9_giant_wcc` **`99,2`** vs. `714,6 ms` (**7,20×** total / **9,53×** Weave); Peak-RAM **`63,7`** vs. `193,6 MiB` (**3,04×**, nur `+7,8 MiB` über 10 Stürme).
  - **`invoice-pro` Live Watch (1 Pass, 0 Injector):** **250 Bundles (1.257 Motifs)**: Cold `371,3 ms`, Typo-Edit **`16,1–17,9 ms`** (**1** Measure-Miss / **0** Draw-Misses via `agg.only`), Preis-Edit **`19,2–22,4 ms`** (**4** Misses via `draw: none` B=8), Peak-RAM **`55,2 MiB`** komplett flach (25 Bundles: `6,3 ms` Typo, `9,0 ms` Preis, `37,3 MiB`).
  - **Voller Test-11 Head-to-Head Cold (3× interleaved Clean Median, alle Tabellen & PDF):** `S40_l0.0` **`479,2 ms`** (**5,97×** vs. `v0.1.1` `2862,9`, **1,77×** vs. `v1` `848,7`, −13 % vs. `v2` `551,2`, −19 % vs. `state` `591,8`); `S40_l0.3_fwd` **`476,2 ms`** (**2,31×** vs. `state` `1101,4`); `S40_l0.6_fwd` **`485,5 ms`** (**3,09×** vs. `state` `1497,9 [NC!]`, komplett flach über `l=0..0.6`!); `S160_l0.3_back` **`1368,5 ms`** (`ev 624,7` = **−40,0 % Eval** vs. `v2` `1719,7`, **1,50×** vs. `state` `2055,4`); `S160_l0.3_fwd` **`1453,3 ms`** (`ev 603,0` = **−39,6 % Eval** vs. `v2` `1778,9`, **9,57×** vs. `state` `13910,6 [NC!]`).
  - **Voller Test-11 Live Watch (`S=160, l=0.3, fwd`):** `0_init` **`v3` `1340 ms` / `253,5 MiB`** vs. `v2` `1870 ms` / `282,1 MiB` vs. `state` `18660 ms` / `754,8 MiB`. Edits 1–4: **`v3` `203–226 ms`** (`eval 6,1–18,3 ms`, `HWM 347,5 MiB`) vs. `v2` `188–244 ms` (`eval 5,5–27,0 ms`, `361,8 MiB`) vs. `state` **`14.630–19.400 ms`** (**82×–86× langsamer!**) & **`1937,9 MiB`** (**5,58× mehr RAM!**).
- **Fazit / Nächster Schritt:** `engines/loom-v3/` schlägt alle Vorgänger (`v0.1.1`/`v1`/`v2`) und natives `typst state` in Kaltstart, Watch-Eval, Topologiestürmen und RAM bei vollem v3-Feature-Set. Nächster Schritt: Portierung von `05_invoice_pro` (und optional Standard-Helfern) auf `engines/loom-v3/` oder Integration als neues Release-Ziel.

---

### 2026-12-25 — Live `typst watch` Topologie-Stresstest: WCC-Merkle-Reorder vs. Fixpoint vs. Naive (`Übernommen`)
- **Idee:** Empirisch in echtem `typst watch` (inkl. `comemo`-Treffern & `VmHWM`-RAM) prüfen, wie sich Pre-Guided Reordering bei Alltags-Edits, Einfügen, Live-Zyklen, 50-%-/100-%-Topologiestürmen und pathologischer Riesen-WCC (`links=0.85`) verhält — und belegen, warum naives globales Reordering im Watch versagt.
- **Umsetzung:** `experiments/010-watch-topology-stress/` (`tracker_v3.typ`, `engine_wcc.typ` [Comemo-First Engine ohne globale `nodes`-Tabelle: `fixpoint` mit B=8-Merkle-Slicing vs. `wcc` mit Windowed-8 Unlinked-Chunks + WCC-Partition + lokalem `_kahn-wcc` + isoliertem Zyklus-Fallback], `doc_harness.typ`, `run_watch_stress.py` im `/dev/shm`-Watch über 11 isolierte Edits auf S=80 / ~911 Motifs, `watch_stress_results.json`).
- **Ergebnis (`actual == expected` auf allen 10 azyklischen Edits, 100 % Parität):**
  - **Naive Global-Box (`Exp 009`) stirbt im Watch:** Selbst bei einem 1-Task-Edit (`1_val_single`) `0 / 911` Box-Hits → **`251,2 ms`** (`kahn 39,6 ms`) vs. **`8,4 ms`** (`wcc`) = **30× langsamer**!
  - **Alltags-Edits (`fixpoint` vs. `wcc`, `reported_ms`):** `1_val_single` `6,9` vs. `8,4 ms` (+1,0 ms `prep`-Planung, `eval` `1,4 → 0,8 ms`), `2_val_chain` `10,0 → 8,2 ms`, `3_topo_add_link` `9,8 → 9,6 ms`, `4_topo_flip_link` `9,6 → 7,2 ms`, `5_topo_insert_sp` (Pos 3, verschiebt 77 Indizes) `13,8 → 10,2 ms` (Weave `5,7 → 3,4 ms`, weil alle 15 WCCs positionsunabhängig bleiben!).
  - **Starke Topologie-Änderungen & Extreme (`fixpoint` vs. `wcc`):**
    - `6_live_cycle` (`TP 10 ↔ TP 20` beim Tippen): `120,6` → **`47,6 ms`** (**2,53×**, Zyklus auf genau 1 WCC isoliert, RAM bleibt bei `60,2 MiB`!).
    - `7_storm_50pct` (50 % Links neu): `98,8` → **`40,5 ms`** (**2,44×**, Weave **3,03×**, Kahn nur **`0,8 ms`**, Misses `1222 → 362` = −70 %).
    - `8_storm_100pct` (100 % `fwd → back`): `103,3` → **`71,6 ms`** (Weave `90,0 → 47,9 ms`, Kahn `1,1 ms`, Misses `1292 → 387`).
    - `9_giant_wcc` (`links=0.85`, 68/80 SPs in 1 WCC): `714,6` → **`125,6 ms`** (**5,69×**, Weave **7,26×**, Misses `7348 → 762` = −90 %).
    - `10_val_in_giant` (1 Edit IN der 68er WCC): `97,2` → **`36,2 ms`** (**2,69×**, Misses `959 → 149`, weil unveränderte Kinder *in* der WCC `_eval-box` in O(1) treffen!).
  - **Peak-RAM (`VmHWM` über alle 11 Edits):** `fixpoint` `75,7 → 193,6 MiB` (`+117,9 MiB`), `naive` `69,1 → 159,6 MiB`, **`wcc` `60,2 → 75,9 MiB`** (**+15,7 MiB = 2,55× weniger Peak-RAM!**).
- **Fazit / Nächster Schritt:** WCC-Merkle-Reordering hält nicht nur im Kaltstart (−50 %), sondern gewinnt gerade bei **starken Topologieänderungen, Live-Zyklen und Watch-RAM** massiv gegenüber B=8-Fixpoint. Verbleibender +1 ms `prep`-Overhead bei reinen Wert-Edits lässt sich in der Produktion per **Topology-vs.-Payload-Split** komplett auf 0 ms drücken.

---

### 2026-12-25 — Loom v3 Prototyp (`Schema + agg + Pre/Post + Reorder`) & Kosten-Nutzen-Analyse (`Läuft`)
- **Idee:** Vertrautes Loom-Muster (`scope → measure → draw`) behalten, aber um `schema` (inkl. `parents:` & Debugging), deklaratives `aggregate` (mit `only:` & `.compute`), zwei garantierte azyklische Signalstufen (`Pre → Intertwine → Post → Draw`) sowie optionales Pre-Guided Sibling Reordering (`pre.link`/`pre.links`) erweitern; Reordering-Kosten vs. -Nutzen und Dokument-Potenzial (insb. `05_invoice_pro`) empirisch messen.
- **Umsetzung:** `experiments/009-loom-v3-stages/` (`loom_v3/{schema,scope,agg,pre,post,engine,lib}.typ` mit `metadata(...)`-O(1)-Boxing für `nodes`/`pre-data`/`states` und umschaltbarem `reorder: none|program|all` + automatischem Jacobi-Fixpunkt-Fallback; 4 Demos `invoice_pro_v3`, `exam_v3`, `ledger_v3`, `project_reorder` [identischer Test-11-Generator]; `bench_reorder.py`, `parse_phases.py`, `bench_results.json`).
- **Ergebnis:**
  - **Korrektheit:** **4/4 Demos + negativer Schema-Parent-Guard OK** (`invoice_pro_v3`: 132 Motifs, **1 Pass, 0 Injector**, Live-Debug-Graph mit allen Schema-/Agg-/Post-Kanten; `exam_v3`: 1 Pass, 40 Pkt.; `ledger_v3`: 1 Pass, End 416 / Min −184 EUR; `project_reorder`: **100 % Parität `none == program == all == expected`** für `back` und `forward`).
  - **Reordering Kosten-Nutzen (Clean Compile Median 3× interleaved + isolierte `--timings`-Kahn-Zeit, mit aktivem `comemo`-Subtree-Caching):**
    - **Zero-Link Fast-Path (`invoice_pro_v3`, 0 Links):** `0,29 ms` bei 132 Motifs (`0,9 %` Weave), `3,29 ms` bei 1.257 Motifs (`1,1 %`) — mit statischem Skeleton-Bit sogar `0,00 ms`.
    - **`S=40, links=0.3, fwd` (455 Motifs, 404 Kanten):** `none` `362,8 ms` (`11.965` Measures, `5` Prog-Runden) → `program` **`287,3 ms`** (`1,26×`, Netto-Kahn `+0,95 ms` spart `−71,1 ms` Intertwine = **75:1 ROI**) → `all` **`200,2 ms`** (**`1,81×`**, `455` Measures = **−96,2 %**, Kahn `12,30 ms` / `12,1 %` Weave).
    - **`S=80, links=0.6, fwd` (911 Motifs, 813 Kanten):** `none` `806,9 ms` (`29.226` Measures) → `program` **`525,7 ms`** (`1,53×`, Netto-Kahn `+0,61 ms` spart `−359,8 ms` = **>500:1 ROI**) → `all` **`326,0 ms`** (**`2,48×`**, Intertwine `668,4 → 86,8 ms` = **7,7×**, Kahn `24,81 ms` / `13,0 %` Weave).
    - **`S=160, links=0.3, fwd` (1.744 Motifs, 1.466 Kanten):** `none` `1045,8 ms` (`53.418` Measures, `6` Runden) → `program` **`817,3 ms`** (`1,28×`) → `all` **`503,7 ms`** (**`2,08×`**, `1.744` Measures = **−96,7 %**, Kahn `47,91 ms` ≈ **~18 µs/Kante**; `back` `527,7 ms` praktisch identisch!).
  - **`invoice_pro_v3` Skalierung & `debug: true`:** `25 Bundles` (132 Motifs) `115,2 → 117,1 ms` (**+1,6 %** Debug-Overhead, `post` `1,60 ms`); `100 Bundles` (507) `213,1 → 221,5 ms` (**+3,9 %**); `250 Bundles` (1.257) `393,1 → 421,2 ms` (**+7,2 %**).
  - **Architektur-/Watch-Befunde (`invoice-pro` + `comemo`):** (1) `invoice-pro` wird reines **1-Pass**-Dokument ohne `injector` (halbiert Watch-Churn auf `root`/`payment-goal`/`bank-details`), spart 27→3 Z. in `root.typ` + `__parent`-Hack; (2) echtes `tax-applicator.typ` braucht `item.name`/`desc` gar nicht → `agg.only(...)` isoliert Text-Edits komplett vor Steuer/EPC-QR; (3) `draw: none` B=8-Auto-Chunking (158/163 Motifs in `05_invoice_pro`) + assoziatives `agg.sum`-Folding skaliert große B2B-Rechnungen auf $O(\log N)$; (4) für `typst watch` darf Reordering nicht flach sortieren, sondern per **WCC-Chunking** (unverlinkte Geschwister behalten natives B=8-Chunking; verlinkte Ketten einzeln geboxt; 1-Pass halbiert/reduziert `evict(10)`-RAM um Faktor $L$).
- **Fazit / Nächster Schritt:** Sehr klarer Architektur-Gewinner: `Schema + agg` (Prio 1, 10/10 Dokumenttypen) + `Post` (Prio 2, 8/10) + `Pre` (Prio 3, 6/10) + `pre.link`/WCC-Reordering (Prio 4, 2,1–2,5× auf DAGs, 0 % Kosten wenn ungenutzt). Nächster Schritt: Entscheidung über schrittweise Integration in `engines/comemo-scope/` (Start mit `Schema + agg` + `draw: none` B=8-Chunking + `Post` auf realem `05_invoice_pro`).

---

### 2026-12-22 — UX-Überarbeitung: Modell A2 (Typed Entities) vs. Modell D2 (First-Class Flows) (`Läuft`)
- **Idee:** Modell B (80-Frame-Rekursionslimit) und C (Hand-Toposort) verworfen. Die beiden verbleibenden Tiefe-1-Modelle radikal auf sofortige Lesbarkeit & klares Mental Model umbauen: String-Suppe durch echte Handles ersetzen, Mikro-Zellen zu grobkörnigen Typst-Blöcken zusammenfassen, High-Level-Muster statt manueller `prev`-Verkabelung.
- **Umsetzung:** `experiments/008-ux-api-refinement/` (`ast.typ`, `engines/model_a2_entities.typ` [Typed `schema` `Task.ef`, `context-key`, benannte `compute`/`fields`-Blöcke, `prev(..., fallback:)`, `sum`/`max-of`/`counter`, `view(...)`], `engines/model_d2_flows.typ` [First-Class-Leitungen `flow-inherit`, `flow-counter`, `flow-scan` mit `entry-of`/`exit-of`, `flow-seen`, `flow-sum` mit `subtotal`+`total`, `flow-table`, `flow-edges` mit `incoming`/`outgoing`, `flow-feedback`], 8 Szenario-Dateien `s1..s4` + `verify.py`).
- **Ergebnis:** **`verify.py` 8/8 OK** (100 % Parität zu Exp 007, Call-Tiefe 1).
  - **Objekt-Brille (A2):** Glänzt bei objekt-zentrierten Multi-Pass-Knoten wie `s2_project` (CPM: 91 LOC, nur 2 normale Typst-Blöcke `forward`/`backward` auf `task`) und `s1_exam` (`92 LOC`, `view()` für Deckblatt).
  - **Schaltplan-Brille (D2):** Unfassbar klar bei dokumentweiten Flüssen — `s4_ledger` braucht nur EINEN `flow-scan` (`month` liest `entry-of`/`exit-of` ohne jede Verkabelung!), `s3_mix` löst First-Use-Akronyme in 10 Zeilen mit `flow-seen`, und `flow-edges` macht Vor-/Rückwärts-Kanten (`incoming`/`outgoing`) selbsterklärend. Bei CPM (`s2_project`) entstehen dafür viele einzelne Leitungen im Kopf (9 Flows).
- **Fazit / Nächster Schritt:** Entscheidung anhand des direkten A2-vs.-D2-Codevergleichs, welches Mental Model (Objekte A2, Schaltplan D2, oder gezielte Synthese) wir als finale Loom-v3-API ausarbeiten und danach auf unsere `comemo`-Engine abbilden.

---

### 2026-12-22 — UX-Research: 4 naive Datenfluss-Modelle im Usercode-Vergleich (`Läuft`)
- **Idee:** Nach einer User-First-Analyse von 9 Dokumenttypen (7 Datenfluss-Urformen `P1`–`P7` + Domänen-Komposabilität `Q`) vier grundlegend verschiedene naive Engines bauen (Fokus 100 % auf Expressiveness & Autoren-UX, nicht auf Speed) und anhand derselben 4 Real-World-Szenarien direkt im Usercode vergleichen.
- **Umsetzung:** `experiments/007-ux-dataflow-models/` (`ast.typ`, 4 Engines: `model_a_cells` deklarative Attribut-Zellen, `model_b_pull` Salsa-artiges `ask`, `model_c_layers` geschichtete Domänen-Solver, `model_d_algebra` explizite Fluss-Primitiven `inherit`/`fold`/`scan`/`broadcast`/`dag-ref`/`backlinks`/`iterate`; 16 Szenario-Dateien `s1_exam`, `s2_project` [Forward-Link + CPM-Backward-Pass], `s3_mix` [3 Pakete + Cross-Domain-Brücke + Anti-Zyklus-Schachtelung `Q`], `s4_ledger_budget` [Saldo-Scan + Budget-Fixpunkt]; `verify.py`).
- **Ergebnis:** **`verify.py` 16/16 OK** (identische Rechenergebnisse über alle 4 Engines).
  - **Usercode-Umfang (LOC gesamt über 4 Szenarien):** **B (`ask`) `408`** < **D (Algebra) `431`** < **A (Zellen) `438`** < **C (Layers) `546`** (C explodiert bei `s2_project`/CPM auf `163` vs. `87–93` LOC wegen manuellem Toposort, glänzt aber bei `s4_ledger_budget` mit `117` LOC).
  - **Wichtige Typst-/UX-Befunde:** (1) Reines rekursives Pullen (`model_b_pull`) lief schon bei nur 6 CPM-Tasks (~25 Hops) in Typsts hartes **80-Frame-Call-Depth-Limit** (und erst durch Vorab-Caching in `weave` darunter); die statisch-deklarativen Modelle **A** & **D** sowie **C** liefen **iterativ auf Call-Tiefe 1** (unbegrenzte Kettentiefe). (2) Lexikalisches `inherit("tax")` (D) schlägt mehrstufiges `ancestor(("bundle", "invoice"), "tax")` (A/B). (3) Direkte `draw(ask, body)`-Anzeigeknoten (B) sparen `attrs`-Spiegelung bei reinen Display-Komponenten (`deckblatt`, `ledger-head`).
- **Fazit / Nächster Schritt:** Usercode-Review durch die Autorin; danach Entscheidung für ein finales Zielmodell (oder Hybrid wie `D/A` mit Tiefe-1-Semantik + direktem `draw`-Read / Domänen-Kapselung), bevor wir es auf unsere `comemo`-Architektur abbilden.

---

### 2026-12-21 — Real-World-Migration: `05_invoice_pro` auf `comemo-scope` (Loom v2) (`Übernommen`)
- **Idee:** Das einzige reale Paket der Testsuite (`invoice-pro` v0.4.0, 65 `.typ`-Dateien / 8.346 LOC) auf `engines/comemo-scope/` umbauen, um den echten Migrationsaufwand für Paketautoren, fehlende v2-Ergonomie und die Performance im Real-World-Dokument zu messen.
- **Umsetzung:** Dual-kompatible Migration in `tests/05_invoice_pro/invoice-pro-src/` (`loom-wrapper.typ`, `invoice.typ`, 7 Komponenten `root`/`line-items`/`bundle`/`item`/`modifier`/`bank-details`/`payment-goal`/`signature`, 3 Logik-Dateien `modifier-applicator`/`tax-applicator`/`calc-bundle`), `05_invoice_pro` in `scripts/verify_v2.py` aufgenommen. Leaf-Motifs nutzen gehoistete `scope.build(get(...))` (`raw-self`), `signature` wurde zu reinem `draw-only`, `assert-direct-parent` läuft über statisches `__parent`-Tag (kein `sys.path`), `item(modifier: content)` über öffentliches 1-Pass-`weave`.
- **Ergebnis:**
  - **Migrationsaufwand:** **52 / 65 Dateien (80,0 %, 6.208 LOC) komplett unberührt** (alle Themes, Locales, ZUGFeRD, Utils, `calc-item`, User-Dokument `main.typ`). Nur **13 / 65 Dateien** angefasst (`+668 / −151` inkl. Dual-Compat-`else`-Zweigen; ein reiner v2-Port ohne Legacy-Fallback spart in den 11 Komponenten-/Logik-Dateien sogar **~120 LOC** ein, plus ~37 LOC in `loom-wrapper.typ`, solange v2 noch keine eigene Stdlib für `data-motif`/`compute-motif`/`query`/`matcher` bündelt).
  - **Korrektheit:** `./lab.sh v2` **23 / 23 OK**; **100 % bit-identisches PDF** auf `main.typ` (`027ee19edb44`), ZUGFeRD `en16931` PDF/A-3b (`cdf3eba4f816`), `edge_full` (nested `bundle`, `bank-details`, `inclusive` tax), `small_biz`, plus funktionierendes `item(modifier: discount(...))` und `assert-direct-parent`-Guard.
  - **Cold Compile (`05_invoice_pro`, `taskset -c 2`):**
    - Clean ohne `--timings` (Median 5× interleaved): `current-release` `425,6 ms` | `escalating` `306,1 ms` → **`comemo-scope` `237,4 ms`** (**−44,2 % vs. cr**, **−22,5 % vs. esc**).
    - Weave (`./lab.sh bench --runs 5`): `279,66` / `149,37` → **`79,56 ms ±0,38`** (**−71,6 % vs. cr**, **−46,7 % vs. esc**; Calls `656 → 182` = **−72,3 %**, Scope `326 → 15` / `0,36 ms`, Measure `326 → 163`, weil `line-items` in Pass 2 per O(1)-`comemo`-Hit übersprungen wird!).
  - **Inkrementelles `typst watch` (`./lab.sh watch --test 05_invoice_pro`):**
    - `basis`: Watch `444,2` / `284,1` → **`222,0 ms`** (Weave `289,9` / `137,0` → **`76,3 ms`**).
    - `signal-1` / `signal-2` (1 Item geändert): Watch `166,0 / 172,0` (`cr`) | `95,1 / 96,5` (`esc`) → **`36,0 / 33,6 ms`** (**Weave `12,0 / 11,0 ms`**, **6,6× schneller als `escalating`**, **13,2× als `current-release`**, nur **7 Measure-Misses** statt 168!).
    - Peak RAM (`VmHWM`): `138,5` (`cr`) / `99,6` (`esc`) → **`78,2 MiB`** (**−43,5 % / −21,5 %**, nur `+5,4 MiB` Wachstum über 5 Edits).
- **Fazit / Nächster Schritt:** Real-World-Migration ist überraschend kompakt und liefert selbst auf einem kleinen 163-Motif-Dokument massive Gewinne (**−47 %** Weave kalt, **6,6×** Watch-Weave). Vier konkrete Loom-v2-Befunde aufgedeckt: (1) fehlende v2-Stdlib-Helfer (`data-motif`/`compute-motif`/`apply`/`query`/`parent-kind`), (2) `B=8`-Auto-Chunking greift bisher nicht bei rein datengetriebenen (`draw: none`) Sequenzen (`engine.typ:401`), (3) 3-stufiges `scope.get(a, b, c, into: auto)` hat Nesting-Lücke (`engine.typ:582`), (4) Leaf-Pattern („gehoistetes `scope.build(get(...))` + Defaults in `measure`“) schlägt `mutator.batch` in Codegröße und Speed.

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
