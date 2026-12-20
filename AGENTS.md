# AGENTS.md — Arbeitsregeln für `loom-lab`

Dieses Repository ist ein aktives R&D-Labor zur Weiterentwicklung von **Loom** (Typst-Reaktivitäts-Engine).

## 1. Session-Start (Pflicht)
Lies zu Beginn jeder Arbeitssitzung:
1. `LEARNINGS.md` — insbesondere Abschnitt 1 (`comemo` ist der Kern von allem).
2. Die letzten Einträge in `LAB_LOG.md`, um nahtlos am aktuellen Stand anzuknüpfen.

## 2. Kontinuierliche Dokumentation (Pflicht)
- **`LAB_LOG.md`:** Nach jedem Experiment, Prototyp oder größeren Befund einen kurzen Stichpunkt-Eintrag ganz oben ergänzen (**Idee**, **Umsetzung**, **Ergebnis/Zahlen**, **Fazit/Nächster Schritt**). Knapp bleiben — kein Aufsatz.
- **`LEARNINGS.md`:** Jede belastbare, durch Messung oder Quellcode belegte Erkenntnis (v. a. zu `comemo`, Hashing, Caching, Typst-Evaluation oder Architektur) dort strukturiert eintragen und offene Fragen abhaken, sobald sie geklärt sind.

## 3. Entwicklungsumgebung (WSL + Nix)
- Windows-Pfad: `C:\Users\Jakob\Documents\loom-lab`
- WSL-Pfad: `/home/xayah/Documents/loom-lab`
- Befehle unter Windows immer über `wsl -- sh -lc 'cd /home/xayah/Documents/loom-lab && nix develop -c <cmd>'` ausführen (oder direkt in WSL innerhalb von `nix develop`).
- Primäres CLI: `./lab.sh <command>` (`status`, `bench`, `watch`, `test`, `semantics`, `generators`, `probe`, `nodes`, `new-engine`, `new-exp`).

## 4. Mess- & Code-Konventionen
- **Trace-Messpunkte nicht verschieben:** Zeile 4 von `active_engine.typ` (`tracked-weave`) und Zeilen 1–3 von `tracker.typ` (`eval-scope`, `eval-measure`, `eval-draw`) müssen auf ihren exakten Zeilennummern bleiben, da `scripts/trace_parse_timings.py` und `scripts/trace_analyze_series.py` sie darüber identifizieren.
- **Nie nur raten — messen:** Jede Optimierung sowohl auf Erstkompilierung (`./lab.sh bench`) als auch inkrementell inkl. `comemo`-Treffern (`./lab.sh watch`) gegen `escalating` und `current-release` prüfen.
- **Keine parallelen `run_benchmark.sh`-Läufe:** Das Skript überschreibt vorübergehend `active_engine.typ` (andere Skripte wie `trace_watch.py` und `bench_first_compile.py` arbeiten in isolierten Kopien).
- **Isolierte Spikes:** Kleine Einzelfragen (z. B. `comemo`-Verhalten) zuerst über `./lab.sh new-exp <slug>` in `experiments/` sauber isolieren und belegen, bevor eine Engine umgebaut wird.
- **Zeilenenden:** Immer LF (`\n`), besonders für `.sh`-Skripte (`.gitattributes` erzwingt `* text=auto eol=lf`).
