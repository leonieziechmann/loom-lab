#!/usr/bin/env python3
"""Follow-up probes for Experiment 005:
  3b) Dissect `rec_d6_at_depth_55_then_depth_2` (483 ms vs 156 ms) using exact `--timings` call counts!
  5b) Verify `Tracked<Context>::styles()` coarse invalidation: INLINE work in `context` vs extracted helper.
"""

from __future__ import annotations

import json
import re
import shutil
import statistics
import subprocess
import time
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent
TIMESTAMP = "1700000000"
WATCH_RX = re.compile(r"compiled successfully in ([0-9.]+)\s*(ns|µs|us|ms|s)")


def _to_ms(val: str, unit: str) -> float:
    x = float(val)
    return x * 1000.0 if unit == "s" else x if unit == "ms" else x / 1000.0 if unit in ("µs", "us") else x / 1e6


def find_typst() -> str:
    return shutil.which("typst")


def pin() -> list[str]:
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def wait_compile(log_path: Path, n: int, timeout: float = 30.0, rewrite_fn=None) -> float:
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
    raise RuntimeError(f"timeout #{n}:\n{log_path.read_text(errors='replace')[-1000:]}")


def probe_3b_route_timings(typst: str) -> dict:
    print("\n=== Probe 3b: Route::within Asymmetric Depth Cost Dissection ===")
    work = Path("/dev/shm/loom_exp005_3b")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)

    # Use TWO separate depth wrappers (`wrap-a`, `wrap-b`) calling a SHARED trampoline `go(x)`
    # so `at-depth` memoization doesn't confound the call-depth test!
    common = (
        '#let heavy(x) = {\n'
        '  let s = x\n'
        '  for i in range(100000) { s = calc.rem(s * 17 + i, 999983) }\n'
        '  s\n'
        '}\n'
        '#let heavy-rec(x, d) = if d == 0 { heavy(x) } else { heavy-rec(x, d - 1) }\n'
        '#let call-r(x) = heavy-rec(x, 6)\n'
        '#let wrap-a(n, x) = if n == 0 { call-r(x) } else { wrap-a(n - 1, x) }\n'
        '#let wrap-b(n, x) = if n == 0 { call-r(x) } else { wrap-b(n - 1, x) }\n'
        '#let call-via(n, x) = if n == 0 { call-r(x) } else { call-via(n - 1, x) }\n'
    )

    cases = {
        "only_depth_2":       common + "#let a = wrap-a(2, 42)\n#a\n",
        "only_depth_55":      common + "#let a = wrap-a(55, 42)\n#a\n",
        "only_depth_65":      common + "#let a = wrap-a(65, 42)\n#a\n",
        "shared_2_then_55":   common + "#let a = call-via(2, 42)\n#let b = call-via(55, 42)\n#(a, b)\n",
        "shared_55_then_2":   common + "#let a = call-via(55, 42)\n#let b = call-via(2, 42)\n#(a, b)\n",
        "distinct_2_then_55": common + "#let a = wrap-a(2, 42)\n#let b = wrap-b(55, 42)\n#(a, b)\n",
        "distinct_55_then_2": common + "#let a = wrap-a(55, 42)\n#let b = wrap-b(2, 42)\n#(a, b)\n",
    }

    res = {}
    try:
        for name, src in cases.items():
            f = work / f"{name}.typ"
            f.write_text(src, encoding="utf-8")
            trace = work / f"{name}.json"
            pdf = work / "out.pdf"
            cmd = pin() + [typst, "compile", "--root", str(work), "--ignore-system-fonts",
                           "--creation-timestamp", TIMESTAMP, str(f), str(pdf)]
            # Warmup + 3 clean runs
            subprocess.run(cmd, check=True, capture_output=True)
            samples = []
            for _ in range(3):
                t0 = time.perf_counter()
                subprocess.run(cmd, check=True, capture_output=True)
                samples.append((time.perf_counter() - t0) * 1000.0)
            med = round(statistics.median(samples), 2)
            # 1 timing run to count actual executions of `heavy` (line 1-5)
            subprocess.run(cmd[:-2] + ["--timings", str(trace), str(f), str(pdf)], check=True, capture_output=True)
            events = json.loads(trace.read_text(encoding="utf-8"))
            heavy_calls = 0
            heavy_execs = 0
            for e in events:
                if e.get("ph") == "B" and e.get("name") == "func call":
                    # Check line 6 (`heavy(x)`) vs `heavy-rec` (line 6)
                    ln = e.get("args", {}).get("line")
                    if ln == 6:
                        heavy_calls += 1
                if e.get("ph") == "B" and e.get("name") == "for loop" and e.get("args", {}).get("line") == 3:
                    heavy_execs += 1
            res[name] = {"median_ms": med, "heavy_loop_execs": heavy_execs}
            print(f"  {name:22s}: {med:7.2f} ms | heavy body execs={heavy_execs}")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return res


def probe_5b_inline_context(typst: str) -> dict:
    print("\n=== Probe 5b: Tracked<Context>::styles() INLINE vs HELPER inside context ===")
    res = {}
    for mode in ("inline_in_context", "helper_firewall_in_context"):
        work = Path(f"/dev/shm/loom_exp005_5b_{mode}")
        shutil.rmtree(work, ignore_errors=True)
        work.mkdir(parents=True)
        log_path = work / "watch.log"
        main = work / "main.typ"
        bump = work / "bump.typ"

        if mode == "inline_in_context":
            body = (
                '#for i in range(80) [\n'
                '  #context {\n'
                '    let sz = text.size\n'
                '    let s = i\n'
                '    for j in range(1200) { s = calc.rem(s * 13 + j, 9973) }\n'
                '    [#sz (#s)]\n'
                '  }\n'
                ']\n'
            )
        else:
            body = (
                '#let ctx-work(i, sz) = {\n'
                '  let s = i\n'
                '  for j in range(1200) { s = calc.rem(s * 13 + j, 9973) }\n'
                '  [#sz (#s)]\n'
                '}\n'
                '#for i in range(80) [\n'
                '  #context ctx-work(i, text.size)\n'
                ']\n'
            )

        main.write_text(
            '#import "bump.typ": lead, unrelated\n'
            '#set par(leading: lead)\n'
            'Unrelated: #unrelated\n' + body,
            encoding="utf-8",
        )

        def write_bump(lead_em: float, un: int, retry: int = 0):
            bump.write_text(f"#let lead = {lead_em:.3f}em\n#let unrelated = {un}\n#let _r = {retry}\n", encoding="utf-8")

        write_bump(0.650, 0)
        cmd = pin() + [typst, "watch", "--root", str(work), "--ignore-system-fonts",
                       "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf")]
        try:
            with open(log_path, "w", encoding="utf-8") as log:
                proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                try:
                    t0 = wait_compile(log_path, 1)
                    time.sleep(0.35)
                    n = 1
                    un_ms, st_ms = [], []
                    for k in range(1, 5):
                        write_bump(0.650, k)
                        n += 1
                        un_ms.append(wait_compile(log_path, n, rewrite_fn=lambda r, kk=k: write_bump(0.650, kk, r)))
                        time.sleep(0.18)
                    for k in range(1, 5):
                        ld = 0.650 + 0.01 * k
                        write_bump(ld, 4)
                        n += 1
                        st_ms.append(wait_compile(log_path, n, rewrite_fn=lambda r, l=ld: write_bump(l, 4, r)))
                        time.sleep(0.18)
                    res[mode] = {
                        "init_ms": t0,
                        "edit_non_style_med_ms": round(statistics.median(un_ms), 2),
                        "edit_unrelated_style_med_ms": round(statistics.median(st_ms), 2),
                    }
                    print(f"  {mode:28s}: init={t0:6.2f} ms | non-style={res[mode]['edit_non_style_med_ms']:5.2f} ms | UNRELATED par.leading={res[mode]['edit_unrelated_style_med_ms']:6.2f} ms")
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
    out = {
        "route_timings_3b": probe_3b_route_timings(typst),
        "context_styles_5b": probe_5b_inline_context(typst),
    }
    p = OUT_DIR / "followup_results.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {p}")


if __name__ == "__main__":
    main()
