#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [analysis]
#  Section : Kapitel 7, Anhang D.4
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Wertet Traces und Rohdaten von bench_first_compile.py aus (getrimmte Mittel, Phasen, Cache-Treffer, summary.json/md).

Usage: python3 scripts/trace_analyze_series.py <series-dir> [--jobs 4] [--summary-only]
"""

from __future__ import annotations

import argparse
import json
import math
import mmap
import os
import re
import shutil
import statistics
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import trace_parse_timings as parse_timings  # noqa: E402

EVENT_RX = re.compile(
    rb'\{"name":"((?:[^"\\]|\\.)*)","cat":"[^"]*","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":(?:null|\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\})\}')
PH_RX = re.compile(rb'"ph":')
WEAVE_KEYS = [k.encode() for k in parse_timings.WEAVE_FILE_KEYS]
KINDS = {1: "S", 2: "M", 3: "D"}


def _num(raw: bytes) -> float:
    return float(raw)


def analyze_bytes(data, phase_funcs: dict) -> dict:
    """Single pass over all events of a trace (see the module docstring)."""
    # frame: [is_func_call, kind, ts_begin, n_children, first_child_leaf_fc, role]
    #   role: 0 other, 1 weave, 2 tracker, 3 phase function
    stack = []
    weave_depth = 0
    weave_start = 0.0
    weave_us = 0.0
    weave_spans = 0
    kind_depth = {1: 0, 2: 0, 3: 0}
    kind_start = {1: 0.0, 2: 0.0, 3: 0.0}
    kind_us = {1: 0.0, 2: 0.0, 3: 0.0}
    kind_calls = {1: 0, 2: 0, 3: 0}
    phase_depth = 0
    phases = []          # [name, start, dur_us, counters...]
    cur = None
    hits = {1: 0, 2: 0, 3: 0}
    hit_us = {1: 0.0, 2: 0.0, 3: 0.0}
    all_us = {1: 0.0, 2: 0.0, 3: 0.0}
    matched = 0
    first_ts = None
    for m in EVENT_RX.finditer(data):
        matched += 1
        ph = m.group(2)
        ts = _num(m.group(3))
        if first_ts is None:
            first_ts = ts
        if ph == b"B":
            fc = m.group(1) == b"func call"
            role = 0
            kind = 0
            if fc and m.group(4) is not None:
                file = m.group(4)
                line = int(m.group(5))
                if line == 4 and any(k in file for k in WEAVE_KEYS):
                    role = 1
                    if weave_depth == 0:
                        weave_start = ts
                    weave_depth += 1
                elif line in (1, 2, 3) and b"tracker.typ" in file:
                    if weave_depth > 0:
                        role = 2
                        kind = line
                        if kind_depth[kind] == 0:
                            kind_start[kind] = ts
                        kind_depth[kind] += 1
                        kind_calls[kind] += 1
                        if cur is not None:
                            cur[3 + 6 * (kind - 1)] += 1
                else:
                    name = phase_funcs.get((file, line))
                    if name is not None:
                        role = 3
                        if phase_depth == 0:
                            cur = [name, ts, 0.0] + [0, 0, 0.0, 0.0, 0, 0] * 3
                            phases.append(cur)
                        phase_depth += 1
            if stack:
                stack[-1][3] += 1
            stack.append([fc, kind, ts, 0, False, role])
        else:
            f = stack.pop()
            if stack:
                p = stack[-1]
                if p[3] == 1:
                    p[4] = f[0] and f[3] == 0
            role = f[5]
            if role == 1:
                weave_depth -= 1
                if weave_depth == 0:
                    weave_us += ts - weave_start
                    weave_spans += 1
            elif role == 2:
                kind = f[1]
                kind_depth[kind] -= 1
                if kind_depth[kind] == 0:
                    kind_us[kind] += ts - kind_start[kind]
                dur = ts - f[2]
                hit = f[3] == 0 or (f[3] == 1 and f[4])
                all_us[kind] += dur
                if hit:
                    hits[kind] += 1
                    hit_us[kind] += dur
                if cur is not None and phase_depth > 0:
                    base = 3 + 6 * (kind - 1)
                    cur[base + 2] += dur
                    if hit:
                        cur[base + 1] += 1
                        cur[base + 3] += dur
            elif role == 3:
                phase_depth -= 1
                if phase_depth == 0 and cur is not None:
                    cur[2] = ts - cur[1]
                    cur = None
    total = sum(1 for _ in PH_RX.finditer(data))
    if matched != total:
        raise ValueError(f"only {matched} of {total} events matched")
    if stack:
        raise ValueError(f"{len(stack)} events not closed")
    weave_ms = weave_us / 1000
    sm, mm, dm = kind_us[1] / 1000, kind_us[2] / 1000, kind_us[3] / 1000
    user = sm + mm + dm
    out = {
        "weave_ms": round(weave_ms, 3), "scope_ms": round(sm, 3), "measure_ms": round(mm, 3),
        "draw_ms": round(dm, 3), "user_ms": round(user, 3), "overhead_ms": round(max(0.0, weave_ms - user), 3),
        "scope_calls": kind_calls[1], "measure_calls": kind_calls[2], "draw_calls": kind_calls[3],
        "weave_spans": weave_spans, "events": matched,
        "hits": {KINDS[k]: hits[k] for k in KINDS},
        "hit_ms": {KINDS[k]: round(hit_us[k] / 1000, 3) for k in KINDS},
        "call_ms": {KINDS[k]: round(all_us[k] / 1000, 3) for k in KINDS},
        "phases": [],
    }
    for p in phases:
        d = {"fn": p[0], "start_ms": round((p[1] - weave_start) / 1000, 3), "dur_ms": round(p[2] / 1000, 3)}
        for k in (1, 2, 3):
            b = 3 + 6 * (k - 1)
            d[KINDS[k]] = p[b]
            d[KINDS[k] + "_hits"] = p[b + 1]
            d[KINDS[k] + "_ms"] = round(p[b + 2] / 1000, 3)
            d[KINDS[k] + "_hit_ms"] = round(p[b + 3] / 1000, 3)
        out["phases"].append(d)
    return out


def analyze_trace(args) -> tuple[str, dict]:
    trace, phase_list, zstd, check = args
    # The trace writes the file as a JSON string that contains the quoted path,
    # "file":"\"/code/...\"", so the regex group holds the bytes \"/code/...\".
    phase_funcs = {(b'\\"' + p["file"].encode() + b'\\"', p["line"]): p["name"] for p in phase_list}
    tmp = Path("/dev/shm") / f"series_analysis_{os.getpid()}.json"
    try:
        subprocess.run([zstd, "-d", "-q", "-f", str(trace), "-o", str(tmp)], check=True)
        with open(tmp, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
            res = analyze_bytes(data, phase_funcs)
        if check:
            ref = parse_timings.parse_trace_file(str(tmp))
            diffs = {k: (res[k], ref[k]) for k in ref
                     if k in res and abs(float(res[k]) - float(ref[k])) > 0.011}
            res["parse_timings_check"] = "ok" if not diffs else diffs
    except Exception as e:  # noqa: BLE001
        res = {"error": repr(e)}
    finally:
        tmp.unlink(missing_ok=True)
    return trace.name, res


# --------------------------------------------------------------------------- statistics

def trimmed(values: list[float], frac: float = 0.2) -> float:
    xs = sorted(values)
    k = int(math.floor(frac * len(xs)))
    xs = xs[k:len(xs) - k] if k and len(xs) > 2 * k else xs
    return sum(xs) / len(xs)


def stats(values: list[float]) -> dict:
    if not values:
        return {}
    return {
        "n": len(values), "tmean": round(trimmed(values), 3), "median": round(statistics.median(values), 3),
        "min": round(min(values), 3), "max": round(max(values), 3), "mean": round(statistics.mean(values), 3),
        "sd": round(statistics.stdev(values), 3) if len(values) > 1 else 0.0,
    }


def phase_groups(engine: str, phases: list[dict]) -> dict:
    """Phase labels of one trace: name -> (dur_ms, S, S_hits, M, M_hits, D, S_ms, M_ms, D_ms, ...)."""
    groups: dict[str, dict] = {}

    def add(label, p):
        g = groups.setdefault(label, {"dur_ms": 0.0, "calls": 0})
        g["dur_ms"] += p["dur_ms"]
        g["calls"] += 1
        for k in ("S", "M", "D"):
            for suffix in ("", "_hits", "_ms", "_hit_ms"):
                g[k + suffix] = g.get(k + suffix, 0) + p[k + suffix]

    if engine == "current-release":
        for i, p in enumerate(phases):
            add("draw pass" if i == len(phases) - 1 else "measure passes", p)
    elif engine == "remeasure":
        names = {"preprocess": "phase 0", "measure-level": "measure passes", "construct": "phase 2"}
        for p in phases:
            add(names[p["fn"]], p)
    elif engine == "state-tree":
        names = {"preprocess": "phase 0", "eval-level": "measure passes", "prune-level": "recording pass",
                 "eval-pruned": "recording pass", "complete": "completion", "construct": "phase 2"}
        for p in phases:
            add(names[p["fn"]], p)
    elif engine == "escalating":
        names = {"preprocess": "phase 0", "eval-fresh": "rounds", "eval-full": "rounds", "eval-partial": "rounds",
                 "complete": "completion", "construct": "phase 2"}
        for p in phases:
            add(names[p["fn"]], p)
    for g in groups.values():
        for k in g:
            if isinstance(g[k], float):
                g[k] = round(g[k], 3)
    return groups


def summarize(out: Path) -> dict:
    variants = json.loads((out / "variants.json").read_text())
    recs = [json.loads(line) for line in (out / "raw.jsonl").read_text().splitlines()]
    analysis = {}
    ap = out / "analysis.jsonl"
    if ap.exists():
        for line in ap.read_text().splitlines():
            r = json.loads(line)
            analysis[r["trace"]] = r["result"]
    final = [r for r in recs if r.get("final")]
    failed = [r for r in final if r["rc"] != 0]
    measured = [r for r in final if r["rc"] == 0 and r["run"] > 0]
    groups: dict[str, list[dict]] = {}
    for r in measured:
        groups.setdefault(r["key"], []).append(r)

    pdf_by_test: dict[str, set] = {}
    for r in final:
        if r["rc"] == 0:
            pdf_by_test.setdefault(r.get("pdf_group", r["test"]), set()).add(r["pdf_sha256"])

    summary = {"groups": {}, "pdf": {t: sorted(h) for t, h in pdf_by_test.items()},
               "pdf_identical": {t: len(h) == 1 for t, h in pdf_by_test.items()},
               "failed": [{k: r[k] for k in ("run", "key", "stderr") if k in r} for r in failed],
               "repeated": {}, "missing_analysis": []}
    rep: dict[str, int] = {}
    for r in recs:
        if r.get("disturbed") and not r.get("final"):
            rep[r["key"]] = rep.get(r["key"], 0) + 1
    summary["repeated"] = rep
    summary["repeated_total"] = sum(rep.values())
    summary["still_disturbed"] = [{"run": r["run"], "key": r["key"], "disturbed": r["disturbed"]}
                                  for r in final if r.get("disturbed")]
    summary["compiles_total"] = len(recs)

    for key, rs in sorted(groups.items()):
        r0 = rs[0]
        engine = variants[r0["variant"]]["engine"]
        g = {"part": r0["part"], "test": r0["test"], "variant": r0["variant"], "mode": r0["mode"],
             "engine": engine, "runs": sorted(r["run"] for r in rs)}
        g["cpu_ms"] = stats([r["cpu_ms"] for r in rs])
        g["wall_ms"] = stats([r["wall_ms"] for r in rs])
        g["utime_ms"] = stats([r["utime_ms"] for r in rs])
        g["stime_ms"] = stats([r["stime_ms"] for r in rs])
        g["maxrss_mib"] = stats([r["maxrss_kib"] / 1024 for r in rs])
        g["values"] = {"cpu_ms": [r["cpu_ms"] for r in rs], "wall_ms": [r["wall_ms"] for r in rs],
                       "maxrss_kib": [r["maxrss_kib"] for r in rs]}
        if r0["part"] == "T":
            res = []
            for r in rs:
                a = analysis.get(r.get("trace", ""))
                if a is None or "error" in a:
                    summary["missing_analysis"].append(r.get("trace") or key)
                    continue
                res.append(a)
            if res:
                for field in ("weave_ms", "user_ms", "overhead_ms", "scope_ms", "measure_ms", "draw_ms"):
                    g[field] = stats([a[field] for a in res])
                    g["values"][field] = [a[field] for a in res]
                calls = {(a["scope_calls"], a["measure_calls"], a["draw_calls"]) for a in res}
                g["calls"] = [list(c) for c in sorted(calls)]
                g["calls_constant"] = len(calls) == 1
                hitsets = {json.dumps(a["hits"], sort_keys=True) for a in res}
                g["hits"] = [json.loads(h) for h in sorted(hitsets)]
                g["hit_ms"] = {k: stats([a["hit_ms"][k] for a in res]) for k in ("S", "M", "D")}
                g["call_ms"] = {k: stats([a["call_ms"][k] for a in res]) for k in ("S", "M", "D")}
                per = [phase_groups(engine, a["phases"]) for a in res]
                labels = sorted({lab for p in per for lab in p})
                g["phases"] = {}
                for lab in labels:
                    rows = [p[lab] for p in per if lab in p]
                    ph = {"dur_ms": stats([x["dur_ms"] for x in rows])}
                    for fld in ("calls", "S", "S_hits", "M", "M_hits", "D", "D_hits"):
                        vals = {x[fld] for x in rows}
                        ph[fld] = sorted(vals)[0] if len(vals) == 1 else sorted(vals)
                    for fld in ("S_ms", "M_ms", "D_ms", "S_hit_ms", "M_hit_ms", "D_hit_ms"):
                        ph[fld] = stats([x[fld] for x in rows])
                    g["phases"][lab] = ph
        summary["groups"][key] = g
    return summary


def fmt(x, nd=2):
    return "-" if x is None else f"{x:.{nd}f}"


def write_md(out: Path, summary: dict) -> None:
    env = json.loads((out / "environment.json").read_text())
    lines = ["# Series summary", "", f"Directory: `{out}`", "",
             f"- Date: {env['date']}", f"- typst: {env['typst']}", f"- kernel: {env['kernel']}",
             f"- commit: {env['git_commit']}", f"- compiles: {summary['compiles_total']}, repeated: "
             f"{summary['repeated_total']}, still disturbed: {len(summary['still_disturbed'])}, failed: "
             f"{len(summary['failed'])}", ""]
    lines += ["## PDF parity", ""]
    for t, same in sorted(summary["pdf_identical"].items()):
        lines.append(f"- {t}: {'identical' if same else 'DIFFERENT'} ({', '.join(h[:12] for h in summary['pdf'][t])})")
    lines += ["", "## Part T (weave with --timings): trimmed mean / median / min / max in ms", "",
              "| test | variant | mode | n | weave | median | min | max | user | engine | S/M/D calls | hits S/M/D |",
              "| :-- | :-- | :-- | --: | --: | --: | --: | --: | --: | --: | :-- | :-- |"]
    for key, g in summary["groups"].items():
        if g["part"] != "T" or "weave_ms" not in g:
            continue
        w = g["weave_ms"]
        hits = g["hits"][0] if g["hits"] else {}
        lines.append(f"| {g['test']} | {g['variant']} | {g['mode']} | {w['n']} | {fmt(w['tmean'])} | "
                     f"{fmt(w['median'])} | {fmt(w['min'])} | {fmt(w['max'])} | {fmt(g['user_ms']['tmean'])} | "
                     f"{fmt(g['overhead_ms']['tmean'])} | {'/'.join(map(str, g['calls'][0]))}"
                     f"{'' if g['calls_constant'] else ' (varies)'} | "
                     f"{hits.get('S', '-')}/{hits.get('M', '-')}/{hits.get('D', '-')} |")
    lines += ["", "## Part N (complete compile without --timings): CPU time trimmed mean / median / min / max in ms, "
              "peak RSS median in MiB", "",
              "| test | variant | mode | n | CPU | median | min | max | wall | RSS |",
              "| :-- | :-- | :-- | --: | --: | --: | --: | --: | --: | --: |"]
    for key, g in summary["groups"].items():
        if g["part"] != "N":
            continue
        c = g["cpu_ms"]
        lines.append(f"| {g['test']} | {g['variant']} | {g['mode']} | {c['n']} | {fmt(c['tmean'], 1)} | "
                     f"{fmt(c['median'], 1)} | {fmt(c['min'], 1)} | {fmt(c['max'], 1)} | "
                     f"{fmt(g['wall_ms']['tmean'], 1)} | {fmt(g['maxrss_mib']['median'], 1)} |")
    lines += ["", "## Phases (part T): trimmed mean of the duration in ms; calls S/M/D and hits", ""]
    for key, g in summary["groups"].items():
        if g["part"] != "T" or not g.get("phases"):
            continue
        parts = []
        for lab, ph in g["phases"].items():
            parts.append(f"{lab} {fmt(ph['dur_ms']['tmean'])} ms (S {ph['S']}/{ph['S_hits']}, "
                         f"M {ph['M']}/{ph['M_hits']}, D {ph['D']})")
        lines.append(f"- {g['test']} {g['variant']} {g['mode']}: " + "; ".join(parts))
    if summary["repeated"]:
        lines += ["", "## Repeated compiles", ""]
        for k, n in sorted(summary["repeated"].items()):
            lines.append(f"- {k}: {n}")
    (out / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("out", type=Path)
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--zstd", default=shutil.which("zstd"))
    ap.add_argument("--summary-only", action="store_true")
    ap.add_argument("--check-parse-timings", type=int, default=0, metavar="N",
                    help="compare the first N analyzed traces with parse_timings.py")
    args = ap.parse_args()
    out = args.out.resolve()
    variants = json.loads((out / "variants.json").read_text())
    ap_path = out / "analysis.jsonl"
    if not args.summary_only:
        if not args.zstd:
            sys.exit("error: zstd not found")
        done = set()
        if ap_path.exists():
            done = {json.loads(line)["trace"] for line in ap_path.read_text().splitlines()}
        recs = [json.loads(line) for line in (out / "raw.jsonl").read_text().splitlines()]
        todo = [r for r in recs if r.get("final") and r.get("trace") and r["trace"] not in done]
        # big traces first, so the pool stays busy at the end
        todo.sort(key=lambda r: -(out / "traces" / r["trace"]).stat().st_size)
        jobs = []
        for i, r in enumerate(todo):
            jobs.append((out / "traces" / r["trace"], variants[r["variant"]]["phase_functions"], args.zstd,
                         i < args.check_parse_timings))
        print(f"analyzing {len(jobs)} traces with {args.jobs} jobs", flush=True)
        with open(ap_path, "a") as f, ProcessPoolExecutor(max_workers=args.jobs) as pool:
            futs = [pool.submit(analyze_trace, j) for j in jobs]
            for n, fut in enumerate(as_completed(futs), 1):
                name, res = fut.result()
                f.write(json.dumps({"trace": name, "result": res}) + "\n")
                f.flush()
                if "error" in res:
                    print(f"ERROR {name}: {res['error']}", flush=True)
                if n % 50 == 0 or n == len(futs):
                    print(f"{n}/{len(futs)} traces", flush=True)
    summary = summarize(out)
    (out / "summary.json").write_text(json.dumps(summary, indent=1), encoding="utf-8")
    write_md(out, summary)
    print(f"summary: {out / 'summary.md'}")
    bad = [t for t, same in summary["pdf_identical"].items() if not same]
    if bad or summary["failed"] or summary["missing_analysis"]:
        print(f"PROBLEMS: pdf differs {bad}, failed {len(summary['failed'])}, "
              f"missing analysis {len(summary['missing_analysis'])}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
