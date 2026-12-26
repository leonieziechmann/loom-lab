# Exp 011 — Loom v3 Voll-Optimierung (`engines/loom-v3/`) & Head-to-Head Benchmark

Vollständige, durchoptimierte Produktions-Engine für **Loom v3** (`engines/loom-v3/`) mit allen v3-Features (`schema`, `pre`, `scope`, `agg`, `post`, `WCC-Merkle-Reordering`, `debug`) und gezieltem Pass-1 → Pass-2 Profiling-Tuning anhand von Typst-`--timings` und `LEARNINGS.md` (Befunde 1–21).

## Architektur & Optimierungs-Hebel in `engines/loom-v3/`

| Datei | Aufgabe | Kern-Optimierungen |
|---|---|---|
| `engines/loom-v3/schema.typ` | Typisierte Schemas + `parents:`-Guards | 0 % Kosten bei `debug: false`; `__`-präfixierte Meta-Keys |
| `engines/loom-v3/scope.typ` | Downward-Kontext (`get/put/drop/bind`, `from-pre`, `from-link`, `from-store`, `compute`) | Vorkompiliertes `scope.build`/`empty`, schließt v2-Lücke für 3+-Level-`scope.get(a, b, c)` |
| `engines/loom-v3/agg.typ` | Deklarative Kind-Aggregation (`one/many/sum/max/by-id/compute`) | Statische `fold-ops`-Erkennung (assoziatives B=8-Pre-Folding) & `only-by-kind`-Firewall |
| `engines/loom-v3/pre.typ` | Pre-Stufe (`counter/seen/link/links/edges/compute`) | Statische `needed-keys`/`has-ops`/`has-links` (0,00 ms Skip wenn ungenutzt) |
| `engines/loom-v3/post.typ` | Post-Stufe (`one/all/ancestor/by-id/scan/seen-list/compute`) | Statische `reqs`/`keys` für geslicte `post-env` |
| `engines/loom-v3/engine.typ` | Comemo-First Phase 0 / 0.5 / 1 / 2 Engine | Zero-Alloc `body == none` Leaf-Fast-Path; Inlined Container-Planning; **Topology-vs.-Payload-Split** (`_kahn-small` `n <= 32`, `_plan-wcc-topo` `n > 32` → `0,0 ms` Kahn bei Wert-Edits); balanciertes B=8-Auto-Chunking für **Drawing UND `draw: none`**; frühe `agg.only`-Projektion & op-getaggtes `__fold:sum/max` am Chunk; inlined Link-Resolver & Single-Pass-Aggregator (kein rohes `cur-pubs`/`frames`-Hashing); Inline-Leaves; `eq-box` O(1)-Zyklus-Fallback; gescopte `post-bank` + geslicte `post-env` (keine globalen Tabellen) |
| `engines/loom-v3/runtime.typ` | 4-Stufen-`weave(...)` | 1-Pass-Fast-Path ohne `injector`, 0-ms-Skip wenn `has-pre == false` / `post-reqs == (:)` |
| `engines/loom-v3/setup.typ` | Öffentliche API & `construct-loom(key)` | Key-capturing Closures ohne `Func::with`-Hashing (Befund 17/18) |

## Reproduktion

```bash
# 1. Feature-Testsuite + Pass-2 Stresstest (11 Edits) + invoice-pro Live Watch (25 & 250 Bundles)
wsl -- sh -lc 'cd /home/xayah/Documents/loom-lab && nix develop -c python3 experiments/011-loom-v3-full-opt/run_v3_suite.py'

# 2. Voller Head-to-Head auf echtem Test 11 (Cold 3x interleaved + SHA-256 PDF + Live Watch S=160 fwd)
wsl -- sh -lc 'cd /home/xayah/Documents/loom-lab && nix develop -c python3 -u experiments/011-loom-v3-full-opt/bench_head_to_head.py'
```

## Zentrale Messergebnisse

### 1. Pass 1 → Pass 2 Sprung & 11-Edit Topologie-Stresstest (`v3_opt_pass2.json`, S=80 / ~911 Motifs)
- **`0_init` Weave:** `329,0 ms` (`fixpoint`) → `251,9 ms` (Exp 010 `wcc`) → `192,1 ms` (`v3` Pass 1) → **`88,5 ms`** (`v3` Pass 2 = **3,72×** vs. `fixpoint`, **2,85×** vs. Exp 010 `wcc`; `prep` `−66 %`, `kahn` `−70 %`, `eval_box` **`7,94×`**).
- **Topology-vs.-Payload-Split:** `kahn = 0,01–0,02 ms` auf `1_val_single` (`8,7 ms`), `2_val_chain` (`8,7 ms`) und `10_val_in_giant` (`24,4 ms` vs. `fixpoint` `97,2 ms` = **3,98×**, Weave **5,71×**).
- **`9_giant_wcc` (`links=0.85`, 68/80 SPs):** **`99,2 ms`** (`weave 73,0 ms`) vs. `fixpoint` `714,6 ms` (**7,20×** total / **9,53×** Weave).
- **Peak-RAM (`VmHWM` über alle 11 Edits):** `fixpoint` `193,6 MiB` → Exp 010 `wcc` `75,9 MiB` → **`engines/loom-v3/` `63,7 MiB`** (**3,04×** weniger Peak-RAM, nur `+7,8 MiB` Zuwachs über 10 Stürme).

### 2. `invoice-pro` Live Watch (`v3_opt_pass2.json`, 1 Pass, 0 Injector)
- **25 Bundles (132 Motifs):** Cold `61,2 ms` (`weave 21,7 ms`), Typo-Edit **`6,3–7,7 ms`** (**1** Measure-Miss, **0** Draw-Misses), Preis-Edit **`9,0–14,0 ms`** (**4** Misses), Peak-RAM **`37,3 MiB`** flach.
- **250 Bundles (1.257 Motifs):** Cold `371,3 ms` (`weave 247,2 ms`), Typo-Edit **`16,1–17,9 ms`** (**1** Measure-Miss von 1.257, **0** Draw-Misses via `agg.only`), Preis-Edit **`19,2–22,4 ms`** (**4** Measure-Misses via `draw: none` B=8 Auto-Chunking), Peak-RAM **`55,2 MiB`** flach.

### 3. Voller Head-to-Head auf echtem Test 11 (`head_to_head_results.json`, 5/5 SHA-256 PDF `v2 == v3` ✓)
- **Clean Cold Compile (3× interleaved Median, ohne `--timings`):**
  - `S40_l0.0`: `v0.1.1` `2862,9` | `v1` `848,7` | `state` `591,8` | `v2` `551,2` → **`v3` `479,2 ms`** (**5,97×** vs. `v0.1.1`, `11,1×` Eval!).
  - `S40_l0.3_fwd`: `v1` `1219,5` | `state` `1101,4` | `v2` `573,7` → **`v3` `476,2 ms`** (**2,31×** vs. `state`, **2,56×** vs. `v1`).
  - `S40_l0.6_fwd`: `state` `1497,9 [NC!]` | `v2` `612,2` → **`v3` `485,5 ms`** (**3,09×** vs. `state` + konvergiert; komplett flach über `links = 0.0 / 0.3 / 0.6`!).
  - `S160_l0.3_back`: `state` `2055,4` | `v2` `1719,7` (`ev 1041,2`) → **`v3` `1368,5 ms`** (`ev 624,7` = **−40,0 % Eval** vs. `v2`, **1,50×** vs. `state`).
  - `S160_l0.3_fwd`: `state` **`13910,6 [NC!]`** | `v2` `1778,9` (`ev 998,6`) → **`v3` `1453,3 ms`** (`ev 603,0` = **−39,6 % Eval** vs. `v2`, **9,57×** vs. `state` + bit-identisches PDF!).
- **Live `typst watch` auf vollem Test 11 (`S=160, l=0.3, forward`, inkl. 160 Tabellen & PDF-Export):**
  - `0_init`: **`v3` `1340 ms`** (`eval 525,2`, `HWM 253,5 MiB`) vs. `v2` `1870 ms` (`eval 822,5`, `282,1 MiB`) vs. `state` `18660 ms` (`layout 18322 ms`, `754,8 MiB`).
  - Inkrementelle Edits (`1_static_text`..`4_edit_sp160b`): **`v3` `203–226 ms`** (`eval 6,1–18,3 ms`, `HWM 347,5 MiB`) vs. `v2` `188–244 ms` (`eval 5,5–27,0 ms`, `361,8 MiB`) vs. `state` **`14.630–19.400 ms`** (`82×–86×` langsamer!, `HWM 1937,9 MiB` = **5,58×** mehr RAM!).
