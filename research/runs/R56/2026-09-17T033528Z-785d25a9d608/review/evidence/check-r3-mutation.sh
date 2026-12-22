#!/usr/bin/env bash
# R56 evidence, revision 3 — a mutation test of `check-parameters-r3.sh`, proving the two
# repairs behave as `## Empirical check` says rather than only passing on a clean tree.
#   EA-1  a LATER auditor file that quotes every probe fixture must not break the census:
#         PA10, PA10c.1 and PA10c.2 must still PASS.
#   EA-3  a one-byte edit to a pinned prior-revision artifact must FAIL its pin and make the
#         script exit non-zero: one revision-1 file (refresh-snapshots.sh, PA12.11) and one
#         revision-2 file (check-probe-r2.log, PA13.4) are edited.
# All mutation happens in a copy under $TMPDIR; nothing in the repository is written. The
# fixture strings are assembled from two halves so that this file never contains them and
# cannot itself enter the census it is testing.
set -euo pipefail
set -o pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../../.." && pwd)"
run_rel="${here#"$root"/}"
run_rel="${run_rel%/review/evidence}"
fail=0
ok()   { printf 'PASS %s — %s\n' "$1" "$2"; }
bad()  { printf 'FAIL %s — %s\n' "$1" "$2"; fail=$((fail + 1)); }
want() { if [ "$2" = "$3" ]; then ok "$1" "$3"; else bad "$1" "expected [$2], got [$3]"; fi; }

printf 'date-utc: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

work="$(mktemp -d "${TMPDIR:-/tmp}/r56mut-r3-XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/$run_rel" "$work/docs/port"
cp -R "$root/$run_rel/review" "$work/$run_rel/"
cp "$root/docs/port/PARAMETERS.md" "$work/docs/port/"

# Baseline: the unmutated copy must pass, or the mutation results below mean nothing.
set +e
(cd "$work" && "./$run_rel/review/evidence/check-parameters-r3.sh") > "$work/base.txt" 2>&1
base_status=$?
set -e
want 'M0 baseline-exit' '0' "$base_status"

# The mutations.
a='sk_live_R56'
printf 'an auditor quoting %s %s %s\n' "${a}PROBE_DO_NOT_LOG" "${a}R2_STORED_DO_NOT_LOG" \
  "${a}R2_CONFIG_DO_NOT_LOG" > "$work/$run_rel/review/audit-zzz-later.md"
printf '\n' >> "$work/$run_rel/review/evidence/refresh-snapshots.sh"
printf '\n' >> "$work/$run_rel/review/evidence/check-probe-r2.log"

set +e
(cd "$work" && "./$run_rel/review/evidence/check-parameters-r3.sh") > "$work/mut.txt" 2>&1
mut_status=$?
set -e
want 'M1 mutated-exit' '1' "$mut_status"
want 'M2 EA-1-census-ignores-later-audit' '3' \
  "$(/usr/bin/grep -c -E '^PASS (PA10|PA10c\.1|PA10c\.2) ' "$work/mut.txt" || true)"
want 'M3 EA-3-exactly-the-edited-pins-fail' 'PA12.11 PA13.4 ' \
  "$(/usr/bin/grep '^FAIL ' "$work/mut.txt" | cut -d' ' -f2 | sort | tr '\n' ' ')"
want 'M4 EA-3-failure-count' 'CHECK_FAILURES=2' "$(/usr/bin/grep -o 'CHECK_FAILURES=[0-9]*' "$work/mut.txt")"

printf 'CHECK_FAILURES=%s\n' "$fail"
[ "$fail" -eq 0 ]
