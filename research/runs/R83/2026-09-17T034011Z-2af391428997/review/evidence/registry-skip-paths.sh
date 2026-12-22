#!/usr/bin/env bash
# R83 revision 2 evidence — every SKIP path of registry-and-standard.sh, exercised.
#
# The decision says each unreachable source is SKIPped under a name rather than silently
# dropped or reported as a FAIL. This script copies registry-and-standard.sh into a mktemp
# directory under $TMPDIR, makes each of its four external inputs unreachable in the copy,
# runs the copy, and asserts the exact SKIP line for each:
#   * crates.io        -> host rewritten to crates.invalid (RFC 6761 reserved, never resolves)
#   * rustsec.org      -> host rewritten to rustsec.invalid
#   * rest-standards   -> STANDARD_REPO pointed at a directory that does not exist
#   * gh               -> the `command -v gh` probe rewritten to a command that does not exist
# No request leaves the machine. Each rewrite is asserted to have applied, so a later edit of
# the original that moves one of these lines fails this script instead of passing vacuously.
set -euo pipefail

GREP=/usr/bin/grep
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIGINAL="$SCRIPT_DIR/registry-and-standard.sh"

PASS=0
FAIL=0

check() { # check <name> <expected-substring> <file>
  if $GREP -qF -- "$2" "$3"; then
    printf 'PASS  %s\n' "$1"; PASS=$((PASS + 1))
  else
    printf 'FAIL  %s  (expected substring not found: %s)\n' "$1" "$2"; FAIL=$((FAIL + 1))
  fi
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/r83-skips-XXXXXX")"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

printf '== environment ==\n'
printf 'grep: %s\n' "$($GREP --version | head -1)"
printf 'original: registry-and-standard.sh sha256 %s\n' "$(shasum -a 256 "$ORIGINAL" | cut -d' ' -f1)"

COPY="$WORK/registry-and-standard.unreachable.sh"
sed -e 's#https://crates\.io/#https://crates.invalid/#g' \
    -e 's#https://rustsec\.org/#https://rustsec.invalid/#g' \
    -e "s#^STANDARD_REPO=.*#STANDARD_REPO=$WORK/no-such-clone#" \
    -e 's#command -v gh #command -v gh-absent-r83 #' \
    "$ORIGINAL" > "$COPY"

printf '\n== rewrites applied to the copy ==\n'
rewrite() { # rewrite <name> <pattern-that-must-now-be-absent> <pattern-that-must-now-be-present>
  if ! $GREP -qF -- "$2" "$COPY" && $GREP -qF -- "$3" "$COPY"; then
    printf 'PASS  %s\n' "$1"; PASS=$((PASS + 1))
  else
    printf 'FAIL  %s  (rewrite did not apply)\n' "$1"; FAIL=$((FAIL + 1))
  fi
}
rewrite 'S0.crates every crates.io URL now points at crates.invalid' 'https://crates.io/' 'https://crates.invalid/'
rewrite 'S0.rustsec every rustsec.org URL now points at rustsec.invalid' 'https://rustsec.org/' 'https://rustsec.invalid/'
rewrite 'S0.standard STANDARD_REPO now names a missing directory' 'STANDARD_REPO=/Users/' "STANDARD_REPO=$WORK/no-such-clone"
rewrite 'S0.gh the gh probe now names a missing command' 'command -v gh >' 'command -v gh-absent-r83 >'

printf '\n== the copy, run ==\n'
set +e
bash "$COPY" > "$WORK/run.out" 2>&1
RC=$?
set -e
sed -e "s#$WORK#<work>#g" -e 's/^retrieved: .*/retrieved: <timestamp>/' "$WORK/run.out"
printf 'exit=%s\n' "$RC"

printf '\n== assertions ==\n'
check 'S1 crates.io unreachable -> one named SKIP covering B1..B9 and B27' \
  "SKIP  B1..B9, B27 (every crates.io check)  (crates.io could not be reached)" "$WORK/run.out"
for crate in oas3 proptest openapi-fuzzer; do
  check "S2.$crate rustsec.org unreachable -> B10.$crate SKIPped by name, not FAILed" \
    "SKIP  B10.$crate  (rustsec.org could not be reached)" "$WORK/run.out"
done
check 'S3 no rest-standards clone -> one named SKIP covering B11..B22, B25 and B26' \
  "SKIP  B11..B22, B25, B26 (every standard quote and the Spectral cross-check)" "$WORK/run.out"
check 'S4 gh absent -> one named SKIP covering B23 and B24' \
  "SKIP  B23, B24 (both GitHub repositories)  (the gh CLI is not on PATH)" "$WORK/run.out"
check 'S5 every check is accounted for: six SKIP lines, no PASS, no FAIL' \
  'PASS=0 FAIL=0 SKIP=6 TOTAL=6' "$WORK/run.out"
if [ "$RC" -eq 0 ]; then
  printf 'PASS  %s\n' 'S6 the copy exits 0 when every source is unreachable (SKIP is not failure)'; PASS=$((PASS + 1))
else
  printf 'FAIL  %s  (exit %s)\n' 'S6 the copy exits 0 when every source is unreachable' "$RC"; FAIL=$((FAIL + 1))
fi

printf '\n== totals ==\n'
printf 'PASS=%d FAIL=%d SKIP=0 TOTAL=%d\n' "$PASS" "$FAIL" "$((PASS + FAIL))"
[ "$FAIL" -eq 0 ]
