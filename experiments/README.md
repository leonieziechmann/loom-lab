# Experiments

Jeder isolierte Spike (z. B. ein `comemo`-Mikrotest, ein neues Datenformat oder ein Prototyp abseits der Haupt-Engines) bekommt hier einen nummerierten Ordner:

```bash
./lab.sh new-exp <kurzer-name>
# erzeugt experiments/NNN-<kurzer-name>/{README.md, main.typ, run.sh}
```

## Regeln
- Klein, reproduzierbar, mit einem Befehl ausführbar (`run.sh`).
- Ergebnisse und Fazit immer kurz als Stichpunkte in [`../LAB_LOG.md`](../LAB_LOG.md) festhalten.
- Allgemeine, belastbare Erkenntnisse (v. a. zu `comemo` und Typst-Interna) in [`../LEARNINGS.md`](../LEARNINGS.md) überführen.
