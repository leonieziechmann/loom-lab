#!/usr/bin/env python3
"""Extracts exact Typst --timings phase breakdown (including isolated Kahn `_reorder-siblings` cost)
and merges it into experiments/009-loom-v3-stages/bench_results.json."""

import collections
import json
import mmap
import os
import re
import subprocess
import tempfile
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
REPO_ROOT = EXP_DIR.parent.parent
ENGINE_PATH = EXP_DIR / "loom_v3" / "engine.typ"
DEMOS_DIR = EXP_DIR / "demos"

# Exact regex from scripts/trace_parse_timings.py (handles escaped \" inside file string!)
FUNC_EVENT_RE = re.compile(
    rb'\{"name":"func call","cat":"typst","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\}\}'
)


def find_lines():
    lines = ENGINE_PATH.read_text(encoding="utf-8").splitlines()
    def_markers = {
        "extract": "#let _walk-extract(",
        "flatten": "#let _flatten-trees(",
        "pre": "#let _run-pre(",
        "reorder": "#let _reorder-siblings(",
        "intertwine": "#let _eval-node(",
        "post": "#let _run-post(",
        "draw": "#let _walk-render(",
        "weave": "#let weave(",
    }
    call_markers = {
        "extract": "let root-trees = _walk-extract(",
        "flatten": "let (nodes, roots) = _flatten-trees(",
        "pre": "let pre-data = _run-pre(",
        "reorder_root": "let root-ord = _reorder-siblings(",
        "reorder_child": "let co = _reorder-siblings(",
        "intertwine": "let (rf, rs, rm, rlr, rbk, rerr) = _eval-node(",
        "post": "states = _run-post(",
        "draw": "let rendered = _walk-render(",
    }
    defs = {k: [i + 1 for i, ln in enumerate(lines) if ln.startswith(m)][0] for k, m in def_markers.items()}
    calls = {k: [i + 1 for i, ln in enumerate(lines) if m in ln][0] for k, m in call_markers.items()}
    return defs, calls, lines


def scan_trace_by_line(trace_path):
    """Returns (tot_ms_by_line, calls_by_line) for loom_v3/engine.typ."""
    stacks = collections.defaultdict(list)
    tot_ms = collections.defaultdict(float)
    cnt = collections.Counter()
    with open(trace_path, "rb") as f:
        with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as mm:
            for m in FUNC_EVENT_RE.finditer(mm):
                if b"loom_v3/engine.typ" not in m.group(3):
                    continue
                ln = int(m.group(4))
                ph = m.group(1)
                ts = float(m.group(2))
                if ph == b"B":
                    stacks[ln].append(ts)
                    cnt[ln] += 1
                elif ph == b"E" and stacks[ln]:
                    st = stacks[ln].pop()
                    if not stacks[ln]:
                        tot_ms[ln] += (ts - st) / 1000.0
    return tot_ms, cnt


def trace_phases(typ_file, inputs, defs, calls, src_lines, debug_first=False):
    with tempfile.TemporaryDirectory() as td:
        out_pdf = os.path.join(td, "out.pdf")
        trace = os.path.join(td, "trace.json")
        cmd = ["typst", "compile", "--root", str(REPO_ROOT), "--ignore-system-fonts", "--timings", trace]
        for k, v in inputs.items():
            cmd += ["--input", f"{k}={v}"]
        cmd += [str(typ_file), out_pdf]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            raise RuntimeError(res.stderr)
        tot_ms, cnt = scan_trace_by_line(trace)

    if debug_first:
        print("Top engine.typ trace lines (verifying call-site vs def-line):", flush=True)
        for ln, ms in sorted(tot_ms.items(), key=lambda x: -x[1])[:12]:
            print(f"  L{ln:4d} ({cnt[ln]:5d}x) {ms:7.2f}ms : {src_lines[ln - 1].strip()[:80]}", flush=True)
        print(flush=True)

    # Auto-select call-site lines if they matched, else def lines
    use_calls = tot_ms.get(calls["intertwine"], 0.0) > 0 or tot_ms.get(calls["pre"], 0.0) > 0
    if use_calls:
        ext = tot_ms.get(calls["extract"], 0.0) + tot_ms.get(calls["flatten"], 0.0)
        pre = tot_ms.get(calls["pre"], 0.0)
        reord = tot_ms.get(calls["reorder_root"], 0.0) + tot_ms.get(calls["reorder_child"], 0.0)
        reord_c = cnt.get(calls["reorder_root"], 0) + cnt.get(calls["reorder_child"], 0)
        inter = tot_ms.get(calls["intertwine"], 0.0)
        post = tot_ms.get(calls["post"], 0.0)
        draw = tot_ms.get(calls["draw"], 0.0)
        weave = ext + pre + inter + post + draw
    else:
        ext = tot_ms.get(defs["extract"], 0.0) + tot_ms.get(defs["flatten"], 0.0)
        pre = tot_ms.get(defs["pre"], 0.0)
        reord = tot_ms.get(defs["reorder"], 0.0)
        reord_c = cnt.get(defs["reorder"], 0)
        inter = tot_ms.get(defs["intertwine"], 0.0)
        post = tot_ms.get(defs["post"], 0.0)
        draw = tot_ms.get(defs["draw"], 0.0)
        weave = tot_ms.get(defs["weave"], ext + pre + inter + post + draw)

    return {
        "weave_ms": round(weave, 2),
        "extract_ms": round(ext, 2),
        "pre_ms": round(pre, 2),
        "pre_excl_reorder_ms": round(max(0.0, pre - reord), 2),
        "reorder_ms": round(reord, 2),
        "reorder_calls": reord_c,
        "intertwine_ms": round(inter, 2),
        "post_ms": round(post, 2),
        "draw_ms": round(draw, 2),
    }


def main():
    defs, calls, src_lines = find_lines()
    res_path = EXP_DIR / "bench_results.json"
    data = json.loads(res_path.read_text(encoding="utf-8"))

    proj_file = DEMOS_DIR / "project_reorder.typ"
    inv_file = DEMOS_DIR / "invoice_pro_v3.typ"

    print("=== EXTRACTING EXACT PHASE TIMINGS (incl. isolated Kahn `_reorder-siblings`) ===", flush=True)
    first = True
    for row in data["reorder_sweep"]:
        label = row["scenario"]
        base_inp = row["inputs"]
        for m in ("none", "program", "all"):
            row["modes"][m]["timings"] = trace_phases(
                proj_file, {**base_inp, "reorder": m}, defs, calls, src_lines, debug_first=first
            )
            first = False
        mn = row["modes"]["none"]["timings"]
        mp = row["modes"]["program"]["timings"]
        ma = row["modes"]["all"]["timings"]
        kahn_pct = round(ma["reorder_ms"] / max(ma["weave_ms"], 0.01) * 100, 1)
        print(
            f"  {label:18s} | weave: none={mn['weave_ms']:6.1f}  prog={mp['weave_ms']:6.1f}  all={ma['weave_ms']:6.1f}ms | "
            f"Kahn: none={mn['reorder_ms']:5.2f}  prog={mp['reorder_ms']:5.2f}  all={ma['reorder_ms']:5.2f}ms ({kahn_pct:4.1f}%) | "
            f"Intertwine: {mn['intertwine_ms']:6.1f}->{mp['intertwine_ms']:5.1f}->{ma['intertwine_ms']:5.1f}ms",
            flush=True,
        )

    print("\n=== INVOICE-PRO V3 PHASE TIMINGS ===", flush=True)
    for entry in data["invoice_v3"]:
        b = entry["bundles"]
        for dbg in ("false", "true"):
            entry["modes"][dbg]["timings"] = trace_phases(inv_file, {"bundles": str(b), "debug": dbg}, defs, calls, src_lines)
        tf = entry["modes"]["false"]["timings"]
        tt = entry["modes"]["true"]["timings"]
        print(
            f"  bundles={b:3d} | debug=false: weave={tf['weave_ms']:5.1f}ms "
            f"(ext={tf['extract_ms']:4.1f}, pre={tf['pre_ms']:4.1f}, reord_fp={tf['reorder_ms']:4.2f}, "
            f"inter={tf['intertwine_ms']:5.1f}, post={tf['post_ms']:4.2f}, draw={tf['draw_ms']:4.1f}) | "
            f"debug=true: weave={tt['weave_ms']:5.1f}ms",
            flush=True,
        )

    res_path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"\nUpdated {res_path} with exact phase timings!", flush=True)


if __name__ == "__main__":
    main()
