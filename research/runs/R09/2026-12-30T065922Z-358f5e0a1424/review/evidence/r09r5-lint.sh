#!/usr/bin/env bash
# R09 revision 5 evidence, script 1 of 3: what actionlint checks, and what it
# does not check, when `runs-on` is an expression over repository variables.
#
# Every fixture is written to a temporary directory that is deleted on exit.
# The only file read from the repository is actionlint.candidate.yml beside
# this script. No network. Exits nonzero if any check fails.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CANDIDATE="$HERE/actionlint.candidate.yml"

PASS=0
FAIL=0
pass() {
  PASS=$((PASS + 1))
  printf 'PASS: %s\n' "$1"
}
fail() {
  FAIL=$((FAIL + 1))
  printf 'FAIL: %s\n' "$1"
}
# Findings are printed under the check that produced them, cut to 200 columns:
# actionlint appends the full list of valid names to each message.
indent() { cut -c1-200 | sed 's/^/      /'; }

ACTIONLINT="$(command -v actionlint || true)"
if [ -z "$ACTIONLINT" ] || [ ! -f "$CANDIDATE" ]; then
  echo "FAIL: actionlint on PATH and actionlint.candidate.yml beside this script are both required"
  echo "SUMMARY: PASS=0 FAIL=1 SKIP=0"
  exit 1
fi
VERSION="$("$ACTIONLINT" --version 2>&1 | head -1)"
echo "INFO: actionlint $VERSION"

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/r09r5-lint.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# newroot NAME: print the path of an empty project root. actionlint treats a
# directory as a project, and loads .github/actionlint.yaml from it, only when
# it holds both .github/workflows and a .git entry.
newroot() {
  local r="$SCRATCH/$1"
  mkdir -p "$r/.github/workflows" "$r/.git"
  printf '%s' "$r"
}

# lint ROOT [ARG...]: run actionlint from ROOT. Sets OUT and CODE.
OUT=""
CODE=0
lint() {
  local root="$1"
  shift
  OUT="$(cd "$root" && "$ACTIONLINT" -no-color -oneline -shellcheck= -pyflakes= "$@" 2>&1)"
  CODE=$?
}

# expect_clean ID DESCRIPTION: the last lint exited 0 and printed nothing.
expect_clean() {
  if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
    pass "$1 $2 -> exit 0, no output"
  else
    fail "$1 $2: expected exit 0 and no output, got exit $CODE"
    printf '%s\n' "$OUT" | indent
  fi
}

# expect_reject ID DESCRIPTION COUNT NEEDLE...: the last lint exited 1 with
# exactly COUNT findings, and its output contains every NEEDLE.
expect_reject() {
  local id="$1" desc="$2" want="$3" n needle missing=""
  shift 3
  n="$(printf '%s\n' "$OUT" | grep -c . || true)"
  for needle in "$@"; do
    case "$OUT" in
      *"$needle"*) ;;
      *) missing="$missing [$needle]" ;;
    esac
  done
  if [ "$CODE" -eq 1 ] && [ "$n" -eq "$want" ] && [ -z "$missing" ]; then
    pass "$id $desc -> exit 1, $n finding(s)"
  else
    fail "$id $desc: expected exit 1 with $want finding(s); got exit $CODE, $n finding(s), missing:$missing"
  fi
  printf '%s\n' "$OUT" | indent
}

# one_job RUNS_ON: a minimal workflow whose only job has this runs-on value.
one_job() {
  printf 'name: fixture\non: pull_request\njobs:\n  job:\n    runs-on: %s\n    steps:\n      - run: "true"\n' "$1"
}

# The four runner names alone, without the other names the workflows read.
runner_only_config() {
  printf 'config-variables:\n  - RUNNER_UBUNTU\n  - RUNNER_MACOS\n  - RUNNER_PROTECTED_UBUNTU\n  - RUNNER_PROTECTED_MACOS\n'
}

# The six adopted forms: three ordinary, three protected.
adopted_workflow() {
  cat <<'EOF'
name: adopted
on: pull_request
jobs:
  plan:
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}
    steps:
      - run: "true"
  build:
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
  check:
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu, macos]
    runs-on: ${{ matrix.os == 'macos' && (vars.RUNNER_MACOS || 'macos-latest') || vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
  notify:
    runs-on: ${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-slim' }}
    steps:
      - run: "true"
  release:
    runs-on: ${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
  dist:
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu, macos]
    runs-on: ${{ matrix.os == 'macos' && (vars.RUNNER_PROTECTED_MACOS || 'macos-latest') || vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
EOF
}

# A workflow that reads a variable which is not a runner name.
other_variable_workflow() {
  cat <<'EOF'
name: other
on: pull_request
jobs:
  gate:
    if: ${{ vars.CI_PR_MODE != 'off' }}
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
EOF
}

# The client-id form of actions/create-github-app-token@v3.
app_token_workflow() {
  cat <<'EOF'
name: release
on: workflow_dispatch
jobs:
  token:
    runs-on: ${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}
    steps:
      - uses: actions/create-github-app-token@v3
        with:
          client-id: ${{ secrets.EXAMPLE_CLIENT_ID }}
          private-key: ${{ secrets.EXAMPLE_PRIVATE_KEY }}
EOF
}

MISSING_APP_ID='missing input "app-id" which is required by action "actions/create-github-app-token@v3"'
UNDEFINED_CLIENT_ID='input "client-id" is not defined in action "actions/create-github-app-token@v3"'

# --- L01-L02: the tool and the candidate configuration -----------------------

if [ "$VERSION" = "1.7.12" ]; then
  pass "L01 actionlint is 1.7.12, the version every result below was measured on"
else
  fail "L01 actionlint is $VERSION, not 1.7.12; the results below may not hold"
fi

NAMES="$(awk '/^config-variables:/{f=1;next} /^[^ #]/{f=0} f && /^[[:space:]]*-[[:space:]]/{n++} END{print n+0}' "$CANDIDATE")"
SELF_HOSTED="$(grep -c '^self-hosted-runner:' "$CANDIDATE" || true)"
if [ "$NAMES" -eq 10 ] && [ "$SELF_HOSTED" -eq 0 ]; then
  pass "L02 candidate config lists 10 variable names and has no self-hosted-runner key"
else
  fail "L02 candidate config: $NAMES variable names, $SELF_HOSTED self-hosted-runner keys (want 10 and 0)"
fi

# --- L03-L05: the adopted expressions lint clean -----------------------------

R="$(newroot adopted-candidate)"
adopted_workflow > "$R/.github/workflows/adopted.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
FORMS="$(grep -c 'runs-on: [$][{][{] ' "$R/.github/workflows/adopted.yml" || true)"
lint "$R"
if [ "$FORMS" -eq 6 ]; then
  expect_clean L03 "six adopted runs-on forms, candidate config"
else
  fail "L03 fixture holds $FORMS expression runs-on lines, want 6"
fi

R="$(newroot adopted-noconfig)"
adopted_workflow > "$R/.github/workflows/adopted.yml"
lint "$R"
expect_clean L04 "six adopted runs-on forms, no config file"

R="$(newroot adopted-runneronly)"
adopted_workflow > "$R/.github/workflows/adopted.yml"
runner_only_config > "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L05 "six adopted runs-on forms, list of the four runner names only"

# --- L06-L07: config-variables is one list for every workflow ----------------

R="$(newroot coupling-runneronly)"
adopted_workflow > "$R/.github/workflows/adopted.yml"
other_variable_workflow > "$R/.github/workflows/other.yml"
runner_only_config > "$R/.github/actionlint.yaml"
lint "$R"
expect_reject L06 "a workflow reading vars.CI_PR_MODE, list of the four runner names only" 1 \
  '.github/workflows/other.yml' 'undefined configuration variable "ci_pr_mode"'

R="$(newroot coupling-candidate)"
adopted_workflow > "$R/.github/workflows/adopted.yml"
other_variable_workflow > "$R/.github/workflows/other.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L07 "the same two workflows, candidate config"

# --- L08-L09: a misspelled variable NAME -------------------------------------

R="$(newroot name-typo-candidate)"
one_job "\${{ vars.RUNNER_UBUNTUU || 'ubuntu-latest' }}" > "$R/.github/workflows/ci.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_reject L08 "misspelled variable name RUNNER_UBUNTUU, candidate config" 1 \
  'undefined configuration variable "runner_ubuntuu"'

R="$(newroot name-typo-noconfig)"
one_job "\${{ vars.RUNNER_UBUNTUU || 'ubuntu-latest' }}" > "$R/.github/workflows/ci.yml"
lint "$R"
expect_clean L09 "misspelled variable name RUNNER_UBUNTUU, no config file (NOT caught)"

# --- L10-L13: what the candidate config does not catch -----------------------

R="$(newroot default-typo)"
one_job "\${{ vars.RUNNER_UBUNTU || 'ubuntu-lates' }}" > "$R/.github/workflows/ci.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L10 "misspelled default label 'ubuntu-lates' inside the expression (NOT caught)"

R="$(newroot literal-typo)"
one_job "ubuntu-lates" > "$R/.github/workflows/ci.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_reject L11 "control: the same misspelling written as a literal label" 1 \
  'label "ubuntu-lates" is unknown'

R="$(newroot value-position)"
one_job "\${{ 'no-such-runner-label' || 'ubuntu-latest' }}" > "$R/.github/workflows/ci.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L12 "an unknown label as a string where the variable would stand (NOT caught)"

R="$(newroot no-default)"
one_job "\${{ vars.RUNNER_UBUNTU }}" > "$R/.github/workflows/ci.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L13 "runner variable with no default label (NOT caught)"

# --- L14: an empty list bans every variable ----------------------------------

R="$(newroot empty-list)"
one_job "\${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}" > "$R/.github/workflows/ci.yml"
printf 'config-variables: []\n' > "$R/.github/actionlint.yaml"
lint "$R"
expect_reject L14 "adopted expression, config-variables: []" 1 \
  'no configuration variable is allowed since the variables list is empty'

# --- L15-L17: self-hosted-runner.labels acts on literal labels only ----------

R="$(newroot labels-block-expression)"
one_job "\${{ vars.RUNNER_UBUNTU || 'ubuntu-lates' }}" > "$R/.github/workflows/ci.yml"
{
  cat "$CANDIDATE"
  printf 'self-hosted-runner:\n  labels:\n    - example-runner-4cpu\n'
} > "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L15 "misspelled default label, candidate config plus a labels block (block changes nothing)"

R="$(newroot literal-custom-nolabels)"
one_job "example-runner-4cpu" > "$R/.github/workflows/ci.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_reject L16 "control: literal label example-runner-4cpu, candidate config" 1 \
  'label "example-runner-4cpu" is unknown'

R="$(newroot literal-custom-labels)"
one_job "example-runner-4cpu" > "$R/.github/workflows/ci.yml"
{
  cat "$CANDIDATE"
  printf 'self-hosted-runner:\n  labels:\n    - example-runner-4cpu\n'
} > "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L17 "control: the same literal label, candidate config plus a labels block"

# --- L18-L21: the create-github-app-token false positives --------------------

R="$(newroot apptoken-noconfig)"
app_token_workflow > "$R/.github/workflows/release.yml"
lint "$R"
expect_reject L18 "client-id form of create-github-app-token@v3 in release.yml, no config file" 2 \
  "$MISSING_APP_ID" "$UNDEFINED_CLIENT_ID"

R="$(newroot apptoken-candidate)"
app_token_workflow > "$R/.github/workflows/release.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_clean L19 "the same step in release.yml, candidate config"

R="$(newroot apptoken-otherfile)"
app_token_workflow > "$R/.github/workflows/unlisted.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R"
expect_reject L20 "the same step in a file the candidate config does not list" 2 \
  '.github/workflows/unlisted.yml' "$MISSING_APP_ID" "$UNDEFINED_CLIENT_ID"

R="$(newroot apptoken-dotslash)"
app_token_workflow > "$R/.github/workflows/release.yml"
cp "$CANDIDATE" "$R/.github/actionlint.yaml"
lint "$R" ./.github/workflows/release.yml
expect_reject L21 "release.yml passed as ./.github/workflows/release.yml, candidate config" 2 \
  "$MISSING_APP_ID" "$UNDEFINED_CLIENT_ID"

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
