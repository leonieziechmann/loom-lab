#!/usr/bin/env bash
# Herkunft: neu in der Bachelorarbeit – Testdokumente: PDF-Vergleich mit dem Nachbau von v0.1.1 und
#   Weave-Zeit (Abschnitt 6.4, Anhang D.1).
#
# Compiles the test documents (tests/NN_*/main.typ) with every selected engine:
#   1. one compile without --timings; the SHA-256 of its PDF is compared with
#      the PDF of current-release (rebuild of Loom v0.1.1) from the same run,
#   2. --runs compiles with --timings; parse_timings.py reads the weave time,
#      the time in user code and the scope/measure/draw calls from the traces.
# Results: results/NNN-<engine>-<tag>/<test>.pdf and results/summary.md.
# A parity difference is marked DIFF in the output and in summary.md.
#
# Usage (from the repository root, inside `nix develop`):
#   bash code/run_benchmark.sh --all --runs 5
#   bash code/run_benchmark.sh --engines "current-release state-tree" --tests "01_showcase 09_fixpoint_dag"
# List current-release first, otherwise parity cannot be checked. Options:
#   --all | --engines "a b" | --engine a | --tests "t1 t2" | --test t | --runs N
#   --tag TAG | --clean (deletes code/results/) | --keep-traces (gzip traces)
set -euo pipefail
export LC_ALL=C
export LANG=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$SCRIPT_DIR"
BENCH_DIR="$SCRIPT_DIR"
RESULTS_DIR="$BENCH_DIR/results"
PARSE_TIMINGS="$SCRIPT_DIR/scripts/trace_parse_timings.py"
mkdir -p "$RESULTS_DIR"

# The reference and the engine family.
ALL_ENGINES=("current-release" "remeasure" "state-tree" "escalating")
ALL_TESTS=("01_showcase" "02_static_pruning" "03_dense_motifs" "04_deep_nesting" "05_invoice_pro" "06_generator" "07_realistic_generator" "08_fixpoint_relaxation" "09_fixpoint_dag" "10_fixpoint_complex_layout")
SELECTED_ENGINES=()
SELECTED_TESTS=()
RUNS=3
CONFIG_TAG="default"
DO_CLEAN=false
KEEP_TRACES=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --all) SELECTED_ENGINES=("${ALL_ENGINES[@]}"); SELECTED_TESTS=("${ALL_TESTS[@]}"); shift ;;
    --engines) IFS=" " read -r -a SELECTED_ENGINES <<< "$2"; shift 2 ;;
    --engine) SELECTED_ENGINES+=("$2"); shift 2 ;;
    --tests) IFS=" " read -r -a SELECTED_TESTS <<< "$2"; shift 2 ;;
    --test) SELECTED_TESTS+=("$2"); shift 2 ;;
    --runs) RUNS="$2"; shift 2 ;;
    --tag) CONFIG_TAG="$2"; shift 2 ;;
    --clean) DO_CLEAN=true; shift ;;
    --keep-traces) KEEP_TRACES=true; shift ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

if [ ${#SELECTED_ENGINES[@]} -eq 0 ]; then SELECTED_ENGINES=("${ALL_ENGINES[@]}"); fi
if [ ${#SELECTED_TESTS[@]} -eq 0 ]; then SELECTED_TESTS=("${ALL_TESTS[@]}"); fi

if [ "$DO_CLEAN" = true ]; then
  echo "Cleaning results directory: $RESULTS_DIR"
  rm -rf "${RESULTS_DIR:?}"/*
fi

get_next_run_num() {
  local max_num=0
  for d in "$RESULTS_DIR"/*; do
    if [ -d "$d" ]; then
      local b=$(basename "$d")
      if [[ "$b" =~ ^([0-9]{3})- ]]; then
        local num=$((10#${BASH_REMATCH[1]}))
        if (( num > max_num )); then max_num=$num; fi
      fi
    fi
  done
  printf "%03d" $((max_num + 1))
}

TIMESTAMP="1700000000"
declare -A BASELINE_WEAVE
declare -A BASELINE_OVERHEAD
declare -A BASELINE_USER
declare -A BASELINE_CALLS
declare -A BASELINE_PDF_HASH

declare -A RESULTS_WEAVE
declare -A RESULTS_WEAVE_STD
declare -A RESULTS_WEAVE_CV
declare -A RESULTS_USER
declare -A RESULTS_SCOPE
declare -A RESULTS_MEASURE
declare -A RESULTS_DRAW
declare -A RESULTS_OVERHEAD
declare -A RESULTS_SCOPE_CALLS
declare -A RESULTS_MEASURE_CALLS
declare -A RESULTS_DRAW_CALLS
declare -A RESULTS_TOTAL_CALLS
declare -A RESULTS_PARITY

# Check CPU Pinning support
TASKSET_CMD=()
if command -v taskset >/dev/null 2>&1; then
  TASKSET_CMD=("taskset" "-c" "2")
fi

# Use RAM disk (/dev/shm) for high-frequency traces & temporary PDFs
if [ -d "/dev/shm" ]; then
  TMP_BENCH_DIR="/dev/shm/typst_bench_$$"
else
  TMP_BENCH_DIR="/tmp/typst_bench_$$"
fi
mkdir -p "$TMP_BENCH_DIR"

# The engine loop rewrites the tracked file active_engine.typ for every
# engine. Back it up and restore it on every exit (normal end, error, Ctrl+C,
# SIGTERM).
ACTIVE_ENGINE_FILE="$BENCH_DIR/active_engine.typ"
ACTIVE_ENGINE_BACKUP="$(mktemp)"
cp "$ACTIVE_ENGINE_FILE" "$ACTIVE_ENGINE_BACKUP"
cleanup() {
  cp "$ACTIVE_ENGINE_BACKUP" "$ACTIVE_ENGINE_FILE"
  rm -f "$ACTIVE_ENGINE_BACKUP"
  rm -rf "$TMP_BENCH_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "========================================================================================================="
echo "                                   LOOM MULTI-ENGINE BENCHMARK SUITE                                     "
echo "========================================================================================================="
echo "Engines   : ${SELECTED_ENGINES[*]}"
echo "Tests     : ${SELECTED_TESTS[*]}"
echo "Runs/Test : $RUNS (+1 warmup/verify)"
echo "Config Tag: $CONFIG_TAG"
echo "Staging   : $TMP_BENCH_DIR"
if [ ${#TASKSET_CMD[@]} -gt 0 ]; then
  echo "Affinity  : ${TASKSET_CMD[*]}"
fi
echo "Metrics   : Total Weave Time (Trimmed Mean ± Std) | Userland Time | Engine Overhead | Callback Counts"
run_parse_timings() {
  if command -v python3 >/dev/null 2>&1; then
    python3 "$PARSE_TIMINGS" "$@"
  elif command -v python >/dev/null 2>&1; then
    python "$PARSE_TIMINGS" "$@"
  else
    local args_str=""
    for a in "$@"; do
      args_str="$args_str '$a'"
    done
    nix-shell -p python3 --run "python3 '$PARSE_TIMINGS' $args_str"
  fi
}

for ENGINE in "${SELECTED_ENGINES[@]}"; do
  if [ -d "$BENCH_DIR/engines/$ENGINE" ]; then ENGINE_PATH="engines/$ENGINE"
  else echo "Error: Engine $ENGINE not found"; exit 1; fi
  RUN_NUM=$(get_next_run_num)
  RUN_NAME="${RUN_NUM}-${ENGINE}-${CONFIG_TAG}"
  RUN_OUT="$RESULTS_DIR/$RUN_NAME"
  mkdir -p "$RUN_OUT"

  # Point the two import lines of active_engine.typ at this engine; the rest
  # of the file (including the timed line 4) stays as it is.
  sed -E "s#engines/[A-Za-z0-9-]+/setup\.typ#${ENGINE_PATH}/setup.typ#" "$ACTIVE_ENGINE_BACKUP" > "$ACTIVE_ENGINE_FILE"

  echo "---------------------------------------------------------------------------------------------------------"
  echo ">> Running Engine: $ENGINE (Output: results/$RUN_NAME)"
  echo "---------------------------------------------------------------------------------------------------------"

  for TEST in "${SELECTED_TESTS[@]}"; do
    TEST_DIR="$BENCH_DIR/tests/$TEST"
    if [ ! -d "$TEST_DIR" ]; then continue; fi
    printf "  • %-25s: " "$TEST"

    FINAL_PDF="$RUN_OUT/${TEST}.pdf"
    
    # 1. Warmup & Output Verification (Executed exactly ONCE per engine per test)
    ${TASKSET_CMD[@]+"${TASKSET_CMD[@]}"} typst compile --root "$ROOT_DIR" --ignore-system-fonts --creation-timestamp "$TIMESTAMP" "$TEST_DIR/main.typ" "$FINAL_PDF" >/dev/null 2>&1 || { echo "FAILED (warmup)"; continue; }

    PDF_HASH=$(sha256sum "$FINAL_PDF" | awk '{print $1}')
    if [ "$ENGINE" = "current-release" ]; then
      BASELINE_PDF_HASH["$TEST"]="$PDF_HASH"
      RESULTS_PARITY["${ENGINE}_${TEST}"]="BASE 🟢"
    else
      base_h="${BASELINE_PDF_HASH["$TEST"]:-}"
      if [ -n "$base_h" ] && [ "$base_h" = "$PDF_HASH" ]; then
        RESULTS_PARITY["${ENGINE}_${TEST}"]="IDENTICAL 🟢"
      elif [ -z "$base_h" ]; then
        RESULTS_PARITY["${ENGINE}_${TEST}"]="N/A"
      else
        RESULTS_PARITY["${ENGINE}_${TEST}"]="DIFF 🔴"
      fi
    fi

    # 2. Measurement Runs on RAM disk
    TRACE_FILES=()
    for ((i=1; i<=RUNS; i++)); do
      TMP_TRACE="$TMP_BENCH_DIR/${TEST}_${i}.json"
      TMP_PDF="$TMP_BENCH_DIR/${TEST}_${i}.pdf"
      ${TASKSET_CMD[@]+"${TASKSET_CMD[@]}"} typst compile --root "$ROOT_DIR" --ignore-system-fonts --timings "$TMP_TRACE" --creation-timestamp "$TIMESTAMP" "$TEST_DIR/main.typ" "$TMP_PDF" >/dev/null 2>&1 || { echo "FAILED (run $i)"; break; }
      TRACE_FILES+=("$TMP_TRACE")
    done

    if [ ${#TRACE_FILES[@]} -eq 0 ]; then
      continue
    fi

    # Parse and aggregate across all measurement runs (Trimmed Mean + StdDev + Callback Counts)
    eval "$(run_parse_timings "${TRACE_FILES[@]}")"

    # Timing traces are large (about 0.5-1 GB per run for 06/07 at their
    # defaults). They are only persisted with --keep-traces, gzip-compressed.
    # The staging copies are removed right away so the RAM disk does not fill up.
    for ((i=1; i<=RUNS; i++)); do
      if [ -f "$TMP_BENCH_DIR/${TEST}_${i}.json" ]; then
        if [ "$KEEP_TRACES" = true ]; then
          gzip -c "$TMP_BENCH_DIR/${TEST}_${i}.json" > "$RUN_OUT/${TEST}_${i}.json.gz"
        fi
        rm -f "$TMP_BENCH_DIR/${TEST}_${i}.json" "$TMP_BENCH_DIR/${TEST}_${i}.pdf"
      fi
    done

    RESULTS_WEAVE["${ENGINE}_${TEST}"]="$WEAVE"
    RESULTS_WEAVE_STD["${ENGINE}_${TEST}"]="$WEAVE_STD"
    RESULTS_WEAVE_CV["${ENGINE}_${TEST}"]="$WEAVE_CV"
    RESULTS_USER["${ENGINE}_${TEST}"]="$USER"
    RESULTS_SCOPE["${ENGINE}_${TEST}"]="$SCOPE"
    RESULTS_MEASURE["${ENGINE}_${TEST}"]="$MEASURE"
    RESULTS_DRAW["${ENGINE}_${TEST}"]="$DRAW"
    RESULTS_OVERHEAD["${ENGINE}_${TEST}"]="$OVERHEAD"
    RESULTS_SCOPE_CALLS["${ENGINE}_${TEST}"]="$SCOPE_CALLS"
    RESULTS_MEASURE_CALLS["${ENGINE}_${TEST}"]="$MEASURE_CALLS"
    RESULTS_DRAW_CALLS["${ENGINE}_${TEST}"]="$DRAW_CALLS"
    RESULTS_TOTAL_CALLS["${ENGINE}_${TEST}"]="$TOTAL_CALLS"

    if [ "$ENGINE" = "current-release" ]; then
      BASELINE_WEAVE["$TEST"]="$WEAVE"
      BASELINE_OVERHEAD["$TEST"]="$OVERHEAD"
      BASELINE_USER["$TEST"]="$USER"
      BASELINE_CALLS["$TEST"]="$TOTAL_CALLS"
    fi

    printf "%6s ms ±%-4s (w) | %6s ms (u) | %6s ms (ovh) | Calls: %4d (S:%d M:%d D:%d) | Parity: %s (CV: %s%%)\n" \
      "$WEAVE" "$WEAVE_STD" "$USER" "$OVERHEAD" "$TOTAL_CALLS" "$SCOPE_CALLS" "$MEASURE_CALLS" "$DRAW_CALLS" "${RESULTS_PARITY["${ENGINE}_${TEST}"]}" "$WEAVE_CV"
  done
  echo ""
done

SUMMARY_MD="$RESULTS_DIR/summary.md"
echo "# Loom Multi-Engine Benchmark Results" > "$SUMMARY_MD"
echo "" >> "$SUMMARY_MD"
echo "Date: $(date '+%Y-%m-%d %H:%M:%S')" >> "$SUMMARY_MD"
echo "Config Tag: \`$CONFIG_TAG\` | Runs: $RUNS per test" >> "$SUMMARY_MD"
echo "Metrics: Total Weave Time | Pure Engine Overhead | User Callback Call Counts & Durations" >> "$SUMMARY_MD"
echo "" >> "$SUMMARY_MD"

# 1. Total Weave Execution Time Table
echo "## 1. Total Weave Execution Time (ms)" >> "$SUMMARY_MD"
echo "" >> "$SUMMARY_MD"
TABLE_HEADER="| Benchmark Test |"
TABLE_DIV="| :--- |"
for E in "${SELECTED_ENGINES[@]}"; do
  TABLE_HEADER="$TABLE_HEADER $E (Weave ms) |"
  TABLE_DIV="$TABLE_DIV :---: |"
  if [ "$E" != "current-release" ]; then
    TABLE_HEADER="$TABLE_HEADER vs Base | Parity |"
    TABLE_DIV="$TABLE_DIV :---: | :---: |"
  fi
done
echo "$TABLE_HEADER" >> "$SUMMARY_MD"
echo "$TABLE_DIV" >> "$SUMMARY_MD"

for TEST in "${SELECTED_TESTS[@]}"; do
  ROW="| **$TEST** |"
  base_weave="${BASELINE_WEAVE["$TEST"]:-0}"
  for E in "${SELECTED_ENGINES[@]}"; do
    e_val="${RESULTS_WEAVE["${E}_${TEST}"]:-0}"
    ROW="$ROW ${e_val} ms |"
    if [ "$E" != "current-release" ]; then
      delta=$(gawk -v b="$base_weave" -v v="$e_val" 'BEGIN { if (b > 0) { pct = ((v - b) / b) * 100.0; if (pct < 0) printf "**%.1f%%**", pct; else printf "+%.1f%%", pct; } else { print "-"; } }')
      parity="${RESULTS_PARITY["${E}_${TEST}"]:-N/A}"
      ROW="$ROW $delta | $parity |"
    fi
  done
  echo "$ROW" >> "$SUMMARY_MD"
done
echo "" >> "$SUMMARY_MD"

# 2. Pure Engine / Traversal Overhead Table (Userland Subtracted)
echo "## 2. Pure Engine / Traversal Overhead (ms) [Userland Subtracted]" >> "$SUMMARY_MD"
echo "" >> "$SUMMARY_MD"
TABLE_HEADER="| Benchmark Test |"
TABLE_DIV="| :--- |"
for E in "${SELECTED_ENGINES[@]}"; do
  TABLE_HEADER="$TABLE_HEADER $E (Overhead ms) |"
  TABLE_DIV="$TABLE_DIV :---: |"
  if [ "$E" != "current-release" ]; then
    TABLE_HEADER="$TABLE_HEADER vs Base | Speedup |"
    TABLE_DIV="$TABLE_DIV :---: | :---: |"
  fi
done
echo "$TABLE_HEADER" >> "$SUMMARY_MD"
echo "$TABLE_DIV" >> "$SUMMARY_MD"

for TEST in "${SELECTED_TESTS[@]}"; do
  ROW="| **$TEST** |"
  base_ovh="${BASELINE_OVERHEAD["$TEST"]:-0}"
  for E in "${SELECTED_ENGINES[@]}"; do
    e_val="${RESULTS_OVERHEAD["${E}_${TEST}"]:-0}"
    ROW="$ROW ${e_val} ms |"
    if [ "$E" != "current-release" ]; then
      delta=$(gawk -v b="$base_ovh" -v v="$e_val" 'BEGIN { if (b > 0) { pct = ((v - b) / b) * 100.0; if (pct < 0) printf "**%.1f%%**", pct; else printf "+%.1f%%", pct; } else { print "-"; } }')
      speedup=$(gawk -v b="$base_ovh" -v v="$e_val" 'BEGIN { if (v > 0) printf "%.2fx", b / v; else if (b > 0) print "inf"; else print "1.00x"; }')
      ROW="$ROW $delta | $speedup |"
    fi
  done
  echo "$ROW" >> "$SUMMARY_MD"
done
echo "" >> "$SUMMARY_MD"

# 3. Motif Callback Call Counts & Evaluation Pruning
echo "## 3. Total Callback Invocations (Scope + Measure + Draw Calls)" >> "$SUMMARY_MD"
echo "" >> "$SUMMARY_MD"
TABLE_HEADER="| Benchmark Test |"
TABLE_DIV="| :--- |"
for E in "${SELECTED_ENGINES[@]}"; do
  TABLE_HEADER="$TABLE_HEADER $E (Calls: S/M/D -> Total) |"
  TABLE_DIV="$TABLE_DIV :---: |"
  if [ "$E" != "current-release" ]; then
    TABLE_HEADER="$TABLE_HEADER vs Base Calls |"
    TABLE_DIV="$TABLE_DIV :---: |"
  fi
done
echo "$TABLE_HEADER" >> "$SUMMARY_MD"
echo "$TABLE_DIV" >> "$SUMMARY_MD"

for TEST in "${SELECTED_TESTS[@]}"; do
  ROW="| **$TEST** |"
  base_calls="${BASELINE_CALLS["$TEST"]:-0}"
  for E in "${SELECTED_ENGINES[@]}"; do
    tot_c="${RESULTS_TOTAL_CALLS["${E}_${TEST}"]:-0}"
    s_c="${RESULTS_SCOPE_CALLS["${E}_${TEST}"]:-0}"
    m_c="${RESULTS_MEASURE_CALLS["${E}_${TEST}"]:-0}"
    d_c="${RESULTS_DRAW_CALLS["${E}_${TEST}"]:-0}"
    ROW="$ROW $s_c / $m_c / $d_c -> **$tot_c** |"
    if [ "$E" != "current-release" ]; then
      delta_c=$(gawk -v b="$base_calls" -v v="$tot_c" 'BEGIN { if (b > 0) { pct = ((v - b) / b) * 100.0; if (pct < 0) printf "**%.1f%%**", pct; else if (pct > 0) printf "+%.1f%%", pct; else print "0.0%"; } else { print "-"; } }')
      ROW="$ROW $delta_c |"
    fi
  done
  echo "$ROW" >> "$SUMMARY_MD"
done
echo "" >> "$SUMMARY_MD"

# 4. Detailed Component Breakdown (Scope / Measure / Draw / Overhead)
echo "## 4. Detailed Userland vs. Overhead Breakdown" >> "$SUMMARY_MD"
echo "" >> "$SUMMARY_MD"
echo "| Test | Engine | Total Weave | Scope [ms (calls)] | Measure [ms (calls)] | Draw [ms (calls)] | Userland Sum [ms (calls)] | Engine Overhead | Overhead % |" >> "$SUMMARY_MD"
echo "| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |" >> "$SUMMARY_MD"

for TEST in "${SELECTED_TESTS[@]}"; do
  for E in "${SELECTED_ENGINES[@]}"; do
    w="${RESULTS_WEAVE["${E}_${TEST}"]:-0}"
    s="${RESULTS_SCOPE["${E}_${TEST}"]:-0}"
    m="${RESULTS_MEASURE["${E}_${TEST}"]:-0}"
    d="${RESULTS_DRAW["${E}_${TEST}"]:-0}"
    u="${RESULTS_USER["${E}_${TEST}"]:-0}"
    o="${RESULTS_OVERHEAD["${E}_${TEST}"]:-0}"
    s_c="${RESULTS_SCOPE_CALLS["${E}_${TEST}"]:-0}"
    m_c="${RESULTS_MEASURE_CALLS["${E}_${TEST}"]:-0}"
    d_c="${RESULTS_DRAW_CALLS["${E}_${TEST}"]:-0}"
    tot_c="${RESULTS_TOTAL_CALLS["${E}_${TEST}"]:-0}"
    ovh_pct=$(gawk -v ov="$o" -v wv="$w" 'BEGIN { if (wv > 0) printf "%.1f%%", (ov / wv) * 100.0; else print "0.0%"; }')
    echo "| **$TEST** | \`$E\` | ${w} ms | ${s} ms (${s_c}) | ${m} ms (${m_c}) | ${d} ms (${d_c}) | ${u} ms (**${tot_c}**) | **${o} ms** | $ovh_pct |" >> "$SUMMARY_MD"
  done
done

echo ""
echo "========================================================================================================="
echo "                                          BENCHMARK SUMMARY                                              "
echo "========================================================================================================="
cat "$SUMMARY_MD"
echo "========================================================================================================="
echo "Summary saved to: $SUMMARY_MD"
