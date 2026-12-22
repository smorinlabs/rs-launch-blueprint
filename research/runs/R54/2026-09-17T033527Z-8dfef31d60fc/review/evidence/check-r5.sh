#!/usr/bin/env bash
# R54 revision 5 — the NEW assertions added to answer the round-4 audits:
# review/audit-fable.r4.md (JF-2) and review/audit-claude.r4.md (EF-1 to EF-5).
#
# EF-1/EF-2: revision 4 claimed the empirical record "stays" 32 PASS, but
# check-r2.sh and check-r3.sh assert on DECISION.md's own title, so each fails its
# title needle (V30, E01) against any later revision. This script is the
# revision-5 record: it re-asserts every carried artifact by sha256 (group B),
# every revision-4 claim the empirical audit re-derived (group T), the JF-2
# repair (group N), the expected-failure logs of the older scripts (group R), the
# EF-3 registry state (Q01), the EF-4 re-fetched ruff manifest (U04r5), the five
# `- assumes` lines (P) and the revision-5 envelope (E).
#
# Like check-r3.sh, it carries its OWN title needle (E01), so it too is expected
# to fail E01 against any later revision.
#
# Each check asserts on CONTENT and prints one stable `PASS`/`FAIL`/`SKIP` line.
# `/usr/bin/grep` is invoked by absolute path and its version is printed beside
# every count. There is no network access and no git history is required.
# Nothing is written by this script; its caller redirects stdout to a log.

# shellcheck disable=SC2016  # the needles are literal quotations; `$` and backticks inside them must NOT expand.

set -u
set -o pipefail

GREP=/usr/bin/grep
GREPV="$(/usr/bin/grep --version | head -1)"
FAILURES=0
SKIPPED=0

EVIDENCE_DIR="$(cd "$(dirname "$0")" && pwd)"
SNAP="$EVIDENCE_DIR/snapshots"
REPO_ROOT="$(cd "$EVIDENCE_DIR/../../../../../.." && pwd)"
RUN_DIR="$(cd "$EVIDENCE_DIR/../.." && pwd)"
DEC="$RUN_DIR/review/DECISION.md"
RAW="$RUN_DIR/raw"
PROMPT="$RUN_DIR/inputs/prompt.md"
REG="$REPO_ROOT/docs/port/PARAMETERS.md"
R55_TOPIC="$REPO_ROOT/research/topics/55-config-error-tolerance/DECISION.md"
EXEC_JSON="$REPO_ROOT/research/EXECUTION.json"

pass() { echo "PASS $1 $2"; }
fail() { echo "FAIL $1 $2"; FAILURES=$((FAILURES + 1)); }
# Retained deliberately though unused: every check reads a tracked or run-local
# file, so `skipped=` is a measured 0 rather than a literal.
# shellcheck disable=SC2329
skip() { echo "SKIP $1 $2"; SKIPPED=$((SKIPPED + 1)); }

sha_of() { shasum -a 256 "$1" | awk '{print $1}'; }

# assert_contains <id> <file> <needle> <label>
assert_contains() {
  local id="$1" file="$2" needle="$3" label="$4" n
  if [ ! -s "$file" ]; then
    fail "$id" "$label (missing or empty input)"
    return
  fi
  n="$("$GREP" -c -F -- "$needle" "$file")"
  if [ "$n" -ge 1 ]; then
    pass "$id" "$label (/usr/bin/grep [$GREPV] -c -F matches=$n)"
  else
    fail "$id" "$label (/usr/bin/grep [$GREPV] -c -F matches=0)"
  fi
}

# assert_lines <id> <file> <first> <last> <needle> <label>
# The needle must occur within lines first..last (a cited line range).
assert_lines() {
  local id="$1" file="$2" a="$3" b="$4" needle="$5" label="$6" n
  if [ ! -s "$file" ]; then
    fail "$id" "$label (missing or empty input)"
    return
  fi
  n="$(awk -v a="$a" -v b="$b" 'NR>=a && NR<=b' "$file" | "$GREP" -c -F -- "$needle")"
  if [ "$n" -ge 1 ]; then
    pass "$id" "$label (:$a-$b, /usr/bin/grep [$GREPV] -c -F matches=$n)"
  else
    fail "$id" "$label (:$a-$b, /usr/bin/grep [$GREPV] -c -F matches=0)"
  fi
}

# assert_sha <id> <file> <expected> <label>
assert_sha() {
  local id="$1" file="$2" want="$3" label="$4" got
  if [ ! -f "$file" ]; then
    fail "$id" "$label (file absent)"
    return
  fi
  got="$(sha_of "$file")"
  if [ "$got" = "$want" ]; then
    pass "$id" "$label ($want)"
  else
    fail "$id" "$label (got $got, want $want)"
  fi
}

# assert_eq <id> <got> <want> <label>
assert_eq() {
  if [ "$2" = "$3" ]; then
    pass "$1" "$4 ($2)"
  else
    fail "$1" "$4 (got [$2], want [$3])"
  fi
}

echo "=== R54 revision 5 evidence checks (JF-2 round 4; EF-1 to EF-5) ==="
echo "repo-root  $REPO_ROOT"
echo "run-dir    ${RUN_DIR#"$REPO_ROOT"/}"
echo "grep       $GREP ($GREPV) — invoked by absolute path; its version is printed beside every count below"
echo "network    none, and no git history is required"
echo

# ---------------------------------------------------------------------------
# B — every revision-1 to revision-3 evidence artifact, and both revision snapshots.
# ---------------------------------------------------------------------------
EMPTY=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
assert_sha B01 "$EVIDENCE_DIR/check.sh" 7e22e8ffc7c4ae15b87c587250e6dc8914c18ab2273be2c14127a7bfa13a1894 'revision 1 check.sh is unchanged'
assert_sha B02 "$EVIDENCE_DIR/check.log" a1f676c92f523faeecd5c2cd6c6e088cbed968950ec4fa085909acc4a2a3a9de 'revision 1 check.log is unchanged'
assert_sha B03 "$EVIDENCE_DIR/check-rerun.log" a1f676c92f523faeecd5c2cd6c6e088cbed968950ec4fa085909acc4a2a3a9de 'revision 1 check-rerun.log is unchanged'
assert_sha B04 "$EVIDENCE_DIR/walkup_probe.rs" faa0e5de7bf4f42e21c09c07ea1f3084c92b51244869efd9ae6a02a0128ec094 'revision 1 walkup_probe.rs is unchanged'
assert_sha B05 "$EVIDENCE_DIR/shellcheck.log" "$EMPTY" 'revision 1 shellcheck.log is unchanged (empty)'
SNAPCOUNT="$(find "$SNAP" -type f | wc -l | tr -d ' ')"
SNAPDIGEST="$(cd "$SNAP" && shasum -a 256 -- * | sort | shasum -a 256 | awk '{print $1}')"
if [ "$SNAPCOUNT" = "13" ] && [ "$SNAPDIGEST" = "fa53d95ac8143ce41b223c2826f4ff366f82413063dbc0c0f5f2ec94c59878cf" ]; then
  pass B06 "all 13 revision-1 snapshots are unchanged (digest of the sorted sha256 manifest: $SNAPDIGEST)"
else
  fail B06 "snapshots moved (count=$SNAPCOUNT digest=$SNAPDIGEST)"
fi
assert_sha B07 "$EVIDENCE_DIR/check-r2.sh" 165bd08d38273c655ecce1c8be8eae6157e12a9995af230254955d6ae614fa62 'revision 2 check-r2.sh is unchanged'
assert_sha B08 "$EVIDENCE_DIR/check-r2.log" 41aea179be46dc5c1cd4072f365ef89bc86c08bcb4261190c5c25281a53dd5fc 'revision 2 check-r2.log is unchanged'
assert_sha B09 "$EVIDENCE_DIR/check-r2-archive.log" 3dcb5981dd114a11c7deae47e6b8966580857a2ae56fbce211bd4b5f39566102 'revision 2 check-r2-archive.log is unchanged'
assert_sha B10 "$EVIDENCE_DIR/r2-rerun.diff" "$EMPTY" 'revision 2 r2-rerun.diff is unchanged (empty)'
assert_sha B11 "$EVIDENCE_DIR/shellcheck-r2.log" "$EMPTY" 'revision 2 shellcheck-r2.log is unchanged (empty)'
assert_sha B12 "$EVIDENCE_DIR/check-r3.sh" 2ce86b58da13dcc6d5af975c1bdcc3b5166619009b6f4b30f44ff5b103a3bde1 'revision 3 check-r3.sh is unchanged'
assert_sha B13 "$EVIDENCE_DIR/check-r3.log" 4133eeffc1c100a847168f78f12b6ef6ce19bbae4f27091a931d19f275fe20e4 'revision 3 check-r3.log is unchanged'
assert_sha B14 "$EVIDENCE_DIR/check-r3-archive.log" ef49b3fa481cdd994a6e8eb4c51b48c706ffd591124ed200c30d2a2d334ffc9d 'revision 3 check-r3-archive.log is unchanged'
assert_sha B15 "$EVIDENCE_DIR/r3-rerun.diff" "$EMPTY" 'revision 3 r3-rerun.diff is unchanged (empty)'
assert_sha B16 "$EVIDENCE_DIR/shellcheck-r3.log" "$EMPTY" 'revision 3 shellcheck-r3.log is unchanged (empty)'
assert_sha B17 "$RUN_DIR/review/R54-r3-snapshot.md" 1348f6b314dbb938552f6aae844cb9d68b5b3b753151cc18f287cc291c96ef49 'R54-r3-snapshot.md is revision 3 as audited in round 3'
assert_sha B18 "$RUN_DIR/review/R54-r4-snapshot.md" 39318e59caa70241fd5b75aa3892fa5158a8146fdde3d440bf2a061e4c862f2c 'R54-r4-snapshot.md is revision 4 as audited in round 4'

# ---------------------------------------------------------------------------
# T — EF-1: the revision-4 claims, now executable.
# ---------------------------------------------------------------------------
assert_sha T01 "$RAW/muse.md" 7ce9c81ebb17e85e8240608acdc206af58c936d416c4dc4979015d08ad230fa6 'engine table: raw/muse.md'
assert_sha T02 "$RAW/opus.md" 7356d9d786122df6c27474ef4e8b4af112cccdd0a6c9161f2d62cbaa35070d8d 'engine table: raw/opus.md'
assert_sha T03 "$RAW/doxa.md" a414c72f8391972c902c48def851c3a97c1ae9c9138afddbfd3de328bc074f2b 'engine table: raw/doxa.md'
assert_sha T04 "$RAW/doxa.normalized.md" b79e8db77b294eefdcba4bb4d3dc7f74b8008a47c4c11496b69fb716b06eec5e 'engine table: raw/doxa.normalized.md'
assert_sha T05 "$RAW/doxa-openai.normalized.md" ff2d29891039ff6d880931c5ea69e5ef80071817f8c12bac8ec21e170727a32d 'engine table: raw/doxa-openai.normalized.md'
assert_sha T06 "$RAW/doxa-perplexity.normalized.md" b42d668cedf9fe0b6fa6055d803147e1e59fe2abb983f70a8d570ee20d5f9744 'engine table: raw/doxa-perplexity.normalized.md'
assert_sha T07 "$RAW/doxa-gemini.normalized.md" 58521eb96f646f2ff3a7ad62190b0dc179e2b9731578b21f74cdda3c2696a693 'engine table: raw/doxa-gemini.normalized.md'
assert_eq T08 "$(tr -d '[:space:]' < "$RAW/codex-exit.txt")" "1" 'raw/codex-exit.txt records the Codex exit status'
MUSE_OP="$RUN_DIR/operations/muse.json"
assert_eq T09 "$(jq -r '.state' "$MUSE_OP")" "succeeded" 'operations/muse.json state'
assert_eq T10 "$(jq -r '.model' "$MUSE_OP")" "muse-spark" 'operations/muse.json model'
assert_eq T11 "$(jq -r '.collected_at[0:10]' "$MUSE_OP")" "2026-09-22" 'operations/muse.json collection date'
assert_eq T12 "$(sed -n 26p "$PROMPT")" "- engines: muse, opus, doxa" 'inputs/prompt.md:26 is the engines line'
assert_lines T13 "$PROMPT" 73 73 'This item substitutes Muse (Meta) for Codex under the `engine_overrides` pilot; its mirrored `- engines:` line is authoritative' 'inputs/prompt.md:73 carries the quoted pilot sentence'
assert_eq T14 "$(jq -c '.engine_overrides.R54' "$EXEC_JSON") $(jq -c '.items.R54.engines' "$EXEC_JSON")" '["muse","opus","doxa"] ["muse","opus","doxa"]' 'research/EXECUTION.json engine_overrides.R54 and items.R54.engines'
assert_lines T15 "$RAW/muse.md" 125 127 'rejected as two crates where one plus ten lines suffices' 'Muse :125-127 rejects etcetera+xdg (J3 agreement)'
assert_lines T16 "$RAW/muse.md" 180 184 'and ruff (project' 'Muse :180-184 answers LOW with Cargo and ruff'
assert_lines T17 "$RAW/muse.md" 195 197 'No `BASELINE-REVIEW:` finding' 'Muse :195-197 raises no BASELINE-REVIEW line'
assert_lines T18 "$RAW/muse.md" 312 315 '`etcetera = "0.11.0"` in the library crate' 'Muse :312-315 places etcetera in the library crate (Disagreement 9)'
assert_lines T19 "$RAW/muse.md" 503 503 'stop after the first directory containing `.git` or a workspace' 'Muse :503 unqualified marker stop (Disagreement 8)'
assert_lines T20 "$RAW/opus.md" 919 920 'R5.7 `--show-origin`' 'Opus :919-920 names a future R5.7 --show-origin (Disagreement 10)'
assert_lines T21 "$RAW/doxa-openai.normalized.md" 27 27 'No maintained published Rust template was found' 'Doxa/OpenAI :27 answers the LOW question'
assert_lines T22 "$SNAP/cli-design-standard-f9de0437.md" 335 336 '**SHOULD** offer `--show-origin`' 'standard :335-336 is R5.7 with both SHOULDs'

# ---------------------------------------------------------------------------
# N — JF-2 (round 4): the invalid-values acceptance criterion.
# ---------------------------------------------------------------------------
assert_lines N01 "$PROMPT" 35 35 'missing files and invalid values without silently reducing the example to a single configuration tier' 'inputs/prompt.md:35 is the HIGH invalid-values clause'
assert_sha N02 "$R55_TOPIC" 5d358c1fda2a5ff2782b916f3ca81cf52bbbafd75748774b114345c72a6edd9b 'published R55 equals the run pin check.sh D00b hashed'
assert_lines N03 "$R55_TOPIC" 398 399 '4. A corrupt *discovered* layer exits `0`, emits one warning naming that file, and' 'R55 criterion 4 at :398-399'
assert_lines N04 "$R55_TOPIC" 400 403 '5. One invalid leaf in any layer exits `0`, emits one warning naming that file and' 'R55 criterion 5 at :400-403'
AC12="$("$GREP" -E '^\| AC12 \|' "$DEC")"
if [ -n "$AC12" ] \
  && printf '%s\n' "$AC12" | "$GREP" -q -F '(R55 criterion 4)' \
  && printf '%s\n' "$AC12" | "$GREP" -q -F '(R55 criterion 5)' \
  && printf '%s\n' "$AC12" | "$GREP" -q -F 'resolves to the **user** tier' \
  && printf '%s\n' "$AC12" | "$GREP" -q -F 'project, user and system files all present'; then
  pass N05 "AC12 is a table row citing R55 criteria 4 and 5, falling back to the user tier, with all three tiers populated"
else
  fail N05 "AC12 row missing or incomplete"
fi

# ---------------------------------------------------------------------------
# R — EF-2: the older scripts, rerun against revision 5, fail only their title needles.
# ---------------------------------------------------------------------------
for spec in "R01:check-r2-on-r5.log:V30" "R03:check-r3-on-r5.log:E01"; do
  id="${spec%%:*}"; rest="${spec#*:}"; log="${rest%%:*}"; want="${rest##*:}"
  f="$EVIDENCE_DIR/$log"
  if [ ! -s "$f" ]; then
    fail "$id" "$log missing"
    fail "R0$(( ${id#R0} + 1 ))" "$log missing"
    continue
  fi
  nfail="$("$GREP" -c -E '^ *FAIL ' "$f")"
  which="$("$GREP" -E '^ *FAIL ' "$f" | awk '{print $2}' | tr '\n' ' ')"
  assert_eq "$id" "$nfail $which" "1 $want " "$log carries exactly one FAIL, the title needle"
  nskip="$("$GREP" -c -E '^ *SKIP ' "$f")"
  assert_eq "R0$(( ${id#R0} + 1 ))" "$nskip" "0" "$log carries no SKIP"
done

# ---------------------------------------------------------------------------
# Q — EF-3: the run input and the registry differ in exactly one row, ci-job-structure.
# ---------------------------------------------------------------------------
QROWS="$(diff "$REG" "$RUN_DIR/inputs/PARAMETERS.md" | "$GREP" -E '^[<>] \| ' | awk -F' \\| ' '{print $2}' | sort -u | tr '\n' ' ')"
assert_eq Q01 "$QROWS" "ci-job-structure " 'inputs/PARAMETERS.md and docs/port/PARAMETERS.md differ only in the ci-job-structure row (R11, not consumed)'

# ---------------------------------------------------------------------------
# U — EF-4: the re-fetched ruff manifest, loosened needle.
# ---------------------------------------------------------------------------
assert_contains U04r5 "$EVIDENCE_DIR/snapshots-r5/ruff-Cargo.toml" 'etcetera = { version = "0.11.0"' 'ruff still depends on etcetera 0.11.0 (re-fetched 2026-09-27, loosened needle)'

# ---------------------------------------------------------------------------
# P — the five `- assumes` lines, re-asserted.
# ---------------------------------------------------------------------------
i=0
for param in msrv-policy rust-edition target-os-matrix license error-taxonomy-exit-codes; do
  i=$((i + 1))
  want="$(awk -F' \\| ' -v p="$param" '$0 ~ "^\\| " p " \\|" {print $4}' "$REG")"
  got="$(awk -v p="$param" 'index($0, "- assumes " p " = ") == 1 {print substr($0, length("- assumes " p " = ") + 1)}' "$DEC")"
  if [ -n "$want" ] && [ "$want" = "$got" ]; then
    pass "P0$i" "- assumes $param unchanged and byte-identical to docs/port/PARAMETERS.md (${#want} bytes)"
  else
    fail "P0$i" "- assumes $param differs (registry ${#want} bytes, decision ${#got} bytes)"
  fi
done

# ---------------------------------------------------------------------------
# E — the revision-5 envelope.
# ---------------------------------------------------------------------------
assert_contains E01 "$DEC" '# 2026-09-27 — R54 — config-discovery-tiers (bundle, Deep) — decision (revision 5)' 'the decision is retitled to revision 5, date first'
assert_contains E02 "$DEC" '**Revision note (revision 5).**' 'the revision note is present'
NAMES_OK=1
for f in '**JF-2** (judgment' '**EF-1**' '**EF-2**' '**EF-3**' '**EF-4**' '**EF-5**'; do
  "$GREP" -q -F -- "$f" "$DEC" || NAMES_OK=0
done
assert_eq E03 "$NAMES_OK" "1" 'the revision note names JF-2 (round 4) and EF-1 to EF-5'
assert_contains E04 "$DEC" '**Revision 5**, 2026-09-27:' 'the revision history is extended'
SUPER_N="$("$GREP" -c -E '^## Supersedes' "$DEC")"
assert_eq E05 "$SUPER_N" "0" 'no "## Supersedes" heading — this item is unpublished'
H2S="$("$GREP" -c -E '^## (Decision|Parameters|Empirical check|Engines)$' "$DEC")"
H2X="$("$GREP" -c -E '^## ' "$DEC")"
assert_eq E06 "$H2S $H2X" "4 4" 'the H2 set is exactly Decision, Parameters, Empirical check, Engines (matched total)'
UNSCOPED="$("$GREP" -c -E '^\./check-r[23]\.sh > check-r[23]\.log 2>&1 +# →' "$DEC")"
assert_eq E07 "$UNSCOPED" "0" 'no unscoped check-r2/check-r3 result line remains in a code block (EF-2)'

echo
echo "failures=$FAILURES skipped=$SKIPPED"
if [ "$FAILURES" -ne 0 ]; then
  exit 1
fi
exit 0
