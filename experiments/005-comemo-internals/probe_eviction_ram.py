#!/usr/bin/env python3
"""Experiment 005 — Part 1: Empirical comemo::evict(10) cliff & 22-edit RAM plateau probe.

Proves empirically on Typst 0.15.0 (3ae52774):
  A) Exact eviction boundary in `typst watch` (`comemo::evict(10)`): tests gap = 8, 9, 10, 11
     intermediate edits before returning to a cached input key `val = 0`.
  B) Pure comemo memory plateau (22 unique-key edits allocating ~1.5 MB/edit in eval)
     tracking VmRSS & VmHWM after every single edit.
  C) Real-world Test 11 (S=80, links=0.3) 22-edit `typst watch` RAM & latency curve comparing:
       - `loom:comemo-scope:scope`  (Loom v2)
       - `loom:escalating:local`    (Loom v1 best)
       - `typst:document`           (native Typst state)
"""

from __future__ import annotations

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

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = Path(__file__).resolve().parent
TEST_DIR = "tests/11_local_fixpoint"
TIMESTAMP = "1700000000"
WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([0-9.]+)\s*(ns|µs|us|ms|s)")

def _to_ms(val: str, unit: str) -> float:
    x = float(val)
    if unit == "s":
        return x * 1000.0
    if unit == "ms":
        return x
    if unit in ("µs", "us"):
        return x / 1000.0
    if unit == "ns":
        return x / 1_000_000.0
    return x

RUNNER = """// Auto-generated runner for Experiment 005
#import "/{path}/setup.typ": construct-loom
#import "/{test}/local_fixpoint.typ": render-bench
#let loom = construct-loom(<bench-suite>)
#let tracked-weave(..args) = (loom.weave)(..args)
#render-bench(loom, tracked-weave)
"""


def find_typst() -> str:
    t = shutil.which("typst")
    if not t:
        raise RuntimeError("typst binary not found in PATH (run inside nix develop)")
    return t


def pin() -> list[str]:
    return ["taskset", "-c", "0"] if shutil.which("taskset") else []


def input_args(d: dict) -> list[str]:
    out = []
    for k, v in d.items():
        out += ["--input", f"{k}={v}"]
    return out


def read_proc_mem(pid: int) -> dict:
    """Read VmRSS, VmHWM, VmData (in MiB) from /proc/<pid>/status."""
    res = {}
    try:
        txt = Path(f"/proc/{pid}/status").read_text(encoding="utf-8")
        for key in ("VmRSS", "VmHWM", "VmData", "VmSize"):
            m = re.search(rf"^{key}:\s+(\d+)\s+kB", txt, re.M)
            if m:
                res[key] = round(int(m.group(1)) / 1024.0, 2)
    except OSError:
        pass
    return res


def wait_compile(log_path: Path, n: int, timeout: float = 45.0, rewrite_fn=None) -> float:
    t0 = time.time()
    retries = 0
    while time.time() - t0 < timeout:
        txt = log_path.read_text(encoding="utf-8", errors="replace")
        ts = [_to_ms(x, u) for x, u in WATCH_RX.findall(txt)]
        if len(ts) >= n:
            return round(ts[n - 1], 3)
        if re.search(r"^error:", txt, re.M):
            raise RuntimeError(txt[-2000:])
        if rewrite_fn is not None and retries < 3 and time.time() - t0 > 2.0 * (retries + 1):
            retries += 1
            rewrite_fn(retries)
        time.sleep(0.025)
    tail = log_path.read_text(encoding="utf-8", errors="replace")[-1200:]
    raise RuntimeError(f"timeout waiting for compile #{n}; log tail:\n{tail}")


# ---------------------------------------------------------------------------
# PART A: Exact comemo::evict(10) age cliff
# ---------------------------------------------------------------------------
def run_eviction_cliff_probe(typst: str) -> dict:
    print("\n=== Part A: Exact comemo::evict(10) age cliff ===")
    work = Path("/dev/shm/loom_exp005_cliff")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)

    main = work / "main.typ"
    bump = work / "bump.typ"
    log_path = work / "watch.log"

    # Heavy pure memoized function (~40-70ms miss, <1ms hit)
    main.write_text(
        '#import "bump.typ": val\n'
        '#let heavy(x) = {\n'
        '  let s = x\n'
        '  for i in range(90000) { s = calc.rem(s * 17 + i, 999983) }\n'
        '  s\n'
        '}\n'
        'Val #val -> #heavy(val)\n',
        encoding="utf-8",
    )

    def write_val(v: int, seq: int, retry: int = 0):
        bump.write_text(f"#let val = {v}\n#let _seq = {seq * 10 + retry}\n", encoding="utf-8")

    write_val(0, 0)
    cmd = pin() + [
        typst, "watch", "--root", str(work), "--ignore-system-fonts",
        "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf"),
    ]

    results = {"gaps": {}, "trace": []}
    seq = 0
    try:
        with open(log_path, "w", encoding="utf-8") as log:
            proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
            try:
                t_init = wait_compile(log_path, 1)
                results["init_miss_ms"] = t_init
                print(f"  init (val=0, cold miss): {t_init:.2f} ms")
                n = 1
                time.sleep(0.35)

                # Confirm immediate hit on val=0
                seq += 1
                s_cur = seq
                write_val(0, s_cur)
                n += 1
                t_hit = wait_compile(log_path, n, rewrite_fn=lambda r, s=s_cur: write_val(0, s, r))
                results["immediate_hit_ms"] = t_hit
                print(f"  immediate re-hit (gap=0): {t_hit:.2f} ms")

                # Test exact gaps: 8, 9, 10, 11 intermediate distinct edits before returning to val=0
                unique_counter = 100
                for gap in (8, 9, 10, 11):
                    # First refresh val=0 so its age resets to 0 (then evict(10) -> 1)
                    time.sleep(0.18)
                    seq += 1
                    s_cur = seq
                    write_val(0, s_cur)
                    n += 1
                    t_refresh = wait_compile(log_path, n, rewrite_fn=lambda r, s=s_cur: write_val(0, s, r))
                    time.sleep(0.18)

                    # Perform `gap` intermediate edits with distinct keys (never touching val=0)
                    inter_ms = []
                    for _ in range(gap):
                        unique_counter += 1
                        seq += 1
                        v_cur, s_cur = unique_counter, seq
                        write_val(v_cur, s_cur)
                        n += 1
                        ms = wait_compile(log_path, n, rewrite_fn=lambda r, v=v_cur, s=s_cur: write_val(v, s, r))
                        inter_ms.append(ms)
                        time.sleep(0.15)

                    # Return to val=0!
                    seq += 1
                    s_cur = seq
                    write_val(0, s_cur)
                    n += 1
                    t_ret = wait_compile(log_path, n, rewrite_fn=lambda r, s=s_cur: write_val(0, s, r))
                    verdict = "HIT" if t_ret < (t_init * 0.45) else "MISS"
                    print(f"  gap={gap:2d} intermediate edits -> return val=0: {t_ret:6.2f} ms  [{verdict}]  (refresh={t_refresh:.1f} ms, inter_med={sorted(inter_ms)[len(inter_ms)//2]:.1f} ms)")
                    results["gaps"][str(gap)] = {
                        "refresh_ms": t_refresh,
                        "return_ms": t_ret,
                        "inter_median_ms": round(sorted(inter_ms)[len(inter_ms) // 2], 2),
                        "verdict": verdict,
                    }
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
    finally:
        shutil.rmtree(work, ignore_errors=True)

    return results


# ---------------------------------------------------------------------------
# PART B: Pure comemo RAM ramp -> plateau (22 unique-key edits)
# ---------------------------------------------------------------------------
def run_pure_ram_plateau(typst: str, edits: int = 22) -> dict:
    print(f"\n=== Part B: Pure comemo RAM plateau ({edits} unique-key edits) ===")
    work = Path("/dev/shm/loom_exp005_pure_ram")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)

    main = work / "main.typ"
    bump = work / "bump.typ"
    log_path = work / "watch.log"

    # Each unique `k` returns a large array (~12,000 strings) stored inside comemo's CacheEntry!
    main.write_text(
        '#import "bump.typ": k\n'
        '#let make-blob(seed) = {\n'
        '  range(20000).map(i => "entry-" + str(seed) + "-" + str(i) + "-payload-data-padding-xyz")\n'
        '}\n'
        '#let blob = make-blob(k)\n'
        'Seed #k: #blob.len() items, sample = #blob.at(0)\n',
        encoding="utf-8",
    )

    def write_k(k: int, retry: int = 0):
        bump.write_text(f"#let k = {k}\n#let _r = {retry}\n", encoding="utf-8")

    write_k(0)
    cmd = pin() + [
        typst, "watch", "--root", str(work), "--ignore-system-fonts",
        "--creation-timestamp", TIMESTAMP, str(main), str(work / "out.pdf"),
    ]

    points = []
    try:
        with open(log_path, "w", encoding="utf-8") as log:
            proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
            try:
                t0 = wait_compile(log_path, 1)
                time.sleep(0.35)
                m0 = read_proc_mem(proc.pid)
                points.append({"edit": 0, "ms": t0, **m0})
                print(f"  edit  0: {t0:6.1f} ms | VmRSS={m0.get('VmRSS'):6.1f} MiB | VmHWM={m0.get('VmHWM'):6.1f} MiB")

                for e in range(1, edits + 1):
                    write_k(e)
                    ms = wait_compile(log_path, e + 1, rewrite_fn=lambda r, v=e: write_k(v, r))
                    time.sleep(0.18)
                    mem = read_proc_mem(proc.pid)
                    points.append({"edit": e, "ms": ms, **mem})
                    if e in (1, 5, 9, 10, 11, 12, 15, 18, 22):
                        print(f"  edit {e:2d}: {ms:6.1f} ms | VmRSS={mem.get('VmRSS'):6.1f} MiB | VmHWM={mem.get('VmHWM'):6.1f} MiB")
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
    finally:
        shutil.rmtree(work, ignore_errors=True)

    return {"edits": edits, "points": points}


# ---------------------------------------------------------------------------
# PART C: Real Test 11 (S=80, links=0.3) 22-edit RAM & latency curves
# ---------------------------------------------------------------------------
def prepare_t11_copy(spec: str) -> tuple[Path, Path, Path]:
    slug = re.sub(r"[^a-z0-9]+", "-", spec.lower()).strip("-")
    root = Path("/dev/shm/loom_exp005_t11") / slug
    shutil.rmtree(root, ignore_errors=True)
    root.mkdir(parents=True)

    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        skip = ("./results", "./.git", "./.direnv", "./experiments")
        tar.add(ROOT, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
    buf.seek(0)
    with tarfile.open(fileobj=buf) as tar:
        tar.extractall(root, filter="fully_trusted")

    # Instrument local_fixpoint.typ so each edit `e` mutates SP `(e-1) % S` with unique dur `+ e`
    gen = root / TEST_DIR / "local_fixpoint.typ"
    g = gen.read_text(encoding="utf-8")
    old_imp = '#import "../common.typ" as cm\n'
    old_push = 'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))'
    assert g.count(old_imp) == 1 and g.count(old_push) == 1
    g = g.replace(old_imp, old_imp + '#import "bump.typ": target-sp, bump-val\n')
    g = g.replace(
        old_push,
        'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, '
        'dur: if i == target-sp and l == 0 and j == 0 { dur + bump-val } else { dur }, deps: deps))',
    )
    gen.write_text(g, encoding="utf-8")

    bump = root / TEST_DIR / "bump.typ"
    bump.write_text("#let target-sp = -1\n#let bump-val = 0\n", encoding="utf-8")

    parts = spec.split(":")
    if parts[0] == "typst":
        entry = root / TEST_DIR / "state.typ"
    else:
        entry = root / "results" / "exp005_runner.typ"
        entry.parent.mkdir(parents=True, exist_ok=True)
        entry.write_text(RUNNER.format(path=f"engines/{parts[1]}", test=TEST_DIR), encoding="utf-8")

    return root, bump, entry


def run_t11_ram_curve(typst: str, spec: str, S: int = 80, edits: int = 22) -> dict:
    print(f"\n=== Part C: Test 11 (S={S}, links=0.3) 22-edit RAM curve: {spec} ===")
    root, bump, entry = prepare_t11_copy(spec)
    log_path = root / "watch.log"

    parts = spec.split(":")
    knobs = {
        "subprojects": S,
        "links": "0.3",
        "link-dir": "back",
    }
    if parts[0] == "typst":
        knobs["granularity"] = parts[1]
    else:
        knobs["mode"] = parts[2]

    cmd = pin() + [
        typst, "watch", "--root", str(root), "--ignore-system-fonts",
        "--creation-timestamp", TIMESTAMP, *input_args(knobs),
        str(entry), str(root / "out.pdf"),
    ]

    def write_edit(e: int, retry: int = 0):
        sp = (e - 1) % S
        bump.write_text(f"#let target-sp = {sp}\n#let bump-val = {e}\n#let _r = {retry}\n", encoding="utf-8")

    points = []
    try:
        with open(log_path, "w", encoding="utf-8") as log:
            proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
            try:
                t0 = wait_compile(log_path, 1)
                time.sleep(0.35)
                m0 = read_proc_mem(proc.pid)
                points.append({"edit": 0, "sp": -1, "ms": t0, **m0})
                print(f"  edit  0 (init): {t0:7.1f} ms | VmRSS={m0.get('VmRSS'):6.1f} MiB | VmHWM={m0.get('VmHWM'):6.1f} MiB")

                for e in range(1, edits + 1):
                    write_edit(e)
                    ms = wait_compile(log_path, e + 1, rewrite_fn=lambda r, v=e: write_edit(v, r))
                    time.sleep(0.18)
                    mem = read_proc_mem(proc.pid)
                    points.append({"edit": e, "sp": (e - 1) % S, "ms": ms, **mem})
                    if e in (1, 5, 9, 10, 11, 12, 15, 18, 22):
                        print(f"  edit {e:2d} (SP{(e-1)%S:2d}): {ms:7.1f} ms | VmRSS={mem.get('VmRSS'):6.1f} MiB | VmHWM={mem.get('VmHWM'):6.1f} MiB")
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
    finally:
        shutil.rmtree(root, ignore_errors=True)

    return {"spec": spec, "S": S, "edits": edits, "points": points}


def main():
    typst = find_typst()
    out = {}
    out["eviction_cliff"] = run_eviction_cliff_probe(typst)
    out["pure_ram_plateau"] = run_pure_ram_plateau(typst, edits=22)
    out["t11_curves"] = {}
    for spec in ("loom:comemo-scope:scope", "loom:escalating:local", "typst:document"):
        out["t11_curves"][spec] = run_t11_ram_curve(typst, spec, S=80, edits=22)

    out_path = OUT_DIR / "eviction_ram_results.json"
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"\nSaved -> {out_path}")


if __name__ == "__main__":
    main()
