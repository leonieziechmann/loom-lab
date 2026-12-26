#!/usr/bin/env python3
"""Profile any invoice-pro variant on Cold compile + Watch 1-item edit with full --timings breakdown."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def analyze_trace(trace_path: Path, title: str):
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
                file_ = str(args.get("file", ""))
                line = args.get("line", "")
                name = str(b_ev.get("name", ""))
                intervals.append((name, file_, line, dur, self_us))
                if stacks[key]:
                    pe, po, pc = stacks[key][-1]
                    stacks[key][-1] = (pe, po, pc + dur)
        elif ph == "X":
            dur = float(ev.get("dur", 0))
            args = ev.get("args", {}) or {}
            intervals.append((str(ev.get("name", "")), str(args.get("file", "")), args.get("line", ""), dur, dur))

    by_span = defaultdict(lambda: [0, 0.0, 0.0])
    by_file = defaultdict(lambda: [0, 0.0, 0.0])
    by_name = defaultdict(lambda: [0, 0.0, 0.0])

    for name, file_, line, dur_us, self_us in intervals:
        sf = file_
        for marker in ("invoice-pro-turbo/", "invoice-pro-v3/", "engines/loom-v3/", "loom/", "experiments/", "letter-pro/"):
            if marker in sf:
                sf = sf[sf.index(marker):]
                break
        if len(sf) > 58:
            sf = "..." + sf[-55:]
        sk = (name, sf, line)
        by_span[sk][0] += 1
        by_span[sk][1] += dur_us / 1000.0
        by_span[sk][2] += self_us / 1000.0

        fk = sf or "<builtin:" + name + ">"
        by_file[fk][0] += 1
        by_file[fk][1] += dur_us / 1000.0
        by_file[fk][2] += self_us / 1000.0

        by_name[name][0] += 1
        by_name[name][1] += dur_us / 1000.0
        by_name[name][2] += self_us / 1000.0

    print(f"\n================ {title} ================")
    print(f"Total trace spans: {len(intervals):,}")

    print("\n--- TOP 15 EVENT NAMES (Self / Total ms) ---")
    for name, (cnt, tot, slf) in sorted(by_name.items(), key=lambda x: -x[1][2])[:15]:
        print(f"  {cnt:7d}x | self={slf:7.2f}ms | tot={tot:7.2f}ms | {name}")

    print("\n--- TOP 25 FILES BY SELF TIME ---")
    for fk, (cnt, tot, slf) in sorted(by_file.items(), key=lambda x: -x[1][2])[:25]:
        print(f"  {cnt:7d}x | self={slf:7.2f}ms | tot={tot:7.2f}ms | {fk}")

    print("\n--- TOP 30 SPANS BY SELF TIME (name @ file:line) ---")
    for (name, sf, line), (cnt, tot, slf) in sorted(by_span.items(), key=lambda x: -x[1][2])[:30]:
        print(f"  {cnt:7d}x | self={slf:7.2f}ms | tot={tot:7.2f}ms | {name} @ {sf}:{line}")

    print("\n--- TOP 20 SPANS BY TOTAL TIME (name @ file:line) ---")
    for (name, sf, line), (cnt, tot, slf) in sorted(by_span.items(), key=lambda x: -x[1][1])[:20]:
        print(f"  {cnt:7d}x | tot={tot:7.2f}ms | self={slf:7.2f}ms | {name} @ {sf}:{line}")


def main():
    rel_main = sys.argv[1] if len(sys.argv) > 1 else "experiments/013-invoice-pro-v3/main_v3.typ"
    src_pkg_rel = sys.argv[2] if len(sys.argv) > 2 else "experiments/013-invoice-pro-v3"

    tmp = Path(tempfile.mkdtemp(prefix="prof_inv_", dir="/dev/shm"))
    try:
        shutil.copytree(ROOT / "engines", tmp / "engines")
        shutil.copy2(ROOT / "tracker.typ", tmp / "tracker.typ")
        shutil.copytree(ROOT / "loom", tmp / "loom")
        dst_exp = tmp / src_pkg_rel
        dst_exp.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(ROOT / src_pkg_rel, dst_exp)

        main_file = tmp / rel_main
        trace_file = tmp / "cold_trace.json"
        out_pdf = tmp / "out.pdf"
        res = subprocess.run(
            ["typst", "compile", "--root", str(tmp), "--ignore-system-fonts",
             "--timings", str(trace_file), str(main_file), str(out_pdf)],
            capture_output=True, text=True,
        )
        if res.returncode != 0:
            print("COMPILE FAILED:\n", res.stderr)
            sys.exit(1)
        analyze_trace(trace_file, f"COLD COMPILE: {rel_main}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
