#!/usr/bin/env python3
"""Precision cold-compile profiler for bare-bones engines/comemo-scope.

Discovers every `#let <fn>(` line in engines/comemo-scope/*.typ automatically,
captures Typst 0.15 --timings traces on 06_generator, 07_realistic_generator,
and 11_local_fixpoint (S=40 & S=160), and reports:
  1. End-to-end compile split: Pre-Weave Eval | Weave (P0 / P1 / Inj / P2) | Layout | PDF
  2. Top exclusive (self-time) AND inclusive hotspots + call counts + comemo hit rates
     for every function in engines/comemo-scope/*.typ!
"""

from __future__ import annotations

import mmap
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENG_DIR = ROOT / "engines" / "comemo-scope"

EVENT_RX = re.compile(
    rb'\{"name":"((?:[^"\\]|\\.)*)","cat":"[^"]*","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":(?:null|\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\})\}'
)

RUNNER = """#import "/engines/comemo-scope/setup.typ": construct-loom
#import "/{mod}": render-bench
#let loom = construct-loom(<bench-suite>)
#let tracked-weave(..args) = (loom.weave)(..args)
#render-bench(loom, tracked-weave)
"""

BENCHMARKS = [
    ("06_generator (5k)",      "tests/06_generator/generator.typ",                     {}),
    ("07_realistic (12k)",     "tests/07_realistic_generator/realistic_generator.typ", {}),
    ("11_lf (S=40, l=0.3)",    "tests/11_local_fixpoint/local_fixpoint.typ",           {"subprojects": "40", "links": "0.3"}),
    ("11_lf (S=160, l=0.3)",   "tests/11_local_fixpoint/local_fixpoint.typ",           {"subprojects": "160", "links": "0.3"}),
]


def discover_funcs() -> dict[tuple[bytes, int], str]:
    """Map (encoded_rel_file, line) -> 'file:fn_name'."""
    mapping: dict[tuple[bytes, int], str] = {}
    for path in sorted(ENG_DIR.glob("*.typ")):
        rel = "/" + path.relative_to(ROOT).as_posix()
        key_bytes = b'\\"' + rel.encode() + b'\\"'
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            m = re.match(r"^#let\s+([a-zA-Z0-9_-]+)\s*\(", line)
            if m:
                mapping[(key_bytes, lineno)] = f"{path.stem}:{m.group(1)}"
            else:
                # Also catch closure-returning helpers like `outputs => ...` inside assemblers
                if "=> {" in line and path.stem == "engine":
                    mapping[(key_bytes, lineno)] = f"engine:closure@L{lineno}"
    # tracker.typ
    tr_key = b'\\"/tracker.typ\\"'
    mapping[(tr_key, 1)] = "tracker:eval-scope"
    mapping[(tr_key, 2)] = "tracker:eval-measure"
    mapping[(tr_key, 3)] = "tracker:eval-draw"
    return mapping


def analyze_trace(trace_path: Path, func_map: dict[tuple[bytes, int], str]) -> dict:
    # Stack frames: [name_bytes, start_ts, child_us, fn_label, is_weave, is_fc, n_children, first_child_leaf_fc]
    stack: list[list] = []
    eval_ms = 0.0
    layout_ms = 0.0
    pdf_ms = 0.0
    weave_ms = 0.0
    weave_depth = 0
    weave_start = 0.0

    # Top-level weave phases (non-reentrant outer spans inside weave)
    phase_depth = {"P0": 0, "P1": 0, "P2": 0}
    phase_start = {"P0": 0.0, "P1": 0.0, "P2": 0.0}
    phase_us = {"P0": 0.0, "P1": 0.0, "P2": 0.0}
    phase_calls = {"P0": 0, "P1": 0, "P2": 0}

    # Per-function stats: [calls, hits, incl_us, excl_us]
    # Use recursion depth per fn_label so incl_us isn't double-counted!
    fn_stats: dict[str, list] = {}
    fn_depth: dict[str, int] = {}

    with open(trace_path, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for m in EVENT_RX.finditer(data):
            name = m.group(1)
            ph = m.group(2)
            ts = float(m.group(3))
            if ph == b"B":
                fc = name == b"func call"
                lbl = None
                is_w = False
                if fc and m.group(4) is not None:
                    fbytes = m.group(4)
                    lineno = int(m.group(5))
                    if lineno == 4 and b"prof_runner" in fbytes:
                        is_w = True
                        if weave_depth == 0:
                            weave_start = ts
                        weave_depth += 1
                    else:
                        lbl = func_map.get((fbytes, lineno))
                        if lbl is None and b"engines/comemo-scope/" in fbytes:
                            # Catch anonymous closures inside engine.typ (e.g., wrap / assembler)
                            fname = fbytes.decode("utf-8", errors="replace").strip('\\"').split("/")[-1].replace(".typ", "")
                            lbl = f"{fname}:anon@L{lineno}"
                if lbl is not None:
                    if lbl == "engine:preprocess":
                        if phase_depth["P0"] == 0:
                            phase_start["P0"] = ts
                        phase_depth["P0"] += 1
                        phase_calls["P0"] += 1
                    elif lbl == "engine:eval-root":
                        if phase_depth["P1"] == 0:
                            phase_start["P1"] = ts
                        phase_depth["P1"] += 1
                        phase_calls["P1"] += 1
                    elif lbl == "engine:construct-root":
                        if phase_depth["P2"] == 0:
                            phase_start["P2"] = ts
                        phase_depth["P2"] += 1
                        phase_calls["P2"] += 1
                    fn_depth[lbl] = fn_depth.get(lbl, 0) + 1
                    if lbl not in fn_stats:
                        fn_stats[lbl] = [0, 0, 0.0, 0.0]
                    fn_stats[lbl][0] += 1
                if stack:
                    stack[-1][6] += 1
                stack.append([name, ts, 0.0, lbl, is_w, fc, 0, False])
            else:
                if not stack:
                    continue
                fr = stack.pop()
                dur_us = ts - fr[1]
                depth = len(stack)
                if stack:
                    stack[-1][2] += dur_us
                    if stack[-1][6] == 1:
                        stack[-1][7] = fr[5] and fr[6] == 0
                if fr[4]:
                    weave_depth -= 1
                    if weave_depth == 0:
                        weave_ms += (ts - weave_start) / 1000.0
                lbl = fr[3]
                if lbl is not None:
                    if lbl == "engine:preprocess":
                        phase_depth["P0"] -= 1
                        if phase_depth["P0"] == 0:
                            phase_us["P0"] += ts - phase_start["P0"]
                    elif lbl == "engine:eval-root":
                        phase_depth["P1"] -= 1
                        if phase_depth["P1"] == 0:
                            phase_us["P1"] += ts - phase_start["P1"]
                    elif lbl == "engine:construct-root":
                        phase_depth["P2"] -= 1
                        if phase_depth["P2"] == 0:
                            phase_us["P2"] += ts - phase_start["P2"]
                    st = fn_stats[lbl]
                    fn_depth[lbl] -= 1
                    if fn_depth[lbl] == 0:
                        st[2] += dur_us
                    st[3] += max(0.0, dur_us - fr[2])
                    # Leaf func call (0 children, or 1 leaf child) = comemo hit
                    if fr[6] == 0 or (fr[6] == 1 and fr[7]):
                        st[1] += 1
                if depth <= 2:
                    sname = fr[0]
                    if sname == b"eval":
                        eval_ms += dur_us / 1000.0
                    elif sname.startswith(b"iter ("):
                        layout_ms += dur_us / 1000.0
                    elif sname == b"pdf":
                        pdf_ms += dur_us / 1000.0

    p0 = phase_us["P0"] / 1000.0
    p1 = phase_us["P1"] / 1000.0
    p2 = phase_us["P2"] / 1000.0
    rest_w = max(0.0, weave_ms - p0 - p1 - p2)
    return {
        "eval_ms": eval_ms,
        "pre_weave_ms": max(0.0, eval_ms - weave_ms),
        "weave_ms": weave_ms,
        "P0_ms": p0,
        "P1_ms": p1,
        "P1_passes": phase_calls["P1"],
        "P2_ms": p2,
        "rest_weave_ms": rest_w,
        "layout_ms": layout_ms,
        "pdf_ms": pdf_ms,
        "fn_stats": fn_stats,
    }


def main() -> None:
    func_map = discover_funcs()
    with tempfile.TemporaryDirectory(prefix="loom_prof_") as td:
        td_path = Path(td)
        for label, mod, inputs in BENCHMARKS:
            rfile = ROOT / "results" / "prof_runner.typ"
            rfile.parent.mkdir(exist_ok=True)
            rfile.write_text(RUNNER.format(mod=mod), encoding="utf-8")
            trace = td_path / "t.json"
            pdf = td_path / "o.pdf"
            in_args = []
            for k, v in inputs.items():
                in_args += ["--input", f"{k}={v}"]
            subprocess.run(
                ["taskset", "-c", "2", "typst", "compile", "--root", str(ROOT), "--ignore-system-fonts",
                 "--timings", str(trace), *in_args, str(rfile), str(pdf)],
                check=True, capture_output=True, text=True,
            )
            rfile.unlink(missing_ok=True)
            r = analyze_trace(trace, func_map)
            tot = r["eval_ms"] + r["layout_ms"] + r["pdf_ms"]
            print("=" * 98, flush=True)
            print(f"BENCHMARK: {label}  |  Total (with --timings) = {tot:.1f} ms", flush=True)
            print(
                f"  Pre-Weave Eval: {r['pre_weave_ms']:6.1f} ms ({100*r['pre_weave_ms']/tot:4.1f}%) | "
                f"Weave: {r['weave_ms']:6.1f} ms ({100*r['weave_ms']/tot:4.1f}%) | "
                f"Layout: {r['layout_ms']:6.1f} ms ({100*r['layout_ms']/tot:4.1f}%) | "
                f"PDF: {r['pdf_ms']:5.1f} ms ({100*r['pdf_ms']/tot:4.1f}%)",
                flush=True,
            )
            w = max(0.001, r["weave_ms"])
            print(
                f"  Weave Split   : P0(pre)={r['P0_ms']:6.1f} ms ({100*r['P0_ms']/w:4.1f}%) | "
                f"P1(eval,{r['P1_passes']}p)={r['P1_ms']:6.1f} ms ({100*r['P1_ms']/w:4.1f}%) | "
                f"P2(draw)={r['P2_ms']:6.1f} ms ({100*r['P2_ms']/w:4.1f}%) | "
                f"Inj+Loop={r['rest_weave_ms']:5.1f} ms ({100*r['rest_weave_ms']/w:4.1f}%)",
                flush=True,
            )
            print(f"  {'Function':<30} {'Calls':>7} {'Hits':>7} {'Hit%':>6} {'Self ms':>9} {'Incl ms':>9} {'us/call':>8}", flush=True)
            rows = sorted(r["fn_stats"].items(), key=lambda kv: kv[1][3], reverse=True)
            for fn, (calls, hits, incl_us, excl_us) in rows[:16]:
                hit_pct = 100.0 * hits / calls if calls else 0.0
                us_per = excl_us / calls if calls else 0.0
                print(
                    f"  {fn:<30} {calls:7d} {hits:7d} {hit_pct:5.1f}% {excl_us/1000:8.2f}ms {incl_us/1000:8.2f}ms {us_per:7.1f}us",
                    flush=True,
                )


if __name__ == "__main__":
    main()
