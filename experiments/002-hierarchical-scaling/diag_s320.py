#!/usr/bin/env python3
"""Quick diagnostic:
1. Exact P0 / P1 / P2 / Injector breakdown of exp001 at S=320 (links=0, k=1).
2. Does Typst's `metadata(a) == metadata(b)` short-circuit in O(1) when identical Arc, or O(N)?
"""

from __future__ import annotations

import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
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
assert TYPST


def test_metadata_eq() -> None:
    print("=== 1. Typst `metadata(a) == metadata(b)` equality cost (N=2000 dict, 2000 comparisons) ===")
    cases = {
        "raw_same_var": "#let d = range(2000).map(i => (\"k\" + str(i), i)).to-dict()\n#{ let c = 0; for _ in range(2000) { if d == d { c += 1 } }; c }",
        "meta_same_var": "#let m = metadata(range(2000).map(i => (\"k\" + str(i), i)).to-dict())\n#{ let c = 0; for _ in range(2000) { if m == m { c += 1 } }; c }",
        "meta_diff_val": "#let m1 = metadata(range(2000).map(i => (\"k\" + str(i), i)).to-dict())\n#let m2 = metadata(range(2000).map(i => (\"k\" + str(i), i)).to-dict())\n#{ let c = 0; for _ in range(200) { if m1 == m2 { c += 1 } }; c }",
    }
    with tempfile.TemporaryDirectory(dir="/dev/shm") as td:
        tmp = Path(td)
        for name, src in cases.items():
            p = tmp / f"{name}.typ"
            p.write_text(src, encoding="utf-8")
            ts = []
            for r in range(5):
                t0 = time.perf_counter()
                subprocess.run(["taskset", "-c", "3", TYPST, "compile", "--ignore-system-fonts", str(p), str(tmp / "o.pdf")],
                               check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
                if r > 0:
                    ts.append((time.perf_counter() - t0) * 1000.0)
            print(f"  {name:<18}: median {statistics.median(ts):6.1f} ms")


def test_phase_s320() -> None:
    print("\n=== 2. Exact Phase Breakdown of exp001 at S=320 (links=0, k=1) ===")
    stage_dir = Path("/dev/shm") / f"loom_exp002_diag_{os.getpid()}"
    shutil.rmtree(stage_dir, ignore_errors=True)
    stage_dir.mkdir(parents=True)
    root, entry, side = bw.stage_exp(stage_dir)

    eng_file = root / "experiments" / "001-comemo-get-put" / "engine.typ"
    lines = eng_file.read_text(encoding="utf-8").splitlines()
    def fl(pat):
        return next(i for i, l in enumerate(lines, 1) if pat in l)

    # Match the exact file string written by Typst in the trace:
    # We'll inspect the first trace to get exact key format!
    edits = [("basis", {}), ("text-1", {"note": 1}), ("signal-1", {"note": 1, "bump": 1})]
    side.write_text(inc.sidecar(**edits[0][1]), encoding="utf-8")
    cmd = [
        "taskset", "-c", "3", TYPST, "watch", "--root", str(root),
        "--ignore-system-fonts", "--creation-timestamp", inc.TIMESTAMP,
        "--timings", str(stage_dir / "t-{n}.json"),
        "--input", "subprojects=320", "--input", "links=0", "--input", "put-mode=decl",
        str(entry), str(stage_dir / "out.pdf"),
    ]
    log_path = stage_dir / "watch.log"
    p0_l, p1_l, p2_l = fl("#let preprocess("), fl("#let eval-root("), fl("#let construct-root(")

    with open(log_path, "w", encoding="utf-8") as lf:
        proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        try:
            def wait_for(n: int) -> float:
                t0 = time.time()
                while time.time() - t0 < 120:
                    text = log_path.read_text(encoding="utf-8", errors="replace")
                    m = tw.WATCH_RX.findall(text)
                    if len(m) >= n:
                        v, u = m[n - 1]
                        return float(v) * (1000.0 if u == "s" else 1.0)
                    time.sleep(0.05)
                raise TimeoutError

            def wait_trace(tf: Path) -> None:
                t0 = time.time()
                ls = -1
                while time.time() - t0 < 120:
                    sz = tf.stat().st_size if tf.exists() else -1
                    if sz > 2 and sz == ls:
                        with open(tf, "rb") as f:
                            f.seek(-2, os.SEEK_END)
                            if b"]" in f.read(2):
                                time.sleep(0.15)
                                return
                    ls = sz
                    time.sleep(0.1)
                raise TimeoutError

            eng_key = None
            for idx, (label, st) in enumerate(edits, 1):
                if idx > 1:
                    side.write_text(inc.sidecar(**st), encoding="utf-8")
                rep = wait_for(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                data = tf.read_bytes()
                if eng_key is None:
                    m = re.search(rb'"file":"([^"]*engine\.typ[^"]*)"', data)
                    assert m, "engine.typ not found in trace"
                    eng_key = m.group(1)
                pf = {(eng_key, p0_l): "preprocess", (eng_key, p1_l): "eval", (eng_key, p2_l): "construct"}
                bd = tw.breakdown(tf)
                w = sa.analyze_bytes(data, pf)
                pm = {"preprocess": 0.0, "eval": 0.0, "construct": 0.0}
                for p in w["phases"]:
                    pm[p["fn"]] += p["dur_ms"]
                inj = max(0.0, bd["weave_ms"] - sum(pm.values()))
                print(
                    f"  {label:<9} Watch={rep:6.1f} Weave={bd['weave_ms']:6.1f} | "
                    f"P0={pm['preprocess']:6.1f} P1={pm['eval']:6.1f} P2={pm['construct']:6.1f} Inj/Loop={inj:5.1f} | "
                    f"User={bd['user_ms']:5.1f} (S={w['scope_ms']:.1f} M={w['measure_ms']:.1f} D={w['draw_ms']:.1f})"
                )
                tf.unlink(missing_ok=True)
        finally:
            proc.terminate()
            proc.wait(timeout=5)
            shutil.rmtree(stage_dir, ignore_errors=True)


if __name__ == "__main__":
    test_metadata_eq()
    test_phase_s320()
