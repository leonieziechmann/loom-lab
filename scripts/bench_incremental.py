#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [benchmark]
#  Section : Abschnitt 7.3, Anhang D.4
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Misst inkrementelle Latenz und Speicher (VmHWM) unter typst watch (Text-/Signal-/End-Änderungen, Sweep 11S mit --suite reach).

Usage: taskset -c 0-2 python3 scripts/bench_incremental.py [--suite default|reach] [--smoke] --out DIR
"""

from __future__ import annotations

import argparse
import io
import json
import random
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT
TIMESTAMP = "1700000000"
WATCH_RX = re.compile(r"compiled (?:successfully|with warnings) in ([\d.]+)\s*(ms|s)\b")
ENGINES = {"cr": "current-release", "rm": "remeasure", "st": "state-tree", "esc": "escalating"}
TEST11 = "11_local_fixpoint"
REACH = [1, 2, 5, 10, 20, 40]

NOTE = "Hinweis #note.\n\n"

# test -> (edited file relative to the test directory, [(old, new), ...], kinds)
HOOKS: dict[str, tuple[str, list[tuple[str, str]], list[str]]] = {
    "01_showcase": ("main.typ", [
        ("#weave[\n", "#weave[\n  " + NOTE),
        ('#item("Documentation", price: 200, qty: 2)', '#item("Documentation", price: 200, qty: 2 + bump)'),
    ], ["text", "signal"]),
    "02_static_pruning": ("main.typ", [
        ("  = Annual Performance Report\n", "  = Annual Performance Report\n\n  " + NOTE),
        ("    (s + 1, (count: s + 1))",
         '    let s = if name == "sub-tracker-3" { s + bump } else { s }\n    (s + 1, (count: s + 1))'),
    ], ["text", "signal"]),
    "03_dense_motifs": ("main.typ", [
        ("  = Dense Motif Tree Benchmark\n", "  = Dense Motif Tree Benchmark\n\n  " + NOTE),
        ("#leaf(i * 2)", "#leaf(i * 2 + if g == 7 and i == 9 { bump } else { 0 })"),
    ], ["text", "signal"]),
    "04_deep_nesting": ("main.typ", [
        ("  = Deep Nesting Benchmark (Depth 20)\n", "  = Deep Nesting Benchmark (Depth 20)\n\n  " + NOTE),
        ("measure: (ctx, children) => (1, (level: level)),", "measure: (ctx, children) => (1 + bump, (level: level)),"),
    ], ["text", "signal"]),
    "05_invoice_pro": ("main.typ", [
        ("#signature()", "#signature()\n\n" + NOTE.strip() + "\n"),
        ("quantity: 12,", "quantity: 12 + bump,"),
    ], ["text", "signal"]),
    # 06/07: the edited file is the generator; cm.emit-bench passes bench.doc to weave, so the note is inside it
    "06_generator": ("generator.typ", [
        ("    par[Die folgenden Arbeitspakete", "    par[Hinweis #note.],\n    par[Die folgenden Arbeitspakete"),
        # qty of the first counted row of top package "1": the row is generated again from the same RNG state
        ("let gen-row(s, sc) = {", "let gen-row(s, sc, bump: 0) = {"),
        ("qty: hrs, price: none, level: level)", "qty: hrs + bump, price: none, level: level)"),
        ("qty: q, price: cm.round-to(p, 50), level: none)", "qty: q + bump, price: cm.round-to(p, 50), level: none)"),
        ("    for _ in range(rows) {\n      let (s2, row) = gen-row(s, isc)",
         "    let bumped = false\n    for _ in range(rows) {\n      let (s2, row) = gen-row(s, isc)\n"
         "      if id == \"1\" and row.counted and not bumped { (s2, row) = gen-row(s, isc, bump: bump); bumped = true }"),
    ], ["text", "signal"]),
    "07_realistic_generator": ("realistic_generator.typ", [
        ("      Garnituren nach Belieben gehen nicht in die Kalkulation ein.\n    ]",
         "      Garnituren nach Belieben gehen nicht in die Kalkulation ein.\n    ]\n    #par[Hinweis #note.]"),
        # duration of the first step of recipe 1.1
        ("    let (s2, steps, a, u) = gen-steps(s, gc2, pool, calc.max(4, quota - used))",
         "    let (s2, steps, a, u) = gen-steps(s, if rid == \"1.1\" { gc2 + (bump: bump) } else { gc2 }, pool, "
         "calc.max(4, quota - used))"),
        ("      let (s2, node, a, u) = gen-step(s, gc, pool)",
         "      let (s2, node, a, u) = gen-step(s, if nodes.len() == 0 { gc } else { gc + (bump: 0) }, pool)"),
        ("    (s, t) = cm.rand-pick(s, _times)", "    (s, t) = cm.rand-pick(s, _times)\n    t += gc.at(\"bump\", default: 0)"),
    ], ["text", "signal"]),
    "08_fixpoint_relaxation": ("main.typ", [
        ("Target Total Budget: #target-budget pt", "Target Total Budget: #target-budget pt\n\n  Hinweis #note."),
        ("ideal-size: 150,", "ideal-size: 150 + bump,"),
    ], ["text", "signal"]),
    "09_fixpoint_dag": ("main.typ", [
        ("= Software Engineering Sprint Schedule (DAG Fixpoint)",
         "= Software Engineering Sprint Schedule (DAG Fixpoint)\n\n  Hinweis #note."),
        ('"System Architecture & API Specs", duration: 4,', '"System Architecture & API Specs", duration: 4 + bump,'),
    ], ["text", "signal"]),
    "10_fixpoint_complex_layout": ("main.typ", [
        ("= Global Cloud Infrastructure Equilibrium & Thermals",
         "= Global Cloud Infrastructure Equilibrium & Thermals\n\n  Hinweis #note."),
        ('metric-sensor("e1-net", 45.0, 5.0)', 'metric-sensor("e1-net", 45.0 + bump, 5.0)'),
    ], ["text", "signal"]),
}

# benchmark 11: hooks in the generator (subproject i, level l, task j; depth = last level)
HOOKS11 = [
    ('#import "../common.typ" as cm\n',
     '#import "../common.typ" as cm\n#import "bump.typ": bump, note, shift, reach\n'),
    ('tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, dur: dur, deps: deps))',
     'tasks.push((id: str(l + 1) + "." + str(j + 1), name: act, '
     'dur: if i == 0 and l == 0 and j == 0 { dur + bump } '
     'else if i < reach and l == depth { dur + shift } else { dur }, deps: deps))'),
    ('out.push((id: "TP " + str(i + 1), name: topic, depth: depth, desc: desc, levels: levels))',
     'out.push((id: "TP " + str(i + 1), name: topic, depth: depth, '
     'desc: if i == 0 { desc + " Hinweis " + str(note) + "." } else { desc }, levels: levels))'),
]


def sidecar(note=0, bump=0, shift=0, reach=1) -> str:
    return f"#let note = {note}\n#let bump = {bump}\n#let shift = {shift}\n#let reach = {reach}\n"


def make_copy(out: Path, slug: str, engine: str, test: str) -> tuple[Path, Path, Path]:
    """Private copy of the submission with the engine and hooks; returns (root, entry, bump.typ)."""
    root = out / "copies" / slug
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
    ae = bench / "active_engine.typ"
    s, n = re.subn(r"(?:engines|prototypes)/[A-Za-z0-9-]+/setup\.typ", f"engines/{engine}/setup.typ",
                   ae.read_text(encoding="utf-8"))
    assert n == 2, "active_engine.typ: unexpected format"
    ae.write_text(s, encoding="utf-8")
    tdir = bench / "tests" / test
    if test == TEST11:
        path, reps = tdir / "local_fixpoint.typ", HOOKS11
    else:
        rel, reps, _ = HOOKS[test]
        path = tdir / rel
    src = path.read_text(encoding="utf-8")
    if test != TEST11:
        # sidecar import after the first import line of the edited file
        ls = src.splitlines(keepends=True)
        first = next(i for i, line in enumerate(ls) if line.startswith("#import"))
        ls.insert(first + 1, '#import "bump.typ": bump, note\n')
        src = "".join(ls)
    for old, new in reps:
        assert src.count(old) == 1, f"{test}: {old!r} found {src.count(old)} times"
        src = src.replace(old, new)
    path.write_text(src, encoding="utf-8")
    side = path.parent / "bump.typ"
    side.write_text(sidecar(), encoding="utf-8")
    return root, tdir / "main.typ", side


def vm(pid: int) -> dict:
    out = {}
    try:
        for line in Path(f"/proc/{pid}/status").read_text().splitlines():
            if line.startswith(("VmHWM:", "VmRSS:")):
                k, v = line.split(":")
                out[k] = round(int(v.split()[0]) / 1024, 1)
    except OSError:
        pass
    return out


def run_item(typst: str, out: Path, item: dict, rounds: int, core: int) -> dict:
    root, entry, side = make_copy(out, item["slug"], ENGINES[item["engine"]], item["test"])
    args = []
    for k, v in item.get("inputs", {}).items():
        args += ["--input", f"{k}={v}"]
    log_path = root / "watch.log"
    cmd = ["taskset", "-c", str(core), typst, "watch", "--root", str(root), "--ignore-system-fonts",
           "--creation-timestamp", TIMESTAMP, *args, str(entry), str(root / "out.pdf")]
    rec = dict(item)
    with open(log_path, "w") as log:
        proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)

        def wait_for(n: int, timeout: float = 900) -> float:
            t0 = time.time()
            while time.time() - t0 < timeout:
                text = log_path.read_text()
                ts = [float(x) * (1000 if u == "s" else 1) for x, u in WATCH_RX.findall(text)]
                if len(ts) >= n:
                    return ts[n - 1]
                if re.search(r"^error", text, re.M):
                    raise RuntimeError(f"{item['slug']}: {text[-3000:]}")
                time.sleep(0.02)
            raise RuntimeError(f"{item['slug']}: no compile #{n}")

        try:
            rec["initial"] = wait_for(1)
            time.sleep(0.5)
            rec["mem_initial"] = vm(proc.pid)
            state = dict(note=0, bump=0, shift=0, reach=1)
            n = 1
            if item["suite"] == "reach":
                rec["reach"] = {}
                for k in REACH:
                    vals = []
                    for _ in range(rounds):
                        time.sleep(0.3)
                        state["shift"] += 1
                        state["reach"] = k
                        side.write_text(sidecar(**state), encoding="utf-8")
                        n += 1
                        vals.append(wait_for(n))
                    rec["reach"][str(k)] = {"median": statistics.median(vals), "werte": vals}
            else:
                for kind in item["kinds"]:
                    rec[kind] = []
                for _ in range(rounds):
                    for kind in item["kinds"]:
                        time.sleep(0.3)
                        state[{"text": "note", "signal": "bump", "end": "shift"}[kind]] += 1
                        side.write_text(sidecar(**state), encoding="utf-8")
                        n += 1
                        rec[kind].append(wait_for(n))
                for kind in item["kinds"]:
                    rec[kind] = {"median": statistics.median(rec[kind]), "werte": rec[kind]}
            time.sleep(0.5)
            rec["mem_final"] = vm(proc.pid)
            rec["warnings"] = "warning" in log_path.read_text()
        finally:
            proc.terminate()
            proc.wait()
    shutil.rmtree(root, ignore_errors=True)
    return rec


def validate(typst: str, out: Path, tests: list[str]) -> int:
    """Every edit must change the PDF; computed values must still match the expected ones."""
    import hashlib
    bad = 0
    for test in tests:
        root, entry, side = make_copy(out, f"validate-{test}", "state-tree", test)
        inputs = ["--input", "mode=global"] if test == TEST11 else []
        hashes, checks = {}, {}
        variants = {"basis": {}, "text": {"note": 1}, "signal": {"bump": 1}}
        if test == TEST11:
            variants["end"] = {"shift": 1}
        for name, kw in variants.items():
            side.write_text(sidecar(**kw), encoding="utf-8")
            pdf = root / f"{name}.pdf"
            p = subprocess.run([typst, "compile", "--root", str(root), "--ignore-system-fonts", "--creation-timestamp",
                                TIMESTAMP, *inputs, str(entry), str(pdf)], capture_output=True, text=True)
            if p.returncode != 0:
                print(f"{test} {name}: ERROR {p.stderr[-800:]}")
                bad += 1
                continue
            hashes[name] = hashlib.sha256(pdf.read_bytes()).hexdigest()[:12]
            q = subprocess.run([typst, "query", "--root", str(root), *inputs, str(entry), "<bench-actual>"],
                               capture_output=True, text=True)
            e = subprocess.run([typst, "query", "--root", str(root), *inputs, str(entry), "<bench-expected>"],
                               capture_output=True, text=True)
            if q.returncode == 0 and e.returncode == 0 and json.loads(e.stdout):
                act = json.loads(q.stdout)[0]["value"]
                ign = ("meta", "elements")
                exp = {k: v for k, v in json.loads(e.stdout)[0]["value"].items() if k not in ign}
                act = {k: v for k, v in act.items() if k not in ign}
                checks[name] = act == exp
        distinct = len(set(hashes.values())) == len(hashes) == len(variants)
        ok = distinct and all(checks.values())
        bad += 0 if ok else 1
        print(f"{test:<28} {'ok ' if ok else 'BAD'} pdf {hashes} expected {checks or '-'}")
        shutil.rmtree(root, ignore_errors=True)
    return 1 if bad else 0


def build_items(suite: str, tests: list[str]) -> list[dict]:
    items = []
    if suite == "reach":
        for eng, mode in (("cr", "global"), ("st", "global"), ("esc", "local")):
            items.append(dict(suite="reach", test=TEST11, engine=eng, mode=mode, inputs={"mode": mode},
                              slug=f"reach-{eng}-{mode}"))
        return items
    for test in tests:
        if test == TEST11:
            for eng in ("cr", "rm", "st"):
                items.append(dict(suite="m1", test=test, engine=eng, mode="global", inputs={"mode": "global"},
                                  kinds=["text", "signal", "end"], slug=f"{test}-{eng}-global"))
            items.append(dict(suite="m1", test=test, engine="esc", mode="local", inputs={"mode": "local"},
                              kinds=["text", "signal", "end"], slug=f"{test}-esc-local"))
            items.append(dict(suite="m1", test=test, engine="esc", mode="local-off",
                              inputs={"mode": "local", "escalation": "off"},
                              kinds=["text", "signal", "end"], slug=f"{test}-esc-local-off"))
        else:
            for eng in ("cr", "rm", "st"):
                items.append(dict(suite="m1", test=test, engine=eng, mode="", kinds=HOOKS[test][2],
                                  slug=f"{test}-{eng}"))
    return items


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--out", type=Path, default=BENCH / "results" / "incremental")
    ap.add_argument("--suite", choices=["m1", "reach"], default="m1")
    ap.add_argument("--tests", nargs="+", default=list(HOOKS) + [TEST11])
    ap.add_argument("--rounds", type=int, default=11)
    ap.add_argument("--core", type=int, default=3)
    ap.add_argument("--seed", type=int, default=20261101)
    ap.add_argument("--typst", default=shutil.which("typst"))
    ap.add_argument("--smoke", action="store_true", help="01 and 03, two rounds")
    ap.add_argument("--validate", action="store_true", help="check that every edit changes the PDF and stays correct")
    args = ap.parse_args()
    if not args.typst:
        sys.exit("error: typst not found")
    if args.smoke:
        args.tests, args.rounds = ["01_showcase", "03_dense_motifs"], 2
    args.out.mkdir(parents=True, exist_ok=True)
    if args.validate:
        return validate(args.typst, args.out, args.tests)
    items = build_items(args.suite, args.tests)
    random.Random(args.seed).shuffle(items)
    report = args.out / ("incremental.json" if args.suite == "m1" else "reach.json")
    results = json.loads(report.read_text()) if report.exists() else []
    done = {r["slug"] for r in results}
    for item in items:
        if item["slug"] in done:
            continue
        t0 = time.time()
        rec = run_item(args.typst, args.out, item, args.rounds, args.core)
        rec["dauer_s"] = round(time.time() - t0, 1)
        results.append(rec)
        report.write_text(json.dumps(results, indent=1, ensure_ascii=False), encoding="utf-8")
        if item["suite"] == "reach":
            cols = " ".join(f"{k}:{rec['reach'][str(k)]['median']:.0f}" for k in REACH)
        else:
            cols = " ".join(f"{k} {rec[k]['median']:.0f}" for k in item["kinds"])
        print(f"{item['slug']:<34} first {rec['initial']:7.0f} ms  {cols}  "
              f"HWM {rec['mem_initial'].get('VmHWM')} -> {rec['mem_final'].get('VmHWM')} MiB  ({rec['dauer_s']} s)",
              flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
