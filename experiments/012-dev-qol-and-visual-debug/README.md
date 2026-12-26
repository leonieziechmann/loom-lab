# Exp 012 — Loom v3 Dev QoL: Block-DSL Schema (`matcher`), Provider-Testing & 100 % Pure-Typst Visual Debugging

Erweitert `engines/loom-v3/` um eine vollständige, **100 % intern in Typst laufende** Developer-Quality-of-Life-Schicht — ohne externe Pakete, ohne Browser-Tooling und mit **0 % Laufzeit-Overhead im Release-Build**.

## Neue Module in `engines/loom-v3/`

| Datei | Aufgabe |
|---|---|
| `engines/loom-v3/matcher.typ` | Kompatibel zu Loom v0.1.1 `matcher.typ` (`any`, `choice`, `many`, `dict`, `exact`, `instance`, `match`, `case`, `switch`, `display`) + `optional`, `where`, `record(..., strict:)` + tiefes **`explain(val, pat, path:, strict:)`** für exakte Pfadfehler |
| `engines/loom-v3/schema-rules.typ` & `schema.typ` | Block-DSL `schema.schema("line-items", { import schema.rules as r; ... })` (1-Element-Array-Join wie `mutator.batch`): `r.root`, `r.parents`, `r.inside`, `r.not-inside`, `r.children`, `r.max-depth`, `r.cardinality`, `r.id`, `r.public`, `r.view`, `r.expects`, `r.provides`, `r.invariant` (Hinweis: `context` ist in Typst ein reserviertes Keyword → gepaart `r.expects` / `r.provides`!) |
| `engines/loom-v3/provider-rules.typ`, `provider.typ`, `test.typ` | Komponierbares Provider-Pattern `provider.define("...", { import provider.rules as p; p.use(...); p.parent(...); p.scope(...); p.child(...); p.link(...); p.pre(...); p.post(...) })` inkl. automatischer Mock-Drift-Prüfung gegen die echten Schemas (`raw: true` für Negativ-Tests), `provider.render(...)` für Storybook-Previews sowie `test.run`, `test.expect-ok`, `test.expect-error` |
| `engines/loom-v3/dev.typ` | Reiner funktionaler Dev-Evaluator mit Per-Key-Provenance (welches Motif hat welchen Kontext-Key gesetzt/überschrieben?), Dangling-Link- & exakter Zyklusring-Erkennung sowie Zero-Displacement `<loom-xray>`-Ankern |
| `engines/loom-v3/debug.typ` | 100 % pures Typst (0 externe Pakete!): (1) **Zero-Displacement X-Ray** (`gutter` / `boxes` / `errors`) via `page(foreground/background)` + 1D-kollisionsfreie Rand-Badges + mehrseitige Gutter-Klammern + Inline-Highlights, (2) `debug.diagnostics`, (3) `debug.graph` (Vektor-4-Kanal-Schema- & WCC-Cluster-Graph), (4) `debug.tree` (einklappender Baum + 5-Schichten-Inspector), (5) `debug.health` (Comemo- & Architektur-Health-Dashboard + Lints), (6) `debug.report` |

## Reproduktion & Verifikation

```bash
wsl -- sh -lc 'cd /home/xayah/Documents/loom-lab && nix develop -c python3 -u experiments/012-dev-qol-and-visual-debug/verify_all.py'
```

## Ergebnisse (`verify_all.py`)
- **Release-Rückwärtskompatibilität:** Exp 011 `test_features.typ` **PASSED** (Release-Hot-Path in `engine.typ` komplett unberührt!).
- **Unit- & Vertrags-Tests (`test_dev_qol.typ`):** **7 / 7 Testgruppen PASSED** (tiefe `matcher.explain`-Pfade, `p.post`-Isolation, Mock-Drift-Guard + `raw: true`, `provider.child`-Stubs inkl. `r.expects`-Prüfung am Container, `p.link`-Mock + `dangling-link`, Provenance + `parent-mismatch` + `cardinality-mismatch`, exakter Live-Zyklusring `TP10 -> TP20 -> TP10`).
- **Mathematischer Zero-Displacement-Beweis auf mehrseitiger komplexer Rechnung (`showcase_invoice_complex.typ`):**
  - `xray=gutter` vs. `none`: `same_pages=True | max_dx=0.0000pt | max_dy=0.0000pt`
  - `xray=boxes` vs. `none`: `same_pages=True | max_dx=0.0000pt | max_dy=0.0000pt`
  - `xray=errors` vs. `none`: `same_pages=True | max_dx=0.0000pt | max_dy=0.0000pt`
- **Generierte Showcase-PDFs (`out/`):** `invoice_xray_gutter_report.pdf`, `invoice_xray_boxes_clean.pdf`, `invoice_xray_errors.pdf`, `project_dag_report.pdf` (alle Seiten visuell geprüft).
