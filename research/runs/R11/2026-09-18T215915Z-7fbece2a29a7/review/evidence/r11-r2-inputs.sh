#!/usr/bin/env bash
# R11 revision 2, check R2-I - what revision 2 reads from other files, asserted
# against the files themselves.
#   I100-I108  every accepted decision this item reads is on disk at the exact
#              bytes the owner accepted (sha256 against OWNER-ACCEPTANCES.md);
#   I110-I116  the R02, R10 and R69 facts the revision-2 changes rest on;
#   I120-I132  the three pinned raw reports, hash-checked, and every line of
#              them this decision quotes or adjudicates;
#   I140-I147  this decision's own shape and parameter lines (SKIP by name when
#              DECISION.md is absent);
#   R3-I1-R3-I3  revision 3 (audits F1, F3, EA-1): the owns line's package-content
#              clause, the node and jq versions the decision records against the
#              dorny log, and R02's four published crates.
#   R4-I1-R4-I5  revision 4 (audit F1, F2, F3): the owns line's corrected
#              polarity rationale and detector-failure hand-over, its corrected
#              Markdown clause, and the Gemini leg's detector-gated topology at
#              the Doxa lines the decision cites.
#   R5-I1-R5-I5  revision 5 (audit F1, F2, F3, O1): the owns line's structural
#              fail-closed, --no-renames and consumer/producer lint clauses, the
#              Gemini leg's allow-list wording, and the decision's Gemini cell and
#              reworded topology sentence.
#   R6-I1-R6-I9  revision 6 (audit F1, F2, O1): R20's declared input and its
#              comment-rule scope, R29's file set, R04's semver job and its
#              placement hand-over, the actionlint rows' owners, and this
#              decision's owns-line, slot-table, diagram and Gemini wording.
#   R7-I1-R7-I5  revision 7 (audit F1, empirical audit EA6-1): R82's gate
#              definition and its consumption of ci-job-structure, and this
#              decision's owns-line, slot-row, criterion-14, docs-flag and
#              R2-L5 count wording.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUN="$(cd "$HERE/../.." && pwd)"
ROOT="$(cd "$RUN/../../../.." && pwd)"
DECISION="$RUN/review/DECISION.md"
GREP=/usr/bin/grep
PASS=0; FAIL=0; SKIP=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*"; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP %s\n' "$*"; }

if [ -e "$ROOT/.git" ]; then
  printf 'INFO .git is present - this is a checkout\n'
else
  printf 'INFO .git is absent - this is a git archive extraction; no assertion below needs git\n'
fi

# has <id> <path relative to root> <fixed string> <what it establishes>
has() {
  if [ ! -f "$ROOT/$2" ]; then fail "$1 $2 is missing"; return; fi
  if "$GREP" -qF -- "$3" "$ROOT/$2"; then pass "$1 $2: $4"; else fail "$1 $2 does NOT contain '$3' - $4"; fi
}
# line_has <id> <path> <line> <fixed string> <what it establishes>
line_has() {
  if sed -n "$3p" "$ROOT/$2" | "$GREP" -qF -- "$4"; then pass "$1 $2:$3: $5"; else fail "$1 $2:$3 does NOT carry '$4' - $5"; fi
}
sha() { shasum -a 256 "$ROOT/$1" | cut -d' ' -f1; }

ACC=docs/port/OWNER-ACCEPTANCES.md

# --- I100-I108: accepted bytes -------------------------------------------
n=100
for pair in \
  "R02:research/runs/R02/2026-09-17T033527Z-40929a603f91/review/DECISION.md" \
  "R05:research/runs/R05/2026-09-17T033527Z-bfacc9e801a5/review/DECISION.md" \
  "R10:research/runs/R10/2026-09-17T020715Z-b3b67fdb5328/review/DECISION.md" \
  "R44:research/runs/R44/2026-09-17T020715Z-ff8c50edbd69/review/DECISION.md" \
  "R50:research/runs/R50/2026-09-17T020715Z-b7ef95f12806/review/DECISION.md" \
  "R68:research/runs/R68/2026-09-17T033528Z-e504b7806e0c/review/DECISION.md" \
  "R69:research/runs/R69/2026-09-18T020601Z-f304731ab06f/review/DECISION.md" \
  "R86:research/runs/R86/2026-09-17T033528Z-db9e2a74f9a0/review/DECISION.md"; do
  item="${pair%%:*}"; path="${pair#*:}"
  h="$(sha "$path")"
  if "$GREP" -E "^\| $item \|" "$ROOT/$ACC" | "$GREP" -qF "\`$h\`"; then
    pass "I$n $item's run DECISION.md is at sha256 ${h:0:16}..., the hash its OWNER-ACCEPTANCES.md row accepted"
  else
    fail "I$n $item's run DECISION.md sha256 ${h:0:16}... is not the hash on its OWNER-ACCEPTANCES.md row - the accepted bytes have moved"
  fi
  n=$((n + 1))
done
R11R1="research/runs/R11/2026-09-18T215915Z-7fbece2a29a7/review/R11-r1-snapshot.md"
h="$(sha "$R11R1")"
if [ "$h" = "5fbd77d090a793d10bb2510c8ba188efbdcee06de5d21122ba4b80f8ffc91a52" ] && "$GREP" -E '^\| R11 \|' "$ROOT/$ACC" | "$GREP" -qF "\`$h\`"; then
  pass "I108 revision 1 is preserved at review/R11-r1-snapshot.md with the sha256 its OWNER-ACCEPTANCES.md row accepted (5fbd77d090a7...), so the acceptance binds revision 1 only"
else
  fail "I108 the revision-1 snapshot is not at the accepted sha256 (got ${h:0:16}...)"
fi

# --- I110-I116: the facts the revision-2 changes rest on -------------------
R02=research/runs/R02/2026-09-17T033527Z-40929a603f91/review/DECISION.md
R10=research/runs/R10/2026-09-17T020715Z-b3b67fdb5328/review/DECISION.md
R69=research/runs/R69/2026-09-18T020601Z-f304731ab06f/review/DECISION.md
line_has I110 "$R02" 254 "rs-launch-blueprint          -> ['rs-launch-blueprint-cli', 'rs-launch-blueprint-core', 'rs-launch-blueprint-web[opt]']" \
  "the facade, which hosts the serve binary, depends on cli, core and the optional web member - so a cli or core change reaches the serve binary"
line_has R3-I3 "$R02" 163 "four crates.io names must be published, in dependency order, on every release" \
  "R02 publishes four crates, so each member directory is a package whose contents the detector must not skip"
line_has I111 "$R02" 257 "rs-launch-blueprint-web      -> ['rs-launch-blueprint-core']" \
  "crates/web depends on crates/core - the edge that makes revision 1's web key fail open"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
has I112 "$R02" 'uses it only inside `src/main.rs` and `src/bin/serve.rs`' \
  "R02 writes the serve binary's source as src/bin/serve.rs where revision 1 wrote src/bin/rslbp-serve.rs; no accepted decision fixes the path, which the fail-closed key no longer needs"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_has I113 "$R10" 100 'sha1(`every installed toolchain'"'"'s `rustc -vV`' \
  "R10's restore key hashes every installed toolchain's rustc -vV, so a toolchain matrix leg would NOT collide with the stable leg - the correction to revision 1's floor paragraph"
has I114 "$R69" 'path-based skip-gating keys on crates/web/**' \
  "R69 revision 10 (accepted, unpublished) keys web skip-gating on crates/web/** - revision 2 keeps that key and makes it a subset of a fail-closed rule"
has I115 docs/port/PARAMETERS.md 'path-based skip-gating keys on src/web/**' \
  "the live registry still carries revision 9's src/web/** bytes - the assumes line reproduces them"
has I116 docs/port/BASELINE-REVIEW.md 'OS cross-product stays an owner question; R11 not widened' \
  "F033's OS cross-product remains an owner question (queued as open question 4)"

# --- I120-I131: the pinned raw reports -----------------------------------
RAWD=research/runs/R11/2026-09-18T215915Z-7fbece2a29a7/raw
CODEX="$RAWD/codex-a788076a845c7ca779b0b78cdde89cd2acd7628a751139df221b744da2bb76bb.md"
OPUS="$RAWD/opus-36d462cd961a530c107ab672b893fcfefb844ad153edf41d7d8350dd11ced5be.md"
DOXA="$RAWD/doxa-30efbab77a136c5c39f3cfa72ee266aff3c8b237c9467620921dea5699a3af30.md"
bad=""
for f in "$CODEX" "$OPUS" "$DOXA"; do
  want="$(basename "$f" .md)"; want="${want#*-}"
  if [ ! -f "$ROOT/$f" ]; then bad="$bad missing:$(basename "$f")"; continue; fi
  [ "$(sha "$f")" = "$want" ] || bad="$bad $(basename "$f")"
done
if [ -z "$bad" ]; then
  pass "I120 all three pinned raw reports (codex, opus, doxa) hash to the sha256 in their file names"
else
  fail "I120 raw report(s) do not match their pinned sha256:$bad"
fi
line_has I121 "$CODEX" 12 'Model identity: **GPT-5 Codex**' "the Codex leg's self-reported model identity"
line_has I122 "$CODEX" 60 "R69's web adapter consumes shared core types, so core or manifest changes can break" \
  "the Codex principle that exposes revision 1's fail-open web key"
line_has I123 "$CODEX" 68 'R10 remains open, so this answer does not select a cache' \
  "Codex reads R10 as open - true of publication, but R10 revision 1 is owner-accepted, which is why Codex never prices its design against R10's threshold"
line_has I124 "$CODEX" 102 'Each selected capability gets its own job: format, lint, typecheck, test,' \
  "the Codex topology: one job per capability"
line_has I125 "$CODEX" 558 '      - run: cargo test --workspace --locked' \
  "the Codex base leg tests workspace-scoped with the feature off, which R02 check B3 says compiles crates/web anyway - no root-scoped proof that the default build carries no web"
line_has I126 "$CODEX" 91 'BASELINE-REVIEW: F033' "the Codex leg raises one BASELINE-REVIEW line, on F033"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_has I127 "$CODEX" 46 'per-capability jobs, and a separate `lint.yml`. Ts runs format, lint, typecheck,' \
  "the Codex summary of ts names one ci job and omits the advisory bun-lane job (asserted in r11-r2-sources.sh S22a)"
line_has I128 "$OPUS" 974 "skip='^docs/|^\\.vscode/|\\.md\$|^LICENSE-MIT\$|^LICENSE-APACHE\$|^\\.github/ISSUE_TEMPLATE/'" \
  "the Opus skip-list revision 1 corrected on the packaging allow-list"
line_has I129 "$OPUS" 230 '  msrv:' "the Opus candidate's floor job id is msrv, not msrv-floor"
cnt=0
for ln in 349 351 353 1514 2177 2178 2179; do
  if sed -n "${ln}p" "$ROOT/$DOXA" | "$GREP" -qF 'BASELINE-REVIEW: F0'; then cnt=$((cnt + 1)); fi
done
if [ "$cnt" -eq 7 ]; then
  pass "I130 the pinned Doxa file carries the seven BASELINE-REVIEW lines revision 2 accounts for: OpenAI at 349 (F038), 351 (F040), 353 (F033); Perplexity at 1514 (F033); Gemini at 2177 (F038), 2178 (F040), 2179 (F033)"
else
  fail "I130 only $cnt of the seven Doxa BASELINE-REVIEW lines are at the cited line numbers"
fi
line_has R4-I3 "$DOXA" 2183 'The optimal implementation is a **Monolithic Matrix Job Topology gated by a Path-Filtered Detector**.' \
  "the Gemini leg recommends a single job gated by a detector - it can skip (audit F3)"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_has R4-I4 "$DOXA" 2186 'This job is strictly gated by a `needs:` relationship to the changes job and an `if:` conditional' \
  "Gemini's heavy ci job is gated through needs and if"
line_has R4-I5 "$DOXA" 2186 'It sequentially folds toolchain provisioning, artifact caching, formatting, static analysis' \
  "and the same line folds formatting, a check that compiles nothing, into the gated job - the first of the two points Disagreement 1 adjudicates against C"
line_has R5-I2 "$DOXA" 2185 'analyze modifications against critical source directories and configuration files, outputting boolean gating signals' \
  "the Gemini detector names what counts, allow-list wording (audit F3)"
line_has R5-I3 "$DOXA" 2186 'ensuring execution only when critical paths are modified' \
  "and Gemini's ci job runs only when a listed path changes, so an unlisted path skips it - the polarity Disagreement B settles against"
line_has I131 "$DOXA" 410 'uses: dorny/paths-filter@ceb8a2b8f2d89434be7ff52d3de7ec3738c5cc9d # v4.0.3' \
  "the OpenAI leg SHA-pinned dorny/paths-filter - revision 1's claim that no Doxa leg read the pinning policy was wrong for this leg"

# The Codex topology priced against R10's threshold, from Codex's own words:
# line 102-103 lists the capability jobs, line 105-106 matrixes the base and web
# tests over both runners, and line 140-141 puts R10's cache step in every
# Cargo-consuming job. format (rustfmt) compiles nothing; every other listed job
# runs cargo. Jobs Codex does not matrix are counted on one runner, the most
# favourable reading for Codex. Gate slots (R02/R13/R71/R82) are NOT counted.
line_has I132a "$CODEX" 103 'MSRV, docs, build/smoke, coverage, and any R02/R13/R71/R82-owned gate.' \
  "the Codex capability list, continued"
line_has I132b "$CODEX" 141 "installs the selected toolchain, invokes R10's future cache mechanism, and runs" \
  "Codex puts a cache step in every Cargo-consuming job"
miss=""
for j in 'format, lint, typecheck, test,' 'MSRV, docs, build/smoke, coverage,'; do
  sed -n '102,103p' "$ROOT/$CODEX" | "$GREP" -qF -- "$j" || miss="$miss [$j]"
done
for pair in '548:  test-base:' '559:  test-web:' '105:Current-stable base and web-feature tests each matrix over'; do
  sed -n "${pair%%:*}p" "$ROOT/$CODEX" | "$GREP" -qF -- "${pair#*:}" || miss="$miss [${pair#*:}]"
done
if [ -n "$miss" ]; then
  fail "I132c the Codex job list could not be transcribed from raw lines 102-106, 548 and 559:$miss"
else
  # Transcribed from those lines: format compiles nothing; lint, typecheck,
  # MSRV, docs, build/smoke and coverage are one runner each (Codex matrixes
  # none of them); test splits into test-base and test-web, two runners each.
  IDS_UBU=0; PAIRS=0
  for row in lint:1 typecheck:1 test-base:2 test-web:2 msrv:1 docs:1 build-smoke:1 coverage:1; do
    IDS_UBU=$((IDS_UBU + 1)); PAIRS=$((PAIRS + ${row##*:}))
  done
  pass "I132c arithmetic over the job list transcribed from Codex raw lines 102-106, 548 and 559 (each phrase asserted present): $IDS_UBU cache-bearing job ids on ubuntu-latest and $PAIRS job-runner pairs before any gate slot - above R10's recorded threshold of about six per OS, against this decision's 3 ids and 4 pairs (r11-cache-budget.sh B2, B3)"
fi

# --- I140-I150: this decision --------------------------------------------
if [ ! -f "$DECISION" ]; then
  for id in I140 I141 I142 I143 I144 I145 I146 I147; do skip "$id DECISION.md is not written yet"; done
else
  if head -1 "$DECISION" | "$GREP" -qF 'decision (revision 7)'; then
    pass "I140 the header line names revision 7"
  else
    fail "I140 the header line does not name revision 7: $(head -1 "$DECISION")"
  fi
  H2S="$("$GREP" -E '^## ' "$DECISION" | tr '\n' '|')"
  if [ "$H2S" = "## Decision|## Parameters|## Empirical check|## Engines|" ]; then
    pass "I141 exactly the four H2 sections in order; no ## Supersedes, because revision 2 reverses no published entry"
  else
    fail "I141 H2 sections are '$H2S'"
  fi
  RV="$("$GREP" -c '^re-verify: ' "$DECISION" || true)"
  H5="$("$GREP" -c '^##### ' "$DECISION" || true)"
  PR="$("$GREP" -c '^### Principles and implementation$' "$DECISION" || true)"
  if [ "$RV" -eq 1 ] && [ "$H5" -eq 0 ] && [ "$PR" -eq 1 ]; then
    pass "I142 one re-verify line, one ### Principles and implementation, no ##### heading"
  else
    fail "I142 re-verify=$RV principles=$PR h5=$H5, expected 1, 1, 0"
  fi
  has I143 research/runs/R11/2026-09-18T215915Z-7fbece2a29a7/review/DECISION.md \
    'inapplicable — owner ruling 2026-09-12 (Q7.B): licence compatibility is not evaluated for any dependency or tool' \
    "fitness gate 1 carries the prescribed wording"
  OWNS="$("$GREP" '^- owns ci-job-structure = ' "$DECISION" || true)"
  if [ "$(printf '%s\n' "$OWNS" | "$GREP" -c . || true)" -eq 1 ] && ! printf '%s' "$OWNS" | "$GREP" -q '[`|]'; then
    pass "I144 exactly one owns line, free of backticks and pipes ($(printf '%s' "$OWNS" | wc -c | tr -d ' ') bytes)"
  else
    fail "I144 the owns line is absent, duplicated, or carries a backtick or pipe"
  fi
  miss=""
  for phrase in 'web is fail-closed' 'every change that sets code also sets web' 'runs under !cancelled()' 'needs.plan.outputs.KEY == ' 'merge_group'; do
    printf '%s' "$OWNS" | "$GREP" -qF -- "$phrase" || miss="$miss [$phrase]"
  done
  if [ -z "$miss" ]; then
    pass "I145 the owns line carries both revision-2 changes (fail-closed web, !cancelled() steps) and the unchanged positive-predicate and merge_group clauses"
  else
    fail "I145 the owns line lacks:$miss"
  fi
  bad=""
  for param in msrv-policy rust-edition target-os-matrix license web-extra-surface; do
    REGV="$(awk -F'|' -v p=" $param " '$2 == p {print substr($0, index($0, $2) + length($2) + 1)}' \
      "$ROOT/docs/port/PARAMETERS.md" | awk -F'|' '{print $3}' | sed 's/^ //; s/ $//')"
    JSV="$(jq -r --arg p "$param" '.[] | select(.param == $p) | .value' "$RUN/inputs/parameters.json")"
    DECV="$("$GREP" "^- assumes $param = " "$DECISION" | sed "s/^- assumes $param = //")"
    if [ -z "$REGV" ] || [ "$DECV" != "$REGV" ] || [ "$DECV" != "$JSV" ]; then bad="$bad $param"; fi
  done
  if [ -z "$bad" ]; then
    pass "I146 all five assumes lines are byte-identical to both docs/port/PARAMETERS.md and this run's inputs/parameters.json"
  else
    fail "I146 assumes line(s) differ from the registry or the run inputs:$bad"
  fi
  if printf '%s' "$OWNS" | "$GREP" -qF -- 'no skip-list entry allowed to match a file any package contains'; then
    pass "R3-I1 the owns line forbids any skip-list entry that matches package content (audit F3)"
  else
    fail "R3-I1 the owns line lacks the package-content clause"
  fi
  DLOG="$HERE/r11-r2-dorny.log"
  DV="$(head -1 "$DLOG" | sed -nE 's/^INFO node (v[0-9.]+); jq (jq-[0-9.]+)$/\1 \2/p')"
  NV="${DV%% *}"; JV="${DV##* }"
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if [ -n "$DV" ] && "$GREP" -qF -- "\`node\` **$NV** and \`$JV\`" "$DECISION" \
     && [ "$("$GREP" -oE '`node` \*\*v[0-9.]+\*\*' "$DECISION" | sort -u | wc -l | tr -d ' ')" -eq 1 ]; then
    pass "R3-I2 the one node version ## Empirical check records ($NV, with $JV) is the one r11-r2-dorny.log line 1 prints (audit EA-1, F1)"
  else
    fail "R3-I2 the node or jq version in DECISION.md does not match r11-r2-dorny.log line 1 ('$DV')"
  fi
  miss=""
  for phrase in "under either polarity" "must read plan's result, never plan's outputs" \
      "a failed plan must itself fail a required check" \
      "either plan is itself a required check, or an aggregate, if R12 chooses one, includes plan in its needs"; do
    printf '%s' "$OWNS" | "$GREP" -qF -- "$phrase" || miss="$miss [$phrase]"
  done
  if [ -z "$miss" ] && ! printf '%s' "$OWNS" | "$GREP" -qF -- 'a negated test reads the empty string as a reason to run'; then
    pass "R4-I1 the owns line states that both polarities skip on a failed or skipped plan, keeps the positive form on its corrected grounds, and hands over the detector-failure constraint; the withdrawn empty-string rationale is gone (audit F1)"
  else
    fail "R4-I1 the owns line lacks:$miss, or still carries the withdrawn empty-string rationale"
  fi
  if printf '%s' "$OWNS" | "$GREP" -qF -- 'the Markdown entry matches only root-level files. Markdown under docs/ and .github/ISSUE_TEMPLATE/ stays skippable through those directory entries, and no entry matches anything under src/ or a member directory' \
     && ! printf '%s' "$OWNS" | "$GREP" -qF -- 'Markdown is skippable only at the repository root' \
     && ! "$GREP" -qF -- 'Revision 3 skips Markdown only at the repository root' "$DECISION"; then
    pass "R4-I2 the owns line carries the audit's replacement Markdown clause, and neither the owns line nor revision note 3 still says Markdown is skippable only at the repository root (audit F2)"
  else
    fail "R4-I2 the owns line lacks the replacement Markdown clause, or the withdrawn sentence survives"
  fi
  miss=""
  for phrase in 'git diff --no-ext-diff --no-textconv --no-renames --name-only' \
      'so the path list includes the source side of every rename' \
      'code and web start true and are set false only on affirmative proof that every changed path is skippable' \
      'every path test reads the whole list from a here-string rather than through a pipeline' \
      'is caught by lint on the consumer side and by the detector cases on the producer side'; do
    printf '%s' "$OWNS" | "$GREP" -qF -- "$phrase" || miss="$miss [$phrase]"
  done
  if [ -z "$miss" ] && ! printf '%s' "$OWNS" | "$GREP" -qF -- 'because actionlint catches the one remaining empty-key case'; then
    pass "R5-I1 the owns line carries --no-renames and the rename clause (audit F2), the structural fail-closed clause (audit F1) and the consumer-side and producer-side lint wording (audit O1); the lint-only wording is gone"
  else
    fail "R5-I1 the owns line lacks:$miss, or still carries the lint-only wording"
  fi
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if "$GREP" -qF -- '| `dorny/paths-filter` (`:2296`) | allow-list wording (`:2185`, `:2186`); no filter block given |' "$DECISION"; then
    pass "R5-I4 the Gemini row of the engine table records its path polarity as allow-list wording at the lines R5-I2 and R5-I3 assert (audit F3)"
  else
    fail "R5-I4 the Gemini row's path-polarity cell is not the allow-list wording"
  fi
  if "$GREP" -qF -- "It differs from C's topology on exactly two points" "$DECISION" \
     && ! "$GREP" -qF -- 'It differs from C on exactly two points' "$DECISION" \
     && "$GREP" -qF -- 'The same adjudication covers Gemini (revision 5, audit F3)' "$DECISION"; then
    pass "R5-I5 the Gemini paragraph says it differs from C's topology on exactly two points, the unqualified 'exactly two points' is gone, and Disagreement B extends its adjudication to Gemini (audit F3)"
  else
    fail "R5-I5 the Gemini topology sentence or the Disagreement B clause is not revision 5's wording"
  fi
  # --- R6-I: revision 6 (audit F1, F2, O1) ---------------------------------
  R20D=research/topics/20-third-party-action-pinning-policy/DECISION.md
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if sed -n '105p' "$ROOT/$R20D" | "$GREP" -qF 'enforced by a repository-root `zizmor.yml` declaring' \
     && sed -n '107p' "$ROOT/$R20D" | "$GREP" -qF 'plus a CI step running `zizmor`' \
     && sed -n '108p' "$ROOT/$R20D" | "$GREP" -qF 'over `.github/`.'; then
    pass "R6-I1 $R20D:105-108: R20's SHA-pin rule reads a repository-root zizmor.yml and runs zizmor over .github/ - an input wider than .github/workflows/ (audit F2)"
  else
    fail "R6-I1 $R20D lines 105-108 do not carry R20's zizmor.yml and .github/ input"
  fi
  line_has R6-I2 "$R20D" 119 'is a text check over workflow files, needs no network and no token' \
    "R20's comment rule compiles nothing, so an always-run hygiene step can host it"
  line_has R6-I3 research/topics/29-non-code-file-formatting/prompts/non-code-file-formatting.prompt.md 4 \
    "given the template's own \`Cargo.toml\`, \`rust-toolchain.toml\`, \`rustfmt.toml\`, and GitHub Actions YAML" \
    "R29's files include the root manifests and Markdown, which a docs-only or Cargo.toml-only change edits (audit F1)"
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if sed -n '51p' "$ROOT/research/topics/04-public-api-surface-enforcement/DECISION.md" | "$GREP" -qF 'one `cargo-semver-checks-action@v2` job with `rust-toolchain: stable`' \
     && sed -n '35p' "$ROOT/research/topics/04-public-api-surface-enforcement/DECISION.md" | "$GREP" -qF 'job placement and aggregate-gate membership (R11, R12)'; then
    pass "R6-I4 R04's published decision puts one cargo-semver-checks-action@v2 job in ci.yml (line 51) and leaves its placement to R11 (line 35) (audit O1)"
  else
    fail "R6-I4 R04's semver job or its placement hand-over is not at lines 51 and 35"
  fi
  if "$GREP" -qE '^\| F056 \| actionlint config: .*\| R09 \|' "$ROOT/docs/port/COMMONALITY.md" \
     && "$GREP" -qE '^\| F170 \| GitHub Actions workflow syntax lint hook .*\| R40 \|' "$ROOT/docs/port/COMMONALITY.md"; then
    pass "R6-I5 docs/port/COMMONALITY.md: the actionlint config rows are R09's (F056) and the workflow-lint hook is R40's (F170), so the decision names those owners rather than inventing one"
  else
    fail "R6-I5 the F056 or F170 row does not name R09 or R40"
  fi
  miss=""
  for phrase in 'Every output that gates a required check fails closed, whether the check compiles or not' \
      'workflows and docs likewise start true and are set false only on a grep exit of 1' \
      'its pattern contains the whole input of every check in that job by construction' \
      'the local actions they call, which live under .github/actions/' \
      "R29's non-code formatting slot and R20's two action-pin checks included" \
      'which hosts only checks whose whole input is the workflow tree'; do
    printf '%s' "$OWNS" | "$GREP" -qF -- "$phrase" || miss="$miss [$phrase]"
  done
  if [ -z "$miss" ] && ! printf '%s' "$OWNS" | "$GREP" -qF -- 'workflows keys on the workflow tree' \
     && ! printf '%s' "$OWNS" | "$GREP" -qF -- 'Every output that gates a compiling or web-surface job fails closed'; then
    pass "R6-I6 the owns line extends fail-closed to every required gate, puts R29's and R20's slots in hygiene, and states what workflows contains; the compile-only and workflow-tree-only wording is gone (audit F1, F2)"
  else
    fail "R6-I6 the owns line lacks:$miss, or still carries revision 5's wording"
  fi
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if "$GREP" -qF -- '| **R29** non-code-file-formatting |' "$DECISION" \
     && ! "$GREP" -qF -- 'or `workflow-lint` when gated on the workflow tree' "$DECISION" \
     && "$GREP" -qF -- '| **R20** third-party-action-pinning-policy |' "$DECISION" \
     && "$GREP" -qF -- '| **R04** public-api-surface-enforcement |' "$DECISION"; then
    pass "R6-I7 the slot table has R29, R20 and R04 rows, and the R29 row no longer offers workflow-lint as an alternative (audit F1, O1)"
  else
    fail "R6-I7 the slot table lacks the R29, R20 or R04 row, or still carries the 'or workflow-lint' alternative"
  fi
  if "$GREP" -qF -- "|-- hygiene        tier 1  always (no needs edge)   the checks that compile nothing, R29's and R20's slots" "$DECISION" \
     && ! "$GREP" -qF -- "if workflows == 'true'   R29's and R20's slots" "$DECISION"; then
    pass "R6-I8 the job diagram places R29's and R20's slots in hygiene, no longer in workflow-lint (audit F1)"
  else
    fail "R6-I8 the job diagram still places R29's or R20's slot in workflow-lint"
  fi
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if "$GREP" -qF -- 'Only the workflow-file lint goes into `workflow-lint`' "$DECISION" \
     && "$GREP" -qF -- 'Among this decision'"'"'s own additions, it adds **no third-party action beyond the one R10 selected**' "$DECISION"; then
    pass "R6-I9 the Gemini adjudication's point (i) matches C as drawn, and the headline's no-extra-action claim is scoped to this decision's own additions (audit F1, O1)"
  else
    fail "R6-I9 the Gemini point (i) or the scoped headline is not revision 6's wording"
  fi
  # --- R7-I: revision 7 (audit F1, EA6-1) ---------------------------------
  R82P=research/topics/82-docs-correctness-gate/prompts/docs-correctness-gate.prompt.md
  line_has R7-I1 "$R82P" 4 'offline/internal relative-link checking, external URL link checking, and API-reference doc generator (rustdoc) correctness' \
    "R82's gate includes link checks, which compile nothing, beside rustdoc, which does (audit F1)"
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if sed -n '23p' "$ROOT/$R82P" | "$GREP" -qF -- '- consumes: R69: web-extra-surface; R11: ci-job-structure' \
     && sed -n '17p' "$ROOT/$R82P" | "$GREP" -qF -- 'R34 (`scheduled-freshness-lanes`) owns the general scheduled-lane mechanism'; then
    pass "R7-I2 $R82P: R82 is an open consumer of ci-job-structure (line 23), so it declares its link check's input; an external check's cadence goes to R34 (line 17)"
  else
    fail "R7-I2 $R82P lines 23 and 17 do not carry the ci-job-structure consumption and the R34 cadence hand-off"
  fi
  miss=""
  for phrase in 'docs keys on the prose tree and gates no job in this file, because R82'"'"'s link check is a step of hygiene' \
      "as is R82's link check, while R82's rustdoc part is the doc build step of check"; do
    printf '%s' "$OWNS" | "$GREP" -qF -- "$phrase" || miss="$miss [$phrase]"
  done
  if [ -z "$miss" ] && ! printf '%s' "$OWNS" | "$GREP" -qF -- 'gates only together with code'; then
    pass "R7-I3 the owns line puts R82's link check in hygiene and says docs gates no job; revision 6's 'gates only together with code' is gone (audit F1)"
  else
    fail "R7-I3 the owns line lacks:$miss, or still carries revision 6's docs wording"
  fi
  # shellcheck disable=SC2016  # backticks are markdown code spans in the searched text, not command substitutions
  if "$GREP" -qF -- '| **R82** docs-correctness-gate |' "$DECISION" \
     && ! "$GREP" -qF -- '`docs-gate` gated on' "$DECISION" \
     && "$GREP" -qF -- "R29's and R20's slots and R82's link check are steps of the always-run \`hygiene\`" "$DECISION" \
     && "$GREP" -qF -- "the checks that compile nothing, R29's and R20's slots, R82's link check" "$DECISION" \
     && "$GREP" -qF -- '**Its removal is flagged for the controller**' "$DECISION"; then
    pass "R7-I4 the slot table has its own R82 row and no docs-gate path gate, criterion 14 and the diagram name R82's link check in hygiene, and the unconsumed docs output is flagged for the controller (audit F1)"
  else
    fail "R7-I4 the R82 slot row, criterion 14, the diagram line or the docs flag is not revision 7's wording, or the docs-gate path gate survives"
  fi
  # The R2-L5 sentence is the one line that describes the NC2 rewrite; the
  # revision-7 note quotes the stale figure on a different line.
  L5="$("$GREP" -F -- "every \`== 'true'\` rewritten to \`!= 'false'\`" "$DECISION" || true)"
  if [ "$(printf '%s' "$L5" | "$GREP" -c . || true)" -eq 1 ] \
     && printf '%s' "$L5" | "$GREP" -qF -- 'eight occurrences on eight lines, five of them live job or step conditions and three slot comments, none of which carries two' \
     && ! printf '%s' "$L5" | "$GREP" -qF -- 'nine occurrences on eight lines'; then
    pass "R7-I5 the R2-L5 sentence states the counts r11-r2-actionlint.sh R2-L5 asserts for the current fixture, and revision 6's stale 'nine occurrences on eight lines' is gone from it (EA6-1)"
  else
    fail "R7-I5 the R2-L5 sentence does not state the asserted counts, or the stale figure survives"
  fi
  NCONF="$("$GREP" -c '^CONFLICT: ' "$DECISION" || true)"
  if [ "$NCONF" -eq 0 ]; then
    pass "I147 no CONFLICT: line - no consumed value needs to change"
  else
    fail "I147 DECISION.md carries $NCONF CONFLICT: line(s)"
  fi
fi

printf '\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
[ "$FAIL" -eq 0 ]
