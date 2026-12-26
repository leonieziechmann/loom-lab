#!/usr/bin/env python3
"""
Exp 011 · Grand Apples-to-Apples Head-to-Head Benchmark on FULL Real Test 11
(with full tables, paragraphs, layout & PDF export!)

Compares:
  - `v0.1.1`  (`engines/current-release`)
  - `v1`      (`engines/escalating`, mode=local)
  - `v2`      (`engines/comemo-scope`, mode=scope)
  - `state`   (`tests/11_local_fixpoint/state.typ`, granularity=document)
  - `v3`      (`engines/loom-v3/`, 1-Pass WCC-Merkle Reordering)

Part 1: Clean Cold Compile (3x interleaved medians, NO --timings) + SHA-256 PDF parity
        + `--timings` Weave/Layout/PDF split across 5 real Test-11 scenarios!
Part 2: Real Live `typst watch` on FULL Test 11 (`S=160, links=0.3, forward`) for
        `v2 (comemo-scope)` vs. `state (typst:document)` vs. `v3 (engines/loom-v3)`
        including Peak RAM (`VmHWM`)!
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


def make_runner(td: Path, engine_name: str) -> Path:
    """Creates an isolated runner for `v0.1.1` / `v1` / `v2` without touching `active_engine.typ`!"""
    r = td / f"run_{engine_name}.typ"
    if engine_name == "v0.1.1":
        eng_import = '../../../engines/current-release/setup.typ'
        mode = "global"
    elif engine_name == "v1":
        eng_import = '../../../engines/escalating/setup.typ'
        mode = "local"
    elif engine_name == "v2":
        eng_import = '../../../engines/comemo-scope/setup.typ'
        mode = "scope"
    else:
        raise ValueError(engine_name)
    r.write_text(
        f'#import "{eng_import}": construct-loom\n'
        f'#let default-loom = construct-loom(<bench-suite>)\n'
        f'#let weave = default-loom.weave\n'
        f'#import "../../../tests/11_local_fixpoint/local_fixpoint.typ": render-bench\n'
        f'#render-bench(default-loom, weave, defaults: (mode: "{mode}"))\n',
        encoding="utf-8",
    )
    return r


def compile_clean(entry: Path, root: Path, inputs: dict, out_pdf: Path):
    cmd = ["typst", "compile", "--root", str(root), "--ignore-system-fonts", "--creation-timestamp", TS]
    for k, v in inputs.items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(out_pdf)]
    t0 = time.perf_counter()
    res = subprocess.run(cmd, capture_output=True, text=True)
    dt = (time.perf_counter() - t0) * 1000.0
    if res.returncode != 0:
        raise RuntimeError(f"Compile failed ({entry.name}):\n{res.stderr}")
    return dt, hashlib.sha256(out_pdf.read_bytes()).hexdigest()[:16]


def query_val(entry: Path, root: Path, inputs: dict, sel: str):
    cmd = ["typst", "query", "--root", str(root), "--ignore-system-fonts", "--creation-timestamp", TS]
    for k, v in inputs.items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), sel, "--field", "value", "--one"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Query failed ({entry.name} {sel}):\n{res.stderr}")
    return json.loads(res.stdout)


def parse_eval_layout_pdf(trace_path: Path):
    data = trace_path.read_bytes()
    stack = []
    eval_ms = 0.0
    layout_ms = 0.0
    pdf_ms = 0.0
    iters = 0
    for m in EVENT_RX.finditer(data):
        name = m.group(1)
        ph = m.group(2)
        ts = float(m.group(3))
        if ph == b"B":
            stack.append((name, ts))
        else:
            nm, t0 = stack.pop()
            depth = len(stack)
            dur = (ts - t0) / 1000.0
            if depth == 1 and nm == b"pdf":
                pdf_ms += dur
            elif depth == 2 and stack[-1][0] == b"compile":
                if nm == b"eval":
                    eval_ms += dur
                elif nm.startswith(b"iter"):
                    layout_ms += dur
                    iters += 1
    return {
        "eval_ms": round(eval_ms, 1),
        "layout_ms": round(layout_ms, 1),
        "pdf_ms": round(pdf_ms, 1),
        "iters": iters,
    }


def compile_timed(entry: Path, root: Path, inputs: dict):
    with tempfile.TemporaryDirectory() as td:
        tr = Path(td) / "t.json"
        pdf = Path(td) / "o.pdf"
        cmd = ["typst", "compile", "--root", str(root), "--ignore-system-fonts", "--creation-timestamp", TS, "--timings", str(tr)]
        for k, v in inputs.items():
            cmd += ["--input", f"{k}={v}"]
        cmd += [str(entry), str(pdf)]
        subprocess.run(cmd, capture_output=True, text=True, check=True)
        return parse_eval_layout_pdf(tr)


def part1_cold_head_to_head():
    print("=== PART 1: CLEAN COLD COMPILE + SHA-256 PDF IDENTITY (FULL REAL TEST 11) ===", flush=True)
    scenarios = [
        ("S40_l0.0",       {"subprojects": "40",  "links": "0.0"},                         ["v0.1.1", "v1", "v2", "state", "v3"]),
        ("S40_l0.3_fwd",   {"subprojects": "40",  "links": "0.3", "link-dir": "forward"},  ["v1", "v2", "state", "v3"]),
        ("S40_l0.6_fwd",   {"subprojects": "40",  "links": "0.6", "link-dir": "forward"},  ["v2", "state", "v3"]),
        ("S160_l0.3_back", {"subprojects": "160", "links": "0.3", "link-dir": "back"},     ["v2", "state", "v3"]),
        ("S160_l0.3_fwd",  {"subprojects": "160", "links": "0.3", "link-dir": "forward"},  ["v2", "state", "v3"]),
    ]

    # Put runner wrappers inside EXP_DIR/.tmp_runners so relative imports resolve cleanly
    rdir = EXP_DIR / "_tmp_runners"
    rdir.mkdir(exist_ok=True)
    results = []
    try:
        entries = {
            "v0.1.1": make_runner(rdir, "v0.1.1"),
            "v1":     make_runner(rdir, "v1"),
            "v2":     make_runner(rdir, "v2"),
            "state":  REPO_ROOT / "tests" / "11_local_fixpoint" / "state.typ",
            "v3":     EXP_DIR / "bench_test11_real.typ",
        }
        # Warmup once
        with tempfile.TemporaryDirectory() as td:
            compile_clean(entries["v3"], REPO_ROOT, {"subprojects": "20"}, Path(td) / "w.pdf")

        for label, base_inp, engs in scenarios:
            samples = {e: [] for e in engs}
            hashes = {}
            converged = {}
            timings = {}
            with tempfile.TemporaryDirectory() as td:
                for run in range(3):
                    for e in engs:
                        inp = {**base_inp, **({"granularity": "document"} if e == "state" else {})}
                        dt, h = compile_clean(entries[e], REPO_ROOT, inp, Path(td) / f"{e}.pdf")
                        samples[e].append(round(dt, 1))
                        hashes[e] = h
            for e in engs:
                inp = {**base_inp, **({"granularity": "document"} if e == "state" else {})}
                timings[e] = compile_timed(entries[e], REPO_ROOT, inp)
                act = query_val(entries[e], REPO_ROOT, inp, "<bench-actual>")
                exp = query_val(entries[e], REPO_ROOT, inp, "<bench-expected>")
                converged[e] = (act["subprojects"] == exp["subprojects"] and act["duration"] == exp["duration"])

            row = {"scenario": label, "inputs": base_inp, "engines": {}}
            for e in engs:
                row["engines"][e] = {
                    "clean_ms": round(statistics.median(samples[e]), 1),
                    "samples": samples[e],
                    "sha16": hashes[e],
                    "converged": converged[e],
                    "timings": timings[e],
                }
            pdf_match_v2_v3 = (hashes["v2"] == hashes["v3"])
            row["pdf_identical_v2_v3"] = pdf_match_v2_v3
            parts = []
            for e in engs:
                d = row["engines"][e]
                nc = "" if d["converged"] else " [NC!]"
                parts.append(f"{e}={d['clean_ms']:6.1f}ms (ev={d['timings']['eval_ms']:5.1f}, lay={d['timings']['layout_ms']:5.1f}){nc}")
            print(f"  {label:15s} | PDF v2==v3: {'YES' if pdf_match_v2_v3 else 'NO '} | " + " | ".join(parts), flush=True)
            results.append(row)
    finally:
        shutil.rmtree(rdir, ignore_errors=True)
    return results


def part2_watch_full_s160():
    print("\n=== PART 2: LIVE `typst watch` ON FULL TEST 11 (S=160, links=0.3, forward — WITH TABLES & LAYOUT!) ===", flush=True)
    # Build minimal /dev/shm sandbox with a sidecar `edit.typ` that nudges:
    #   0_init, 1_static (text edit in title/note), 2_signal (1 task dur in unlinked SP), 3_end (chain root SP)
    stage_dir = (Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")) / f"loom_exp011_fullwatch_{os.getpid()}"
    shutil.rmtree(stage_dir, ignore_errors=True)
    shutil.copytree(REPO_ROOT / "tests", stage_dir / "tests")
    shutil.copytree(REPO_ROOT / "engines" / "comemo-scope", stage_dir / "engines" / "comemo-scope")
    shutil.copytree(REPO_ROOT / "engines" / "loom-v3", stage_dir / "engines" / "loom-v3")
    shutil.copy2(REPO_ROOT / "tracker.typ", stage_dir / "tracker.typ")

    # Patch a clean edit-hook sidecar into copies for v2, state, and v3!
    # Wait: even simpler & 100% identical across all 3 engines: edit `edit_cfg.typ` which adjusts
    # (1) a static note paragraph at top, (2) 1 task duration in TP 158, (3) 1 task duration in TP 160 (chain end!)
    wdir = stage_dir / "watch_bench"
    wdir.mkdir()
    edit_file = wdir / "edit_cfg.typ"

    # Build 3 minimal wrappers that all import the exact same `_generate` & apply the exact same `edit_cfg`!
    (wdir / "common_gen.typ").write_text(
        '#import "../tests/11_local_fixpoint/local_fixpoint.typ": _generate, compute-summaries, _days\n'
        '#import "edit_cfg.typ": ecfg\n'
        '#let make-sps() = {\n'
        '  let sps = _generate((seed: 42, subprojects: 160, max-depth: 8, deep-ratio: 0.25, width: 3, context-entries: 0, links: 0.3, link-dir: "forward", work: 0, mode: "auto"))\n'
        '  if ecfg.bump-unlinked != 0 { sps.at(157).levels.at(0).at(0).dur += ecfg.bump-unlinked }\n'
        '  if ecfg.bump-chain != 0 { sps.at(159).levels.at(0).at(0).dur += ecfg.bump-chain }\n'
        '  sps\n'
        '}\n',
        encoding="utf-8",
    )

    # Wrapper 1: Loom v2 (comemo-scope)
    (wdir / "run_v2.typ").write_text(
        '#import "../tests/common.typ" as cm\n'
        '#import "../engines/comemo-scope/setup.typ": default-loom, weave\n'
        '#import "common_gen.typ": make-sps, _days\n'
        '#import "edit_cfg.typ": ecfg\n'
        '#show: cm.bench-page\n'
        '#let sc = default-loom.scope\n'
        '#let managed = default-loom.motif.managed\n'
        '#let sps = make-sps()\n'
        '#let task-off = (sc.build)((sc.get)("offset"))\n'
        '#let sp-un = (sc.build)((sc.put)("schedule", (sc.from-store)(default: (:))))\n'
        '#let task-draw(ctx, pub, view, body) = [Tag #(view.start + 1)#sym.dash.en#view.finish]\n'
        '#let build-task(t) = managed("task",\n'
        '  scope: if t.deps.len() == 0 { task-off } else { (sc.build)(t.deps.map(d => (sc.get)("schedule", d)).join()) },\n'
        '  measure: (ctx, _) => {\n'
        '    let sch = ctx.at("schedule", default: (:))\n'
        '    let st = if t.deps.len() == 0 { ctx.at("offset", default: 0) } else { 0 }\n'
        '    for d in t.deps { let f = sch.at(d, default: 0); if f > st { st = f } }\n'
        '    let r = (id: t.id, start: st, finish: st + t.dur); (r, r)\n'
        '  },\n'
        '  draw: task-draw, none)\n'
        '#let build-sp(sp) = managed("subproject",\n'
        '  scope: if sp.link == none { sp-un } else { (sc.build)((sc.put)("schedule", (sc.from-store)(default: (:))), (sc.put)("offset", (sc.from)("ends", sp.link, default: 0))) },\n'
        '  measure: (_, kids) => {\n'
        '    let sch = (:); let dur = 0; let fsum = 0\n'
        '    for c in kids { let t = c.signal; sch.insert(t.id, t.finish); if t.finish > dur { dur = t.finish }; fsum += t.finish }\n'
        '    let s = (id: sp.id, duration: dur, tasks: kids.len(), finish-sum: fsum); (s, s, sch)\n'
        '  },\n'
        '  draw: (_, _, view, body) => [== #sp.id: #sp.name\nDauer #_days(view.duration) #sym.dot.c #view.tasks Vorgänge\n#body],\n'
        '  [#sp.desc\n#table(columns: (auto, 1fr, auto, auto, auto), stroke: 0.4pt + luma(170), inset: 3pt,\n'
        '    table.header([*Nr.*], [*Vorgang*], [*Dauer*], [*Vorgänger*], [*Zeitraum*]),\n'
        '    ..sp.levels.flatten().map(t => ([#t.id], [#t.name], [#_days(t.dur)], [#if t.deps.len() == 0 [#sym.dash.en] else [#t.deps.join(", ")]], build-task(t))).flatten())])\n'
        '#let prog = managed("program", scope: sc.empty,\n'
        '  measure: (_, kids) => (kids.map(c => (id: c.signal.id, end: c.signal.duration)), kids.map(c => c.signal)),\n'
        '  draw: (_, _, view, body) => [= Programmplanung (#ecfg.note · Dauer #_days(view.map(v => v.duration).fold(0, calc.max)))\n#body],\n'
        '  sps.map(build-sp).join())\n'
        '#weave(max-passes: 24, injector: (ctx, payload) => {\n'
        '  let sig = (); for f in payload { if type(f) == dictionary and f.at("kind", default: none) == "program" { sig = f.signal } }\n'
        '  (ends: sig.map(x => (x.id, x.end)).to-dict())\n'
        '}, prog)\n',
        encoding="utf-8",
    )

    # Wrapper 2: Loom v3 (engines/loom-v3)
    (wdir / "run_v3.typ").write_text(
        '#import "../tests/common.typ" as cm\n'
        '#import "../engines/loom-v3/setup.typ": schema, scope, agg, pre, motif, weave\n'
        '#import "common_gen.typ": make-sps, _days\n'
        '#import "edit_cfg.typ": ecfg\n'
        '#show: cm.bench-page\n'
        '#let Program    = schema.schema("program")\n'
        '#let Subproject = schema.schema("subproject", parents: "program", id: str, duration: int, tasks: int, finish-sum: int)\n'
        '#let Task       = schema.schema("task",       parents: "subproject", id: str, start: int, finish: int)\n'
        '#let task-off = scope.build(scope.get("offset"))\n'
        '#let sp-linked = scope.build(scope.put("offset", scope.from-link("offset", default: 0)))\n'
        '#let sp-agg = agg.build(agg.many(Task, field: "finish", into: "finishes"))\n'
        '#let prog-agg = agg.build(agg.many(Subproject, into: "sps"))\n'
        '#let task-draw(ctx, pub, view, body) = [Tag #(view.start + 1)#sym.dash.en#view.finish]\n'
        '#let task-m(tid, tdur, hd) = (ctx, _) => {\n'
        '  let st = if not hd { ctx.at("offset", default: 0) } else { ctx.at("dep-ends", default: ()).fold(0, calc.max) }\n'
        '  let r = (id: tid, start: st, finish: st + tdur); (r, r)\n'
        '}\n'
        '#let sp-m(sid) = (_, kids) => {\n'
        '  let dur = 0; let fsum = 0\n'
        '  for f in kids.finishes { if f > dur { dur = f }; fsum += f }\n'
        '  let s = (id: sid, duration: dur, tasks: kids.finishes.len(), finish-sum: fsum); (s, s)\n'
        '}\n'
        '#let sp-d(sid, sname) = (_, _, view, body) => [== #sid: #sname\nDauer #_days(view.duration) #sym.dot.c #view.tasks Vorgänge\n#body]\n'
        '#let build-task(t) = motif(schema: Task, id: t.id,\n'
        '  pre: if t.deps.len() > 0 { pre.build(pre.links(Task, t.deps, field: "finish", into: "dep-ends", default: 0)) } else { pre.empty },\n'
        '  scope: if t.deps.len() == 0 { task-off } else { scope.empty },\n'
        '  measure: task-m(t.id, t.dur, t.deps.len() > 0), draw: task-draw, none)\n'
        '#let build-sp(sp) = motif(schema: Subproject, id: sp.id,\n'
        '  pre: if sp.link != none { pre.build(pre.link(Subproject, sp.link, field: "duration", into: "offset", default: 0)) } else { pre.empty },\n'
        '  scope: if sp.link != none { sp-linked } else { scope.empty },\n'
        '  aggregate: sp-agg, measure: sp-m(sp.id), draw: sp-d(sp.id, sp.name),\n'
        '  [#sp.desc\n#table(columns: (auto, 1fr, auto, auto, auto), stroke: 0.4pt + luma(170), inset: 3pt,\n'
        '    table.header([*Nr.*], [*Vorgang*], [*Dauer*], [*Vorgänger*], [*Zeitraum*]),\n'
        '    ..sp.levels.flatten().map(t => ([#t.id], [#t.name], [#_days(t.dur)], [#if t.deps.len() == 0 [#sym.dash.en] else [#t.deps.join(", ")]], build-task(t))).flatten())])\n'
        '#let sps = make-sps()\n'
        '#weave(max-passes: 1, reorder: true, motif(schema: Program, aggregate: prog-agg,\n'
        '  measure: (_, kids) => (none, kids.sps),\n'
        '  draw: (_, _, view, body) => [= Programmplanung (#ecfg.note · Dauer #_days(view.map(v => v.duration).fold(0, calc.max)))\n#body],\n'
        '  sps.map(build-sp).join()))\n',
        encoding="utf-8",
    )

    # Wrapper 3: Native Typst state (typst:document)
    (wdir / "run_state.typ").write_text(
        '#import "../tests/common.typ" as cm\n'
        '#import "common_gen.typ": make-sps, _days\n'
        '#import "edit_cfg.typ": ecfg\n'
        '#show: cm.bench-page\n'
        '#let sps = make-sps()\n'
        '#let st = state("doc", (:))\n'
        '#context {\n'
        '  let all = st.final()\n'
        '  let dur = all.values().map(s => s.values().fold(0, calc.max)).fold(0, calc.max)\n'
        '  [= Programmplanung (#ecfg.note · Dauer #_days(dur))]\n'
        '}\n'
        '#for sp in sps [\n'
        '  #context {\n'
        '    let sch = st.final().at(sp.id, default: (:))\n'
        '    let dur = sch.values().fold(0, calc.max)\n'
        '    [== #sp.id: #sp.name\nDauer #_days(dur) #sym.dot.c #sp.levels.flatten().len() Vorgänge]\n'
        '  }\n'
        '  #sp.desc\n'
        '  #table(columns: (auto, 1fr, auto, auto, auto), stroke: 0.4pt + luma(170), inset: 3pt,\n'
        '    table.header([*Nr.*], [*Vorgang*], [*Dauer*], [*Vorgänger*], [*Zeitraum*]),\n'
        '    ..sp.levels.flatten().map(t => ([#t.id], [#t.name], [#_days(t.dur)], [#if t.deps.len() == 0 [#sym.dash.en] else [#t.deps.join(", ")]],\n'
        '      context {\n'
        '        let all = st.final()\n'
        '        let sch = all.at(sp.id, default: (:))\n'
        '        let start = if t.deps.len() == 0 {\n'
        '          if sp.link == none { 0 } else { all.at(sp.link, default: (:)).values().fold(0, calc.max) }\n'
        '        } else { t.deps.map(d => sch.at(d, default: 0)).fold(0, calc.max) }\n'
        '        let fin = start + t.dur\n'
        '        st.update(m => { let sub = m.at(sp.id, default: (:)); sub.insert(t.id, fin); m.insert(sp.id, sub); m })\n'
        '        [Tag #(start + 1)#sym.dash.en#fin]\n'
        '      })).flatten())\n'
        ']\n',
        encoding="utf-8",
    )

    edits = [
        ("0_init",        '#let ecfg = (note: "v0", bump-unlinked: 0, bump-chain: 0)\n'),
        ("1_static_text", '#let ecfg = (note: "v1", bump-unlinked: 0, bump-chain: 0)\n'),
        ("2_edit_sp158",  '#let ecfg = (note: "v1", bump-unlinked: 3, bump-chain: 0)\n'),
        ("3_edit_sp160",  '#let ecfg = (note: "v1", bump-unlinked: 3, bump-chain: 5)\n'),
        ("4_edit_sp160b", '#let ecfg = (note: "v1", bump-unlinked: 3, bump-chain: 9)\n'),
    ]

    watch_res = {}
    try:
        for eng in ("v2", "state", "v3"):
            print(f"\n  --- Full Test-11 Watch (S=160, l=0.3, forward): {eng} ---", flush=True)
            edit_file.write_text(edits[0][1], encoding="utf-8")
            log_p = stage_dir / f"watch_{eng}.log"
            cmd = [
                "typst", "watch", "--root", str(stage_dir), "--ignore-system-fonts",
                "--creation-timestamp", TS,
                "--timings", str(stage_dir / f"t_{eng}-{{n}}.json"),
                str(wdir / f"run_{eng}.typ"), str(stage_dir / f"out_{eng}.pdf"),
            ]
            rows = []
            with open(log_p, "w", encoding="utf-8") as lf:
                proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
                try:
                    def wait_c(n):
                        t0 = time.time()
                        while time.time() - t0 < 90:
                            if proc.poll() is not None:
                                raise RuntimeError(log_p.read_text())
                            txt = log_p.read_text(encoding="utf-8", errors="replace")
                            if re.search(r"^error:", txt, re.M):
                                raise RuntimeError(txt[-3000:])
                            ms = WATCH_RX.findall(txt)
                            if len(ms) >= n:
                                v, u = ms[n - 1]
                                return float(v) * (1000.0 if u == "s" else 1.0)
                            time.sleep(0.03)
                        raise TimeoutError(f"Timeout {eng} #{n}")

                    def wait_t(tf: Path):
                        t0 = time.time()
                        last = -1
                        while time.time() - t0 < 90:
                            sz = tf.stat().st_size if tf.exists() else -1
                            if sz > 2 and sz == last:
                                with open(tf, "rb") as f:
                                    f.seek(-2, os.SEEK_END)
                                    if b"]" in f.read(2):
                                        time.sleep(0.08)
                                        return
                            last = sz
                            time.sleep(0.05)
                        raise TimeoutError(f"Timeout trace {tf}")

                    for idx, (lbl, content) in enumerate(edits, start=1):
                        if idx > 1:
                            tmp = wdir / "edit_cfg.typ.tmp"
                            tmp.write_text(content, encoding="utf-8")
                            os.replace(tmp, edit_file)
                        rep = wait_c(idx)
                        tf = stage_dir / f"t_{eng}-{idx - 1}.json"
                        wait_t(tf)
                        hwm = read_hwm_mib(proc.pid)
                        ph = parse_eval_layout_pdf(tf)
                        tf.unlink(missing_ok=True)
                        row = {"step": lbl, "reported_ms": round(rep, 1), "vmhwm_mib": hwm, **ph}
                        rows.append(row)
                        print(
                            f"    {lbl:14s} | rep={rep:6.1f}ms | eval={ph['eval_ms']:5.1f}ms | "
                            f"layout={ph['layout_ms']:6.1f}ms ({ph['iters']} iters) | pdf={ph['pdf_ms']:4.1f}ms | HWM={hwm} MiB",
                            flush=True,
                        )
                finally:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
            watch_res[eng] = rows
    finally:
        shutil.rmtree(stage_dir, ignore_errors=True)
    return watch_res


def main():
    cold = part1_cold_head_to_head()
    watch = part2_watch_full_s160()
    out = EXP_DIR / "head_to_head_results.json"
    out.write_text(json.dumps({"cold": cold, "watch_s160_fwd": watch}, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved head-to-head results -> {out}", flush=True)


if __name__ == "__main__":
    main()
