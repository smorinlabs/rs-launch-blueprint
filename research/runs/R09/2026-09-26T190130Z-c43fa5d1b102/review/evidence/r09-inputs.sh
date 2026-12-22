#!/bin/bash
# R09 synthesis evidence: registry, prerequisite and shape checks (I-series).
# Asserts the assumes lines are byte-identical to the live registry, the
# prerequisites are current, and review/DECISION.md meets the RUNBOOK §5
# decision-shape contract. No network. Exits nonzero on any FAIL.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUN_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
ROOT="$(cd "$SCRIPT_DIR/../../../../../.." && pwd)"
DECISION="$RUN_DIR/review/DECISION.md"
REGISTRY="$ROOT/docs/port/PARAMETERS.md"
SNAPSHOT="$RUN_DIR/inputs/PARAMETERS.md"

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1"; }

echo "INFO: date-utc $(date -u +%Y-%m-%dT%H:%M:%SZ)"

# I1: live registry byte-identical to the run's snapshot.
if cmp -s "$REGISTRY" "$SNAPSHOT"; then
  pass "I1 live docs/port/PARAMETERS.md byte-identical to inputs snapshot"
else
  fail "I1 live registry differs from inputs snapshot"
fi

# I2-I5: each assumes line byte-identical to the live registry row value.
check_assumes() {
  local param="$1" id="$2"
  local dec_val reg_val
  dec_val="$(sed -n "s/^- assumes $param = //p" "$DECISION")"
  reg_val="$(awk -F'|' -v p="$param" '$2 ~ p {gsub(/^ +| +$/,"",$5); print $5}' "$REGISTRY")"
  if [ -n "$dec_val" ] && [ "$dec_val" = "$reg_val" ]; then
    pass "$id assumes $param byte-identical to live registry"
  else
    fail "$id assumes $param mismatch (decision=[$dec_val] registry=[$reg_val])"
  fi
}
check_assumes "msrv-policy" "I2"
check_assumes "rust-edition" "I3"
check_assumes "target-os-matrix" "I4"
check_assumes "license" "I5"

# I6: R11 prerequisite hashes current.
PRE_DEC="$(grep -o '"decision": "[0-9a-f]*"' "$RUN_DIR/inputs/prerequisites.json" | cut -d'"' -f4)"
PRE_ACC="$(grep -o '"acceptance": "[0-9a-f]*"' "$RUN_DIR/inputs/prerequisites.json" | cut -d'"' -f4)"
LIVE_DEC="$(sha256sum "$ROOT/research/topics/11-ci-workflow-job-structure/DECISION.md" | cut -d' ' -f1)"
LIVE_ACC="$(sha256sum "$ROOT/research/topics/11-ci-workflow-job-structure/acceptance.json" | cut -d' ' -f1)"
if [ "$PRE_DEC" = "$LIVE_DEC" ] && [ "$PRE_ACC" = "$LIVE_ACC" ]; then
  pass "I6 R11 decision + acceptance hashes match prerequisites.json"
else
  fail "I6 R11 prerequisite drift (decision $PRE_DEC/$LIVE_DEC acceptance $PRE_ACC/$LIVE_ACC)"
fi

# I7: prompt hash matches the manifest.
MAN_PROMPT="$(grep -o '"prompt": "[0-9a-f]*"' "$RUN_DIR/manifest.json" | cut -d'"' -f4)"
LIVE_PROMPT="$(sha256sum "$RUN_DIR/inputs/prompt.md" | cut -d' ' -f1)"
if [ "$MAN_PROMPT" = "$LIVE_PROMPT" ]; then
  pass "I7 inputs/prompt.md hash matches manifest input_hashes.prompt"
else
  fail "I7 prompt hash mismatch"
fi

# I8: ledger rows for the bundle.
LEDGER="$ROOT/docs/port/COMMONALITY.md"
if grep -F '| F031 |' "$LEDGER" | grep -q 'DIVERGENT' \
  && grep -F '| F056 |' "$LEDGER" | grep -q 'DIVERGENT' \
  && grep -F '| F057 |' "$LEDGER" | grep -q 'DIVERGENT' \
  && grep -F '| F058 |' "$LEDGER" | grep -q 'DIVERGENT' \
  && grep -F '| F031 |' "$LEDGER" | grep -q 'R09' \
  && grep -F '| F072 |' "$LEDGER" | grep -q 'COMMON'; then
  pass "I8 F031/F056/F057/F058 DIVERGENT at R09; F072 COMMON present"
else
  fail "I8 ledger rows unexpected"
fi

# I9: raw reports present and nonempty.
MUSE_RAW="$RUN_DIR/raw/muse.md"
OPUS_RAW="$RUN_DIR/raw/opus.md"
if [ -s "$MUSE_RAW" ] && [ -s "$OPUS_RAW" ]; then
  echo "INFO: I9 muse sha256 $(sha256sum "$MUSE_RAW" | cut -d' ' -f1)"
  echo "INFO: I9 opus sha256 $(sha256sum "$OPUS_RAW" | cut -d' ' -f1)"
  pass "I9 both raw reports present and nonempty"
else
  fail "I9 raw report missing or empty"
fi

# I10: H2 shape is exactly the RUNBOOK §5 contract (no Supersedes: no reversal).
H2GOT="$(grep '^## ' "$DECISION")"
H2WANT="## Decision
## Parameters
## Empirical check
## Engines"
if [ "$H2GOT" = "$H2WANT" ]; then
  pass "I10 DECISION H2s exactly Decision/Parameters/Empirical check/Engines"
else
  fail "I10 DECISION H2s unexpected: [$H2GOT]"
fi

# I11: required H3 and exactly one bare re-verify line (the publisher's
# parser, scripts/research_package.py reverify_of, requires 're-verify: <value>').
if grep -q '^### Principles and implementation' "$DECISION" \
  && [ "$(grep -c '^re-verify: ' "$DECISION")" -eq 1 ] \
  && [ "$(grep -cE '^[[:space:]]*re-verify:' "$DECISION")" -eq 1 ]; then
  pass "I11 Principles H3 and exactly one bare 're-verify: ' line present"
else
  fail "I11 Principles H3 missing or not exactly one bare 're-verify: ' line"
fi

# I12: no CONFLICT raised by either leg or the synthesis.
if ! grep -q '^CONFLICT:' "$MUSE_RAW" \
  && ! grep -q '^CONFLICT:' "$OPUS_RAW" \
  && ! grep -q '^CONFLICT:' "$DECISION"; then
  pass "I12 no CONFLICT line in either raw report or DECISION"
else
  fail "I12 unexpected CONFLICT line"
fi

# I13: R11 reliance phrases present in the accepted decision.
R11D="$ROOT/research/topics/11-ci-workflow-job-structure/DECISION.md"
if grep -qF 'ONE job named check per entry of' "$R11D" \
  && grep -qF 'lands on' "$R11D" \
  && grep -qF 'workflow-lint' "$R11D"; then
  pass "I13 R11 matrix/single-runner/workflow-lint rules present"
else
  fail "I13 R11 reliance phrase missing"
fi

# I14: both raw reports pass the bundle shape gate.
S14a="$(bash "$ROOT/scripts/check-answer-shape.sh" "$MUSE_RAW" bundle 2>&1)"
C14a=$?
S14b="$(bash "$ROOT/scripts/check-answer-shape.sh" "$OPUS_RAW" bundle 2>&1)"
C14b=$?
if [ "$C14a" -eq 0 ] && [ "$C14b" -eq 0 ]; then
  pass "I14 both raw reports pass check-answer-shape.sh bundle"
else
  fail "I14 shape gate failed (muse=$C14a [$S14a] opus=$C14b [$S14b])"
fi

# I15: no invented assumes line for the non-consumed R11 value.
if ! grep -q '^- assumes ci-job-structure' "$DECISION"; then
  pass "I15 no invented assumes ci-job-structure line"
else
  fail "I15 invented assumes ci-job-structure line present"
fi

# I16: prompt Couplings consumes empty; R11 related, not a registry dependency.
CONSUMES_SPAN="$(sed -n '/^- consumes:$/,/^- effort/p' "$RUN_DIR/inputs/prompt.md" | wc -l | tr -d ' ')"
if [ "$CONSUMES_SPAN" -eq 2 ] \
  && grep -qF 'related (not a registry dependency): R11' "$RUN_DIR/inputs/prompt.md"; then
  pass "I16 prompt consumes empty; R11 related, not a registry dependency"
else
  fail "I16 prompt couplings unexpected (span=$CONSUMES_SPAN)"
fi

# I17: quoted candidate YAML byte-identical to the evidence file.
QUOTED="$(awk '/<!-- r09-candidate-begin -->/{f=1;next} /<!-- r09-candidate-end -->/{f=0} f' "$DECISION" \
  | grep -v '^```' )"
if printf '%s\n' "$QUOTED" | cmp -s - "$SCRIPT_DIR/actionlint.candidate.yml"; then
  pass "I17 DECISION candidate YAML byte-identical to actionlint.candidate.yml"
else
  fail "I17 candidate YAML mismatch"
fi

# I18: evidence integrity.
if (cd "$SCRIPT_DIR" && sha256sum -c SHA256SUMS >/dev/null 2>&1); then
  pass "I18 SHA256SUMS verifies scripts + candidate file"
else
  fail "I18 SHA256SUMS verification failed"
fi

# I19: owns none.
if grep -qxF -- '- owns: none' "$DECISION"; then
  pass "I19 owns: none line present"
else
  fail "I19 owns line unexpected"
fi

# I20: exactly four assumes lines.
ASSUMES_N="$(grep -c '^- assumes ' "$DECISION")"
if [ "$ASSUMES_N" -eq 4 ]; then
  pass "I20 exactly four assumes lines"
else
  fail "I20 assumes count = $ASSUMES_N"
fi

# I21: Muse substitutes for Codex under the live engine_overrides; the pinned
# inputs and manifest predate the override and still name codex, opus.
ENG21="$(python3 - "$ROOT/research/EXECUTION.json" "$RUN_DIR/inputs/EXECUTION.json" "$RUN_DIR/manifest.json" <<'PYEOF'
import json, sys
live, pinned, man = (json.load(open(p)) for p in sys.argv[1:4])
print(",".join(live.get("engine_overrides", {}).get("R09", [])),
      ",".join(pinned["items"]["R09"]["engines"]),
      "present" if "engine_overrides" in pinned and "R09" in pinned["engine_overrides"] else "absent",
      ",".join(man["required_engines"]))
PYEOF
)"
echo "INFO: I21 python3 $(python3 --version 2>&1 | cut -d' ' -f2); live-override pinned-engines pinned-override manifest = $ENG21"
if [ "$ENG21" = "muse,opus codex,opus absent codex,opus" ] \
  && grep -qF 'extends the substitution to the research wave R08, R09,' "$ROOT/research/RUNBOOK.md"; then
  pass "I21 live engine_overrides R09 = muse,opus (RUNBOOK Q17.A); pinned inputs + manifest predate it (codex,opus)"
else
  fail "I21 engine substitution record unexpected [$ENG21]"
fi

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
