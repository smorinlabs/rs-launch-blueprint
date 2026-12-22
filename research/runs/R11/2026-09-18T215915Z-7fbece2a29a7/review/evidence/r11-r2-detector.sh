#!/usr/bin/env bash
# R11 revision 2, check R2-D - the plan job's detector body, EXTRACTED FROM THE
# REVISION-2 FIXTURE rather than retyped, driven against synthetic changed-file
# lists. Three things are new against revision 1's r11-detector.sh (which is
# kept unchanged beside this file):
#   1. the fail-closed web output - every change that sets code sets web;
#   2. the same inputs run through REVISION 1's body, so the defect the Codex
#      leg exposed (a core or lockfile change skipping every web-only job) is
#      executed rather than described;
#   3. the fixture's REAL git diff line, unmodified, run inside a throwaway git
#      repository whose file names carry shell metacharacters and a newline, so
#      the Codex leg's "attacker-controlled filename" objection is tested.
# Revision 3 (audit F2, F3) adds the R3-D cases: Markdown inside a package is
# non-skippable under the current body, and the audited revision-2 body
# (ci.candidate.r2-audited.yml, byte-identical to what the audits read) is run
# on the same inputs so the fail-open entry it carried is executed, not described.
# Revision 4 (audit F2) adds R4-D1: Markdown under .github/ISSUE_TEMPLATE/ stays
# skippable, so the owned value's Markdown clause names both directory entries.
# Revision 5 (audit F1, F2) adds the R5-D cases, run in a real repository through
# the fixture's unmodified git diff line: a changed-path list larger than a pipe
# buffer (64 KB) and a rename out of src/ into docs/ both set code. The audited
# revision-4 body (ci.candidate.r4-audited.yml) is run on the same diffs, so the
# two fail-open classes it carried are executed, not described.
# Revision 6 (audit F2) adds the R6-D cases: workflows now holds the whole input
# of the workflow-file lint (workflow files, local actions under .github/actions/,
# actionlint's config), every output starts true, and R20's zizmor.yml sets no
# key because R20's checks run in the always-run hygiene job. The audited
# revision-5 body (ci.candidate.r5-audited.yml) is run on the same inputs.
# Revision 7 (audit F1) adds the R7-D cases, in a real repository through the
# fixture's unmodified git diff line: renaming an issue template that a
# CONTRIBUTING.md link names breaks the link, yet every output reads false, so
# revision 6's docs-gate condition (docs == 'true' || code == 'true', read from
# ci.candidate.r6-audited.yml's slot comment) would have skipped R82's link
# check. Revision 7 puts that check in hygiene, which reads no output
# (r11-r2-actionlint.sh R7-L1). The detector body itself is unchanged.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FIX2="$HERE/ci.candidate.r2.yml"
FIX1="$HERE/ci.candidate.yml"
FIX2A="$HERE/ci.candidate.r2-audited.yml"
FIX4A="$HERE/ci.candidate.r4-audited.yml"
GREP=/usr/bin/grep
PASS=0; FAIL=0; SKIP=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*"; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP %s\n' "$*"; }
finish() {
  printf '\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
  [ "$FAIL" -eq 0 ]
}

TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/r11-r2-detector.XXXXXX")"
trap 'rm -rf "$TMPROOT"' EXIT

# extract <fixture> <raw-out> - the body between the fixture's own markers
extract() {
  sed -n '/# R11-DETECTOR-BEGIN/,/# R11-DETECTOR-END/p' "$1" \
    | sed '1d;$d' | sed 's/^          //' > "$2"
}

# make_driver <raw> <driver> - replace the one git diff line by the test input
make_driver() {
  # shellcheck disable=SC2016  # the $ signs are sed regex anchors and a literal replacement, not shell expansions
  sed 's|^changed="\$(git diff .*)"$|changed="${CHANGED_INPUT}"|' "$1" > "$2.body"
  { printf 'set -euo pipefail\n'; cat "$2.body"; } > "$2"
  ! cmp -s "$1" "$2.body"
}

for f in "$FIX2" "$FIX1" "$FIX2A" "$FIX4A"; do
  if [ ! -f "$f" ]; then fail "R2-D0 fixture missing: $f"; finish; exit 1; fi
done

extract "$FIX2" "$TMPROOT/r2.raw"
extract "$FIX1" "$TMPROOT/r1.raw"
extract "$FIX2A" "$TMPROOT/r2a.raw"
extract "$FIX4A" "$TMPROOT/r4a.raw"
if [ -s "$TMPROOT/r2.raw" ] && [ -s "$TMPROOT/r1.raw" ]; then
  pass "R2-D0a detector bodies extracted: the current body (ci.candidate.r2.yml, revision 7) is $(wc -l < "$TMPROOT/r2.raw" | tr -d ' ') lines, revision 1 is $(wc -l < "$TMPROOT/r1.raw" | tr -d ' ') lines"
else
  fail "R2-D0a extraction between the markers produced nothing"; finish; exit 1
fi

if [ "$("$GREP" -c 'git diff --no-ext-diff --no-textconv --no-renames --name-only' "$TMPROOT/r2.raw")" -eq 1 ]; then
  pass "R2-D0b the revision-2 body contains exactly one git diff line, the one the driver replaces"
else
  fail "R2-D0b the revision-2 body does not contain exactly one git diff line"
fi

if make_driver "$TMPROOT/r2.raw" "$TMPROOT/r2.sh" && make_driver "$TMPROOT/r1.raw" "$TMPROOT/r1.sh"; then
  pass "R2-D0c the git-diff line was replaced by the driver input in both bodies; every other line is the fixture's"
else
  fail "R2-D0c the git-diff substitution did not apply"; finish; exit 1
fi

if ! command -v shellcheck >/dev/null 2>&1; then
  skip "R2-D0d shellcheck is not on PATH - the extracted body was not linted"
elif shellcheck --shell=bash --severity=warning "$TMPROOT/r2.sh" >"$TMPROOT/sc.out" 2>&1; then
  pass "R2-D0d the extracted revision-2 detector body is shellcheck-clean at severity=warning"
else
  fail "R2-D0d shellcheck reports on the extracted body: $(head -3 "$TMPROOT/sc.out" | tr '\n' ' ')"
fi

# outputs <driver> <event> <changed> -> prints "code web workflows docs"
outputs() {
  o="$TMPROOT/out.$$"; : > "$o"
  if ! GITHUB_OUTPUT="$o" EVENT_NAME="$2" BASE_SHA="0000000" CHANGED_INPUT="$3" \
      bash "$1" > "$TMPROOT/run.log" 2>&1; then
    printf 'EXIT-NONZERO'
    return
  fi
  for k in code web workflows docs; do
    printf '%s ' "$("$GREP" -E "^$k=" "$o" | cut -d= -f2)"
  done
}

# run_case <id> <driver> <event> <changed> <want> <what it shows>
run_case() {
  got="$(outputs "$2" "$3" "$4")"; got="${got% }"
  if [ "$got" = "$5" ]; then
    pass "$1 code/web/workflows/docs = $got - $6"
  else
    fail "$1 code/web/workflows/docs = '$got', expected '$5' - $6"
  fi
}

R2="$TMPROOT/r2.sh"; R1="$TMPROOT/r1.sh"

# --- revision 1's cases, re-run against revision 2 (web column changes) ----
run_case R2-D1 "$R2" push 'docs/guide.md' 'true true true true' \
  "a non-pull_request event is never skip-gated (push to main, merge_group)"
run_case R2-D2 "$R2" pull_request 'docs/guide.md
docs/adr/0001.md' 'false false false true' \
  "a docs-only pull request skips the whole compile tier and every web-only job"
run_case R2-D3 "$R2" pull_request 'README.md' 'true true false true' \
  "README.md is a packaging input (R49), so it sets code, and therefore web"
run_case R2-D4 "$R2" pull_request 'CHANGELOG.md' 'true true false true' \
  "CHANGELOG.md is in the same allow-list"
run_case R2-D5 "$R2" pull_request 'LICENSE-MIT' 'true true false false' \
  "LICENSE-MIT is in the same allow-list"
run_case R2-D6 "$R2" pull_request 'LICENSE-APACHE' 'true true false false' \
  "LICENSE-APACHE, the allow-list entry revision 1's suite had no case for (audit JF-3)"
run_case R2-D7 "$R2" pull_request 'crates/core/src/lib.rs' 'true true false false' \
  "a core change sets web, because crates/web depends on crates/core (R02) - revision 1 gave web=false here"
run_case R2-D8 "$R2" pull_request 'Cargo.lock' 'true true false false' \
  "a lockfile change sets web, because it can move axum or tokio - revision 1 gave web=false here"
run_case R2-D9 "$R2" pull_request 'crates/web/src/routes.rs
crates/web/tests/web_api.rs' 'true true false false' \
  "R69 revision 10's crates/web/** keys set web"
run_case R2-D10 "$R2" pull_request 'src/bin/serve.rs' 'true true false false' \
  "the serve binary's source sets web under either path R02 and revision 1 wrote for it, without naming it"
run_case R2-D11 "$R2" pull_request 'src/bin/rslbp-serve.rs' 'true true false false' \
  "the same for revision 1's spelling of the serve binary's path"
run_case R2-D12 "$R2" pull_request 'crates/web/README.md' 'true true false true' \
  "a member's README is package content (the member has no include list), so it sets code and therefore web - revision 2 gave code=false here (R3-D11)"
run_case R2-D13 "$R2" pull_request '.github/workflows/ci.yml' 'true true true false' \
  "a workflow edit sets workflows, code and web"
run_case R2-D14 "$R2" pull_request 'crates/cli/src/main.rs' 'true true false false' \
  "a CLI-crate change sets web too: the facade hosting the serve binary depends on crates/cli (R02), so there is no CLI-only skip"
run_case R2-D15 "$R2" pull_request '.cargo/config.toml
rust-toolchain.toml
clippy.toml
deny.toml
justfile
benches/b.rs
examples/e.rs' 'true true false false' \
  "compile configuration, the justfile R50's recipe lives in, and bench and example targets are not on the skip-list, so they fail closed"
run_case R2-D16 "$R2" pull_request '' 'false false false false' \
  "the degenerate empty diff skips every gated job"
run_case R2-D17 "$R2" pull_request '.vscode/settings.json' 'false false false false' \
  "editor furniture is skippable"
run_case R2-D18 "$R2" pull_request '.github/ISSUE_TEMPLATE/bug.yml' 'false false false false' \
  "an issue template is skippable and does not set workflows"

# --- the defect, executed against revision 1's body -----------------------
run_case R2-D19 "$R1" pull_request 'crates/core/src/lib.rs' 'true false false false' \
  "REVISION 1: a core change left web=false, so openapi-snap and install-smoke's web step would skip on the change most likely to alter the API schema"
run_case R2-D20 "$R1" pull_request 'Cargo.lock' 'true false false false' \
  "REVISION 1: a lockfile change (an axum bump) left web=false"
run_case R2-D21 "$R1" pull_request 'crates/cli/src/main.rs' 'true false false false' \
  "REVISION 1: a CLI-crate change left web=false although the serve binary's package depends on crates/cli"

# --- the fixture's REAL git diff line, in a real repository ----------------
if ! command -v git >/dev/null 2>&1; then
  skip "R2-D22 git is not on PATH - the real-diff injection case was not run"
  skip "R2-D23 git is not on PATH - the real-diff injection case was not run"
  skip "R2-D24 git is not on PATH - the real-diff injection case was not run"
else
  REPO="$TMPROOT/repo"; mkdir -p "$REPO/docs"
  (
    cd "$REPO"
    git init -q -b main .
    git config user.email r11@example.invalid; git config user.name r11
    git config commit.gpgsign false
    printf 'a\n' > docs/a.md
    git add -A; git commit -q -m base
  )
  BASE="$(git -C "$REPO" rev-parse HEAD)"
  # shellcheck disable=SC2016  # these are literal file names that carry shell syntax on purpose
  (
    cd "$REPO"
    printf 'x\n' > 'docs/$(touch PWNED-subst).md'
    printf 'x\n' > 'docs/`touch PWNED-backtick`.md'
    printf 'x\n' > 'docs/a;touch PWNED-semicolon.md'
    printf 'x\n' > $'docs/nl\nsrc-lib.rs'
    git add -A; git commit -q -m hostile
  )
  RB="$TMPROOT/real.sh"
  { printf 'set -euo pipefail\n'; cat "$TMPROOT/r2.raw"; } > "$RB"
  o="$TMPROOT/real.out"; : > "$o"
  set +e
  ( cd "$REPO" && GITHUB_OUTPUT="$o" EVENT_NAME=pull_request BASE_SHA="$BASE" bash "$RB" ) > "$TMPROOT/real.log" 2>&1
  rc=$?
  set -e
  if [ "$rc" -eq 0 ]; then
    pass "R2-D22 the unmodified detector body, with its real git diff line, exits 0 on a diff whose file names carry \$( ), backticks, a semicolon and a newline"
  else
    fail "R2-D22 the real-diff run exited $rc: $(head -2 "$TMPROOT/real.log" | tr '\n' ' ')"
  fi
  n_hostile="$(find "$REPO/docs" -name '*PWNED*' | wc -l | tr -d ' ')"
  # The hostile names themselves contain the string PWNED; a file the detector
  # CREATED by evaluating one would appear at the repository root, its cwd.
  if [ "$(find "$REPO" "$TMPROOT" -maxdepth 1 -name 'PWNED*' | wc -l | tr -d ' ')" -eq 0 ]; then
    pass "R2-D23 no PWNED-* file was created in the detector's working directory - the $n_hostile hostile names were read as data, never evaluated"
  else
    fail "R2-D23 a PWNED-* file exists at the repository root - a file name was evaluated as shell"
  fi
  got="$(for k in code web workflows docs; do printf '%s ' "$("$GREP" -E "^$k=" "$o" | cut -d= -f2)"; done)"
  got="${got% }"
  if [ "$got" = "true true false true" ]; then
    pass "R2-D24 code/web/workflows/docs = $got - git quotes the newline name as \"docs/nl\\nsrc-lib.rs\", which matches no skip pattern, so the hostile diff fails CLOSED rather than being read as docs-only"
  else
    fail "R2-D24 code/web/workflows/docs = '$got' on the hostile diff, expected 'true true false true'"
  fi
fi

# --- revision 3: Markdown inside a package is non-skippable (audit F3, F2) ---
if [ -s "$TMPROOT/r2a.raw" ] && make_driver "$TMPROOT/r2a.raw" "$TMPROOT/r2a.sh"; then
  pass "R3-D0 the audited revision-2 body extracted from ci.candidate.r2-audited.yml ($(wc -l < "$TMPROOT/r2a.raw" | tr -d ' ') lines) and its git-diff line replaced by the driver input"
else
  fail "R3-D0 the audited revision-2 body could not be extracted or driven"; finish; exit 1
fi
R2A="$TMPROOT/r2a.sh"
run_case R3-D1 "$R2" pull_request 'src/notes.md' 'true true false true' \
  "Markdown under src/, which R49's include allow-list packages as /src, sets code"
run_case R3-D2 "$R2" pull_request 'src/web/README.md' 'true true false true' \
  "R69 revision 9's src/web/** prose sets code and therefore web, so the consumed key is contained"
run_case R3-D3 "$R2" pull_request 'src/web/mod.rs' 'true true false false' \
  "R69 revision 9's src/web/** source sets web"
run_case R3-D4 "$R2" pull_request 'crates/core/README.md' 'true true false true' \
  "a member's README (the usual crates.io readme of a member R02 publishes) sets code"
run_case R3-D5 "$R2" pull_request 'crates/web/docs/notes.md' 'true true false true' \
  "Markdown at any depth inside a member directory sets code"
run_case R3-D6 "$R2" pull_request 'CONTRIBUTING.md' 'false false false true' \
  "root prose outside R49's allow-list stays skippable - the narrowing is bounded"
run_case R3-D7 "$R2" pull_request '.github/pull_request_template.md' 'true true false true' \
  "the cost of the narrowing: Markdown below the root outside docs/ now fails closed"
run_case R3-D8 "$R2A" pull_request 'src/notes.md' 'false false false true' \
  "REVISION 2 as audited: Markdown under src/ skipped every compile gate - the over-broad \\.md\$ entry failed open"
run_case R3-D9 "$R2A" pull_request 'crates/core/README.md' 'false false false true' \
  "REVISION 2 as audited: a member's README skipped every compile gate"
run_case R3-D10 "$R2A" pull_request 'src/web/README.md' 'false false false true' \
  "REVISION 2 as audited: R69 revision 9's src/web/** prose did not set web"
run_case R3-D11 "$R2A" pull_request 'crates/web/README.md' 'false true false true' \
  "REVISION 2 as audited: the web member's README set web but not code"

# --- revision 4: the Markdown clause names both skippable directories (audit F2) ---
run_case R4-D1 "$R2" pull_request '.github/ISSUE_TEMPLATE/bug_report.md' 'false false false true' \
  "Markdown under .github/ISSUE_TEMPLATE/ stays skippable through that directory entry, as Markdown under docs/ does (R2-D2) - the root-level Markdown entry is not the only one that matches Markdown"

# --- revision 5: fail closed on any list size and on renames (audit F1, F2) ---
if [ -s "$TMPROOT/r4a.raw" ]; then
  pass "R5-D0 the audited revision-4 body extracted from ci.candidate.r4-audited.yml ($(wc -l < "$TMPROOT/r4a.raw" | tr -d ' ') lines)"
else
  fail "R5-D0 the audited revision-4 body could not be extracted"; finish; exit 1
fi
NP5="$("$GREP" -cE '\| *grep ' "$TMPROOT/r2.raw" || true)"
NP4="$("$GREP" -cE '\| *grep ' "$TMPROOT/r4a.raw" || true)"
NI5="$("$GREP" -cE '^code=true; web=true;' "$TMPROOT/r2.raw" || true)"
if [ "$NP5" -eq 0 ] && [ "$NP4" -eq 5 ] && [ "$NI5" -eq 1 ]; then
  pass "R5-D1 the current body pipes nothing into grep (revision 4 had $NP4 such pipelines) and initialises code and web to true, so false needs proof"
else
  fail "R5-D1 pipelines into grep: current $NP5, revision 4 $NP4; code/web initialised true x$NI5 (expected 0, 5, 1)"
fi
if ! command -v git >/dev/null 2>&1; then
  for id in R5-D2 R5-D3 R5-D4 R5-D5 R5-D6 R5-D7 R5-D8; do skip "$id git is not on PATH - the real-repository case was not run"; done
else
  { printf 'set -euo pipefail\n'; cat "$TMPROOT/r4a.raw"; } > "$TMPROOT/real4.sh"
  REPO5="$TMPROOT/repo5"; mkdir -p "$REPO5"
  # The user's and the system's git configuration are excluded, so rename
  # detection is git's own default rather than whatever this host sets.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  (
    cd "$REPO5"
    git init -q -b main .
    git config user.email r11@example.invalid; git config user.name r11
    git config commit.gpgsign false
    mkdir -p src docs
    printf 'pub mod foo;\n' > src/lib.rs
    for i in $(seq 1 40); do printf 'pub fn f%d() {}\n' "$i"; done > src/foo.rs
    printf 'a\n' > docs/a.md
    git add -A; git commit -q -m base
    git checkout -q -b big-code
    for ((i = 0; i < 3000; i++)); do
      mkdir -p "crates/core/src/module_$i"
      printf 'x\n' > "crates/core/src/module_$i/some_fairly_long_file_name_here.rs"
    done
    git add -A; git commit -q -m big-code
    git checkout -q main; git checkout -q -b big-docs
    for ((i = 0; i < 3000; i++)); do
      mkdir -p "docs/module_$i"
      printf 'x\n' > "docs/module_$i/some_fairly_long_file_name_here.md"
    done
    git add -A; git commit -q -m big-docs
    git checkout -q main; git checkout -q -b rename
    git mv src/foo.rs docs/foo.rs
    git commit -q -m rename
  )
  B5="$(git -C "$REPO5" rev-parse main)"
  # real_run <body> <branch> -> prints "code web workflows docs", or EXIT-<rc>
  real_run() {
    git -C "$REPO5" checkout -q "$2"
    ro="$TMPROOT/real5.out"; : > "$ro"
    set +e
    ( cd "$REPO5" && GITHUB_OUTPUT="$ro" EVENT_NAME=pull_request BASE_SHA="$B5" bash "$1" ) > "$TMPROOT/real5.log" 2>&1
    rrc=$?
    set -e
    if [ "$rrc" -ne 0 ]; then printf 'EXIT-%s' "$rrc"; return; fi
    for k in code web workflows docs; do printf '%s ' "$("$GREP" -E "^$k=" "$ro" | cut -d= -f2)"; done
  }
  # real_case <id> <body> <branch> <want> <what it shows>
  real_case() {
    got="$(real_run "$2" "$3")"; got="${got% }"
    if [ "$got" = "$4" ]; then
      pass "$1 code/web/workflows/docs = $got - $5"
    else
      fail "$1 code/web/workflows/docs = '$got', expected '$4' - $5"
    fi
  }
  BIGC="$(git -C "$REPO5" diff --no-ext-diff --no-textconv --no-renames --name-only "$B5...big-code" | wc -c | tr -d ' ')"
  BIGD="$(git -C "$REPO5" diff --no-ext-diff --no-textconv --no-renames --name-only "$B5...big-docs" | wc -c | tr -d ' ')"
  if [ "$BIGC" -gt 65536 ] && [ "$BIGD" -gt 65536 ]; then
    real_case R5-D2 "$RB" big-code 'true true false false' \
      "the unmodified current body on 3000 changed crates/core paths ($BIGC bytes of path names, above a 64 KB pipe buffer) sets code and therefore web"
    real_case R5-D3 "$RB" big-docs 'false false false true' \
      "on 3000 changed docs/ paths ($BIGD bytes) the proof that every path is skippable still completes, so the large-list repair does not simply force code"
    real_case R5-D4 "$TMPROOT/real4.sh" big-code 'false false false false' \
      "REVISION 4 as audited: the same $BIGC-byte list skipped every compile gate (audit F1)"
    # The mechanism, observed on the same list: revision 4's code pipeline
    # (ci.candidate.r4-audited.yml line 75), retyped with its skip-list.
    # shellcheck disable=SC2016  # the $ signs are expanded by the inner bash, not here
    PS4R="$(cd "$REPO5" && git checkout -q big-code && B="$B5" bash -c 'set -uo pipefail; skip='"'"'^docs/|^\.vscode/|^\.github/ISSUE_TEMPLATE/|^[^/]+\.md$'"'"'; changed="$(git diff --no-ext-diff --no-textconv --name-only "$B...HEAD")"; printf "%s\n" "$changed" | grep -vE "$skip" | grep -q .; echo "${PIPESTATUS[*]}"')"
    if [ "$PS4R" = "141 141 0" ]; then
      pass "R5-D8 revision 4's code pipeline (its line 75, retyped) on that list reports PIPESTATUS $PS4R: grep -q exits 0 on its first match, printf and grep -v take SIGPIPE (141), and pipefail turns the pipeline's status into 141, so the if that set code=true was false"
    else
      fail "R5-D8 revision 4's pipeline on the big list reports PIPESTATUS '$PS4R', expected '141 141 0'"
    fi
  else
    fail "R5-D2 the big diffs are $BIGC and $BIGD bytes, not both above 65536"
    skip "R5-D3 not run: the big-docs diff is not above 64 KB"
    skip "R5-D4 not run: the big-code diff is not above 64 KB"
    skip "R5-D8 not run: the big-code diff is not above 64 KB"
  fi
  RN_DEF="$(git -C "$REPO5" diff --no-ext-diff --no-textconv --name-only "$B5...rename" | tr '\n' ' ')"
  RN_NR="$(git -C "$REPO5" diff --no-ext-diff --no-textconv --no-renames --name-only "$B5...rename" | tr '\n' ' ')"
  if [ "$RN_DEF" = "docs/foo.rs " ] && [ "$RN_NR" = "docs/foo.rs src/foo.rs " ]; then
    pass "R5-D5 git mv src/foo.rs docs/foo.rs: git's default diff lists only '${RN_DEF% }', and --no-renames lists '${RN_NR% }' - the source side of the rename"
  else
    fail "R5-D5 rename listing: default '${RN_DEF% }', --no-renames '${RN_NR% }' (expected 'docs/foo.rs' and 'docs/foo.rs src/foo.rs')"
  fi
  real_case R5-D6 "$RB" rename 'true true false true' \
    "the unmodified current body on a rename out of src/ into docs/, which leaves src/lib.rs naming a missing module, sets code"
  real_case R5-D7 "$TMPROOT/real4.sh" rename 'false false false true' \
    "REVISION 4 as audited: the same rename skipped every compile gate, because its diff line listed only the docs/ destination (audit F2)"
  git -C "$REPO5" checkout -q main
fi

# --- revision 6: workflows holds workflow-lint's whole input (audit F2) -----
FIX5A="$HERE/ci.candidate.r5-audited.yml"
if [ ! -f "$FIX5A" ]; then fail "R6-D0 ci.candidate.r5-audited.yml is missing"; finish; exit 1; fi
extract "$FIX5A" "$TMPROOT/r5a.raw"
NI6="$("$GREP" -cE '^code=true; web=true; workflows=true; docs=true$' "$TMPROOT/r2.raw" || true)"
NP6="$("$GREP" -cE '\| *grep ' "$TMPROOT/r2.raw" || true)"
if make_driver "$TMPROOT/r5a.raw" "$TMPROOT/r5a.sh" && [ "$NI6" -eq 1 ] && [ "$NP6" -eq 0 ]; then
  pass "R6-D0 the audited revision-5 body extracted from ci.candidate.r5-audited.yml ($(wc -l < "$TMPROOT/r5a.raw" | tr -d ' ') lines) and driven; the current body starts all four outputs true and still pipes nothing into grep"
else
  fail "R6-D0 revision-5 driver, or the current body's initial values x$NI6 (expected 1) and pipelines x$NP6 (expected 0)"; finish; exit 1
fi
R5A="$TMPROOT/r5a.sh"
run_case R6-D1 "$R2" pull_request '.github/actions/setup/action.yml' 'true true true false' \
  "a local action's metadata is workflow-lint's input (R6-L2 in r11-r2-actionlint.sh), so it sets workflows"
run_case R6-D2 "$R2" pull_request '.github/actionlint.yaml' 'true true true false' \
  "actionlint's config is workflow-lint's input (R6-L3), so it sets workflows"
run_case R6-D3 "$R2" pull_request '.github/actionlint.yml' 'true true true false' \
  "the config's other file name sets workflows too"
run_case R6-D4 "$R5A" pull_request '.github/actions/setup/action.yml' 'true true false false' \
  "REVISION 5 as audited: a local-action-only change gave workflows=false, so workflow-lint skipped and reported Success"
run_case R6-D5 "$R5A" pull_request '.github/actionlint.yaml' 'true true false false' \
  "REVISION 5 as audited: a config-only change gave workflows=false"
run_case R6-D6 "$R2" pull_request 'zizmor.yml' 'true true false false' \
  "R20's zizmor.yml sets no workflow key and needs none: R20's two checks are steps of hygiene, which has no needs edge and runs on every pull request; code is set only because a root file outside the skip-list fails closed"
run_case R6-D7 "$R5A" pull_request 'zizmor.yml' 'true true false false' \
  "REVISION 5 as audited gave the same workflows=false on a zizmor.yml-only change, and R20's pin checks sat in workflow-lint, so they skipped (audit F2); the outputs are unchanged, and the placement is what moved"
run_case R6-D8 "$R2" pull_request '.github/workflows/ci.yml
docs/guide.md' 'true true true true' \
  "a workflow change still sets workflows, and Markdown under docs/ still sets docs, after both became start-true"
run_case R6-D9 "$R2" pull_request '.vscode/settings.json' 'false false false false' \
  "every output still turns false on proof: a path no key's input contains clears all four"

# --- revision 7: R82's link check leaves the path gate (audit F1) -----------
FIX6A="$HERE/ci.candidate.r6-audited.yml"
if [ ! -f "$FIX6A" ]; then fail "R7-D0 ci.candidate.r6-audited.yml is missing"; finish; exit 1; fi
extract "$FIX6A" "$TMPROOT/r6a.raw"
# The docs-gate condition revision 6 wrote in its slot comment, read from its bytes.
G6="$("$GREP" -oE "if docs == 'true' \|\| code == 'true'$" "$FIX6A" || true)"
if cmp -s "$TMPROOT/r6a.raw" "$TMPROOT/r2.raw" && [ "$G6" = "if docs == 'true' || code == 'true'" ] \
   && ! "$GREP" -qF "docs == 'true'" "$FIX2"; then
  pass "R7-D0 the current detector body is byte-identical to revision 6's; revision 6's slot comment gated R82 on '${G6#if }', and no condition in the current fixture reads docs"
else
  fail "R7-D0 body identity, revision 6's docs-gate condition ('$G6') or a remaining docs read in the current fixture is not as expected"
fi
# gate6 <code> <docs> -> the value of revision 6's docs-gate condition
gate6() { if [ "$2" = true ] || [ "$1" = true ]; then printf true; else printf false; fi; }
if ! command -v git >/dev/null 2>&1; then
  for id in R7-D1 R7-D2 R7-D3; do skip "$id git is not on PATH - the real-repository case was not run"; done
else
  REPO7="$TMPROOT/repo7"; mkdir -p "$REPO7"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  (
    cd "$REPO7"
    git init -q -b main .
    git config user.email r11@example.invalid; git config user.name r11
    git config commit.gpgsign false
    mkdir -p .github/ISSUE_TEMPLATE src
    printf 'name: Bug report\ndescription: report a bug\nbody: []\n' > .github/ISSUE_TEMPLATE/bug_report.yml
    printf 'File bugs with [the template](.github/ISSUE_TEMPLATE/bug_report.yml).\n' > CONTRIBUTING.md
    printf 'pub fn f() {}\n' > src/lib.rs
    git add -A; git commit -q -m base
    git checkout -q -b rename-template
    git mv .github/ISSUE_TEMPLATE/bug_report.yml .github/ISSUE_TEMPLATE/bug.yml
    git commit -q -m rename-template
  )
  B7="$(git -C "$REPO7" rev-parse main)"
  { printf 'set -euo pipefail\n'; cat "$TMPROOT/r2.raw"; } > "$TMPROOT/real7.sh"
  git -C "$REPO7" checkout -q rename-template
  ro7="$TMPROOT/real7.out"; : > "$ro7"
  set +e
  ( cd "$REPO7" && GITHUB_OUTPUT="$ro7" EVENT_NAME=pull_request BASE_SHA="$B7" bash "$TMPROOT/real7.sh" ) > "$TMPROOT/real7.log" 2>&1
  rrc7=$?
  set -e
  got7="$(for k in code web workflows docs; do printf '%s ' "$("$GREP" -E "^$k=" "$ro7" | cut -d= -f2)"; done)"; got7="${got7% }"
  NL7="$(git -C "$REPO7" diff --no-ext-diff --no-textconv --no-renames --name-only "$B7...HEAD" | tr '\n' ' ')"
  if [ "$rrc7" -eq 0 ] && [ "$got7" = "false false false false" ] \
     && [ "$NL7" = ".github/ISSUE_TEMPLATE/bug.yml .github/ISSUE_TEMPLATE/bug_report.yml " ]; then
    pass "R7-D1 code/web/workflows/docs = $got7 - the unmodified current body on git mv .github/ISSUE_TEMPLATE/bug_report.yml .github/ISSUE_TEMPLATE/bug.yml (listed as '${NL7% }') clears every output, so no check this rename can break may sit behind a key"
  else
    fail "R7-D1 the template rename gave exit $rrc7, outputs '$got7', paths '${NL7% }' (expected 0, 'false false false false', both template paths)"
  fi
  # The link the rename breaks: every relative target CONTRIBUTING.md names.
  BROKEN=""
  while IFS= read -r t; do
    [ -e "$REPO7/$t" ] || BROKEN="$BROKEN $t"
  done < <("$GREP" -oE '\]\([^)#]+\)' "$REPO7/CONTRIBUTING.md" | sed 's/^](//; s/)$//')
  C7="$(printf '%s' "$got7" | cut -d' ' -f1)"; D7="$(printf '%s' "$got7" | cut -d' ' -f4)"
  if [ "$BROKEN" = " .github/ISSUE_TEMPLATE/bug_report.yml" ] && [ "$(gate6 "$C7" "$D7")" = false ]; then
    pass "R7-D2 REVISION 6 as audited: the rename leaves CONTRIBUTING.md linking to the missing${BROKEN}, and revision 6's docs-gate condition evaluates to $(gate6 "$C7" "$D7") on these outputs, so R82's link check would have skipped and reported Success on a broken link (audit F1)"
  else
    fail "R7-D2 broken relative targets '${BROKEN# }', revision 6's docs-gate condition '$(gate6 "$C7" "$D7")' (expected the old template path and false)"
  fi
  git -C "$REPO7" checkout -q main
  git -C "$REPO7" checkout -q -b vscode
  mkdir -p "$REPO7/.vscode"; printf '{}\n' > "$REPO7/.vscode/extensions.json"
  git -C "$REPO7" add -A; git -C "$REPO7" commit -q -m vscode
  : > "$ro7"
  set +e
  ( cd "$REPO7" && GITHUB_OUTPUT="$ro7" EVENT_NAME=pull_request BASE_SHA="$B7" bash "$TMPROOT/real7.sh" ) > "$TMPROOT/real7.log" 2>&1
  rrc7=$?
  set -e
  got7v="$(for k in code web workflows docs; do printf '%s ' "$("$GREP" -E "^$k=" "$ro7" | cut -d= -f2)"; done)"; got7v="${got7v% }"
  if [ "$rrc7" -eq 0 ] && [ "$got7v" = "false false false false" ]; then
    pass "R7-D3 code/web/workflows/docs = $got7v - a .vscode/extensions.json-only change clears every output too, the audit's second input class; R82's link check now runs on both because hygiene reads no output (R7-L1 in r11-r2-actionlint.sh)"
  else
    fail "R7-D3 the .vscode/extensions.json change gave exit $rrc7, outputs '$got7v' (expected 0, 'false false false false')"
  fi
fi

finish
