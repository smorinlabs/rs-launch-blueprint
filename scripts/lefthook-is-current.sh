#!/usr/bin/env bash
# lefthook-is-current.sh <minimum>: succeed if the lefthook on PATH is that version or newer.
set -euo pipefail

got="$(lefthook version 2>/dev/null | awk '{ print $1; exit }')" || exit 1
[[ "$got" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
awk -v got="$got" -v min="$1" 'BEGIN {
    split(got, a, "."); split(min, b, ".")
    for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) exit (a[i] + 0 < b[i] + 0)
}'
