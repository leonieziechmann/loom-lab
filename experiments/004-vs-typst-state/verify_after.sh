#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. Full Loom v2 Verification Suite ==="
./lab.sh v2

echo ""
echo "=== 2. Clean Cold Compile AFTER (NO --timings, median of 3 runs) ==="
python3 -u experiments/004-vs-typst-state/bench_cold_compare.py after

echo ""
echo "=== 3. Precision Profiler AFTER (P0 / P1 / P2 + Hotspots) ==="
python3 -u experiments/004-vs-typst-state/profile_cold.py
