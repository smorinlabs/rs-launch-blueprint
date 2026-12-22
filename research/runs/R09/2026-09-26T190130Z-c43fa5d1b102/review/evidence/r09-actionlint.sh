#!/bin/bash
# R09 synthesis evidence: actionlint behaviour checks (A-series).
# Every cited actionlint claim in review/DECISION.md executes here against
# fixture trees in scratch. No network. Exits nonzero on any FAIL.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../../../../.." && pwd)"
ACTIONLINT=/opt/homebrew/bin/actionlint

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); echo "PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1"; }

echo "INFO: host $(uname -srm) bash ${BASH_VERSION%%(*}"
echo "INFO: actionlint $("$ACTIONLINT" --version 2>&1 | head -1) at $ACTIONLINT"
echo "INFO: date-utc $(date -u +%Y-%m-%dT%H:%M:%SZ)"

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/r09-actionlint.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

newroot() {
  local r="$SCRATCH/$1"
  mkdir -p "$r/.github/workflows"
  (cd "$r" && git init -q 2>/dev/null || true)
  printf '%s' "$r"
}

# A0: pinned tool version.
if [ "$("$ACTIONLINT" --version 2>&1 | head -1)" = "1.7.12" ]; then
  pass "A0 actionlint is 1.7.12"
else
  fail "A0 actionlint version is not 1.7.12"
fi

# A1: hardcoded labels + matrix, no actionlint.yaml -> exit 0.
R1="$(newroot plain)"
cat > "$R1/.github/workflows/ci.yml" <<'EOF'
name: ci
on: pull_request
jobs:
  plan:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
  check:
    strategy:
      matrix:
        os: [ubuntu-latest, macos-latest]
      fail-fast: false
    runs-on: ${{ matrix.os }}
    steps:
      - run: "true"
EOF
OUT1="$(cd "$R1" && "$ACTIONLINT" 2>&1)"
CODE1=$?
if [ "$CODE1" -eq 0 ] && [ -z "$OUT1" ]; then
  pass "A1 hardcoded labels, no config -> exit 0 silent"
else
  fail "A1 expected exit 0 silent, got exit $CODE1: $OUT1"
fi

# A2: expression-only A2 tree, no config -> exit 0 (vars needs no declaration).
R2="$(newroot expr)"
cat > "$R2/.github/workflows/ci.yml" <<'EOF'
name: ci
on: pull_request
jobs:
  plan:
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
EOF
OUT2="$(cd "$R2" && "$ACTIONLINT" 2>&1)"
CODE2=$?
if [ "$CODE2" -eq 0 ] && [ -z "$OUT2" ]; then
  pass "A2 expression-only runs-on, no config -> exit 0 silent"
else
  fail "A2 expected exit 0 silent, got exit $CODE2: $OUT2"
fi

# A3: literal custom label, no labels block -> exit 1 [runner-label].
R3="$(newroot literal)"
cat > "$R3/.github/workflows/ci.yml" <<'EOF'
name: ci
on: pull_request
jobs:
  plan:
    runs-on: blacksmith-4vcpu-ubuntu-2404
    steps:
      - run: "true"
EOF
OUT3="$(cd "$R3" && "$ACTIONLINT" 2>&1)"
CODE3=$?
if [ "$CODE3" -ne 0 ] && printf '%s' "$OUT3" | grep -q 'runner-label'; then
  pass "A3 literal custom label, no block -> exit 1 [runner-label]"
else
  fail "A3 expected exit 1 [runner-label], got exit $CODE3: $OUT3"
fi

# A4: literal custom label + labels block -> exit 0.
cat > "$R3/.github/actionlint.yaml" <<'EOF'
self-hosted-runner:
  labels:
    - blacksmith-4vcpu-ubuntu-2404
EOF
OUT4="$(cd "$R3" && "$ACTIONLINT" 2>&1)"
CODE4=$?
if [ "$CODE4" -eq 0 ] && [ -z "$OUT4" ]; then
  pass "A4 literal custom label + labels block -> exit 0"
else
  fail "A4 expected exit 0, got exit $CODE4: $OUT4"
fi

# A5: labels block is inert under pure-expression A2 (with and without -> 0).
cat > "$R2/.github/actionlint.yaml" <<'EOF'
self-hosted-runner:
  labels:
    - blacksmith-4vcpu-ubuntu-2404
EOF
OUT5="$(cd "$R2" && "$ACTIONLINT" 2>&1)"
CODE5=$?
if [ "$CODE2" -eq 0 ] && [ "$CODE5" -eq 0 ]; then
  pass "A5 labels block inert under expression-only runs-on (0 without, 0 with)"
else
  fail "A5 expected 0/0, got without=$CODE2 with=$CODE5: $OUT5"
fi

# A6: config-variables is a global allow-list (RUNNER-only list rejects R18 vars).
# The fixture carries R18's env-block reads and its step with: reads.
R6="$(newroot globalvars)"
cat > "$R6/.github/workflows/ci.yml" <<'EOF'
name: ci
on: pull_request
jobs:
  check:
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
    env:
      ANTHROPIC_FEDERATION_RULE_ID: ${{ vars.ANTHROPIC_FEDERATION_RULE_ID }}
      ANTHROPIC_ORGANIZATION_ID: ${{ vars.ANTHROPIC_ORGANIZATION_ID }}
    steps:
      - uses: anthropics/claude-code-action@v1.0.220
        with:
          anthropic_federation_rule_id: ${{ vars.ANTHROPIC_FEDERATION_RULE_ID }}
          anthropic_organization_id: ${{ vars.ANTHROPIC_ORGANIZATION_ID }}
          anthropic_service_account_id: ${{ vars.ANTHROPIC_SERVICE_ACCOUNT_ID }}
EOF
cat > "$R6/.github/actionlint.yaml" <<'EOF'
config-variables:
  - RUNNER_UBUNTU
  - RUNNER_MACOS
EOF
OUT6="$(cd "$R6" && "$ACTIONLINT" 2>&1)"
CODE6=$?
if [ "$CODE6" -ne 0 ] && printf '%s' "$OUT6" | grep -qi 'anthropic_federation_rule_id'; then
  pass "A6a RUNNER-only list rejects R18 vars reads (global allow-list)"
else
  fail "A6a expected exit 1 naming anthropic var, got exit $CODE6: $OUT6"
fi
# A6c: revision 3's four-name list (without ANTHROPIC_SERVICE_ACCOUNT_ID) rejects R18's with: read.
cat > "$R6/.github/actionlint.yaml" <<'EOF'
config-variables:
  - RUNNER_UBUNTU
  - RUNNER_MACOS
  - ANTHROPIC_FEDERATION_RULE_ID
  - ANTHROPIC_ORGANIZATION_ID
EOF
OUT6c="$(cd "$R6" && "$ACTIONLINT" 2>&1)"
CODE6c=$?
if [ "$CODE6c" -ne 0 ] \
  && [ "$(printf '%s' "$OUT6c" | grep -c 'undefined configuration variable')" -eq 1 ] \
  && printf '%s' "$OUT6c" | grep -q 'undefined configuration variable "anthropic_service_account_id"'; then
  pass "A6c four-name list rejects exactly the vars.ANTHROPIC_SERVICE_ACCOUNT_ID with: read"
else
  fail "A6c expected exit 1 naming only anthropic_service_account_id, got exit $CODE6c: $OUT6c"
fi
# The MEDIUM shape's list: RUNNER_* plus R18's three federation names.
cat > "$SCRATCH/medium.yaml" <<'EOF'
config-variables:
  - RUNNER_UBUNTU
  - RUNNER_MACOS
  - ANTHROPIC_FEDERATION_RULE_ID
  - ANTHROPIC_ORGANIZATION_ID
  - ANTHROPIC_SERVICE_ACCOUNT_ID
EOF
cp "$SCRATCH/medium.yaml" "$R6/.github/actionlint.yaml"
OUT6b="$(cd "$R6" && "$ACTIONLINT" 2>&1)"
CODE6b=$?
if [ "$CODE6b" -eq 0 ] && [ -z "$OUT6b" ]; then
  pass "A6b five-name list (RUNNER_* + R18's three vars) -> exit 0 silent"
else
  fail "A6b expected exit 0, got exit $CODE6b: $OUT6b"
fi

# A6d/A6e: R18's accepted fixtures, located through R18's acceptance.json
# (empirical.cwd + argv), linted under the five-name list; their vars.* reads
# are exactly R18's three federation names.
R18T="$ROOT/research/topics/18-ai-assisted-review-workflows"
R18E="$(python3 - "$R18T/acceptance.json" <<'PYEOF'
import json, sys
e = json.load(open(sys.argv[1]))["empirical"]
print(e["cwd"], *e["argv"][1:])
PYEOF
)"
read -r R18CWD R18F1 R18F2 <<<"$R18E"
echo "INFO: A6d R18 acceptance.json empirical cwd=$R18CWD files=$R18F1 $R18F2"
R6d="$(newroot r18accepted)"
cp "$ROOT/$R18CWD/$R18F1" "$R6d/.github/workflows/claude-code-review.yml"
cp "$ROOT/$R18CWD/$R18F2" "$R6d/.github/workflows/claude.yml"
R18RUN="$ROOT/research/runs/R18/2026-09-16T224802Z-41e1cb8604e0"
if [ "$(sha256sum "$R18T/DECISION.md" | cut -d' ' -f1)" = "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["decision_sha256"])' "$R18T/acceptance.json")" ] \
  && cmp -s "$ROOT/$R18CWD/$R18F1" "$R18RUN/review/evidence/$R18F1" \
  && cmp -s "$ROOT/$R18CWD/$R18F2" "$R18RUN/review/evidence/$R18F2"; then
  echo "INFO: A6d R18 topic DECISION matches acceptance.json decision_sha256; fixtures byte-identical in $R18RUN"
  BIND6d=1
else
  BIND6d=0
fi
OUT6n="$(cd "$R6d" && "$ACTIONLINT" 2>&1)"
CODE6n=$?
cp "$SCRATCH/medium.yaml" "$R6d/.github/actionlint.yaml"
OUT6d="$(cd "$R6d" && "$ACTIONLINT" 2>&1)"
CODE6d=$?
if [ "$BIND6d" -eq 1 ] && [ "$CODE6n" -eq 0 ] && [ -z "$OUT6n" ] \
  && [ "$CODE6d" -eq 0 ] && [ -z "$OUT6d" ]; then
  pass "A6d R18's accepted r5 fixtures: exit 0 with no config and exit 0 under the five-name list"
else
  fail "A6d expected bound fixtures 0/0 (bind=$BIND6d noconf=$CODE6n five=$CODE6d): $OUT6n $OUT6d"
fi
VARS6e="$(grep -hv '^[[:space:]]*#' "$R6d/.github/workflows/"*.yml | grep -oE 'vars\.[A-Za-z_][A-Za-z0-9_]*' | sort -u | tr '\n' ' ')"
echo "INFO: A6e distinct vars.* names read outside comments in R18's fixtures: $VARS6e"
if [ "$VARS6e" = "vars.ANTHROPIC_FEDERATION_RULE_ID vars.ANTHROPIC_ORGANIZATION_ID vars.ANTHROPIC_SERVICE_ACCOUNT_ID " ]; then
  pass "A6e R18's fixtures read exactly three vars.* names, all in the five-name list"
else
  fail "A6e unexpected vars.* names in R18's fixtures: [$VARS6e]"
fi

# A7: config-variables: [] bans every vars read.
R7="$(newroot emptyvars)"
cat > "$R7/.github/workflows/claude-code-review.yml" <<'EOF'
name: claude-code-review
on: pull_request
jobs:
  credential-preflight:
    runs-on: ubuntu-latest
    env:
      ANTHROPIC_FEDERATION_RULE_ID: ${{ vars.ANTHROPIC_FEDERATION_RULE_ID }}
      ANTHROPIC_ORGANIZATION_ID: ${{ vars.ANTHROPIC_ORGANIZATION_ID }}
    steps:
      - uses: anthropics/claude-code-action@v1.0.220
        with:
          anthropic_federation_rule_id: ${{ vars.ANTHROPIC_FEDERATION_RULE_ID }}
          anthropic_organization_id: ${{ vars.ANTHROPIC_ORGANIZATION_ID }}
          anthropic_service_account_id: ${{ vars.ANTHROPIC_SERVICE_ACCOUNT_ID }}
EOF
printf 'config-variables: []\n' > "$R7/.github/actionlint.yaml"
OUT7="$(cd "$R7" && "$ACTIONLINT" 2>&1)"
CODE7=$?
if [ "$CODE7" -ne 0 ] \
  && [ "$(printf '%s' "$OUT7" | grep -c 'no configuration variable is allowed since the variables list is empty')" -eq 5 ]; then
  pass "A7 empty config-variables list rejects all five R18 vars reads (env + with:)"
else
  fail "A7 expected exit 1 with five empty-list diagnostics, got exit $CODE7: $OUT7"
fi

# Shared token fixtures for A8/A9/A10.
R8="$(newroot token)"
cat > "$R8/.github/workflows/release-please.yml" <<'EOF'
name: release-please
on:
  push:
    branches: [main]
jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - id: mint
        uses: actions/create-github-app-token@v3
        with:
          client-id: ${{ secrets.APP_CLIENT_ID }}
          private-key: ${{ secrets.APP_PRIVATE_KEY }}
EOF
cat > "$R8/.github/workflows/publish.yml" <<'EOF'
name: publish
on:
  push:
    branches: [main]
jobs:
  publish:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
EOF

# A8: stale-metadata pair fires iff the file invokes the action.
OUT8="$(cd "$R8" && "$ACTIONLINT" 2>&1)"
CODE8=$?
echo "INFO: A8 raw output:"
printf '%s\n' "$OUT8" | sed 's/^/INFO: A8 | /'
DIAG8="$(printf '%s' "$OUT8" | grep -c '\.yml:')"
PUB8="$(printf '%s' "$OUT8" | grep -c 'publish\.yml:' || true)"
if [ "$CODE8" -ne 0 ] \
  && printf '%s' "$OUT8" | grep -qF 'input "client-id" is not defined in action "actions/create-github-app-token@v3"' \
  && printf '%s' "$OUT8" | grep -qF 'missing input "app-id" which is required by action "actions/create-github-app-token@v3"' \
  && [ "$DIAG8" -eq 2 ] && [ "$PUB8" -eq 0 ]; then
  pass "A8 mint without suppression -> exactly the stale pair, on release-please.yml only"
else
  fail "A8 expected exactly the pair on release-please.yml (exit=$CODE8 diags=$DIAG8 publish=$PUB8)"
fi

# A9: narrow suppression -> 0; +publish.yml entry -> 0 (dead entry).
cp "$SCRIPT_DIR/actionlint.candidate.yml" "$R8/.github/actionlint.yaml"
OUT9="$(cd "$R8" && "$ACTIONLINT" 2>&1)"
CODE9=$?
if [ "$CODE9" -eq 0 ] && [ -z "$OUT9" ]; then
  pass "A9a narrow suppression (candidate file) -> exit 0"
else
  fail "A9a expected exit 0, got exit $CODE9: $OUT9"
fi
cat >> "$R8/.github/actionlint.yaml" <<'EOF'
  .github/workflows/publish.yml:
    ignore:
      - >-
        input "client-id" is not defined in action
        "actions/create-github-app-token@v3"
      - >-
        missing input "app-id" which is required by action
        "actions/create-github-app-token@v3"
EOF
OUT9b="$(cd "$R8" && "$ACTIONLINT" 2>&1)"
CODE9b=$?
if [ "$CODE9b" -eq 0 ] && [ -z "$OUT9b" ]; then
  pass "A9b +publish.yml entry -> exit 0 identical (entry is dead config)"
else
  fail "A9b expected exit 0, got exit $CODE9b: $OUT9b"
fi

# A10: invocation form — bare relative path honours paths:, ./-prefixed bypasses.
R10="$(newroot invoc)"
cp "$R8/.github/workflows/release-please.yml" "$R10/.github/workflows/release-please.yml"
cp "$SCRIPT_DIR/actionlint.candidate.yml" "$R10/.github/actionlint.yaml"
OUT10a="$(cd "$R10" && "$ACTIONLINT" .github/workflows/release-please.yml 2>&1)"
CODE10a=$?
OUT10b="$(cd "$R10" && "$ACTIONLINT" ./.github/workflows/release-please.yml 2>&1)"
CODE10b=$?
if [ "$CODE10a" -eq 0 ]; then
  pass "A10a repo-relative path arg honours paths: -> exit 0"
else
  fail "A10a expected exit 0, got exit $CODE10a: $OUT10a"
fi
if [ "$CODE10b" -ne 0 ] && printf '%s' "$OUT10b" | grep -qF 'client-id'; then
  pass "A10b ./-prefixed path arg bypasses paths: -> pair resurfaces"
else
  fail "A10b expected exit 1 with pair, got exit $CODE10b: $OUT10b"
fi

# A11: literal label typo caught; fallback-label typo inside expression not.
R11f="$(newroot typos)"
cat > "$R11f/.github/workflows/typos.yml" <<'EOF'
name: typos
on: pull_request
jobs:
  literal:
    runs-on: ubuntu-lates
    steps:
      - run: "true"
  expression:
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-lates' }}
    steps:
      - run: "true"
EOF
OUT11="$(cd "$R11f" && "$ACTIONLINT" 2>&1)"
CODE11=$?
TYPO11="$(printf '%s' "$OUT11" | grep -c 'label "ubuntu-lates" is unknown' || true)"
if [ "$CODE11" -ne 0 ] && [ "$TYPO11" -eq 1 ]; then
  pass "A11 literal typo caught once; expression fallback typo invisible"
else
  fail "A11 expected exit 1 with one typo diagnostic, got exit $CODE11 count=$TYPO11: $OUT11"
fi

# A11b: misspelled variable name passes with no config; config-variables catches it.
R11v="$(newroot vartypo)"
cat > "$R11v/.github/workflows/vartypo.yml" <<'EOF'
name: vartypo
on: pull_request
jobs:
  expression:
    runs-on: ${{ vars.RUNNER_UBUNTUU || 'ubuntu-latest' }}
    steps:
      - run: "true"
EOF
OUT11v="$(cd "$R11v" && "$ACTIONLINT" 2>&1)"
CODE11v=$?
cat > "$R11v/.github/actionlint.yaml" <<'EOF'
config-variables:
  - RUNNER_UBUNTU
  - RUNNER_MACOS
EOF
OUT11w="$(cd "$R11v" && "$ACTIONLINT" 2>&1)"
CODE11w=$?
if [ "$CODE11v" -eq 0 ] && [ -z "$OUT11v" ] \
  && [ "$CODE11w" -ne 0 ] && printf '%s' "$OUT11w" | grep -qi 'runner_ubuntuu'; then
  pass "A11b variable-name typo passes with no config; config-variables list rejects it"
else
  fail "A11b expected 0 silent then nonzero naming RUNNER_UBUNTUU (without=$CODE11v with=$CODE11w): $OUT11v $OUT11w"
fi

# A12: recommended full tree — R11 job names, R18-shaped workflow, candidate config.
R12="$(newroot recommended)"
cat > "$R12/.github/workflows/ci.yml" <<'EOF'
name: ci
on:
  pull_request:
  push:
    branches: [main]
jobs:
  plan:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
  hygiene:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
  workflow-lint:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
  check:
    strategy:
      matrix:
        os: [ubuntu-latest, macos-latest]
      fail-fast: false
    # Escape hatch (R09): a faster runner is a per-fork edit of this literal, not a variable.
    runs-on: ${{ matrix.os }}
    steps:
      - run: "true"
  msrv-floor:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
  install-smoke:
    runs-on: ubuntu-latest
    steps:
      - run: "true"
EOF
cp "$R8/.github/workflows/release-please.yml" "$R12/.github/workflows/release-please.yml"
cp "$R7/.github/workflows/claude-code-review.yml" "$R12/.github/workflows/claude-code-review.yml"
cp "$SCRIPT_DIR/actionlint.candidate.yml" "$R12/.github/actionlint.yaml"
OUT12="$(cd "$R12" && "$ACTIONLINT" 2>&1)"
CODE12=$?
if [ "$CODE12" -eq 0 ] && [ -z "$OUT12" ]; then
  pass "A12a recommended tree + candidate config -> exit 0 silent"
else
  fail "A12a expected exit 0 silent, got exit $CODE12: $OUT12"
fi
if ! grep -q '^self-hosted-runner:' "$R12/.github/actionlint.yaml" \
  && ! grep -q '^config-variables:' "$R12/.github/actionlint.yaml"; then
  pass "A12b candidate config carries neither F056 nor F057 key"
else
  fail "A12b candidate config unexpectedly carries a runner key"
fi
# shellcheck disable=SC2016 # $ and ${{ }} are actionlint/grep syntax under test, not expansion.
GUARD12="$(grep -rhn 'runs-on:' "$R12/.github/workflows" | grep -vE 'runs-on: (ubuntu-latest|macos-latest|\$\{\{ matrix\.os \}\})$' || true)"
if [ -z "$GUARD12" ]; then
  pass "A12c runner guard silent on recommended tree (comment on own line)"
else
  fail "A12c runner guard fired: $GUARD12"
fi
USED12="$(cd "$R12" && grep -l 'uses: actions/create-github-app-token@' .github/workflows/*.yml | sort)"
KEYED12="$(grep -E '^  \.github/workflows/[^ ]+:$' "$R12/.github/actionlint.yaml" | sed 's/^  //; s/:$//' | sort)"
if [ "$USED12" = "$KEYED12" ]; then
  pass "A12d F058 census equal: keys == files invoking the action"
else
  fail "A12d census mismatch used=[$USED12] keyed=[$KEYED12]"
fi
if grep -qF '# Escape hatch (R09)' "$R12/.github/workflows/ci.yml"; then
  pass "A12e escape-hatch comment present in recommended tree"
else
  fail "A12e escape-hatch comment missing"
fi

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
