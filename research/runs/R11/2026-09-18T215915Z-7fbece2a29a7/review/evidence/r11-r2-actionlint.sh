#!/usr/bin/env bash
# R11 revision 2, check R2-L - actionlint against the revision-2 fixture, the
# fail-open control NC2 re-run on it, and the Codex leg's own executed lint
# claims reproduced from the bytes of its pinned raw report and from the py and
# ts workflows at the programme's source pins. Every mutation is asserted to
# have changed the file BEFORE it is linted.
# Revision 4 (audit F1, F2) adds R4-L1, no condition that reads plan's outputs
# carries a status function, so the implicit success() skips every gate on a
# failed or skipped plan under either polarity; and R4-L2, revision 4 changed
# comment lines of the fixture only (ci.candidate.r3-audited.yml keeps revision
# 3's bytes).
# Revision 5 (audit F1, F2) keeps R4-L2 as a statement about revision 4's own
# bytes (ci.candidate.r4-audited.yml) and adds R5-L1: against those bytes,
# revision 5 changes the detector body and comments only.
# Revision 6 (audit F1, F2, O1) keeps R5-L1 as a statement about revision 5's
# own bytes (ci.candidate.r5-audited.yml) and adds R6-L1: outside the detector
# body, revision 6 changes comments, the workflow-lint step name and the two
# slot steps added to hygiene, and nothing else; and R6-L2, R6-L3: actionlint's
# verdict on unchanged workflow files moves when only a local action's metadata
# or only actionlint's own config changes, so both are workflow-lint's input.
# Revision 7 (audit F1, empirical audit EA6-1) keeps R6-L1 as a statement about
# revision 6's own bytes (ci.candidate.r6-audited.yml) and adds R7-L1: outside
# the detector body, revision 7 adds only R82's link-check step to hygiene (plus
# comments), the body is unchanged, and hygiene carries no needs: and no if:, so
# that step runs on every pull request whatever plan's outputs are. R2-L5 now
# asserts its occurrence counts as literals, and R7-L2 asserts revision 6's
# counts against its preserved bytes, the figure EA6-1 found stale.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUN="$(cd "$HERE/../.." && pwd)"
FIX2="$HERE/ci.candidate.r2.yml"
S="$HERE/snapshots/r2"
CODEX="$RUN/raw/codex-a788076a845c7ca779b0b78cdde89cd2acd7628a751139df221b744da2bb76bb.md"
GREP=/usr/bin/grep
PASS=0; FAIL=0; SKIP=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*"; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP %s\n' "$*"; }
finish() {
  printf '\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
  [ "$FAIL" -eq 0 ]
}

TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/r11-r2-actionlint.XXXXXX")"
trap 'rm -rf "$TMPROOT"' EXIT

AL="$(command -v actionlint || true)"
if [ -z "$AL" ]; then
  skip "R2-L0 actionlint is not on PATH - every assertion in this script is unrun"
  finish; exit 1
fi
V="$("$AL" -version | head -1)"
if [ "$V" = "1.7.12" ]; then pass "R2-L0 actionlint version is 1.7.12 at $AL"; else fail "R2-L0 actionlint is '$V', expected 1.7.12"; fi

# lint <file> <outfile> -> exit code
lint() { set +e; "$AL" -no-color -oneline "$1" > "$2" 2>&1; rc=$?; set -e; return 0; }

# --- L1-L5: the revision-2 fixture ----------------------------------------
lint "$FIX2" "$TMPROOT/fix2.out"
if [ "$rc" -eq 0 ] && [ ! -s "$TMPROOT/fix2.out" ]; then
  pass "R2-L1 actionlint exits 0 with zero diagnostics on ci.candidate.r2.yml ($(wc -l < "$FIX2" | tr -d ' ') lines)"
else
  fail "R2-L1 actionlint exits $rc on ci.candidate.r2.yml: $(head -3 "$TMPROOT/fix2.out" | tr '\n' ' ')"
fi
IDS="$(awk '/^jobs:/{j=1;next} j&&/^  [a-z-]+:$/{sub(":","",$1); printf "%s ", $1}' "$FIX2")"
if [ "$IDS" = "plan hygiene workflow-lint check msrv-floor install-smoke " ]; then
  pass "R2-L2 the fixture declares exactly six job ids, unchanged from revision 1: ${IDS% }"
else
  fail "R2-L2 the fixture's job ids are '${IDS% }'"
fi
NC="$(awk '/^  check:$/{b=1;next} b&&/^  [a-z-]+:$/{exit} b' "$FIX2" | "$GREP" -c "if: \${{ !cancelled() }}" || true)"
NCARGO="$(awk '/^  check:$/{b=1;next} b&&/^  [a-z-]+:$/{exit} b' "$FIX2" | "$GREP" -c 'run: cargo ' || true)"
if [ "$NC" -eq 7 ] && [ "$NCARGO" -eq 7 ]; then
  pass "R2-L3 each of check's $NCARGO cargo steps runs under if: \${{ !cancelled() }}, so a clippy failure no longer hides the test, build and doc results in the same run"
else
  fail "R2-L3 check carries $NC !cancelled() conditions for $NCARGO cargo steps, expected 7 and 7"
fi
NEG="$("$GREP" -c "outputs\..* != " "$FIX2" || true)"
PATHS="$("$GREP" -cE '^\s+paths(-ignore)?:' "$FIX2" || true)"
if [ "$NEG" -eq 0 ] && [ "$PATHS" -eq 0 ]; then
  pass "R2-L4 zero negated needs-output predicates and zero on.<event>.paths filters"
else
  fail "R2-L4 found $NEG negated predicate(s) and $PATHS paths filter(s)"
fi
sed "s/== 'true'/!= 'false'/g" "$FIX2" > "$TMPROOT/nc2.yml"
if cmp -s "$FIX2" "$TMPROOT/nc2.yml"; then
  fail "R2-L5 the NC2 mutation did not apply"
else
  lint "$TMPROOT/nc2.yml" "$TMPROOT/nc2.out"
  CH="$(diff "$FIX2" "$TMPROOT/nc2.yml" | "$GREP" -c '^>' || true)"
  LIVE="$(diff "$FIX2" "$TMPROOT/nc2.yml" | "$GREP" '^>' | "$GREP" -vc '^> *#' || true)"
  # Revision 7 (EA6-1): the counts are asserted as literals, not only printed.
  # counts <file> -> "occurrences lines live comment-lines doubled-lines"
  counts() {
    printf '%s %s %s %s %s' \
      "$("$GREP" -o "== 'true'" "$1" | wc -l | tr -d ' ')" \
      "$("$GREP" -c "== 'true'" "$1" || true)" \
      "$("$GREP" "== 'true'" "$1" | "$GREP" -vc '^ *#' || true)" \
      "$("$GREP" "== 'true'" "$1" | "$GREP" -c '^ *#' || true)" \
      "$("$GREP" "== 'true'.*== 'true'" "$1" | wc -l | tr -d ' ')"
  }
  CNT7="$(counts "$FIX2")"
  if [ "$rc" -eq 0 ] && [ ! -s "$TMPROOT/nc2.out" ] && [ "$CNT7" = "8 8 5 3 0" ] && [ "$CH" -eq 8 ] && [ "$LIVE" -eq 5 ]; then
    pass "R2-L5 NC2 re-run on the current fixture: every == 'true' gate rewritten to the negated != 'false' - eight occurrences on eight lines, five of them live job or step conditions and three slot comments, none carrying two ($CH lines changed, $LIVE of them live) - still lints with exit 0 and zero diagnostics - the positive-predicate rule must still travel in prose"
  elif [ "$rc" -ne 0 ] || [ -s "$TMPROOT/nc2.out" ]; then
    fail "R2-L5 actionlint now rejects the negated form (exit $rc) - the prose rule could move into lint"
  else
    fail "R2-L5 the fixture's == 'true' counts (occurrences lines live comments doubled) are '$CNT7' with $CH lines changed and $LIVE live, expected '8 8 5 3 0', 8 and 5 - the DECISION.md sentence that states them is stale"
  fi
fi

# --- L6: the cache arithmetic carries over from revision 1 ------------------
FIX1="$HERE/ci.candidate.yml"
# Comment lines are excluded (revision 3): the slot comments mention needs: but
# are not graph lines, and revision 3 rewords the ci-ok slot comment (audit F4).
sig() { "$GREP" -nE '^  [a-z-]+:$|runs-on:|needs:|os: \[|Swatinem/rust-cache' "$1" | cut -d: -f2- | "$GREP" -vE '^ *#'; }
if [ -f "$FIX1" ] && [ "$(sig "$FIX1")" = "$(sig "$FIX2")" ]; then
  pass "R2-L6 every job id, runs-on, needs edge, matrix os list and rust-cache step is identical between ci.candidate.yml and ci.candidate.r2.yml ($(sig "$FIX2" | wc -l | tr -d ' ') non-comment lines), so revision 1's cache arithmetic (r11-cache-budget.sh: 4 job-runner pairs, 3 cache-bearing ids on the busier runner) holds for revision 2 unchanged"
else
  fail "R2-L6 the job, runner, needs or cache lines differ between the two fixtures - revision 1's cache arithmetic must be recomputed"
fi

# --- R3-L1: the two comments audit F4 found (revision 3) --------------------
WD="$("$GREP" -c "share the stable job's cache key" "$FIX2" || true)"
CI="$("$GREP" -c 'ci-ok .*only if R12 aggregates' "$FIX2" || true)"
CIU="$("$GREP" -c 'needs: every job id above' "$FIX2" || true)"
if [ "$WD" -eq 0 ] && [ "$CI" -eq 1 ] && [ "$CIU" -eq 0 ]; then
  pass "R3-L1 the fixture no longer carries the withdrawn msrv-floor cache-key ground, and its ci-ok slot is conditional on R12 aggregating rather than a prescribed needs list"
else
  fail "R3-L1 withdrawn cache-key comment x$WD, conditional ci-ok slot x$CI, unconditional ci-ok needs list x$CIU (expected 0, 1, 0)"
fi

# --- R4-L1: no status function beside a plan-output condition (audit F1) ---
# The expressions page (r11-r2-sources.sh R4-S1) applies success() to every if:
# that carries no status function. If no condition reading plan's outputs
# carries one, a failed or skipped plan skips all of them, whatever polarity.
CONDS="$("$GREP" -vE '^ *#' "$FIX2" | "$GREP" -E '^ +if: .*needs\.plan\.outputs\.' || true)"
NCOND="$(printf '%s\n' "$CONDS" | "$GREP" -c . || true)"
NJOB="$(printf '%s\n' "$CONDS" | "$GREP" -cE '^    if: ' || true)"
NSTEP="$(printf '%s\n' "$CONDS" | "$GREP" -cE '^        if: ' || true)"
NSTAT="$(printf '%s\n' "$CONDS" | "$GREP" -cE 'success\(|always\(|cancelled\(|failure\(' || true)"
NSTATMUT="$("$GREP" -vE '^ *#' "$TMPROOT/nc2.yml" | "$GREP" -E '^ +if: .*needs\.plan\.outputs\.' | "$GREP" -cE 'success\(|always\(|cancelled\(|failure\(' || true)"
if [ "$NCOND" -eq 5 ] && [ "$NJOB" -eq 4 ] && [ "$NSTEP" -eq 1 ] && [ "$NSTAT" -eq 0 ] && [ "$NSTATMUT" -eq 0 ]; then
  pass "R4-L1 the fixture's $NCOND conditions that read plan's outputs ($NJOB job-level: workflow-lint, check, msrv-floor, install-smoke; $NSTEP step-level: install-smoke's web step) carry no status function, in the positive form and in the NC2-negated form alike - so the implicit success() skips every one of them when plan fails or is skipped, under either polarity"
else
  fail "R4-L1 conditions reading plan's outputs: $NCOND (job $NJOB, step $NSTEP), with a status function: $NSTAT, in the negated mutation: $NSTATMUT (expected 5, 4, 1, 0, 0)"
fi

# --- R4-L2: revision 4 changed comment lines only (audit F2) ----------------
# Since revision 5 this compares revision 3's bytes with revision 4's preserved
# bytes, so it still states what revision 4 changed.
FIX3A="$HERE/ci.candidate.r3-audited.yml"
FIX4A="$HERE/ci.candidate.r4-audited.yml"
if [ ! -f "$FIX3A" ] || [ ! -f "$FIX4A" ]; then
  fail "R4-L2 ci.candidate.r3-audited.yml or ci.candidate.r4-audited.yml is missing"
else
  CHG="$(diff "$FIX3A" "$FIX4A" | "$GREP" -E '^[<>] ' || true)"
  NCHG="$(printf '%s\n' "$CHG" | "$GREP" -c '^> ' || true)"
  NCODE="$(printf '%s\n' "$CHG" | "$GREP" -vcE '^[<>] *#' || true)"
  if [ "$NCHG" -gt 0 ] && [ "$NCODE" -eq 0 ] && [ "$(wc -l < "$FIX3A")" -eq "$(wc -l < "$FIX4A")" ]; then
    pass "R4-L2 against the revision-3 bytes (ci.candidate.r3-audited.yml), revision 4 (ci.candidate.r4-audited.yml) rewrites $NCHG lines, and every removed and added line is a comment, and the line count is unchanged ($(wc -l < "$FIX4A" | tr -d ' ')) - the graph, the detector logic and the conditions are revision 3's"
  else
    fail "R4-L2 revision 4 changes $NCHG lines against revision 3, $NCODE of them not comments"
  fi
fi

# --- R5-L1: revision 5 changed the detector body and comments only ----------
# Outside the R11-DETECTOR markers, with comment lines removed, revision 4's
# bytes and the current fixture must be identical; inside, the bodies differ.
outside() { sed '/# R11-DETECTOR-BEGIN/,/# R11-DETECTOR-END/d' "$1" | "$GREP" -vE '^ *#'; }
inside() { sed -n '/# R11-DETECTOR-BEGIN/,/# R11-DETECTOR-END/p' "$1"; }
FIX5A="$HERE/ci.candidate.r5-audited.yml"
if [ ! -f "$FIX4A" ] || [ ! -f "$FIX5A" ]; then
  fail "R5-L1 ci.candidate.r4-audited.yml or ci.candidate.r5-audited.yml is missing"
elif [ "$(outside "$FIX4A")" = "$(outside "$FIX5A")" ] && [ "$(inside "$FIX4A")" != "$(inside "$FIX5A")" ]; then
  pass "R5-L1 against revision 4's bytes (ci.candidate.r4-audited.yml, $(wc -l < "$FIX4A" | tr -d ' ') lines), revision 5 (ci.candidate.r5-audited.yml, $(wc -l < "$FIX5A" | tr -d ' ') lines) differs only inside the detector markers and in comment lines - every job, runner, needs edge, condition and step outside the plan job's detector body is revision 4's"
else
  fail "R5-L1 revision 5 differs from revision 4 outside the detector body, or the bodies are identical"
fi

# --- R6-L1: revision 6 outside the detector body (audit F1, F2) -------------
# The non-comment lines outside the detector markers that revision 6 removes
# and adds against revision 5's bytes must be exactly these. Since revision 7
# this compares revision 5's bytes with revision 6's preserved bytes.
FIX6A="$HERE/ci.candidate.r6-audited.yml"
if [ ! -f "$FIX5A" ] || [ ! -f "$FIX6A" ]; then
  fail "R6-L1 ci.candidate.r5-audited.yml or ci.candidate.r6-audited.yml is missing"
else
  outside "$FIX5A" > "$TMPROOT/o5"; outside "$FIX6A" > "$TMPROOT/o6"
  REM="$(diff "$TMPROOT/o5" "$TMPROOT/o6" | "$GREP" -E '^< ' | sed 's/^< *//' || true)"
  ADD="$(diff "$TMPROOT/o5" "$TMPROOT/o6" | "$GREP" -E '^> ' | sed 's/^> *//' || true)"
  WANT_REM='- name: Workflow-file lint slot (R29) and action-pin checks (R20)'
  WANT_ADD="$(printf '%s\n' '- name: Non-code formatting slot (R29)' 'run: echo "non-code formatting slot"' '- name: Action-pin checks slot (R20)' 'run: echo "action-pin checks slot"' '- name: Workflow-file lint slot')"
  if [ "$REM" = "$WANT_REM" ] && [ "$ADD" = "$WANT_ADD" ] && [ "$(inside "$FIX5A")" != "$(inside "$FIX6A")" ]; then
    pass "R6-L1 against revision 5's bytes (ci.candidate.r5-audited.yml), revision 6 (ci.candidate.r6-audited.yml, $(wc -l < "$FIX6A" | tr -d ' ') lines) changes the detector body and, outside it, only comments, the workflow-lint step name (R29 and R20 removed from it) and two slot steps added to hygiene (R29's non-code formatting, R20's pin checks) - no job, runner, needs edge or condition moves"
  else
    fail "R6-L1 revision 6's non-comment changes outside the detector differ from the expected set: removed [$(printf '%s' "$REM" | tr '\n' '|')] added [$(printf '%s' "$ADD" | tr '\n' '|')]"
  fi
fi

# --- R7-L1: revision 7 adds only R82's link-check step to hygiene (audit F1) --
# Against revision 6's bytes: the detector body is identical, and outside it the
# only non-comment change is the added step. hygiene carries no needs: and no
# if:, and neither does the step, so it runs whatever plan's outputs are.
if [ ! -f "$FIX6A" ]; then
  fail "R7-L1 ci.candidate.r6-audited.yml is missing"
else
  outside "$FIX6A" > "$TMPROOT/o6a"; outside "$FIX2" > "$TMPROOT/o7"
  REM7="$(diff "$TMPROOT/o6a" "$TMPROOT/o7" | "$GREP" -E '^< ' | sed 's/^< *//' || true)"
  ADD7="$(diff "$TMPROOT/o6a" "$TMPROOT/o7" | "$GREP" -E '^> ' | sed 's/^> *//' || true)"
  WANT_ADD7="$(printf '%s\n' '- name: Docs link-check slot (R82)' 'run: echo "docs link-check slot"')"
  HYG="$(awk '/^  hygiene:$/{b=1;next} b&&/^  [a-z-]+:$/{exit} b' "$FIX2" | "$GREP" -vE '^ *#')"
  HNEEDS="$(printf '%s\n' "$HYG" | "$GREP" -cE '^ +(needs|if):' || true)"
  HR82="$(printf '%s\n' "$HYG" | "$GREP" -cF -- '- name: Docs link-check slot (R82)' || true)"
  if [ -z "$REM7" ] && [ "$ADD7" = "$WANT_ADD7" ] && [ "$(inside "$FIX6A")" = "$(inside "$FIX2")" ] && [ "$HNEEDS" -eq 0 ] && [ "$HR82" -eq 1 ]; then
    pass "R7-L1 against revision 6's bytes (ci.candidate.r6-audited.yml), revision 7 ($(wc -l < "$FIX2" | tr -d ' ') lines) keeps the detector body byte-identical and, outside it, adds only R82's link-check step to hygiene (plus comments); hygiene and that step carry no needs: and no if:, so the step runs on every pull request whatever plan's outputs are - no job, runner, needs edge or condition moves"
  else
    fail "R7-L1 revision 7 against revision 6: removed [$(printf '%s' "$REM7" | tr '\n' '|')] added [$(printf '%s' "$ADD7" | tr '\n' '|')], needs/if lines in hygiene x$HNEEDS (expected 0), R82 step x$HR82 (expected 1)"
  fi
  CNT6="$(counts "$FIX6A")"
  if [ "$CNT6" = "10 9 5 4 1" ]; then
    pass "R7-L2 revision 6's preserved bytes carry ten occurrences of == 'true' on nine lines, five of them live job or step conditions and four slot comments, one of which carries two - the figure the empirical audit EA6-1 found stale in revision 6's prose; revision 7's F1 change removes that doubled comment line (R2-L5)"
  else
    fail "R7-L2 revision 6's == 'true' counts (occurrences lines live comments doubled) are '$CNT6', expected '10 9 5 4 1'"
  fi
fi

# --- R6-L2, R6-L3: what the workflow-file lint reads besides workflow files --
# One repository: a workflow on a custom runner label that calls a local
# action with one input. The workflow file is never edited below.
AR="$TMPROOT/alrepo"; mkdir -p "$AR/.github/workflows" "$AR/.github/actions/setup"
# actionlint finds its project, and so its config, from the repository root.
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$AR" init -q
cat > "$AR/.github/workflows/ci.yml" <<'YAML'
on: push
jobs:
  a:
    runs-on: my-label
    steps:
      - uses: ./.github/actions/setup
        with:
          foo: bar
YAML
cat > "$AR/.github/actions/setup/action.yml" <<'YAML'
name: setup
description: local composite action
inputs:
  foo:
    description: an input
runs:
  using: composite
  steps:
    - run: echo hi
      shell: bash
YAML
printf 'self-hosted-runner:\n  labels: [my-label]\n' > "$AR/.github/actionlint.yaml"
# lint_repo -> exit code of actionlint run from the repository root, in $rc
lint_repo() { set +e; (cd "$AR" && "$AL" -no-color -oneline) > "$TMPROOT/ar.out" 2>&1; rc=$?; set -e; }
lint_repo; RC0=$rc
sed 's/^  foo:$/  baz:/' "$AR/.github/actions/setup/action.yml" > "$TMPROOT/action.yml"
cp "$AR/.github/actions/setup/action.yml" "$TMPROOT/action.orig"
cp "$TMPROOT/action.yml" "$AR/.github/actions/setup/action.yml"
lint_repo; RC1=$rc
if [ "$RC0" -eq 0 ] && ! cmp -s "$TMPROOT/action.orig" "$TMPROOT/action.yml" && [ "$RC1" -eq 1 ] && "$GREP" -qF 'input "foo" is not defined in action "setup"' "$TMPROOT/ar.out"; then
  pass "R6-L2 actionlint exits 0 on the repository, then exits 1 on the unchanged workflow file when only .github/actions/setup/action.yml renames its input - a local action's metadata is workflow-lint's input"
else
  fail "R6-L2 baseline exit $RC0, after the action.yml edit exit $RC1: $(head -2 "$TMPROOT/ar.out" | tr '\n' ' ')"
fi
cp "$TMPROOT/action.orig" "$AR/.github/actions/setup/action.yml"
rm "$AR/.github/actionlint.yaml"
lint_repo; RC2=$rc
if [ "$RC2" -eq 1 ] && "$GREP" -qF 'label "my-label" is unknown' "$TMPROOT/ar.out"; then
  pass "R6-L3 with the action restored, removing only .github/actionlint.yaml makes actionlint exit 1 on the unchanged workflow file (label \"my-label\" is unknown) - the linter's config is workflow-lint's input"
else
  fail "R6-L3 after removing the config actionlint exits $RC2: $(head -2 "$TMPROOT/ar.out" | tr '\n' ' ')"
fi

# --- L10-L11: the Codex leg's two probes, extracted from its raw report ----
if [ ! -f "$CODEX" ]; then
  fail "R2-L10 the pinned Codex raw is missing"; finish; exit 1
fi
awk '
  /^\$ actionlint -no-color -stdin-filename \.github\/workflows\/ci\.yml - <<\x27YAML\x27$/ {n++; on=1; next}
  on && /^YAML$/ {on=0; next}
  on {print > (dir "/codex-probe-" n ".yml")}
' dir="$TMPROOT" "$CODEX"
if [ -s "$TMPROOT/codex-probe-1.yml" ] && [ -s "$TMPROOT/codex-probe-2.yml" ]; then
  lint "$TMPROOT/codex-probe-1.yml" "$TMPROOT/cp1.out"
  if [ "$rc" -eq 0 ] && [ ! -s "$TMPROOT/cp1.out" ]; then
    pass "R2-L10 the Codex leg's topology probe ($(wc -l < "$TMPROOT/codex-probe-1.yml" | tr -d ' ') lines, extracted from raw lines 508-569) lints with exit 0 and no diagnostics - its executed claim reproduces"
  else
    fail "R2-L10 the Codex topology probe exits $rc: $(head -2 "$TMPROOT/cp1.out" | tr '\n' ' ')"
  fi
  lint "$TMPROOT/codex-probe-2.yml" "$TMPROOT/cp2.out"
  if [ "$rc" -eq 1 ] && "$GREP" -qF "got unexpected character ' ' while lexing == operator" "$TMPROOT/cp2.out"; then
    pass "R2-L11 the Codex leg's negative control exits 1 with the expression error it recorded - its control reproduces"
  else
    fail "R2-L11 the Codex negative control exits $rc: $(head -2 "$TMPROOT/cp2.out" | tr '\n' ' ')"
  fi
else
  fail "R2-L10 could not extract both Codex probes from the raw report"
fi

# --- L12-L14: the py and ts precedents at their source pins ----------------
for pair in "py-ci.yml:R2-L12" "py-lint.yml:R2-L13" "ts-ci.yml:R2-L14"; do
  f="${pair%%:*}"; id="${pair##*:}"
  mkdir -p "$TMPROOT/$id/.github/workflows"
  cp "$S/$f" "$TMPROOT/$id/.github/workflows/$f"
  lint "$TMPROOT/$id/.github/workflows/$f" "$TMPROOT/$id.out"
  if [ "$rc" -eq 0 ] && [ ! -s "$TMPROOT/$id.out" ]; then
    pass "$id $f at its source pin lints with exit 0 and no diagnostics - the Codex leg's precedent-lint claim reproduces"
  else
    fail "$id $f exits $rc: $(head -2 "$TMPROOT/$id.out" | tr '\n' ' ')"
  fi
done

finish
