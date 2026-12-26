#!/usr/bin/env python3
"""Deep hotspot profiler for Typst --timings Chrome trace JSON."""
import json
import sys
from collections import defaultdict
from pathlib import Path


def analyze(trace_path: Path):
    data = json.loads(trace_path.read_text(encoding="utf-8"))
    events = data if isinstance(data, list) else data.get("traceEvents", [])

    # Reconstruct intervals via B/E stack per (pid, tid)
    stacks = defaultdict(list)
    intervals = []
    for idx, ev in enumerate(events):
        ph = ev.get("ph")
        key = (ev.get("pid", 0), ev.get("tid", 0))
        if ph == "B":
            stacks[key].append((ev, idx, 0.0))  # (ev, order, child_us)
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

    by_span = defaultdict(lambda: [0, 0.0, 0.0])  # count, total_ms, self_ms
    by_file = defaultdict(lambda: [0, 0.0, 0.0])
    by_name = defaultdict(lambda: [0, 0.0, 0.0])

    for name, file_, line, dur_us, self_us in intervals:
        # Shorten file path
        sf = file_
        for marker in ("invoice-pro-v3/", "invoice-pro-turbo/", "engines/loom-v3/", "loom/", "experiments/", "letter-pro/"):
            if marker in sf:
                sf = sf[sf.index(marker):]
                break
        if len(sf) > 60:
            sf = "..." + sf[-57:]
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

    print(f"Total trace spans: {len(intervals):,}")
    print("\n=== TOP 20 BY EVENT NAME (Total / Self ms) ===")
    for name, (cnt, tot, slf) in sorted(by_name.items(), key=lambda x: -x[1][2])[:20]:
        print(f"  {cnt:7d}x | self={slf:7.2f}ms | tot={tot:7.2f}ms | {name}")

    print("\n=== TOP 25 FILES BY SELF TIME ===")
    for fk, (cnt, tot, slf) in sorted(by_file.items(), key=lambda x: -x[1][2])[:25]:
        print(f"  {cnt:7d}x | self={slf:7.2f}ms | tot={tot:7.2f}ms | {fk}")

    print("\n=== TOP 30 SPANS BY SELF TIME (name @ file:line) ===")
    for (name, sf, line), (cnt, tot, slf) in sorted(by_span.items(), key=lambda x: -x[1][2])[:30]:
        print(f"  {cnt:7d}x | self={slf:7.2f}ms | tot={tot:7.2f}ms | {name} @ {sf}:{line}")

    print("\n=== TOP 25 SPANS BY TOTAL TIME (name @ file:line) ===")
    for (name, sf, line), (cnt, tot, slf) in sorted(by_span.items(), key=lambda x: -x[1][1])[:25]:
        print(f"  {cnt:7d}x | tot={tot:7.2f}ms | self={slf:7.2f}ms | {name} @ {sf}:{line}")


if __name__ == "__main__":
    analyze(Path(sys.argv[1]))
