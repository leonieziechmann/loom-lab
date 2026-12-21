#!/usr/bin/env bash
set -euo pipefail

echo "=== Bare-Bones engines/comemo-scope/ Line Counts ==="
wc -l engines/comemo-scope/*.typ

echo ""
echo "=== Multi-Engine Benchmark: current-release vs escalating vs bare-bones comemo-scope (Tests 01-04, 06-11) ==="
./lab.sh bench \
  --engines "current-release escalating comemo-scope" \
  --tests "01_showcase 02_static_pruning 03_dense_motifs 04_deep_nesting 06_generator 07_realistic_generator 08_fixpoint_relaxation 09_fixpoint_dag 10_fixpoint_complex_layout 11_local_fixpoint" \
  --runs 3
