#!/usr/bin/env bash
# Herkunft: neu in der Bachelorarbeit – die Testsuite aus Abschnitt 6.4 mit einem Befehl (Prüfabläufe in
#   Anhang D.1).
#
# Runs the five parts of the test suite (thesis section 6.4, checking
# procedures in appendix D.1) and prints one line per check. A check fails
# when its script reports a difference from the expected result; the results
# of the thesis are in section 6.5.
#
#   1 test documents   verify_package_v011.sh: current-release (rebuild of Loom
#                      v0.1.1) gives the same PDF as the published package;
#                      run_benchmark.sh --runs 1: PDF of 01-11 identical;
#                      benchmark11_local_fixpoint.py: 11 global & local;
#                      benchmark11_typst_state.py: plain-Typst comparison (11T)
#   2 generators       verify_generators.py: 06 and 07 in 22 configurations (06S, 07S)
#   3 semantic cases   verify_semantics.py: engine family, escalating=off, self-check
#   4 random trees     erweitert/random_trees.py: 50 trees and 200 nested trees
#   5 edge cases       erweitert/layout_edge_cases.py, robustness_cases.py,
#                      nesting_depth_probe.py
#
# Usage (from the repository root, inside `nix develop`):
#   bash code/run_tests.sh             # complete suite (about 12 minutes)
#   bash code/run_tests.sh --quick     # smaller samples, without 06/07 in part 1 (a few minutes)
# package_parity.sh downloads @preview/loom:0.1.1 from packages.typst.org on the first run.
# The output of every check is written to code/results/tests/<check>.log.
# Exit status 0 only if every check passed.
set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/scripts"
LOG="$HERE/results/tests"
FAMILY=(remeasure state-tree escalating)
DOCS="01_showcase 02_static_pruning 03_dense_motifs 04_deep_nesting 05_invoice_pro 06_generator 07_realistic_generator 08_fixpoint_relaxation 09_fixpoint_dag 10_fixpoint_complex_layout 11_local_fixpoint"
QUICK=false
for arg in "$@"; do
  case "$arg" in
    --quick) QUICK=true ;;
    -h|--help) sed -n '/^# Runs the five parts/,/^# Exit status/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $arg (see --help)" >&2; exit 2 ;;
  esac
done
command -v typst >/dev/null || { echo "typst not found; run inside nix develop" >&2; exit 2; }
command -v python3 >/dev/null || { echo "python3 not found; run inside nix develop" >&2; exit 2; }
mkdir -p "$LOG"

FAILED=()
START=$(date +%s)

# check NAME COMMAND...: runs COMMAND, writes its output to $LOG/NAME.log and
# records whether it succeeded (exit status 0).
check() {
  local name="$1"; shift
  local t0; t0=$(date +%s)
  printf "  %-40s " "$name"
  if "$@" > "$LOG/$name.log" 2>&1; then
    printf "ok      %4d s\n" $(( $(date +%s) - t0 ))
  else
    printf "FAILED  %4d s   (code/results/tests/%s.log)\n" $(( $(date +%s) - t0 )) "$name"
    FAILED+=("$name")
  fi
}

# PDF parity of the test documents: run_benchmark.sh marks a difference with
# DIFF and a document that does not compile with FAILED.
parity() {
  local out rc
  out=$(bash "$HERE/run_benchmark.sh" --runs 1 --tag tests "$@" 2>&1); rc=$?
  printf '%s\n' "$out"
  [ "$rc" -eq 0 ] && ! grep -qE "DIFF|FAILED" <<< "$out"
}

# Compile results (PASS/FAIL per case) of stress_verification.py must equal
# those of current-release.
stress_status() { grep -oE '^Test [^:]+: \[(PASS|FAIL)\]' "$1"; }
stress_like_reference() {
  python3 "$S/erweitert/robustness_cases.py" "$1" > "$LOG/stress-$1.out" 2>&1
  cat "$LOG/stress-$1.out"
  echo "--- compared with current-release:"
  diff <(stress_status "$LOG/stress-current-release.out") <(stress_status "$LOG/stress-$1.out") && echo "same results"
}

echo "Loom test suite ($([ "$QUICK" = true ] && echo quick || echo complete)), logs in results/tests/"

echo "1 Test documents"
if [ "$QUICK" = true ]; then
  check 1-package-v0.1.1 bash "$S/verify_package_v011.sh" ${DOCS//06_generator 07_realistic_generator /}
  check 1-parity parity --engines "current-release ${FAMILY[*]}" --tests "${DOCS//06_generator 07_realistic_generator /}"
else
  check 1-package-v0.1.1 bash "$S/verify_package_v011.sh" $DOCS
  check 1-parity parity --engines "current-release ${FAMILY[*]}" --tests "$DOCS"
fi
check 1-programmplanung python3 "$S/benchmark11_local_fixpoint.py" --runs 0 --engines current-release "${FAMILY[@]}"
check 1-programmplanung-typst python3 "$S/benchmark11_typst_state.py" --runs 0 \
  --variants loom:state-tree:global loom:escalating:local typst:subproject typst:document

echo "2 Generators"
if [ "$QUICK" = true ]; then
  check 2-generators python3 "$S/verify_generators.py" --quick
else
  check 2-generators python3 "$S/verify_generators.py"
fi

echo "3 Semantic cases"
check 3-semantic python3 "$S/verify_semantics.py"
if [ "$QUICK" = false ]; then
  check 3-semantic-escalation-off python3 "$S/verify_semantics.py" --engines escalating --engine-input escalation=off
  check 3-semantic-self-check python3 "$S/verify_semantics.py" --engines current-release
fi

echo "4 Random trees (erweitert)"
for E in "${FAMILY[@]}"; do
  if [ "$QUICK" = true ]; then
    check "4-trees-$E" python3 "$S/erweitert/random_trees.py" "$E" --seeds 10
    check "4-trees-nested-$E" python3 "$S/erweitert/random_trees.py" "$E" --nested --seeds 20
  else
    check "4-trees-$E" python3 "$S/erweitert/random_trees.py" "$E"
    check "4-trees-nested-$E" python3 "$S/erweitert/random_trees.py" "$E" --nested --seeds 200
  fi
done

echo "5 Edge cases (erweitert)"
python3 "$S/erweitert/robustness_cases.py" current-release > "$LOG/stress-current-release.out" 2>&1
for E in "${FAMILY[@]}"; do
  check "5-layout-$E" python3 "$S/erweitert/layout_edge_cases.py" "$E"
  check "5-robustness-$E" stress_like_reference "$E"
done
if [ "$QUICK" = false ]; then
  check 5-nesting-depth python3 "$S/erweitert/nesting_depth_probe.py"
fi

echo
if [ ${#FAILED[@]} -eq 0 ]; then
  echo "All checks passed ($(( $(date +%s) - START )) s)."
else
  echo "${#FAILED[@]} check(s) failed: ${FAILED[*]} ($(( $(date +%s) - START )) s)."
  exit 1
fi
