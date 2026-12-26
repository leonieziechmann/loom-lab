#!/usr/bin/env python3
"""Loom v2 (bare-bones comemo-scope) verification suite.

Checks:
  1. Core v2 semantic unit tests (tests/v2/01..07)
  2. Negative error guards (tests/v2/08_error_guards.typ: closure, op, path)
  3. Generator & benchmark correctness + PDF bit-parity vs. escalating
     across 01, 02, 03, 04, 05, 06, 07, 08, 09, 10, 11
  4. Live typst watch comemo locality regression guard (O(1) measure misses on k=1 edit)

Usage: python3 scripts/verify_v2.py [--quick]
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import mmap
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
V2_DIR = ROOT / "tests" / "v2"
TIMESTAMP = "1700000000"

POSITIVE_TESTS = [
    "01_scope_ops.typ",
    "02_two_context_isolation.typ",
    "03_local_fixpoint.typ",
    "04_auto_chunking.typ",
    "05_draw_only_lazy.typ",
    "06_demand_and_convergence.typ",
    "07_layout_wrappers.typ",
]

ERROR_CASES = [
    ("closure", "no closure scopes"),
    ("op", "unknown scope bytecode op"),
    ("path", "non-empty strings"),
]

# Docs compared bit-for-bit against escalating (PDF SHA-256)
PARITY_DOCS = [
    ("01_showcase",                "tests/01_showcase/main.typ",                {}),
    ("02_static_pruning",          "tests/02_static_pruning/main.typ",          {}),
    ("03_dense_motifs",            "tests/03_dense_motifs/main.typ",            {}),
    ("04_deep_nesting",            "tests/04_deep_nesting/main.typ",            {}),
    ("05_invoice_pro",             "tests/05_invoice_pro/main.typ",             {}),
    ("08_fixpoint_relaxation",     "tests/08_fixpoint_relaxation/main.typ",     {}),
    ("09_fixpoint_dag",            "tests/09_fixpoint_dag/main.typ",            {}),
    ("10_fixpoint_complex_layout", "tests/10_fixpoint_complex_layout/main.typ", {}),
]

GEN_DOCS = [
    ("06_generator",           "tests/06_generator/generator.typ",           {"num-elements": "1200", "fixpoint-steps": "2"}),
    ("07_realistic_generator", "tests/07_realistic_generator/realistic_generator.typ", {"num-elements": "2000", "fixpoint-steps": "2"}),
    ("11_local_fixpoint",      "tests/11_local_fixpoint/local_fixpoint.typ", {"subprojects": "40", "links": "0.3"}),
    ("11_local_fixpoint_fwd",  "tests/11_local_fixpoint/local_fixpoint.typ", {"subprojects": "40", "links": "0.5", "link-dir": "forward"}),
]

WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([\d.]+)\s*(ms|s)\b")
EVENT_RX = re.compile(
    rb'\{"name":"((?:[^"\\]|\\.)*)","cat":"[^"]*","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":(?:null|\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\})\}'
)


def input_args(inputs: dict[str, str]) -> list[str]:
    out = []
    for k, v in inputs.items():
        out += ["--input", f"{k}={v}"]
    return out


def run_typst(args: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(["typst", *args], capture_output=True, text=True)


def check_positive_v2() -> list[str]:
    print("=== 1. Bare-Bones Loom v2 Core Unit Tests ===", flush=True)
    failures = []
    with tempfile.TemporaryDirectory(prefix="loom_v2_") as td:
        for fname in POSITIVE_TESTS:
            fpath = V2_DIR / fname
            pdf = Path(td) / (fname + ".pdf")
            p = run_typst(["compile", "--root", str(ROOT), "--ignore-system-fonts", str(fpath), str(pdf)])
            if p.returncode != 0:
                print(f"  [FAIL] {fname:<34} compile error: {p.stderr.strip().splitlines()[0]}", flush=True)
                failures.append(fname)
                continue
            q = run_typst(["eval", "--root", str(ROOT), "--ignore-system-fonts", "--in", str(fpath),
                           "query(<v2-result>).first().value", "--format", "json"])
            if q.returncode != 0:
                print(f"  [FAIL] {fname:<34} eval error: {q.stderr.strip().splitlines()[0]}", flush=True)
                failures.append(fname)
                continue
            val = json.loads(q.stdout)
            if not val.get("ok"):
                print(f"  [FAIL] {fname:<34} result not ok: {val}", flush=True)
                failures.append(fname)
            else:
                print(f"  [ OK ] {fname:<34} {json.dumps(val)}", flush=True)
    return failures


def check_error_guards() -> list[str]:
    print("\n=== 2. Error Guards (Reject Legacy Closures & Invalid Bytecode) ===", flush=True)
    failures = []
    fpath = V2_DIR / "08_error_guards.typ"
    with tempfile.TemporaryDirectory(prefix="loom_v2_err_") as td:
        for case, expected_sub in ERROR_CASES:
            pdf = Path(td) / f"{case}.pdf"
            p = run_typst(["compile", "--root", str(ROOT), "--ignore-system-fonts",
                           "--input", f"case={case}", str(fpath), str(pdf)])
            if p.returncode == 0:
                print(f"  [FAIL] error_guard:{case:<14} unexpectedly succeeded!", flush=True)
                failures.append(f"error_guard:{case}")
            elif expected_sub not in p.stderr:
                print(f"  [FAIL] error_guard:{case:<14} wrong message: {p.stderr.strip().splitlines()[0]}", flush=True)
                failures.append(f"error_guard:{case}")
            else:
                print(f"  [ OK ] error_guard:{case:<14} rejected with '{expected_sub}'", flush=True)
    return failures


def stage_root(td: Path) -> Path:
    root = td / "repo"
    root.mkdir()
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        skip = ("./results", "./.git", "./.direnv", "./experiments")
        tar.add(ROOT, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
    buf.seek(0)
    with tarfile.open(fileobj=buf) as tar:
        tar.extractall(root, filter="fully_trusted")
    return root


def set_active_engine(root: Path, engine: str) -> None:
    ae = root / "active_engine.typ"
    txt = ae.read_text(encoding="utf-8")
    txt = re.sub(r'engines/[^/]+/setup\.typ', f'engines/{engine}/setup.typ', txt)
    ae.write_text(txt, encoding="utf-8")


def check_doc_parity() -> list[str]:
    print("\n=== 3. Benchmark & Generator PDF Bit-Parity (comemo-scope vs. escalating) ===", flush=True)
    failures = []
    with tempfile.TemporaryDirectory(prefix="loom_v2_par_") as td:
        td_path = Path(td)
        root = stage_root(td_path)

        # Static docs using active_engine.typ
        for name, rel_entry, knobs in PARITY_DOCS:
            hashes = {}
            ok = True
            for eng in ("escalating", "comemo-scope"):
                set_active_engine(root, eng)
                pdf = td_path / f"{name}_{eng}.pdf"
                p = run_typst([
                    "compile", "--root", str(root), "--ignore-system-fonts",
                    "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                    str(root / rel_entry), str(pdf),
                ])
                if p.returncode != 0:
                    print(f"  [FAIL] {name:<28} ({eng}) {p.stderr.strip().splitlines()[0]}", flush=True)
                    ok = False
                    break
                hashes[eng] = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
            if not ok:
                failures.append(name)
            elif hashes["escalating"] != hashes["comemo-scope"]:
                print(f"  [DIFF] {name:<28} esc={hashes['escalating']} cs={hashes['comemo-scope']}", flush=True)
                failures.append(name)
            else:
                print(f"  [ OK ] {name:<28} IDENTICAL pdf={hashes['comemo-scope']}", flush=True)

        # Generator docs (06, 07, 11) with actual == expected + PDF bit-parity!
        runner_tpl = (
            '#import "/engines/{eng}/setup.typ": construct-loom\n'
            '#import "/{mod}": render-bench\n'
            '#let loom = construct-loom(<bench-suite>)\n'
            '#render-bench(loom, loom.weave)\n'
        )
        eval_expr = (
            "(actual: query(<bench-actual>).map(m => m.value), "
            "expected: query(<bench-expected>).map(m => m.value), "
            "nc: query(<bench-nonconverged>).len())"
        )
        for name, mod, knobs in GEN_DOCS:
            hashes = {}
            ok = True
            for eng in ("escalating", "comemo-scope"):
                rfile = root / f"runner_{name}_{eng}.typ"
                rfile.write_text(runner_tpl.format(eng=eng, mod=mod), encoding="utf-8")
                pdf = td_path / f"{name}_{eng}.pdf"
                p = run_typst([
                    "compile", "--root", str(root), "--ignore-system-fonts",
                    "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                    str(rfile), str(pdf),
                ])
                if p.returncode != 0:
                    print(f"  [FAIL] {name:<28} ({eng}) {p.stderr.strip().splitlines()[0]}", flush=True)
                    ok = False
                    break
                hashes[eng] = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
                if eng == "comemo-scope":
                    q = run_typst([
                        "eval", "--root", str(root), "--ignore-system-fonts",
                        *input_args(knobs), "--in", str(rfile), eval_expr, "--format", "json",
                    ])
                    val = json.loads(q.stdout)
                    exp = {k: v for k, v in val["expected"][0].items() if k not in ("meta", "elements")}
                    if val["nc"] != 0 or val["actual"][0] != exp:
                        print(f"  [FAIL] {name:<28} actual != expected (nc={val['nc']})", flush=True)
                        ok = False
                        break
            if not ok:
                failures.append(name)
            elif hashes["escalating"] != hashes["comemo-scope"]:
                print(f"  [DIFF] {name:<28} esc={hashes['escalating']} cs={hashes['comemo-scope']}", flush=True)
                failures.append(name)
            else:
                print(f"  [ OK ] {name:<28} IDENTICAL pdf={hashes['comemo-scope']} + actual==expected", flush=True)
    return failures


def count_measure_misses(trace_path: Path) -> tuple[int, int]:
    """Counts (total eval-measure calls, comemo misses) from a --timings trace."""
    stack: list[list] = []  # [is_fc, is_measure, n_children, first_child_leaf_fc]
    calls = 0
    hits = 0
    with open(trace_path, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for m in EVENT_RX.finditer(data):
            ph = m.group(2)
            if ph == b"B":
                fc = m.group(1) == b"func call"
                is_m = fc and m.group(4) is not None and int(m.group(5)) == 2 and b"tracker.typ" in m.group(4)
                if is_m:
                    calls += 1
                if stack:
                    stack[-1][2] += 1
                stack.append([fc, is_m, 0, False])
            else:
                f_top = stack.pop()
                if stack and stack[-1][2] == 1:
                    stack[-1][3] = f_top[0] and f_top[2] == 0
                if f_top[1]:
                    if f_top[2] == 0 or (f_top[2] == 1 and f_top[3]):
                        hits += 1
    return calls, calls - hits


def check_watch_locality() -> list[str]:
    print("\n=== 4. Incremental typst watch Comemo Locality Guard (S=40, k=1 edit) ===", flush=True)
    failures = []
    with tempfile.TemporaryDirectory(prefix="loom_v2_watch_") as td:
        root = stage_root(Path(td))
        gen = root / "tests" / "11_local_fixpoint" / "local_fixpoint.typ"
        g = gen.read_text(encoding="utf-8")
        old_imp = '#import "../common.typ" as cm\n'
        old_push = 'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))'
        g = g.replace(old_imp, old_imp + '#import "bump.typ": bump\n')
        g = g.replace(old_push, 'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: if i == 39 and l == 0 and j == 0 { dur + bump } else { dur }, deps: deps))')
        gen.write_text(g, encoding="utf-8")
        bump_p = root / "tests" / "11_local_fixpoint" / "bump.typ"
        bump_p.write_text("#let bump = 0\n", encoding="utf-8")

        runner = root / "watch_runner.typ"
        runner.write_text(
            '#import "/engines/comemo-scope/setup.typ": construct-loom\n'
            '#import "/tests/11_local_fixpoint/local_fixpoint.typ": render-bench\n'
            '#let loom = construct-loom(<bench-suite>)\n'
            '#render-bench(loom, loom.weave)\n',
            encoding="utf-8",
        )
        log_p = root / "watch.log"
        trace_tpl = root / "trace_{n}.json"
        with open(log_p, "w", encoding="utf-8") as log:
            proc = subprocess.Popen(
                ["typst", "watch", "--root", str(root), "--ignore-system-fonts",
                 "--input", "subprojects=40", "--input", "links=0",
                 "--timings", str(trace_tpl), str(runner), str(root / "out.pdf")],
                stdout=log, stderr=subprocess.STDOUT,
            )
            try:
                def wait_n(n: int, timeout: float = 60.0) -> float:
                    t0 = time.time()
                    while time.time() - t0 < timeout:
                        txt = log_p.read_text(encoding="utf-8", errors="replace")
                        ts = [float(x) * (1000.0 if u == "s" else 1.0) for x, u in WATCH_RX.findall(txt)]
                        if len(ts) >= n:
                            return ts[n - 1]
                        if re.search(r"^error:", txt, re.M):
                            raise RuntimeError(txt[-1000:])
                        time.sleep(0.05)
                    raise RuntimeError(f"watch timeout waiting for compile #{n}")

                def wait_trace(idx: int) -> Path:
                    tf = root / f"trace_{idx}.json"
                    t0 = time.time()
                    while time.time() - t0 < 20.0:
                        if tf.exists() and tf.stat().st_size > 10:
                            with open(tf, "rb") as f:
                                f.seek(max(0, tf.stat().st_size - 16))
                                if b"]" in f.read():
                                    return tf
                        time.sleep(0.05)
                    raise RuntimeError(f"trace_{idx}.json not ready")

                wait_n(1)
                tf0 = wait_trace(0)
                c0, m0 = count_measure_misses(tf0)
                time.sleep(0.35)
                bump_p.write_text("#let bump = 1\n", encoding="utf-8")
                ms1 = wait_n(2)
                tf1 = wait_trace(1)
                c1, m1 = count_measure_misses(tf1)
                # Editing 1 of 40 subprojects should execute < 60 measure misses (vs ~1500+ on cold!)
                if m1 > 80 or m1 >= m0 * 0.15:
                    print(f"  [FAIL] watch_locality  initial={m0} misses, edit(k=1)={m1} misses ({ms1:.1f} ms) — expected < 80!", flush=True)
                    failures.append("watch_locality")
                else:
                    print(f"  [ OK ] watch_locality  initial={m0} misses -> edit(k=1)={m1} misses (calls={c1}, {ms1:.1f} ms, -{100*(1-m1/m0):.1f}%!)", flush=True)
            finally:
                proc.terminate()
                proc.wait(timeout=5)
    return failures


def main() -> int:
    ap = argparse.ArgumentParser(description="Verify bare-bones Loom v2 (comemo-scope).")
    ap.add_argument("--quick", action="store_true", help="Skip generator parity & watch locality check")
    args = ap.parse_args()

    failures: list[str] = []
    failures += check_positive_v2()
    failures += check_error_guards()
    if not args.quick:
        failures += check_doc_parity()
        failures += check_watch_locality()

    print("\n" + "=" * 72, flush=True)
    if failures:
        print(f"RESULT: FAILED ({len(failures)} failures: {', '.join(failures)})", flush=True)
        return 1
    print("RESULT: OK — All Loom v2 (comemo-scope) checks passed!", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
