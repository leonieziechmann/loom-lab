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
