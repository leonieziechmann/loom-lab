#!/usr/bin/env python3
"""Detailed module-import + Watch signal-2 profiler for invoice-pro-v3."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def summarize_trace(trace_path: Path, title: str):
    data = json.loads(trace_path.read_text(encoding="utf-8"))
    events = data if isinstance(data, list) else data.get("traceEvents", [])
    stacks = defaultdict(list)
    intervals = []
    for idx, ev in enumerate(events):
        ph = ev.get("ph")
        key = (ev.get("pid", 0), ev.get("tid", 0))
        if ph == "B":
            stacks[key].append((ev, idx, 0.0))
        elif ph == "E":
            if stacks[key]:
                b_ev, order, child_us = stacks[key].pop()
                dur = float(ev.get("ts", 0)) - float(b_ev.get("ts", 0))
                self_us = max(0.0, dur - child_us)
                args = b_ev.get("args", {}) or {}
                intervals.append((str(b_ev.get("name", "")), str(args.get("file", "")), args.get("line", ""), dur, self_us))
                if stacks[key]:
                    pe, po, pc = stacks[key][-1]
                    stacks[key][-1] = (pe, po, pc + dur)

    print(f"\n================ {title} ================")
    # 1. File evals sorted by total time
    evals = [(dur / 1000.0, slf / 1000.0, f) for (n, f, l, dur, slf) in intervals if n == "eval" and f]
    evals.sort(key=lambda x: -x[0])
    print("\n--- TOP 25 MODULE `eval` SPANS (Total / Self ms) ---")
    for tot, slf, f in evals[:25]:
        sf = f
        for m in ("invoice-pro-turbo/", "invoice-pro-v3/", "engines/", "loom/", "letter-pro/", "ibanator/", "cades/", "oxifmt/"):
            if m in sf:
                sf = sf[sf.index(m):]
                break
        if len(sf) > 65:
            sf = "..." + sf[-62:]
        print(f"  tot={tot:7.2f}ms | self={slf:6.2f}ms | {sf}")

    # 2. Top 20 spans by self time
    by_span = defaultdict(lambda: [0, 0.0, 0.0])
    for name, file_, line, dur_us, self_us in intervals:
        sf = file_
        for m in ("invoice-pro-turbo/", "invoice-pro-v3/", "engines/", "loom/", "letter-pro/", "ibanator/", "cades/", "oxifmt/"):
            if m in sf:
                sf = sf[sf.index(m):]
                break
        if len(sf) > 55:
            sf = "..." + sf[-52:]
        sk = (name, sf, line)
        by_span[sk][0] += 1
        by_span[sk][1] += dur_us / 1000.0
        by_span[sk][2] += self_us / 1000.0
    print("\n--- TOP 20 SPANS BY SELF TIME ---")
    for (name, sf, line), (cnt, tot, slf) in sorted(by_span.items(), key=lambda x: -x[1][2])[:20]:
        print(f"  {cnt:6d}x | self={slf:6.2f}ms | tot={tot:7.2f}ms | {name} @ {sf}:{line}")


def profile_watch(main_file: Path, root_dir: Path, trace_pattern: Path):
    """Run live `typst watch`, trigger 1-item edit (signal-2), return edit trace path."""
    out_pdf = root_dir / "watch.pdf"
    cmd = [
        "typst", "watch", "--root", str(root_dir), "--ignore-system-fonts",
        "--timings", str(trace_pattern), str(main_file), str(out_pdf),
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        # Wait for compile 1
        t0 = time.time()
        while time.time() - t0 < 20:
            line = proc.stdout.readline()
            if not line:
                break
            if "compiled" in line:
                break
        time.sleep(0.25)
        # Apply signal-2 edit (price 199.50 -> 209.50 on the literature item)
        src = main_file.read_text(encoding="utf-8")
        assert "199.50" in src
        main_file.write_text(src.replace("199.50", "209.50", 1), encoding="utf-8")
        t1 = time.time()
        while time.time() - t1 < 20:
            line = proc.stdout.readline()
            if not line:
                break
            if "compiled" in line:
                print(f"  [Watch Edit 1] {line.strip()}")
                break
        time.sleep(0.15)
        # Apply edit 2 (typo in description of Email Infrastructure Setup -> test text-only edit!)
        src2 = main_file.read_text(encoding="utf-8")
        main_file.write_text(src2.replace("Included baseline service", "Included standard service", 1), encoding="utf-8")
        t2 = time.time()
        while time.time() - t2 < 20:
            line = proc.stdout.readline()
            if not line:
                break
            if "compiled" in line:
                print(f"  [Watch Edit 2 (text-only)] {line.strip()}")
                break
        time.sleep(0.35)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()


def main():
    rel_main = sys.argv[1] if len(sys.argv) > 1 else "experiments/013-invoice-pro-v3/main_v3.typ"
    src_pkg_rel = sys.argv[2] if len(sys.argv) > 2 else "experiments/013-invoice-pro-v3"
    tmp = Path(tempfile.mkdtemp(prefix="prof_det_", dir="/dev/shm"))
    try:
        shutil.copytree(ROOT / "engines", tmp / "engines")
        shutil.copy2(ROOT / "tracker.typ", tmp / "tracker.typ")
        shutil.copytree(ROOT / "loom", tmp / "loom")
        dst_exp = tmp / src_pkg_rel
        dst_exp.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(ROOT / src_pkg_rel, dst_exp)

        main_file = tmp / rel_main
        trace_pat = tmp / "wtrace-{n}.json"
        profile_watch(main_file, tmp, trace_pat)
        traces = sorted(tmp.glob("wtrace-*.json"))
        if len(traces) >= 1:
            summarize_trace(traces[0], "COLD (Watch #1): Module Import & Eval Breakdown")
        if len(traces) >= 2:
            summarize_trace(traces[1], "WATCH EDIT #1 (Price 199.50 -> 209.50)")
        if len(traces) >= 3:
            summarize_trace(traces[2], "WATCH EDIT #2 (Text-Only Description Edit)")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
