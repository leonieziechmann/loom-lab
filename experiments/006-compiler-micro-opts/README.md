# Experiment 006 — Ablation der Compiler-Mikrooptimierungen aus Exp 005

Systematische Einzel- und Kombinations-Ablation der aus Experiment 005 abgeleiteten Compiler-Mikrooptimierungen auf `engines/comemo-scope/`, um streng zu prüfen, welche Maßnahmen real gewinnen und welche nur Code-Bloat oder Regressionen erzeugen.

## Getestete Varianten

### Runde 1 (`run_ablation.py` + `run_weave_and_micros.py`)
| Variante | Idee | Ergebnis | Entscheidung |
|---|---|---|---|
| `A_boxed_scope` | `scope.build(...)` & `scope.empty` in `metadata(...)` boxen | Micro 4b (5-Op-Scope): **−2,82 %**, aber echte Docs `06_gen` +0,2 %, `07_real` +1,2 %, `11_S160` +3,7 % (`.value`-Unpacking auf kleinen 1–2-Op-Scopes) | **Verworfen** |
| `B_unified_spans` | `eval-box` (Case A/B1/B2) + `construct-box` auf 1 Call-Site vereinen | `07_real` **+2,7 % kalt / +19,0 % Weave** (unnötige Loop-/Branch-Last auf Nicht-Store-Knoten); in `4a` (8→9 Chunk-Crossing) traf selbst `baseline` schon 8/8 `measure`-Hits (**48,0 ms** dank `tracker.typ`!) | **Verworfen** |
| `C_inline_hotpath` | `_read-path` + `put-ops` + `_preprocess`-Watch-Guards inlinen | `11_S160` **−6,0 % Weave**, aber `07_real` **+5,4 % Weave** (größere AST-Knoten in `_preprocess`) | **Aufgespalten → `C1_readpath`** |
| `D_setup_closure` | `motif` als Key-Closure + `scope: sc` `Module` → `Dict` | `Module` → `Dict` bricht `s.build(...)`-Punkt-Syntax in Typst (`cannot directly call dictionary keys as functions`) | **Aufgespalten → `D1_motif_clos`** |

### Runde 2 & 3 (`run_refined.py` + `run_combined.py`, interleaved, bit-identisches PDF)
| Variante | `06_gen` | `07_real` | `11_S160` | `4b` (2000× Motif) | Entscheidung |
|---|---:|---:|---:|---:|---|
| `B2_p2_seq` (`seq`-Loop in `construct-box` duplizieren) | +1,33 % | **−1,96 %** | **−2,02 %** | +3,62 % | **Verworfen** (45 Zeilen Code-Duplikation für ~1–2 % Effekt) |
| **`C1_readpath`** (`_read-path` inlinen, 1-Key-Fast-Path, −1 `Route`-Frame) | +0,41 % | **−2,50 %** (−175 ms) | **−0,78 %** | +2,97 % | **Übernommen** (entfernt `_read-path`, 0 Bloat) |
| **`D1_motif_clos`** (Key-Closure in `setup.typ`, `scope: sc` bleibt `Module`) | +1,46 % | **−1,16 %** | **−0,35 %** | **−6,88 %** | **Übernommen** (eliminiert `FuncInner::With`, 0 Bloat) |
| `combined (B2+C1+D1)` (5 Runden Head-to-Head) | +0,70 % | **−1,56 %** (−112 ms) | −0,17 % | **−3,09 %** | Watch `11_S160` neutral (`255..276 ms`, `690 MiB`) |

## Fazit
`engines/comemo-scope/` ist bereits so nah am Typst-Evaluations-Optimum, dass aggressive Mikro-Umbauten (`A`, `B1`, `B2`, `C2`, `D2`) entweder kontraproduktiv sind oder Code-Bloat für < 1 % Effekt erzeugen. Übernommen wurden ausschließlich die zwei **bloat-freien, sauberen** Verbesserungen **`C1_readpath`** (`engine.typ`) und **`D1_motif_clos`** (`setup.typ`).
