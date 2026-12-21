#!/usr/bin/env python3
"""Benchmark hierarchical scaling (Experiment 002):
1. Correctness + BIT-IDENTICAL PDF parity vs escalating (S=40, links=0 and links=0.3, comemo & pruned).
2. Axis 1 (AST size scaling at fixed k=1, links=0): S in [20, 40, 80, 160, 320] for hier-comemo & hier-pruned.
3. Axis 1b (Cross-links scaling at fixed k=1, links=0.3): S in [40, 160, 320] for flat (exp001), hier-comemo, hier-pruned.
4. Axis 2 (Change reach scaling at fixed S=160, links=0): k in [1, 2, 5, 10, 20, 40, 80] for hier-comemo & hier-pruned.
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import time
from pathlib import Path

EXP2_DIR = Path(__file__).resolve().parent
ROOT = EXP2_DIR.parents[1]
EXP1_DIR = ROOT / "experiments" / "001-comemo-get-put"
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(EXP1_DIR))

import bench_incremental as inc  # noqa: E402
import bench_watch as bw1  # noqa: E402
import trace_analyze_series as sa  # noqa: E402
import trace_watch as tw  # noqa: E402

TYPST = shutil.which("typst")
assert TYPST, "typst not found on PATH"


def stage_exp2(stage_dir: Path) -> tuple[Path, Path, Path]:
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

    gp = root / "experiments" / "002-hierarchical-scaling" / "local_fixpoint_hier.typ"
    src = gp.read_text(encoding="utf-8")
    reps = [
        (
            '#import "../../tests/common.typ" as cm\n',
            '#import "../../tests/common.typ" as cm\n#import "bump.typ": bump, note, shift, reach\n',
        ),
        (
            'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))',
            'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, '
            'dur: if i == 0 and l == 0 and j == 0 { dur + bump } '
            'else if i < reach and l == depth { dur + shift } else { dur }, deps: deps))',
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
    side.write_text(inc.sidecar(), encoding="utf-8")
    return root, gp.parent / "runner_exp002.typ", side


def verify_parity(inputs: dict[str, str]) -> None:
    stage = Path("/dev/shm") / f"loom_exp002_par_{os.getpid()}"
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    try:
        exp_pdf = stage / "exp.pdf"
        args = [TYPST, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                "--creation-timestamp", inc.TIMESTAMP]
        for k, v in inputs.items():
            args += ["--input", f"{k}={v}"]
        subprocess.run(args + [str(EXP2_DIR / "runner_exp002.typ"), str(exp_pdf)], check=True)

        qargs = [TYPST, "eval", "--root", str(ROOT), "--ignore-system-fonts", "--format", "json"]
        for k, v in inputs.items():
            qargs += ["--input", f"{k}={v}"]
        q_act = json.loads(subprocess.check_output(
            qargs + ["query(<bench-actual>).first().value", "--in", str(EXP2_DIR / "runner_exp002.typ")]
        ))
        q_exp = json.loads(subprocess.check_output(
            qargs + ["query(<bench-expected>).first().value", "--in", str(EXP2_DIR / "runner_exp002.typ")]
        ))
        assert q_act["duration"] == q_exp["duration"], f"dur mismatch: {q_act['duration']} != {q_exp['duration']}"
        assert q_act["subprojects"] == q_exp["subprojects"], "subprojects mismatch!"

        ref_pdf = stage / "ref.pdf"
        rargs = [TYPST, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                 "--creation-timestamp", inc.TIMESTAMP, "--input", "mode=local"]
        for k, v in inputs.items():
            if k not in ("strategy", "fanout"):
                rargs += ["--input", f"{k}={v}"]
        subprocess.run(rargs + [str(ROOT / "tests" / "11_local_fixpoint" / "main.typ"), str(ref_pdf)], check=True)

        h1 = hashlib.sha256(exp_pdf.read_bytes()).hexdigest()
        h2 = hashlib.sha256(ref_pdf.read_bytes()).hexdigest()
        st = "BIT-IDENTICAL PDF" if h1 == h2 else f"PDF DIFF ({h1[:10]} vs {h2[:10]})"
        print(f"  Parity {inputs}: actual==expected OK | {st} (dur={q_act['duration']})")
    finally:
        shutil.rmtree(stage, ignore_errors=True)


def run_watch_exp(which: str, inputs: dict[str, str], edits: list[tuple[str, dict]], core: int = 3) -> list[dict]:
    stage_dir = Path("/dev/shm") / f"loom_exp002_w_{which}_{os.getpid()}"
    shutil.rmtree(stage_dir, ignore_errors=True)
    stage_dir.mkdir(parents=True)
    if which == "flat":
        root, entry, side = bw1.stage_exp(stage_dir)
        eng_file = root / "experiments" / "001-comemo-get-put" / "engine.typ"
        eng_pat = rb'"file":"((?:[^"\\]|\\.)*engine\.typ(?:[^"\\]|\\.)*)"'
        eval_pats = ("#let eval-root(",)
    else:
        root, entry, side = stage_exp2(stage_dir)
        eng_file = root / "experiments" / "002-hierarchical-scaling" / "engine_hier.typ"
        eng_pat = rb'"file":"((?:[^"\\]|\\.)*engine_hier\.typ(?:[^"\\]|\\.)*)"'
        eval_pats = ("#let eval-root-comemo(", "#let eval-root-pruned(")

    lines = eng_file.read_text(encoding="utf-8").splitlines()
    fl = lambda pat: next(i for i, l in enumerate(lines, 1) if pat in l)
    p0_l = fl("#let preprocess(")
    p1_ls = [fl(p) for p in eval_pats]
    p2_l = fl("#let construct-root(")

    side.write_text(inc.sidecar(**edits[0][1]), encoding="utf-8")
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
                    side.write_text(inc.sidecar(**st), encoding="utf-8")
                rep = wait_for(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                data = tf.read_bytes()
                if eng_key is None:
                    m = re.search(eng_pat, data)
                    assert m, f"engine file not found in trace for {which}"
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


def fmt_row(tag: str, r: dict) -> str:
    return (
        f"{tag:<14} {r['step']:<9} {r['reported_ms']:6.1f} {r['weave_ms']:6.1f} | "
        f"{r['p0_ms']:5.1f} {r['p1_ms']:6.1f} {r['p2_ms']:5.1f} {r['inj_ms']:5.1f} | "
        f"{r['user_ms']:5.1f} {r['layout_ms']:6.1f} {r['pdf_ms']:5.1f} | {r['measure_calls']:6d} | {r['hwm_mib'] or 0:5.1f}"
    )


def main() -> None:
    print("=== 0. PARITY CHECKS (S=40) ===")
    for strat in ("comemo", "pruned"):
        for links in ("0", "0.3"):
            verify_parity({"subprojects": "40", "links": links, "strategy": strat})

    hdr = f"{'Variant':<14} {'Step':<9} {'Watch':>6} {'Weave':>6} | {'P0':>5} {'P1':>6} {'P2':>5} {'Inj':>5} | {'User':>5} {'Lay':>6} {'PDF':>5} | {'MCall':>6} | {'MiB':>5}"

    print("\n=== 1. AXIS 1 (links=0, fixed k=1): AST size S = 20 -> 320 ===")
    print(hdr)
    print("-" * len(hdr))
    edits_k1 = [("basis", {}), ("text-1", {"note": 1}), ("signal-1", {"note": 1, "bump": 1})]
    for s in (20, 40, 80, 160, 320):
        for strat in ("comemo", "pruned"):
            rows = run_watch_exp("hier", {"subprojects": str(s), "links": "0", "strategy": strat}, edits_k1)
            for r in rows:
                if r["step"] in ("basis", "text-1", "signal-1"):
                    print(fmt_row(f"S={s:3d} {strat}", r))
        print("-" * len(hdr))

    print("\n=== 2. AXIS 1b (links=0.3, fixed k=1): flat vs hier-comemo vs hier-pruned at S = 40, 160, 320 ===")
    print(hdr)
    print("-" * len(hdr))
    edits_l3 = [
        ("basis", {}),
        ("signal-1", {"bump": 1}),
        ("end-1", {"bump": 1, "shift": 1, "reach": 1}),
    ]
    for s in (40, 160, 320):
        for label, which, extra in (
            (f"S={s:3d} flat", "flat", {"put-mode": "decl"}),
            (f"S={s:3d} comemo", "hier", {"strategy": "comemo"}),
            (f"S={s:3d} pruned", "hier", {"strategy": "pruned"}),
        ):
            rows = run_watch_exp(which, {"subprojects": str(s), "links": "0.3"} | extra, edits_l3)
            for r in rows:
                print(fmt_row(label, r))
        print("-" * len(hdr))

    print("\n=== 3. AXIS 2 (fixed S=160, links=0): growing reach k = 1, 2, 5, 10, 20, 40, 80 ===")
    print(hdr)
    print("-" * len(hdr))
    edits_reach = [("basis", {})]
    for idx, k in enumerate((1, 2, 5, 10, 20, 40, 80), 1):
        edits_reach.append((f"reset-{k}", {"shift": 0, "reach": 1}))
        edits_reach.append((f"reach-{k}", {"shift": idx, "reach": k}))
    for strat in ("comemo", "pruned"):
        rows = run_watch_exp("hier", {"subprojects": "160", "links": "0", "strategy": strat}, edits_reach)
        for r in rows:
            if r["step"].startswith("reach-"):
                print(fmt_row(f"hier-{strat}", r))
        print("-" * len(hdr))


if __name__ == "__main__":
    main()
