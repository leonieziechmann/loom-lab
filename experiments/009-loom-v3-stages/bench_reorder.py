#!/usr/bin/env python3
"""
Exp 009: Loom v3 4-Stage Prototype Verification & Cost-Benefit Benchmark
  1. Verifies all 4 demos (invoice_pro_v3, exam_v3, ledger_v3, project_reorder)
     + schema parent-constraint negative guard!
  2. Benchmarks Pre-Guided Sibling Reordering (none vs. program vs. all) on
     Test-11-identical DAGs across S, links, link-dir, and measure work,
     separating clean wall-clock medians from exact `--timings` phase splits
     (_walk-extract, _run-pre, _reorder-siblings [Kahn], _eval-node, _run-post, _walk-render).
  3. Benchmarks invoice_pro_v3 across scale (25, 100, 250 bundles) & debug=true/false.
"""

import json
import os
import re
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
REPO_ROOT = EXP_DIR.parent.parent
ENGINE_PATH = EXP_DIR / "loom_v3" / "engine.typ"
DEMOS_DIR = EXP_DIR / "demos"


def run_cmd(cmd):
    res = subprocess.run(cmd, capture_output=True, text=True)
    return res


def typst_query(typ_file, selector, inputs=None):
    cmd = ["typst", "query", "--root", str(REPO_ROOT), "--ignore-system-fonts"]
    for k, v in (inputs or {}).items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(typ_file), selector, "--field", "value", "--one"]
    res = run_cmd(cmd)
    if res.returncode != 0:
        raise RuntimeError(f"typst query failed ({typ_file.name} {selector}):\n{res.stderr}")
    return json.loads(res.stdout)


def find_engine_call_lines():
    """Finds exact 1-based call-site line numbers inside engine.typ for --timings attribution."""
    lines = ENGINE_PATH.read_text(encoding="utf-8").splitlines()
    markers = {
        "extract": "let root-trees = _walk-extract(",
        "flatten": "let (nodes, roots) = _flatten-trees(",
        "pre": "let pre-data = _run-pre(",
        "reorder_root": "let root-ord = _reorder-siblings(",
        "reorder_child": "let co = _reorder-siblings(",
        "intertwine": "let (rf, rs, rm, rlr, rbk, rerr) = _eval-node(",
        "post": "states = _run-post(",
        "draw": "let rendered = _walk-render(",
    }
    found = {}
    for key, needle in markers.items():
        matches = [i + 1 for i, ln in enumerate(lines) if needle in ln]
        if len(matches) != 1:
            raise RuntimeError(f"Expected 1 match for {key} ({needle}), got {matches}")
        found[key] = matches[0]
    return found


FUNC_EVENT_RE = re.compile(
    r'\{"name":"func call","cat":"typst","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    r'"pid":-?\d+,"tid":-?\d+,"args":\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\}\}'
)


def parse_engine_timings(trace_path, call_lines):
    """Sums non-nested durations (ms) for our target call-sites in engine.typ."""
    line_to_bucket = {
        call_lines["extract"]: "extract",
        call_lines["flatten"]: "extract",
        call_lines["pre"]: "pre",
        call_lines["reorder_root"]: "reorder",
        call_lines["reorder_child"]: "reorder",
        call_lines["intertwine"]: "intertwine",
        call_lines["post"]: "post",
        call_lines["draw"]: "draw",
    }
    buckets = {k: 0.0 for k in ("extract", "pre", "reorder", "intertwine", "post", "draw")}
    counts = {k: 0 for k in buckets}
    stacks = {k: [] for k in buckets}

    text = Path(trace_path).read_text(encoding="utf-8")
    for m in FUNC_EVENT_RE.finditer(text):
        file_str = m.group(3)
        if "loom_v3/engine.typ" not in file_str:
            continue
        ln = int(m.group(4))
        bucket = line_to_bucket.get(ln)
        if bucket is None:
            continue
        ph = m.group(1)
        ts = float(m.group(2))
        if ph == "B":
            stacks[bucket].append(ts)
        elif ph == "E" and stacks[bucket]:
            start = stacks[bucket].pop()
            if not stacks[bucket]:  # top-level span for this bucket
                buckets[bucket] += (ts - start) / 1000.0
                counts[bucket] += 1

    # Total weave (excluding layout/pdf): extract + pre + intertwine + post + draw
    # Note: `reorder` is nested INSIDE `pre`, so don't double-count it in weave_sum!
    weave_ms = buckets["extract"] + buckets["pre"] + buckets["intertwine"] + buckets["post"] + buckets["draw"]
    return {
        "weave_ms": round(weave_ms, 3),
        "extract_ms": round(buckets["extract"], 3),
        "pre_ms": round(buckets["pre"], 3),
        "pre_excl_reorder_ms": round(max(0.0, buckets["pre"] - buckets["reorder"]), 3),
        "reorder_ms": round(buckets["reorder"], 3),
        "reorder_calls": counts["reorder"],
        "intertwine_ms": round(buckets["intertwine"], 3),
        "post_ms": round(buckets["post"], 3),
        "draw_ms": round(buckets["draw"], 3),
    }


def measure_compile_clean(typ_file, inputs, runs=3):
    """Measures clean typst compile wall-clock time (no --timings) in ms."""
    times = []
    with tempfile.NamedTemporaryFile(suffix=".pdf", delete=True) as tmp:
        out_pdf = tmp.name
    try:
        cmd = ["typst", "compile", "--root", str(REPO_ROOT), "--ignore-system-fonts"]
        for k, v in inputs.items():
            cmd += ["--input", f"{k}={v}"]
        cmd += [str(typ_file), out_pdf]
        for _ in range(runs):
            t0 = time.perf_counter()
            res = run_cmd(cmd)
            dt = (time.perf_counter() - t0) * 1000.0
            if res.returncode != 0:
                raise RuntimeError(f"typst compile failed: {res.stderr}")
            times.append(dt)
    finally:
        if os.path.exists(out_pdf):
            os.unlink(out_pdf)
    return round(statistics.median(times), 2), [round(t, 2) for t in times]


def measure_with_timings(typ_file, inputs, call_lines):
    with tempfile.TemporaryDirectory() as td:
        out_pdf = os.path.join(td, "out.pdf")
        trace = os.path.join(td, "trace.json")
        cmd = ["typst", "compile", "--root", str(REPO_ROOT), "--ignore-system-fonts", "--timings", trace]
        for k, v in inputs.items():
            cmd += ["--input", f"{k}={v}"]
        cmd += [str(typ_file), out_pdf]
        res = run_cmd(cmd)
        if res.returncode != 0:
            raise RuntimeError(f"typst --timings failed: {res.stderr}")
        return parse_engine_timings(trace, call_lines)


def verify_all_demos():
    print("=== 1. VERIFYING LOOM V3 DEMOS ===")
    report = {}

    # 1a. invoice_pro_v3
    inv_file = DEMOS_DIR / "invoice_pro_v3.typ"
    inv_stats = typst_query(inv_file, "<loom-v3-stats>", {"bundles": "25", "debug": "true"})
    inv_zf = typst_query(inv_file, "<invoice-zugferd>", {"bundles": "25", "debug": "true"})
    inv_dbg = typst_query(inv_file, "<loom-v3-debug>", {"bundles": "25", "debug": "true"})
    assert inv_stats["passes"] == 1, f"Expected 1 pass, got {inv_stats}"
    assert inv_stats["schema-errors"] == [], f"Schema errors: {inv_stats}"
    assert inv_zf["iban"] == "DE89370400440532013000"
    assert inv_zf["due-days"] == 14
    print(f"  [OK] invoice_pro_v3 (25 bundles): {inv_stats['nodes']} nodes, {inv_stats['passes']} pass, "
          f"{inv_stats['measures']} measures, net={inv_zf['net']} gross={inv_zf['gross']}")
    print(f"       debug graph: schemas={inv_dbg['schemas']}, agg={inv_dbg['agg-edges']}, post={inv_dbg['post-edges']}")
    report["invoice_pro_v3"] = {"stats": inv_stats, "zugferd": inv_zf, "debug": inv_dbg}

    # 1b. Negative schema parent-guard check!
    with tempfile.NamedTemporaryFile("w", suffix=".typ", dir=str(DEMOS_DIR), delete=False, encoding="utf-8") as tf:
        bad_path = Path(tf.name)
        tf.write(
            '#import "../loom_v3/lib.typ": schema, motif, weave\n'
            '#let Invoice = schema.schema("invoice")\n'
            '#let Item    = schema.schema("item", parents: ("line-items", "bundle"), net: int)\n'
            '#weave(debug: true, motif(schema: Invoice, motif(schema: Item, measure: (_, _) => ((net: 10),), none)))\n'
        )
    try:
        res = run_cmd(["typst", "compile", "--format", "pdf", "--ignore-system-fonts", "--root", str(REPO_ROOT), str(bad_path), "/dev/null"])
        assert res.returncode != 0 and "requires parent in" in res.stderr, f"Parent guard did not fire: {res.stderr}"
        print("  [OK] schema parent-guard caught invalid `item` directly inside `invoice`!", flush=True)
    finally:
        bad_path.unlink(missing_ok=True)

    # 1c. exam_v3
    ex_file = DEMOS_DIR / "exam_v3.typ"
    ex_stats = typst_query(ex_file, "<loom-v3-stats>")
    ex_res = typst_query(ex_file, "<exam-result>")
    assert ex_stats["passes"] == 1 and ex_res["total"] == 40
    assert [a["pts"] for a in ex_res["aufgaben"]] == [10, 15, 15]
    assert [a["nr"] for a in ex_res["aufgaben"]] == [1, 2, 3]
    print(f"  [OK] exam_v3: {ex_stats['nodes']} nodes, {ex_stats['passes']} pass, total={ex_res['total']} Pkt.", flush=True)
    report["exam_v3"] = {"stats": ex_stats, "result": ex_res}

    # 1d. ledger_v3
    led_file = DEMOS_DIR / "ledger_v3.typ"
    led_stats = typst_query(led_file, "<loom-v3-stats>")
    led_res = typst_query(led_file, "<ledger-result>")
    assert led_stats["passes"] == 1
    assert led_res["end"] == 416.0 and led_res["min"] == -184.0, f"Unexpected ledger result: {led_res}"
    print(f"  [OK] ledger_v3: {led_stats['nodes']} nodes, {led_stats['passes']} pass, end={led_res['end']} EUR, min={led_res['min']} EUR", flush=True)
    report["ledger_v3"] = {"stats": led_stats, "result": led_res}

    # 1e. project_reorder parity across all 3 reorder modes x (back, forward)
    proj_file = DEMOS_DIR / "project_reorder.typ"
    for link_dir in ("back", "forward"):
        for mode in ("none", "program", "all"):
            inp = {"subprojects": "40", "links": "0.3", "link-dir": link_dir, "reorder": mode, "debug": "true"}
            exp = typst_query(proj_file, "<bench-expected>", inp)
            act = typst_query(proj_file, "<bench-actual>", inp)
            st = typst_query(proj_file, "<loom-v3-stats>", inp)
            assert act == exp, f"Parity mismatch for dir={link_dir} mode={mode}!"
            print(f"  [OK] project_reorder (S=40, l=0.3, {link_dir:7s}, reorder={mode:7s}): "
                  f"actual==expected (dur={act['total-duration']}), measures={st['measures']}, "
                  f"prog_rounds={st['rounds-by-kind'].get('program', 1)}, "
                  f"sp_rounds={st['rounds-by-kind'].get('subproject', 0)}", flush=True)
    return report


def run_reorder_sweep(call_lines):
    print("\n=== 2. REORDERING COST-BENEFIT BENCHMARK ===")
    proj_file = DEMOS_DIR / "project_reorder.typ"
    scenarios = [
        # A. Zero program links (fast-path check on program + task reordering check)
        ("S40_l0.0_back",     {"subprojects": "40",  "links": "0.0", "link-dir": "back",    "work": "0"}),
        ("S160_l0.0_back",    {"subprojects": "160", "links": "0.0", "link-dir": "back",    "work": "0"}),
        # B. Scaling sweep with links=0.3 (back & forward)
        ("S20_l0.3_back",     {"subprojects": "20",  "links": "0.3", "link-dir": "back",    "work": "0"}),
        ("S40_l0.3_back",     {"subprojects": "40",  "links": "0.3", "link-dir": "back",    "work": "0"}),
        ("S80_l0.3_back",     {"subprojects": "80",  "links": "0.3", "link-dir": "back",    "work": "0"}),
        ("S160_l0.3_back",    {"subprojects": "160", "links": "0.3", "link-dir": "back",    "work": "0"}),
        ("S40_l0.3_fwd",      {"subprojects": "40",  "links": "0.3", "link-dir": "forward", "work": "0"}),
        ("S80_l0.3_fwd",      {"subprojects": "80",  "links": "0.3", "link-dir": "forward", "work": "0"}),
        ("S160_l0.3_fwd",     {"subprojects": "160", "links": "0.3", "link-dir": "forward", "work": "0"}),
        # C. High link density (longer chains!)
        ("S40_l0.6_fwd",      {"subprojects": "40",  "links": "0.6", "link-dir": "forward", "work": "0"}),
        ("S80_l0.6_fwd",      {"subprojects": "80",  "links": "0.6", "link-dir": "forward", "work": "0"}),
        # D. Realistic heavier measure work
        ("S40_l0.3_fwd_w20",  {"subprojects": "40",  "links": "0.3", "link-dir": "forward", "work": "20"}),
        ("S40_l0.3_fwd_w50",  {"subprojects": "40",  "links": "0.3", "link-dir": "forward", "work": "50"}),
    ]

    results = []
    # Warmup Typst binary once
    measure_compile_clean(proj_file, {"subprojects": "20", "links": "0.3", "reorder": "all"}, runs=1)

    for label, base_inp in scenarios:
        row = {"scenario": label, "inputs": base_inp, "modes": {}}
        # Interleaved clean runs across the 3 modes (3 rounds each -> unbiased medians)
        clean_samples = {m: [] for m in ("none", "program", "all")}
        for _ in range(3):
            for m in ("none", "program", "all"):
                med, _ = measure_compile_clean(proj_file, {**base_inp, "reorder": m}, runs=1)
                clean_samples[m].append(med)

        for m in ("none", "program", "all"):
            inp = {**base_inp, "reorder": m}
            st = typst_query(proj_file, "<loom-v3-stats>", inp)
            tim = measure_with_timings(proj_file, inp, call_lines)
            clean_med = round(statistics.median(clean_samples[m]), 2)
            row["modes"][m] = {
                "clean_ms": clean_med,
                "clean_samples": clean_samples[m],
                "stats": st,
                "timings": tim,
            }

        mn = row["modes"]["none"]
        mp = row["modes"]["program"]
        ma = row["modes"]["all"]
        spd_prog = round(mn["clean_ms"] / mp["clean_ms"], 2) if mp["clean_ms"] > 0 else 0
        spd_all  = round(mn["clean_ms"] / ma["clean_ms"], 2) if ma["clean_ms"] > 0 else 0
        print(
            f"  {label:18s} | nodes={ma['stats']['nodes']:4d} edges={ma['stats']['link-edges']:4d} | "
            f"none={mn['clean_ms']:7.1f}ms ({mn['stats']['measures']:6d}m, p={mn['stats']['rounds-by-kind'].get('program',1)}) | "
            f"prog={mp['clean_ms']:7.1f}ms ({mp['stats']['measures']:6d}m, kahn={mp['timings']['reorder_ms']:5.2f}ms, {spd_prog}x) | "
            f"all={ma['clean_ms']:6.1f}ms ({ma['stats']['measures']:5d}m, kahn={ma['timings']['reorder_ms']:5.2f}ms, {spd_all}x)",
            flush=True,
        )
        results.append(row)
    return results


def run_invoice_bench(call_lines):
    print("\n=== 3. INVOICE-PRO V3 SCALE & DEBUG OVERHEAD ===")
    inv_file = DEMOS_DIR / "invoice_pro_v3.typ"
    results = []
    for bundles in (25, 100, 250):
        entry = {"bundles": bundles, "modes": {}}
        samples = {"false": [], "true": []}
        for _ in range(3):
            for dbg in ("false", "true"):
                t, _ = measure_compile_clean(inv_file, {"bundles": str(bundles), "debug": dbg}, runs=1)
                samples[dbg].append(t)
        for dbg in ("false", "true"):
            inp = {"bundles": str(bundles), "debug": dbg}
            st = typst_query(inv_file, "<loom-v3-stats>", inp)
            tim = measure_with_timings(inv_file, inp, call_lines)
            med = round(statistics.median(samples[dbg]), 2)
            entry["modes"][dbg] = {"clean_ms": med, "samples": samples[dbg], "stats": st, "timings": tim}
        mf = entry["modes"]["false"]
        mt = entry["modes"]["true"]
        dbg_pct = round((mt["clean_ms"] - mf["clean_ms"]) / mf["clean_ms"] * 100, 1) if mf["clean_ms"] > 0 else 0
        print(
            f"  bundles={bundles:3d} ({mf['stats']['nodes']:4d} motifs, 1 pass): "
            f"debug=false {mf['clean_ms']:6.1f}ms (weave={mf['timings']['weave_ms']:5.1f}ms, "
            f"reorder_fp={mf['timings']['reorder_ms']:4.2f}ms, post={mf['timings']['post_ms']:4.2f}ms) | "
            f"debug=true {mt['clean_ms']:6.1f}ms ({dbg_pct:+.1f}%)"
        )
        results.append(entry)
    return results


def main():
    call_lines = find_engine_call_lines()
    print(f"Engine call-site lines: {call_lines}\n")
    verify_rep = verify_all_demos()
    reorder_res = run_reorder_sweep(call_lines)
    invoice_res = run_invoice_bench(call_lines)

    out_path = EXP_DIR / "bench_results.json"
    out_path.write_text(
        json.dumps(
            {
                "engine_call_lines": call_lines,
                "verified_demos": verify_rep,
                "reorder_sweep": reorder_res,
                "invoice_v3": invoice_res,
            },
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )
    print(f"\nSaved full results -> {out_path}")


if __name__ == "__main__":
    main()
