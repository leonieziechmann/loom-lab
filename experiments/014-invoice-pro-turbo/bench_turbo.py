#!/usr/bin/env python3
"""Comprehensive symmetric /dev/shm benchmark:
v0.1.1 vs v1 vs v2 vs v3 vs turbo-table vs turbo-chunked vs turbo-max
- Financial Parity check (exact net & gross match vs v3!)
- Clean Cold Compile (Median of 5 runs, NO --timings) + 1 --timings breakdown (eval, layout, layout_iters)
- Live `typst watch` (NO --timings for true speed + VmHWM Peak RAM): Price Edit + Text-Only Edit
- Scaling Stress Test: 25 Sprints vs 100 Sprints vs 250 Sprints (v3 vs turbo-table vs turbo-chunked vs turbo-max)
"""
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXP_DIR = Path(__file__).resolve().parent
OUT_DIR = EXP_DIR / "out"
OUT_DIR.mkdir(exist_ok=True)


def run_cmd(cmd, cwd=None):
    res = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Command failed: {' '.join(cmd)}\nSTDERR:\n{res.stderr}")
    return res.stdout


def parse_trace_summary(trace_path: Path):
    data = json.loads(trace_path.read_text(encoding="utf-8"))
    events = data if isinstance(data, list) else data.get("traceEvents", [])
    eval_ms = 0.0
    layout_ms = 0.0
    layout_iters = 0
    parse_files = 0
    export_ms = 0.0
    stack = {}
    for ev in events:
        ph = ev.get("ph")
        key = (ev.get("pid", 0), ev.get("tid", 0))
        if ph == "B":
            stack.setdefault(key, []).append(ev)
        elif ph == "E" and stack.get(key):
            b = stack[key].pop()
            dur_ms = (float(ev.get("ts", 0)) - float(b.get("ts", 0))) / 1000.0
            name = b.get("name", "")
            if name == "eval" and len(stack[key]) <= 2 and str((b.get("args") or {}).get("file", "")).endswith(".typ"):
                # Top-level main eval is the largest eval span
                eval_ms = max(eval_ms, dur_ms)
            elif name == "layout document":
                layout_ms += dur_ms
                layout_iters += 1
            elif name == "parse":
                parse_files += 1
            elif name in ("convert document", "finish export"):
                export_ms += dur_ms
    return {
        "eval_ms": round(eval_ms, 2),
        "layout_ms": round(layout_ms, 2),
        "layout_iters": layout_iters,
        "parse_files": parse_files,
        "export_ms": round(export_ms, 2),
    }


def bench_cold(root_dir: Path, main_file: Path, extra_inputs=None, runs=5):
    extra = []
    if extra_inputs:
        for k, v in extra_inputs.items():
            extra += ["--input", f"{k}={v}"]
    out_pdf = root_dir / "cold_out.pdf"
    # Warm OS page cache once
    run_cmd(["typst", "compile", "--root", str(root_dir), "--ignore-system-fonts", *extra, str(main_file), str(out_pdf)])
    times = []
    for _ in range(runs):
        t0 = time.perf_counter()
        run_cmd(["typst", "compile", "--root", str(root_dir), "--ignore-system-fonts", *extra, str(main_file), str(out_pdf)])
        times.append((time.perf_counter() - t0) * 1000.0)
    # One --timings breakdown
    tr = root_dir / "cold_trace.json"
    run_cmd(["typst", "compile", "--root", str(root_dir), "--ignore-system-fonts", "--timings", str(tr), *extra, str(main_file), str(out_pdf)])
    info = parse_trace_summary(tr)
    info["clean_ms"] = round(statistics.median(times), 2)
    info["runs_ms"] = [round(t, 1) for t in times]
    return info


def read_vmhwm_mib(pid: int) -> float:
    try:
        txt = Path(f"/proc/{pid}/status").read_text(encoding="utf-8")
        m = re.search(r"VmHWM:\s+(\d+)\s+kB", txt)
        if m:
            return round(int(m.group(1)) / 1024.0, 1)
    except Exception:
        pass
    return 0.0


def parse_watch_ms(line: str) -> float:
    m = re.search(r"in\s+([\d.]+)\s*(ms|s|µs|us)", line)
    if not m:
        return 0.0
    val = float(m.group(1))
    unit = m.group(2)
    if unit == "s":
        return val * 1000.0
    if unit in ("µs", "us"):
        return val / 1000.0
    return val


def bench_watch(root_dir: Path, main_file: Path, extra_inputs=None):
    """Run live `typst watch` WITHOUT --timings (true wall-clock!) for:
    basis, Price Edit (199.50 -> 209.50 -> 219.50 -> 229.50 median 3), Text Edit (median 3)."""
    extra = []
    if extra_inputs:
        for k, v in extra_inputs.items():
            extra += ["--input", f"{k}={v}"]
    out_pdf = root_dir / "watch_out.pdf"
    orig_src = main_file.read_text(encoding="utf-8")
    cmd = ["typst", "watch", "--root", str(root_dir), "--ignore-system-fonts", *extra, str(main_file), str(out_pdf)]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def wait_compile(timeout=30.0):
        t0 = time.time()
        while time.time() - t0 < timeout:
            line = proc.stdout.readline()
            if not line:
                raise RuntimeError("typst watch exited unexpectedly")
            if "compiled" in line:
                return parse_watch_ms(line)
        raise RuntimeError("typst watch timed out")

    try:
        basis_ms = wait_compile()
        time.sleep(0.2)

        # 3 Price Edits
        price_vals = ["209.50", "219.50", "229.50"]
        cur = orig_src
        prev_p = "199.50"
        price_times = []
        for pv in price_vals:
            cur = cur.replace(prev_p, pv, 1)
            prev_p = pv
            main_file.write_text(cur, encoding="utf-8")
            price_times.append(wait_compile())
            time.sleep(0.12)

        # 3 Text-Only Edits (description of Email Infrastructure Setup)
        text_vals = [
            "Included standard service as per SLA framework contract",
            "Included premium service as per SLA framework contract",
            "Included core service as per SLA framework contract",
        ]
        prev_t = "Included baseline service as per SLA framework contract"
        text_times = []
        for tv in text_vals:
            cur = cur.replace(prev_t, tv, 1)
            prev_t = tv
            main_file.write_text(cur, encoding="utf-8")
            text_times.append(wait_compile())
            time.sleep(0.12)

        hwm = read_vmhwm_mib(proc.pid)
        return {
            "basis_ms": round(basis_ms, 2),
            "price_ms": round(statistics.median(price_times), 2),
            "price_runs": [round(x, 2) for x in price_times],
            "text_ms": round(statistics.median(text_times), 2),
            "text_runs": [round(x, 2) for x in text_times],
            "hwm_mib": hwm,
        }
    finally:
        main_file.write_text(orig_src, encoding="utf-8")
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()


def stage_workspace():
    tmp = Path(tempfile.mkdtemp(prefix="bench_turbo_", dir="/dev/shm"))
    shutil.copytree(ROOT / "engines", tmp / "engines")
    shutil.copy2(ROOT / "tracker.typ", tmp / "tracker.typ")
    shutil.copytree(ROOT / "loom", tmp / "loom")
    shutil.copytree(ROOT / "pipeline", tmp / "pipeline")
    shutil.copy2(ROOT / "active_engine.typ", tmp / "active_engine.typ")
    # Stage legacy tests/05_invoice_pro
    (tmp / "tests").mkdir(exist_ok=True)
    shutil.copytree(ROOT / "tests/05_invoice_pro", tmp / "tests/05_invoice_pro")
    # Stage Exp 013 (v3)
    (tmp / "experiments").mkdir(exist_ok=True)
    shutil.copytree(ROOT / "experiments/013-invoice-pro-v3", tmp / "experiments/013-invoice-pro-v3")
    # Stage Exp 014 (turbo)
    shutil.copytree(ROOT / "experiments/014-invoice-pro-turbo", tmp / "experiments/014-invoice-pro-turbo")
    return tmp


def set_active_engine(tmp: Path, engine_setup: str):
    """Switch active_engine.typ lines 1-2 in isolated /dev/shm copy (NEVER touches repo!)."""
    ae = tmp / "active_engine.typ"
    txt = ae.read_text(encoding="utf-8")
    new_txt = re.sub(r'#import\s+"engines/[^"]+"', f'#import "{engine_setup}"', txt)
    ae.write_text(new_txt, encoding="utf-8")


def main():
    tmp = stage_workspace()
    results = {"parity": {}, "sprints_25": {}, "scaling": {}}

    try:
        # 1. Exact Financial Parity check (v3 vs turbo-table vs turbo-chunked vs turbo-max)
        print("=== 1. FINANCIAL PARITY CHECK (25 Sprints: exact Net & Gross vs invoice-pro-v3) ===")
        # Add quick totals probe to a temp copy of main_v3.typ
        v3_probe = tmp / "experiments/013-invoice-pro-v3/probe_v3_totals.typ"
        v3_probe.write_text(
            '#import "invoice-pro-v3/lib.typ": *\n'
            '#let src = read("main_v3.typ")\n',
            encoding="utf-8",
        )
        # Query v3 total directly from rendered PDF text or quick wrapper
        # Actually query turbo-table, turbo-chunked, turbo-max totals AND compute exact expected total in Python:
        # 25 sprints * ((8*120 + 24*95 + 6*110) * 0.95) = 25 * (3900 * 0.95) = 25 * 3705.00 = 92625.00 (19%)
        # + Literature 199.50 (7%) + Cloud 5400.00 (19%) + Domain 119.00 gross -> 100.00 net (19%) + Email 0.00 (0%)
        # Global mods: -250.00 + 150.00 = -100.00 (allocated proportionally across 19% & 7%)
        # Net = 92625 + 199.50 + 5400 + 100 - 100 = 98224.50
        # Let's also query `v3` via `root` metadata by patching our tmp copy of `v3/components/root.typ`!
        v3_root = tmp / "experiments/013-invoice-pro-v3/invoice-pro-v3/components/root.typ"
        v3_root_txt = v3_root.read_text(encoding="utf-8")
        v3_root.write_text(
            v3_root_txt.replace(
                "(ctx.theme.document)(draw-ctx, body)",
                '[#metadata((net: str(pub.total.net), gross: str(pub.total.gross)))<v3-totals>]\n    (ctx.theme.document)(draw-ctx, body)',
                1,
            ),
            encoding="utf-8",
        )
        v3_tot = json.loads(run_cmd([
            "typst", "query", "--root", str(tmp), "--ignore-system-fonts",
            str(tmp / "experiments/013-invoice-pro-v3/main_v3.typ"), "<v3-totals>",
        ]))[0]["value"]
        # Restore v3_root cleanly before benchmarking!
        v3_root.write_text(v3_root_txt, encoding="utf-8")
        results["parity"]["v3"] = v3_tot
        print(f"  v3 (ground truth) : net={v3_tot['net']} EUR | gross={v3_tot['gross']} EUR")

        for name, rel in [
            ("turbo-table", "experiments/014-invoice-pro-turbo/main_table.typ"),
            ("turbo-chunked", "experiments/014-invoice-pro-turbo/main_chunked.typ"),
            ("turbo-max", "experiments/014-invoice-pro-turbo/main_max.typ"),
        ]:
            t = json.loads(run_cmd([
                "typst", "query", "--root", str(tmp), "--ignore-system-fonts",
                "--input", "check_totals=true", str(tmp / rel), "<turbo-totals>",
            ]))[0]["value"]
            ok = (t == v3_tot)
            results["parity"][name] = {**t, "exact_match": ok}
            print(f"  {name:17s} : net={t['net']} EUR | gross={t['gross']} EUR | EXACT_MATCH={ok}")
            assert ok, f"Financial mismatch on {name}: {t} != {v3_tot}"

        # 2. Save fresh Pass-3 showcase PDFs to repo out/
        for name, rel in [
            ("turbo_table.pdf", "experiments/014-invoice-pro-turbo/main_table.typ"),
            ("turbo_chunked.pdf", "experiments/014-invoice-pro-turbo/main_chunked.typ"),
            ("turbo_max.pdf", "experiments/014-invoice-pro-turbo/main_max.typ"),
        ]:
            run_cmd([
                "typst", "compile", "--root", str(tmp), "--ignore-system-fonts",
                str(tmp / rel), str(OUT_DIR / name),
            ])

        # 3. 7-Way Head-to-Head on Standard `05_invoice_pro` (25 Sprints)
        print("\n=== 2. 7-WAY HEAD-TO-HEAD (`05_invoice_pro`, 25 Sprints, symmetric /dev/shm) ===")
        candidates = [
            ("v0.1.1", "engines/current-release/setup.typ", "tests/05_invoice_pro/main.typ", None),
            ("v1", "engines/escalating/setup.typ", "tests/05_invoice_pro/main.typ", None),
            ("v2", "engines/comemo-scope/setup.typ", "tests/05_invoice_pro/main.typ", None),
            ("v3", None, "experiments/013-invoice-pro-v3/main_v3.typ", None),
            ("turbo-table", None, "experiments/014-invoice-pro-turbo/main_table.typ", None),
            ("turbo-chunked", None, "experiments/014-invoice-pro-turbo/main_chunked.typ", None),
            ("turbo-max", None, "experiments/014-invoice-pro-turbo/main_max.typ", None),
        ]
        for label, eng, rel, extra in candidates:
            if eng:
                set_active_engine(tmp, eng)
            mf = tmp / rel
            cold = bench_cold(tmp, mf, extra_inputs=extra, runs=5)
            watch = bench_watch(tmp, mf, extra_inputs=extra)
            results["sprints_25"][label] = {"cold": cold, "watch": watch}
            print(
                f"  {label:14s} | Cold={cold['clean_ms']:6.1f}ms (eval={cold['eval_ms']:5.1f}, lay={cold['layout_ms']:4.1f} [{cold['layout_iters']}x], files={cold['parse_files']:2d})"
                f" | Watch: price={watch['price_ms']:5.1f}ms, text={watch['text_ms']:5.1f}ms, HWM={watch['hwm_mib']:5.1f}MiB"
            )

        # 4. Scaling Stress Test (100 Sprints & 250 Sprints: v3 vs turbo-table vs turbo-chunked vs turbo-max)
        print("\n=== 3. SCALING STRESS TEST (100 Sprints ~410 Motifs & 250 Sprints ~1,010 Motifs) ===")
        # Make parameterized copy of main_v3.typ in /dev/shm
        v3_main = tmp / "experiments/013-invoice-pro-v3/main_v3.typ"
        v3_scale = tmp / "experiments/013-invoice-pro-v3/main_v3_scale.typ"
        v3_scale.write_text(
            v3_main.read_text(encoding="utf-8").replace(
                "range(25)",
                'range(int(sys.inputs.at("sprints", default: "25")))',
                1,
            ),
            encoding="utf-8",
        )
        scale_cands = [
            ("v3", "experiments/013-invoice-pro-v3/main_v3_scale.typ"),
            ("turbo-table", "experiments/014-invoice-pro-turbo/main_table.typ"),
            ("turbo-chunked", "experiments/014-invoice-pro-turbo/main_chunked.typ"),
            ("turbo-max", "experiments/014-invoice-pro-turbo/main_max.typ"),
        ]
        for sprints in (100, 250):
            print(f"\n  --- Sprints = {sprints} (~{sprints * 4 + 10} Motifs) ---")
            results["scaling"][str(sprints)] = {}
            for label, rel in scale_cands:
                mf = tmp / rel
                extra = {"sprints": str(sprints)}
                cold = bench_cold(tmp, mf, extra_inputs=extra, runs=3)
                watch = bench_watch(tmp, mf, extra_inputs=extra)
                results["scaling"][str(sprints)][label] = {"cold": cold, "watch": watch}
                print(
                    f"  {label:14s} | Cold={cold['clean_ms']:7.1f}ms (eval={cold['eval_ms']:6.1f}, lay={cold['layout_ms']:6.1f} [{cold['layout_iters']}x])"
                    f" | Watch: price={watch['price_ms']:6.1f}ms, text={watch['text_ms']:6.1f}ms, HWM={watch['hwm_mib']:5.1f}MiB"
                )

        out_json = EXP_DIR / "bench_results.json"
        out_json.write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
        print(f"\nSaved -> {out_json}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
