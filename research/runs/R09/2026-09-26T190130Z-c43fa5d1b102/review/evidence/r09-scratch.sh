#!/bin/bash
# R09 synthesis evidence: scratch-cleanup checks (X-series).
# Re-executes the two scripts that create scratch space and asserts that
# neither leaves a new r09-actionlint.* or r09-sources.* entry under $TMPDIR.
# Pre-existing entries are not this script's concern: it compares before/after.
# No network. Exits nonzero on any FAIL.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TMPROOT="${TMPDIR:-/tmp}"
TMPROOT="${TMPROOT%/}"

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1"; }

echo "INFO: date-utc $(date -u +%Y-%m-%dT%H:%M:%SZ)"

listing() {
  find "$TMPROOT" -maxdepth 1 \( -name "r09-$1.*" \) -print | sort
}

# X1/X2: each scratch-using script leaves no new entry behind.
check_leak() {
  local name="$1" id="$2" before after new
  before="$(listing "$name")"
  bash "$SCRIPT_DIR/r09-$name.sh" >/dev/null 2>&1
  after="$(listing "$name")"
  new="$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed '/^$/d')"
  echo "INFO: $id r09-$name.* entries before=$(printf '%s' "$before" | grep -c . || true) after=$(printf '%s' "$after" | grep -c . || true)"
  if [ -z "$new" ]; then
    pass "$id r09-$name.sh leaves no new scratch entry under \$TMPDIR"
  else
    fail "$id r09-$name.sh leaked: $new"
  fi
}
check_leak actionlint X1
check_leak sources X2

# X3: the one script without scratch space creates none.
if ! grep -qE 'mktemp|mkdir' "$SCRIPT_DIR/r09-inputs.sh"; then
  pass "X3 r09-inputs.sh creates no scratch directory (no mktemp/mkdir)"
else
  fail "X3 r09-inputs.sh unexpectedly creates a directory"
fi

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
