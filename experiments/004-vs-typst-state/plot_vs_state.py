#!/usr/bin/env python3
"""Generate publication-quality matplotlib charts from experiments/004-vs-typst-state/results.json."""

from __future__ import annotations

import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

EXP_DIR = Path(__file__).resolve().parent
DATA_PATH = EXP_DIR / "results.json"
CHART_DIR = EXP_DIR / "charts"

VARIANTS = [
    ("loom:comemo-scope:scope", "Loom: comemo-scope", "#10b981"),
    ("loom:escalating:local",   "Loom: escalating (local)", "#6366f1"),
    ("typst:subproject",        "Typst state (per-SP)", "#f59e0b"),
    ("typst:document",          "Typst state (document)", "#ef4444"),
]

plt.rcParams.update({
    "figure.facecolor": "white",
    "axes.facecolor": "#fafafa",
    "axes.edgecolor": "#d4d4d8",
    "axes.grid": True,
    "grid.color": "#e4e4e7",
    "grid.linestyle": "--",
    "grid.linewidth": 0.7,
    "font.size": 10,
    "axes.titlesize": 11.5,
    "axes.titleweight": "bold",
    "axes.labelsize": 10,
    "legend.frameon": True,
    "legend.facecolor": "white",
    "legend.edgecolor": "#d4d4d8",
})


def plot_cold(data: dict) -> None:
    cold = data["cold"]
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14.5, 5.4), gridspec_kw={"width_ratios": [1.85, 1.0]})

    # Left: S=40 scenarios across link topology
    s40_keys = [
        ("S40_nolink", "No links\n(0.0)"),
        ("S40_back03", "Back\n(0.3)"),
        ("S40_back05", "Back\n(0.5)"),
        ("S40_fwd03",  "Forward\n(0.3)"),
        ("S40_fwd05",  "Forward\n(0.5)"),
        ("S40_fwd07",  "Forward\n(0.7)"),
    ]
    x = np.arange(len(s40_keys))
    w = 0.19
    for vi, (vkey, vlabel, color) in enumerate(VARIANTS):
        vals = []
        oks = []
        for sk, _ in s40_keys:
            r = cold.get(sk, {}).get("results", {}).get(vkey, {})
            vals.append(r.get("cold_median_ms", 0.0))
            oks.append(r.get("ok", True))
        bars = ax1.bar(x + (vi - 1.5) * w, vals, w, label=vlabel, color=color, edgecolor="white", linewidth=0.6, zorder=3)
        for bar, val, ok in zip(bars, vals, oks):
            if not ok:
                bar.set_hatch("///")
                bar.set_edgecolor("#7f1d1d")
                bar.set_linewidth(1.1)
                ax1.text(
                    bar.get_x() + bar.get_width() / 2, val + 18, "FAIL\n(NC)",
                    ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#b91c1c",
                )
            elif vi == 0:
                ax1.text(
                    bar.get_x() + bar.get_width() / 2, val + 14, f"{val:.0f}",
                    ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#047857",
                )

    ax1.set_xticks(x)
    ax1.set_xticklabels([lbl for _, lbl in s40_keys])
    ax1.set_ylabel("Cold Compile Time (ms, median, no --timings)")
    ax1.set_title("Cold Compile & Convergence (S = 40 Subprojects)")
    ax1.set_ylim(0, max(1550, ax1.get_ylim()[1] * 1.15))
    ax1.legend(loc="upper left", fontsize=8.5, ncol=2)

    # Right: S=160 & ctx=500 stress tests
    stress_keys = [
        ("S160_back03", "S = 160\nBack (0.3)"),
        ("S40_ctx500",  "S = 40, ctx=500\n(Loom only)"),
    ]
    x2 = np.arange(len(stress_keys))
    w2 = 0.19
    for vi, (vkey, vlabel, color) in enumerate(VARIANTS):
        vals = []
        oks = []
        present = []
        for sk, _ in stress_keys:
            r = cold.get(sk, {}).get("results", {}).get(vkey)
            if r is None:
                vals.append(0.0)
                oks.append(True)
                present.append(False)
            else:
                vals.append(r.get("cold_median_ms", 0.0))
                oks.append(r.get("ok", True))
                present.append(True)
        bars = ax2.bar(x2 + (vi - 1.5) * w2, vals, w2, color=color, edgecolor="white", linewidth=0.6, zorder=3)
        for bar, val, ok, pres in zip(bars, vals, oks, present):
            if not pres:
                ax2.text(
                    bar.get_x() + bar.get_width() / 2, 70, "N/A",
                    ha="center", va="bottom", fontsize=7.5, color="#71717a", rotation=90,
                )
                continue
            if not ok:
                bar.set_hatch("///")
                bar.set_edgecolor("#7f1d1d")
                bar.set_linewidth(1.1)
                ax2.text(
                    bar.get_x() + bar.get_width() / 2, val + 60, f"{val:.0f}\nFAIL",
                    ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#b91c1c",
                )
            else:
                ax2.text(
                    bar.get_x() + bar.get_width() / 2, val + 55, f"{val:.0f}",
                    ha="center", va="bottom", fontsize=7.5,
                    fontweight="bold" if vi == 0 else "normal",
                    color="#047857" if vi == 0 else "#27272a",
                )

    ax2.set_xticks(x2)
    ax2.set_xticklabels([lbl for _, lbl in stress_keys])
    ax2.set_ylabel("Cold Compile Time (ms)")
    ax2.set_title("Scale (S=160) & Bulky Context (ctx=500)")
    ax2.set_ylim(0, ax2.get_ylim()[1] * 1.18)

    fig.suptitle(
        "Loom comemo-scope vs. Escalating vs. Native Typst state — Cold Compile & Convergence",
        fontsize=13, fontweight="bold", y=0.99,
    )
    fig.tight_layout(rect=[0, 0, 1, 0.94])
    fig.savefig(CHART_DIR / "01_cold_compile_convergence.png", dpi=160)
    plt.close(fig)


def plot_watch_latency(data: dict) -> None:
    watch = data["watch"]
    sc_list = [
        ("S40_nolink",  "S = 40, No Links"),
        ("S40_back03",  "S = 40, Back Links (0.3)"),
        ("S160_back03", "S = 160, Back Links (0.3)"),
    ]
    edits = [
        ("static_ms", "Static\n(Text)"),
        ("tail_ms",   "Tail\n(k=1)"),
        ("signal_ms", "Signal\n(TP 1)"),
        ("end_ms",    "End\n(Max cascade)"),
    ]
    fig, axes = plt.subplots(1, 3, figsize=(15.5, 4.9))

    for ax, (sc_key, sc_title) in zip(axes, sc_list):
        sc = watch.get(sc_key, {}).get("results", {})
        x = np.arange(len(edits))
        w = 0.19
        for vi, (vkey, vlabel, color) in enumerate(VARIANTS):
            r = sc.get(vkey, {})
            vals = [r.get(ek, 0.0) or 0.0 for ek, _ in edits]
            bars = ax.bar(x + (vi - 1.5) * w, vals, w, label=vlabel, color=color, edgecolor="white", linewidth=0.5, zorder=3)
            for bar, val in zip(bars, vals):
                if vi == 0:
                    ax.text(
                        bar.get_x() + bar.get_width() / 2, val + max(vals) * 0.02 + 2, f"{val:.0f}",
                        ha="center", va="bottom", fontsize=7.8, fontweight="bold", color="#047857",
                    )
        ax.set_xticks(x)
        ax.set_xticklabels([lbl for _, lbl in edits], fontsize=9)
        ax.set_title(sc_title)
        ax.set_ylim(0, ax.get_ylim()[1] * 1.18)

    axes[0].set_ylabel("Watch Compile Time (ms, median)")
    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper center", bbox_to_anchor=(0.5, 0.94), ncol=4, fontsize=9.2)
    fig.suptitle(
        "Incremental typst watch Latency: comemo-scope vs. Escalating vs. Native Typst state",
        fontsize=13, fontweight="bold", y=0.99,
    )
    fig.tight_layout(rect=[0, 0, 1, 0.88])
    fig.savefig(CHART_DIR / "02_watch_latency.png", dpi=160)
    plt.close(fig)


def plot_phase_breakdown(data: dict) -> None:
    watch = data["watch"]
    fig, axes = plt.subplots(1, 2, figsize=(14.5, 5.2))
    panels = [
        ("S40_back03",  "S = 40, Back Links (0.3) — Watch Phase Split"),
        ("S160_back03", "S = 160, Back Links (0.3) — Watch Phase Split"),
    ]
    c_eval, c_layout, c_pdf = "#3b82f6", "#f59e0b", "#64748b"

    for ax, (sc_key, title) in zip(axes, panels):
        sc = watch.get(sc_key, {}).get("results", {})
        labels = []
        ev_vals, lay_vals, pdf_vals, iters_list = [], [], [], []
        for ek, elbl in [("tail", "Tail k=1"), ("end", "End")]:
            for vkey, vlabel, _ in VARIANTS:
                ph = sc.get(vkey, {}).get("trace_phases", {}).get(ek, {})
                short = vlabel.replace("Loom: ", "").replace("Typst state ", "state ")
                labels.append(f"{elbl} · {short}")
                ev_vals.append(ph.get("eval_ms", 0.0))
                lay_vals.append(ph.get("layout_ms", 0.0))
                pdf_vals.append(ph.get("pdf_ms", 0.0))
                iters_list.append(ph.get("layout_iters", 0))

        y = np.arange(len(labels))
        ev_arr = np.array(ev_vals)
        lay_arr = np.array(lay_vals)
        pdf_arr = np.array(pdf_vals)

        ax.barh(y, ev_arr, color=c_eval, label="Eval (+ Loom Weave)", zorder=3)
        ax.barh(y, lay_arr, left=ev_arr, color=c_layout, label="Layout (Typst iter 1..k)", zorder=3)
        ax.barh(y, pdf_arr, left=ev_arr + lay_arr, color=c_pdf, label="PDF Export", zorder=3)

        totals = ev_arr + lay_arr + pdf_arr
        xmax = max(totals) if len(totals) else 100
        for yi, tot, it in zip(y, totals, iters_list):
            ax.text(tot + xmax * 0.015, yi, f"{tot:.0f} ms ({it} iters)", va="center", fontsize=8.3, color="#27272a")

        ax.axhline(3.5, color="#a1a1aa", linestyle="-", linewidth=1.0)
        ax.set_yticks(y)
        ax.set_yticklabels(labels, fontsize=8.8)
        ax.invert_yaxis()
        ax.set_xlabel("Time in --timings Trace (ms)")
        ax.set_title(title)
        ax.set_xlim(0, xmax * 1.28)

    handles, leg_labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, leg_labels, loc="upper center", bbox_to_anchor=(0.5, 0.94), ncol=3, fontsize=9.5)
    fig.suptitle(
        "Why comemo-scope Wins in typst watch: Eval vs. Multi-Pass Typst Layout vs. PDF",
        fontsize=13, fontweight="bold", y=0.99,
    )
    fig.tight_layout(rect=[0, 0, 1, 0.88])
    fig.savefig(CHART_DIR / "03_watch_phase_breakdown.png", dpi=160)
    plt.close(fig)


def plot_memory_and_scaling(data: dict) -> None:
    watch = data["watch"]
    cold = data["cold"]
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14.0, 5.0))

    # Left: Peak RAM (VmHWM) in typst watch
    sc_keys = [
        ("S40_nolink",  "S = 40\nNo links"),
        ("S40_back03",  "S = 40\nBack (0.3)"),
        ("S160_back03", "S = 160\nBack (0.3)"),
    ]
    x = np.arange(len(sc_keys))
    w = 0.19
    for vi, (vkey, vlabel, color) in enumerate(VARIANTS):
        vals = [watch.get(sk, {}).get("results", {}).get(vkey, {}).get("vmhwm_mb", 0.0) or 0.0 for sk, _ in sc_keys]
        bars = ax1.bar(x + (vi - 1.5) * w, vals, w, label=vlabel, color=color, edgecolor="white", linewidth=0.5, zorder=3)
        for bar, val in zip(bars, vals):
            ax1.text(
                bar.get_x() + bar.get_width() / 2, val + 12, f"{val:.0f}",
                ha="center", va="bottom", fontsize=7.8,
                fontweight="bold" if vi == 0 else "normal",
                color="#047857" if vi == 0 else "#27272a",
            )
    ax1.set_xticks(x)
    ax1.set_xticklabels([lbl for _, lbl in sc_keys])
    ax1.set_ylabel("Peak RSS Memory VmHWM (MB)")
    ax1.set_title("Peak Memory Footprint during Live typst watch")
    ax1.set_ylim(0, ax1.get_ylim()[1] * 1.16)
    ax1.legend(loc="upper left", fontsize=8.5)

    # Right: Scaling ratio S=40 -> S=160 (4x AST size!) on links=0.3 back
    metrics = [
        ("Cold Compile", lambda vk: cold["S160_back03"]["results"][vk]["cold_median_ms"] / cold["S40_back03"]["results"][vk]["cold_median_ms"]),
        ("Watch Static", lambda vk: watch["S160_back03"]["results"][vk]["static_ms"] / watch["S40_back03"]["results"][vk]["static_ms"]),
        ("Watch Tail\n(k=1)", lambda vk: watch["S160_back03"]["results"][vk]["tail_ms"] / watch["S40_back03"]["results"][vk]["tail_ms"]),
        ("Watch End\n(Cascade)", lambda vk: watch["S160_back03"]["results"][vk]["end_ms"] / watch["S40_back03"]["results"][vk]["end_ms"]),
    ]
    x2 = np.arange(len(metrics))
    ax2.axhline(4.0, color="#71717a", linestyle=":", linewidth=1.2, label="Linear 4.0× (4× AST)", zorder=2)
    for vi, (vkey, vlabel, color) in enumerate(VARIANTS):
        ratios = [fn(vkey) for _, fn in metrics]
        bars = ax2.bar(x2 + (vi - 1.5) * w, ratios, w, label=vlabel, color=color, edgecolor="white", linewidth=0.5, zorder=3)
        for bar, r in zip(bars, ratios):
            ax2.text(
                bar.get_x() + bar.get_width() / 2, r + 0.08, f"{r:.2f}×",
                ha="center", va="bottom", fontsize=7.5,
                fontweight="bold" if vi == 0 else "normal",
                color="#047857" if vi == 0 else "#27272a",
            )
    ax2.set_xticks(x2)
    ax2.set_xticklabels([m[0] for m in metrics])
    ax2.set_ylabel("Slowdown Factor (S=160 / S=40)")
    ax2.set_title("Scaling with 4× Larger Document (S=40 → S=160)")
    ax2.set_ylim(0, 6.8)
    ax2.legend(loc="upper left", fontsize=8.0, ncol=2)

    fig.suptitle(
        "Memory Efficiency & Document Scaling: Loom comemo-scope vs. Native Typst state",
        fontsize=13, fontweight="bold", y=0.99,
    )
    fig.tight_layout(rect=[0, 0, 1, 0.94])
    fig.savefig(CHART_DIR / "04_memory_and_scaling.png", dpi=160)
    plt.close(fig)


def main() -> None:
    CHART_DIR.mkdir(parents=True, exist_ok=True)
    data = json.loads(DATA_PATH.read_text(encoding="utf-8"))
    plot_cold(data)
    plot_watch_latency(data)
    plot_phase_breakdown(data)
    plot_memory_and_scaling(data)
    print(f"Generated 4 charts in {CHART_DIR}")


if __name__ == "__main__":
    main()
