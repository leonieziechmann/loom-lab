# loom-lab

R&D-Workspace für die Weiterentwicklung von **Loom** mit dem Ziel, echte Echtzeit-Reaktivität in Typst-Dokumenten zu erreichen.

- **Ausgangsbasis:** Ergebnisse und Code der Bachelorarbeit (archiviert unter `bachelor-thesis`, Tag `ba-abschluss`).
- **Zentraler Startpunkt:** Explizite Abhängigkeiten (**Subscriptions**) als erster Ansatzpunkt — getrieben durch ein tiefes Verständnis von **`comemo`** (Typsts Memoisierungs-Engine).
- **Zwei lebende Kern-Dokumente:**
  - [`LAB_LOG.md`](LAB_LOG.md) — kurzes, kontinuierliches Stichpunkt-Log (Idee → Umsetzung → Zahlen → Fazit).
  - [`LEARNINGS.md`](LEARNINGS.md) — gesammelte, belegte Erkenntnisse (v. a. zu `comemo`, Datenstrukturen und Architektur).

---

## Aufbau

```text
loom-lab/
├── LAB_LOG.md           Kontinuierliches R&D-Log (Stichpunkte)
├── LEARNINGS.md         Lebende Erkenntnis-Sammlung (Kern: comemo)
├── AGENTS.md            Arbeitsregeln für KI-Agenten
├── flake.nix            Schlanke Nix-Umgebung (Typst, Python, gawk, jq, zstd, hyperfine, rg)
├── lab.sh               Zentrale R&D-CLI (bench, watch, test, probe, new-exp, new-engine)
├── loom/                Loom-Bibliothek (BA-Basis)
├── pipeline/            Phase 0 (statisches Pruning) & State-Tree-Auswertung
├── engines/
│   ├── current-release/ Referenz (Nachbau Loom v0.1.1)
│   ├── remeasure/       BA-Baseline: Re-Measure
│   ├── state-tree/      BA-Baseline: State-Tree
│   ├── escalating/      BA-Baseline: Lokalisierte Fixpunktauswertung
│   └── subscription-poc/ BA-Vorversuch: Explizite Pfad-Subscriptions
├── experiments/         Isolierte Spikes & comemo-Probes (experiments/NNN-<slug>/)
├── micro-benchmarks/    Micro-Benchmark-Harness (Typst --timings)
├── tests/               11 Testdokumente (inkl. Test 11 mit mode=subscribe) + 23 Semantikfälle
└── scripts/             Prüf-, Benchmark- und Trace-Analyse-Skripte (inkl. trace_watch.py)
```

---

## Schnellstart (WSL / Nix)

Alle Befehle laufen im Repo-Root innerhalb von `nix develop` (unter Windows via `wsl -- nix develop -c ...`):

```bash
# Überblick über Engines, Experimente und letzte Log-Einträge
./lab.sh status

# Inkrementeller Watch-X-Ray inkl. comemo Cache-Hits pro Edit
./lab.sh watch --engine escalating --test 11_local_fixpoint --input mode=local
./lab.sh watch --engine subscription-poc --test 11_local_fixpoint --input mode=subscribe

# Multi-Engine Compile-Benchmark + bitgleiche PDF-Parität gegen Referenz
./lab.sh bench --engines "current-release state-tree escalating" --tests "01_showcase 05_invoice_pro" --runs 3

# comemo- und Micro-Probes
./lab.sh probe comemo --runs 11
./lab.sh probe micro --sizes 1000 --runs 5

# Verifikation (schnell / vollständig)
./lab.sh semantics
./lab.sh test --quick

# Neues Experiment oder neue Engine anlegen
./lab.sh new-exp comemo-metadata-breakeven
./lab.sh new-engine sub-v2 subscription-poc
```
