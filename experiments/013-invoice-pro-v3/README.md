# Exp 013 — Echte Real-World-Migration: `invoice-pro` (v0.4.0, 65 Dateien) auf Loom v3

Vollständiger, sauberer Port des echten `invoice-pro`-Pakets (`DIN-5008`, alle 16 Locales, `ZUGFeRD` / `Factur-X` `en16931` PDF/A-3b, `EPC-QR`, verschachtelte `bundle`s, Misch-Steuersätze, `item(modifier: discount(...))`, `#apply(...)`) auf **reines `engines/loom-v3/`** — ganz ohne Legacy-`if/else`-Zweige!

## Was sich architektonisch verbessert hat
- **49 / 65 Dateien (alle Themes, Locales, ZUGFeRD, Data, Utils) komplett unberührt!**
- **Reines 1-Pass-Dokument (0 `injector`, 0 Pass 2!):** `payment-goal` und `bank-details` lesen `LineItems.total` über `post.one(LineItems, field: "total", scope: InvoiceRoot, ...)`, `root.draw` reicht `ctx + (global: pub)` direkt an `build-zugferd-xml` und das Theme weiter.
- **Zentrale Block-DSL-Schemas (`invoice-pro-v3/schemas.typ`):** Alle 8 Schemas (`InvoiceRoot`, `LineItems`, `Bundle`, `Item`, `Modifier`, `BankDetails`, `PaymentGoal`, `Signature`) über `schema.schema("...", { import schema.rules as r; ... })` mit `loom.matcher`. Ersetzt **alle** `__parent`-Hacks, `assert-direct-parent` und manuellen Kardinalitäts-`assert`s.
- **Geordnete Multi-Schema-Aggregation (`agg.many((Item, Bundle), tagged: true)`):** Bewahrt die exakte Dokumentreihenfolge gemischter `item`-/`bundle`-Geschwister, entfernt die künstlichen `modifier-applicator`- & `tax-applicator`-Wrapper-Motifs und schaltet **balanciertes B=8-Auto-Chunking** direkt auf den `draw: none`-Kindern von `line-items` frei!
- **−1.060 LOC (−36,9 %)** in den 17 angefassten/neuen Dateien (`2.870 → 1.810` LOC — inkl. der neuen 191-Zeilen-`schemas.typ` und Löschung von `utils/display-matcher.typ`!).
- **Built-in Dev QoL direkt auf `#invoice(...)`:** `#invoice(..., mode: "dev", xray: "gutter", report: true)` schaltet Zero-Displacement X-Ray (kompatibel mit DIN-5008-Briefkopf, Falt-/Lochmarken & 20-mm-Margin) + 4-Seiten-Pure-Typst-Debug-Report mit 1 Parameter frei!

## Reproduktion

```bash
wsl -- sh -lc 'cd /home/xayah/Documents/loom-lab && nix develop -c python3 -u experiments/013-invoice-pro-v3/verify_and_bench.py'
```

## Mess- & Verifikationsergebnisse

### 1. 100 % Bit-Identische SHA-256 PDF- & ZUGFeRD-Parität (`v2` vs. `invoice-pro-v3`)
| Fixture | `v2 (comemo-scope)` | `v3 (invoice-pro-v3)` | Identisch? |
|---|---|---|---|
| `main.typ` (25 Sprints, DIN-5008) | `027ee19edb449c65` | `027ee19edb449c65` | **YES ✓** (auch identisch zu `v0.1.1`!) |
| `zugferd_en16931` (`--pdf-standard=a-3b`, `/factur-x.xml`) | `52dd942b41ae4071` | `52dd942b41ae4071` | **YES ✓** |
| `edge_full` (nested bundles, Misch-MwSt, `inclusive`, inline modifier, EPC-QR) | `a9051116db2437f1` | `a9051116db2437f1` | **YES ✓** |
| `small_biz` (`tax-exempt-small-biz: true`) | `9484421c7ecd3870` | `9484421c7ecd3870` | **YES ✓** |

### 2. Provider Unit-Tests (`test_providers.typ`)
- **6 / 6 Tests PASSED** (komplett ohne wiederholtes `key: <invoice-pro:v3>` dank `key: auto`!): isolierte Unit-Tests für `bank-details` & `payment-goal` via 1-Zeilen-`partial: true` `p.post`, `bundle`-Mischsteuersatz-Split (`provider.child`), `line-items`-Summierung sowie Negativ-Guards (`parent-mismatch`, `not-inside-mismatch` + `partial: true`-Typ- & Tippfehler-Guard).
- *Real-World-Fund:* `matcher.explain` deckte direkt auf `public.items[0].tax.label` auf, dass `group-by-tax.typ` das Feld `label` bei virtuellen Bundle-Items weglässt (`m.optional(types.text-like)`).

### 3. Clean Cold Compile & Live `typst watch` (`05_invoice_pro`, 25 Sprints, symmetrisches `/dev/shm`)
| Engine | Clean Cold (Median 5×) | Cold `eval` | Watch `basis` | Watch `signal-2` (1 Item) | Watch `signal-2 eval` | Peak-RAM (`VmHWM`) |
|---|---:|---:|---:|---:|---:|---:|
| `v0.1.1 (current-release)` | `439,4 ms` | `356,7 ms` | `454,4 ms` | `167,2 ms` | `148,0 ms` | `138,3 MiB` |
| `v1 (escalating)` | `305,5 ms` | `234,4 ms` | `297,5 ms` | `99,7 ms` | `80,0 ms` | `99,3 MiB` |
| `v2 (comemo-scope)` | `232,5 ms` | `159,0 ms` | `228,7 ms` | `35,8 ms` | `17,7 ms` | `76,8 MiB` |
| **`v3 (invoice-pro-v3)`** | **`224,3 ms`** | **`152,8 ms`** | **`226,1 ms`** | **`31,4 ms`** | **`13,3 ms`** | **`77,6 MiB`** |

→ **`v3` schlägt selbst `v2` im Kaltstart (−3,5 % / `eval` −3,9 %) und im Live-Watch (`signal-2` −12,3 % / `eval` −24,9 %!) — und ist 1,96× schneller kalt bzw. 5,32× schneller im Watch (`11,1×` weniger Eval) als `v0.1.1`!**

### 4. Gelöste Dev-QoL-Pain-Points (nach der Migration)
1. **`key: auto` in `test.run`/`test.render`/`debug.report` + automatisches `__synthetic`-Matching:** Null `key: <invoice-pro:v3>`-Wiederholungen bei echten Typst-Modulen (`provider`/`test`/`debug`).
2. **`partial: true` in `matcher.explain` & `provider.rules`:** 1-Zeilen-`p.post`-Mocks statt 10-Zeilen-Fake-Payloads — bei voller Typprüfung + Tippfehler-Erkennung für alle gesetzten Keys.
3. **Einheitliche Block-DSL überall:** `{ import scope: *; ... }`, `{ import agg: *; ... }`, `{ import post: *; ... }` inkl. Auto-Compile in `motif(...)`.
4. **Benannte transparente Wrapper (`motif(label: "apply(tax)", ...)`) + 2D-kollisionsfreier 4-Kanal-Graph** (`channels:`-Filter, Fan-Out-Ports, 0 überlappende Kanten-Pills).
5. **`scope.resolve(param, ctx, key, default: ..., coerce: ...)`:** Beseitigt repetitiven `if x != auto { ... } else { ctx.at(...) }`-Boilerplate in Leaf-Komponenten (`item`, `modifier`, `bank-details`, `signature`).

### 5. Generierte DIN-5008 Dev-PDFs (`out/`)
- `out/invoice_pro_v3_dev_clean.pdf` — Echte DIN-5008-Rechnung (EPC-QR, Falt-/Lochmarken unversehrt!) + `gutter`-X-Ray + 4-Seiten-Dev-Report (0 Fehler).
- `out/invoice_pro_v3_dev_bugs.pdf` — Dieselbe Rechnung mit 2 realen Fehlplatzierungen (`item` unter `root`, `bank-details` in `line-items`) inkl. roter X-Ray-Markierung & 3 gesammelten Diagnose-Karten.
