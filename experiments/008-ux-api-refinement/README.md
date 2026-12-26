# Experiment 008: UX API Refinement (Model A2 vs. Model D2)

- **Datum:** 2026-12-22
- **Kontext:** Nach Experiment 007 wurden Modell B (Pull-Rekursion → Typst 80-Frame-Cap) und Modell C (Layers → manueller Toposort bei DAGs / Trennung von Logik und Markup) aussortiert. Ziel von Exp 008 ist eine radikale Überarbeitung der Entwickler-UX & Lesbarkeit der verbleibenden zwei iterativen (Tiefe-1) Modelle:
  1. **Modell A2 (`engines/model_a2_entities.typ`) — Typed Entities & Schemas:**
     - Schluss mit String-Suppe: `schema("task", "es", "ef", ...)` erzeugt echte Typst-Feld-Handles (`Task.ef`, `Aufgabe.points`).
     - Schluss mit Mikro-Zellen: grobkörnige `fields(("lf", "ls", "slack", "critical"), ...)`-Blöcke mit normalem sequenziellem Typst darin.
     - Benannte Abhängigkeiten (`compute(nr: ..., i: ..., d => ...)`), eingebaute Reduzierer (`sum`, `max-of`, `min-of`, `last-of`, `counter`), `prev(..., fallback: ...)` und lexikalische `context-key`-Handles (`Tax`, `ShowSol`).
     - Null-Boilerplate-Anzeigeknoten via `view(...)`.
  2. **Modell D2 (`engines/model_d2_flows.typ`) — First-Class Flows („Schaltplan“):**
     - Alle Datenflüsse eines Pakets werden ganz oben als echte Variablen deklariert (`flow-inherit`, `flow-counter`, `flow-scan`, `flow-seen`, `flow-sum`, `flow-max`, `flow-collect`, `flow-table`, `flow-edges`, `flow-feedback`) — die komplette Datenfluss-Architektur auf einen Blick!
     - Komponenten klinken sich per `wire:` und `read:` ein.
     - High-Level-Muster statt Low-Level-Verkabelung: `flow-scan` liefert `entry-of`/`exit-of`/`after`/`final-of`/`min-of`, `flow-seen` liefert `mark-seen`/`is-first`/`all-seen`, `flow-sum` liefert `subtotal` UND `total`, `flow-edges` liefert `incoming` UND `outgoing`!

## Ausführen
```bash
./run.sh
```
