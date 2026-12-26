#!/usr/bin/env python3
"""
Exp 011: Verification, Hot-Path Profiling & Live Watch Suite for Production `engines/loom-v3/`
  1. Verifies all Loom v3 features + negative schema parent-guard.
  2. Runs the EXACT 11-step Live `typst watch` Topology-Stress suite (Exp 010 parity!)
     comparing `engines/loom-v3/` directly against Exp 010's `fixpoint` & `wcc` prototype,
     AND dumps the top-12 hotspot functions inside `engines/loom-v3/engine.typ` for Pass-2 tuning!
  3. Runs Live `typst watch` on `bench_invoice_watch.typ` (25 & 250 bundles = 1.257 motifs)
     testing: `0_init`, `1_desc_edit` (agg.only firewall -> 0 financial/QR misses!), `2_price_edit` (B=8 data chunking!).
"""

import collections
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
REPO_ROOT = EXP_DIR.parent.parent
ENGINE_PATH = REPO_ROOT / "engines" / "loom-v3" / "engine.typ"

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


def typst_query(typ_file: Path, selector: str, root: Path = REPO_ROOT, inputs=None):
    cmd = ["typst", "query", "--root", str(root), "--ignore-system-fonts"]
    for k, v in (inputs or {}).items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(typ_file), selector, "--field", "value", "--one"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"typst query failed ({typ_file.name} {selector}):\n{res.stderr}")
    return json.loads(res.stdout)


def find_def_lines():
    lines = ENGINE_PATH.read_text(encoding="utf-8").splitlines()
    markers = {
        "prep": "#let _preprocess(",
        "kahn_small": "#let _kahn-small(",
        "plan_wcc": "#let _plan-wcc-topo(",
        "eval_box": "#let eval-box(",
        "construct": "#let construct-box(",
    }
    out = {}
    for k, m in markers.items():
        hits = [i + 1 for i, ln in enumerate(lines) if ln.startswith(m)]
        assert len(hits) == 1, f"Expected 1 match for {k} ({m}), got {hits}"
        out[k] = hits[0]
    rt_lines = (REPO_ROOT / "engines" / "loom-v3" / "runtime.typ").read_text(encoding="utf-8").splitlines()
    out["weave"] = [i + 1 for i, ln in enumerate(rt_lines) if ln.startswith("#let weave(")][0]
    return out, lines


def analyze_trace(trace_path: Path, def_lines: dict, src_lines: list[str], top_hotspots=False):
    data = trace_path.read_bytes()
    stack = []
    buckets = collections.defaultdict(float)
    bdepth = collections.Counter()
    calls = collections.Counter()
    line_tot = collections.defaultdict(float)
    line_depth = collections.Counter()
    line_cnt = collections.Counter()
    meas_hits = 0
    meas_misses = 0
    draw_hits = 0
    draw_misses = 0
    eval_ms = 0.0

    eng_map = {
        def_lines["prep"]: "prep",
        def_lines["kahn_small"]: "kahn_small",
        def_lines["plan_wcc"]: "plan_wcc",
        def_lines["eval_box"]: "eval_box",
        def_lines["construct"]: "construct",
    }

    for m in EVENT_RX.finditer(data):
        name = m.group(1)
        ph = m.group(2)
        ts = float(m.group(3))

        if ph == b"B":
            is_fc = (name == b"func call")
            role = 0
            bkt = None
            ln_eng = None
            if is_fc and m.group(4) is not None:
                fb = m.group(4)
                ln = int(m.group(5))
                if b"loom-v3/runtime.typ" in fb and ln == def_lines["weave"]:
                    bkt = "weave"; bdepth[bkt] += 1; calls[bkt] += 1; role = 1
                elif b"loom-v3/engine.typ" in fb:
                    ln_eng = ln
                    line_depth[ln] += 1
                    line_cnt[ln] += 1
                    if ln in eng_map:
                        bkt = eng_map[ln]; bdepth[bkt] += 1; calls[bkt] += 1; role = 1
                elif b"tracker.typ" in fb:
                    if ln == 2:
                        role = 2  # eval-measure
                    elif ln == 3:
                        role = 3  # eval-draw
            if stack:
                stack[-1][3] += 1
            stack.append([name, is_fc, ts, 0, False, role, bkt, ln_eng])
        else:
            f = stack.pop()
            if stack:
                p = stack[-1]
                if p[3] == 1:
                    p[4] = f[1] and f[3] == 0
            dur_ms = (ts - f[2]) / 1000.0
            if f[0] == b"eval" and len(stack) == 2:
                eval_ms += dur_ms
            if f[7] is not None:
                ln = f[7]
                line_depth[ln] -= 1
                if line_depth[ln] == 0:
                    line_tot[ln] += dur_ms
            role = f[5]
            bkt = f[6]
            if role == 1 and bkt is not None:
                bdepth[bkt] -= 1
                if bdepth[bkt] == 0:
                    buckets[bkt] += dur_ms
            elif role == 2:
                if f[3] == 0 or (f[3] == 1 and f[4]):
                    meas_hits += 1
                else:
                    meas_misses += 1
            elif role == 3:
                if f[3] == 0 or (f[3] == 1 and f[4]):
                    draw_hits += 1
                else:
                    draw_misses += 1

    if top_hotspots:
        print("  [PROFILE] Top engine.typ lines (0_init):", flush=True)
        for ln, ms in sorted(line_tot.items(), key=lambda x: -x[1])[:10]:
            txt = src_lines[ln - 1].strip()[:72] if 1 <= ln <= len(src_lines) else "?"
            print(f"    L{ln:4d} ({line_cnt[ln]:5d}x) {ms:6.2f}ms : {txt}", flush=True)

    return {
        "eval_ms": round(eval_ms, 2),
        "weave_ms": round(buckets["weave"], 2),
        "prep_ms": round(buckets["prep"], 2),
        "kahn_ms": round(buckets["kahn_small"] + buckets["plan_wcc"], 2),
        "eval_box_ms": round(buckets["eval_box"], 2),
        "construct_ms": round(buckets["construct"], 2),
        "measure_hits": meas_hits,
        "measure_misses": meas_misses,
        "draw_hits": draw_hits,
        "draw_misses": draw_misses,
    }


def verify_features():
    print("=== 1. VERIFYING `engines/loom-v3/` FEATURES ===", flush=True)
    tf = EXP_DIR / "test_features.typ"
    r1 = typst_query(tf, "<t1-root>")
    p1 = typst_query(tf, "<t1-peer>")
    assert r1 == {"sum-val": 465, "max-val": 30, "deep-ok": True}, f"t1-root mismatch: {r1}"
    assert p1 == 465, f"t1-peer mismatch: {p1}"
    print(f"  [OK] Test 1 (3-level scope.get + 30-item B=8 associative pre-fold + post.one): {r1}, peer={p1}", flush=True)

    d2 = typst_query(tf, "<t2-deck>")
    a1 = typst_query(tf, "<t2-a1>")
    assert d2["tot"] == 25 and d2["used-tags"] == ["DP"]
    assert [a["nr"] for a in d2["aufgaben"]] == [1, 2]
    assert [a["first-tag"] for a in d2["aufgaben"]] == [True, False]
    assert a1 == {"nr": 1, "ktot": 25}
    print(f"  [OK] Test 2 (pre.counter + pre.seen + post.ancestor + post.all + post.seen-list): {d2}", flush=True)

    l3 = typst_query(tf, "<t3-ledger>")
    e1 = typst_query(tf, "<t3-e1>")
    e2 = typst_query(tf, "<t3-e2>")
    e3 = typst_query(tf, "<t3-e3>")
    assert l3 == {"end": 40, "low": -30} and (e1, e2, e3) == (150, -30, 40), f"t3 mismatch: {l3} {(e1,e2,e3)}"
    print(f"  [OK] Test 3 (post.scan after/final/min): {l3}, steps={(e1,e2,e3)}", flush=True)

    # Negative parent guard
    with tempfile.NamedTemporaryFile("w", suffix=".typ", dir=str(EXP_DIR), delete=False, encoding="utf-8") as nf:
        bad = Path(nf.name)
        nf.write(
            '#import "../../engines/loom-v3/setup.typ": schema, motif, weave\n'
            '#let Inv = schema.schema("invoice")\n'
            '#let It  = schema.schema("item", parents: ("line-items",), v: int)\n'
            '#weave(debug: true, motif(schema: Inv, motif(schema: It, measure: (_, _) => ((v: 1),), none)))\n'
        )
    try:
        res = subprocess.run(["typst", "compile", "--format", "pdf", "--ignore-system-fonts", "--root", str(REPO_ROOT), str(bad), "/dev/null"], capture_output=True, text=True)
        assert res.returncode != 0 and "requires parent in" in res.stderr, f"Parent guard failed: {res.stderr}"
        print("  [OK] Test 4 (local static schema.parents guard fired in debug: true!)", flush=True)
    finally:
        bad.unlink(missing_ok=True)


def run_watch_session(stage_dir: Path, entry: Path, state_file: Path, edits: list[tuple[str, str]], extra_inputs: dict, def_lines, src_lines, profile_init=False):
    state_file.write_text(edits[0][1], encoding="utf-8")
    out_pdf = stage_dir / "out.pdf"
    log_path = stage_dir / "watch.log"
    cmd = [
        "typst", "watch",
        "--root", str(stage_dir),
        "--ignore-system-fonts",
        "--creation-timestamp", "1700000000",
        "--timings", str(stage_dir / "t-{n}.json"),
    ]
    for k, v in extra_inputs.items():
        cmd += ["--input", f"{k}={v}"]
    cmd += [str(entry), str(out_pdf)]

    rows = []
    with open(log_path, "w", encoding="utf-8") as lf:
        proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        try:
            def wait_compile(n):
                t0 = time.time()
                while time.time() - t0 < 90:
                    if proc.poll() is not None:
                        raise RuntimeError(f"typst watch exited:\n{log_path.read_text()}")
                    txt = log_path.read_text(encoding="utf-8", errors="replace")
                    if re.search(r"^error:", txt, re.M):
                        raise RuntimeError(f"typst error:\n{txt[-3000:]}")
                    ms = WATCH_RX.findall(txt)
                    if len(ms) >= n:
                        v, u = ms[n - 1]
                        return float(v) * (1000.0 if u == "s" else 1.0)
                    time.sleep(0.025)
                raise TimeoutError(f"Timeout waiting compile #{n}")

            def wait_trace(tf: Path):
                t0 = time.time()
                last = -1
                while time.time() - t0 < 90:
                    sz = tf.stat().st_size if tf.exists() else -1
                    if sz > 2 and sz == last:
                        with open(tf, "rb") as f:
                            f.seek(-2, os.SEEK_END)
                            if b"]" in f.read(2):
                                time.sleep(0.06)
                                return
                    last = sz
                    time.sleep(0.04)
                raise TimeoutError(f"Timeout waiting trace {tf}")

            for idx, (label, content) in enumerate(edits, start=1):
                if idx > 1:
                    tmp = state_file.with_suffix(".typ.tmp")
                    tmp.write_text(content, encoding="utf-8")
                    os.replace(tmp, state_file)
                rep = wait_compile(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                hwm = read_hwm_mib(proc.pid)
                bd = analyze_trace(tf, def_lines, src_lines, top_hotspots=(profile_init and idx == 1))
                bd["step"] = label
                bd["reported_ms"] = round(rep, 2)
                bd["vmhwm_mib"] = hwm
                rows.append(bd)
                tf.unlink(missing_ok=True)
                print(
                    f"  {label:18s} | rep={rep:6.1f}ms | weave={bd['weave_ms']:6.1f}ms "
                    f"(prep={bd['prep_ms']:5.1f}, kahn={bd['kahn_ms']:4.1f}, eval={bd['eval_box_ms']:5.1f}, draw={bd['construct_ms']:4.1f}) | "
                    f"M H/M={bd['measure_hits']:4d}/{bd['measure_misses']:4d} | D H/M={bd['draw_hits']:2d}/{bd['draw_misses']:2d} | HWM={hwm} MiB",
                    flush=True,
                )
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
    return rows


def stage_base(stage_dir: Path):
    shutil.rmtree(stage_dir, ignore_errors=True)
    (stage_dir / "tests").mkdir(parents=True)
    shutil.copy2(REPO_ROOT / "tracker.typ", stage_dir / "tracker.typ")
    shutil.copy2(REPO_ROOT / "tests" / "common.typ", stage_dir / "tests" / "common.typ")
    shutil.copytree(REPO_ROOT / "engines" / "loom-v3", stage_dir / "engines" / "loom-v3")
    dst = stage_dir / "experiments" / "011-loom-v3-full-opt"
    dst.mkdir(parents=True)
    for fn in ("bench_watch_stress_v3.typ", "bench_invoice_watch.typ"):
        shutil.copy2(EXP_DIR / fn, dst / fn)
    return dst


def run_stress_11(def_lines, src_lines):
    print("\n=== 2. EXP-010 11-STEP WATCH TOPOLOGY-STRESS ON PRODUCTION `engines/loom-v3/` ===", flush=True)
    # Import exact edit builder from Exp 010 for 100% apples-to-apples comparison!
    import sys
    sys.path.insert(0, str(REPO_ROOT / "experiments" / "010-watch-topology-stress"))
    import run_watch_stress as exp010

    edits = [(c["step"], exp010.make_state_typ(c)) for c in exp010.build_edit_sequence()]
    stage_dir = (Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")) / f"loom_exp011_s_{os.getpid()}"
    dst = stage_base(stage_dir)
    try:
        rows = run_watch_session(stage_dir, dst / "bench_watch_stress_v3.typ", dst / "state.typ", edits, {"reorder": "true"}, def_lines, src_lines, profile_init=True)
    finally:
        shutil.rmtree(stage_dir, ignore_errors=True)
    return rows


def run_invoice_watch(def_lines, src_lines):
    print("\n=== 3. INVOICE-PRO WATCH (250 BUNDLES = 1.257 MOTIFS: `draw:none` B=8 + `agg.only` + `post.one`!) ===", flush=True)
    def inv_state(bundles, idx, desc, bump, dbg=False):
        ds = "none" if desc is None else f'"{desc}"'
        return f"#let icfg = (bundles: {bundles}, edit-idx: {idx}, edit-desc: {ds}, edit-price-bump: {bump}, debug: {'true' if dbg else 'false'})\n"

    all_inv = {}
    for bundles in (25, 250):
        print(f"\n  --- invoice-pro v3 watch ({bundles} bundles = {bundles * 5 + 7} motifs) ---", flush=True)
        edits = [
            ("0_init",        inv_state(bundles, -1, None, 0)),
            ("1_desc_typo_1", inv_state(bundles, 12, "Konzeption (Fix 1)", 0)),
            ("2_desc_typo_2", inv_state(bundles, 12, "Konzeption (Fix 2)", 0)),
            ("3_price_edit",  inv_state(bundles, 12, "Konzeption (Fix 2)", 15)),
            ("4_price_edit2", inv_state(bundles, 12, "Konzeption (Fix 2)", 30)),
        ]
        stage_dir = (Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")) / f"loom_exp011_inv{bundles}_{os.getpid()}"
        dst = stage_base(stage_dir)
        try:
            all_inv[str(bundles)] = run_watch_session(stage_dir, dst / "bench_invoice_watch.typ", dst / "inv_state.typ", edits, {}, def_lines, src_lines, profile_init=(bundles == 250))
        finally:
            shutil.rmtree(stage_dir, ignore_errors=True)
    return all_inv


def main():
    def_lines, src_lines = find_def_lines()
    verify_features()
    stress_rows = run_stress_11(def_lines, src_lines)
    inv_rows = run_invoice_watch(def_lines, src_lines)

    out_path = EXP_DIR / "v3_opt_pass2.json"
    out_path.write_text(json.dumps({"stress_11": stress_rows, "invoice_watch": inv_rows}, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved Pass-2 results -> {out_path}", flush=True)


if __name__ == "__main__":
    main()
