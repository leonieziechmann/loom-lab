#!/usr/bin/env python3
# Herkunft: neu in der Bachelorarbeit – Messung: Zugriff auf den Systembereich des Kontexts (Abschnitt 6.3).
"""
Micro-benchmark of the context's system fields (thesis section 6.3, cost rules).

Every variant of suites/context_scoping.typ performs the same number of reads
or writes of a system field in a different way (set-system-fields of Loom,
an in-place insert, a dictionary merge, a flat or tuple context, ...). The
script compiles the suite once per variant with `typst compile --timings` and
takes the duration of the calls of `tracked-bench` (harness.typ, line 3) from
the trace, so that parsing, layout and PDF export are not part of the time.
Per variant: --warmup discarded compiles, then --runs measured compiles; the
script prints mean, minimum and maximum and can write all samples as JSON.

Usage (inside `nix develop`, typst 0.15.0 on PATH; the thesis value was
measured on one core with `taskset -c 3`):
  python3 code/micro-benchmarks/run.py --sizes 1000 --runs 5
  python3 code/micro-benchmarks/run.py --sizes 10,100,1000 --json context.json

The further suites of the development (array and dictionary idioms, tree
traversals, ...) are not used by the thesis; they are in the Git history
(commit d496c8f, micro-benchmarks/).
"""

import argparse
import json
import os
import statistics
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SUITE_FILE = os.path.join(HERE, "suites", "context_scoping.typ")
DEFAULT_SIZES = [10, 50, 100, 500, 1000]
VARIANTS = [
    ("current_set_sys", "set-system-fields(ctx, ..args)"),
    ("direct_inplace_sys", "ctx.sys.insert('relative-id', i)"),
    ("dict_merge_sys", "ctx + (sys: ctx.sys + (k: v))"),
    ("flat_context", "ctx.insert('__sys_rel_id', i)"),
    ("tuple_context", "(user_ctx, (relative-id: i))"),
    ("get_sys_field", "get-system-field(ctx, 'debug')"),
    ("direct_sys_lookup", "ctx.sys.at('debug', default: false)"),
]


def tracked_bench_us(trace_path):
    """Duration of the outermost calls of `tracked-bench` (harness.typ, line 3) in microseconds."""
    with open(trace_path, "r", encoding="utf-8") as f:
        events = json.load(f)
    calls = [e for e in events
             if e.get("name") == "func call"
             and "harness.typ" in ((e.get("args") or {}).get("file") or "")
             and (e.get("args") or {}).get("line") == 3]
    if not calls:
        raise ValueError(f"no call of tracked-bench in {trace_path}")
    depth, start, total = 0, None, 0.0
    for e in calls:
        ts = float(e.get("ts", 0.0))
        if e.get("ph") == "B":
            if depth == 0:
                start = ts
            depth += 1
        elif e.get("ph") == "E":
            depth -= 1
            if depth == 0 and start is not None:
                total += ts - start
                start = None
    return total


def measure_once(typst, variant, size, tmp):
    trace = os.path.join(tmp, "trace.json")
    for f in (trace, os.path.join(tmp, "out.pdf")):
        if os.path.exists(f):
            os.remove(f)
    cmd = [typst, "compile", "--root", HERE, "--ignore-system-fonts", "--timings", trace,
           "--input", f"variant={variant}", "--input", f"size={size}",
           SUITE_FILE, os.path.join(tmp, "out.pdf")]
    proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if proc.returncode != 0:
        raise RuntimeError(f"typst failed for {variant} (size {size}):\n{proc.stderr}")
    return tracked_bench_us(trace)


def main():
    ap = argparse.ArgumentParser(description="Micro-benchmark of the system fields of the Loom context")
    ap.add_argument("--suite", choices=["context_scoping", "all"], default="context_scoping",
                    help="only context_scoping is left; accepted so that the commands of the measurement protocols run")
    ap.add_argument("--sizes", default=None, help="comma-separated numbers of accesses (default 10,50,100,500,1000)")
    ap.add_argument("--runs", type=int, default=5, help="measured compiles per variant (default 5)")
    ap.add_argument("--warmup", type=int, default=1, help="discarded compiles per variant (default 1)")
    ap.add_argument("--typst", default="typst", help="typst binary (default: typst on PATH)")
    ap.add_argument("--json", default=None, help="write all samples as JSON to this file")
    args = ap.parse_args()

    sizes = [int(s) for s in args.sizes.split(",")] if args.sizes else DEFAULT_SIZES
    results = {"suite": "context_scoping", "sizes": sizes, "runs": args.runs, "data": {}}
    with tempfile.TemporaryDirectory() as tmp:
        for size in sizes:
            print(f"\nsize {size} (mean / min / max in ms over {args.runs} runs)")
            results["data"][size] = {}
            for variant, desc in VARIANTS:
                for _ in range(args.warmup):
                    measure_once(args.typst, variant, size, tmp)
                samples = [measure_once(args.typst, variant, size, tmp) for _ in range(args.runs)]
                mean = statistics.mean(samples)
                results["data"][size][variant] = {"description": desc, "raw_us": samples, "mean_us": mean}
                print(f"  {variant:<20} {mean / 1000:9.4f} {min(samples) / 1000:9.4f} {max(samples) / 1000:9.4f}   {desc}")
    if args.json:
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump(results, f, indent=2)
        print(f"\nsamples written to {args.json}")


if __name__ == "__main__":
    main()
