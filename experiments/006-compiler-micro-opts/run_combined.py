#!/usr/bin/env python3
"""Experiment 006 — Phase 3: Head-to-head `baseline` vs `COMBINED (B2_p2_seq + C1_readpath + D1_motif_clos)`.

Verifies cleanly (5 interleaved runs, bit-identical PDFs, Watch 11_S160 3 rounds x 4 edits + VmHWM,
exact --timings weave delta, and 4b motif-construction micro) whether the 3 surgical winners combine
positively before touching `engines/comemo-scope/`.
"""

from __future__ import annotations

import hashlib
import io
import json
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXP_DIR = Path(__file__).resolve().parent
VDIR = EXP_DIR / "variants_combined"
SRC_ENGINE = ROOT / "engines" / "comemo-scope"
TIMESTAMP = "1700000000"
WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([0-9.]+)\s*(ns|µs|us|ms|s)")

sys.path.insert(0, str(EXP_DIR))
from run_ablation import must_replace, read_vmhwm_mb
from run_refined import apply_B2_p2_seq, apply_C1_readpath, apply_D1_motif_clos


def _to_ms(val: str, unit: str) -> float:
    x = float(val)
    return x * 1000.0 if unit == "s" else x if unit == "ms" else x / 1000.0 if unit in ("µs", "us") else x / 1e6


def pin():
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def input_args(d: dict) -> list[str]:
    out = []
    for k, v in d.items():
        out += ["--input", f"{k}={v}"]
    return out


def wait_compile(log_path: Path, n: int, timeout: float = 60.0, rewrite_fn=None) -> float:
    t0 = time.time()
    retries = 0
    while time.time() - t0 < timeout:
        txt = log_path.read_text(encoding="utf-8", errors="replace")
        ts = [_to_ms(x, u) for x, u in WATCH_RX.findall(txt)]
        if len(ts) >= n:
            return round(ts[n - 1], 2)
        if re.search(r"^error:", txt, re.M):
            raise RuntimeError(txt[-2000:])
        if rewrite_fn is not None and retries < 3 and time.time() - t0 > 2.5 * (retries + 1):
            retries += 1
            rewrite_fn(retries)
        time.sleep(0.025)
    raise RuntimeError(f"timeout #{n}")


def parse_weave_fast(trace_path: Path) -> dict:
    """Fast streaming parser for eval + weave ms (no 150MB json.loads overhead!)."""
    import mmap
    # Typst 0.15 event format: {"name":"...","ph":"B|E","ts":123.4,...,"args":{"file":"...","line":N}}
    rx = re.compile(rb'\{"name":"([^"]+)","ph":"([BE])","ts":([0-9.]+)[^}]*?(?:,"args":\{"file":"([^"]+)","line":(\d+)\})?\}')
    stack = []
    eval_us = weave_us = 0.0
    ed = wd = 0
    es = ws = 0.0
    with open(trace_path, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for m in rx.finditer(data):
            name, ph, ts = m.group(1), m.group(2), float(m.group(3))
            if ph == b"B":
                tag = 0
                if name == b"eval" and len(stack) <= 2:
                    tag = 1
                    if ed == 0:
                        es = ts
                    ed += 1
                elif name == b"func call" and m.group(4) is not None:
                    if int(m.group(5)) == 4 and b"r_" in m.group(4):
                        tag = 2
                        if wd == 0:
                            ws = ts
                        wd += 1
                stack.append(tag)
            elif stack:
                tag = stack.pop()
                if tag == 1:
                    ed -= 1
                    if ed == 0:
                        eval_us += ts - es
                elif tag == 2:
                    wd -= 1
                    if wd == 0:
                        weave_us += ts - ws
    return {"eval_ms": round(eval_us / 1000.0, 2), "weave_ms": round(weave_us / 1000.0, 2)}


def build_pair():
    shutil.rmtree(VDIR, ignore_errors=True)
    VDIR.mkdir(parents=True)
    for name, fns in (
        ("baseline", []),
        ("combined", [apply_B2_p2_seq, apply_C1_readpath, apply_D1_motif_clos]),
    ):
        vd = VDIR / name
        shutil.copytree(SRC_ENGINE, vd)
        ep = vd / "engine.typ"
        ep.write_text(
            must_replace(ep.read_text(encoding="utf-8"), '#import "../../tracker.typ" as tracker', '#import "/tracker.typ" as tracker', f"{name}:tracker"),
            encoding="utf-8",
        )
        for fn in fns:
            fn(vd)


def main():
    typst = shutil.which("typst")
    build_pair()
    variants = ["baseline", "combined"]

    benches = [
        ("06_gen",  "tests/06_generator/generator.typ", {}, 5),
        ("07_real", "tests/07_realistic_generator/realistic_generator.typ", {}, 5),
        ("11_S40",  "tests/11_local_fixpoint/local_fixpoint.typ", {"subprojects": "40",  "links": "0.3", "link-dir": "back", "mode": "scope"}, 5),
        ("11_S160", "tests/11_local_fixpoint/local_fixpoint.typ", {"subprojects": "160", "links": "0.3", "link-dir": "back", "mode": "scope"}, 5),
    ]

    tmp = ROOT / "results" / "exp006_comb"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)
    out = {"cold": {}, "watch_11_s160": {}, "micro_4b": {}}

    try:
        print("=== Head-to-Head Cold Compile (5 interleaved rounds, clean NO --timings) ===")
        for bname, bpath, knobs, runs in benches:
            runners = {}
            samples = {v: [] for v in variants}
            timings = {}
            base_pdf = None
            for v in variants:
                r = tmp / f"r_{v}_{bname}.typ"
                r.write_text(
                    f'#import "/experiments/006-compiler-micro-opts/variants_combined/{v}/setup.typ": construct-loom\n'
                    f'#import "/{bpath}": render-bench\n'
                    f'#let loom = construct-loom(<bench-suite>)\n'
                    f'#let tracked-weave(..args) = (loom.weave)(..args)\n'
                    f'#render-bench(loom, tracked-weave)\n',
                    encoding="utf-8",
                )
                runners[v] = r
                pdf = tmp / f"{bname}_{v}.pdf"
                cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                               "--creation-timestamp", TIMESTAMP, *input_args(knobs), str(r), str(pdf)]
                subprocess.run(cmd, check=True, capture_output=True)
                h = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
                if base_pdf is None:
                    base_pdf = h
                elif h != base_pdf:
                    raise RuntimeError(f"PDF MISMATCH on {bname}!")

            for i in range(runs):
                order = variants if i % 2 == 0 else list(reversed(variants))
                for v in order:
                    pdf = tmp / f"{bname}_{v}.pdf"
                    cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                   "--creation-timestamp", TIMESTAMP, *input_args(knobs), str(runners[v]), str(pdf)]
                    t0 = time.perf_counter()
                    subprocess.run(cmd, check=True, capture_output=True)
                    samples[v].append(round((time.perf_counter() - t0) * 1000.0, 2))

            for v in variants:
                tr = tmp / f"{bname}_{v}.json"
                pdf = tmp / f"{bname}_{v}.pdf"
                cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                               "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                               "--timings", str(tr), str(runners[v]), str(pdf)]
                subprocess.run(cmd, check=True, capture_output=True)
                timings[v] = parse_weave_fast(tr)
                tr.unlink(missing_ok=True)

            bm = statistics.median(samples["baseline"])
            cm = statistics.median(samples["combined"])
            bw = timings["baseline"]["weave_ms"]
            cw = timings["combined"]["weave_ms"]
            out["cold"][bname] = {
                "pdf": base_pdf,
                "baseline": {"median_ms": bm, "samples": samples["baseline"], **timings["baseline"]},
                "combined": {"median_ms": cm, "samples": samples["combined"], **timings["combined"]},
                "cold_delta_pct": round((cm - bm) / bm * 100.0, 2),
                "weave_delta_pct": round((cw - bw) / bw * 100.0, 2) if bw else 0.0,
            }
            print(
                f"  {bname:8s}: cold {bm:7.1f} -> {cm:7.1f} ms ({(cm-bm)/bm*100:+5.2f}%) | "
                f"weave {bw:6.1f} -> {cw:6.1f} ms ({((cw-bw)/bw*100 if bw else 0):+5.2f}%) | pdf={base_pdf}"
            )

        # Micro 4b (5 interleaved runs)
        print("\n=== Micro 4b: 2,000x motif(scope: 5-op scope.build) ===")
        msamp = {v: [] for v in variants}
        mfiles = {}
        for v in variants:
            f = tmp / f"m4b_{v}.typ"
            f.write_text(
                f'#import "/experiments/006-compiler-micro-opts/variants_combined/{v}/setup.typ": construct-loom\n'
                f'#let loom = construct-loom(<c4b>)\n'
                f'#let s = loom.scope\n'
                f'#let sc = s.build({{ s.get("a"); s.get("b"); s.get("c", "x", into: "cx", default: 0); s.put("p", 1); s.bind("tag", "item") }})\n'
                f'#let pm = loom.motif.plain\n'
                f'#let items = range(2000).map(i => pm(scope: sc, measure: (ctx, _) => (i, i), draw: none, [Item #i]))\n'
                f'Count: #items.len()\n',
                encoding="utf-8",
            )
            mfiles[v] = f
            subprocess.run(pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                    "--creation-timestamp", TIMESTAMP, str(f), str(tmp / f"m4b_{v}.pdf")],
                           check=True, capture_output=True)
        for i in range(5):
            order = variants if i % 2 == 0 else list(reversed(variants))
            for v in order:
                t0 = time.perf_counter()
                subprocess.run(pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                        "--creation-timestamp", TIMESTAMP, str(mfiles[v]), str(tmp / f"m4b_{v}.pdf")],
                               check=True, capture_output=True)
                msamp[v].append(round((time.perf_counter() - t0) * 1000.0, 2))
        bm4 = statistics.median(msamp["baseline"])
        cm4 = statistics.median(msamp["combined"])
        out["micro_4b"] = {"baseline": bm4, "combined": cm4, "delta_pct": round((cm4 - bm4) / bm4 * 100.0, 2)}
        print(f"  4b: {bm4:.2f} -> {cm4:.2f} ms ({(cm4-bm4)/bm4*100:+.2f}%)")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    # Watch 11_S160 (3 rounds x 4 edits)
    print("\n=== Incremental `typst watch` on 11_S160 (3 rounds x 4 edits, clean NO --timings) ===")
    knobs = {"subprojects": "160", "links": "0.3", "link-dir": "back", "mode": "scope"}
    for v in variants:
        root = Path(f"/dev/shm/loom_exp006_comb_w_{v}")
        shutil.rmtree(root, ignore_errors=True)
        root.mkdir(parents=True)
        try:
            buf = io.BytesIO()
            with tarfile.open(fileobj=buf, mode="w") as tar:
                skip = ("./results", "./.git", "./.direnv", "./experiments/001", "./experiments/002", "./experiments/003", "./experiments/004", "./experiments/005")
                tar.add(ROOT, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
            buf.seek(0)
            with tarfile.open(fileobj=buf) as tar:
                tar.extractall(root, filter="fully_trusted")
            gen = root / "tests/11_local_fixpoint/local_fixpoint.typ"
            g = gen.read_text(encoding="utf-8")
            old_imp = '#import "../common.typ" as cm\n'
            old_push = 'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))'
            old_out = 'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, desc: desc, levels: levels))'
            g = g.replace(old_imp, old_imp + '#import "bump.typ": bump, note, shift, target, tail-bump, last-idx\n')
            g = g.replace(
                old_push,
                'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, '
                'dur: if i == 0 and l == 0 and j == 0 { dur + bump } '
                'else if i == target and l == depth { dur + shift } '
                'else if i == last-idx and l == 0 and j == 0 { dur + tail-bump } '
                'else { dur }, deps: deps))',
            )
            g = g.replace(
                old_out,
                'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, '
                'desc: if i == 0 { desc + note } else { desc }, levels: levels))',
            )
            gen.write_text(g, encoding="utf-8")
            bump_path = root / "tests/11_local_fixpoint/bump.typ"
            def write_hooks(bump, note, shift, tail, retry=0):
                bump_path.write_text(
                    f'#let bump = {bump}\n#let note = "{note}"\n#let shift = {shift}\n'
                    f'#let target = 44\n#let tail-bump = {tail}\n#let last-idx = 159\n#let _r = {retry}\n',
                    encoding="utf-8",
                )
            write_hooks(0, "", 0, 0)
            entry = root / "runner.typ"
            entry.write_text(
                f'#import "/experiments/006-compiler-micro-opts/variants_combined/{v}/setup.typ": construct-loom\n'
                f'#import "/tests/11_local_fixpoint/local_fixpoint.typ": render-bench\n'
                f'#let loom = construct-loom(<bench-suite>)\n'
                f'#let tracked-weave(..args) = (loom.weave)(..args)\n'
                f'#render-bench(loom, tracked-weave)\n',
                encoding="utf-8",
            )
            log_path = root / "watch.log"
            cmd = pin() + [typst, "watch", "--root", str(root), "--ignore-system-fonts",
                           "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                           str(entry), str(root / "out.pdf")]
            res = {"static": [], "tail": [], "signal": [], "end": []}
            with open(log_path, "w", encoding="utf-8") as log:
                proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                try:
                    res["init_ms"] = wait_compile(log_path, 1)
                    time.sleep(0.35)
                    n = 1
                    bump = shift = tail = 0
                    note = ""
                    for r in range(3):
                        for kind in ("static", "tail", "signal", "end"):
                            if kind == "static": note = f" Edit {r+1}."
                            elif kind == "tail": tail += 1
                            elif kind == "signal": bump += 1
                            else: shift += 1
                            b_, nt_, sh_, tl_ = bump, note, shift, tail
                            write_hooks(b_, nt_, sh_, tl_)
                            n += 1
                            res[kind].append(wait_compile(log_path, n, rewrite_fn=lambda rt, a=b_, b=nt_, c=sh_, d=tl_: write_hooks(a, b, c, d, rt)))
                            time.sleep(0.20)
                    res["vmhwm_mb"] = read_vmhwm_mb(proc.pid)
                finally:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
            for k in ("static", "tail", "signal", "end"):
                res[f"{k}_med"] = round(statistics.median(res[k]), 2)
            out["watch_11_s160"][v] = res
            print(
                f"  {v:10s}: init={res['init_ms']:6.1f} | "
                f"static={res['static_med']:5.1f} tail={res['tail_med']:5.1f} "
                f"signal={res['signal_med']:5.1f} end={res['end_med']:5.1f} ms | "
                f"VmHWM={res['vmhwm_mb']} MiB"
            )
        finally:
            shutil.rmtree(root, ignore_errors=True)

    p = EXP_DIR / "ablation_combined.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {p}")


if __name__ == "__main__":
    main()
