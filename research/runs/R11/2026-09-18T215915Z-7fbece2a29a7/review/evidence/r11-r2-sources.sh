#!/usr/bin/env bash
# R11 revision 2, check R2-S - every figure and practice claim revision 2 adds,
# asserted OFFLINE against snapshots committed under snapshots/r2/. Each JSON
# snapshot carries its own endpoint and UTC retrieval time, printed beside the
# figure. Workflow files were fetched at pinned commits (the Codex leg's pins
# for the third-party projects, the programme's source pins for py and ts), so
# unlike revision 1's default-branch reads they reproduce by commit, not by date.
# S0 guards every snapshot, vendored file and fixture by sha256.
# Revision 4 (audit F1) adds R4-S1: the pinned expressions page applies an
# implicit success() to every if: that carries no status function.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
S="$HERE/snapshots/r2"
GREP=/usr/bin/grep
PASS=0; FAIL=0; SKIP=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*"; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP %s\n' "$*"; }

# has <id> <snapshot> <fixed string> <what it establishes>
has() {
  if "$GREP" -qF -- "$3" "$S/$2"; then pass "$1 $2: $4"; else fail "$1 $2 does NOT contain '$3' - $4"; fi
}
# hasnt <id> <snapshot> <fixed string> <what its absence establishes>
hasnt() {
  if "$GREP" -qF -- "$3" "$S/$2"; then fail "$1 $2 DOES contain '$3' - $4"; else pass "$1 $2: $4"; fi
}
# line_is <id> <snapshot> <line number> <fixed string> <what it establishes>
line_is() {
  if sed -n "$3p" "$S/$2" | "$GREP" -qF -- "$4"; then pass "$1 $2:$3: $5"; else fail "$1 $2:$3 does NOT carry '$4' - $5"; fi
}
# jeq <id> <snapshot> <jq expr> <expected> <what it establishes>
jeq() {
  got="$(jq -r "$3" "$S/$2")"
  src="$(jq -r '"\(.endpoint) @ \(.retrieved_utc)"' "$S/$2")"
  if [ "$got" = "$4" ]; then pass "$1 $3 = $got ($src) - $5"; else fail "$1 $3 = '$got', expected '$4' ($src) - $5"; fi
}

if ! command -v jq >/dev/null 2>&1; then
  skip "R2-S jq is not on PATH - no snapshot figure was read"
  printf '\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
  exit 0
fi

# --- S0: integrity of everything revision 2 committed ---------------------
if (cd "$HERE" && shasum -a 256 -c SHA256SUMS-r2 >/dev/null 2>&1); then
  pass "S0 all $(wc -l < "$HERE/SHA256SUMS-r2" | tr -d ' ') files listed in SHA256SUMS-r2 (snapshots/r2, vendor/picomatch-2.3.1, the revision-1, audited revision-2, audited revision-3, audited revision-4, audited revision-5, audited revision-6 and current fixtures, the harness) match their recorded sha256"
else
  fail "S0 a file listed in SHA256SUMS-r2 does not match its sha256: $(cd "$HERE" && shasum -a 256 -c SHA256SUMS-r2 2>/dev/null | "$GREP" -v ': OK$' | head -3 | tr '\n' ' ')"
fi

# --- S1-S8: dorny/paths-filter, the ranked runner-up -----------------------
jeq S1a dorny-repo.json .stargazers_count 3340 "stars (the Codex leg read 3,339 on 2026-09-20)"
jeq S1b dorny-repo.json .archived false "not archived"
jeq S1c dorny-repo.json .pushed_at 2026-08-05T12:20:34Z "last push, unchanged since revision 1's snapshot"
jeq S2 dorny-release.json '"\(.tag_name) \(.published_at)"' "v4.0.3 2026-08-05T12:17:06Z" "latest release"
jeq S3 dorny-tag.json '"\(.object_type) \(.object_sha)"' "commit ceb8a2b8f2d89434be7ff52d3de7ec3738c5cc9d" "the v4.0.3 tag resolves to the commit the Codex leg pinned and every dorny snapshot here was read at"
jeq S4 dorny-open-issues.json .total_count 20 "open issues from search/issues total_count, never open_issues_count"
RESP="$(jq -r '
  [.issues[] | {c: (.created_at | fromdateiso8601),
                m: ([.comments[] | select(.author_association == "OWNER" or .author_association == "MEMBER" or .author_association == "COLLABORATOR") | .created_at | fromdateiso8601] | min)}]
  | {n: length,
     unanswered: (map(select(.m == null)) | length),
     days: (map(select(.m != null) | ((.m - .c) / 86400 * 1000 | round / 1000)) | sort)}
  | "\(.n) \(.unanswered) \(.days[(.days | length) / 2 | floor])"' "$S/dorny-responsiveness.json")"
if [ "$RESP" = "10 1 3.016" ]; then
  pass "S5 ten newest non-PR issues, first OWNER/MEMBER/COLLABORATOR comment: median 3.016 days over the 9 answered, 1 unanswered ($(jq -r '"\(.endpoint) @ \(.retrieved_utc)"' "$S/dorny-responsiveness.json")) - reproduces the Codex leg's GraphQL figure by REST"
else
  fail "S5 responsiveness computed as '$RESP' (issues unanswered median), expected '10 1 3.016'"
fi
line_is S6a dorny-paths-filter-README.md 21 'Changes are detected against the pull request base branch' "pull_request mode diffs against the base branch (the Codex leg's citation, line-exact)"
line_is S6b dorny-paths-filter-README.md 22 'Uses GitHub REST API to fetch a list of modified files' "pull_request mode needs no checkout - the one real cost advantage over a fetch-depth 0 clone"
line_is S6c dorny-paths-filter-README.md 23 'Requires [pull-requests: read]' "and it needs a pull-requests: read grant on the detector job"
line_is S6d dorny-paths-filter-README.md 34 'repository must be already [checked out]' "merge_group mode uses git and needs a checkout, which is why the Codex probe forces true on merge_group instead"
line_is S6e dorny-paths-filter-README.md 284 "if: \${{ needs.changes.outputs.backend == 'true' }}" "the maintainer's own example gates with a positive == 'true' predicate"
line_is S7a dorny-paths-filter-action.yml 38 'default: none' "list-files defaults to none, so no file names reach a later shell by default"
line_is S7b dorny-paths-filter-action.yml 60 "using: 'node24'" "a Node 24 JavaScript action - third-party code that runs with the job's token on every pull request"
has S8 dorny-paths-filter-README.md '- [sentry.io](https://sentry.io/) - [backend.yml]' "adopters named by the maintainer (sentry.io, web.dev), each linked to a pinned workflow - the figure-table adopters row"

jeq S9 dorny-advisories.json .count 0 "no GitHub advisory names dorny/paths-filter in the actions ecosystem (RustSec is inapplicable: it is not a crate)"

# --- S10-S13: practice, at the Codex leg's pinned commits ------------------
has S10a cratesio-ci.yml '  filter-jobs:' "rust-lang/crates.io at 5723cfaf has a detector job"
has S10b cratesio-ci.yml 'uses: tj-actions/changed-files@9426d40962ed5378910ee2e21d5f8c6fcbf2dd96 # v47.0.6' "it uses tj-actions/changed-files, SHA-pinned at v47.0.6 - above GHSA-mrrh-fwg8-r2c3's affected range"
has S10c cratesio-ci.yml "if: needs.filter-jobs.outputs.backend-test == 'true'" "and gates named jobs with a positive predicate"
has S10d cratesio-ci.yml 'files_yaml_from_source_file: .github/changed-files.yml' "its path lists are per-job allow-lists kept in a separate file"
has S10e cratesio-ci.yml 'fetch-depth: 0' "its detector also takes a full clone"
jeq S10f rust-lang-crates.io-repo.json '"\(.stargazers_count) \(.archived)"' "3701 false" "crates.io repository stars and archived flag"
if jq -r .summary "$HERE/snapshots/tj-actions-advisory.json" | "$GREP" -qF 'through 45.0.7'; then
  pass "S10g revision 1's committed advisory snapshot bounds GHSA-mrrh-fwg8-r2c3 at 'through 45.0.7', so crates.io's v47.0.6 pin is outside it - the category risk revision 1 cited is a patched incident, not a standing defect"
else
  fail "S10g the advisory snapshot does not bound the affected range at 45.0.7"
fi
has S11a tokio-ci.yml '  basics:' "tokio-rs/tokio at cf782c5b has an aggregate prerequisite job"
if awk '/^  basics:$/{b=1} b&&/^    steps:/{exit} b' "$S/tokio-ci.yml" | tr -d ' ' | tr '\n' ' ' | "$GREP" -qF -- '-clippy -fmt -docs -minrust'; then
  pass "S11b tokio's basics job needs clippy, fmt, docs and minrust"
else
  fail "S11b tokio's basics job does not need exactly clippy, fmt, docs, minrust"
fi
NB="$("$GREP" -c '    needs: basics' "$S/tokio-ci.yml" || true)"
if [ "$NB" -eq 37 ]; then
  pass "S11c $NB tokio jobs carry needs: basics - tokio DOES serialise its test tier behind lint, the shape revision 1 rejected in Perplexity's leg"
else
  fail "S11c expected 37 'needs: basics' edges in tokio's workflow, found $NB"
fi
NRC="$("$GREP" -c 'Swatinem/rust-cache' "$S/tokio-ci.yml" || true)"
if [ "$NRC" -eq 43 ]; then pass "S11d rust-cache appears $NRC times in tokio's workflow - cache per job"; else fail "S11d expected 43 rust-cache uses in tokio's workflow, found $NRC"; fi
jeq S11e tokio-rs-tokio-repo.json '"\(.stargazers_count) \(.archived)"' "33209 false" "tokio repository stars and archived flag"
miss=""
for j in test check docs rustfmt clippy; do
  "$GREP" -qx "  $j:" "$S/clap-ci.yml" || miss="$miss $j"
done
if [ -n "$miss" ]; then fail "S12a clap-rs/clap lacks job(s):$miss"; else pass "S12a clap-rs/clap at 8542fea5 keeps test, check, docs, rustfmt and clippy as separate jobs"; fi
line_is S12b clap-ci.yml 130 'rust: "1.85"  # MSRV' "clap's MSRV is a matrix LEG of its check job, not a separate job"
line_is S12c clap-ci.yml 78 'uses: Swatinem/rust-cache@6323deb102c322ba6fcbdcafc7e3dddab59af2b6 # v2.9.2' "clap uses the same rust-cache commit R10 pins"
has S12d clap-ci.yml '    needs: [test, shell-integration, shell-integration-nu, check, ui, minimal-versions, lockfile, docs, rustfmt, clippy, cffconvert]' "clap's ci aggregate job - R12's question, not this item's"
jeq S12e clap-rs-clap-repo.json '"\(.stargazers_count) \(.archived)"' "16723 false" "clap repository stars and archived flag"
jeq S13a checkout-v7-tag.json '"\(.object_type) \(.object_sha)"' "commit 3d3c42e5aac5ba805825da76410c181273ba90b1" "actions/checkout's v7 tag exists, so the fixture's actions/checkout@v7 resolves"
has S13b cratesio-ci.yml 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1' "and crates.io pins the same commit as v7.0.1"

# --- R3-S1-R3-S3: what Cargo packages (revision 3, audit F3) ---------------
CM=cargo-reference-manifest.md
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_is R3-S1 "$CM" 372 '### The `exclude` and `include` fields' "the Cargo Book reference section on package contents (cargo @ 98a09e7e)"
line_is R3-S2 "$CM" 397 'The default if neither field is specified is to include all files from the' "a package with no include or exclude list packages every file under its root - so a workspace member without an include list packages Markdown anywhere in its directory"
line_is R3-S3 "$CM" 390 'include = ["/src",' "an include entry /src packages the whole src/ tree, Markdown included"

# --- R4-S1: the implicit success() status check (revision 4, audit F1) ------
EX=github-expressions.md
line_is R4-S1a "$EX" 320 '## Status check functions' "the GitHub docs expressions page, section on status check functions (github/docs @ 1fa3a6df)"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_is R4-S1 "$EX" 322 'A default status check of `success()` is applied unless you include one of these functions.' "an if: with no status function carries an implicit success(), so a job whose needs dependency failed or was skipped does not run, whatever the rest of the condition says - both predicate polarities skip on a failed or skipped plan"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_is R4-S1b "$EX" 377 'to override the default status check of `success()` that is automatically applied to `if` conditions that don'"'"'t contain a status check function.' "the same page restates it under failure(): only an explicit status function overrides the default"

# --- S14: the Cargo Book's own floor job, at a pinned cargo commit ----------
CG=cargo-guide-continuous-integration.md
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_is S14a "$CG" 183 '## Verifying `rust-version`' "the Cargo Book's CI chapter has a section on verifying rust-version (cargo @ 98a09e7e)"
line_is S14b "$CG" 186 'it is important to verify the correctness of that field.' "the sentence revision 1 quoted, now asserted"
line_is S14c "$CG" 195 '  msrv:' "its example is a separate job"
line_is S14d "$CG" 196 '    runs-on: ubuntu-latest' "on one runner"
line_is S14e "$CG" 200 'cargo hack check --rust-version --workspace --all-targets --ignore-private' "running one check command, the reference command this decision names"
line_is S14f "$CG" 203 'A single platform is used as most projects are platform-agnostic' "the guide's own reason for one runner"
# shellcheck disable=SC2016  # backticks are markdown code spans inside quoted source text, not command substitutions
line_is S14g "$CG" 204 '`cargo check` is used as most issues contributors will run into are API availability and not behavior.' "and for check rather than the full test and lint list - the grounds the floor job now rests on"

# --- S20-S22: the py and ts precedents at the programme's source pins -------
miss=""
for j in changes lint typecheck import-boundaries test build-smoke docs toml-format ci-ok; do
  "$GREP" -qx "  $j:" "$S/py-ci.yml" || miss="$miss $j"
done
if [ -n "$miss" ]; then fail "S20a py ci.yml lacks job(s):$miss"; else pass "S20a py ci.yml at b08bccfb has jobs changes, lint, typecheck, import-boundaries, test, build-smoke, docs, toml-format, ci-ok"; fi
has S20b py-ci.yml '# Shell-based (same pattern as large-file-guard) - no third-party action.' "py's detector is a deliberate hand-rolled shell step"
has S20c py-ci.yml "          skip='^docs/|^assets/|^\\.vscode/|^\\.cursor/|^\\.windsurf|\\.md\$'" "and it is a SKIP-list (fail-closed), not an allow-list"
has S20d py-ci.yml "    if: needs.changes.outputs.code == 'true'" "with positive predicates"
if awk '/^  lint:$/{b=1;next} b&&/^  [a-z-]+:$/{exit} b' "$S/py-ci.yml" | "$GREP" -q 'needs:'; then
  fail "S20e py's lint job carries a needs edge"
else
  pass "S20e py's lint job carries no needs edge - it always runs, as this decision's hygiene job does"
fi
has S20f py-ci.yml '  merge_group:' "py triggers on merge_group"
miss=""
for j in lint-changes actionlint yamllint bandit codespell editorconfig-check; do
  "$GREP" -qx "  $j:" "$S/py-lint.yml" || miss="$miss $j"
done
if [ -n "$miss" ]; then fail "S21 py lint.yml lacks job(s):$miss"; else pass "S21 py lint.yml has lint-changes plus five tool jobs"; fi
NJ="$(awk '/^jobs:/{j=1;next} j&&/^  [a-z-]+:$/{n++} END{print n+0}' "$S/ts-ci.yml")"
if [ "$NJ" -eq 2 ] && "$GREP" -qx '  ci:' "$S/ts-ci.yml" && "$GREP" -qx '  bun-lane:' "$S/ts-ci.yml"; then
  pass "S22a ts ci.yml at cb1cbcb2 has exactly two jobs, ci and bun-lane - the prompt's 'single ci job' and the Codex leg's summary both omit the second"
else
  fail "S22a ts ci.yml has $NJ jobs, expected exactly ci and bun-lane"
fi
has S22b ts-ci.yml '    continue-on-error: true' "bun-lane is advisory (continue-on-error), so the gating shape is one job"
hasnt S22c ts-ci.yml 'needs:' "ts has no needs edge and therefore no detector"
hasnt S22d ts-ci.yml 'merge_group' "ts does not trigger on merge_group"

printf '\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
[ "$FAIL" -eq 0 ]
