#!/usr/bin/env python3
"""Clean cold-compile benchmark (NO --timings, median of 3 runs, core 2) for BEFORE vs AFTER comparison."""

from __future__ import annotations

import hashlib
import json
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TIMESTAMP = "1700000000"

RUNNER = """#import "/engines/comemo-scope/setup.typ": construct-loom
#import "/{mod}": render-bench
#let loom = construct-loom(<bench-suite>)
#render-bench(loom, loom.weave)
"""

CASES = [
    ("06_generator_5k",    "tests/06_generator/generator.typ",                     {}),
    ("07_realistic_12k",   "tests/07_realistic_generator/realistic_generator.typ", {}),
    ("11_lf_S40_l03",      "tests/11_local_fixpoint/local_fixpoint.typ",           {"subprojects": "40", "links": "0.3"}),
    ("11_lf_S160_l03",     "tests/11_local_fixpoint/local_fixpoint.typ",           {"subprojects": "160", "links": "0.3"}),
]


def run_case(label: str, mod: str, inputs: dict, runs: int = 3) -> dict:
    with tempfile.TemporaryDirectory(prefix="loom_cmp_") as td:
        td_path = Path(td)
        rfile = ROOT / "results" / "cmp_runner.typ"
        rfile.parent.mkdir(exist_ok=True)
        rfile.write_text(RUNNER.format(mod=mod), encoding="utf-8")
        pdf = td_path / "o.pdf"
        in_args = []
        for k, v in inputs.items():
            in_args += ["--input", f"{k}={v}"]
        cmd = [
            "taskset", "-c", "2", "typst", "compile", "--root", str(ROOT),
            "--ignore-system-fonts", "--creation-timestamp", TIMESTAMP,
            *in_args, str(rfile), str(pdf),
        ]
        # Warmup
        p0 = subprocess.run(cmd, capture_output=True, text=True)
        if p0.returncode != 0:
            rfile.unlink(missing_ok=True)
            raise RuntimeError(f"{label} failed: {p0.stderr}")
        pdf_hash = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
        samples = []
        for _ in range(runs):
            t0 = time.perf_counter()
            subprocess.run(cmd, check=True, capture_output=True, text=True)
            samples.append(round((time.perf_counter() - t0) * 1000.0, 1))
        rfile.unlink(missing_ok=True)
        med = round(statistics.median(samples), 1)
        return {"pdf": pdf_hash, "median_ms": med, "samples": samples}


def main() -> None:
    tag = sys.argv[1] if len(sys.argv) > 1 else "before"
    out = {}
    print(f"=== Clean Cold Compile ({tag}, NO --timings, median of 3 runs) ===", flush=True)
    for label, mod, inputs in CASES:
        r = run_case(label, mod, inputs, runs=3)
        out[label] = r
        print(f"  {label:<20}  {r['median_ms']:7.1f} ms  (samples={r['samples']})  pdf={r['pdf']}", flush=True)
    p = Path(__file__).resolve().parent / f"cold_{tag}.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
