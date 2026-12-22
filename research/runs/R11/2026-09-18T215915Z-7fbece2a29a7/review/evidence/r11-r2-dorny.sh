#!/usr/bin/env bash
# R11 revision 2, check R2-P - the ranked runner-up, dorny/paths-filter, run
# for the first time rather than compared on documented behaviour alone.
#   P0-P3   the harness mirrors the pinned action's own matching code, and the
#           picomatch it loads is the version that commit's lockfile pins;
#   P10-P21 the Codex leg's filter block, extracted verbatim from the pinned raw
#           report, evaluated on the template's real layout (R02's workspace);
#   P30-P32 this decision's fail-closed rule translated into a dorny filter and
#           compared, case by case, with the bash detector in the fixture;
#   R3-P1   revision 3 (audit F3): the revision-2 translation, which skipped
#           Markdown at any depth, disagrees with the current bash body, so the
#           comparison sees the narrowing.
# Revision 6 (audit F2) widens the translation's workflows filter to the bash
# key's new input (local actions, actionlint's config) and adds two cases for
# it, so P30 compares 26 cases.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUN="$(cd "$HERE/../.." && pwd)"
SNAP="$HERE/snapshots/r2"
PM="$HERE/vendor/picomatch-2.3.1"
HARNESS="$HERE/r11-r2-dorny-harness.js"
CODEX="$RUN/raw/codex-a788076a845c7ca779b0b78cdde89cd2acd7628a751139df221b744da2bb76bb.md"
FIX2="$HERE/ci.candidate.r2.yml"
GREP=/usr/bin/grep
PASS=0; FAIL=0; SKIP=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*"; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP %s\n' "$*"; }
finish() {
  printf '\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
  [ "$FAIL" -eq 0 ]
}

TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/r11-r2-dorny.XXXXXX")"
trap 'rm -rf "$TMPROOT"' EXIT

if ! command -v node >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
  skip "R2-P node or jq is not on PATH - the runner-up was not executed"
  finish; exit 0
fi
printf 'INFO node %s; jq %s\n' "$(node --version)" "$(jq --version)"

# --- P0-P3: the harness is the pinned action's logic on the pinned matcher --
FT="$SNAP/dorny-paths-filter-filter.ts"
p0=0
for line in \
  'const MatchOptions = {' \
  '  dot: true' \
  '    picomatch(pattern, MatchOptions, true)' \
  '  const excludes = matchers.filter(matcher => matcher.state.negated)' \
  '    isExclude: excludes.length > 0 ? str => excludes.some(matcher => !matcher(str)) : undefined' \
  '          if (rule.isExclude?.(file.filename)) {' \
  '          if (!isIncluded && rule.isInclude?.(file.filename)) {' \
  '      return [createRuleItem(item)]'; do
  if ! "$GREP" -qxF -- "$line" "$FT"; then p0=1; printf 'INFO missing from filter.ts: %s\n' "$line"; fi
done
if [ "$p0" -eq 0 ]; then
  pass "R2-P0 the committed src/filter.ts snapshot at ceb8a2b8 contains, as whole lines, all eight statements the harness mirrors (dot:true, the negation split, the exclude-is-final loop, one rule item per list entry)"
else
  fail "R2-P0 src/filter.ts does not contain every statement the harness mirrors"
fi
LOCKV="$(jq -r '.value.version' "$SNAP/dorny-paths-filter-lock-picomatch.json")"
VENDV="$(jq -r '.version' "$PM/package.json")"
if [ "$LOCKV" = "2.3.1" ] && [ "$VENDV" = "2.3.1" ]; then
  pass "R2-P1 the action's package-lock.json pins picomatch $LOCKV and the vendored copy's package.json reads $VENDV"
else
  fail "R2-P1 picomatch versions disagree: lockfile $LOCKV, vendored $VENDV"
fi
if [ -f "$CODEX" ]; then
  pass "R2-P2 the pinned Codex raw report is present"
else
  fail "R2-P2 the pinned Codex raw report is missing at $CODEX"; finish; exit 1
fi
if "$GREP" -qF "predicate-quantifier: some-with-excludes" "$CODEX"; then
  pass "R2-P3 the Codex probe selects predicate-quantifier some-with-excludes, the branch the harness mirrors"
else
  fail "R2-P3 the Codex probe does not select some-with-excludes"
fi

# --- the shared case list --------------------------------------------------
cat > "$TMPROOT/cases.json" <<'JSON'
[
  {"id": "docs-only",        "files": ["docs/guide.md", "docs/adr/0001.md"]},
  {"id": "readme",           "files": ["README.md"]},
  {"id": "contributing",     "files": ["CONTRIBUTING.md"]},
  {"id": "changelog",        "files": ["CHANGELOG.md"]},
  {"id": "license-apache",   "files": ["LICENSE-APACHE"]},
  {"id": "core",             "files": ["crates/core/src/lib.rs"]},
  {"id": "cli-crate",        "files": ["crates/cli/src/main.rs"]},
  {"id": "web-crate",        "files": ["crates/web/src/routes.rs"]},
  {"id": "web-tests",        "files": ["crates/web/tests/web_api.rs"]},
  {"id": "web-readme",       "files": ["crates/web/README.md"]},
  {"id": "facade-lib",       "files": ["src/lib.rs"]},
  {"id": "facade-web-dir",   "files": ["src/web/mod.rs"]},
  {"id": "lockfile",         "files": ["Cargo.lock"]},
  {"id": "workflow",         "files": [".github/workflows/ci.yml"]},
  {"id": "justfile",         "files": ["justfile"]},
  {"id": "cargo-config",     "files": [".cargo/config.toml"]},
  {"id": "lint-config",      "files": ["clippy.toml", "deny.toml"]},
  {"id": "bench-example",    "files": ["benches/b.rs", "examples/e.rs"]},
  {"id": "vscode",           "files": [".vscode/settings.json"]},
  {"id": "issue-template",   "files": [".github/ISSUE_TEMPLATE/bug.yml"]},
  {"id": "src-md",           "files": ["src/notes.md"]},
  {"id": "facade-web-readme","files": ["src/web/README.md"]},
  {"id": "member-readme",    "files": ["crates/core/README.md"]},
  {"id": "pr-template",      "files": [".github/pull_request_template.md"]},
  {"id": "local-action",     "files": [".github/actions/setup/action.yml"]},
  {"id": "actionlint-config","files": [".github/actionlint.yaml"]}
]
JSON

# --- P10-P21: the Codex leg's filter, extracted verbatim -------------------
awk '
  /^          filters: \|$/ {on=1; next}
  on && /^  test-base:$/ {exit}
  on && /^            [a-z_]+:$/ {k=$1; sub(":", "", k); printf "K %s\n", k; next}
  on && /^              - / {v=$0; sub(/^              - \x27/, "", v); sub(/\x27$/, "", v); printf "V %s\n", v}
' "$CODEX" > "$TMPROOT/codex-filter.txt"
jq -Rn '[inputs] | reduce .[] as $l ({k: null, o: {}};
          if ($l | startswith("K ")) then .k = ($l[2:]) | .o[.k] = []
          else .o[.k] += [$l[2:]] end) | .o' < "$TMPROOT/codex-filter.txt" > "$TMPROOT/codex-filter.json"
NB="$(jq '.base | length' "$TMPROOT/codex-filter.json")"
NW="$(jq '.web_affected | length' "$TMPROOT/codex-filter.json")"
if [ "$NB" -eq 10 ] && [ "$NW" -eq 5 ]; then
  pass "R2-P10 extracted the Codex filter block verbatim from raw lines 530-547: base has $NB patterns, web_affected has $NW ($(jq -c '.base' "$TMPROOT/codex-filter.json"))"
else
  fail "R2-P10 the Codex filter block extracted as base=$NB web_affected=$NW patterns, expected 10 and 5"
fi

node "$HARNESS" "$PM" "$TMPROOT/codex-filter.json" "$TMPROOT/cases.json" > "$TMPROOT/codex.out"
cx() { "$GREP" -E "^$1 " "$TMPROOT/codex.out" | cut -d' ' -f2- ; }
# codex_case <id> <case> <expected "base=.. web_affected=.."> <what it shows>
codex_case() {
  got="$(cx "$2")"
  if [ "$got" = "$3" ]; then pass "$1 Codex filter, $2: $got - $4"; else fail "$1 Codex filter, $2: '$got', expected '$3' - $4"; fi
}
codex_case R2-P11 docs-only 'base=false web_affected=false' "the docs-only skip works as Codex intends"
codex_case R2-P12 facade-lib 'base=true web_affected=true' "a src/ change runs both matrices, as Codex intends"
codex_case R2-P13 facade-web-dir 'base=false web_affected=true' "on the revision-9 single-package layout a web-only edit skips the base matrix, as Codex intends"
codex_case R2-P14 lockfile 'base=true web_affected=true' "the lockfile is on both lists"
codex_case R2-P15 core 'base=false web_affected=false' "FAIL-OPEN on R02's accepted layout: a crates/core change runs NO test matrix, because the allow-list names src/** and tests/** and never crates/**"
codex_case R2-P16 web-crate 'base=false web_affected=false' "FAIL-OPEN: a crates/web change (R69 revision 10's key) runs neither matrix"
codex_case R2-P17 cli-crate 'base=false web_affected=false' "FAIL-OPEN: a crates/cli change runs neither matrix"
codex_case R2-P18 readme 'base=false web_affected=false' "FAIL-OPEN: README.md, a packaging input under R49, is on neither list"
codex_case R2-P19 justfile 'base=false web_affected=false' "FAIL-OPEN: the justfile that holds R50's install-check recipe is on neither list"
codex_case R2-P20 cargo-config 'base=false web_affected=false' "FAIL-OPEN: .cargo/config.toml, which can change every compile, is on neither list"
codex_case R2-P21 bench-example 'base=false web_affected=false' "FAIL-OPEN: bench and example targets, which --all-targets compiles, are on neither list"

# --- P30-P31: this decision's rule, as a dorny filter, against the bash body --
cat > "$TMPROOT/r2-filter.json" <<'JSON'
{
  "code":      ["**", "!docs/**", "!.vscode/**", "!.github/ISSUE_TEMPLATE/**", "!!(README|CHANGELOG).md"],
  "web_extra": ["crates/web/**"],
  "workflows": [".github/workflows/**", ".github/actions/**", ".github/actionlint.{yaml,yml}"],
  "docs":      ["docs/**", "**/*.md"]
}
JSON
node "$HARNESS" "$PM" "$TMPROOT/r2-filter.json" "$TMPROOT/cases.json" > "$TMPROOT/r2dorny.out"

# the bash detector body, extracted from the fixture exactly as r11-r2-detector.sh does
sed -n '/# R11-DETECTOR-BEGIN/,/# R11-DETECTOR-END/p' "$FIX2" | sed '1d;$d' | sed 's/^          //' > "$TMPROOT/body.raw"
# shellcheck disable=SC2016  # the $ signs are sed regex anchors and a literal replacement, not shell expansions
sed 's|^changed="\$(git diff .*)"$|changed="${CHANGED_INPUT}"|' "$TMPROOT/body.raw" > "$TMPROOT/body.sh"
if cmp -s "$TMPROOT/body.raw" "$TMPROOT/body.sh"; then
  fail "R2-P30 the git-diff substitution did not apply to the fixture body"; finish; exit 1
fi

agree=0; n=0; disagree=""
while IFS= read -r id; do
  n=$((n + 1))
  files="$(jq -r --arg id "$id" '.[] | select(.id == $id) | .files[]' "$TMPROOT/cases.json")"
  o="$TMPROOT/b.$id"; : > "$o"
  GITHUB_OUTPUT="$o" EVENT_NAME=pull_request BASE_SHA=0 CHANGED_INPUT="$files" bash "$TMPROOT/body.sh" >/dev/null 2>&1
  b="$(for k in code web workflows docs; do printf '%s ' "$("$GREP" -E "^$k=" "$o" | cut -d= -f2)"; done)"
  line="$("$GREP" -E "^$id " "$TMPROOT/r2dorny.out")"
  dc="$(printf '%s' "$line" | sed -E 's/.* code=([a-z]+).*/\1/')"
  dx="$(printf '%s' "$line" | sed -E 's/.* web_extra=([a-z]+).*/\1/')"
  dwf="$(printf '%s' "$line" | sed -E 's/.* workflows=([a-z]+).*/\1/')"
  dd="$(printf '%s' "$line" | sed -E 's/.* docs=([a-z]+).*/\1/')"
  dw=false; if [ "$dc" = true ] || [ "$dx" = true ]; then dw=true; fi
  d="$dc $dw $dwf $dd "
  if [ "$b" = "$d" ]; then agree=$((agree + 1)); else disagree="$disagree $id(bash:${b% }|dorny:${d% })"; fi
done < <(jq -r '.[].id' "$TMPROOT/cases.json")
if [ "$agree" -eq "$n" ]; then
  pass "R2-P30 the fail-closed rule written as a dorny some-with-excludes filter agrees with the fixture's bash detector on all $n cases, all four outputs each (web = code OR web_extra, composed in the job's outputs expression)"
else
  fail "R2-P30 dorny and bash disagree on $((n - agree)) of $n cases:$disagree"
fi
if jq -e '.code | index("!!(README|CHANGELOG).md")' "$TMPROOT/r2-filter.json" >/dev/null; then
  pass "R2-P31 the translation needs a double-negated extglob, !!(README|CHANGELOG).md, because an exclusion is final under some-with-excludes and a later pattern cannot re-include a packaged .md file - so the YAML form is not simpler than the regular expression it replaces"
else
  fail "R2-P31 the translated filter does not carry the double-negated extglob"
fi

# control: the same translation without the extglob must disagree somewhere,
# or P30 is a comparison that cannot fail
jq '.code |= map(select(. != "!!(README|CHANGELOG).md"))' "$TMPROOT/r2-filter.json" > "$TMPROOT/ctl-filter.json"
node "$HARNESS" "$PM" "$TMPROOT/ctl-filter.json" "$TMPROOT/cases.json" > "$TMPROOT/ctl.out"
CTL="$("$GREP" -E '^contributing ' "$TMPROOT/ctl.out" | sed -E 's/.* code=([a-z]+).*/\1/')"
BASHC="$(o="$TMPROOT/b.contributing"; "$GREP" -E '^code=' "$o" | cut -d= -f2)"
if [ "$CTL" = true ] && [ "$BASHC" = false ]; then
  pass "R2-P32 negative control: dropping the extglob makes the dorny filter say code=true for a CONTRIBUTING.md-only diff where the bash detector says code=false, so P30 is a comparison that can fail"
else
  fail "R2-P32 negative control did not diverge (dorny code=$CTL, bash code=$BASHC for CONTRIBUTING.md)"
fi

# revision 3: the revision-2 translation carried "!*/**/*.md", the dorny form of
# the over-broad \.md$ entry; it must now disagree with the current bash body
jq '.code |= (.[:4] + ["!*/**/*.md"] + .[4:])' "$TMPROOT/r2-filter.json" > "$TMPROOT/r2old-filter.json"
node "$HARNESS" "$PM" "$TMPROOT/r2old-filter.json" "$TMPROOT/cases.json" > "$TMPROOT/r2old.out"
OLDS="$("$GREP" -E '^src-md ' "$TMPROOT/r2old.out" | sed -E 's/.* code=([a-z]+).*/\1/')"
OLDM="$("$GREP" -E '^member-readme ' "$TMPROOT/r2old.out" | sed -E 's/.* code=([a-z]+).*/\1/')"
BS="$("$GREP" -E '^code=' "$TMPROOT/b.src-md" | cut -d= -f2)"
BM="$("$GREP" -E '^code=' "$TMPROOT/b.member-readme" | cut -d= -f2)"
if [ "$OLDS" = false ] && [ "$OLDM" = false ] && [ "$BS" = true ] && [ "$BM" = true ]; then
  pass "R3-P1 the revision-2 translation (with !*/**/*.md) says code=false for src/notes.md and crates/core/README.md where the current bash body says code=true - the comparison sees the audit-F3 narrowing, and the root-only extglob alone expresses it"
else
  fail "R3-P1 revision-2 translation code=$OLDS/$OLDM, current bash code=$BS/$BM for src/notes.md and crates/core/README.md, expected false/false and true/true"
fi

finish
