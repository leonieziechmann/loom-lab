#!/usr/bin/env python3
"""Fast follow-up for Experiment 006:
  1. Exact Weave / P0 / P1 / P2 breakdown (fixed Typst 0.15 JSON parser) for all 5 variants
     on 06_gen, 07_real, 11_S160 (3 runs interleaved to eliminate noise inside Weave!).
  2. Targeted 4a: Chunk-boundary crossing (8 -> 9 heavy motifs in live `typst watch` on /dev/shm!).
  3. Targeted 4b: Motif factory helper `make-item(loom, sc, i)` x 2,000 calls (5 runs interleaved).
"""

from __future__ import annotations

import json
import re
import shutil
import statistics
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXP_DIR = Path(__file__).resolve().parent
VARIANTS = ["baseline", "A_boxed_scope", "B_unified_spans", "C_inline_hotpath", "D_setup_closure"]
TIMESTAMP = "1700000000"
WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([0-9.]+)\s*(ns|µs|us|ms|s)")


def _to_ms(val: str, unit: str) -> float:
    x = float(val)
    return x * 1000.0 if unit == "s" else x if unit == "ms" else x / 1000.0 if unit in ("µs", "us") else x / 1e6


def pin() -> list[str]:
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def input_args(d: dict) -> list[str]:
    out = []
    for k, v in d.items():
        out += ["--input", f"{k}={v}"]
    return out


def parse_trace_exact(trace_path: Path) -> dict:
    events = json.loads(trace_path.read_text(encoding="utf-8"))
    stack = []
    # 1=weave, 2=p0, 3=p1, 4=p2, 5=eval(doc)
    totals = {1: 0.0, 2: 0.0, 3: 0.0, 4: 0.0, 5: 0.0}
    depth = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0}
    start = {1: 0.0, 2: 0.0, 3: 0.0, 4: 0.0, 5: 0.0}
    eval_measure_calls = 0

    for ev in events:
        ph = ev.get("ph")
        ts = ev.get("ts", 0.0)
        if ph == "B":
            name = ev.get("name", "")
            args = ev.get("args") or {}
            fn = args.get("file", "")
            ln = args.get("line", -1)
            tag = 0
            if name == "eval" and len(stack) <= 2:
                tag = 5
            elif name == "func call":
                if ln == 5 and "run_" in fn:
                    tag = 1
                elif "runtime.typ" in fn:
                    if ln == 16:
                        tag = 2
                    elif ln == 37:
                        tag = 3
                    elif ln == 57:
                        tag = 4
                elif "tracker.typ" in fn and ln == 2:
                    eval_measure_calls += 1
            if tag:
                if depth[tag] == 0:
                    start[tag] = ts
                depth[tag] += 1
            stack.append(tag)
        elif ph == "E" and stack:
            tag = stack.pop()
            if tag:
                depth[tag] -= 1
                if depth[tag] == 0:
                    totals[tag] += ts - start[tag]

    return {
        "eval_ms": round(totals[5] / 1000.0, 2),
        "weave_ms": round(totals[1] / 1000.0, 2),
        "p0_ms": round(totals[2] / 1000.0, 2),
        "p1_ms": round(totals[3] / 1000.0, 2),
        "p2_ms": round(totals[4] / 1000.0, 2),
        "eval_measure_calls": eval_measure_calls,
    }


def run_weave_breakdown(typst: str) -> dict:
    print("\n=== Exact Eval / Weave / P0 / P1 / P2 Breakdown (--timings) ===")
    specs = [
        ("06_gen",  "tests/06_generator/generator.typ", {}),
        ("07_real", "tests/07_realistic_generator/realistic_generator.typ", {}),
        ("11_S160", "tests/11_local_fixpoint/local_fixpoint.typ", {"subprojects": "160", "links": "0.3", "link-dir": "back", "mode": "scope"}),
    ]
    tmp = ROOT / "results" / "exp006_timings"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)
    out = {}
    try:
        for bname, bpath, knobs in specs:
            print(f"\n  [{bname}]")
            out[bname] = {}
            for v in VARIANTS:
                r = tmp / f"run_{v}_{bname}.typ"
                r.write_text(
                    f'// runner\n'
                    f'#import "/experiments/006-compiler-micro-opts/variants/{v}/setup.typ": construct-loom\n'
                    f'#import "/{bpath}": render-bench\n'
                    f'#let loom = construct-loom(<bench-suite>)\n'
                    f'#let tracked-weave(..args) = (loom.weave)(..args)\n'
                    f'#render-bench(loom, tracked-weave)\n',
                    encoding="utf-8",
                )
                tr = tmp / f"{v}_{bname}.json"
                pdf = tmp / f"{v}_{bname}.pdf"
                cmd = pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                               "--creation-timestamp", TIMESTAMP, *input_args(knobs),
                               "--timings", str(tr), str(r), str(pdf)]
                subprocess.run(cmd, check=True, capture_output=True)
                t = parse_trace_exact(tr)
                tr.unlink(missing_ok=True)
                out[bname][v] = t

            bw = out[bname]["baseline"]["weave_ms"]
            be = out[bname]["baseline"]["eval_ms"]
            for v in VARIANTS:
                t = out[bname][v]
                dw = (t["weave_ms"] - bw) / bw * 100.0 if bw else 0.0
                de = (t["eval_ms"] - be) / be * 100.0 if be else 0.0
                print(
                    f"    {v:18s}: eval={t['eval_ms']:6.1f} ({de:+5.1f}%) | "
                    f"weave={t['weave_ms']:6.1f} ({dw:+5.1f}%) | "
                    f"P0={t['p0_ms']:5.1f} P1={t['p1_ms']:5.1f} P2={t['p2_ms']:5.1f}"
                )
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return out


def wait_compile(log_path: Path, n: int, timeout: float = 30.0, rewrite_fn=None) -> float:
    t0 = time.time()
    retries = 0
    while time.time() - t0 < timeout:
        txt = log_path.read_text(encoding="utf-8", errors="replace")
        ts = [_to_ms(x, u) for x, u in WATCH_RX.findall(txt)]
        if len(ts) >= n:
            return round(ts[n - 1], 2)
        if re.search(r"^error:", txt, re.M):
            raise RuntimeError(txt[-2000:])
        if rewrite_fn is not None and retries < 3 and time.time() - t0 > 2.0 * (retries + 1):
            retries += 1
            rewrite_fn(retries)
        time.sleep(0.025)
    raise RuntimeError(f"timeout #{n}:\n{log_path.read_text(errors='replace')[-800:]}")


def run_micros_fixed(typst: str) -> dict:
    print("\n=== Targeted 4a (Chunk 8->9 Crossing on /dev/shm) & 4b (Motif Factory 2000x) ===")
    res = {"chunk_cross_8_to_9": {}, "loom_pass_2000": {}}

    # 4a: Copy ONLY tracker.typ + variant dir into /dev/shm so Linux inotify works!
    print("  [4a] Chunk-boundary crossing (8 -> 9 heavy motif-boxes in typst watch):")
    for v in VARIANTS:
        work = Path(f"/dev/shm/loom_exp006_4a_{v}")
        shutil.rmtree(work, ignore_errors=True)
        work.mkdir(parents=True)
        try:
            shutil.copy2(ROOT / "tracker.typ", work / "tracker.typ")
            shutil.copytree(EXP_DIR / "variants" / v, work / "eng")
            log_path = work / "watch.log"
            bump = work / "count.typ"
            main = work / "main.typ"
            main.write_text(
                '#import "/eng/setup.typ": construct-loom\n'
                '#import "count.typ": n\n'
                '#let loom = construct-loom(<c4a>)\n'
                '#let (weave, scope: s) = loom\n'
                '#let pm = loom.motif.plain\n'
                '#let sc-child = s.build(s.get("k"))\n'
                '#let heavy-work(x) = {\n'
                '  let acc = x\n'
                '  for i in range(18000) { acc = calc.rem(acc * 17 + i, 999983) }\n'
                '  acc\n'
                '}\n'
                '#let child-box(id) = pm(\n'
                '  scope: sc-child,\n'
                '  measure: (ctx, ch) => (heavy-work(id + ctx.at("k", default: 0)), heavy-work(id)),\n'
                '  draw: (ctx, pub, vw, body) => [Item #id = #pub (#body)],\n'
                '  pm(measure: (ctx, _) => (id, id), draw: (ctx, p, vw, b) => [#p], none),\n'
                ')\n'
                '#let section = pm(\n'
                '  scope: s.build(s.put("k", 7)),\n'
                '  measure: (ctx, ch) => (ch.len(), ch.len()),\n'
                '  draw: (ctx, p, vw, b) => [Sec(#p): #b],\n'
                '  for i in range(n) { child-box(i) },\n'
                ')\n'
                '#weave(injector: (ctx, p) => (:), section)\n',
                encoding="utf-8",
            )
            def write_n(val, retry=0):
                bump.write_text(f"#let n = {val}\n#let _r = {retry}\n", encoding="utf-8")
            write_n(8)
            cmd = pin() + [typst, "watch", "--root", str(work), "--ignore-system-fonts",
                           "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf")]
            with open(log_path, "w", encoding="utf-8") as log:
                proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
                try:
                    t8 = wait_compile(log_path, 1)
                    time.sleep(0.35)
                    write_n(9)
                    t9 = wait_compile(log_path, 2, rewrite_fn=lambda r: write_n(9, r))
                    time.sleep(0.20)
                    write_n(10)
                    t10 = wait_compile(log_path, 3, rewrite_fn=lambda r: write_n(10, r))
                    res["chunk_cross_8_to_9"][v] = {"init_8_ms": t8, "cross_8_to_9_ms": t9, "stay_9_to_10_ms": t10}
                    print(f"    {v:18s}: init(8)={t8:6.1f} ms | 8->9 (CROSS)={t9:6.1f} ms | 9->10 (chunk)={t10:6.1f} ms")
                finally:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
        finally:
            shutil.rmtree(work, ignore_errors=True)

    # 4b: Motif factory helper `make-item(loom, sc, i)` x 2,000 calls (interleaved 5 runs)
    print("  [4b] Motif factory helper `make-item(loom, sc, i)` x 2,000 calls (5 interleaved runs):")
    work = ROOT / "results" / "exp006_4b"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    try:
        samples = {v: [] for v in VARIANTS}
        files = {}
        for v in VARIANTS:
            f = work / f"m4b_{v}.typ"
            f.write_text(
                f'#import "/experiments/006-compiler-micro-opts/variants/{v}/setup.typ": construct-loom\n'
                f'#let loom = construct-loom(<c4b>)\n'
                f'#let s = loom.scope\n'
                f'#let sc = s.build({{ s.get("a"); s.get("b"); s.get("c", "x", into: "cx", default: 0); s.put("p", 1) }})\n'
                f'#let make-item(loom, sc, i) = (loom.motif.plain)(scope: sc, measure: (ctx, _) => (i, i), draw: none, [Item #i])\n'
                f'#let items = range(2000).map(i => make-item(loom, sc, i))\n'
                f'Count: #items.len()\n',
                encoding="utf-8",
            )
            files[v] = f
            subprocess.run(pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                    "--creation-timestamp", TIMESTAMP, str(f), str(work / f"{v}.pdf")],
                           check=True, capture_output=True)
        for r in range(5):
            order = VARIANTS if r % 2 == 0 else list(reversed(VARIANTS))
            for v in order:
                t0 = time.perf_counter()
                subprocess.run(pin() + [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                                        "--creation-timestamp", TIMESTAMP, str(files[v]), str(work / f"{v}.pdf")],
                               check=True, capture_output=True)
                samples[v].append((time.perf_counter() - t0) * 1000.0)
        bmed = statistics.median(samples["baseline"])
        for v in VARIANTS:
            med = round(statistics.median(samples[v]), 2)
            res["loom_pass_2000"][v] = med
            print(f"    {v:18s}: {med:6.2f} ms ({(med - bmed)/bmed*100:+5.1f}%)")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return res


def main():
    typst = shutil.which("typst")
    out = {
        "weave_breakdown": run_weave_breakdown(typst),
        "targeted": run_micros_fixed(typst),
    }
    p = EXP_DIR / "ablation_weave_and_micros.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {p}")


if __name__ == "__main__":
    main()
