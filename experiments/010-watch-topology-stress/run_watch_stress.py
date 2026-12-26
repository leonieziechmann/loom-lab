#!/usr/bin/env python3
"""
Exp 010: Real `typst watch` Topology-Stress Benchmark!
Compares 3 engines across an 11-step live editing sequence in `typst watch` (staged in /dev/shm):
  1. `fixpoint` : Comemo-First B=8 Merkle Fixpoint (Loom v2 gold standard)
  2. `naive`    : Exp-009 Global-Table Reordering (demonstrates global-box watch trap!)
  3. `wcc`      : Comemo-First WCC-Merkle Reordering (production Loom v3 design)

Captures per edit step:
  - Wall-clock `reported_ms` from `typst watch`
  - Exact `eval_ms`, `weave_ms`, `prep_ms`, `kahn_ms`, `eval_box_ms`
  - Exact `comemo` `measure_hits` vs `measure_misses` (real executions!)
  - Live Peak RAM `VmHWM` (MiB) from `/proc/<pid>/status`
  - Built-in `assert(view == expected)` parity check on every non-cyclic edit!
"""

import collections
import json
import mmap
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parent
REPO_ROOT = EXP_DIR.parent.parent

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


def find_def_lines(typ_path: Path, markers: dict[str, str]) -> dict[str, int]:
    lines = typ_path.read_text(encoding="utf-8").splitlines()
    out = {}
    for k, m in markers.items():
        hits = [i + 1 for i, ln in enumerate(lines) if ln.startswith(m)]
        assert len(hits) == 1, f"Expected 1 match for {k} ({m}) in {typ_path.name}, got {hits}"
        out[k] = hits[0]
    return out


def analyze_trace(trace_path: Path, engine: str, wcc_lines: dict[str, int], v3_lines: dict[str, int]) -> dict:
    """Single-pass mmap trace analyzer computing exact phase ms + comemo measure hits/misses."""
    data = trace_path.read_bytes()
    # stack frames: [name, is_fc, ts_b, n_children, first_child_leaf_fc, role, bucket]
    stack = []
    eval_ms = 0.0
    total_ms = 0.0
    buckets = collections.defaultdict(float)
    bucket_depth = collections.Counter()
    calls = collections.Counter()
    meas_hits = 0
    meas_misses = 0
    eval_box_hits = 0
    eval_box_misses = 0

    if engine == "naive":
        target_file = b"loom_v3/engine.typ"
        line_map = {
            v3_lines["weave"]: "weave",
            v3_lines["extract"]: "prep",
            v3_lines["flatten"]: "prep",
            v3_lines["pre"]: "prep",
            v3_lines["reorder"]: "kahn",
            v3_lines["intertwine"]: "eval_box",
        }
        meas_file = b"doc_harness.typ"
    else:
        target_file = b"engine_wcc.typ"
        line_map = {
            wcc_lines["weave"]: "weave",
            wcc_lines["prep"]: "prep",
            wcc_lines["plan"]: "plan",
            wcc_lines["kahn"]: "kahn",
            wcc_lines["eval_box"]: "eval_box",
        }
        meas_file = b"tracker_v3.typ"

    for m in EVENT_RX.finditer(data):
        name = m.group(1)
        ph = m.group(2)
        ts = float(m.group(3))

        if ph == b"B":
            is_fc = (name == b"func call")
            role = 0
            bkt = None
            if is_fc and m.group(4) is not None:
                fbytes = m.group(4)
                ln = int(m.group(5))
                if target_file in fbytes and ln in line_map:
                    bkt = line_map[ln]
                    bucket_depth[bkt] += 1
                    calls[bkt] += 1
                    role = 1
                elif engine != "naive" and meas_file in fbytes and ln == 1:
                    role = 2  # tracker_v3.eval-measure
                elif engine == "naive" and b"doc_harness.typ" in fbytes:
                    # count closures in naive `_build-v3-sp` (line numbers > 165)
                    if ln >= 165:
                        role = 3
            if stack:
                stack[-1][3] += 1
            stack.append([name, is_fc, ts, 0, False, role, bkt])
        else:
            f = stack.pop()
            if stack:
                p = stack[-1]
                if p[3] == 1:
                    p[4] = f[1] and f[3] == 0
            dur_ms = (ts - f[2]) / 1000.0
            depth = len(stack)
            if depth == 0 and f[0] == b"compile once":
                total_ms += dur_ms
            elif f[0] == b"eval" and depth == 2:
                eval_ms += dur_ms

            role = f[5]
            bkt = f[6]
            if role == 1 and bkt is not None:
                bucket_depth[bkt] -= 1
                if bucket_depth[bkt] == 0:
                    buckets[bkt] += dur_ms
                if bkt == "eval_box":
                    if f[3] == 0:
                        eval_box_hits += 1
                    else:
                        eval_box_misses += 1
            elif role == 2:
                is_hit = (f[3] == 0) or (f[3] == 1 and f[4])
                if is_hit:
                    meas_hits += 1
                else:
                    meas_misses += 1
            elif role == 3:
                if f[3] == 0:
                    meas_hits += 1
                else:
                    meas_misses += 1

    return {
        "trace_total_ms": round(total_ms, 2),
        "eval_ms": round(eval_ms, 2),
        "weave_ms": round(buckets["weave"], 2),
        "prep_ms": round(buckets["prep"], 2),
        "kahn_ms": round(buckets["kahn"], 2),
        "eval_box_ms": round(buckets["eval_box"], 2),
        "eval_box_calls": calls["eval_box"],
        "eval_box_hits": eval_box_hits,
        "eval_box_misses": eval_box_misses,
        "measure_hits": meas_hits,
        "measure_misses": meas_misses,
    }


def make_state_typ(cfg: dict) -> str:
    def fmt_dict(d):
        if not d:
            return "(:)"
        parts = []
        for k, v in d.items():
            if v is None:
                vs = "none"
            elif isinstance(v, str):
                vs = f'"{v}"'
            else:
                vs = str(v)
            parts.append(f'"{k}": {vs}')
        return "(" + ", ".join(parts) + ")"

    return (
        "#let cfg = (\n"
        f'  step: "{cfg["step"]}",\n'
        f'  seed: {cfg["seed"]},\n'
        f'  S: {cfg["S"]},\n'
        f'  links: {cfg["links"]},\n'
        f'  link-seed: {cfg["link_seed"]},\n'
        f'  link-dir: "{cfg["link_dir"]}",\n'
        f'  insert-extra: {"true" if cfg["insert_extra"] else "false"},\n'
        f'  storm-half: {"true" if cfg["storm_half"] else "false"},\n'
        f'  has-cycle: {"true" if cfg["has_cycle"] else "false"},\n'
        f'  link-overrides: {fmt_dict(cfg["link_overrides"])},\n'
        f'  dur-bumps: {fmt_dict(cfg["dur_bumps"])},\n'
        ")\n"
    )


def build_edit_sequence():
    """11 causally isolated watch edits: values, small topo, pure insert, live cycle, 50%/100% storms & giant WCC."""
    base = dict(
        seed=42, S=80, links=0.3, link_seed=42 * 31 + 7, link_dir="forward",
        insert_extra=False, storm_half=False, has_cycle=False,
        link_overrides={}, dur_bumps={},
    )
    return [
        # 0. Cold init (S=80, links=0.3, forward -> 911 motifs, 795 edges)
        {**base, "step": "0_init"},
        # 1. Pure local value edit in an unlinked SP
        {**base, "step": "1_val_single", "dur_bumps": {"TP 75": 3}},
        # 2. Pure value edit at root of a forward chain (ripples downstream)
        {**base, "step": "2_val_chain", "dur_bumps": {"TP 75": 3, "TP 79": 4}},
        # 3. Pure small topo edit: add 1 forward link (merges 2 WCCs)
        {**base, "step": "3_topo_add_link", "dur_bumps": {"TP 75": 3, "TP 79": 4},
         "link_overrides": {"TP 5": "TP 35"}},
        # 4. Pure small topo edit: flip that link direction
        {**base, "step": "4_topo_flip_link", "dur_bumps": {"TP 75": 3, "TP 79": 4},
         "link_overrides": {"TP 5": None, "TP 35": "TP 5"}},
        # 5. Pure structural insert at index 3 (shifts doc positions 3..80, existing links untouched!)
        {**base, "step": "5_topo_insert_sp", "dur_bumps": {"TP 75": 3, "TP 79": 4},
         "link_overrides": {"TP 5": None, "TP 35": "TP 5"}, "insert_extra": True},
        # 6. Pure live cycle edit from steady state (user accidentally types TP 10 <-> TP 20!)
        {**base, "step": "6_live_cycle", "dur_bumps": {"TP 75": 3, "TP 79": 4},
         "link_overrides": {"TP 5": None, "TP 35": "TP 5", "TP 10": "TP 20", "TP 20": "TP 10"},
         "insert_extra": True, "has_cycle": True},
        # 7. MASSIVE TOPOLOGY STORM: rewire 50% of ALL program links simultaneously!
        {**base, "step": "7_storm_50pct", "storm_half": True},
        # 8. TOTAL TOPOLOGY CHAOS: flip 100% of links from `forward` to `back` with brand-new link seed!
        {**base, "step": "8_storm_100pct", "link_dir": "back", "link_seed": 7777},
        # 9. PATHOLOGICAL GIANT WCC: links=0.85 fuses 68/80 SPs into 1 giant WCC!
        {**base, "step": "9_giant_wcc", "links": 0.85, "link_dir": "forward", "link_seed": 1337},
        # 10. Value edit INSIDE that 68-node giant WCC!
        {**base, "step": "10_val_in_giant", "links": 0.85, "link_dir": "forward", "link_seed": 1337,
         "dur_bumps": {"TP 78": 5}},
    ]


def stage_sandbox(stage_dir: Path):
    """Copies minimal required files into /dev/shm for instant tmpfs inotify watch events."""
    shutil.rmtree(stage_dir, ignore_errors=True)
    (stage_dir / "tests").mkdir(parents=True)
    shutil.copy2(REPO_ROOT / "tests" / "common.typ", stage_dir / "tests" / "common.typ")
    shutil.copytree(REPO_ROOT / "experiments" / "009-loom-v3-stages" / "loom_v3",
                    stage_dir / "experiments" / "009-loom-v3-stages" / "loom_v3")
    dst_exp = stage_dir / "experiments" / "010-watch-topology-stress"
    dst_exp.mkdir(parents=True)
    for fn in ("tracker_v3.typ", "engine_wcc.typ", "doc_harness.typ"):
        shutil.copy2(EXP_DIR / fn, dst_exp / fn)
    return dst_exp


def run_watch_engine(engine: str, edits: list[dict], wcc_lines: dict, v3_lines: dict, timeout_s: float = 90.0):
    use_shm = Path("/dev/shm").is_dir()
    stage_dir = (Path("/dev/shm") if use_shm else Path("/tmp")) / f"loom_exp010_{os.getpid()}_{engine}"
    dst_exp = stage_sandbox(stage_dir)
    state_file = dst_exp / "state.typ"
    entry_file = dst_exp / "doc_harness.typ"
    out_pdf = stage_dir / "out.pdf"
    log_path = stage_dir / "watch.log"

    # Initial state before starting typst watch
    state_file.write_text(make_state_typ(edits[0]), encoding="utf-8")

    cmd = [
        "typst", "watch",
        "--root", str(stage_dir),
        "--ignore-system-fonts",
        "--creation-timestamp", "1700000000",
        "--input", f"engine={engine}",
        "--timings", str(stage_dir / "t-{n}.json"),
        str(entry_file),
        str(out_pdf),
    ]

    rows = []
    with open(log_path, "w", encoding="utf-8") as lf:
        proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        try:
            def wait_compile(n: int) -> float:
                t0 = time.time()
                while time.time() - t0 < timeout_s:
                    if proc.poll() is not None:
                        raise RuntimeError(f"[{engine}] typst watch exited early:\n{log_path.read_text(encoding='utf-8')}")
                    txt = log_path.read_text(encoding="utf-8", errors="replace")
                    if re.search(r"^error:", txt, re.M):
                        raise RuntimeError(f"[{engine}] typst compile error:\n{txt[-3000:]}")
                    ms = WATCH_RX.findall(txt)
                    if len(ms) >= n:
                        val, unit = ms[n - 1]
                        return float(val) * (1000.0 if unit == "s" else 1.0)
                    time.sleep(0.03)
                raise TimeoutError(f"[{engine}] Timeout waiting for compile #{n}:\n{log_path.read_text()[-2000:]}")

            def wait_trace(tf: Path):
                t0 = time.time()
                last_sz = -1
                while time.time() - t0 < timeout_s:
                    sz = tf.stat().st_size if tf.exists() else -1
                    if sz > 2 and sz == last_sz:
                        with open(tf, "rb") as f:
                            f.seek(-2, os.SEEK_END)
                            if b"]" in f.read(2):
                                time.sleep(0.08)
                                return
                    last_sz = sz
                    time.sleep(0.05)
                raise TimeoutError(f"[{engine}] Timeout waiting for trace {tf}")

            for idx, cfg in enumerate(edits, start=1):
                if idx > 1:
                    # Atomic write for reliable inotify trigger
                    tmp_s = dst_exp / "state.typ.tmp"
                    tmp_s.write_text(make_state_typ(cfg), encoding="utf-8")
                    os.replace(tmp_s, state_file)
                rep_ms = wait_compile(idx)
                tf = stage_dir / f"t-{idx - 1}.json"
                wait_trace(tf)
                hwm = read_hwm_mib(proc.pid)
                bd = analyze_trace(tf, engine, wcc_lines, v3_lines)
                bd["step"] = cfg["step"]
                bd["reported_ms"] = round(rep_ms, 2)
                bd["vmhwm_mib"] = hwm
                rows.append(bd)
                tf.unlink(missing_ok=True)
                print(
                    f"  [{engine:8s}] {cfg['step']:17s} | rep={rep_ms:6.1f}ms | weave={bd['weave_ms']:6.1f}ms "
                    f"(prep={bd['prep_ms']:5.1f}, kahn={bd['kahn_ms']:4.1f}, eval={bd['eval_box_ms']:5.1f}) | "
                    f"box H/M={bd['eval_box_hits']:4d}/{bd['eval_box_misses']:4d} | "
                    f"meas M={bd['measure_misses']:4d} | HWM={hwm} MiB",
                    flush=True,
                )
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
            shutil.rmtree(stage_dir, ignore_errors=True)
    return rows


def main():
    wcc_lines = find_def_lines(EXP_DIR / "engine_wcc.typ", {
        "weave": "#let weave(",
        "prep": "#let _prep(",
        "plan": "#let _plan-children(",
        "kahn": "#let _kahn-wcc(",
        "eval_box": "#let _eval-box(",
    })
    v3_lines = find_def_lines(REPO_ROOT / "experiments" / "009-loom-v3-stages" / "loom_v3" / "engine.typ", {
        "weave": "#let weave(",
        "extract": "#let _walk-extract(",
        "flatten": "#let _flatten-trees(",
        "pre": "#let _run-pre(",
        "reorder": "#let _reorder-siblings(",
        "intertwine": "#let _eval-node(",
    })
    edits = build_edit_sequence()

    # Also query WCC topology stats (how many WCCs & max WCC size at key steps!)
    print("=== EXP 010: REAL TYPST WATCH TOPOLOGY-STRESS BENCHMARK (S=80, ~911 Motifs) ===", flush=True)
    results = {}
    for eng in ("fixpoint", "naive", "wcc"):
        print(f"\n--- Running live `typst watch` session: {eng} ---", flush=True)
        results[eng] = run_watch_engine(eng, edits, wcc_lines, v3_lines)

    # Query exact WCC topology metrics for key steps via quick typst query
    topo_stats = {}
    stage_dir = (Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")) / f"loom_exp010_q_{os.getpid()}"
    dst_exp = stage_sandbox(stage_dir)
    try:
        for cfg in edits:
            (dst_exp / "state.typ").write_text(make_state_typ(cfg), encoding="utf-8")
            res = subprocess.run(
                ["typst", "query", "--root", str(stage_dir), "--ignore-system-fonts",
                 "--input", "engine=wcc", str(dst_exp / "doc_harness.typ"), "<wcc-stats>", "--field", "value", "--one"],
                capture_output=True, text=True, check=True,
            )
            topo_stats[cfg["step"]] = json.loads(res.stdout)
    finally:
        shutil.rmtree(stage_dir, ignore_errors=True)

    print("\n=== WCC TOPOLOGY STATS PER STEP ===", flush=True)
    for st, ts in topo_stats.items():
        print(f"  {st:17s} | wccs={ts['wcc-count']:2d} | max-wcc={ts['max-wcc']:2d} | cyclic-wccs={ts['cyclic-wccs']} | rounds={ts['container-rounds']}", flush=True)

    out_path = EXP_DIR / "watch_stress_results.json"
    out_path.write_text(json.dumps({"engines": results, "wcc_topology": topo_stats}, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved -> {out_path}", flush=True)


if __name__ == "__main__":
    main()
