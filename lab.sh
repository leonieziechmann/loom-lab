#!/usr/bin/env bash
# loom-lab CLI: unified R&D helper for benchmarking, comemo profiling, verification, and experiments.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

usage() {
  cat <<'EOF'
loom-lab — R&D CLI for fast reactive Loom engines

Usage: ./lab.sh <command> [args...]

Commands:
  status                       Show active engine, available engines, experiments, and git status
  bench [args...]              Run multi-engine compile benchmark + PDF parity (wraps run_benchmark.sh)
                               Example: ./lab.sh bench --engines "current-release escalating" --tests "01_showcase 05_invoice_pro" --runs 3
  watch [args...]              X-ray incremental typst watch + comemo cache hits (wraps scripts/trace_watch.py)
                               Example: ./lab.sh watch --engine escalating --test 11_local_fixpoint --input mode=local
  test [--quick]               Run full or quick verification suite (wraps run_tests.sh)
  v2 [--quick]                 Run bare-bones Loom v2 (comemo-scope) verification suite (wraps scripts/verify_v2.py)
  semantics [args...]          Run 23 legacy semantic parity cases (wraps scripts/verify_semantics.py)
  generators [--quick]         Verify procedural generators 06/07 (wraps scripts/verify_generators.py)
  probe comemo [args...]       Run Typst/comemo hashing & call-depth probe
  probe micro [args...]        Run context/system-field micro-benchmark suite
  nodes [args...]              Count structural & induced nodes via Phase 0
  new-engine <name> [base]     Clone an existing engine (default: escalating) into engines/<name>/
  new-exp <slug>               Scaffold experiments/NNN-<slug>/ with README, main.typ, and run.sh
EOF
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  help|-h|--help)
    usage
    ;;

  status)
    echo "=== loom-lab status ==="
    echo "Active engine ($(grep -m1 'engines/' active_engine.typ | sed -E 's#.*engines/([^/]+)/.*#\1#')):"
    echo -n "Available engines: "
    ls -1 engines | tr '\n' ' '; echo
    echo "Experiments:"
    find experiments -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | sed 's/^/  - /' || true
    echo "--- Latest LAB_LOG entries ---"
    grep -E '^### [0-9]{4}-' LAB_LOG.md | head -n 5 || true
    echo "--- Git status ---"
    git status --short 2>/dev/null || echo "(not a git repo yet)"
    ;;

  bench)
    exec bash "$ROOT/run_benchmark.sh" "$@"
    ;;

  watch)
    exec python3 "$ROOT/scripts/trace_watch.py" "$@"
    ;;

  test)
    exec bash "$ROOT/run_tests.sh" "$@"
    ;;

  v2)
    exec python3 "$ROOT/scripts/verify_v2.py" "$@"
    ;;

  semantics)
    exec python3 "$ROOT/scripts/verify_semantics.py" "$@"
    ;;

  generators)
    exec python3 "$ROOT/scripts/verify_generators.py" "$@"
    ;;

  probe)
    sub="${1:-}"
    shift || true
    case "$sub" in
      comemo) exec python3 "$ROOT/scripts/erweitert/memoization_cost_probe.py" "$@" ;;
      micro)  exec python3 "$ROOT/micro-benchmarks/run.py" "$@" ;;
      *)      echo "Usage: ./lab.sh probe <comemo|micro> [args...]" >&2; exit 2 ;;
    esac
    ;;

  nodes)
    exec python3 "$ROOT/scripts/count_nodes.py" "$@"
    ;;

  new-engine)
    name="${1:-}"
    base="${2:-escalating}"
    if [ -z "$name" ]; then
      echo "Usage: ./lab.sh new-engine <name> [base-engine]" >&2
      exit 2
    fi
    if [ ! -d "engines/$base" ]; then
      echo "Base engine not found: engines/$base" >&2
      exit 1
    fi
    if [ -e "engines/$name" ]; then
      echo "Engine already exists: engines/$name" >&2
      exit 1
    fi
    cp -r "engines/$base" "engines/$name"
    echo "Created engines/$name/ (cloned from $base)."
    echo "Next: test it with ./lab.sh bench --engines \"current-release $name\" --tests \"01_showcase\" --runs 3"
    ;;

  new-exp)
    slug="${1:-}"
    if [ -z "$slug" ]; then
      echo "Usage: ./lab.sh new-exp <slug>" >&2
      exit 2
    fi
    max_num=0
    for d in experiments/[0-9][0-9][0-9]-*; do
      [ -d "$d" ] || continue
      num="${d#experiments/}"
      num="${num%%-*}"
      num=$((10#$num))
      if (( num > max_num )); then max_num=$num; fi
    done
    next=$(printf "%03d" $((max_num + 1)))
    dir="experiments/${next}-${slug}"
    mkdir -p "$dir"
    today=$(date +%Y-%m-%d)
    cat > "$dir/README.md" <<EOF
# Experiment ${next}: ${slug}

- **Datum:** ${today}
- **Hypothese:**
- **Aufbau:**
- **Ergebnis:**
- **Erkenntnisse für \`LEARNINGS.md\`:**
EOF
    cat > "$dir/main.typ" <<EOF
// Experiment ${next}: ${slug}
#set page(height: auto)
= Experiment ${next}: ${slug}
EOF
    cat > "$dir/run.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
DIR="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")" && pwd)"
ROOT="\$(cd "\$DIR/../.." && pwd)"
typst compile --root "\$ROOT" --ignore-system-fonts "\$DIR/main.typ" "\$DIR/out.pdf"
EOF
    chmod +x "$dir/run.sh"
    echo "Created $dir/ (README.md, main.typ, run.sh)"
    echo "Don't forget to log the outcome in LAB_LOG.md!"
    ;;

  *)
    echo "Unknown command: $cmd" >&2
    usage >&2
    exit 2
    ;;
esac
