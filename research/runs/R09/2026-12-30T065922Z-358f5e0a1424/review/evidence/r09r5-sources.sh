#!/usr/bin/env bash
# R09 revision 5 evidence, script 3 of 3: what the GitHub documentation
# snapshots beside this script say, and do not say, about repository
# variables in `runs-on`.
#
# Reads only review/evidence/SHA256SUMS and review/evidence/snapshots/.
# snapshots/PROVENANCE.md records where each file came from. No network.
# Exits nonzero if any check fails.
#
# The quoted documentation text holds backticks and ${{ }} that must reach
# grep unchanged, so single quotes are deliberate throughout:
# shellcheck disable=SC2016
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SNAP="$HERE/snapshots"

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

if command -v shasum >/dev/null; then
  sha256() { shasum -a 256 "$@"; }
else
  sha256() { sha256sum "$@"; }
fi

# has ID FILE TEXT DESCRIPTION: FILE contains the literal TEXT.
has() {
  if grep -q -F -- "$3" "$SNAP/$2"; then
    pass "$1 $4"
  else
    fail "$1 $4: text not found in $2"
  fi
}

# count_ci FILE WORD: lines of FILE that contain WORD, ignoring case.
count_ci() { grep -c -i -F -- "$2" "$SNAP/$1" || true; }

VARS_EXAMPLE=github-docs__data_reusables_actions_actions-vars-context-example-usage.md
CONTEXTS=github-docs__content_actions_reference_workflows-and-actions_contexts.md
EXPRESSIONS=github-docs__content_actions_reference_workflows-and-actions_expressions.md
VARS_REFERENCE=github-docs__content_actions_reference_workflows-and-actions_variables.md
VARS_HOWTO=github-docs__content_actions_how-tos_write-workflows_choose-what-workflows-do_use-variables.md
VARS_CONCEPT=github-docs__content_actions_concepts_workflows-and-actions_variables.md
SECURE_USE=github-docs__content_actions_reference_security_secure-use.md
SELF_HOSTED=github-docs__data_reusables_actions_self-hosted-runner-security.md
APPROVAL=github-docs__data_reusables_actions_workflow-run-approve-public-fork.md
FORK_SECRETS=github-docs__data_reusables_actions_forked-secrets.md
FORK_EVENTS=github-docs__data_reusables_developer-site_pull_request_forked_repos_link.md

# --- S01: the snapshots are the files that were fetched ----------------------

LISTED="$(grep -c '  snapshots/' "$HERE/SHA256SUMS" || true)"
ON_DISK="$(find "$SNAP" -type f | grep -c . || true)"
if [ "$LISTED" -eq "$ON_DISK" ] && [ "$LISTED" -gt 0 ] &&
  (cd "$HERE" && grep '  snapshots/' SHA256SUMS | sha256 -c - >/dev/null 2>&1); then
  pass "S01 all $ON_DISK files under snapshots/ match their SHA256SUMS entries"
else
  fail "S01 snapshots/ holds $ON_DISK files, SHA256SUMS lists $LISTED, or a hash differs"
fi

# --- S02-S06: an unset variable, and what the expression is given ------------

has S02 "$VARS_EXAMPLE" \
  'If a configuration variable has not been set, the return value of a context referencing the variable will be an empty string.' \
  "an unset configuration variable reads as an empty string"

has S03 "$VARS_EXAMPLE" 'runs-on: ${{ vars.RUNNER }}' \
  "GitHub's own example of the vars context sets runs-on from a variable"

has S04 "$CONTEXTS" '| `jobs.<job_id>.runs-on` | `github, needs, strategy, matrix, vars, inputs` | None |' \
  "the vars context is available in jobs.<job_id>.runs-on"

has S05 "$EXPRESSIONS" \
  'falsy values (`false`, `0`, `-0`, `""`, `'"''"'`, `null`) are coerced to `false`' \
  "an empty string is falsy in an expression"

OR_ROW="$(grep -c -F '| <code>\|\|</code> | Or |' "$SNAP/$EXPRESSIONS" || true)"
TERNARY="$(count_ci "$EXPRESSIONS" 'ternary')"
SHORT="$(count_ci "$EXPRESSIONS" 'short-circuit')"
if [ "$OR_ROW" -eq 1 ] && [ "$TERNARY" -eq 0 ] && [ "$SHORT" -eq 0 ]; then
  pass "S06 the expressions page lists || as 'Or' and says nothing more about the value it yields (no 'ternary', no 'short-circuit')"
else
  fail "S06 expressions page: Or rows $OR_ROW, 'ternary' lines $TERNARY, 'short-circuit' lines $SHORT (want 1, 0, 0)"
fi

# --- S07: which level wins when a name is set twice --------------------------

has S07 "$VARS_REFERENCE" \
  'if an organization-level variable has the same name as a repository-level variable, then the repository-level variable takes precedence' \
  "a repository-level variable overrides an organization-level variable of the same name"

# --- S08-S10: GitHub's position on self-hosted runners ------------------------

has S08 "$SELF_HOSTED" \
  'We recommend that you only use self-hosted runners with private repositories.' \
  "GitHub recommends self-hosted runners for private repositories only"

has S09 "$SECURE_USE" \
  'self-hosted runners should almost [never be used for public repositories]' \
  "the security page says self-hosted runners should almost never be used for public repositories"

A1="$(grep -c -F 'Anyone can fork a public repository, and then submit a pull request that proposes changes to the repository' "$SNAP/$APPROVAL" || true)"
A2="$(grep -c -F 'If you are using self-hosted runners, potentially malicious user-controlled workflow code will execute automatically if the user is allowed to bypass approval' "$SNAP/$APPROVAL" || true)"
if [ "$A1" -eq 1 ] && [ "$A2" -eq 1 ]; then
  pass "S10 a fork can propose workflow changes, and on self-hosted runners that code runs once approval is passed"
else
  fail "S10 approval text: fork sentence $A1, self-hosted warning $A2 (want 1 and 1)"
fi

# --- S11-S13: gap G1, variables in runs that come from a fork ----------------

F1="$(count_ci "$VARS_REFERENCE" 'fork')"
F2="$(count_ci "$VARS_HOWTO" 'fork')"
F3="$(count_ci "$VARS_CONCEPT" 'fork')"
F4="$(count_ci "$VARS_EXAMPLE" 'fork')"
F5="$(awk '/^## `vars` context/{f=1;next} f && /^## /{exit} f' "$SNAP/$CONTEXTS" | grep -c -i 'fork' || true)"
SECTION="$(awk '/^## `vars` context/{f=1;next} f && /^## /{exit} f' "$SNAP/$CONTEXTS" | grep -c . || true)"
if [ "$F1" -eq 0 ] && [ "$F2" -eq 0 ] && [ "$F3" -eq 0 ] && [ "$F4" -eq 0 ] && [ "$F5" -eq 0 ] && [ "$SECTION" -gt 0 ]; then
  pass "S11 the three variables pages, the vars example and the vars section of the contexts page ($SECTION lines) never mention forks"
else
  fail "S11 'fork' lines: reference $F1, how-to $F2, concept $F3, example $F4, vars section $F5 of $SECTION lines"
fi

V1="$(($(count_ci "$FORK_SECRETS" 'variable') + $(count_ci "$FORK_SECRETS" 'vars')))"
if grep -q -F 'secrets are not passed to the runner when a workflow is triggered from a forked repository' "$SNAP/$FORK_SECRETS" &&
  [ "$V1" -eq 0 ]; then
  pass "S12 the rule about runs from forks names secrets and does not mention variables"
else
  fail "S12 forked-secrets text missing, or it mentions variables ($V1 lines)"
fi

V2="$(($(count_ci "$FORK_EVENTS" 'configuration variable') + $(count_ci "$FORK_EVENTS" 'vars')))"
V3="$(($(count_ci "$APPROVAL" 'configuration variable') + $(count_ci "$APPROVAL" 'vars')))"
if [ "$V2" -eq 0 ] && [ "$V3" -eq 0 ]; then
  pass "S13 neither the fork section of the pull-request events page nor the approval text mentions configuration variables or the vars context"
else
  fail "S13 fork events page mentions them on $V2 lines, approval text on $V3 lines"
fi

echo "SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=0"
[ "$FAIL" -eq 0 ]
