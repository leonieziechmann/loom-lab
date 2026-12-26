#!/usr/bin/env python3
"""
Exp 013 · Real `invoice-pro` -> Loom v3 Migration Verification & Benchmark Suite

1. Verifies 100% BIT-IDENTICAL SHA-256 PDF parity between original `tests/05_invoice_pro`
   (running on `comemo-scope` v2) and our clean pure Loom v3 `invoice-pro-v3` across:
     - `main.typ` (25 Sprints, 163 Motifs, DIN-5008)
     - `zugferd_en16931` (`--pdf-standard=a-3b` with embedded `/factur-x.xml`!)
     - `edge_full` (nested bundles, mixed 7%+19% tax split, tax-mode=inclusive, inline modifier, EPC-QR)
     - `small_biz` (`tax-exempt-small-biz: true`)
2. Runs the real `invoice-pro-v3` Provider Unit-Test Suite (`test_providers.typ`).
3. Compiles real `invoice-pro` Dev-Mode X-Ray + 4-Page Pure-Typst Report PDFs (`clean` & `bugs`).
4. Runs Clean Cold Compile (5x interleaved medians) & Live `typst watch` (`signal-1` / `signal-2`
   + `VmHWM` RAM) comparing `v0.1.1`, `v1 (escalating)`, `v2 (comemo-scope)`, and `v3 (invoice-pro-v3)`!
"""

import hashlib
import json
import os
import re
import shutil
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
REPO_ROOT = EXP_DIR.parent.parent
OUT_DIR = EXP_DIR / "out"
OUT_DIR.mkdir(exist_ok=True)
TS = "1700000000"

WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([\d.]+)\s*(ms|s)\b")
EVENT_RX = re.compile(
    rb'\{"name":"((?:[^"\\]|\\.)*)","cat":"[^"]*","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":(?:null|\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\})\}'
)


def read_hwm_mib(pid: int) -> float | None:
    try:
        for ln in Path(f"/proc/{pid}/status").read_text(encoding="utf-8").splitlines():
            if ln.startswith("VmHWM:"):
                return round(int(ln.split()[1]) / 1024.0, 1)
    except OSError:
        return None
    return None


def compile_pdf(entry: Path, out_pdf: Path, inputs: dict | None = None, extra_flags: list[str] | None = None, root: Path = REPO_ROOT):
    cmd = ["typst", "compile", "--root", str(root), "--ignore-system-fonts", "--creation-timestamp", TS]
    for k, v in (inputs or {}).items():
        cmd += ["--input", f"{k}={v}"]
    if extra_flags:
        cmd += extra_flags
    cmd += [str(entry), str(out_pdf)]
    t0 = time.perf_counter()
    res = subprocess.run(cmd, capture_output=True, text=True)
    dt = (time.perf_counter() - t0) * 1000.0
    if res.returncode != 0:
        raise RuntimeError(f"Compile failed ({entry}):\n{res.stderr}")
    return dt, hashlib.sha256(out_pdf.read_bytes()).hexdigest()[:16]


def parse_trace(tf: Path):
    events = json.loads(tf.read_text(encoding="utf-8"))
    stack = []
    eval_ms = weave_ms = layout_ms = pdf_ms = 0.0
    m_hits = m_misses = d_hits = d_misses = 0
    for ev in events:
        name = ev.get("name", "")
        ph = ev.get("ph", "")
        ts = float(ev.get("ts", 0))
        args = ev.get("args") or {}
        fa = args.get("file", "") if isinstance(args, dict) else ""
        la = args.get("line", 0) if isinstance(args, dict) else 0
        if ph == "B":
            stack.append([name, ts, fa, la, False])
        elif ph == "E" and stack:
            nm, t0, fa0, la0, had_child = stack.pop()
            if stack:
                stack[-1][4] = True
            depth = len(stack)
            dur = (ts - t0) / 1000.0
            if depth == 1 and nm == "pdf":
                pdf_ms += dur
            elif depth == 2 and stack[-1][0] == "compile":
                if nm == "eval":
                    eval_ms += dur
                elif nm.startswith("iter"):
                    layout_ms += dur
            if nm == "weave" and (fa0.endswith("runtime.typ") or fa0.endswith("setup.typ") or fa0.endswith("active_engine.typ")):
                weave_ms = max(weave_ms, dur) if weave_ms == 0.0 else weave_ms + dur
            if fa0.endswith("tracker.typ"):
                if la0 == 2:
                    if had_child: m_misses += 1
                    else: m_hits += 1
                elif la0 == 3:
                    if had_child: d_misses += 1
                    else: d_hits += 1
    return {
        "eval_ms": round(eval_ms, 1),
        "weave_ms": round(weave_ms, 1),
        "layout_ms": round(layout_ms, 1),
        "pdf_ms": round(pdf_ms, 1),
        "m_hits": m_hits,
        "m_misses": m_misses,
        "d_hits": d_hits,
        "d_misses": d_misses,
    }


def make_isolated_legacy_copy(stage: Path, engine_name: str) -> Path:
    """Copies `tests/05_invoice_pro` + `engines/<engine>` into a sandbox with patched `active_engine.typ`."""
    sub = stage / f"eng_{engine_name}"
    if sub.exists():
        return sub
    shutil.copytree(REPO_ROOT / "tests" / "05_invoice_pro", sub / "tests" / "05_invoice_pro")
    shutil.copytree(REPO_ROOT / "engines" / engine_name, sub / "engines" / engine_name)
    shutil.copytree(REPO_ROOT / "loom", sub / "loom")
    if (REPO_ROOT / "pipeline").exists():
        shutil.copytree(REPO_ROOT / "pipeline", sub / "pipeline")
    shutil.copy2(REPO_ROOT / "tracker.typ", sub / "tracker.typ")
    ae_txt = (REPO_ROOT / "active_engine.typ").read_text(encoding="utf-8")
    ae_txt = re.sub(r'engines/[^/]+/setup\.typ', f'engines/{engine_name}/setup.typ', ae_txt)
    (sub / "active_engine.typ").write_text(ae_txt, encoding="utf-8")
    return sub


def part1_parity(stage: Path):
    print("=== 1. SHA-256 BIT-IDENTICAL PDF & ZUGFeRD PARITY (`v2` vs. `invoice-pro-v3`) ===", flush=True)
    v2_root = make_isolated_legacy_copy(stage, "comemo-scope")

    # 1a) main.typ
    _, h_v2 = compile_pdf(v2_root / "tests" / "05_invoice_pro" / "main.typ", stage / "main_v2.pdf", root=v2_root)
    _, h_v3 = compile_pdf(EXP_DIR / "main_v3.typ", stage / "main_v3.pdf", root=REPO_ROOT)
    print(f"  main.typ (25 Sprints) : v2={h_v2} | v3={h_v3} | IDENTICAL={h_v2 == h_v3}", flush=True)
    assert h_v2 == h_v3, f"main.typ PDF mismatch: {h_v2} != {h_v3}"

    # 1b) edge cases + ZUGFeRD PDF/A-3b
    for cname, flags in [
        ("zugferd_en16931", ["--pdf-standard=a-3b"]),
        ("edge_full",       []),
        ("small_biz",       []),
    ]:
        # v2 runner
        r2 = v2_root / f"edge_{cname}.typ"
        shutil.copy2(EXP_DIR / "edge_cases_common.typ", v2_root / "edge_cases_common.typ")
        r2.write_text(
            f'#import "tests/05_invoice_pro/invoice-pro-src/lib.typ" as lib\n'
            f'#import "edge_cases_common.typ": render-case\n'
            f'#render-case(lib, "{cname}")\n',
            encoding="utf-8",
        )
        # v3 runner
        r3 = EXP_DIR / f"_tmp_edge_{cname}.typ"
        try:
            r3.write_text(
                f'#import "invoice-pro-v3/lib.typ" as lib\n'
                f'#import "edge_cases_common.typ": render-case\n'
                f'#render-case(lib, "{cname}")\n',
                encoding="utf-8",
            )
            _, hv2 = compile_pdf(r2, stage / f"{cname}_v2.pdf", extra_flags=flags, root=v2_root)
            _, hv3 = compile_pdf(r3, stage / f"{cname}_v3.pdf", extra_flags=flags, root=REPO_ROOT)
            print(f"  {cname:22s}: v2={hv2} | v3={hv3} | IDENTICAL={hv2 == hv3}", flush=True)
            assert hv2 == hv3, f"{cname} PDF mismatch: {hv2} != {hv3}"
        finally:
            r3.unlink(missing_ok=True)
    print("  [PASS] 4/4 real `invoice-pro` fixtures 100% BIT-IDENTICAL SHA-256 (incl. ZUGFeRD PDF/A-3b!)", flush=True)


def part2_providers():
    print("\n=== 2. Real `invoice-pro-v3` Provider Unit-Test Suite ===", flush=True)
    cmd = [
        "typst", "query", "--root", str(REPO_ROOT), "--ignore-system-fonts",
        str(EXP_DIR / "test_providers.typ"), "<invoice-v3-provider-tests>",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Provider test failed:\n{res.stderr}")
    val = json.loads(res.stdout)[0]["value"]
    assert val["all_passed"] is True
    print(f"  [PASS] test_providers.typ: 5/5 groups PASSED -> {val}", flush=True)


def part3_dev_pdfs():
    print("\n=== 3. Real `invoice-pro-v3` Dev-Mode X-Ray & Pure-Typst Report PDFs ===", flush=True)
    src = EXP_DIR / "showcase_dev_invoice.typ"
    for name, inp in [
        ("invoice_pro_v3_dev_clean.pdf", {"xray": "gutter", "buggy": "false", "report": "true"}),
        ("invoice_pro_v3_dev_bugs.pdf",  {"xray": "gutter", "buggy": "true",  "report": "true"}),
    ]:
        out_p = OUT_DIR / name
        dt, _ = compile_pdf(src, out_p, inputs=inp)
        print(f"  [OK] {name} ({out_p.stat().st_size // 1024} KiB, {dt:.0f} ms)", flush=True)


def part4_benchmarks(stage: Path):
    print("\n=== 4. Clean Cold Compile & Live `typst watch` Head-to-Head (`05_invoice_pro`, 25 Sprints) ===", flush=True)
    roots = {
        "v0.1.1": make_isolated_legacy_copy(stage, "current-release"),
        "v1":     make_isolated_legacy_copy(stage, "escalating"),
        "v2":     make_isolated_legacy_copy(stage, "comemo-scope"),
    }
    # Prepare symmetric /dev/shm sandbox for v3 TOO (eliminates 9P Windows filesystem skew!)
    v3_root = stage / "eng_v3"
    shutil.copytree(EXP_DIR / "invoice-pro-v3", v3_root / "experiments" / "013-invoice-pro-v3" / "invoice-pro-v3")
    shutil.copytree(REPO_ROOT / "engines" / "loom-v3", v3_root / "engines" / "loom-v3")
    shutil.copytree(REPO_ROOT / "loom", v3_root / "loom")
    shutil.copy2(REPO_ROOT / "tracker.typ", v3_root / "tracker.typ")
    shutil.copy2(EXP_DIR / "main_v3.typ", v3_root / "experiments" / "013-invoice-pro-v3" / "main_v3.typ")

    entries = {
        "v0.1.1": (roots["v0.1.1"] / "tests" / "05_invoice_pro" / "main.typ", roots["v0.1.1"]),
        "v1":     (roots["v1"]     / "tests" / "05_invoice_pro" / "main.typ", roots["v1"]),
        "v2":     (roots["v2"]     / "tests" / "05_invoice_pro" / "main.typ", roots["v2"]),
        "v3":     (v3_root / "experiments" / "013-invoice-pro-v3" / "main_v3.typ", v3_root),
    }

    # Warmup
    compile_pdf(entries["v3"][0], stage / "warm.pdf", root=entries["v3"][1])

    # 5x interleaved Clean Cold Compile (no --timings, 100% symmetric /dev/shm!)
    cold_samples = {e: [] for e in entries}
    for _ in range(5):
        for e, (ent, rt) in entries.items():
            dt, _ = compile_pdf(ent, stage / f"cold_{e}.pdf", root=rt)
            cold_samples[e].append(round(dt, 1))

    cold_res = {}
    for e, (ent, rt) in entries.items():
        tr = stage / f"tr_cold_{e}.json"
        compile_pdf(ent, stage / f"cold_t_{e}.pdf", extra_flags=["--timings", str(tr)], root=rt)
        ph = parse_trace(tr)
        cold_res[e] = {
            "clean_ms": round(statistics.median(cold_samples[e]), 1),
            "samples": cold_samples[e],
            **ph,
        }
        print(
            f"  Cold {e:6s} | clean={cold_res[e]['clean_ms']:5.1f}ms | eval={ph['eval_ms']:5.1f}ms "
            f"| weave={ph['weave_ms']:5.1f}ms | lay={ph['layout_ms']:4.1f}ms | M-miss={ph['m_misses']:3d} M-hit={ph['m_hits']:3d}",
            flush=True,
        )

    watch_entries = entries

    watch_res = {}
    for e, (ent, rt) in watch_entries.items():
        orig = ent.read_text(encoding="utf-8")
        ed1 = orig.replace("price: 450.00,", "price: 475.00,", 1)
        ed2 = orig.replace("price: 450.00,", "price: 499.00,", 1)
        assert ed1 != orig
        log_p = stage / f"w_{e}.log"
        cmd = [
            "typst", "watch", "--root", str(rt), "--ignore-system-fonts",
            "--creation-timestamp", TS,
            "--timings", str(stage / f"wt_{e}-{{n}}.json"),
            str(ent), str(stage / f"w_{e}.pdf"),
        ]
        rows = []
        with open(log_p, "w", encoding="utf-8") as lf:
            proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
            try:
                def wait_c(n):
                    t0 = time.time()
                    while time.time() - t0 < 40:
                        if proc.poll() is not None:
                            raise RuntimeError(log_p.read_text())
                        txt = log_p.read_text(encoding="utf-8", errors="replace")
                        ms = WATCH_RX.findall(txt)
                        if len(ms) >= n:
                            v, u = ms[n - 1]
                            return float(v) * (1000.0 if u == "s" else 1.0)
                        time.sleep(0.02)
                    raise TimeoutError(f"Watch timeout {e} #{n}")

                def wait_t(tf: Path):
                    t0 = time.time()
                    last = -1
                    while time.time() - t0 < 30:
                        sz = tf.stat().st_size if tf.exists() else -1
                        if sz > 2 and sz == last:
                            with open(tf, "rb") as f:
                                f.seek(-2, os.SEEK_END)
                                if b"]" in f.read(2):
                                    time.sleep(0.05)
                                    return
                        last = sz
                        time.sleep(0.03)
                    raise TimeoutError(f"Trace timeout {tf}")

                for idx, (lbl, txt) in enumerate([("basis", orig), ("signal-1", ed1), ("signal-2", ed2)], start=1):
                    if idx > 1:
                        tmp = ent.with_suffix(".typ.tmp")
                        tmp.write_text(txt, encoding="utf-8")
                        os.replace(tmp, ent)
                    rep = wait_c(idx)
                    tf = stage / f"wt_{e}-{idx - 1}.json"
                    wait_t(tf)
                    hwm = read_hwm_mib(proc.pid)
                    ph = parse_trace(tf)
                    tf.unlink(missing_ok=True)
                    rows.append({"step": lbl, "reported_ms": round(rep, 1), "vmhwm_mib": hwm, **ph})
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
        watch_res[e] = rows
        s2 = rows[2]
        print(
            f"  Watch {e:6s} | basis={rows[0]['reported_ms']:5.1f}ms | signal-2={s2['reported_ms']:5.1f}ms "
            f"(eval={s2['eval_ms']:4.1f}ms, weave={s2['weave_ms']:4.1f}ms, M-miss={s2['m_misses']:3d}) | HWM={s2['vmhwm_mib']} MiB",
            flush=True,
        )

    out_json = EXP_DIR / "bench_results.json"
    out_json.write_text(json.dumps({"cold": cold_res, "watch": watch_res}, indent=2), encoding="utf-8")
    print(f"\nSaved -> {out_json}", flush=True)


def main():
    stage = (Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")) / f"loom_exp013_{os.getpid()}"
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    try:
        part1_parity(stage)
        part2_providers()
        part3_dev_pdfs()
        part4_benchmarks(stage)
    finally:
        shutil.rmtree(stage, ignore_errors=True)


if __name__ == "__main__":
    main()
