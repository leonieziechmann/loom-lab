# Experiment 007: UX Dataflow Models (Expressiveness-First Prototypes)

- **Datum:** 2026-12-22
- **Ziel:** Vier grundlegend verschiedene Datenfluss-Modelle als naive, lauffähige Typst-Engines implementieren (Fokus 100 % auf Autoren-UX & Ausdrucksstärke, nicht auf Speed) und anhand derselben 4 Real-World-Szenarien (die `P1`–`P7` + `Q` abdecken) direkt im Usercode vergleichen.

## Die 4 Prototyp-Engines (`engines/`)
1. **Modell A (`model_a_cells.typ`) — Deklarative Attribut-Zellen (Statischer Graph):**
   Benannte Attribute pro Knoten via `cell(..selectors, fn)`, `from(sel)`, `fixpoint(...)`. Alle Abhängigkeiten sind statisch in Phase 0 sichtbar → läuft iterativ auf Call-Tiefe 1.
2. **Modell B (`model_b_pull.typ`) — Pull-Query / Salsa-Stil (`ask`):**
   Normale Typst-Closures `ask => ...` mit `ask("attr", of: <target>)`. Anzeige-Knoten brauchen null `attrs` (`draw: (ask, body) => ...`). Unterstützt dynamische Abhängigkeiten, aber reiner rekursiver Pull stößt bei langen Ketten an Typsts 80-Frame-Rekursionslimit.
3. **Modell C (`model_c_layers.typ`) — Layered Domains (Extract → Solve → Render):**
   Dünne deklarative Markup-Knoten (`mark(domain, kind, data, draw)`) + zentrale, geschichtete Domänen-Solver (`layer(domain, (dom, prev) => ...)`). Garantierte Paket-Isolation (`Q`) durch Domänen-Projektion.
4. **Modell D (`model_d_algebra.typ`) — Explizite Fluss-Primitiven (Algebra / „Loom v3“):**
   Jede der 7 Urformen bekommt ihren eigenen benannten Operator (`inherit`, `fold`, `scan`, `gather`, `broadcast`, `dag-ref`, `backlinks`, `iterate`) über die klaren Phasen `down`, `up`, `view`, `draw`. Läuft iterativ auf Call-Tiefe 1.

## Die 4 Test-Szenarien (`scenarios/`)
1. `s1_exam_{a,b,c,d}.typ` — **Klausur** (`P1` Lösungs-Override, `P2` Punktesummen, `P3` Aufgabe-Nr ↓ / Summe ↑, `P4` Zähler, `P5` Deckblatt + Prozent-Feedback in Blätter)
2. `s2_project_{a,b,c,d}.typ` — **Projektplan & Kritischer Pfad (CPM)** (`P2`, `P3`, `P6` Forward-Link `TP-B` vor `TP-A` + Rückwärtspass via Backlinks)
3. `s3_mix_{a,b,c,d}.typ` — **Kompositions-Mix** (`P1`–`P6` + `Q`: Projektplan + Rechnung mit Cross-Domain-Brücke + First-Use-Akronyme + wechselseitig geschachtelter Anti-Zyklus-Test `#A1[#B1]` / `#B2[#A2]`)
4. `s4_ledger_budget_{a,b,c,d}.typ` — **Kontoauszug + Budget-Gleichgewicht** (`P3`, `P4`, `P5` geschachtelter Saldo-Scan + `P7` echter nicht-linearer Fixpunkt)

## Verifiziertes Ergebnis (`./run.sh` → 16/16 OK)
| Szenario | Modell A (Zellen) | Modell B (Pull `ask`) | Modell C (Layers) | Modell D (Algebra) |
|---|---:|---:|---:|---:|
| `s1_exam` (`P1`–`P5`) | 83 LOC | **80 LOC** | 110 LOC | 87 LOC |
| `s2_project` (`P2, P3, P6` + CPM) | 91 LOC | **87 LOC** | 163 LOC | 93 LOC |
| `s3_mix` (`P1`–`P6` + `Q`) | 136 LOC | **124 LOC** | 156 LOC | 130 LOC |
| `s4_ledger_budget` (`P3`–`P5, P7`) | 128 LOC | **117 LOC** | **117 LOC** | 121 LOC |
| **Gesamt** | **438 LOC** | **408 LOC** | **546 LOC** | **431 LOC** |

## Ausführen
```bash
./run.sh
# oder: python3 verify.py
```
