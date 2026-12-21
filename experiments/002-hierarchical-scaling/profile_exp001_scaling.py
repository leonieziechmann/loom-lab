#!/usr/bin/env python3
"""Profile exp001 scaling along BOTH axes with exact Phase 0 / Phase 1 / Phase 2 / Injector breakdown:
  Axis 1: Fixed change reach (k=1), growing AST size S in [20, 40, 80, 160, 320].
  Axis 2: Fixed AST size (S=80), growing change reach k in [1, 2, 5, 10, 20, 40].
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

EXP2_DIR = Path(__file__).resolve().parent
ROOT = EXP2_DIR.parents[1]
EXP1_DIR = ROOT / "experiments" / "001-comemo-get-put"
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(EXP1_DIR))

import bench_incremental as inc  # noqa: E402
import bench_watch as bw  # noqa: E402
import trace_analyze_series as sa  # noqa: E402
import trace_watch as tw  # noqa: E402

TYPST = shutil.which("typst")
assert TYPST, "typst not found on PATH"


def find_line(path: Path, pattern: str) -> int:
    for idx, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        if pattern in line:
            return idx
    raise RuntimeError(f"Pattern {pattern!r} not found in {path}")


def phase_breakdown(trace_path: Path, phase_funcs: dict) -> dict:
    data = trace_path.read_bytes()
    bd = tw.breakdown(trace_path)
    w = sa.analyze_bytes(data, phase_funcs)
    pm = {"preprocess": 0.0, "eval": 0.0, "construct": 0.0}
    for p in w["phases"]:
        pm[p["fn"]] = pm.get(p["fn"], 0.0) + p["dur_ms"]
    bd["p0_ms"] = round(pm["preprocess"], 2)
    bd["p1_ms"] = round(pm["eval"], 2)
    bd["p2_ms"] = round(pm["construct"], 2)
    bd["other_weave_ms"] = round(max(0.0, bd["weave_ms"] - pm["preprocess"] - pm["eval"] - pm["construct"]), 2)
    return bd


def run_edits(inputs: dict[str, str], edits: list[tuple[str, dict]], core: int = 3) -> list[dict]:
    stage_dir = Path("/dev/shm") / f"loom_exp002_prof_{os.getpid()}"
    shutil.rmtree(stage_dir, ignore_errors=True)
    stage_dir.mkdir(parents=True)
    root, entry, side = bw.stage_exp(stage_dir)

    eng_file = root / "experiments" / "001-comemo-get-put" / "engine.typ"
    p0_line = find_line(eng_file, "#let preprocess(")
    p1_line = find_line(eng_file, "#let eval-root(")
    p2_line = find_line(eng_file, "#let construct-root(")
    # Trace encodes file path inside JSON string with quotes: \"/...\"
    eng_rel = b'\\"' + str(eng_file).encode() + b'\\"'
    phase_funcs = {
        (eng_rel, p0_line): "preprocess",
        (eng_rel, p1_line): "eval",
        (eng_rel, p2_line): "construct",
    }

    side.write_text(inc.sidecar(**edits[0][1]), encoding="utf-8")
    cmd = [
        "taskset", "-c", str(core), TYPST, "watch",
        "--root", str(root), "--ignore-system-fonts", "--creation-timestamp", inc.TIMESTAMP,
        "--timings", str(stage_dir / "t-{n}.json"),
    ]
    for k, v in inputs.items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(stage_dir / "out.pdf")]

    log_path = stage_dir / "watch.log"
    rows = []
    with open(log_path, "w", encoding="utf-8") as lf:
        proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        try:
            def wait_for(n: int) -> float:
                t0 = time.time()
                while time.time() - t0 < 240.0:
                    if proc.poll() is not None:
                        raise RuntimeError(log_path.read_text(encoding="utf-8"))
                    text = log_path.read_text(encoding="utf-8", errors="replace")
                    if re.search(r"^error:", text, re.M):
                        raise RuntimeError(text[-3000:])
                    matches = tw.WATCH_RX.findall(text)
                    if len(matches) >= n:
                        val, unit = matches[n - 1]
                        return float(val) * (1000.0 if unit == "s" else 1.0)
                    time.sleep(0.05)
                raise TimeoutError(f"timeout compile #{n}")

            def wait_trace(tf: Path) -> None:
                t0 = time.time()
                last_size = -1
                while time.time() - t0 < 240.0:
                    size = tf.stat().st_size if tf.exists() else -1
                    if size > 2 and size == last_size:
                        with open(tf, "rb") as f:
                            f.seek(-2, os.SEEK_END)
                            if b"]" in f.read(2):
                                time.sleep(0.15)
                                return
                    last_size = size
                    time.sleep(0.1)
                raise TimeoutError(f"timeout trace {tf}")

            for idx, (label, state) in enumerate(edits, start=1):
                if idx > 1:
                    side.write_text(inc.sidecar(**state), encoding="utf-8")
                reported = wait_for(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                bd = phase_breakdown(tf, phase_funcs)
                bd["step"] = label
                bd["reported_ms"] = round(reported, 1)
                rows.append(bd)
                tf.unlink(missing_ok=True)
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
            shutil.rmtree(stage_dir, ignore_errors=True)
    return rows


def main() -> None:
    print("=== AXIS 1: Fixed reach k=1 (links=0), growing AST size S (20 -> 320 subprojects) ===")
    print(f"{'S':>4} {'Step':<9} {'Watch':>7} {'Weave':>7} | {'P0_pre':>7} {'P1_ev':>7} {'P2_con':>7} {'Inj/Ot':>7} | {'User':>6} {'Lay':>6} {'PDF':>6} | {'M-Calls':>7}")
    print("-" * 108)
    edits_k1 = [
        ("basis", {}),
        ("text-1", {"note": 1}),
        ("signal-1", {"note": 1, "bump": 1}),
        ("end-1", {"note": 1, "bump": 1, "shift": 1, "reach": 1}),
    ]
    for s in (20, 40, 80, 160, 320):
        rows = run_edits({"subprojects": str(s), "links": "0", "put-mode": "decl"}, edits_k1)
        for r in rows:
            if r["step"] in ("basis", "text-1", "signal-1"):
                print(
                    f"{s:4d} {r['step']:<9} {r['reported_ms']:7.1f} {r['weave_ms']:7.1f} | "
                    f"{r['p0_ms']:7.1f} {r['p1_ms']:7.1f} {r['p2_ms']:7.1f} {r['other_weave_ms']:7.1f} | "
                    f"{r['user_ms']:6.1f} {r['layout_ms']:6.1f} {r['pdf_ms']:6.1f} | {r['measure_calls']:7d}"
                )
        print("-" * 108)

    print("\n=== AXIS 2: Fixed AST size S=80 (links=0), growing reach k in [1, 2, 5, 10, 20, 40] ===")
    print(f"{'k':>4} {'Watch':>7} {'Weave':>7} | {'P0_pre':>7} {'P1_ev':>7} {'P2_con':>7} {'Inj/Ot':>7} | {'User':>6} {'Lay':>6} {'PDF':>6} | {'M-Calls':>7}")
    print("-" * 100)
    edits_reach = [("basis", {})]
    for idx, k in enumerate((1, 2, 5, 10, 20, 40), start=1):
        # Reset shift=0 between steps? Better: bump shift cumulatively so every step changes exactly k subprojects!
        # Wait: changing shift from 0->1 on reach=k touches k subprojects; next step shift=2 on reach=k2 touches k2!
        # Actually to change EXACTLY k from previous state: alternate back to baseline (shift=0) before each k!
        edits_reach.append((f"reset-{k}", {"shift": 0, "reach": 1}))
        edits_reach.append((f"reach-{k}", {"shift": idx, "reach": k}))
    rows = run_edits({"subprojects": "80", "links": "0", "put-mode": "decl"}, edits_reach)
    for r in rows:
        if r["step"].startswith("reach-"):
            k = int(r["step"].split("-")[1])
            print(
                f"{k:4d} {r['reported_ms']:7.1f} {r['weave_ms']:7.1f} | "
                f"{r['p0_ms']:7.1f} {r['p1_ms']:7.1f} {r['p2_ms']:7.1f} {r['other_weave_ms']:7.1f} | "
                f"{r['user_ms']:6.1f} {r['layout_ms']:6.1f} {r['pdf_ms']:6.1f} | {r['measure_calls']:7d}"
            )


if __name__ == "__main__":
    main()
