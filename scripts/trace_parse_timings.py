#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [analysis]
#  Section : Abschnitt 6.3, Anhang D.4
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Extrahiert Weave-, Userland- und Engine-Zeiten sowie Callback-Aufrufe aus Typst --timings-Traces.

Usage: python3 scripts/trace_parse_timings.py <trace.json> [--json]
"""

import sys
import os
import re
import json
import mmap
import argparse

# Files whose line 4 defines `tracked-weave` (the runners of the benchmark scripts).
WEAVE_FILE_KEYS = ["active_engine", "runner_"]

# A "func call" event as Typst writes it into a --timings trace (one JSON
# array of objects with the fields in this order, e.g.
#   {"name":"func call","cat":"typst","ph":"B","ts":950.244,"pid":1,"tid":1,
#    "args":{"file":"\"/code/tracker.typ\"","line":2}}).
FUNC_CALL_EVENT = re.compile(
    rb'\{"name":"func call","cat":"typst","ph":"([BE])","ts":(-?[0-9][0-9.eE+-]*),'
    rb'"pid":-?\d+,"tid":-?\d+,"args":\{"file":"((?:[^"\\]|\\.)*)","line":(\d+)\}\}')
# Every occurrence of the event name, whatever the formatting of the event.
FUNC_CALL_NAME = re.compile(rb'"func call"')
WEAVE_FILE_KEYS_RAW = [k.encode() for k in WEAVE_FILE_KEYS]


def _zero_metrics():
    return {
        "weave_ms": 0.0,
        "scope_ms": 0.0,
        "measure_ms": 0.0,
        "draw_ms": 0.0,
        "user_ms": 0.0,
        "overhead_ms": 0.0,
        "scope_calls": 0,
        "measure_calls": 0,
        "draw_calls": 0,
        "total_calls": 0,
    }


def _json_number(raw):
    """A JSON number token as json.load returns it (int unless it has a
    fraction or an exponent)."""
    text = raw.decode("ascii")
    if "." in text or "e" in text or "E" in text:
        return float(text)
    return int(text)


def _scan_trace(trace_path):
    """The weave events [(ph, ts)] and the tracker events [(ph, ts, line)] of a
    trace, in trace order, found by a regex over the raw bytes (the file is
    memory-mapped, not loaded): the traces of 07 have 500-900 MB, and
    json.load needs several GB for them. Returns None when this fast path does
    not apply: the file is not one JSON array (e.g. truncated), or some
    "func call" event does not have the expected form; the caller then parses
    the file with json.load."""
    with open(trace_path, "rb") as f:
        if os.fstat(f.fileno()).st_size == 0:
            return None
        with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
            if not data[:64].lstrip().startswith(b"[") or not data[-64:].rstrip().endswith(b"]"):
                return None
            weave = []
            tracker = []
            matched = 0
            for m in FUNC_CALL_EVENT.finditer(data):
                matched += 1
                file = m.group(3)
                line = int(m.group(4))
                if line == 4 and any(k in file for k in WEAVE_FILE_KEYS_RAW):
                    weave.append((m.group(1).decode(), _json_number(m.group(2))))
                if line in (1, 2, 3) and b"tracker.typ" in file:
                    tracker.append((m.group(1).decode(), _json_number(m.group(2)), line))
            total = sum(1 for _ in FUNC_CALL_NAME.finditer(data))
    if matched != total:
        return None
    return weave, tracker


def _load_trace(data):
    """The same event lists as _scan_trace, from the parsed JSON."""
    weave = []
    tracker = []
    for e in data:
        if e.get("name") != "func call":
            continue
        args = e.get("args") or {}
        file = args.get("file") or ""
        line = args.get("line")
        if line == 4 and any(k in file for k in WEAVE_FILE_KEYS):
            weave.append((e.get("ph"), e.get("ts", 0)))
        if "tracker.typ" in file and line in (1, 2, 3):
            tracker.append((e.get("ph"), e.get("ts", 0), line))
    return weave, tracker


def parse_trace_file(trace_path):
    # Same result as parsing the whole trace with json.load (the fallback).
    try:
        events = _scan_trace(trace_path)
    except Exception:
        events = None
    if events is None:
        try:
            with open(trace_path, "r", encoding="utf-8") as f:
                data = json.load(f)
        except Exception:
            return _zero_metrics()
        events = _load_trace(data)
    weave_events, tracker_events = events

    # 1. Weave intervals: outermost calls of tracked-weave (line 4)
    weave_intervals = []
    depth = 0
    start_ts = 0
    total_weave_us = 0

    for ph, ts in weave_events:
        if ph == "B":
            if depth == 0:
                start_ts = ts
            depth += 1
        elif ph == "E":
            depth -= 1
            if depth == 0:
                total_weave_us += (ts - start_ts)
                weave_intervals.append((start_ts, ts))

    def is_inside_weave(ts):
        if not weave_intervals:
            return True
        for (w_start, w_end) in weave_intervals:
            if w_start <= ts <= w_end:
                return True
        return False

    # 2. Collect tracker events inside weave
    scope_events = []
    measure_events = []
    draw_events = []

    for ph, ts, line in tracker_events:
        if is_inside_weave(ts):
            if line == 1:
                scope_events.append((ph, ts))
            elif line == 2:
                measure_events.append((ph, ts))
            elif line == 3:
                draw_events.append((ph, ts))

    def calc_duration_and_calls(events):
        d = 0
        s = 0
        tot = 0
        calls = 0
        for ph, ts in events:
            if ph == "B":
                if d == 0:
                    s = ts
                d += 1
                calls += 1
            elif ph == "E":
                d -= 1
                if d == 0:
                    tot += (ts - s)
        return tot, calls

    weave_ms = total_weave_us / 1000.0
    scope_us, scope_calls = calc_duration_and_calls(scope_events)
    measure_us, measure_calls = calc_duration_and_calls(measure_events)
    draw_us, draw_calls = calc_duration_and_calls(draw_events)

    scope_ms = scope_us / 1000.0
    measure_ms = measure_us / 1000.0
    draw_ms = draw_us / 1000.0
    user_ms = scope_ms + measure_ms + draw_ms
    overhead_ms = max(0.0, weave_ms - user_ms)
    total_calls = scope_calls + measure_calls + draw_calls

    return {
        "weave_ms": round(weave_ms, 2),
        "scope_ms": round(scope_ms, 2),
        "measure_ms": round(measure_ms, 2),
        "draw_ms": round(draw_ms, 2),
        "user_ms": round(user_ms, 2),
        "overhead_ms": round(overhead_ms, 2),
        "scope_calls": scope_calls,
        "measure_calls": measure_calls,
        "draw_calls": draw_calls,
        "total_calls": total_calls,
    }

def compute_stats(values):
    if not values:
        return 0.0, 0.0, 0.0
    if len(values) == 1:
        return round(values[0], 2), 0.0, 0.0
    
    sorted_vals = sorted(values)
    n = len(sorted_vals)
    if n >= 8:
        sample = sorted_vals[2:-2]
    elif n >= 5:
        sample = sorted_vals[1:-1]
    else:
        sample = sorted_vals
        
    mean_val = sum(sample) / len(sample)
    variance = sum((x - mean_val) ** 2 for x in sample) / (len(sample) - 1) if len(sample) > 1 else 0.0
    std_val = variance ** 0.5
    cv_pct = (std_val / mean_val * 100.0) if mean_val > 0 else 0.0
    return round(mean_val, 2), round(std_val, 2), round(cv_pct, 1)

def aggregate_traces(trace_paths):
    all_metrics = [parse_trace_file(p) for p in trace_paths]
    if not all_metrics:
        return {}

    w_mean, w_std, w_cv = compute_stats([m["weave_ms"] for m in all_metrics])
    u_mean, u_std, u_cv = compute_stats([m["user_ms"] for m in all_metrics])
    s_mean, s_std, s_cv = compute_stats([m["scope_ms"] for m in all_metrics])
    m_mean, m_std, m_cv = compute_stats([m["measure_ms"] for m in all_metrics])
    d_mean, d_std, d_cv = compute_stats([m["draw_ms"] for m in all_metrics])
    o_mean, o_std, o_cv = compute_stats([m["overhead_ms"] for m in all_metrics])
    
    first = all_metrics[0]
    return {
        "weave_ms": w_mean,
        "weave_std": w_std,
        "weave_cv": w_cv,
        "user_ms": u_mean,
        "scope_ms": s_mean,
        "measure_ms": m_mean,
        "draw_ms": d_mean,
        "overhead_ms": o_mean,
        "scope_calls": first["scope_calls"],
        "measure_calls": first["measure_calls"],
        "draw_calls": first["draw_calls"],
        "total_calls": first["total_calls"],
        "runs": len(all_metrics),
    }

def main():
    parser = argparse.ArgumentParser(description="Extract timing metrics and call counts from Typst trace JSON.")
    parser.add_argument("trace_files", nargs="+", help="Path to trace JSON file(s)")
    parser.add_argument("--json", action="store_true", help="Output full JSON object")
    parser.add_argument("--field", help="Extract single field value (e.g. weave_ms, total_calls, scope_calls)")
    parser.add_argument("--table", action="store_true", help="Output formatted breakdown table")
    args = parser.parse_args()

    if len(args.trace_files) == 1:
        metrics = parse_trace_file(args.trace_files[0])
        metrics["weave_std"] = 0.0
        metrics["weave_cv"] = 0.0
    else:
        metrics = aggregate_traces(args.trace_files)

    if args.json:
        print(json.dumps(metrics))
    elif args.field:
        val = metrics.get(args.field, 0)
        if isinstance(val, float):
            print(f"{val:.2f}")
        else:
            print(f"{val}")
    elif args.table:
        w = metrics["weave_ms"]
        w_std = metrics.get("weave_std", 0.0)
        w_cv = metrics.get("weave_cv", 0.0)
        u = metrics["user_ms"]
        o = metrics["overhead_ms"]
        s_ms, s_c = metrics["scope_ms"], metrics["scope_calls"]
        m_ms, m_c = metrics["measure_ms"], metrics["measure_calls"]
        d_ms, d_c = metrics["draw_ms"], metrics["draw_calls"]
        tot_c = metrics["total_calls"]
        print(f"Weave Total    : {w:8.2f} ms ± {w_std:.2f} ms (CV: {w_cv:.1f}%)")
        print(f"  - Userland   : {u:8.2f} ms ({(u/w*100 if w>0 else 0):5.1f}%) [Calls: {tot_c}]")
        print(f"      • Scope  : {s_ms:8.2f} ms ({s_c} calls)")
        print(f"      • Measure: {m_ms:8.2f} ms ({m_c} calls)")
        print(f"      • Draw   : {d_ms:8.2f} ms ({d_c} calls)")
        print(f"  - Overhead   : {o:8.2f} ms ({(o/w*100 if w>0 else 0):5.1f}%)")
    else:
        # Default: bash-friendly assignment string
        print(f"WEAVE={metrics['weave_ms']:.2f} WEAVE_STD={metrics.get('weave_std', 0.0):.2f} WEAVE_CV={metrics.get('weave_cv', 0.0):.1f} SCOPE={metrics['scope_ms']:.2f} MEASURE={metrics['measure_ms']:.2f} DRAW={metrics['draw_ms']:.2f} USER={metrics['user_ms']:.2f} OVERHEAD={metrics['overhead_ms']:.2f} SCOPE_CALLS={metrics['scope_calls']} MEASURE_CALLS={metrics['measure_calls']} DRAW_CALLS={metrics['draw_calls']} TOTAL_CALLS={metrics['total_calls']}")

if __name__ == "__main__":
    main()

