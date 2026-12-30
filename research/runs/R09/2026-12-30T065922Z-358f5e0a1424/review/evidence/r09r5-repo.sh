#!/usr/bin/env bash
# R09 revision 5 evidence, script 2 of 3: what this repository's workflows,
# lint configuration and label guard hold at three pinned commits.
#
#   BEFORE  the commit this run started from: fixed runner labels
#   PRHEAD  the head of pull request 73
#   AFTER   the merge of pull request 73 into main: labels from variables
#
# Each tree is read with `git archive` into a temporary directory that is
# deleted on exit; the working tree is never read. The last section reads the
# two run records under snapshots/, which snapshots/PROVENANCE.md describes.
# No network. Exits nonzero if any check fails.
set -uo pipefail

BEFORE=2e59ff783c54ddc343d1e5c56618030b468989c7
PRHEAD=03e0bdbe8a0ddbe1b4073c95408d8f61fa8ad245
AFTER=adfeef6a690934070b701285a270f5f18bc0b0a7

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
indent() { cut -c1-200 | sed 's/^/      /'; }

ACTIONLINT="$(command -v actionlint || true)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel 2>/dev/null || true)"
if [ -z "$ACTIONLINT" ] || [ -z "$ROOT" ] || [ ! -f "$CANDIDATE" ] || ! command -v python3 >/dev/null; then
  echo "FAIL: needs actionlint and python3 on PATH, a git checkout, and actionlint.candidate.yml beside this script"
  echo "SUMMARY: PASS=0 FAIL=1 SKIP=0"
  exit 1
fi
echo "INFO: actionlint $("$ACTIONLINT" --version 2>&1 | head -1)"

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/r09r5-repo.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# --- helpers -----------------------------------------------------------------

# lint DIR: run actionlint over the whole tree in DIR. Sets OUT and CODE.
# Its shellcheck and pyflakes passes are switched off, so the result depends
# on actionlint alone.
OUT=""
CODE=0
lint() {
  OUT="$(cd "$1" && "$ACTIONLINT" -no-color -oneline -shellcheck= -pyflakes= 2>&1)"
  CODE=$?
}

# guard DIR: run the label guard of the AFTER tree over DIR's workflows.
guard() {
  OUT="$(cd "$1" && python3 -B "$TREE_AFTER/scripts/check_runner_labels.py" .github/workflows 2>&1)"
  CODE=$?
}

workflows() { find "$1/.github/workflows" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) | sort; }

# runs_on DIR: one "file<TAB>value" line for every runs-on in DIR's workflows.
runs_on() {
  local f
  workflows "$1" | while IFS= read -r f; do
    awk -v name="$(basename "$f")" '
      /^[[:space:]]*runs-on:/ {
        sub(/^[[:space:]]*runs-on:[[:space:]]*/, "")
        sub(/[[:space:]]+#.*$/, "")
        sub(/[[:space:]]+$/, "")
        print name "\t" $0
      }' "$f"
  done
}

# var_names DIR: every NAME read as vars.NAME outside full-line comments.
var_names() {
  workflows "$1" | while IFS= read -r f; do
    grep -v '^[[:space:]]*#' "$f" | grep -o -E 'vars\.[A-Za-z_][A-Za-z0-9_]*' || true
  done | sed 's/^vars\.//' | sort -u
}

# config_names FILE: the entries of the top-level config-variables list.
config_names() {
  awk '/^config-variables:/{f=1;next} /^[^ #]/{f=0}
       f && /^[[:space:]]*-[[:space:]]/{sub(/^[[:space:]]*-[[:space:]]*/,""); print}' "$1" | sort -u
}

# path_keys FILE: the workflow paths that have an entry under paths:.
path_keys() {
  awk '/^paths:/{f=1;next} /^[^ #]/{f=0} f && /^  [^ ].*:$/{sub(/^  /,""); sub(/:$/,""); print}' "$1" | sort -u
}

# app_token_files DIR: workflows that invoke actions/create-github-app-token.
app_token_files() {
  workflows "$1" | while IFS= read -r f; do
    if grep -q 'uses: actions/create-github-app-token@' "$f"; then
      printf '.github/workflows/%s\n' "$(basename "$f")"
    fi
  done | sort -u
}

# undefined_names: the variable names the last lint reported as undefined.
undefined_names() {
  printf '%s\n' "$OUT" | sed -n -E 's/.*undefined configuration variable "([a-z0-9_]+)".*/\1/p' |
    tr '[:lower:]' '[:upper:]' | sort -u
}

runner_only_config() {
  printf 'config-variables:\n  - RUNNER_UBUNTU\n  - RUNNER_MACOS\n  - RUNNER_PROTECTED_UBUNTU\n  - RUNNER_PROTECTED_MACOS\n'
}

# replace_first FILE FROM TO: replace the first literal FROM in FILE with TO.
# Fails when FROM does not occur.
replace_first() {
  FROM="$2" TO="$3" awk '
    BEGIN { from = ENVIRON["FROM"]; to = ENVIRON["TO"] }
    !done && (i = index($0, from)) {
      $0 = substr($0, 1, i - 1) to substr($0, i + length(from)); done = 1
    }
    { print }
    END { exit done ? 0 : 1 }' "$1" > "$1.new" && mv "$1.new" "$1"
}

# copy_tree FROM NAME: a fresh copy of an extracted tree, for one mutation.
copy_tree() {
  cp -R "$1" "$SCRATCH/$2"
  printf '%s' "$SCRATCH/$2"
}

OTHER_NAMES='ANTHROPIC_FEDERATION_RULE_ID
ANTHROPIC_ORGANIZATION_ID
ANTHROPIC_SERVICE_ACCOUNT_ID
CI_PR_MODE
CI_PR_OS_MATRIX
CRATES_IO_TRUSTED_PUBLISHING'
RUNNER_NAMES='RUNNER_MACOS
RUNNER_PROTECTED_MACOS
RUNNER_PROTECTED_UBUNTU
RUNNER_UBUNTU'
ALL_NAMES="$(printf '%s\n%s\n' "$OTHER_NAMES" "$RUNNER_NAMES" | sort -u)"
TOKEN_FILES='.github/workflows/release-please.yml
.github/workflows/release.yml'

ORDINARY_SLIM="\${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}"
ORDINARY_LATEST="\${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}"
ORDINARY_MATRIX="\${{ matrix.os == 'macos' && (vars.RUNNER_MACOS || 'macos-latest') || vars.RUNNER_UBUNTU || 'ubuntu-latest' }}"
PROTECTED_SLIM="\${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-slim' }}"
PROTECTED_LATEST="\${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}"
PROTECTED_MATRIX="\${{ matrix.os == 'macos' && (vars.RUNNER_PROTECTED_MACOS || 'macos-latest') || vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}"

# --- G: the three commits ----------------------------------------------------

PARENTS="$(git -C "$ROOT" rev-parse "$AFTER^1" "$AFTER^2" 2>/dev/null | tr '\n' ' ')"
if [ "$PARENTS" = "$BEFORE $PRHEAD " ]; then
  pass "G01 AFTER is a merge commit whose parents are BEFORE and PRHEAD"
else
  fail "G01 parents of AFTER are '$PARENTS'"
fi

TREE_PR="$(git -C "$ROOT" rev-parse "$PRHEAD^{tree}" 2>/dev/null)"
TREE_MERGE="$(git -C "$ROOT" rev-parse "$AFTER^{tree}" 2>/dev/null)"
if [ -n "$TREE_PR" ] && [ "$TREE_PR" = "$TREE_MERGE" ]; then
  pass "G02 PRHEAD and AFTER have the same tree, so the merge changed no file of the pull request"
else
  fail "G02 trees differ: PRHEAD '$TREE_PR', AFTER '$TREE_MERGE'"
fi

TREE_BEFORE="$SCRATCH/before"
TREE_AFTER="$SCRATCH/after"
mkdir -p "$TREE_BEFORE/.git" "$TREE_AFTER/.git"
if git -C "$ROOT" archive "$BEFORE" .github tests/workflows_contract.rs | tar -x -C "$TREE_BEFORE" &&
  git -C "$ROOT" archive "$AFTER" .github scripts/check_runner_labels.py tests/workflows_contract.rs \
    tests/release_contract.rs docs/adr/0006-runner-labels-from-repository-variables.md | tar -x -C "$TREE_AFTER"; then
  pass "G03 both trees extracted with git archive"
else
  fail "G03 git archive failed; later checks have nothing to read"
fi

# --- B: the tree this run started from (fixed labels) ------------------------

N="$(workflows "$TREE_BEFORE" | grep -c . || true)"
if [ "$N" -eq 22 ]; then
  pass "B01 BEFORE has 22 workflow files"
else
  fail "B01 BEFORE has $N workflow files, want 22"
fi

CENSUS="$(runs_on "$TREE_BEFORE" | cut -f2 | sort | uniq -c | sed -E 's/^ +//')"
# shellcheck disable=SC2016
WANT='3 ${{ matrix.os }}
39 ubuntu-latest
9 ubuntu-slim'
if [ "$CENSUS" = "$WANT" ]; then
  pass "B02 all 51 runs-on values in BEFORE are ubuntu-latest, ubuntu-slim or the bare matrix value"
else
  fail "B02 runs-on census of BEFORE is not the expected three literal forms"
fi
printf '%s\n' "$CENSUS" | indent

N="$(workflows "$TREE_BEFORE" | xargs grep -c 'vars\.RUNNER_' | awk -F: '{s+=$NF} END{print s+0}')"
if [ "$N" -eq 0 ]; then
  pass "B03 no workflow in BEFORE mentions vars.RUNNER_"
else
  fail "B03 BEFORE mentions vars.RUNNER_ $N time(s)"
fi

NAMES="$(var_names "$TREE_BEFORE")"
INDEXED="$(workflows "$TREE_BEFORE" | xargs grep -c 'vars\[' | awk -F: '{s+=$NF} END{print s+0}')"
if [ "$NAMES" = "$OTHER_NAMES" ] && [ "$INDEXED" -eq 0 ]; then
  pass "B04 BEFORE reads exactly six variables, none of them a runner name, and none by index"
else
  fail "B04 variables read in BEFORE differ from the expected six (indexed reads: $INDEXED)"
fi
printf '%s\n' "$NAMES" | indent

CFG="$TREE_BEFORE/.github/actionlint.yaml"
K1="$(grep -c '^config-variables:' "$CFG" || true)"
K2="$(grep -c '^self-hosted-runner:' "$CFG" || true)"
if [ "$K1" -eq 0 ] && [ "$K2" -eq 0 ]; then
  pass "B05 BEFORE's actionlint.yaml has no config-variables key and no self-hosted-runner key"
else
  fail "B05 BEFORE's actionlint.yaml: config-variables keys $K1, self-hosted-runner keys $K2"
fi

if [ "$(app_token_files "$TREE_BEFORE")" = "$TOKEN_FILES" ] && [ "$(path_keys "$CFG")" = "$TOKEN_FILES" ]; then
  pass "B06 BEFORE: the two workflows that invoke create-github-app-token are exactly the two paths: entries"
else
  fail "B06 BEFORE: app-token workflows and paths: entries differ"
fi

TEST="$TREE_BEFORE/tests/workflows_contract.rs"
if grep -q 'fn runner_labels_follow_r09_hosted_literals()' "$TEST" &&
  grep -q '!text.contains("vars.RUNNER_")' "$TEST"; then
  pass "B07 BEFORE's contract test forbids vars.RUNNER_ in every workflow"
else
  fail "B07 BEFORE's contract test does not hold the expected vars.RUNNER_ ban"
fi

lint "$TREE_BEFORE"
if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
  pass "B08 actionlint over BEFORE with its own config -> exit 0, no output"
else
  fail "B08 actionlint over BEFORE with its own config -> exit $CODE"
  printf '%s\n' "$OUT" | indent
fi

T="$(copy_tree "$TREE_BEFORE" before-runner-only)"
{
  runner_only_config
  cat "$CFG"
} > "$T/.github/actionlint.yaml"
lint "$T"
if [ "$CODE" -eq 1 ] && [ "$(undefined_names)" = "$OTHER_NAMES" ]; then
  pass "B09 BEFORE plus a list of the four runner names only -> exit 1, the six other variables reported undefined"
else
  fail "B09 BEFORE plus a runner-only list -> exit $CODE, undefined names differ from the six"
fi
undefined_names | indent

T="$(copy_tree "$TREE_BEFORE" before-candidate)"
cp "$CANDIDATE" "$T/.github/actionlint.yaml"
lint "$T"
if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
  pass "B10 actionlint over BEFORE with the candidate config -> exit 0, no output"
else
  fail "B10 actionlint over BEFORE with the candidate config -> exit $CODE"
  printf '%s\n' "$OUT" | indent
fi

# --- A: the merged tree (labels from variables) ------------------------------

N="$(workflows "$TREE_AFTER" | grep -c . || true)"
if [ "$N" -eq 22 ]; then
  pass "A01 AFTER has 22 workflow files"
else
  fail "A01 AFTER has $N workflow files, want 22"
fi

ALL="$(runs_on "$TREE_AFTER")"
OTHER="$(printf '%s\n' "$ALL" | awk -F'\t' -v a="$ORDINARY_SLIM" -v b="$ORDINARY_LATEST" -v c="$ORDINARY_MATRIX" \
  -v d="$PROTECTED_SLIM" -v e="$PROTECTED_LATEST" -v g="$PROTECTED_MATRIX" \
  '$2 != a && $2 != b && $2 != c && $2 != d && $2 != e && $2 != g')"
if [ "$(printf '%s\n' "$ALL" | grep -c .)" -eq 51 ] && [ "$OTHER" = "difftree-pr-comment.yml	ubuntu-latest" ]; then
  pass "A02 50 of AFTER's 51 runs-on values are one of the six adopted expressions; the other is one literal ubuntu-latest in difftree-pr-comment.yml"
else
  fail "A02 runs-on values of AFTER outside the six adopted expressions are not the single expected literal"
  printf '%s\n' "$OTHER" | indent
fi
printf '%s\n' "$ALL" | cut -f2 | sort | uniq -c | sed -E 's/^ +//' | indent

CFG="$TREE_AFTER/.github/actionlint.yaml"
if [ "$(var_names "$TREE_AFTER")" = "$ALL_NAMES" ] && [ "$(config_names "$CFG")" = "$ALL_NAMES" ] &&
  [ "$(config_names "$CANDIDATE")" = "$ALL_NAMES" ]; then
  pass "A03 the ten variables AFTER's workflows read, AFTER's config-variables list and the candidate list are the same set"
else
  fail "A03 variables read, AFTER's list and the candidate list are not the same ten names"
fi
config_names "$CFG" | indent

K1="$(grep -c '^self-hosted-runner:' "$CFG" || true)"
K2="$(grep -c '^self-hosted-runner:' "$CANDIDATE" || true)"
if [ "$K1" -eq 0 ] && [ "$K2" -eq 0 ]; then
  pass "A04 neither AFTER's actionlint.yaml nor the candidate has a self-hosted-runner key"
else
  fail "A04 self-hosted-runner keys: AFTER $K1, candidate $K2"
fi

lint "$TREE_AFTER"
if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
  pass "A05 actionlint over AFTER with its own config -> exit 0, no output"
else
  fail "A05 actionlint over AFTER with its own config -> exit $CODE"
  printf '%s\n' "$OUT" | indent
fi

T="$(copy_tree "$TREE_AFTER" after-candidate)"
cp "$CANDIDATE" "$T/.github/actionlint.yaml"
lint "$T"
if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
  pass "A06 actionlint over AFTER with the candidate config -> exit 0, no output"
else
  fail "A06 actionlint over AFTER with the candidate config -> exit $CODE"
  printf '%s\n' "$OUT" | indent
fi

TOKEN_FORMS="$(printf '%s\n' "$ALL" | awk -F'\t' '$1 == "release-please.yml" || $1 == "release.yml"' | grep -v -c 'RUNNER_PROTECTED_' || true)"
if [ "$(app_token_files "$TREE_AFTER")" = "$TOKEN_FILES" ] && [ "$(path_keys "$CFG")" = "$TOKEN_FILES" ] &&
  [ "$(path_keys "$CANDIDATE")" = "$TOKEN_FILES" ] && [ "$TOKEN_FORMS" -eq 0 ]; then
  pass "A07 AFTER: the two app-token workflows are exactly the paths: entries of its config and of the candidate, and use protected forms only"
else
  fail "A07 AFTER: app-token census, paths: entries or protected forms differ (unprotected runs-on: $TOKEN_FORMS)"
fi

T="$(copy_tree "$TREE_AFTER" after-runner-only)"
{
  runner_only_config
  awk '/^paths:/{f=1} f' "$CFG"
} > "$T/.github/actionlint.yaml"
lint "$T"
if [ "$CODE" -eq 1 ] && [ "$(undefined_names)" = "$OTHER_NAMES" ]; then
  pass "A08 AFTER with a list of the four runner names only -> exit 1, the six other variables reported undefined"
else
  fail "A08 AFTER with a runner-only list -> exit $CODE, undefined names differ from the six"
fi

# A misspelled variable name, on the real tree.
T="$(copy_tree "$TREE_AFTER" after-name-typo)"
if replace_first "$T/.github/workflows/dependency-review.yml" 'vars.RUNNER_UBUNTU ||' 'vars.RUNNER_UBUNTUU ||'; then
  lint "$T"
  if [ "$CODE" -eq 1 ] && [ "$(undefined_names)" = "RUNNER_UBUNTUU" ]; then
    pass "A09 a misspelled variable name in one workflow, AFTER's config -> exit 1, RUNNER_UBUNTUU reported undefined"
  else
    fail "A09 misspelled variable name, AFTER's config -> exit $CODE"
  fi
  printf '%s\n' "$OUT" | indent
  cp "$TREE_BEFORE/.github/actionlint.yaml" "$T/.github/actionlint.yaml"
  lint "$T"
  if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
    pass "A10 the same misspelling with a config that has no config-variables list -> exit 0, no output (NOT caught)"
  else
    fail "A10 misspelled variable name without a list -> exit $CODE"
  fi
else
  fail "A09 could not plant the misspelled variable name"
  fail "A10 could not plant the misspelled variable name"
fi

# The label guard, and what it adds to actionlint.
guard "$TREE_AFTER"
if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
  pass "A11 scripts/check_runner_labels.py over AFTER -> exit 0, no output"
else
  fail "A11 scripts/check_runner_labels.py over AFTER -> exit $CODE"
  printf '%s\n' "$OUT" | indent
fi

T="$(copy_tree "$TREE_AFTER" after-default-typo)"
if replace_first "$T/.github/workflows/dependency-review.yml" "|| 'ubuntu-latest' }}" "|| 'ubuntu-lates' }}"; then
  lint "$T"
  LINT_CODE=$CODE
  LINT_OUT=$OUT
  guard "$T"
  if [ "$LINT_CODE" -eq 0 ] && [ -z "$LINT_OUT" ] && [ "$CODE" -eq 1 ] &&
    printf '%s' "$OUT" | grep -q 'dependency-review.yml:.*ubuntu-lates'; then
    pass "A12 a misspelled default label in one workflow: actionlint exit 0 (NOT caught), label guard exit 1"
  else
    fail "A12 misspelled default label: actionlint exit $LINT_CODE, label guard exit $CODE"
  fi
  printf '%s\n' "$OUT" | indent
else
  fail "A12 could not plant the misspelled default label"
fi

T="$(copy_tree "$TREE_AFTER" after-unprotected-secret)"
if replace_first "$T/.github/workflows/release.yml" 'vars.RUNNER_PROTECTED_UBUNTU ||' 'vars.RUNNER_UBUNTU ||'; then
  guard "$T"
  if [ "$CODE" -eq 1 ] && printf '%s' "$OUT" | grep -q 'release.yml:.*can receive a configured secret'; then
    pass "A13 an ordinary variable in release.yml, which names a configured secret: label guard exit 1"
  else
    fail "A13 ordinary variable in release.yml: label guard exit $CODE"
  fi
  printf '%s\n' "$OUT" | indent
else
  fail "A13 could not plant the ordinary variable in release.yml"
fi

# Which protected jobs the guard's secret rule reaches, read with the guard's
# own regular expressions.
CLASSES="$(python3 -B - "$TREE_AFTER" <<'EOF'
import pathlib
import sys

sys.path.insert(0, sys.argv[1] + "/scripts")
import check_runner_labels as guard

for path in sorted(pathlib.Path(sys.argv[1], ".github/workflows").glob("*.yml")):
    code = [l for l in path.read_text(encoding="utf-8").splitlines() if not l.lstrip().startswith("#")]
    secret = any(guard.CONFIGURED_SECRET.search(l) for l in code)
    runs_on = [l for l in code if guard.RUNS_ON.match(l)]
    protected = sum("RUNNER_PROTECTED_" in l for l in runs_on)
    print(path.name, "secret" if secret else "no-secret", len(runs_on), protected)
EOF
)"
SECRET_FILES="$(printf '%s\n' "$CLASSES" | awk '$2 == "secret"' | grep -c . || true)"
SECRET_UNPROTECTED="$(printf '%s\n' "$CLASSES" | awk '$2 == "secret" && $3 != $4' | grep -c . || true)"
BEYOND="$(printf '%s\n' "$CLASSES" | awk '$2 == "no-secret" && $4 > 0 {print $1 " " $4 " of " $3}')"
WANT_BEYOND='docs.yml 1 of 2
publish-container.yml 2 of 2'
if [ "$SECRET_FILES" -eq 9 ] && [ "$SECRET_UNPROTECTED" -eq 0 ] && [ "$BEYOND" = "$WANT_BEYOND" ]; then
  pass "A14 nine workflows name a configured secret and use protected forms only; two more hold protected jobs the guard's secret rule does not reach"
else
  fail "A14 secret workflows: $SECRET_FILES, of which not fully protected: $SECRET_UNPROTECTED; protected jobs beyond the secret rule differ"
fi
printf '%s\n' "$BEYOND" | indent

T="$(copy_tree "$TREE_AFTER" after-unprotected-publish)"
if replace_first "$T/.github/workflows/publish-container.yml" 'vars.RUNNER_PROTECTED_UBUNTU ||' 'vars.RUNNER_UBUNTU ||' &&
  replace_first "$T/.github/workflows/docs.yml" 'vars.RUNNER_PROTECTED_UBUNTU ||' 'vars.RUNNER_UBUNTU ||'; then
  guard "$T"
  if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
    pass "A15 an ordinary variable on a publishing job of publish-container.yml and of docs.yml: label guard exit 0 (NOT caught by the guard)"
  else
    fail "A15 ordinary variable on two publishing jobs: label guard exit $CODE"
    printf '%s\n' "$OUT" | indent
  fi
else
  fail "A15 could not plant the ordinary variables"
fi

# A workflow that does not exist in the repository: it publishes with an
# identity token and names no configured secret.
T="$SCRATCH/identity-token"
mkdir -p "$T/.github/workflows"
cat > "$T/.github/workflows/publish-identity-token.yml" <<'EOF'
name: publish-identity-token
on:
  push:
    tags: ["v*"]
permissions:
  contents: read
  id-token: write
jobs:
  publish:
    runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
    steps:
      - run: "true"
EOF
guard "$T"
if [ "$CODE" -eq 0 ] && [ -z "$OUT" ]; then
  pass "A16 a new workflow with id-token: write, no configured secret and an ordinary variable: label guard exit 0 (NOT caught by the guard)"
else
  fail "A16 identity-token workflow on an ordinary variable: label guard exit $CODE"
  printf '%s\n' "$OUT" | indent
fi

if grep -q 'fn runner_labels_come_from_repository_variables_r09()' "$TREE_AFTER/tests/workflows_contract.rs" &&
  ! grep -q 'runner_labels_follow_r09_hosted_literals' "$TREE_AFTER/tests/workflows_contract.rs" &&
  grep -q 'docs-deploy publishes the docs site, so it must use RUNNER_PROTECTED_\*' "$TREE_AFTER/tests/workflows_contract.rs" &&
  grep -q 'publish-container.yml publishes images, so it must use RUNNER_PROTECTED_\* (R09)' "$TREE_AFTER/tests/release_contract.rs"; then
  pass "A17 AFTER's Rust contract tests replace the vars.RUNNER_ ban and name docs-deploy and publish-container.yml as protected (text read, tests not run)"
else
  fail "A17 AFTER's Rust contract tests do not hold the expected protected-job assertions"
fi

ADR="$TREE_AFTER/docs/adr/0006-runner-labels-from-repository-variables.md"
if grep -q 'OVERRIDE (OV-22)' "$ADR" && grep -q 'This public template sets no variables' "$ADR" &&
  grep -q 'nothing in CI prevents that' "$ADR"; then
  pass "A18 AFTER's ADR 0006 records the change as OV-22, says the public template sets no variables, and says nothing in CI stops a protected variable being set"
else
  fail "A18 AFTER's ADR 0006 does not hold the three expected statements"
fi

# The guard's notion of a key leaves out the built-in GITHUB_TOKEN. Which
# ordinary jobs hold that token with a write scope, or may request an identity
# token? One "file<TAB>job<TAB>scope<TAB>class" line per write scope of a job.
write_scopes() {
  local f
  workflows "$1" | while IFS= read -r f; do
    awk -v name="$(basename "$f")" '
      function flush(  i) {
        for (i = 1; i <= n; i++) {
          print name "\t" job "\t" scope[i] "\t" (runner ~ /RUNNER_PROTECTED_/ ? "protected" : "ordinary")
        }
        n = 0; runner = ""
      }
      /^jobs:/ { injobs = 1; next }
      !injobs && /^  [a-z-]+:[[:space:]]*write/ { n++; scope[n] = $1; sub(/:$/, "", scope[n]); job = "(workflow)" }
      injobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { flush(); job = $1; sub(/:$/, "", job); next }
      injobs && /^    runs-on:/ { runner = $0 }
      injobs && /^      [a-z-]+:[[:space:]]*write/ { n++; scope[n] = $1; sub(/:$/, "", scope[n]) }
      END { flush() }' "$f"
  done
}
SCOPES="$(write_scopes "$TREE_AFTER")"
ORDINARY_WRITES="$(printf '%s\n' "$SCOPES" | awk -F'\t' '$4 == "ordinary" && $2 != "(workflow)" {print $1 " / " $2 " / " $3}')"
WANT_WRITES='canary.yml / report / issues
codeql.yml / analyze / security-events
dependency-review.yml / dependency-review / pull-requests
manual-pr-security-scan.yml / security-review / pull-requests'
WORKFLOW_LEVEL="$(printf '%s\n' "$SCOPES" | awk -F'\t' '$2 == "(workflow)" {print $1 " / " $3}' | tr '\n' ';')"
ID_TOKEN="$(printf '%s\n' "$SCOPES" | awk -F'\t' '$3 == "id-token" {print $1 " / " $2 " / " $4}' | tr '\n' ';')"
WANT_ID_TOKEN="claude-code-review.yml / claude-review / protected;claude.yml / claude / protected;docs.yml / docs-deploy / protected;publish.yml / publish-crates-io / protected;"
if [ "$ORDINARY_WRITES" = "$WANT_WRITES" ] && [ "$WORKFLOW_LEVEL" = "difftree-pr-comment.yml / pull-requests;" ] &&
  [ "$ID_TOKEN" = "$WANT_ID_TOKEN" ]; then
  pass "A19 four jobs on an ordinary variable hold a GITHUB_TOKEN with one write scope each; the only workflow-level write scope is in difftree-pr-comment.yml, whose label is fixed; id-token: write appears on four jobs, all protected"
else
  fail "A19 write scopes on ordinary jobs, workflow-level write scopes ($WORKFLOW_LEVEL) or id-token jobs ($ID_TOKEN) differ from the expected census"
fi
printf '%s\n' "$ORDINARY_WRITES" | indent

# Two more mistakes that actionlint cannot see (L09, L13): does the guard reject them?
T="$(copy_tree "$TREE_AFTER" after-no-default)"
T2="$(copy_tree "$TREE_AFTER" after-guard-name-typo)"
if replace_first "$T/.github/workflows/dependency-review.yml" "vars.RUNNER_UBUNTU || 'ubuntu-latest' }}" "vars.RUNNER_UBUNTU }}" &&
  replace_first "$T2/.github/workflows/dependency-review.yml" 'vars.RUNNER_UBUNTU ||' 'vars.RUNNER_UBUNTUU ||'; then
  guard "$T"
  NODEFAULT_CODE=$CODE
  NODEFAULT_OUT=$OUT
  guard "$T2"
  if [ "$NODEFAULT_CODE" -eq 1 ] && printf '%s' "$NODEFAULT_OUT" | grep -q 'dependency-review.yml:' &&
    [ "$CODE" -eq 1 ] && printf '%s' "$OUT" | grep -q 'dependency-review.yml:.*RUNNER_UBUNTUU'; then
    pass "A20 the label guard rejects an expression with no default (exit 1) and a misspelled variable name (exit 1)"
  else
    fail "A20 label guard: no default -> exit $NODEFAULT_CODE, misspelled variable name -> exit $CODE"
  fi
  printf '%s\n%s\n' "$NODEFAULT_OUT" "$OUT" | indent
else
  fail "A20 could not plant the two mistakes"
fi

# --- R: the runner labels GitHub gave the jobs at PRHEAD and at AFTER ---------

RECORDS="$(python3 -B - "$HERE/snapshots/runs-pr73-03e0bdbe.json" "$HERE/snapshots/runs-main-adfeef6a.json" <<'EOF'
import json
import sys

for tag, path in zip(("pr", "main"), sys.argv[1:]):
    with open(path, encoding="utf-8") as handle:
        doc = json.load(handle)
    pr = doc["pull_request"]
    print("\t".join(["state", tag, doc["head_sha"], str(pr["number"]), pr["state"], str(pr["merged"]).lower(),
                     pr["merge_commit_sha"] or "-", pr["merged_at"] or "-", doc["repository"]["visibility"],
                     str(doc["workflow_runs"])]))
    for job in doc["jobs"]:
        print("\t".join(["job", tag, job["workflow_path"].rsplit("/", 1)[-1], job["job"], job["event"],
                         job["head_branch"], job["conclusion"] or "-", ",".join(job["labels"]),
                         job["runner_group_name"] or "-"]))
EOF
)"
TAB="$(printf '\t')"

# jobs_of TAG: the job lines of one record.
jobs_of() { printf '%s\n' "$RECORDS" | awk -F'\t' -v tag="$1" '$1 == "job" && $2 == tag'; }
# label_census TAG: how many jobs of one record carry each label.
label_census() { jobs_of "$1" | cut -f8 | sort | uniq -c | sed -E 's/^ +//' | tr '\n' ';'; }

STATE="$(printf '%s\n' "$RECORDS" | awk -F'\t' '$1 == "state" && $2 == "pr"')"
ODD="$(jobs_of pr | awk -F'\t' '$5 != "pull_request" || $6 != "ci/runner-variables" || $7 != "success" || $9 != "GitHub Actions"' | grep -c . || true)"
if [ "$STATE" = "state${TAB}pr${TAB}${PRHEAD}${TAB}73${TAB}open${TAB}false${TAB}-${TAB}-${TAB}public${TAB}8" ] &&
  [ "$(jobs_of pr | grep -c .)" -eq 18 ] && [ "$ODD" -eq 0 ] &&
  [ "$(label_census pr)" = "1 macos-latest;13 ubuntu-latest;4 ubuntu-slim;" ]; then
  pass "R01 record at PRHEAD (public repository, pull request 73 still open): 18 jobs of 8 pull_request runs, all successful, all in runner group 'GitHub Actions'"
else
  fail "R01 record at PRHEAD differs: state '$STATE', $ODD unexpected job(s), labels $(label_census pr)"
fi
label_census pr | tr ';' '\n' | indent

STATE="$(printf '%s\n' "$RECORDS" | awk -F'\t' '$1 == "state" && $2 == "main"')"
ODD="$(jobs_of main | awk -F'\t' '$5 != "push" || $6 != "main" ||
  !(($7 == "success" && $9 == "GitHub Actions") || ($7 == "skipped" && $9 == "-"))' | grep -c . || true)"
RAN="$(jobs_of main | awk -F'\t' '$7 == "success"' | grep -c . || true)"
if [ "$STATE" = "state${TAB}main${TAB}${AFTER}${TAB}73${TAB}closed${TAB}true${TAB}${AFTER}${TAB}2026-12-30T07:22:32Z${TAB}public${TAB}8" ] &&
  [ "$(jobs_of main | grep -c .)" -eq 21 ] && [ "$ODD" -eq 0 ] && [ "$RAN" -eq 19 ] &&
  [ "$(label_census main)" = "1 macos-latest;16 ubuntu-latest;4 ubuntu-slim;" ]; then
  pass "R02 record at AFTER (pull request 73 merged as AFTER at 2026-12-30T07:22:32Z): 21 jobs of 8 push runs on main; 19 ran, all successful and in runner group 'GitHub Actions'; 2 were skipped"
else
  fail "R02 record at AFTER differs: state '$STATE', $ODD unexpected job(s), $RAN ran, labels $(label_census main)"
fi
label_census main | tr ';' '\n' | indent

# Every label a job was given is a default written in that job's workflow.
BAD=""
while IFS="$TAB" read -r kind tag file job _ _ _ label _; do
  [ "$kind" = "job" ] || continue
  if ! printf '%s\n' "$ALL" | awk -F'\t' -v f="$file" -v l="$label" \
    '$1 == f && ($2 == l || index($2, "\047" l "\047")) {ok = 1} END {exit ok ? 0 : 1}'; then
    BAD="$BAD $tag:$file:$job"
  fi
done <<EOF
$RECORDS
EOF
if [ -z "$BAD" ] && [ "$(printf '%s\n' "$RECORDS" | grep -c '^job')" -eq 39 ]; then
  pass "R03 each of the 39 recorded jobs was given a label that its workflow at AFTER writes as a default"
else
  fail "R03 jobs given a label that is not a default of their workflow:$BAD"
fi

# Jobs behind a protected variable: every job of a workflow whose runs-on
# values are all protected forms, plus docs-deploy.
ALL_PROTECTED="$(printf '%s\n' "$CLASSES" | awk '$4 > 0 && $3 == $4 {print $1}' | tr '\n' ' ')"
ANY_PROTECTED="$(printf '%s\n' "$CLASSES" | awk '$4 > 0 {print $1}' | tr '\n' ' ')"
PROTECTED_RAN="$(jobs_of main | awk -F'\t' -v files="$ALL_PROTECTED" '
  BEGIN { n = split(files, a, " "); for (i = 1; i <= n; i++) want[a[i]] = 1 }
  $7 == "success" && (($3 in want) || ($3 == "docs.yml" && $4 == "docs-deploy")) { print $3 " / " $4 " -> " $8 " in " $9 }')"
WANT_RAN='docs.yml / docs-deploy -> ubuntu-latest in GitHub Actions
release-please.yml / credential-preflight -> ubuntu-latest in GitHub Actions
update-contributors.yml / credential-preflight -> ubuntu-latest in GitHub Actions'
PROTECTED_AT_PR="$(jobs_of pr | awk -F'\t' -v files="$ANY_PROTECTED" '
  BEGIN { n = split(files, a, " "); for (i = 1; i <= n; i++) want[a[i]] = 1 }
  ($3 in want)' | grep -c . || true)"
if [ "$PROTECTED_RAN" = "$WANT_RAN" ] && [ "$PROTECTED_AT_PR" -eq 0 ]; then
  pass "R04 three jobs behind a protected variable ran at AFTER, each on ubuntu-latest in runner group 'GitHub Actions'; none ran at PRHEAD"
else
  fail "R04 protected jobs that ran at AFTER differ from the expected three, or $PROTECTED_AT_PR ran at PRHEAD"
fi
printf '%s\n' "$PROTECTED_RAN" | indent

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
