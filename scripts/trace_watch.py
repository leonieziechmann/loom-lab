#!/usr/bin/env python3
"""X-ray incremental watch profiler for Loom engines (including comemo cache hits).

Runs `typst watch --timings` in an isolated sandbox copy of the repo for a single
engine and test document, executes a sequence of edits (basis -> text -> signal,
plus `end` on test 11), and prints a phase + comemo hit/miss breakdown table.

Usage (inside `nix develop`):
  python3 scripts/trace_watch.py --engine escalating --test 11_local_fixpoint --input mode=local
  python3 scripts/trace_watch.py --engine subscription-poc --test 11_local_fixpoint --input mode=subscribe
  python3 scripts/trace_watch.py --engine state-tree --test 05_invoice_pro --json results/watch-05.json
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
import bench_incremental as inc  # noqa: E402
import trace_analyze_series as sa  # noqa: E402

RX = re.compile(
    rb'\{"name":"((?:[^"\\]|\\.)*)","cat":"[^"]*","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":(?:null|\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\})\}'
)
WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([\d.]+)\s*(ms|s)\b")


def read_hwm_mib(pid: int) -> float | None:
    try:
        for line in Path(f"/proc/{pid}/status").read_text(encoding="utf-8").splitlines():
            if line.startswith("VmHWM:"):
                return round(int(line.split()[1]) / 1024.0, 1)
    except OSError:
        return None
    return None


def breakdown(trace_path: Path) -> dict:
    data = trace_path.read_bytes()
    stack: list[tuple[str, float]] = []
    res = {"total_ms": 0.0, "eval_ms": 0.0, "layout_ms": 0.0, "iters": 0, "pdf_ms": 0.0}
    for m in RX.finditer(data):
        ts = float(m.group(3))
        if m.group(2) == b"B":
            stack.append((m.group(1).decode(), ts))
        else:
            name, t0 = stack.pop()
            depth = len(stack)
            dur_ms = (ts - t0) / 1000.0
            parents = [n for n, _ in stack]
            if depth == 0 and name == "compile once":
                res["total_ms"] += dur_ms
            elif depth == 1 and name == "pdf":
                res["pdf_ms"] += dur_ms
            elif depth == 2 and parents[-1] == "compile":
                if name == "eval":
                    res["eval_ms"] += dur_ms
                elif name.startswith("iter"):
                    res["layout_ms"] += dur_ms
                    res["iters"] += 1

    w = sa.analyze_bytes(data, {})
    for k in (
        "weave_ms",
        "user_ms",
        "overhead_ms",
        "scope_calls",
        "measure_calls",
        "draw_calls",
        "hits",
        "hit_ms",
        "call_ms",
        "events",
    ):
        res[k] = w[k]
    res["eval_other_ms"] = res["eval_ms"] - w["weave_ms"]
    return {k: (round(v, 2) if isinstance(v, float) else v) for k, v in res.items()}


def parse_inputs(raw_inputs: list[str]) -> dict[str, str]:
    parsed: dict[str, str] = {}
    for item in raw_inputs:
        if "=" not in item:
            raise SystemExit(f"Invalid --input '{item}', expected KEY=VALUE")
        k, v = item.split("=", 1)
        parsed[k] = v
    return parsed


def default_edits(test: str) -> list[tuple[str, dict]]:
    edits: list[tuple[str, dict]] = [
        ("basis", {}),
        ("text-1", {"note": 1}),
        ("text-2", {"note": 2}),
        ("signal-1", {"note": 2, "bump": 1}),
        ("signal-2", {"note": 2, "bump": 2}),
    ]
    if test == inc.TEST11:
        edits.append(("end-1", {"note": 2, "bump": 2, "shift": 1, "reach": 1}))
    return edits


def run_watch_session(
    typst: str,
    engine: str,
    test: str,
    inputs: dict[str, str],
    out_dir: Path,
    core: int | None,
    timeout_s: float,
) -> dict:
    engine_dir = ROOT / "engines" / engine
    if not engine_dir.is_dir():
        available = sorted(p.name for p in (ROOT / "engines").iterdir() if p.is_dir())
        raise SystemExit(f"Engine '{engine}' not found. Available: {', '.join(available)}")

    slug = f"{engine}_{test}"
    use_shm = Path("/dev/shm").is_dir()
    stage_dir = (Path("/dev/shm") / f"loom_lab_watch_{os.getpid()}" / slug) if use_shm else (out_dir / slug)
    shutil.rmtree(stage_dir, ignore_errors=True)
    stage_dir.mkdir(parents=True)

    root, entry, side = inc.make_copy(stage_dir, slug, engine, test)
    edits = default_edits(test)
    side.write_text(inc.sidecar(**edits[0][1]), encoding="utf-8")

    cmd: list[str] = []
    if core is not None and shutil.which("taskset"):
        cmd += ["taskset", "-c", str(core)]
    cmd += [
        typst,
        "watch",
        "--root",
        str(root),
        "--ignore-system-fonts",
        "--creation-timestamp",
        inc.TIMESTAMP,
        "--timings",
        str(stage_dir / "t-{n}.json"),
    ]
    for k, v in inputs.items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(stage_dir / "out.pdf")]

    log_path = stage_dir / "watch.log"
    rows = []
    hwm_start = None
    hwm_end = None

    with open(log_path, "w", encoding="utf-8") as lf:
        proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        try:
            def wait_for(n: int) -> float:
                t0 = time.time()
                while time.time() - t0 < timeout_s:
                    if proc.poll() is not None:
                        raise RuntimeError(f"typst watch exited early:\n{log_path.read_text(encoding='utf-8')}")
                    text = log_path.read_text(encoding="utf-8", errors="replace")
                    if re.search(r"^error:", text, re.M):
                        raise RuntimeError(f"typst compile error:\n{text[-3000:]}")
                    matches = WATCH_RX.findall(text)
                    if len(matches) >= n:
                        val, unit = matches[n - 1]
                        return float(val) * (1000.0 if unit == "s" else 1.0)
                    time.sleep(0.05)
                raise TimeoutError(f"Timed out waiting for compile #{n} in {log_path}")

            def wait_trace(trace_file: Path) -> None:
                # Typst writes t-{n}.json (0-indexed) AFTER printing "compiled successfully".
                t0 = time.time()
                last_size = -1
                while time.time() - t0 < timeout_s:
                    size = trace_file.stat().st_size if trace_file.exists() else -1
                    if size > 2 and size == last_size:
                        with open(trace_file, "rb") as tf:
                            tf.seek(-2, os.SEEK_END)
                            tail = tf.read(2)
                        if b"]" in tail:
                            time.sleep(0.15)
                            return
                    last_size = size
                    time.sleep(0.1)
                raise TimeoutError(f"Timed out waiting for trace flush: {trace_file}")

            for idx, (label, state) in enumerate(edits, start=1):
                if idx > 1:
                    side.write_text(inc.sidecar(**state), encoding="utf-8")
                reported_ms = wait_for(idx)
                trace_file = stage_dir / f"t-{idx - 1}.json"
                wait_trace(trace_file)
                if idx == 1:
                    hwm_start = read_hwm_mib(proc.pid)
                hwm_end = read_hwm_mib(proc.pid)
                bd = breakdown(trace_file)
                bd["step"] = label
                bd["reported_ms"] = round(reported_ms, 2)
                rows.append(bd)
                trace_file.unlink(missing_ok=True)
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
            shutil.rmtree(stage_dir, ignore_errors=True)
            if use_shm:
                try:
                    stage_dir.parent.rmdir()
                except OSError:
                    pass

    return {
        "engine": engine,
        "test": test,
        "inputs": inputs,
        "hwm_start_mib": hwm_start,
        "hwm_end_mib": hwm_end,
        "steps": rows,
    }


def print_report(result: dict) -> None:
    inp = " ".join(f"{k}={v}" for k, v in result["inputs"].items()) or "-"
    print(
        f"\nWatch X-Ray | engine={result['engine']} | test={result['test']} | inputs={inp}"
        f" | VmHWM: {result['hwm_start_mib']} -> {result['hwm_end_mib']} MiB"
    )
    print("-" * 118)
    print(
        f"{'Step':<10} {'Watch':>7} {'Total':>7} {'Weave':>7} {'User':>7} {'Ovh':>7} "
        f"{'Lay':>6} {'PDF':>6} | {'Calls S/M/D':<17} | {'comemo Hits S/M/D':<19} | {'Hit ms':>6}"
    )
    print("-" * 118)
    for r in result["steps"]:
        calls = f"{r['scope_calls']}/{r['measure_calls']}/{r['draw_calls']}"
        h = r["hits"]
        hits = f"{h['S']}/{h['M']}/{h['D']}"
        hit_ms = sum(r["hit_ms"].values())
        print(
            f"{r['step']:<10} {r['reported_ms']:7.1f} {r['total_ms']:7.1f} {r['weave_ms']:7.1f} "
            f"{r['user_ms']:7.1f} {r['overhead_ms']:7.1f} {r['layout_ms']:6.1f} {r['pdf_ms']:6.1f} | "
            f"{calls:<17} | {hits:<19} | {hit_ms:6.1f}"
        )
    print("-" * 118)


def main() -> int:
    ap = argparse.ArgumentParser(description="X-ray typst watch profiler with comemo cache hit breakdown.")
    ap.add_argument("--engine", default="escalating", help="Engine folder under engines/ (default: escalating)")
    ap.add_argument("--test", default="11_local_fixpoint", help="Test document folder under tests/")
    ap.add_argument("--input", action="append", default=[], help="Pass Typst --input KEY=VALUE (repeatable)")
    ap.add_argument("--core", type=int, default=3, help="CPU core for taskset (-1 to disable)")
    ap.add_argument("--timeout", type=float, default=300.0, help="Per-compile timeout in seconds")
    ap.add_argument("--out", type=Path, default=ROOT / "results" / "watch-xray")
    ap.add_argument("--json", type=Path, help="Optional path to save JSON report")
    ap.add_argument("--typst", default=shutil.which("typst"))
    args = ap.parse_args()

    if not args.typst:
        raise SystemExit("error: typst not found on PATH (run inside `nix develop`)")

    inputs = parse_inputs(args.input)
    core = None if args.core < 0 else args.core
    result = run_watch_session(args.typst, args.engine, args.test, inputs, args.out, core, args.timeout)
    print_report(result)
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(result, indent=2), encoding="utf-8")
        print(f"Saved JSON report to {args.json}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
