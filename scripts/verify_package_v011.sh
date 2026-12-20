#!/usr/bin/env bash
# Herkunft: neu in der Bachelorarbeit – Prüfung des Nachbaus current-release am veröffentlichten Paket
#   @preview/loom:0.1.1 (Abschnitt 6.1).
#
# Compiles the test documents with the published package @preview/loom:0.1.1 and
# with the rebuild current-release and compares the PDF files (SHA-256). This is
# the basis of the sentence on the package in thesis section 6.1: the reference
# of every check produces the same output as the package. First written on
# 2026-10-20 as meetings/2026-10-20-quellenpruefung/experimente/paket-testdokumente.sh.
# Not covered: the generator configurations and the semantic cases (there the
# package differs from the rebuild in four cases, see section 4.6 of
# meetings/2026-10-20-quellenpruefung/umsetzung.md).
#
# The script works in a private copy of code/ in a new temporary directory; the
# switch engines/paket/setup.typ provides the same names as the engines but
# imports the package. Typst downloads the package from packages.typst.org on
# the first run and caches it.
#
# Usage (from the repository root, inside `nix develop`):
#   bash code/scripts/package_parity.sh                          # test documents 01-11
#   bash code/scripts/package_parity.sh 01_showcase 05_invoice_pro
# Exit status 1 if a PDF differs or a document does not compile.
set -euo pipefail
CODE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TESTS="${*:-01_showcase 02_static_pruning 03_dense_motifs 04_deep_nesting 05_invoice_pro 06_generator 07_realistic_generator 08_fixpoint_relaxation 09_fixpoint_dag 10_fixpoint_complex_layout 11_local_fixpoint}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/copy" "$WORK/pdf"
(cd "$CODE_DIR" && tar --exclude=./results -cf - .) | tar -xf - -C "$WORK/copy"
mkdir -p "$WORK/copy/engines/paket"
cat > "$WORK/copy/engines/paket/setup.typ" <<'EOF'
#import "@preview/loom:0.1.1": construct-loom, matcher, mutator, guards, query, frame, path, collection
#let default-loom = construct-loom(<bench-suite>)
#let weave = default-loom.weave
#let motif = default-loom.motif
#let prebuild-motif = default-loom.prebuild-motif
#let managed-motif = motif.managed
#let compute-motif = motif.compute
#let content-motif = motif.content
#let data-motif = motif.data
#let plain-motif = motif.plain
EOF

for e in current-release paket; do
  sed -E "s#engines/[A-Za-z0-9-]+/setup\.typ#engines/$e/setup.typ#g" \
    "$CODE_DIR/active_engine.typ" > "$WORK/copy/active_engine.typ"
  for t in $TESTS; do
    typst compile --root "$WORK/copy" --ignore-system-fonts --creation-timestamp 1700000000 \
      "$WORK/copy/tests/$t/main.typ" "$WORK/pdf/$t-$e.pdf"
  done
done

DIFF=0
for t in $TESTS; do
  a=$(sha256sum "$WORK/pdf/$t-current-release.pdf" | cut -c1-16)
  b=$(sha256sum "$WORK/pdf/$t-paket.pdf" | cut -c1-16)
  if [ "$a" = "$b" ]; then
    echo "$t identical ($a)"
  else
    echo "$t DIFFERENT (current-release $a, package $b)"
    DIFF=1
  fi
done
exit $DIFF
