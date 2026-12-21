#!/usr/bin/env python3
"""Generate publication-quality ablation charts from experiments/003-ablation-suite/results.json."""

from __future__ import annotations

import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

EXP3_DIR = Path(__file__).resolve().parent
RESULTS = EXP3_DIR / "results.json"
CHARTS = EXP3_DIR / "charts"

ORDER = [
    "escalating",
    "0_base",
    "1_+local",
    "2_+chunk",
    "3_+demand",
    "4_+lazy",
    "5_local+chunk",
    "6_loc+chk+dem",
    "7_all",
]
LABELS = {
    "escalating": "escalating (BA)",
    "0_base": "0: base (DSL)",
    "1_+local": "1: +local-fp",
    "2_+chunk": "2: +auto-chunk",
    "3_+demand": "3: +demand",
    "4_+lazy": "4: +lazy-agg",
    "5_local+chunk": "5: local+chunk",
    "6_loc+chk+dem": "6: loc+chk+dem",
    "7_all": "7: all (+lazy)",
}


def step_row(rows: list[dict], step: str) -> dict:
    for r in rows:
        if r["step"] == step:
            return r
    raise KeyError(f"step {step} not found")


def plot_cold(data: dict) -> None:
    cold = data["cold"]
    workloads = [
        ("S40_l0_c0", "S=40, links=0, ctx=0"),
        ("S40_l03_c0", "S=40, links=0.3, ctx=0"),
        ("S40_l03_c500", "S=40, links=0.3, ctx=500"),
        ("S160_l03_c0", "S=160, links=0.3, ctx=0"),
    ]
    fig, axes = plt.subplots(2, 2, figsize=(13, 8.5), dpi=150)
    colors = ["#64748b", "#3b82f6", "#10b981", "#06b6d4", "#f59e0b", "#a855f7", "#059669", "#047857", "#ec4899"]

    for ax, (wk, title) in zip(axes.flat, workloads):
        vals = [cold[wk][k] for k in ORDER]
        y = np.arange(len(ORDER))
        bars = ax.barh(y, vals, color=colors, height=0.68, edgecolor="none")
        ax.set_yticks(y)
        ax.set_yticklabels([LABELS[k] for k in ORDER], fontsize=9)
        ax.invert_yaxis()
        ax.set_title(title, fontsize=11, fontweight="bold", pad=8)
        ax.set_xlabel("Cold Compile Wall Time (ms, no --timings)", fontsize=9)
        ax.grid(axis="x", linestyle="--", alpha=0.35)
        ax.set_axisbelow(True)
        vmax = max(vals)
        ax.set_xlim(0, vmax * 1.18)
        for bar, v in zip(bars, vals):
            ax.text(v + vmax * 0.015, bar.get_y() + bar.get_height() / 2, f"{v:.0f} ms",
                    va="center", ha="left", fontsize=8.5, fontweight="bold")

    fig.suptitle("Experiment 003 — Cold Compile Ablation (Median of 5 runs, no --timings)",
                 fontsize=13, fontweight="bold", y=0.98)
    plt.tight_layout(rect=[0, 0, 1, 0.95])
    fig.savefig(CHARTS / "01_cold_compile.png")
    plt.close(fig)


def plot_watch_stacked(data: dict) -> None:
    watch = data["watch"]
    panels = [
        ("S160_l0_c0", "signal-1", "S=160, links=0 · signal-1 (Weave)"),
        ("S160_l03_c0", "signal-1", "S=160, links=0.3 · signal-1 (Weave)"),
        ("S160_l03_c0", "end-1", "S=160, links=0.3 · end-1 (Cross-Link Weave)"),
        ("S160_l03_c0", "tail-1", "S=160, links=0.3 · tail-1 (Unlinked Tail Edit)"),
    ]
    fig, axes = plt.subplots(2, 2, figsize=(14, 9), dpi=150)
    phase_colors = {"p0_ms": "#60a5fa", "p1_ms": "#10b981", "p2_ms": "#f59e0b", "inj_ms": "#ef4444"}
    phase_labels = {"p0_ms": "Phase 0 (preprocess)", "p1_ms": "Phase 1 (eval)", "p2_ms": "Phase 2 (construct)", "inj_ms": "Injector / Loop"}

    for ax, (wk, step, title) in zip(axes.flat, panels):
        y = np.arange(len(ORDER))
        left = np.zeros(len(ORDER))
        totals = []
        for k in ORDER:
            r = step_row(watch[wk][k], step)
            totals.append(r["weave_ms"])
        for pk in ("p0_ms", "p1_ms", "p2_ms", "inj_ms"):
            vals = np.array([step_row(watch[wk][k], step)[pk] for k in ORDER])
            ax.barh(y, vals, left=left, color=phase_colors[pk], height=0.66, label=phase_labels[pk])
            left += vals
        ax.set_yticks(y)
        ax.set_yticklabels([LABELS[k] for k in ORDER], fontsize=9)
        ax.invert_yaxis()
        ax.set_title(title, fontsize=11, fontweight="bold", pad=8)
        ax.set_xlabel("Incremental Weave Time (ms)", fontsize=9)
        ax.grid(axis="x", linestyle="--", alpha=0.35)
        ax.set_axisbelow(True)
        vmax = max(totals)
        ax.set_xlim(0, vmax * 1.22)
        for yi, tot in enumerate(totals):
            ax.text(tot + vmax * 0.015, yi, f"{tot:.1f} ms", va="center", ha="left", fontsize=8.5, fontweight="bold")

    handles, labels = axes[0, 0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper center", ncol=4, frameon=False, bbox_to_anchor=(0.5, 0.945), fontsize=9.5)
    fig.suptitle("Experiment 003 — Incremental Watch Weave Phase Breakdown (S=160)",
                 fontsize=13, fontweight="bold", y=0.985)
    plt.tight_layout(rect=[0, 0, 1, 0.91])
    fig.savefig(CHARTS / "02_watch_phase_breakdown.png")
    plt.close(fig)


def plot_deltas(data: dict) -> None:
    cold = data["cold"]
    watch = data["watch"]
    # Compare isolated effect (X vs 0_base) AND stacked marginal effect
    metrics = [
        ("Cold S160 links=0.3", lambda c: cold["S160_l03_c0"][c]),
        ("Cold S40 ctx=500", lambda c: cold["S40_l03_c500"][c]),
        ("Watch S160 l=0 signal-1", lambda c: step_row(watch["S160_l0_c0"][c], "signal-1")["weave_ms"]),
        ("Watch S160 l=0.3 end-1", lambda c: step_row(watch["S160_l03_c0"][c], "end-1")["weave_ms"]),
        ("Watch S160 l=0.3 tail-1", lambda c: step_row(watch["S160_l03_c0"][c], "tail-1")["weave_ms"]),
    ]
    isolated = [
        ("+local-fp (alone)", "1_+local", "0_base"),
        ("+auto-chunk (alone)", "2_+chunk", "0_base"),
        ("+demand (alone)", "3_+demand", "0_base"),
        ("+lazy-agg (alone)", "4_+lazy", "0_base"),
    ]
    marginal = [
        ("+local-fp (step 1)", "1_+local", "0_base"),
        ("+auto-chunk (on local)", "5_local+chunk", "1_+local"),
        ("+demand (on loc+chk)", "6_loc+chk+dem", "5_local+chunk"),
        ("+lazy-agg (on all)", "7_all", "6_loc+chk+dem"),
    ]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 5.8), dpi=150)
    for ax, pairs, title in (
        (ax1, isolated, "Isolated Feature Impact (% change vs 0_base)"),
        (ax2, marginal, "Marginal Stacked Impact (% change vs previous step)"),
    ):
        x = np.arange(len(metrics))
        width = 0.19
        feat_colors = ["#10b981", "#06b6d4", "#f59e0b", "#a855f7"]
        for fi, (flabel, cur, prev) in enumerate(pairs):
            pcts = []
            for _, fn in metrics:
                v_prev = fn(prev)
                v_cur = fn(cur)
                pcts.append(((v_cur - v_prev) / v_prev) * 100.0 if v_prev > 0 else 0.0)
            offset = (fi - 1.5) * width
            bars = ax.bar(x + offset, pcts, width=width, label=flabel, color=feat_colors[fi])
            for b, p in zip(bars, pcts):
                va = "bottom" if p >= 0 else "top"
                yoff = 1.5 if p >= 0 else -1.5
                ax.text(b.get_x() + b.get_width() / 2, p + yoff, f"{p:+.0f}%",
                        ha="center", va=va, fontsize=7.2, fontweight="bold")
        ax.axhline(0, color="#334155", linewidth=1)
        ax.set_xticks(x)
        ax.set_xticklabels([m[0] for m in metrics], rotation=18, ha="right", fontsize=8.5)
        ax.set_ylabel("Change (%) — negative = faster!", fontsize=9)
        ax.set_title(title, fontsize=11, fontweight="bold", pad=10)
        ax.grid(axis="y", linestyle="--", alpha=0.35)
        ax.set_axisbelow(True)
        ax.legend(fontsize=8.2, loc="best")

    fig.suptitle("Experiment 003 — Keep/Drop Decision Matrix: Isolated vs. Marginal Effect per Feature",
                 fontsize=13, fontweight="bold", y=0.98)
    plt.tight_layout(rect=[0, 0, 1, 0.94])
    fig.savefig(CHARTS / "03_feature_deltas.png")
    plt.close(fig)


def plot_ram(data: dict) -> None:
    watch = data["watch"]
    workloads = [("S40_l03_c0", "S=40, links=0.3"), ("S160_l0_c0", "S=160, links=0"), ("S160_l03_c0", "S=160, links=0.3")]
    fig, ax = plt.subplots(figsize=(11, 5.2), dpi=150)
    x = np.arange(len(ORDER))
    width = 0.26
    wcolors = ["#60a5fa", "#10b981", "#f59e0b"]
    for wi, (wk, wlabel) in enumerate(workloads):
        vals = [max(r["hwm_mib"] or 0 for r in watch[wk][k]) for k in ORDER]
        bars = ax.bar(x + (wi - 1) * width, vals, width=width, label=wlabel, color=wcolors[wi])
        for b, v in zip(bars, vals):
            ax.text(b.get_x() + b.get_width() / 2, v + 5, f"{v:.0f}", ha="center", va="bottom", fontsize=7.5)
    ax.set_xticks(x)
    ax.set_xticklabels([LABELS[k] for k in ORDER], rotation=20, ha="right", fontsize=8.5)
    ax.set_ylabel("Peak RAM VmHWM (MiB)", fontsize=9.5)
    ax.set_title("Experiment 003 — Peak Watch Memory (VmHWM) Across Ablation Configs", fontsize=12, fontweight="bold")
    ax.grid(axis="y", linestyle="--", alpha=0.35)
    ax.set_axisbelow(True)
    ax.legend()
    plt.tight_layout()
    fig.savefig(CHARTS / "04_memory_ram.png")
    plt.close(fig)


def main() -> None:
    CHARTS.mkdir(parents=True, exist_ok=True)
    data = json.loads(RESULTS.read_text(encoding="utf-8"))
    plot_cold(data)
    plot_watch_stacked(data)
    plot_deltas(data)
    plot_ram(data)
    print(f"Generated 4 charts in {CHARTS}")


if __name__ == "__main__":
    main()
