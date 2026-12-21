#!/usr/bin/env python3
"""Experiment 005 — Part 2: Empirical probes of Typst 0.15.0 (3ae52774) comemo & Tracked internals.

Tests every compiler-level finding directly against the installed Typst 0.15.0 binary:
  1. Value Hash-Caching Matrix (`Dict`, `Array`, `metadata`, `Closure`, `Func::with`, `Bytes`, `Module`)
     AND pre-bound call cost (`f.with(big)` vs `x => f(big, x)` vs `f(metadata(big), x)`).
  2. Call-site `Span` sensitivity (`Func::Hash` & `Args::Hash` across same vs distinct AST spans).
  3. `Route::within` + `Route::upper` cross-depth cache sharing (depth 2 vs 30 vs 60 vs 70).
  4. `Tracked<dyn World>` module-level caching under `typst watch` (split file vs monolith).
  5. `Tracked<Context>::styles()` coarse-grained invalidation on unrelated style change.
"""

from __future__ import annotations

import json
import re
import shutil
import statistics
import subprocess
import tempfile
import time
import urllib.request
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent
TIMESTAMP = "1700000000"
WATCH_RX = re.compile(r"compiled successfully in ([0-9.]+)\s*(ns|µs|us|ms|s)")


def _to_ms(val: str, unit: str) -> float:
    x = float(val)
    if unit == "s":
        return x * 1000.0
    if unit == "ms":
        return x
    if unit in ("µs", "us"):
        return x / 1000.0
    if unit == "ns":
        return x / 1_000_000.0
    return x


def find_typst() -> str:
    t = shutil.which("typst")
    if not t:
        raise RuntimeError("typst binary not found in PATH")
    return t


def pin() -> list[str]:
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def time_compile(typst: str, root: Path, entry: Path, runs: int = 5) -> float:
    pdf = root / "out.pdf"
    cmd = pin() + [
        typst, "compile", "--root", str(root), "--ignore-system-fonts",
        "--creation-timestamp", TIMESTAMP, str(entry), str(pdf),
    ]
    # 1 warmup
    p = subprocess.run(cmd, capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError(f"compile failed for {entry.name}:\n{p.stderr}")
    samples = []
    for _ in range(runs):
        t0 = time.perf_counter()
        p = subprocess.run(cmd, capture_output=True, text=True)
        dt = (time.perf_counter() - t0) * 1000.0
        if p.returncode != 0:
            raise RuntimeError(p.stderr)
        samples.append(dt)
    return round(statistics.median(samples), 2)


def wait_compile(log_path: Path, n: int, timeout: float = 45.0, rewrite_fn=None) -> float:
    t0 = time.time()
    retries = 0
    while time.time() - t0 < timeout:
        txt = log_path.read_text(encoding="utf-8", errors="replace")
        ts = [_to_ms(x, u) for x, u in WATCH_RX.findall(txt)]
        if len(ts) >= n:
            return round(ts[n - 1], 3)
        if re.search(r"^error:", txt, re.M):
            raise RuntimeError(txt[-2000:])
        if rewrite_fn is not None and retries < 3 and time.time() - t0 > 2.0 * (retries + 1):
            retries += 1
            rewrite_fn(retries)
        time.sleep(0.025)
    tail = log_path.read_text(encoding="utf-8", errors="replace")[-1200:]
    raise RuntimeError(f"timeout waiting for compile #{n}; log tail:\n{tail}")


# ---------------------------------------------------------------------------
# PROBE 0: Quick Rust Hash impl check (Func, Args, Source)
# ---------------------------------------------------------------------------
def check_rust_hash_impls() -> dict:
    print("\n=== Probe 0: Verify Func::Hash & Args::Hash in Typst 0.15.0 (3ae52774) ===")
    base = "https://raw.githubusercontent.com/typst/typst/3ae52774"
    out = {}
    for label, path, needle in (
        ("Func_Hash", "crates/typst-library/src/foundations/func.rs", "impl Hash for Func"),
        ("Args_Hash", "crates/typst-library/src/foundations/args.rs", "impl Hash for Args"),
        ("Arg_Hash", "crates/typst-library/src/foundations/args.rs", "impl Hash for Arg"),
        ("Source_Hash", "crates/typst-syntax/src/source.rs", "impl Hash for Source"),
    ):
        try:
            with urllib.request.urlopen(f"{base}/{path}", timeout=12) as r:
                lines = r.read().decode("utf-8").splitlines()
            found = []
            for idx, line in enumerate(lines):
                if needle in line or ("#[derive(" in line and "Hash" in line and idx + 1 < len(lines) and ("pub struct Args" in lines[idx+1] or "pub struct Arg" in lines[idx+1] or "pub struct Func" in lines[idx+1] or "pub struct Source" in lines[idx+1])):
                    found.append("\n".join(f"{j+1}: {lines[j]}" for j in range(idx, min(len(lines), idx + 14))))
            out[label] = found
            print(f"  [{label}] matches={len(found)}")
            for f in found[:2]:
                for ln in f.splitlines():
                    print("    " + ln)
        except Exception as e:
            out[label] = [f"error: {e}"]
            print(f"  [{label}] error: {e}")
    return out


# ---------------------------------------------------------------------------
# PROBE 1: Complete Value Hash-Caching Matrix + Func::with trap
# ---------------------------------------------------------------------------
def probe_value_hash_matrix(typst: str) -> dict:
    print("\n=== Probe 1: Value Hash-Caching Matrix (2,000 calls x 2,000-key payload) ===")
    work = Path("/dev/shm/loom_exp005_hash")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)

    # Create a module with 400 exported bindings to test Module hashing
    mod_lines = [f'#let k{i} = "val-{i}-padding-data"' for i in range(400)]
    (work / "bigmod.typ").write_text("\n".join(mod_lines) + "\n", encoding="utf-8")

    setup = (
        '#import "bigmod.typ" as bigmod\n'
        '#let big-dict = { let d = (:); for i in range(2000) { d.insert("k" + str(i), i * 3 + 1) }; d }\n'
        '#let big-arr = range(2000).map(i => ("k" + str(i), i * 3 + 1))\n'
        '#let boxed-dict = metadata(big-dict)\n'
        '#let clos-dict = () => big-dict\n'
        '#let id-fn(a, b) = b\n'
        '#let with-dict = id-fn.with(big-dict)\n'
        '#let bytes-dict = bytes(json.encode(big-dict))\n'
        '#let boxed-mod = metadata(bigmod)\n'
        '#let sink(x) = 1\n'
        '#let sink2(x, i) = i\n'
        '#let fn-raw(d, i) = i\n'
        '#let fn-with = fn-raw.with(big-dict)\n'
        '#let fn-clos = i => fn-raw(big-dict, i)\n'
        '#let fn-clos-only = i => { let _ = big-dict; i }\n'
        '#let fn-boxed(b, i) = i\n'
    )

    # Part 1A: Passing payload into memoized sink(payload) 2,000 times (cache HIT path = pure hashing!)
    cases_pass = {
        "baseline_int":      'for i in range(2000) { let _ = sink(42) }',
        "raw_dict":          'for i in range(2000) { let _ = sink(big-dict) }',
        "raw_array":         'for i in range(2000) { let _ = sink(big-arr) }',
        "metadata_dict":     'for i in range(2000) { let _ = sink(boxed-dict) }',
        "closure_dict":      'for i in range(2000) { let _ = sink(clos-dict) }',
        "func_with_dict":    'for i in range(2000) { let _ = sink(with-dict) }',
        "bytes_dict":        'for i in range(2000) { let _ = sink(bytes-dict) }',
        "raw_module_400":    'for i in range(2000) { let _ = sink(bigmod) }',
        "metadata_mod_400":  'for i in range(2000) { let _ = sink(boxed-mod) }',
    }

    # Part 1B: Calling pre-bound functions 2,000 times with DISTINCT arg `i` (cache MISS path!)
    cases_call = {
        "call_raw_dict":       'for i in range(2000) { let _ = fn-raw(big-dict, i) }',
        "call_func_with_dict": 'for i in range(2000) { let _ = fn-with(i) }',
        "call_closure_cap":    'for i in range(2000) { let _ = fn-clos-only(i) }',
        "call_metadata_dict":  'for i in range(2000) { let _ = fn-boxed(boxed-dict, i) }',
        "call_bytes_dict":     'for i in range(2000) { let _ = sink2(bytes-dict, i) }',
    }

    results = {"pass_2000_hits": {}, "call_2000_misses": {}}
    try:
        for name, body in cases_pass.items():
            f = work / f"p_{name}.typ"
            f.write_text(setup + f"#let _ = {{ {body} }}\nOK\n", encoding="utf-8")
            ms = time_compile(typst, work, f, runs=5)
            results["pass_2000_hits"][name] = ms
            print(f"  [pass HIT ] {name:20s}: {ms:7.2f} ms")

        for name, body in cases_call.items():
            f = work / f"c_{name}.typ"
            f.write_text(setup + f"#let _ = {{ {body} }}\nOK\n", encoding="utf-8")
            ms = time_compile(typst, work, f, runs=5)
            results["call_2000_misses"][name] = ms
            print(f"  [call MISS] {name:20s}: {ms:7.2f} ms")
    finally:
        shutil.rmtree(work, ignore_errors=True)

    return results


# ---------------------------------------------------------------------------
# PROBE 2: Call-site Span sharing (direct vs shared wrapper)
# ---------------------------------------------------------------------------
def probe_span_sharing(typst: str) -> dict:
    print("\n=== Probe 2: Call-site Span Sensitivity (heavy(42) x 4 calls) ===")
    work = Path("/dev/shm/loom_exp005_span")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)

    heavy = (
        '#let heavy(x) = {\n'
        '  let s = x\n'
        '  for i in range(100000) { s = calc.rem(s * 17 + i, 999983) }\n'
        '  s\n'
        '}\n'
        '#let call1(f, x) = f(x)\n'
    )

    cases = {
        "1_call_baseline": (
            heavy + '#let r = heavy(42)\n#r\n'
        ),
        "4_calls_same_loop_span": (
            heavy + '#let r = for i in range(4) { (heavy(42),) }\n#r\n'
        ),
        "4_calls_distinct_lines_direct": (
            heavy
            + '#let a = heavy(42)\n'
            + '#let b = heavy(42)\n'
            + '#let c = heavy(42)\n'
            + '#let d = heavy(42)\n'
            + '#(a, b, c, d)\n'
        ),
        "4_calls_distinct_lines_via_wrapper": (
            heavy
            + '#let a = call1(heavy, 42)\n'
            + '#let b = call1(heavy, 42)\n'
            + '#let c = call1(heavy, 42)\n'
            + '#let d = call1(heavy, 42)\n'
            + '#(a, b, c, d)\n'
        ),
        "2_distinct_anon_closures_same_body": (
            '#let c1(x) = { let s = x; for i in range(100000) { s = calc.rem(s * 17 + i, 999983) }; s }\n'
            '#let c2(x) = { let s = x; for i in range(100000) { s = calc.rem(s * 17 + i, 999983) }; s }\n'
            '#let call1(f, x) = f(x)\n'
            '#let a = call1(c1, 42)\n'
            '#let b = call1(c2, 42)\n'
            '#(a, b)\n'
        ),
    }

    results = {}
    try:
        for name, src in cases.items():
            f = work / f"{name}.typ"
            f.write_text(src, encoding="utf-8")
            ms = time_compile(typst, work, f, runs=3)
            results[name] = ms
            print(f"  {name:38s}: {ms:7.2f} ms")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return results


# ---------------------------------------------------------------------------
# PROBE 3: Route::within + Route::upper cross-depth cache sharing
# ---------------------------------------------------------------------------
def probe_route_depth(typst: str) -> dict:
    print("\n=== Probe 3: Route::within Cross-Depth Cache Sharing ===")
    work = Path("/dev/shm/loom_exp005_route")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)

    # Note: heavy_leaf has inner depth 0; heavy_rec(x, 6) has inner depth 6.
    common = (
        '#let heavy(x) = {\n'
        '  let s = x\n'
        '  for i in range(100000) { s = calc.rem(s * 17 + i, 999983) }\n'
        '  s\n'
        '}\n'
        '#let heavy-rec(x, d) = if d == 0 { heavy(x) } else { heavy-rec(x, d - 1) }\n'
        '#let at-depth(n, f, x) = if n == 0 { f(x) } else { at-depth(n - 1, f, x) }\n'
    )

    cases = {
        "depth_2_once": (
            common + '#let a = at-depth(2, heavy, 42)\n#a\n'
        ),
        "depth_2_then_30_then_60": (
            common
            + '#let a = at-depth(2, heavy, 42)\n'
            + '#let b = at-depth(30, heavy, 42)\n'
            + '#let c = at-depth(60, heavy, 42)\n'
            + '#(a, b, c)\n'
        ),
        "rec_d6_at_depth_2_then_depth_55": (
            common
            + '#let call-r(x) = heavy-rec(x, 6)\n'
            + '#let a = at-depth(2, call-r, 42)\n'
            + '#let b = at-depth(55, call-r, 42)\n'
            + '#(a, b)\n'
        ),
        "rec_d6_at_depth_55_then_depth_2": (
            common
            + '#let call-r(x) = heavy-rec(x, 6)\n'
            + '#let a = at-depth(55, call-r, 42)\n'
            + '#let b = at-depth(2, call-r, 42)\n'
            + '#(a, b)\n'
        ),
    }

    results = {}
    try:
        for name, src in cases.items():
            f = work / f"{name}.typ"
            f.write_text(src, encoding="utf-8")
            ms = time_compile(typst, work, f, runs=3)
            results[name] = ms
            print(f"  {name:35s}: {ms:7.2f} ms")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return results


# ---------------------------------------------------------------------------
# PROBE 4: Tracked<dyn World> file-level caching (split vs monolith in watch)
# ---------------------------------------------------------------------------
def probe_world_file_split(typst: str) -> dict:
    print("\n=== Probe 4: Tracked<dyn World> Module-Level Caching (watch) ===")
    results = {}

    for mode in ("split_file", "monolith_same_file"):
        work = Path(f"/dev/shm/loom_exp005_world_{mode}")
        shutil.rmtree(work, ignore_errors=True)
        work.mkdir(parents=True)
        log_path = work / "watch.log"

        heavy_code = (
            '#let static-data = {\n'
            '  let s = 0\n'
            '  for i in range(120000) { s = calc.rem(s * 17 + i, 999983) }\n'
            '  s\n'
            '}\n'
        )
        main = work / "main.typ"
        bump = work / "bump.typ"

        if mode == "split_file":
            (work / "static_lib.typ").write_text(heavy_code, encoding="utf-8")
            bump.write_text("#let v = 0\n", encoding="utf-8")
            main.write_text('#import "static_lib.typ": static-data\n#import "bump.typ": v\nData #static-data / v=#v\n', encoding="utf-8")
            def edit_fn(k, retry=0):
                bump.write_text(f"#let v = {k}\n#let _r = {retry}\n", encoding="utf-8")
        else:
            def edit_fn(k, retry=0):
                main.write_text(heavy_code + f"#let v = {k}\n#let _r = {retry}\nData #static-data / v=#v\n", encoding="utf-8")
            edit_fn(0)

        cmd = pin() + [
            typst, "watch", "--root", str(work), "--ignore-system-fonts",
            "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf"),
        ]
        try:
            with open(log_path, "w", encoding="utf-8") as log:
                proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                try:
                    t0 = wait_compile(log_path, 1)
                    time.sleep(0.35)
                    edits = []
                    for k in range(1, 5):
                        edit_fn(k)
                        ms = wait_compile(log_path, k + 1, rewrite_fn=lambda r, kk=k: edit_fn(kk, r))
                        edits.append(ms)
                        time.sleep(0.18)
                    med = round(statistics.median(edits), 2)
                    results[mode] = {"init_ms": t0, "edit_samples_ms": edits, "edit_median_ms": med}
                    print(f"  {mode:22s}: init={t0:6.2f} ms | edit median={med:6.2f} ms {edits}")
                finally:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
        finally:
            shutil.rmtree(work, ignore_errors=True)
    return results


# ---------------------------------------------------------------------------
# PROBE 5: Tracked<Context>::styles() coarse-grained StyleChain invalidation
# ---------------------------------------------------------------------------
def probe_context_coarse_styles(typst: str) -> dict:
    print("\n=== Probe 5: Tracked<Context>::styles() Coarse-Grained Invalidation (watch) ===")
    work = Path("/dev/shm/loom_exp005_ctx")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    log_path = work / "watch.log"
    main = work / "main.typ"
    bump = work / "bump.typ"

    # 80 context blocks that ONLY read `text.size` (doing heavy work inside context)
    # Plus an UNRELATED `#set par(leading: ...)` controlled by `bump.typ`!
    main.write_text(
        '#import "bump.typ": lead, unrelated\n'
        '#set par(leading: lead)\n'
        '#let ctx-work(i, sz) = {\n'
        '  let s = i\n'
        '  for j in range(1200) { s = calc.rem(s * 13 + j, 9973) }\n'
        '  [#sz (#s)]\n'
        '}\n'
        'Unrelated: #unrelated\n'
        '#for i in range(80) [\n'
        '  #context ctx-work(i, text.size)\n'
        ']\n',
        encoding="utf-8",
    )

    def write_bump(lead_em: float, un: int, retry: int = 0):
        bump.write_text(f"#let lead = {lead_em:.3f}em\n#let unrelated = {un}\n#let _r = {retry}\n", encoding="utf-8")

    write_bump(0.650, 0)
    cmd = pin() + [
        typst, "watch", "--root", str(work), "--ignore-system-fonts",
        "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf"),
    ]
    res = {}
    try:
        with open(log_path, "w", encoding="utf-8") as log:
            proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
            try:
                t0 = wait_compile(log_path, 1)
                res["init_ms"] = t0
                time.sleep(0.35)
                n = 1

                # Edit A: change `unrelated` (does NOT touch StyleChain!)
                un_ms = []
                for k in range(1, 5):
                    write_bump(0.650, k)
                    n += 1
                    ms = wait_compile(log_path, n, rewrite_fn=lambda r, kk=k: write_bump(0.650, kk, r))
                    un_ms.append(ms)
                    time.sleep(0.18)

                # Edit B: change `par.leading` (touches StyleChain, NOT `text.size`!)
                st_ms = []
                for k in range(1, 5):
                    ld = 0.650 + 0.01 * k
                    write_bump(ld, 4)
                    n += 1
                    ms = wait_compile(log_path, n, rewrite_fn=lambda r, l=ld: write_bump(l, 4, r))
                    st_ms.append(ms)
                    time.sleep(0.18)

                res["edit_non_style_ms"] = un_ms
                res["edit_non_style_median_ms"] = round(statistics.median(un_ms), 2)
                res["edit_unrelated_style_ms"] = st_ms
                res["edit_unrelated_style_median_ms"] = round(statistics.median(st_ms), 2)
                print(f"  init:                      {t0:6.2f} ms")
                print(f"  edit non-style var:        {res['edit_non_style_median_ms']:6.2f} ms  {un_ms}")
                print(f"  edit UNRELATED par.leading:{res['edit_unrelated_style_median_ms']:6.2f} ms  {st_ms}")
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return res


def main():
    typst = find_typst()
    out = {}
    out["rust_hash_impls"] = check_rust_hash_impls()
    out["value_hash_matrix"] = probe_value_hash_matrix(typst)
    out["span_sharing"] = probe_span_sharing(typst)
    out["route_depth"] = probe_route_depth(typst)
    out["world_file_split"] = probe_world_file_split(typst)
    out["context_coarse_styles"] = probe_context_coarse_styles(typst)

    out_path = OUT_DIR / "rust_internals_results.json"
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {out_path}")


if __name__ == "__main__":
    main()
