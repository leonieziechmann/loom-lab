# Experiment 009 — Loom v3 4-Stufen-Prototyp (`Pre → Intertwine [+Reorder] → Post → Draw`)

Prototypische Implementierung und Kosten-Nutzen-/Potenzialanalyse der 4-Stufen-Architektur für **Loom v3**:
- **Typisierte Schemas (`loom_v3/schema.typ`):** Feldverträge, statische `parents:`-Validierung (ersetzt `__parent`-Scope-Hacks), Live-Debug-Graph (`debug: true`), Domänen-Isolation.
- **Deklaratives `aggregate` (`loom_v3/agg.typ`):** Symmetrisches Bottom-up-Gegenstück zu `scope.build` (`one`, `many`, `sum`, `max`, `by-id`, `only:`-Feldprojektion, `.compute`-Mittelweg).
- **Vor- und Nachstufe (`loom_v3/pre.typ`, `loom_v3/post.typ`):**
  - `Pre` vor `intertwine`: `counter`, `seen`, `edges`, `link`/`links` (steuert optionales Geschwister-Reordering), `compute`.
  - `Post` nach `intertwine` vor `draw`: `one`, `all`, `ancestor`, `by-id`, `scan` (`before`/`after`/`entry`/`exit`/`final`/`min`), `seen-list`, `compute`.
- **Umschaltbares Pre-Guided Sibling Reordering (`loom_v3/engine.typ`):**
  - `reorder: "all"` / `"program"` / `"none"` auf **identischem Usercode** (mit automatischem Jacobi-Fixpunkt-Fallback bei `none` oder echten Zyklen) und `metadata(...)`-geboxten `nodes`/`pre-data`/`states` für echtes `comemo`-Subtree-Caching in `_eval-node`.

## Demos & Reproduktion
- `demos/invoice_pro_v3.typ` — Realistischer `invoice-pro`-Datenfluss (1 Pass, 0 `injector`, `debug: true`).
- `demos/exam_v3.typ` — Klausur (`pre.counter` + `agg.sum` + `post.ancestor` + `post.all`, 1 Pass).
- `demos/ledger_v3.typ` — Kontoauszug (`scope` ↓ + `post.scan` mit `entry`/`exit`/`min`/`final`, 1 Pass).
- `demos/project_reorder.typ` — Test-11-identischer Teilprojekt-/Task-DAG für A/B-Messung (`none` vs. `program` vs. `all`).

Ausführen (in WSL innerhalb von `nix develop`):
```sh
python3 -u experiments/009-loom-v3-stages/bench_reorder.py
python3 -u experiments/009-loom-v3-stages/parse_phases.py
```
Alle Messwerte liegen in `bench_results.json`.
