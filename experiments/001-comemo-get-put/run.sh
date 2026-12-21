#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== 1. links=0, put-mode=decl ==="
python3 "$DIR/bench_watch.py" --input links=0 --input put-mode=decl

echo "=== 2. links=0, put-mode=fn ==="
python3 "$DIR/bench_watch.py" --input links=0 --input put-mode=fn

echo "=== 3. links=0.3, put-mode=decl ==="
python3 "$DIR/bench_watch.py" --input links=0.3 --input put-mode=decl

echo "=== 4. links=0.3, put-mode=fn ==="
python3 "$DIR/bench_watch.py" --input links=0.3 --input put-mode=fn
