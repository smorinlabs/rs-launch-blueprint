#!/bin/bash
# R09 synthesis evidence: source-precedent checks (S-series).
# Asserts the py/ts facts the synthesis relies on, extracted offline at the
# exact pins the Opus leg read, plus the accepted R18/R21 facts.
# No network. Exits nonzero on any FAIL.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../../../../.." && pwd)"
PY=/Users/stevemorin/c/py-launch-blueprint
TS=/Users/stevemorin/c/ts-launch-blueprint
PY_PIN=b08bccfb55d05f15e46a83b52c5660b1881d19f5
TS_PIN=cb1cbcb2e88b898e8c081b0abbfabc1630079c00

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1"; }

echo "INFO: date-utc $(date -u +%Y-%m-%dT%H:%M:%SZ)"

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/r09-sources.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# S0: pins resolve to commits.
if [ "$(git -C "$PY" cat-file -t "$PY_PIN" 2>/dev/null)" = "commit" ] \
  && [ "$(git -C "$TS" cat-file -t "$TS_PIN" 2>/dev/null)" = "commit" ]; then
  pass "S0 py pin $PY_PIN and ts pin $TS_PIN both resolve to commits"
else
  fail "S0 pinned commits missing"
fi
# Both extractions live under the one mktemp directory the trap removes.
PYX="$SCRATCH/py"
TSX="$SCRATCH/ts"
mkdir -p "$PYX" "$TSX"
git -C "$PY" archive "$PY_PIN" | tar -x -C "$PYX"
git -C "$TS" archive "$TS_PIN" | tar -x -C "$TSX"

# S1: py@pin drives runs-on through vars.RUNNER_*, with zero literal fleet labels.
PYVARS="$(grep -rl 'vars\.RUNNER_' "$PYX/.github/workflows" | wc -l | tr -d ' ')"
PYLIT="$(grep -rn 'runs-on:.*blacksmith' "$PYX/.github/workflows" | wc -l | tr -d ' ')"
echo "INFO: S1 py workflow files using vars.RUNNER_*: $PYVARS; runs-on lines with literal blacksmith: $PYLIT"
if [ "$PYVARS" -gt 0 ] && [ "$PYLIT" -eq 0 ]; then
  pass "S1 py@pin: vars.RUNNER_* fleet ($PYVARS files), zero literal blacksmith runs-on lines"
else
  fail "S1 py@pin census unexpected (files=$PYVARS literal=$PYLIT)"
fi

# S2: py@pin actionlint.yaml declares both runner keys.
if grep -q '^self-hosted-runner:' "$PYX/.github/actionlint.yaml" \
  && grep -q '^config-variables:' "$PYX/.github/actionlint.yaml" \
  && grep -q 'RUNNER_UBUNTU' "$PYX/.github/actionlint.yaml"; then
  pass "S2 py@pin actionlint.yaml carries self-hosted-runner + config-variables (RUNNER_*)"
else
  fail "S2 py@pin actionlint.yaml missing a runner key"
fi

# S3: py@pin invokes create-github-app-token only in release-please.yml.
PYUSED="$(cd "$PYX" && grep -l 'uses: actions/create-github-app-token@' .github/workflows/*.yml | sort)"
if [ "$PYUSED" = ".github/workflows/release-please.yml" ]; then
  pass "S3 py@pin census: action invoked only in release-please.yml"
else
  fail "S3 py@pin census unexpected: [$PYUSED]"
fi

# S4: ts@pin hardcodes every runs-on to ubuntu-latest.
TSRUNS="$(grep -rh 'runs-on:' "$TSX/.github/workflows" | wc -l | tr -d ' ')"
TSOTHER="$(grep -rh 'runs-on:' "$TSX/.github/workflows" | grep -vc 'runs-on: ubuntu-latest$' || true)"
echo "INFO: S4 ts runs-on lines: $TSRUNS total, $TSOTHER non-literal"
if [ "$TSRUNS" -gt 0 ] && [ "$TSOTHER" -eq 0 ]; then
  pass "S4 ts@pin: all $TSRUNS runs-on lines are literal ubuntu-latest"
else
  fail "S4 ts@pin has non-literal runs-on lines"
fi

# S5: ts@pin publish.yml entry is dead (listed in config, no invocation).
TSKEYED="$(grep -c 'publish\.yml' "$TSX/.github/actionlint.yaml" || true)"
TSINVOKE="$(grep -c 'create-github-app-token' "$TSX/.github/workflows/publish.yml" || true)"
TSUSED="$(cd "$TSX" && grep -l 'uses: actions/create-github-app-token@' .github/workflows/*.yml | sort)"
if [ "$TSKEYED" -gt 0 ] && [ "$TSINVOKE" -eq 0 ] \
  && [ "$TSUSED" = ".github/workflows/release-please.yml" ]; then
  pass "S5 ts@pin: publish.yml suppression listed but never invoking (dead entry)"
else
  fail "S5 ts@pin publish.yml evidence unexpected (keyed=$TSKEYED invoke=$TSINVOKE used=[$TSUSED])"
fi

# S6: D-022(1) org judgment against Blacksmith in a public template.
if grep -qF 'Blacksmith explicitly not reused for a public template' \
  "$TSX/docs/port/TS_PORT_DECISIONS.md"; then
  pass "S6 ts@pin D-022(1): Blacksmith explicitly not reused for a public template"
else
  fail "S6 D-022(1) sentence not found at ts pin"
fi

# S7: R18 accepted decision names the federation vars.* reads, including the optional third.
# shellcheck disable=SC2016 # Backticks are literal Markdown in R18's DECISION.md, not command substitution.
if grep -qF 'repository variables `ANTHROPIC_FEDERATION_RULE_ID` and `ANTHROPIC_ORGANIZATION_ID`' \
  "$ROOT/research/topics/18-ai-assisted-review-workflows/DECISION.md" \
  && grep -qF '`ANTHROPIC_ORGANIZATION_ID`; `ANTHROPIC_SERVICE_ACCOUNT_ID` optional' \
  "$ROOT/research/topics/18-ai-assisted-review-workflows/DECISION.md" \
  && grep -qF 'job-level `env:` read of `vars.*`' \
  "$ROOT/research/topics/18-ai-assisted-review-workflows/DECISION.md"; then
  pass "S7 R18 DECISION: federation vars ANTHROPIC_FEDERATION_RULE_ID + ANTHROPIC_ORGANIZATION_ID (+ optional ANTHROPIC_SERVICE_ACCOUNT_ID) via vars.*"
else
  fail "S7 R18 vars names not found"
fi

# S8: R21 contributors action mints its own token (no create-github-app-token).
if grep -qF 'mints its own installation token' \
  "$ROOT/research/topics/21-contributors-bot-credential-source/DECISION.md"; then
  pass "S8 R21 DECISION: contributors action mints its own installation token"
else
  fail "S8 R21 own-token fact not found"
fi

# S9: py's own comment concedes generated repos have no fleet runners.
if grep -qrF 'no blacksmith runners' "$PYX/.github/workflows/press-verify.yml"; then
  pass "S9 py@pin press-verify.yml: generated repositories have no blacksmith runners"
else
  fail "S9 py press-verify fleet comment not found"
fi

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
