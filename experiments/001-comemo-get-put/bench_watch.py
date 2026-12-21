#!/usr/bin/env python3
"""Watch X-Ray + correctness + PDF bit-parity benchmark for Experiment 001 (comemo get/put)."""

from __future__ import annotations

import argparse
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

EXP_DIR = Path(__file__).resolve().parent
ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import bench_incremental as inc  # noqa: E402
import trace_watch as tw  # noqa: E402


def stage_exp(stage_dir: Path) -> tuple[Path, Path, Path]:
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

    gp = root / "experiments" / "001-comemo-get-put" / "local_fixpoint_gp.typ"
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
    return root, gp.parent / "runner_exp001.typ", side


def verify_parity(typst: str, inputs: dict[str, str]) -> None:
    """Verify <bench-actual> == <bench-expected> AND bit-identical PDF vs escalating."""
    stage = Path("/dev/shm") / f"loom_exp001_parity_{os.getpid()}"
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    try:
        # 1. Compile experiment PDF + query actual vs expected
        exp_pdf = stage / "exp.pdf"
        exp_args = [
            typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
            "--creation-timestamp", inc.TIMESTAMP,
        ]
        for k, v in inputs.items():
            exp_args += ["--input", f"{k}={v}"]
        exp_args += [str(EXP_DIR / "runner_exp001.typ"), str(exp_pdf)]
        subprocess.run(exp_args, check=True)

        q_args = [typst, "query", "--root", str(ROOT), "--ignore-system-fonts"]
        for k, v in inputs.items():
            q_args += ["--input", f"{k}={v}"]
        q_actual = json.loads(
            subprocess.check_output(q_args + [str(EXP_DIR / "runner_exp001.typ"), "<bench-actual>", "--field", "value", "--one"])
        )
        q_expected = json.loads(
            subprocess.check_output(q_args + [str(EXP_DIR / "runner_exp001.typ"), "<bench-expected>", "--field", "value", "--one"])
        )
        assert q_actual["duration"] == q_expected["duration"], f"duration mismatch: {q_actual['duration']} != {q_expected['duration']}"
        assert q_actual["subprojects"] == q_expected["subprojects"], "subprojects mismatch!"

        # 2. Compile escalating reference PDF (mode=local, without put-mode)
        ref_pdf = stage / "ref.pdf"
        ref_args = [
            typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
            "--creation-timestamp", inc.TIMESTAMP, "--input", "mode=local",
        ]
        for k, v in inputs.items():
            if k != "put-mode":
                ref_args += ["--input", f"{k}={v}"]
        ref_args += [str(ROOT / "tests" / "11_local_fixpoint" / "main.typ"), str(ref_pdf)]
        subprocess.run(ref_args, check=True)

        h_exp = hashlib.sha256(exp_pdf.read_bytes()).hexdigest()
        h_ref = hashlib.sha256(ref_pdf.read_bytes()).hexdigest()
        status = "BIT-IDENTICAL PDF" if h_exp == h_ref else f"PDF DIFF (exp={h_exp[:12]} ref={h_ref[:12]})"
        print(f"Parity check ({inputs}): actual == expected OK | {status} (duration={q_actual['duration']})")
    finally:
        shutil.rmtree(stage, ignore_errors=True)


def run_watch(typst: str, inputs: dict[str, str], core: int = 3) -> dict:
    stage_dir = Path("/dev/shm") / f"loom_exp001_watch_{os.getpid()}"
    shutil.rmtree(stage_dir, ignore_errors=True)
    stage_dir.mkdir(parents=True)
    root, entry, side = stage_exp(stage_dir)
    edits = tw.default_edits(inc.TEST11)
    side.write_text(inc.sidecar(**edits[0][1]), encoding="utf-8")

    cmd = ["taskset", "-c", str(core), typst, "watch", "--root", str(root),
           "--ignore-system-fonts", "--creation-timestamp", inc.TIMESTAMP,
           "--timings", str(stage_dir / "t-{n}.json")]
    for k, v in inputs.items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(stage_dir / "out.pdf")]

    log_path = stage_dir / "watch.log"
    rows = []
    hwm_start = hwm_end = None
    with open(log_path, "w", encoding="utf-8") as lf:
        proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        try:
            def wait_for(n: int) -> float:
                t0 = time.time()
                while time.time() - t0 < 180.0:
                    if proc.poll() is not None:
                        raise RuntimeError(f"typst watch exited early:\n{log_path.read_text(encoding='utf-8')}")
                    text = log_path.read_text(encoding="utf-8", errors="replace")
                    if re.search(r"^error:", text, re.M):
                        raise RuntimeError(f"typst compile error:\n{text[-3000:]}")
                    matches = tw.WATCH_RX.findall(text)
                    if len(matches) >= n:
                        val, unit = matches[n - 1]
                        return float(val) * (1000.0 if unit == "s" else 1.0)
                    time.sleep(0.05)
                raise TimeoutError(f"Timed out waiting for compile #{n}")

            def wait_trace(tf: Path) -> None:
                t0 = time.time()
                last_size = -1
                while time.time() - t0 < 180.0:
                    size = tf.stat().st_size if tf.exists() else -1
                    if size > 2 and size == last_size:
                        with open(tf, "rb") as f:
                            f.seek(-2, os.SEEK_END)
                            if b"]" in f.read(2):
                                time.sleep(0.15)
                                return
                    last_size = size
                    time.sleep(0.1)
                raise TimeoutError(f"Timed out waiting for trace {tf}")

            for idx, (label, state) in enumerate(edits, start=1):
                if idx > 1:
                    side.write_text(inc.sidecar(**state), encoding="utf-8")
                reported_ms = wait_for(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                if idx == 1:
                    hwm_start = tw.read_hwm_mib(proc.pid)
                hwm_end = tw.read_hwm_mib(proc.pid)
                bd = tw.breakdown(tf)
                bd["step"] = label
                bd["reported_ms"] = round(reported_ms, 2)
                rows.append(bd)
                tf.unlink(missing_ok=True)
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
            shutil.rmtree(stage_dir, ignore_errors=True)

    return {
        "engine": "exp001-comemo-gp",
        "test": "11_local_fixpoint",
        "inputs": inputs,
        "hwm_start_mib": hwm_start,
        "hwm_end_mib": hwm_end,
        "steps": rows,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", action="append", default=[])
    ap.add_argument("--skip-parity", action="store_true")
    args = ap.parse_args()
    typst = shutil.which("typst")
    assert typst, "typst not found on PATH"
    inputs = tw.parse_inputs(args.input)
    if not args.skip_parity:
        verify_parity(typst, inputs)
    res = run_watch(typst, inputs)
    tw.print_report(res)


if __name__ == "__main__":
    main()
