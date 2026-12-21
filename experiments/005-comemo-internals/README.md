# Experiment 005 — `comemo` & Typst 0.15.0 (`3ae52774`) Internals: Eviction, RAM Plateau & `Tracked<...>`

Empirische und quellcode-belegte Beantwortung der letzten beiden offenen Research-Fragen aus `LEARNINGS.md`:
1. **Eviction & RAM unter `typst watch`** (`probe_eviction_ram.py` → `eviction_ram_results.json`, `charts/01_eviction_and_ram_plateau.png`)
2. **Typst-Compiler-Interna (`Tracked<...>`, `LazyHash`/`HashLock`, `Args::Hash`, `Route::within`, `World`, `Context`)** (`probe_rust_internals.py` + `probe_followups.py` → `rust_internals_results.json`, `followup_results.json`, `charts/02_value_hash_matrix.png`)

## Ausführen

```sh
./experiments/005-comemo-internals/run_all.sh
python3 experiments/005-comemo-internals/probe_rust_internals.py
```

(jeweils innerhalb von `nix develop`).

## Wichtigste Befunde

### 1. Exakte `comemo::evict(10)`-Eviction & RAM-Plateau
- **Quellcode:** `crates/typst-cli/src/watch.rs:82` ruft nach jedem Watch-Compile `comemo::evict(10)` auf; `comemo/src/memoize.rs:144` inkrementiert `age += 1` und behält `*age <= 10`.
- **Empirische Cliff-Messung (`Part A`):**
  - `gap = 0` (sofort): `1,16 ms` (**HIT**)
  - `gap = 8`: `0,82 ms` (**HIT**)
  - `gap = 9` (9 andere Edits dazwischen, `age = 10 <= 10`): **`0,96 ms` (HIT)**
  - `gap = 10` (10 andere Edits dazwischen, `age = 11 > 10`): **`75,25 ms` (MISS — evicted!)**
  - `gap = 11`: `80,57 ms` (**MISS**)
- **RAM-Verlauf über 22 Edits (`Part B` & `Part C`, Test 11 `S=80, links=0.3`):**
  - **Reiner `comemo`-Test (`Part B`):** Monotoner Anstieg Edit 0 (`40,0 MiB`) → Edit 11 (`208,5 MiB`), danach hartes Plateau (`VmHWM = 212,7 MiB` ab Edit 11 bis 22 eingefroren; nur `+0,3 MiB/Edit` RSS-Drift wegen fehlendem `shrink_to_fit()` in `CallTree`'s `Slab`/`FxHashMap` und `ACCELERATORS`).
  - **Test 11 (`S=80, links=0.3`, 22 distinkte SP-Edits):**
    - `comemo-scope` (Loom v2): `144,7 → 377,0 MiB` (Edit 11) → **`382,9 MiB`** (Edit 22, flaches Plateau, `120–150 ms`/Edit).
    - `typst:document` (natives `state`): `205,4 → 1141,9 MiB` (Edit 11) → **`1195,5 MiB`** (Edit 22, **3,1×** RAM, `381–652 ms`/Edit).
    - `escalating` (Loom v1): `268,0 → 1400,4 MiB` (Edit 11) → **`1819,8 MiB` RSS / `1977,1 MiB` VmHWM** (Edit 22, **5,2×** Peak-RAM, bis `1330 ms`/Edit wegen Multi-Pass-Spikes bei High-Reach-SPs).

### 2. Wie `Tracked<T>` funktioniert & Compiler-Grenzen in `eval_closure`
- `crates/typst-eval/src/call.rs:593` (`eval_closure`):
  - **Hashed (vor `CallTree::get` via `SipHasher13`):** `func: &Func`, `closure: &LazyHash<Closure>`, `library: &LazyHash<Library>`, **`args: Args`**.
  - **Tracked (kein Beitrag zum `key`, stattdessen Call-Aufzeichnung in `Constraint` → `CallTree`-Präfix-Trie + `ACCELERATORS`):** `world`, `introspector`, `traced`, `sink` (`TrackedMut` mit Replay bei Hit!), `route`, `context`.
- **Harte Grenze:** Userland-`args` (`Dict`, `Array`) sind **niemals `Tracked`** — automatisches Key-Tracking auf Userland-Dicts ist im Typst-Compiler nicht vorgesehen. Loom v2s statisches `scope`-Slicing + `metadata`-Boxing ist die bestmögliche Userland-Emulation von `Tracked<Dict>`.

### 3. Neu entdeckte, empirisch belegte Compiler-Effekte (Typst 0.15.0)
- **Vollständige Hash-Caching-Matrix (2000 Aufrufe × 2000er-Payload):**
  - **O(1) gecacht:** `metadata(Dict)` (`21,0 ms`), `() => Dict` (`21,2 ms`), `bytes(json)` (`20,2 ms`), `metadata(Module)` (`20,3 ms`).
  - **O(N) uncached (Fallen!):** `raw Dict` (`73,2 ms`), `raw Array` (`136,5 ms`), **`raw Module` (400 Bindings: `49,6 ms`)**, **`fn.with(Dict)` (`FuncInner::With(Arc<(Func, Args)>)` ohne `LazyHash`: `74,0 ms` als Arg, `119,2 ms` beim Aufruf — 4,9× langsamer als Closure-Capture `i => ...` mit `24,5 ms`!)**.
- **Call-Site-`Span`-Sensitivität (`Args::Hash` & `Arg::Hash` hashen `span`!):**
  - 4 direkte Aufrufe `heavy(42)` auf 4 Zeilen: **`343,5 ms`** (4 Misses).
  - 4 Aufrufe über gemeinsamen 1-Zeilen-Wrapper `call1(heavy, 42)`: **`102,8 ms`** (1 Miss + 3 Hits!).
- **Upstream-Bug in Typst 0.15.0 `Route::within` (`crates/typst-library/src/engine.rs:411,422`):**
  - `Route::within` speichert `depth` statt `depth - self.len` in `self.upper`, sodass `upper + self.len <= depth` (`81 <= 80`) **immer `false`** ist!
  - Folge: `ast::FuncCall::eval` (`call.rs:30`) zahlt auf **jedem einzelnen Funktions-/Methodenaufruf** (selbst `calc.rem`!) ~65 ns × Call-Depth `Tracked<Route>`-Overhead (`only_depth_2`: `157,6 ms` vs. `only_depth_55`: `489,2 ms` vs. `only_depth_65`: `559,4 ms` bei exakt 1 Ausführung von `heavy`!). Cross-Depth-Cache-Sharing funktioniert dabei trotzdem (`distinct_2_then_55`: `162,3 ms`!).
- **`Tracked<dyn World>` File-Split (`typst watch`):** Statische Berechnung in separater `.typ`-Datei wird per `#[memoize] eval` komplett gecacht (`1,47 ms` statt `92,91 ms` im Monolithen = **63× schneller**).
- **`Tracked<Context>::styles()` Firewall-Pattern:** Unverwandtes `#set par(leading: ...)` invalidiert Inline-`context`-Blöcke, die nur `text.size` lesen (`6,8 → 87,7 ms` = **13× langsamer**); Auslagern in eine reine Helper-Funktion `#context helper(text.size)` erzeugt eine `comemo`-Firewall (`87,7 → 6,25 ms` = **14× schneller**).
