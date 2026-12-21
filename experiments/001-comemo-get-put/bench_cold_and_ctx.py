#!/usr/bin/env python3
"""Compare first-compile (NO --timings!) and context-entries=500 Watch X-Ray
for escalating (local), subscription-poc (subscribe), and exp001 (comemo get/put)."""

from __future__ import annotations

import os
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import bench_incremental as inc  # noqa: E402
import trace_watch as tw  # noqa: E402
import bench_watch as bw  # noqa: E402

TYPST = shutil.which("typst")
assert TYPST


def bench_cold(label: str, cmd_fn, runs: int = 5) -> float:
    times = []
    for r in range(runs + 1):
        t0 = time.perf_counter()
        subprocess.run(cmd_fn(), check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        dt = (time.perf_counter() - t0) * 1000.0
        if r > 0:
            times.append(dt)
    med = statistics.median(times)
    print(f"  {label:<38} median={med:7.1f} ms  (min={min(times):.1f}, max={max(times):.1f})")
    return med


def main() -> None:
    base = Path("/dev/shm") / f"loom_exp001_cold_{os.getpid()}"
    shutil.rmtree(base, ignore_errors=True)
    base.mkdir(parents=True)
    try:
        esc_root, esc_entry, _ = inc.make_copy(base, "esc", "escalating", inc.TEST11)
        sub_root, sub_entry, _ = inc.make_copy(base, "sub", "subscription-poc", inc.TEST11)
        exp_root, exp_entry, _ = bw.stage_exp(base / "exp")

        scenarios = [
            ("links=0, ctx=0", {"links": "0", "context-entries": "0"}),
            ("links=0.3, ctx=0", {"links": "0.3", "context-entries": "0"}),
            ("links=0.3, ctx=500", {"links": "0.3", "context-entries": "500"}),
        ]

        print("=== FIRST COMPILE (NO --timings, wall ms, median of 5 runs on core 3) ===")
        for title, kn in scenarios:
            print(f"\n[{title}]")
            out_pdf = base / "out.pdf"

            def mk(root, entry, extra):
                args = ["taskset", "-c", "3", TYPST, "compile", "--root", str(root),
                        "--ignore-system-fonts", "--creation-timestamp", inc.TIMESTAMP]
                for k, v in (kn | extra).items():
                    args += ["--input", f"{k}={v}"]
                args += [str(entry), str(out_pdf)]
                return args

            bench_cold("escalating (local)", lambda: mk(esc_root, esc_entry, {"mode": "local"}))
            bench_cold("subscription-poc (subscribe)", lambda: mk(sub_root, sub_entry, {"mode": "subscribe"}))
            bench_cold("exp001 get/put (decl)", lambda: mk(exp_root, exp_entry, {"put-mode": "decl"}))
            bench_cold("exp001 get/put (fn)", lambda: mk(exp_root, exp_entry, {"put-mode": "fn"}))

        print("\n=== WATCH X-RAY WITH context-entries=500, links=0.3 ===")
        r_esc = tw.run_watch_session(TYPST, "escalating", inc.TEST11,
                                     {"mode": "local", "links": "0.3", "context-entries": "500"},
                                     base / "w_esc", 3, 180.0)
        tw.print_report(r_esc)
        r_exp = bw.run_watch(TYPST, {"links": "0.3", "context-entries": "500", "put-mode": "decl"}, core=3)
        tw.print_report(r_exp)
    finally:
        shutil.rmtree(base, ignore_errors=True)


if __name__ == "__main__":
    main()
