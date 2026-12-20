#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [benchmark]
#  Section : Kapitel 7, Anhang D.4
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Verschränkte Hauptmessreihe (Abedi & Brecht) über alle Engines und Testdokumente (mit/ohne --timings).

Usage: taskset -c 0-2 python3 scripts/bench_first_compile.py [--suite engines|typst-state] [--runs 41]
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import io
import json
import os
import platform
import random
import re
import shutil
import subprocess
import sys
import tarfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT
TIMESTAMP = "1700000000"

SMALL_TESTS = [
    "01_showcase", "02_static_pruning", "03_dense_motifs", "04_deep_nesting", "05_invoice_pro",
    "08_fixpoint_relaxation", "09_fixpoint_dag", "10_fixpoint_complex_layout",
]
LARGE_TESTS = ["06_generator", "07_realistic_generator"]
TEST11 = "11_local_fixpoint"
FIXED_COST_TEST = "00_ein_wort"
LARGE = set(LARGE_TESTS) | {TEST11}

# variant -> engine directory below code/engines/
VARIANT_ENGINE = {
    "cr": "current-release",
    "rm": "remeasure",
    "st": "state-tree",
    "esc": "escalating",
    "st-unique": "state-tree",
    "rm-copy": "remeasure",
    "esc-copy": "escalating",
}

MAIN_VARIANTS = ["cr", "rm", "st", "esc", "rm-copy", "esc-copy"]
UNIQUE_TESTS = ["02_static_pruning", "03_dense_motifs", "05_invoice_pro"]

# Phase functions (thesis Tab. engine-varianten), file relative to code/.
PHASE_FUNCS = {
    "current-release": [("engines/current-release/engine.typ", "intertwine")],
    "remeasure": [("engines/remeasure/engine.typ", f) for f in ("preprocess", "measure-level", "construct")],
    "state-tree": [("engines/state-tree/engine.typ", "preprocess"), ("pipeline/state-tree.typ", "eval-level"),
                   ("pipeline/transducer.typ", "prune-level"), ("pipeline/state-tree.typ", "eval-pruned"),
                   ("pipeline/state-tree.typ", "complete"), ("pipeline/state-tree.typ", "construct")],
    "escalating": [("engines/escalating/engine.typ", f)
                   for f in ("preprocess", "eval-fresh", "eval-full", "eval-partial", "complete", "construct")],
}

FIXED_COST_DOC = """// Fixed costs: load the engine and weave one word (code/scripts/interleaved_series.py)
#import "../../active_engine.typ": weave
#weave[Wort]
"""


# --------------------------------------------------------------------------- copies

def patch_unique_paths(bench: Path) -> None:
    """state-tree: write the relative id before the scope call (eval-level, eval-pruned, complete)."""
    path = bench / "pipeline" / "state-tree.typ"
    src = path.read_text(encoding="utf-8")
    rx = re.compile(r"^( +)let c = if node\.scope == none \{ ctx \} else \{ tracker\.eval-scope\(node\.scope, ctx\) \}\n"
                    r"\1c\.sys\.insert\(\"relative-id\", i\)\n", re.M)
    new, n = rx.subn(lambda m: (f"{m.group(1)}let c = ctx\n"
                                f"{m.group(1)}c.sys.insert(\"relative-id\", i)\n"
                                f"{m.group(1)}if node.scope != none {{ c = tracker.eval-scope(node.scope, c) }}\n"
                                f"{m.group(1)}c.sys.insert(\"relative-id\", i)\n"), src)
    assert n == 3, f"unique paths: expected 3 scope calls in pipeline/state-tree.typ, found {n}"
    path.write_text(new, encoding="utf-8")


def patch_comment_line(bench: Path) -> None:
    """remeasure: one comment line at the top of engines/remeasure/engine.typ."""
    path = bench / "engines" / "remeasure" / "engine.typ"
    path.write_text("// Copy with one additional comment line (sensitivity to the source layout)\n"
                    + path.read_text(encoding="utf-8"), encoding="utf-8")


def patch_unused_statement(bench: Path) -> None:
    """escalating: `let unused = 1` at the start of eval-full."""
    path = bench / "engines" / "escalating" / "engine.typ"
    src = path.read_text(encoding="utf-8")
    rx = re.compile(r"(#let eval-full\((?:.|\n)*?\n\) = \{\n)")
    new, n = rx.subn(lambda m: m.group(1) + "  let unused = 1\n", src, count=1)
    assert n == 1, "eval-full not found"
    path.write_text(new, encoding="utf-8")


PATCHES = {"st-unique": patch_unique_paths, "rm-copy": patch_comment_line, "esc-copy": patch_unused_statement}


def make_copy(out: Path, variant: str) -> Path:
    root = out / "copies" / variant
    shutil.rmtree(root, ignore_errors=True)
    root.mkdir(parents=True)
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        skip = ("./results", "./.git", "./.direnv", "./experiments")
        tar.add(BENCH, arcname=".", filter=lambda t: None if t.name.startswith(skip) else t)
    buf.seek(0)
    with tarfile.open(fileobj=buf) as tar:
        tar.extractall(root, filter="fully_trusted")
    bench = root
    engine = VARIANT_ENGINE[variant]
    assert (bench / "engines" / engine / "setup.typ").is_file(), f"engine {engine} not found"
    ae = bench / "active_engine.typ"
    s, n = re.subn(r"engines/[A-Za-z0-9-]+/setup\.typ", f"engines/{engine}/setup.typ",
                   ae.read_text(encoding="utf-8"))
    assert n == 2, "active_engine.typ: unexpected format"
    ae.write_text(s, encoding="utf-8")
    if variant in PATCHES:
        PATCHES[variant](bench)
    fixed = bench / "tests" / FIXED_COST_TEST
    fixed.mkdir(parents=True, exist_ok=True)
    (fixed / "main.typ").write_text(FIXED_COST_DOC, encoding="utf-8")
    return root


def phase_lines(root: Path, engine: str) -> list[dict]:
    """Definition lines of the phase functions in a copy (trace events carry them)."""
    out = []
    for rel, name in PHASE_FUNCS[engine]:
        lines = (root / rel).read_text(encoding="utf-8").splitlines()
        hits = [i + 1 for i, line in enumerate(lines) if line.startswith(f"#let {name}(")]
        assert len(hits) == 1, f"{rel}: #let {name}( found {len(hits)} times"
        out.append({"file": f"/{rel}", "line": hits[0], "name": name})
    return out


# --------------------------------------------------------------------------- items

def build_items(tests: list[str]) -> list[dict]:
    items = []
    for part in ("T", "N"):
        for test in tests:
            if test == TEST11:
                for v in MAIN_VARIANTS:
                    items.append(dict(part=part, test=test, variant=v, mode="global", inputs={"mode": "global"}))
                for v in ("esc", "esc-copy"):
                    items.append(dict(part=part, test=test, variant=v, mode="local", inputs={"mode": "local"}))
                items.append(dict(part=part, test=test, variant="esc", mode="local-off",
                                  inputs={"mode": "local", "escalation": "off"}))
            else:
                for v in MAIN_VARIANTS:
                    items.append(dict(part=part, test=test, variant=v, mode="", inputs={}))
        if part == "T":
            for test in UNIQUE_TESTS:
                if test in tests:
                    items.append(dict(part=part, test=test, variant="st-unique", mode="", inputs={}))
        else:
            for v in ("cr", "rm", "st", "esc"):
                items.append(dict(part=part, test=FIXED_COST_TEST, variant=v, mode="", inputs={}))
    for it in items:
        it["key"] = f"{it['part']}|{it['test']}|{it['variant']}|{it['mode']}"
    return items


LINK_CONFIGS = {"none": {}, "back": {"links": "0.5"}, "forward": {"links": "0.5", "link-dir": "forward"}}


def build_typst_state_items() -> list[dict]:
    items = []
    for conf, knobs in LINK_CONFIGS.items():
        group = f"{TEST11}|{conf}"
        items.append(dict(part="N", test=TEST11, variant="st", mode=f"loom-global-{conf}",
                          inputs={**knobs, "mode": "global"}, pdf_group=group))
        items.append(dict(part="N", test=TEST11, variant="esc", mode=f"loom-local-{conf}",
                          inputs={**knobs, "mode": "local"}, pdf_group=group))
        for gran in ("subproject", "document"):
            items.append(dict(part="N", test=TEST11, variant="st", mode=f"typst-{gran}-{conf}",
                              inputs={**knobs, "granularity": gran}, entry="state.typ", pdf_group=group))
    for it in items:
        it["key"] = f"{it['part']}|{it['test']}|{it['variant']}|{it['mode']}"
    return items


def items_for_run(items: list[dict], run: int, large_every: int, seed: int) -> list[dict]:
    take_large = run == 0 or (run - 1) % large_every == 0
    sel = [it for it in items if take_large or it["test"] not in LARGE]
    rng = random.Random(seed * 1000 + run)
    rng.shuffle(sel)
    return sel


# --------------------------------------------------------------------------- measurement

def clk_ms() -> float:
    return 1000.0 / os.sysconf("SC_CLK_TCK")


def cpu_stat(core: int) -> list[int]:
    with open("/proc/stat") as f:
        for line in f:
            if line.startswith(f"cpu{core} "):
                return [int(x) for x in line.split()[1:]]
    raise RuntimeError(f"cpu{core} not in /proc/stat")


def parse_cpu_list(s: str) -> set[int]:
    out = set()
    for part in s.strip().split(","):
        if "-" in part:
            a, b = part.split("-")
            out.update(range(int(a), int(b) + 1))
        elif part:
            out.add(int(part))
    return out


def other_typst_on(core: int, exclude: set[int]) -> list[int]:
    pids = []
    for d in os.listdir("/proc"):
        if not d.isdigit() or int(d) in exclude:
            continue
        try:
            if Path(f"/proc/{d}/comm").read_text().strip() != "typst":
                continue
            status = Path(f"/proc/{d}/status").read_text()
        except OSError:
            continue
        m = re.search(r"^Cpus_allowed_list:\s*(\S+)", status, re.M)
        if m and core in parse_cpu_list(m.group(1)):
            pids.append(int(d))
    return pids


def compile_once(typst: str, root: Path, item: dict, core: int, shm: Path, trace: Path | None) -> dict:
    entry = root / "tests" / item["test"] / item.get("entry", "main.typ")
    pdf = shm / "out.pdf"
    err_path = shm / "stderr.txt"
    cmd = ["taskset", "-c", str(core), typst, "compile", "--root", str(root), "--ignore-system-fonts",
           "--creation-timestamp", TIMESTAMP]
    if trace is not None:
        cmd += ["--timings", str(trace)]
    for k, v in item["inputs"].items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(pdf)]
    others_before = other_typst_on(core, {os.getpid()})
    load = Path("/proc/loadavg").read_text().split()[:3]
    s0 = cpu_stat(core)
    started = time.time()
    t0 = time.perf_counter()
    with open(err_path, "wb") as err:
        proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=err)
        _, status, ru = os.wait4(proc.pid, 0)
    wall = (time.perf_counter() - t0) * 1000
    s1 = cpu_stat(core)
    others_after = other_typst_on(core, {os.getpid()})
    proc.returncode = os.waitstatus_to_exitcode(status)
    d = [b - a for a, b in zip(s0, s1)]
    # /proc/stat: user nice system idle iowait irq softirq steal guest guest_nice
    busy = (d[0] + d[1] + d[2] + d[5] + d[6]) * clk_ms()
    steal = d[7] * clk_ms() if len(d) > 7 else 0.0
    cpu = (ru.ru_utime + ru.ru_stime) * 1000
    rec = {
        "rc": proc.returncode, "started": round(started, 3), "wall_ms": round(wall, 3),
        "utime_ms": round(ru.ru_utime * 1000, 3), "stime_ms": round(ru.ru_stime * 1000, 3),
        "cpu_ms": round(cpu, 3), "maxrss_kib": ru.ru_maxrss, "minflt": ru.ru_minflt, "majflt": ru.ru_majflt,
        "nvcsw": ru.ru_nvcsw, "nivcsw": ru.ru_nivcsw,
        "core_busy_ms": round(busy, 1), "core_steal_ms": round(steal, 1),
        "other_typst": sorted(set(others_before) | set(others_after)),
        "loadavg": load,
    }
    reasons = []
    if rec["other_typst"]:
        reasons.append("other typst process on the core")
    if busy > cpu + 50 + 0.05 * cpu:
        reasons.append("core busy beyond own CPU time")
    if steal > 20 + 0.02 * wall:
        reasons.append("steal time")
    rec["disturbed"] = reasons
    if proc.returncode == 0:
        rec["pdf_sha256"] = hashlib.sha256(pdf.read_bytes()).hexdigest()
    else:
        rec["stderr"] = err_path.read_text(errors="replace")[-2000:]
    warn = err_path.read_text(errors="replace") if proc.returncode == 0 else ""
    if warn.strip():
        rec["warnings"] = warn[-500:]
    pdf.unlink(missing_ok=True)
    return rec


# --------------------------------------------------------------------------- environment

def run_text(cmd: list[str]) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, check=False).stdout.strip()
    except OSError as e:
        return f"error: {e}"


def environment(typst: str, args) -> dict:
    meminfo = Path("/proc/meminfo").read_text()
    lscpu = run_text(["lscpu"])
    env = {
        "date": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "hostname": platform.node(),
        "kernel": platform.release(),
        "kernel_version": platform.version(),
        "machine": platform.machine(),
        "cmdline": Path("/proc/cmdline").read_text().strip(),
        "lscpu": lscpu,
        "mem_total_kib": int(re.search(r"MemTotal:\s+(\d+)", meminfo).group(1)),
        "swap_total_kib": int(re.search(r"SwapTotal:\s+(\d+)", meminfo).group(1)),
        "thp_enabled": run_text(["cat", "/sys/kernel/mm/transparent_hugepage/enabled"]),
        "page_reporting_order": run_text(["cat", "/sys/module/page_reporting/parameters/page_reporting_order"]),
        "virtio_drivers": sorted(os.listdir("/sys/bus/virtio/drivers")) if Path("/sys/bus/virtio/drivers").is_dir() else [],
        "typst": run_text([typst, "--version"]),
        "typst_path": typst,
        "python": sys.version,
        "python_executable": sys.executable,
        "in_nix_shell": os.environ.get("IN_NIX_SHELL", ""),
        "git_commit": run_text(["git", "-C", str(ROOT), "rev-parse", "HEAD"]),
        "git_status": run_text(["git", "-C", str(ROOT), "status", "--porcelain", "--", "code"]),
        "flake_lock_nixpkgs": json.loads((ROOT / "flake.lock").read_text())["nodes"]["nixpkgs"]["locked"]["rev"],
        "core": args.core,
        "driver_affinity": sorted(os.sched_getaffinity(0)),
        "clk_tck": os.sysconf("SC_CLK_TCK"),
        "args": vars(args),
    }
    return env


# --------------------------------------------------------------------------- main

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--out", type=Path, default=None, help="output directory (default code/results/series/<date>)")
    ap.add_argument("--runs", type=int, default=41, help="measured runs after the warm-up run (default 41)")
    ap.add_argument("--large-every", type=int, default=4,
                    help="the large items (06, 07, 11) run in runs 1, 1+k, 1+2k, ... (default 4)")
    ap.add_argument("--tests", nargs="+", default=SMALL_TESTS + LARGE_TESTS + [TEST11])
    ap.add_argument("--core", type=int, default=3)
    ap.add_argument("--seed", type=int, default=20261023)
    ap.add_argument("--attempts", type=int, default=5, help="attempts per compile when disturbed (default 5)")
    ap.add_argument("--typst", default=shutil.which("typst"))
    ap.add_argument("--zstd", default=shutil.which("zstd"))
    ap.add_argument("--resume", action="store_true", help="continue a series in --out (skips recorded compiles)")
    ap.add_argument("--suite", choices=["engines", "typst-state"], default="engines",
                    help="engines: all engines on all tests (default); typst-state: benchmark 11 in Loom and Typst")
    args = ap.parse_args()
    if not args.typst:
        sys.exit("error: typst not found")
    if not args.zstd:
        sys.exit("error: zstd not found (nix shell --inputs-from . nixpkgs#zstd, or --zstd PATH)")
    if args.core in os.sched_getaffinity(0):
        print(f"warning: the driver may run on the measuring core {args.core}; "
              f"start it with taskset -c <other cores>", file=sys.stderr)

    out = args.out or (BENCH / "results" / "series" / dt.date.today().isoformat())
    out = out.resolve()
    raw_path = out / "raw.jsonl"
    done = set()
    if args.resume:
        if raw_path.exists():
            for line in raw_path.read_text().splitlines():
                r = json.loads(line)
                if r.get("final"):
                    done.add((r["run"], r["key"]))
    else:
        if raw_path.exists():
            sys.exit(f"error: {raw_path} exists (use --resume or another --out)")
        out.mkdir(parents=True, exist_ok=True)

    shm = Path("/dev/shm") / f"series_{os.getpid()}"
    shm.mkdir(parents=True, exist_ok=True)
    traces = out / "traces"
    traces.mkdir(parents=True, exist_ok=True)

    items = {"engines": lambda: build_items([t for t in args.tests]),
             "typst-state": build_typst_state_items}[args.suite]()
    variants = sorted({it["variant"] for it in items})
    roots = {}
    vinfo = {}
    for v in variants:
        roots[v] = make_copy(out, v) if not (args.resume and (out / "copies" / v).is_dir()) else out / "copies" / v
        vinfo[v] = {"engine": VARIANT_ENGINE[v], "root": str(roots[v]),
                    "phase_functions": phase_lines(roots[v], VARIANT_ENGINE[v])}
    if not args.resume:
        (out / "variants.json").write_text(json.dumps(vinfo, indent=1), encoding="utf-8")
        (out / "environment.json").write_text(json.dumps(environment(args.typst, args), indent=1, default=str),
                                              encoding="utf-8")
        (out / "items.json").write_text(json.dumps(items, indent=1), encoding="utf-8")

    total = sum(len(items_for_run(items, r, args.large_every, args.seed)) for r in range(args.runs + 1))
    count = len(done)
    t_start = time.time()
    print(f"series in {out}: {len(items)} items, runs 0..{args.runs} (run 0 warm-up), {total} compiles, "
          f"core {args.core}", flush=True)
    with open(raw_path, "a") as raw:
        for run in range(args.runs + 1):
            order = items_for_run(items, run, args.large_every, args.seed)
            for pos, it in enumerate(order):
                if (run, it["key"]) in done:
                    continue
                for attempt in range(1, args.attempts + 1):
                    trace = shm / "trace.json" if it["part"] == "T" else None
                    rec = compile_once(args.typst, roots[it["variant"]], it, args.core, shm, trace)
                    rec.update(run=run, pos=pos, key=it["key"], part=it["part"], test=it["test"],
                               variant=it["variant"], mode=it["mode"], attempt=attempt,
                               pdf_group=it.get("pdf_group", it["test"]))
                    final = (not rec["disturbed"]) or attempt == args.attempts or rec["rc"] != 0
                    rec["final"] = final
                    if trace is not None:
                        if final and rec["rc"] == 0:
                            name = f"r{run:02d}_{it['test']}_{it['variant']}_{it['mode'] or 'default'}.json.zst"
                            subprocess.run([args.zstd, "-1", "-q", "-f", "-T1", "--rm", str(trace), "-o",
                                            str(traces / name)], check=True)
                            rec["trace"] = name
                        else:
                            trace.unlink(missing_ok=True)
                    raw.write(json.dumps(rec) + "\n")
                    raw.flush()
                    if rec["rc"] != 0:
                        print(f"ERROR run {run} {it['key']}: {rec.get('stderr', '')[:300]}", flush=True)
                    if final:
                        break
                count += 1
                if count % 25 == 0 or pos == len(order) - 1:
                    el = time.time() - t_start
                    print(f"{dt.datetime.now():%H:%M:%S} run {run}/{args.runs} item {pos + 1}/{len(order)} "
                          f"compiles {count}/{total} elapsed {el / 60:.1f} min", flush=True)
    shutil.rmtree(shm, ignore_errors=True)
    (out / "DONE").write_text(dt.datetime.now().astimezone().isoformat(timespec="seconds") + "\n")
    print("DONE", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
