#!/usr/bin/env python3
"""
Exp 012 · Verifies all Loom v3 Dev QoL features, Release backward compatibility,
mathematical Zero-Displacement X-Ray (0.00pt shift!), and compiles visual Showcase PDFs.
"""

import json
import subprocess
import sys
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
REPO_ROOT = EXP_DIR.parent.parent
OUT_DIR = EXP_DIR / "out"
OUT_DIR.mkdir(exist_ok=True)


def run_cmd(cmd):
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Command failed: {' '.join(cmd)}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}")
    return res.stdout


def query_all(entry: Path, sel: str, inputs: dict | None = None):
    cmd = ["typst", "query", "--root", str(REPO_ROOT), "--ignore-system-fonts"]
    for k, v in (inputs or {}).items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), sel]
    return json.loads(run_cmd(cmd))


def compile_pdf(entry: Path, out_pdf: Path, inputs: dict | None = None):
    cmd = ["typst", "compile", "--root", str(REPO_ROOT), "--ignore-system-fonts"]
    for k, v in (inputs or {}).items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(out_pdf)]
    run_cmd(cmd)


def main():
    print("=== 1. Release Backward-Compatibility Check (Exp 011 `test_features.typ`) ===", flush=True)
    r011 = query_all(REPO_ROOT / "experiments" / "011-loom-v3-full-opt" / "test_features.typ", "<t3-ledger>")
    assert len(r011) == 1 and r011[0]["value"] == {"end": 40, "low": -30}
    print("  [PASS] Exp 011 test_features.typ: PASSED (100% Release compatible!)", flush=True)

    print("\n=== 2. Exp 012 Dev-QoL Unit & Contract Test Suite (`test_dev_qol.typ`) ===", flush=True)
    r012 = query_all(EXP_DIR / "test_dev_qol.typ", "<dev-qol-test-ok>")
    val = r012[0]["value"]
    assert val["passed"] == 7
    print(f"  [PASS] test_dev_qol.typ: 7/7 test groups PASSED -> {val}", flush=True)

    print("\n=== 3. Mathematical Zero-Displacement X-Ray Proof on Complex Multi-Page Invoice ===", flush=True)
    inv = EXP_DIR / "showcase_invoice_complex.typ"
    probe_expr = 'query(<layout-probe>).map(m => (name: m.value, page: m.location().page(), x: m.location().position().x / 1pt, y: m.location().position().y / 1pt))'

    def eval_probes(xray_mode: str):
        cmd = [
            "typst", "eval", "--root", str(REPO_ROOT), "--ignore-system-fonts",
            "--in", str(inv),
            "--input", f"xray={xray_mode}",
            "--input", "buggy=true",
            "--input", "report=false",
            probe_expr,
        ]
        # Typst eval outputs Typst repr; use a tiny query wrapper via `typst query`? Even simpler: check `typst eval --format json` if supported, else query!
        return cmd

    # Use clean `typst query` on an inline metadata? Wait: `<layout-probe>` location isn't in `typst query` output!
    # So build a 4-line probe file in /tmp? No, even cleaner: `typst eval` with `json.encode(...)`!
    def get_probes(xray_mode: str):
        expr = (
            'json.encode(query(<layout-probe>).map(m => '
            '(name: m.value, page: m.location().page(), '
            'x: calc.round(m.location().position().x / 1pt, digits: 4), '
            'y: calc.round(m.location().position().y / 1pt, digits: 4))))'
        )
        cmd = [
            "typst", "eval", "--root", str(REPO_ROOT), "--ignore-system-fonts",
            "--in", str(inv),
            "--input", f"xray={xray_mode}",
            "--input", "buggy=true",
            "--input", "report=false",
            expr,
        ]
        raw = run_cmd(cmd).strip()
        # Typst prints a quoted JSON string -> json.loads twice!
        return json.loads(json.loads(raw))

    base = get_probes("none")
    for xm in ("gutter", "boxes", "errors"):
        cur = get_probes(xm)
        assert len(cur) == len(base), f"Probe count mismatch in {xm}"
        max_dx = max(abs(a["x"] - b["x"]) for a, b in zip(base, cur))
        max_dy = max(abs(a["y"] - b["y"]) for a, b in zip(base, cur))
        same_pages = all(a["page"] == b["page"] for a, b in zip(base, cur))
        print(f"  xray={xm:7s} vs none: probes={len(cur)} | same_pages={same_pages} | max_dx={max_dx:.4f}pt | max_dy={max_dy:.4f}pt", flush=True)
        assert same_pages and max_dx == 0.0 and max_dy == 0.0, f"LAYOUT SHIFT DETECTED in {xm}!"
    print("  [PASS] 0.0000pt displacement proven across ALL 3 X-Ray modes (gutter, boxes, errors)!", flush=True)

    print("\n=== 4. Compiling Visual Showcase PDFs ===", flush=True)
    pdfs = [
        (inv, OUT_DIR / "invoice_xray_gutter_report.pdf", {"xray": "gutter", "buggy": "true",  "report": "true"}),
        (inv, OUT_DIR / "invoice_xray_boxes_clean.pdf",   {"xray": "boxes",  "buggy": "false", "report": "false"}),
        (inv, OUT_DIR / "invoice_xray_errors.pdf",        {"xray": "errors", "buggy": "true",  "report": "false"}),
        (EXP_DIR / "showcase_project_dag.typ", OUT_DIR / "project_dag_report.pdf", {}),
    ]
    for src, out_p, inp in pdfs:
        compile_pdf(src, out_p, inp)
        print(f"  [OK] {out_p.name} ({out_p.stat().st_size // 1024} KiB)", flush=True)

    print("\nALL EXP 012 CHECKS PASSED!", flush=True)


if __name__ == "__main__":
    main()
