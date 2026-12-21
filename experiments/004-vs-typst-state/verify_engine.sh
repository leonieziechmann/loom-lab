#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. DSL unit test (comemo-scope Bytecode-DSL, local-fp, auto-chunk, demand, observer) ==="
typst eval --root . --ignore-system-fonts \
  --in experiments/004-vs-typst-state/test_dsl.typ \
  "(ok: query(<dsl-ok>).first().value, obs: query(<dsl-obs>).first().value)" \
  --format json

echo ""
echo "=== 2. Re-check full semantic suite on comemo-scope ==="
./lab.sh semantics --engines comemo-scope

echo ""
echo "=== 3. Quick Test 11 parity check (comemo-scope:scope vs escalating:local vs typst:subproject vs typst:document) ==="
python3 scripts/benchmark11_typst_state.py \
  --variants loom:comemo-scope:scope loom:escalating:local typst:subproject typst:document \
  --config links=0.3 --runs 2

echo ""
echo "=== 4. Legacy Tests 01-10 PDF parity & cold-compile benchmark ==="
./lab.sh bench \
  --engines "current-release escalating comemo-scope" \
  --tests "01_showcase 02_static_pruning 03_dense_motifs 04_deep_nesting 05_invoice_pro 08_fixpoint_relaxation 09_fixpoint_dag 10_fixpoint_complex_layout" \
  --runs 3
