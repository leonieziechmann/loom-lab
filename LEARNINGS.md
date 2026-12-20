# Learnings

Lebende Wissensbasis von `loom-lab`: harte technische Erkenntnisse, die durch Messungen, Traces oder Compiler-Analyse belegt sind.
Jeder neue Eintrag nennt kurz **Befund**, **Beleg/Quelle** und **Konsequenz fürs Engine-Design**.

---

## 1. Kern-Erkenntnis: `comemo` ist der Kern von allem

In Typst ist nicht „wie viele Operationen machen wir?“ der Haupthebel, sondern **wie unsere Datenstrukturen, Aufrufe und Abhängigkeiten mit Typsts Memoisierungs-Engine (`comemo`) interagieren**. Wir müssen `comemo` im kleinsten Detail verstehen und unsere gesamte Engine-Architektur *um `comemo` herum* entwerfen — nicht dagegen.

### Was bereits belegt ist (BA, Typst 0.15.0)
1. **Cache-Key = `(Funktion, Argumente, Aufrufstelle/Span)`**
   - *Beleg:* BA Abschnitt 6.3, `tracker.typ` (`eval-scope`, `eval-measure`, `eval-draw`).
   - *Konsequenz:* Eine gemeinsame Aufrufstelle ermöglicht Cache-Sharing derselben Motif-Funktion auch über verschiedene Stellen im Dokument hinweg (in `05_invoice_pro` trug Memoisierung 105 von 142 ms Ersparnis). Gleichzeitig machen instabile Daten im Argument (z. B. globale Pfade/Zähler) Cache-Hits sofort kaputt.
2. **Hash-Caching existiert nur für `content` und `closure` — NICHT für `array` und `dictionary`**
   - *Beleg:* `scripts/erweitert/memoization_cost_probe.py` (BA 6.3): 2000 Aufrufe einer trivialen Funktion mit einem Array aus 5000 kleinen Dicts dauern **347 ms**; dasselbe Array in `metadata(...)` verpackt dauert **3 ms** (~115× schneller!).
   - *Konsequenz:* Niemals große rohe Arrays/Dicts direkt über memoizierte Typst-Funktionsgrenzen reichen. Wenn große Strukturen durch Funktionsaufrufe müssen: in `metadata(...)` boxen oder Aufrufgrenzen ganz vermeiden.
3. **Call-Depth-Check skaliert quadratisch mit der Aufruftiefe**
   - *Beleg:* `memoization_cost_probe.py` (BA 6.3): 2000 Ketten aus 32 geschachtelten Aufrufen sind **~98×** langsamer als 2000 Einzelaufrufe (bei nur 33× mehr Aufrufen), weil jeder Schritt die gesamte Call-Chain prüft und selbst verfolgt wird.
   - *Konsequenz:* **Schleifen statt `map`/`filter`-Closures** in der Engine. Baumtraversierungen so flach wie möglich halten (eine Ebene = maximal ein Funktionsaufruf, idealerweise iterativ/flach, wo möglich).
4. **Ein `comemo`-Cache-Hit ist NICHT kostenlos**
   - *Beleg:* BA 6.3 & 7.3 — Argument-Hashing und Call-Depth-Check laufen *vor* dem Cache-Lookup.
   - *Konsequenz:*
     - Kein Aufruf ist immer billiger als ein Cache-Hit.
     - Eine eingesparte Motif-Auswertung spart nur die Differenz, wenn `comemo` sie ohnehin als Hit beantwortet hätte (in Test 11: −38 % Auswertungen brachten nur −17 % Weave-Zeit).
     - Einzeilige Hilfsfunktionen auf Hot-Paths (z. B. `get-system-field`) kosten fast das Doppelte gegenüber direktem Zugriff (2,3 ms statt 1,3 ms pro 1000 Zugriffe).
5. **Userland-Buchführung kann den Auswertungsgewinn komplett auffressen**
   - *Beleg:* `engines/subscription-poc/` (BA 8.3): Halbierte Auswertungen (1698 vs. 3180), aber **614 ms** (erste Version 779 ms) statt **565 ms** (`escalating`).
   - *Konsequenz:* Jede neue Datenstruktur (Subscriptions, Dependency-Graph, Diffing) muss *pro Operation* gegen die echten `comemo`-Kosten (Hashing + Allokation + Call-Depth) gemessen werden.
6. **Lokalität wirkt doppelt über `comemo` (Geschwindigkeit + RAM unter `typst watch`)**
   - *Beleg:* BA 7.3 — Unveränderte Teilbaum-Eingaben halten den Inkremental-Cache über Edits hinweg warm und senken `VmHWM` drastisch (Rezeptsammlung: 5,8 → 2,3 GiB; Programmplanung: 1,6 GiB → 258 MiB).

### Offene `comemo`-Fragen (nächste Detail-Untersuchungen)
- [ ] **Boxing-Break-even:** Ab welcher Dict-/Array-Größe und Aufrufzahl ist `metadata(x)` schneller als rohes `x`? Was kostet das Erzeugen und Auspacken (`.value`) von `metadata` selbst?
- [ ] **Closure-Hashing:** Wie genau hasht Typst/comemo Closures und ihre gecapturten Variablen? Invalidiert eine neu gebaute Closure mit identischem Verhalten den Cache (Span/Capture-Identität)?
- [ ] **Eviction & RAM unter `typst watch`:** Wann wirft `comemo` Einträge weg? Warum wächst RAM über mehrere Edits hinweg und wo entsteht das Plateau?
- [ ] **Inkrementelle Wirkung von Subscriptions:** In der BA wurde `subscription-poc` vor allem auf Erstkompilierungs-Rechenzeit bewertet — wie sehen Latenz, `comemo`-Hits und RAM unter `typst watch` bei lokalen und Cross-Subproject-Edits aus (`./lab.sh watch`)?
- [ ] **Structural Sharing / Hash-Stabilität:** Wie teilt man Zustand so auf (z. B. per Key-Slice / `metadata`-Buckets / flache Indextabellen), dass eine kleine Signaländerung in `typst watch` möglichst wenige Hash-Pfade invalidiert?
- [ ] **Typst-Compiler-Interna (`typst` + `comemo` Rust-Quellcode):** Welche Constraints in Typsts Evaluation (z. B. `Tracked<...>`, `comemo::memoize`, `Value::Content` Hash-Cache, `state`/`context`-Tracking) können wir gezielt ausnutzen — und wo liegen harte Compiler-Grenzen?

---

## 2. Loom-Architektur & Datenfluss

- **Black-Box-Grenze (Informationstheoretisches Dilemma):** Solange Motifs beliebige Funktionen über den gesamten Kontext sind, kann die Engine Lesezugriffe in Typst nicht automatisch aufzeichnen. Unter Rückwärtskompatibilität ist statisches Pruning (`G_ind`) + grobgranulare Lokalität (`store`) nahe am strukturell Machbaren.
- **Subscriptions als Ausgangspunkt (nicht Dogma):** Explizite Abhängigkeiten durchbrechen die Black-Box-Grenze und könnten auch statische Analysen (Zyklenerkennung, topologische Ordnung statt blinder Fixpunkt-Runden!) ermöglichen. Preis: Schnittstellenwechsel für Paketautoren (Endnutzer-Dokumente bleiben typischerweise unberührt).
- **Durchlaufzahl vs. Durchlaufkosten:** Pruning und Lokalität reduzieren die Kosten *pro Durchlauf*, nicht die Zahl der Durchläufe (die an der längsten Abhängigkeitskette hängt). Wer echte Topologie/Scheduling oder gezieltes Re-Evaluating will, muss Abhängigkeiten kennen — oder das Ausführungsmodell ändern.
- **Pfadnummerierung & Cache-Sharing:** Relative Pfade/IDs (statt globaler Dokument-Indizes) sind entscheidend, damit unveränderte Geschwister-Teilbäume nach Einfügungen/Änderungen ihre Cache-Einträge behalten.
- **Typst-native Grenzen (`state`/`context`/`query`):** Typst trackt `state`-Reads automatisch (deshalb sind lokale `state`-Edits sehr schnell), scheitert aber still mit falschen Werten bei Ketten > 5 Layout-Iterationen (`max-passes` nicht steuerbar, dokumentreihenfolgeabhängig). Ein gutes Loom-Design kombiniert Typst-Tempo mit Reihenfolgeunabhängigkeit und kontrollierbarer Konvergenz.

---

## 3. Messmethodik & Fallstricke

- **`--timings` verzerrt Anteile:** Die Trace-Aufzeichnung selbst kostet Zeit und verschiebt Weave- vs. Engine-Anteile um bis zu ~20 %. Zeiten mit `--timings` für Zerlegung/Verhältnisse nutzen, End-to-End-Latenz immer zusätzlich ohne `--timings` (oder über `typst watch` / `hyperfine`) prüfen.
- **Source-Layout-Empfindlichkeit:** Bei kleinen Tests können reine Umformatierungen oder Funktionszuschnitte die Typst-Messzeit um bis zu ~20 % schwanken lassen — bei kleinen Effekten immer mehrfach interleaved messen (`scripts/bench_first_compile.py`) und nicht nur auf 1–2 ms optimieren.
- **PDF-Export-Untergrenze:** In großen Dokumenten (z. B. `07_realistic_generator`) kostet allein der PDF-Export nach jeder Änderung ~400 ms — die Weave-Zeit von der Gesamtlatenz immer sauber trennen (`scripts/trace_watch.py` zeigt `weave`, `layout` und `pdf` separat).
- **Trace-Messpunkte nicht verschieben:** `active_engine.typ` Zeile 4 (`tracked-weave`) und `tracker.typ` Zeilen 1–3 (`eval-scope`, `eval-measure`, `eval-draw`) werden von den Trace-Parsern per Zeilennummer erkannt.
