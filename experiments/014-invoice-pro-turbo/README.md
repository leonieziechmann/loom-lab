# Exp 014 — `invoice-pro-turbo`: Maximale End-to-End-Performance mit allen `loom-lab`-Erkenntnissen

Anwendung sämtlicher in `LEARNINGS.md` (Befunde 1–25) erarbeiteten `comemo`-, Typst-Compiler- und Loom-v3-Optimierungen auf das komplette `invoice-pro`-Szenario (`05_invoice_pro` — 25, 100 und 250 Sprints, identischer Usercode, **100 % exakte Cent-Parität** `98.224,50 €` netto / `116.863,24 €` brutto).

## Angewandte Hebel (direkt aus `--timings`-Profiling & `LEARNINGS.md`)
1. **Modul- & Import-Entschlackung (`91 → 6` geparste Dateien, `60,0 → 5,4 ms` Cold / `3,88 → 0,21 ms` Watch):** Release-only `engine-slim.typ` (~260 LOC statt 2.506 LOC + 0 `dev`/`debug`/`matcher`/`mutator`-Imports); kein eagerly importiertes `@preview/sepay`/`ibanator`/`rustycure` (`−18 ms` Cold) wenn `#bank-details` unbenutzt; konsolidierter Kern (`core.typ`).
2. **Zero `Func::with`, Zero `mutator.batch`, Zero `types.require`-Rekursion (Befunde 3, 4, 17):** Kein `table.cell.with`, kein `number.with`/`currency.with`, kein `base-theme.with`; direkte Dict-Literale statt `2.163` `mutator`-Calls; schneller Zifferngruppierungs-Fast-Path (`<1000` O(1)); inlined `item`/`bundle`-Mathematik ohne `motif()`-Wrapper (`−6,9 ms` Self-Time) gegen Typsts quadratischen `Route::within`-Bug.
3. **`comemo`-First Datenarchitektur (Befunde 1, 2, 9, 11, 20, 22):**
   - `locale`, `theme` und alle statischen `scope`/`agg`/`post`-Deskriptoren einmalig in `metadata(...)` geboxt (`O(1)` `HashLock`).
   - Getrennte `(money, meta, box)`-Signale: `_compute-financials` erhält keine Namen/Beschreibungen (**Text-Edit-Firewall**!), `_format-item(item-box)` trifft auf `N−1` unveränderten Positionen in `O(1)`.
4. **Layout-Entschlackung & B=8-Chunked-Layout (3 Stufen zum direkten Vergleich):**
   - **`turbo-table`:** Echtes `@preview/letter-pro:3.0.0` DIN-5008 + schlanke native Typst-`table` (**~180 Zellen statt ~900 Spacer-/Dummy-Zellen = 5× kleiner!**), `hyphenate: false` in Tabellenzellen, memoizierte Zeilen-Builder.
   - **`turbo-chunked`:** Echtes `@preview/letter-pro:3.0.0` DIN-5008 + **balancierter B=8-Baum aus fix-spaltigen `block(grid(...))`-Zeilen** → Typsts Layout-Engine cacht `N−1` unveränderte Zeilen ebenfalls in `O(1)` statt monolithischem `layout_table`!
   - **`turbo-max`:** `turbo-chunked` + 0-Paket native DIN-5008-Form-A-Vorlage (Falt-/Lochmarken via `place`, native `numbering`-Funktion ohne `context`).

## Reproduktion

```bash
wsl -- sh -lc 'cd /home/xayah/Documents/loom-lab && nix develop -c python3 -u experiments/014-invoice-pro-turbo/bench_turbo.py'
```

## Messergebnisse (symmetrisches `/dev/shm`, Clean Compile ohne `--timings`)

### 1. Standard `05_invoice_pro` (25 Sprints, ~104 Motifs, 4 Seiten DIN-5008)
| Engine | Clean Cold (Median 5×) | vs. `v0.1.1` / `v3` | Cold Layout | Dateien | Watch Preis-Edit | Watch Text-Edit | Watch vs. `v0.1.1` / `v3` | Peak-RAM (`VmHWM`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `v0.1.1 (current-release)` | `445,6 ms` | `1,00×` / — | `67,6 ms` | `95` | `189,9 ms` | `41,4 ms` | `1,00×` / — | `173,0 MiB` |
| `v1 (escalating)` | `313,2 ms` | `1,42×` / — | `58,6 ms` | `98` | `106,9 ms` | `44,6 ms` | `1,78×` / — | `124,2 MiB` |
| `v2 (comemo-scope)` | `230,6 ms` | `1,93×` / — | `68,1 ms` | `88` | `38,8 ms` | `35,0 ms` | `4,89×` / — | `88,8 MiB` |
| `v3 (invoice-pro-v3)` | `226,4 ms` | `1,97×` / `1,00×` | `56,0 ms` | `91` | `35,1 ms` | `30,5 ms` | `5,41×` / `1,00×` | `91,1 MiB` |
| **`turbo-table`** | **`85,3 ms`** | **`5,22×` / `2,65×`** | `33,7 ms` | `8` | **`13,2 ms`** | **`12,2 ms`** | **`14,4×` / `2,66×`** | `50,8 MiB` |
| **`turbo-chunked`** | **`79,1 ms`** | **`5,63×` / `2,86×`** | `23,0 ms` | `8` | **`10,4 ms`** | **`9,2 ms`** | **`18,3×` / `3,38×`** | `42,4 MiB` |
| **`turbo-max`** | **`75,2 ms`** | **`5,93×` / `3,01×`** | **`22,3 ms`** | **`6`** | **`9,9 ms`** | **`9,0 ms`** | **`19,2×` / `3,55×`** | **`42,1 MiB`** |

### 2. Groß-Skalierung (100 Sprints ~410 Motifs & 250 Sprints ~1.010 Motifs / ~35 Seiten)
| Skalierung | Engine | Clean Cold | Cold Layout | Watch Preis-Edit | Watch Text-Edit | Peak-RAM (`VmHWM`) |
|---|---|---:|---:|---:|---:|---:|
| 100 Sprints | `v3` | `609,8 ms` | `180,2 ms` | `94,3 ms` | `90,6 ms` | `185,2 MiB` |
| 100 Sprints | `turbo-table` | `231,9 ms` (`2,63×`) | `91,2 ms` | `30,7 ms` (`3,07×`) | `28,6 ms` | `88,7 MiB` |
| 100 Sprints | `turbo-chunked` | `208,3 ms` (`2,93×`) | `62,2 ms` | `19,6 ms` (`4,81×`) | `18,4 ms` | `59,5 MiB` |
| 100 Sprints | **`turbo-max`** | **`203,6 ms` (`3,00×`)** | **`61,7 ms`** | **`19,3 ms` (`4,89×`)** | **`17,4 ms` (`5,21×`)** | **`58,6 MiB` (`3,16×`)** |
| 250 Sprints | `v3` | `1.345,4 ms` | `495,8 ms` | `219,4 ms` | `222,1 ms` | `373,3 MiB` |
| 250 Sprints | `turbo-table` | `527,1 ms` (`2,55×`) | `211,1 ms` | `70,0 ms` (`3,13×`) | `71,7 ms` | `163,8 MiB` |
| 250 Sprints | `turbo-chunked` | `463,4 ms` (`2,90×`) | `147,1 ms` | `41,3 ms` (`5,31×`) | `38,4 ms` | `92,1 MiB` |
| 250 Sprints | **`turbo-max`** | **`450,4 ms` (`2,99×`)** | **`136,5 ms` (`3,63×`)** | **`39,3 ms` (`5,58×`)** | **`38,4 ms` (`5,78×`)** | **`90,0 MiB` (`4,15×`)** |

## Generierte PDFs (`out/`)
- `out/turbo_table.pdf` — `@preview/letter-pro:3.0.0` DIN-5008 + schlanke native Typst-`table`
- `out/turbo_chunked.pdf` — `@preview/letter-pro:3.0.0` DIN-5008 + B=8 Chunked Fixed-Column Layout
- `out/turbo_max.pdf` — 0-Paket native DIN-5008 + B=8 Chunked Fixed-Column Layout
