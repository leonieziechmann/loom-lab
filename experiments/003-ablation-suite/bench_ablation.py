#!/usr/bin/env python3
"""Full Ablation Benchmark Suite for Experiment 003.

Tests all 4 features INDIVIDUALLY and COMBINED against `escalating (mode=local)`:
  0_base           : minimal scope bytecode DSL + pure Comemo-First (all flags 0)
  1_+local         : ONLY local-fp=1
  2_+chunk         : ONLY auto-chunk=1 (100% transparent B=8 chunking)
  3_+demand        : ONLY demand-mask=1 (static document demand to injector)
  4_+lazy          : ONLY lazy-agg=1 (lazy closure thunks in injector)
  5_local+chunk    : local-fp=1, auto-chunk=1
  6_loc+chk+dem    : local-fp=1, auto-chunk=1, demand-mask=1
  7_all            : local-fp=1, auto-chunk=1, demand-mask=1, lazy-agg=1

Measures:
  - PDF bit-parity & actual==expected for all 8 configs (S=40, links=0.3)
  - Cold compile (NO --timings, median of 5 runs on core 3) on 4 workloads
  - Watch X-Ray (--timings, P0/P1/P2/Inj/User/Lay/PDF/MCall/VmHWM) on 3 workloads
Saves JSON to `experiments/003-ablation-suite/results.json`.
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import time
from pathlib import Path

EXP3_DIR = Path(__file__).resolve().parent
ROOT = EXP3_DIR.parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import bench_incremental as inc  # noqa: E402
import trace_analyze_series as sa  # noqa: E402
import trace_watch as tw  # noqa: E402

TYPST = shutil.which("typst")
assert TYPST, "typst not found on PATH"

CONFIGS = [
    ("0_base",        {"local-fp": "0", "auto-chunk": "0", "demand-mask": "0", "lazy-agg": "0"}),
    ("1_+local",      {"local-fp": "1", "auto-chunk": "0", "demand-mask": "0", "lazy-agg": "0"}),
    ("2_+chunk",      {"local-fp": "0", "auto-chunk": "1", "demand-mask": "0", "lazy-agg": "0"}),
    ("3_+demand",     {"local-fp": "0", "auto-chunk": "0", "demand-mask": "1", "lazy-agg": "0"}),
    ("4_+lazy",       {"local-fp": "0", "auto-chunk": "0", "demand-mask": "0", "lazy-agg": "1"}),
    ("5_local+chunk", {"local-fp": "1", "auto-chunk": "1", "demand-mask": "0", "lazy-agg": "0"}),
    ("6_loc+chk+dem", {"local-fp": "1", "auto-chunk": "1", "demand-mask": "1", "lazy-agg": "0"}),
    ("7_all",         {"local-fp": "1", "auto-chunk": "1", "demand-mask": "1", "lazy-agg": "1"}),
]


def sidecar_ext(note=0, bump=0, shift=0, reach=1, tail=0) -> str:
    return (
        f"#let note = {note}\n"
        f"#let bump = {bump}\n"
        f"#let shift = {shift}\n"
        f"#let reach = {reach}\n"
        f"#let tail = {tail}\n"
    )


def stage_exp3(stage_dir: Path) -> tuple[Path, Path, Path]:
    root = stage_dir / "repo"
    shutil.rmtree(root, ignore_errors=True)
    root.mkdir(parents=True)
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        skip = ("./results", "./.git", "./.direnv")
        tar.add(ROOT, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
    buf.seek(0)
    with tarfile.open(fileobj=buf) as tar:
        tar.extractall(root, filter="fully_trusted")

    gp = root / "experiments" / "003-ablation-suite" / "local_fixpoint_ablation.typ"
    src = gp.read_text(encoding="utf-8")
    reps = [
        (
            '#import "../../tests/common.typ" as cm\n',
            '#import "../../tests/common.typ" as cm\n#import "bump.typ": bump, note, shift, reach, tail\n',
        ),
        (
            'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))',
            'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, '
            'dur: if i == 0 and l == 0 and j == 0 { dur + bump } '
            'else if i < reach and l == depth { dur + shift } '
            'else if i == k.subprojects - 1 and l == depth { dur + tail } else { dur }, deps: deps))',
        ),
        (
            'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, desc: desc, levels: levels))',
            'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, '
            'desc: if i == 0 { desc + " Hinweis " + str(note) + "." } else { desc }, levels: levels))',
        ),
    ]
    for old, new in reps:
        assert src.count(old) == 1, f"hook mismatch for {old!r}"
        src = src.replace(old, new)
    gp.write_text(src, encoding="utf-8")
    side = gp.parent / "bump.typ"
    side.write_text(sidecar_ext(), encoding="utf-8")
    return root, gp.parent / "runner_exp003.typ", side


def stage_esc(stage_dir: Path) -> tuple[Path, Path, Path]:
    root, entry, side = inc.make_copy(stage_dir, "esc", "escalating", inc.TEST11)
    # Also add `tail` hook to escalating copy for exact parity!
    lf = root / "tests" / "11_local_fixpoint" / "local_fixpoint.typ"
    src = lf.read_text(encoding="utf-8")
    src = src.replace("#import \"bump.typ\": bump, note, shift, reach\n",
                      "#import \"bump.typ\": bump, note, shift, reach, tail\n")
    src = src.replace(
        "else if i < reach and l == depth { dur + shift } else { dur }, deps: deps))",
        "else if i < reach and l == depth { dur + shift } else if i == k.subprojects - 1 and l == depth { dur + tail } else { dur }, deps: deps))",
    )
    lf.write_text(src, encoding="utf-8")
    side.write_text(sidecar_ext(), encoding="utf-8")
    return root, entry, side


def verify_all_parity() -> dict[str, bool]:
    print("=== 0. BIT-IDENTICAL PDF PARITY CHECK (S=40, links=0.3) ===", flush=True)
    stage = Path("/dev/shm") / f"loom_exp003_par_{os.getpid()}"
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    parity = {}
    try:
        ref_pdf = stage / "ref.pdf"
        subprocess.run([
            TYPST, "compile", "--root", str(ROOT), "--ignore-system-fonts",
            "--creation-timestamp", inc.TIMESTAMP,
            "--input", "mode=local", "--input", "subprojects=40", "--input", "links=0.3",
            str(ROOT / "tests" / "11_local_fixpoint" / "main.typ"), str(ref_pdf),
        ], check=True)
        h_ref = hashlib.sha256(ref_pdf.read_bytes()).hexdigest()

        for name, flags in CONFIGS:
            pdf = stage / f"{name}.pdf"
            args = [TYPST, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                    "--creation-timestamp", inc.TIMESTAMP,
                    "--input", "subprojects=40", "--input", "links=0.3"]
            for k, v in flags.items():
                args += ["--input", f"{k}={v}"]
            subprocess.run(args + [str(EXP3_DIR / "runner_exp003.typ"), str(pdf)], check=True)
            h = hashlib.sha256(pdf.read_bytes()).hexdigest()
            ok = (h == h_ref)
            parity[name] = ok
            print(f"  {name:<16} : {'BIT-IDENTICAL PDF' if ok else 'DIFF!'}", flush=True)
            assert ok, f"PDF mismatch on {name}!"
    finally:
        shutil.rmtree(stage, ignore_errors=True)
    return parity


def bench_cold_compile() -> dict:
    print("\n=== 1. COLD COMPILE (NO --timings, wall ms, median of 5 runs, core 3) ===", flush=True)
    base = Path("/dev/shm") / f"loom_exp003_cold_{os.getpid()}"
    shutil.rmtree(base, ignore_errors=True)
    base.mkdir(parents=True)
    results: dict[str, dict[str, float]] = {}
    try:
        esc_root, esc_entry, _ = stage_esc(base / "esc")
        exp_root, exp_entry, _ = stage_exp3(base / "exp")
        out_pdf = base / "out.pdf"

        workloads = [
            ("S40_l0_c0",    {"subprojects": "40",  "links": "0",   "context-entries": "0"}),
            ("S40_l03_c0",   {"subprojects": "40",  "links": "0.3", "context-entries": "0"}),
            ("S40_l03_c500", {"subprojects": "40",  "links": "0.3", "context-entries": "500"}),
            ("S160_l03_c0",  {"subprojects": "160", "links": "0.3", "context-entries": "0"}),
        ]

        def run_med(root: Path, entry: Path, inputs: dict[str, str], runs: int = 5) -> float:
            cmd = ["taskset", "-c", "3", TYPST, "compile", "--root", str(root),
                   "--ignore-system-fonts", "--creation-timestamp", inc.TIMESTAMP]
            for k, v in inputs.items():
                cmd += ["--input", f"{k}={v}"]
            cmd += [str(entry), str(out_pdf)]
            ts = []
            for r in range(runs + 1):
                t0 = time.perf_counter()
                subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
                if r > 0:
                    ts.append((time.perf_counter() - t0) * 1000.0)
            return round(statistics.median(ts), 1)

        for wname, wknobs in workloads:
            results[wname] = {}
            print(f"\n[{wname}]", flush=True)
            ms_esc = run_med(esc_root, esc_entry, wknobs | {"mode": "local"})
            results[wname]["escalating"] = ms_esc
            print(f"  {'escalating':<16} : {ms_esc:7.1f} ms", flush=True)
            for cname, flags in CONFIGS:
                ms = run_med(exp_root, exp_entry, wknobs | flags)
                results[wname][cname] = ms
                delta = ms - results[wname]["0_base"]
                sign = "+" if delta >= 0 else ""
                print(f"  {cname:<16} : {ms:7.1f} ms  (vs base: {sign}{delta:.1f} ms)", flush=True)
    finally:
        shutil.rmtree(base, ignore_errors=True)
    return results


def run_watch_one(which: str, inputs: dict[str, str], edits: list[tuple[str, dict]], core: int = 3) -> list[dict]:
    stage_dir = Path("/dev/shm") / f"loom_exp003_w_{which}_{os.getpid()}"
    shutil.rmtree(stage_dir, ignore_errors=True)
    stage_dir.mkdir(parents=True)
    if which == "escalating":
        root, entry, side = stage_esc(stage_dir)
        eng_file = root / "engines" / "escalating" / "engine.typ"
        eng_pat = rb'"file":"((?:[^"\\]|\\.)*escalating/engine\.typ(?:[^"\\]|\\.)*)"'
        lines = eng_file.read_text(encoding="utf-8").splitlines()
        fl = lambda pat: next(i for i, l in enumerate(lines, 1) if pat in l)
        p0_l = fl("#let preprocess(")
        p1_ls = [fl("#let eval-fresh("), fl("#let eval-full("), fl("#let eval-partial(")]
        p2_l = fl("#let construct(")
    else:
        root, entry, side = stage_exp3(stage_dir)
        eng_file = root / "experiments" / "003-ablation-suite" / "engine.typ"
        eng_pat = rb'"file":"((?:[^"\\]|\\.)*003-ablation-suite/engine\.typ(?:[^"\\]|\\.)*)"'
        lines = eng_file.read_text(encoding="utf-8").splitlines()
        fl = lambda pat: next(i for i, l in enumerate(lines, 1) if pat in l)
        p0_l = fl("#let preprocess(")
        p1_ls = [fl("#let eval-root(")]
        p2_l = fl("#let construct-root(")

    side.write_text(sidecar_ext(**edits[0][1]), encoding="utf-8")
    cmd = [
        "taskset", "-c", str(core), TYPST, "watch", "--root", str(root),
        "--ignore-system-fonts", "--creation-timestamp", inc.TIMESTAMP,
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
                while time.time() - t0 < 240:
                    if proc.poll() is not None:
                        raise RuntimeError(log_path.read_text(encoding="utf-8"))
                    text = log_path.read_text(encoding="utf-8", errors="replace")
                    if re.search(r"^error:", text, re.M):
                        raise RuntimeError(text[-3000:])
                    m = tw.WATCH_RX.findall(text)
                    if len(m) >= n:
                        v, u = m[n - 1]
                        return float(v) * (1000.0 if u == "s" else 1.0)
                    time.sleep(0.05)
                raise TimeoutError(f"timeout compile #{n}")

            def wait_trace(tf: Path) -> None:
                t0 = time.time()
                ls = -1
                while time.time() - t0 < 240:
                    sz = tf.stat().st_size if tf.exists() else -1
                    if sz > 2 and sz == ls:
                        with open(tf, "rb") as f:
                            f.seek(-2, os.SEEK_END)
                            if b"]" in f.read(2):
                                time.sleep(0.15)
                                return
                    ls = sz
                    time.sleep(0.1)
                raise TimeoutError(f"timeout trace {tf}")

            eng_key = None
            for idx, (label, st) in enumerate(edits, 1):
                if idx > 1:
                    side.write_text(sidecar_ext(**st), encoding="utf-8")
                rep = wait_for(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                data = tf.read_bytes()
                if eng_key is None:
                    m = re.search(eng_pat, data)
                    assert m, f"engine file not found for {which}"
                    eng_key = m.group(1)
                pf = {(eng_key, p0_l): "preprocess", (eng_key, p2_l): "construct"}
                for pl in p1_ls:
                    pf[(eng_key, pl)] = "eval"
                bd = tw.breakdown(tf)
                w = sa.analyze_bytes(data, pf)
                pm = {"preprocess": 0.0, "eval": 0.0, "construct": 0.0}
                for p in w["phases"]:
                    pm[p["fn"]] += p["dur_ms"]
                bd["p0_ms"] = round(pm["preprocess"], 1)
                bd["p1_ms"] = round(pm["eval"], 1)
                bd["p2_ms"] = round(pm["construct"], 1)
                bd["inj_ms"] = round(max(0.0, bd["weave_ms"] - sum(pm.values())), 1)
                bd["step"] = label
                bd["reported_ms"] = round(rep, 1)
                bd["hwm_mib"] = tw.read_hwm_mib(proc.pid)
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


def bench_watch_ablation() -> dict:
    print("\n=== 2. INCREMENTAL WATCH X-RAY ABLATION ===", flush=True)
    workloads = [
        (
            "S40_l03_c0",
            {"subprojects": "40", "links": "0.3", "context-entries": "0"},
            [("basis", {}), ("signal-1", {"bump": 1}), ("end-1", {"bump": 1, "shift": 1, "reach": 1}),
             ("tail-1", {"bump": 1, "shift": 1, "reach": 1, "tail": 1})],
        ),
        (
            "S160_l0_c0",
            {"subprojects": "160", "links": "0", "context-entries": "0"},
            [("basis", {}), ("text-1", {"note": 1}), ("signal-1", {"note": 1, "bump": 1})],
        ),
        (
            "S160_l03_c0",
            {"subprojects": "160", "links": "0.3", "context-entries": "0"},
            [("basis", {}), ("signal-1", {"bump": 1}), ("end-1", {"bump": 1, "shift": 1, "reach": 1}),
             ("tail-1", {"bump": 1, "shift": 1, "reach": 1, "tail": 1})],
        ),
    ]
    all_watch: dict = {}
    hdr = f"{'Config':<15} {'Step':<8} {'Watch':>6} {'Weave':>6} | {'P0':>5} {'P1':>6} {'P2':>5} {'Inj':>5} | {'User':>5} {'MCall':>6} | {'MiB':>5}"
    for wname, wknobs, edits in workloads:
        all_watch[wname] = {}
        print(f"\n--- Watch Workload: {wname} ---", flush=True)
        print(hdr, flush=True)
        print("-" * len(hdr), flush=True)
        variants = [("escalating", "escalating", wknobs | {"mode": "local"})] + [
            (cname, "exp3", wknobs | flags) for cname, flags in CONFIGS
        ]
        for vname, which, inp in variants:
            rows = run_watch_one(which, inp, edits)
            all_watch[wname][vname] = rows
            for r in rows:
                print(
                    f"{vname:<15} {r['step']:<8} {r['reported_ms']:6.1f} {r['weave_ms']:6.1f} | "
                    f"{r['p0_ms']:5.1f} {r['p1_ms']:6.1f} {r['p2_ms']:5.1f} {r['inj_ms']:5.1f} | "
                    f"{r['user_ms']:5.1f} {r['measure_calls']:6d} | {r['hwm_mib'] or 0:5.1f}",
                    flush=True,
                )
            print("-" * len(hdr), flush=True)
    return all_watch


def main() -> None:
    parity = verify_all_parity()
    cold = bench_cold_compile()
    watch = bench_watch_ablation()
    out = EXP3_DIR / "results.json"
    out.write_text(json.dumps({"parity": parity, "cold": cold, "watch": watch}, indent=2), encoding="utf-8")
    print(f"\nSaved full ablation results to {out}", flush=True)


if __name__ == "__main__":
    main()
