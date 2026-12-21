#!/usr/bin/env python3
"""Plot Experiment 005 charts: eviction cliff + 22-edit RAM plateau + Typst 0.15 hash matrix."""

from __future__ import annotations

import json
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

DIR = Path(__file__).resolve().parent
CHARTS = DIR / "charts"
CHARTS.mkdir(parents=True, exist_ok=True)

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 9.5,
    "axes.titlesize": 10.5,
    "axes.titleweight": "bold",
    "axes.spines.top": False,
    "axes.spines.right": False,
    "axes.grid": True,
    "grid.alpha": 0.28,
    "grid.linestyle": "--",
})

C_LOOM2 = "#0f766e"
C_ESC = "#d97706"
C_STATE = "#dc2626"
C_FAST = "#0d9488"
C_SLOW = "#e11d48"
C_BASE = "#64748b"


def plot_eviction_ram():
    data = json.loads((DIR / "eviction_ram_results.json").read_text(encoding="utf-8"))
    fig, axes = plt.subplots(1, 3, figsize=(15.5, 4.6), dpi=160)

    # Panel A: Exact evict(10) cliff
    ax = axes[0]
    cliff = data["eviction_cliff"]
    labels = ["gap=0\n(re-hit)", "gap=8", "gap=9", "gap=10", "gap=11"]
    vals = [
        cliff["immediate_hit_ms"],
        cliff["gaps"]["8"]["return_ms"],
        cliff["gaps"]["9"]["return_ms"],
        cliff["gaps"]["10"]["return_ms"],
        cliff["gaps"]["11"]["return_ms"],
    ]
    verdicts = ["HIT"] + [cliff["gaps"][str(g)]["verdict"] for g in (8, 9, 10, 11)]
    colors = [C_FAST if v == "HIT" else C_SLOW for v in verdicts]
    bars = ax.bar(labels, vals, color=colors, width=0.58, edgecolor="#1e293b", linewidth=0.6)
    ax.axvline(2.5, color="#334155", linestyle="--", linewidth=1.2)
    ax.annotate(
        "age = 11 > 10\nevict(10) purges!",
        xy=(2.5, max(vals) * 0.72),
        xytext=(0.55, max(vals) * 0.72),
        fontsize=8.5,
        color="#991b1b",
        fontweight="bold",
        va="center",
        arrowprops=dict(arrowstyle="->", color="#991b1b", lw=1.2),
    )
    for b, v, vd in zip(bars, vals, verdicts):
        ax.text(b.get_x() + b.get_width() / 2, v + max(vals) * 0.025, f"{v:.1f} ms\n({vd})",
                ha="center", va="bottom", fontsize=8, fontweight="bold")
    ax.set_ylabel("Watch compile time (ms)")
    ax.set_title("A. Exact comemo::evict(10) Cliff")
    ax.set_ylim(0, max(vals) * 1.24)

    # Panel B: Pure comemo RAM plateau
    ax = axes[1]
    pts = data["pure_ram_plateau"]["points"]
    xs = [p["edit"] for p in pts]
    rss = [p["VmRSS"] for p in pts]
    hwm = [p["VmHWM"] for p in pts]
    ax.plot(xs, rss, color=C_LOOM2, linewidth=2.2, marker="o", markersize=4, label="VmRSS (resident)")
    ax.plot(xs, hwm, color=C_ESC, linewidth=1.6, linestyle="--", label="VmHWM (peak)")
    ax.axvline(11, color="#334155", linestyle="--", linewidth=1.2)
    ax.text(11.3, min(rss) + (max(hwm) - min(rss)) * 0.15, "Edit 11:\nevict(10)\nplateau", fontsize=8.5, color="#334155", fontweight="bold")
    ax.set_xlabel("Consecutive unique-key edits in typst watch")
    ax.set_ylabel("Memory (MiB)")
    ax.set_title("B. Pure comemo Cache Ramp -> Plateau")
    ax.legend(frameon=True, fontsize=8.5, loc="lower right")

    # Panel C: Real Test 11 (S=80, links=0.3) 22-edit RAM curves
    ax = axes[2]
    style = {
        "loom:comemo-scope:scope": ("Loom v2 (comemo-scope)", C_LOOM2),
        "loom:escalating:local":   ("Loom v1 (escalating)", C_ESC),
        "typst:document":          ("Native typst state (doc)", C_STATE),
    }
    for spec, (label, col) in style.items():
        if spec not in data["t11_curves"]:
            continue
        cpts = data["t11_curves"][spec]["points"]
        cxs = [p["edit"] for p in cpts]
        crss = [p["VmRSS"] for p in cpts]
        chwm = [p["VmHWM"] for p in cpts]
        ax.plot(cxs, crss, color=col, linewidth=2.2, marker="o", markersize=3.5, label=f"{label} RSS")
        ax.plot(cxs, chwm, color=col, linewidth=1.1, linestyle=":", alpha=0.8)
    ax.axvline(11, color="#334155", linestyle="--", linewidth=1.2)
    ax.text(11.3, 80, "Edit 11\nevict(10)", fontsize=8.5, color="#334155", fontweight="bold")
    ax.set_xlabel("Consecutive distinct-SP edits in typst watch")
    ax.set_ylabel("Memory (MiB)")
    ax.set_title("C. Test 11 (S=80, links=0.3): RSS & Peak HWM")
    ax.legend(frameon=True, fontsize=8, loc="upper left")

    fig.suptitle("Typst 0.15.0 comemo::evict(10) Eviction Mechanics & RAM Plateau under typst watch", fontsize=12, fontweight="bold", y=1.01)
    fig.tight_layout()
    out = CHARTS / "01_eviction_and_ram_plateau.png"
    fig.savefig(out, bbox_inches="tight")
    plt.close(fig)
    print(f"Wrote {out}")


def plot_hash_matrix():
    p = DIR / "rust_internals_results.json"
    if not p.exists():
        return
    data = json.loads(p.read_text(encoding="utf-8"))
    hm = data["value_hash_matrix"]

    fig, axes = plt.subplots(1, 2, figsize=(13.5, 4.8), dpi=160)

    # Panel A: Pass-arg 2,000 cache hits
    ax = axes[0]
    order_a = [
        ("baseline_int",     "int (baseline)",          C_BASE),
        ("metadata_dict",    "metadata(Dict) [HashLock]", C_FAST),
        ("closure_dict",     "() => Dict [LazyHash]",    C_FAST),
        ("bytes_dict",       "bytes(json) [LazyHash]",   C_FAST),
        ("metadata_mod_400", "metadata(Mod) [HashLock]", C_FAST),
        ("raw_module_400",   "raw Module [NO cache!]",   C_SLOW),
        ("raw_dict",         "raw Dict [NO cache!]",     C_SLOW),
        ("func_with_dict",   "fn.with(Dict) [NO cache!]",C_SLOW),
        ("raw_array",        "raw Array [NO cache!]",    C_SLOW),
    ]
    labels = [x[1] for x in order_a]
    vals = [hm["pass_2000_hits"][x[0]] for x in order_a]
    cols = [x[2] for x in order_a]
    y = np.arange(len(labels))
    bars = ax.barh(y, vals, color=cols, height=0.62, edgecolor="#1e293b", linewidth=0.5)
    ax.set_yticks(y)
    ax.set_yticklabels(labels)
    ax.invert_yaxis()
    for b, v in zip(bars, vals):
        ax.text(v + max(vals) * 0.015, b.get_y() + b.get_height() / 2, f"{v:.1f} ms",
                va="center", fontsize=8.5, fontweight="bold")
    ax.set_xlim(0, max(vals) * 1.18)
    ax.set_xlabel("Compile time (ms, median of 5)")
    ax.set_title("A. Passing 2,000-Key Payload (2,000 comemo Hits)")

    # Panel B: Calling pre-bound function 2,000 distinct times
    ax = axes[1]
    order_b = [
        ("call_metadata_dict",  "fn(metadata(Dict), i) [HashLock]", C_FAST),
        ("call_bytes_dict",     "fn(bytes(json), i) [LazyHash]",    C_FAST),
        ("call_closure_cap",    "(i => ..Dict..)(i) [LazyHash]",    C_FAST),
        ("call_raw_dict",       "fn(raw Dict, i) [NO cache!]",      C_SLOW),
        ("call_func_with_dict", "fn.with(Dict)(i) [NO cache!]",     C_SLOW),
    ]
    labels_b = [x[1] for x in order_b]
    vals_b = [hm["call_2000_misses"][x[0]] for x in order_b]
    cols_b = [x[2] for x in order_b]
    yb = np.arange(len(labels_b))
    bars_b = ax.barh(yb, vals_b, color=cols_b, height=0.55, edgecolor="#1e293b", linewidth=0.5)
    ax.set_yticks(yb)
    ax.set_yticklabels(labels_b)
    ax.invert_yaxis()
    for b, v in zip(bars_b, vals_b):
        ax.text(v + max(vals_b) * 0.015, b.get_y() + b.get_height() / 2, f"{v:.1f} ms",
                va="center", fontsize=8.5, fontweight="bold")
    ax.set_xlim(0, max(vals_b) * 1.18)
    ax.set_xlabel("Compile time (ms, median of 5)")
    ax.set_title("B. Calling Pre-Bound Payload (2,000 Distinct Calls)")

    fig.suptitle("Typst 0.15.0 (3ae52774) Value Hash-Caching Matrix: LazyHash/HashLock vs Uncached Traps", fontsize=12, fontweight="bold", y=1.01)
    fig.tight_layout()
    out = CHARTS / "02_value_hash_matrix.png"
    fig.savefig(out, bbox_inches="tight")
    plt.close(fig)
    print(f"Wrote {out}")


if __name__ == "__main__":
    plot_eviction_ram()
    plot_hash_matrix()
