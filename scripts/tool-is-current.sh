#!/usr/bin/env bash
# tool-is-current.sh <tool> <minimum>: succeed if the tool on PATH is that version or newer.
# Prints the version it found, or `unknown`.
set -euo pipefail

case "$1" in
    lefthook) output="$(lefthook version 2>&1 || true)" ;;
    cargo-*) output="$(cargo "${1#cargo-}" --version 2>&1 || true)" ;;
    *) output="$("$1" --version 2>&1 || true)" ;;
esac
if ! [[ "$output" =~ [0-9]+\.[0-9]+\.[0-9]+ ]]; then
    echo unknown
    exit 1
fi
got="${BASH_REMATCH[0]}"
echo "$got"
awk -v got="$got" -v min="$2" 'BEGIN {
    split(got, a, "."); split(min, b, ".")
    for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) exit (a[i] + 0 < b[i] + 0)
}'
