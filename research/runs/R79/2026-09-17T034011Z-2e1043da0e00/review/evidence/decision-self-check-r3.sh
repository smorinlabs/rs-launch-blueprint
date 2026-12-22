#!/usr/bin/env bash
# R79 prometheus-metrics, revision 3 -- the decision self-check an auditor reruns.
#
# It carries every check of both earlier self-checks, which stay unedited
# beside it as the records of their runs:
#   - decision-self-check.sh (revision 1): the raw-report identity and count,
#     the raw-answer validator, the decision shape, gate 1, the parameter
#     byte-comparison, every measured figure cross-checked with its log, the
#     promtool record, hygiene, the User-Agent check and the F326 line check.
#     Each block is ported below and retargeted where revision 3 moved a fact
#     (two raw reports now; the revision-3 logs for the revision-3 figures).
#   - rest-conformance-r2.sh (revision 2): every REST block, copied with two
#     marked edits (see "PORT EDIT" below).
# It replaces the revision-2 digest loop, which printed digests and asserted
# nothing, with a literal-sha256 assertion for every revision-1 and revision-2
# artifact (audit-claude EA-4). It then checks revision 3's own claims: each
# script count in the decision's table against its log's summary, the quoted
# module against the file the probes compiled, the F1/F3/F4 results, the Muse
# leg, the substitution authority, the input-prompt freshness chain, and every
# cross-item and py-pin line citation the decision makes.
#
# The repository root is found by walking up from $0, never from the working
# directory. `git` is used only to read the two sibling clones and, when a .git
# is present, the committed R77 revision; each such check is a NAMED skip when
# its source is absent. Every line that can differ between honest reruns begins
# `volatile:`.
#
# Exits non-zero if any check FAILs. Every SKIP is named.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
review="$(cd "$here/.." && pwd)"
run="$(cd "$review/.." && pwd)"
# run -> R79 -> runs -> research -> repository root
root="$(cd "$run/../../../.." && pwd)"

DECISION="$review/DECISION.md"
RAW="$run/raw/opus.md"
RAW_SHA=c1d02b81cd0929881f66c7810af782496a84f73a8f45472e86e773a0300145ac
MUSE="$run/raw/muse.md"
MUSE_SHA=15529e48b13cf58728a187a459183276240ad79074530e818972af31f056c378
R2_SNAPSHOT="$review/R79-r2-snapshot.md"
R2_SHA=1551c96d483f7be26ca0d50d1df2caa32d4542ccf66e0423ad40e5827ae2e215
REGISTRY="$root/docs/port/PARAMETERS.md"
INDEX="$root/research/CLAUDE.md"
COMMONALITY="$root/docs/port/COMMONALITY.md"
OWNER_REVIEW="$root/docs/port/OWNER-REVIEW.md"
GATE1='inapplicable — owner ruling 2026-09-12 (Q7.B): licence compatibility is not evaluated for any dependency or tool'

STD_REPO=/Users/stevemorin/c/rest-standards
STD_BLOB=71bd813c1cf61286586b4ee41ed83ff065e5c8d9
STD_COMMIT=0850d43e45d919ef5e37f7174c4212b46013c49f
SNAPSHOT="$here/snapshots/rest-standard-rules.txt"

PY_REPO=/Users/stevemorin/c/py-launch-blueprint
PY_PIN=b08bccfb55d05f15e46a83b52c5660b1881d19f5

GREP=/usr/bin/grep

pass_count=0
fail_count=0
skip_count=0

pass() { pass_count=$((pass_count + 1)); printf 'PASS  %s\n' "$*"; }
fail() { fail_count=$((fail_count + 1)); printf 'FAIL  %s\n' "$*"; }
skip() { skip_count=$((skip_count + 1)); printf 'SKIP  %s\n' "$*"; }

summary_and_exit() {
  echo
  echo "== summary =="
  printf 'PASS=%s FAIL=%s SKIP=%s TOTAL=%s\n' \
    "$pass_count" "$fail_count" "$skip_count" "$((pass_count + fail_count + skip_count))"
  if [ "$fail_count" -ne 0 ]; then
    exit 1
  fi
  exit 0
}

scratch="$(mktemp -d "${TMPDIR:-/tmp}/rslb-r79-selfcheck-r3.XXXXXX")"
# shellcheck disable=SC2329  # invoked indirectly by the EXIT trap below
cleanup() { rm -rf "$scratch"; }
trap cleanup EXIT

echo "== environment (header: every line here differs between hosts and runs) =="
printf 'volatile: date-utc %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'volatile: repository root resolved by walking up from the script path: %s\n' "$root"
if [ -e "$root/.git" ]; then
  if [ -d "$root/.git" ]; then
    printf 'volatile: context: a git checkout (.git is a directory)\n'
  else
    printf 'volatile: context: a git worktree (.git is a FILE, which is why the test is -e and not -d)\n'
  fi
else
  printf 'volatile: context: no .git present -- a clean extraction\n'
fi
printf 'volatile: %s\n' "$("$GREP" --version | head -1)"
echo

for required in "$DECISION" "$RAW" "$MUSE" "$REGISTRY" "$INDEX"; do
  if [ -f "$required" ]; then
    pass "required input present: ${required#"$root"/}"
  else
    fail "required input MISSING: ${required#"$root"/}"
  fi
done
if [ ! -f "$DECISION" ] || [ ! -f "$REGISTRY" ]; then
  summary_and_exit
fi
echo

# ============== revision-1 and revision-2 artifacts, asserted at literal sha256 ==
echo "== every revision-1 and revision-2 artifact, asserted against a literal sha256 =="
# <path relative to review/>|<sha256 at the revision that wrote it>
emit_pinned() {
  cat <<'PINS'
evidence/cargo-probes.sh|7b3f8c7a9bcf162fdb28585defa2a97a67752dc935681ee7f5b32899628726bb
evidence/cargo-probes.log|3c774ff4709a09471e6afc30f9c7d6dd56a2cfc7854d77225a283950daf7340e
evidence/crate-sources.sh|b37596e6b2b081a5e7348038a89b6da8697ac17fadcfa94e31fac5edfc0b420f
evidence/crate-sources.log|b56b02d940d228b62ff0a951dba22cbd70e0fc0d92fa99426ccbe8113619a231
evidence/github-api.sh|07996833b0966e2b9c5e53cfbdbafce2a6ab63894c8fb83172bdecf98cbd6e50
evidence/github-api.log|63280348c28287f30a8e85d4e93041712028c98c78d14b48e97a83abdbcdb31d
evidence/decision-self-check.sh|78d65e0318d3ed52626a3216295fae24a006c3318307f350b8ca5f6d02a91868
evidence/decision-self-check.log|660fc83c71092129ad5e82b6ee538594d5eeb847344d0a9111706052b8d88b01
evidence/scrape-sample.txt|46a110a43794c8c70974ab72de4ce27533ec97867e26c90b2d8d40947a6e1bec
evidence/rest-conformance-r2.sh|e5ce8bf322647a78745fb385316b7c33240bf050ceaa0c4ae77f1de4f8b559f1
evidence/rest-conformance-r2.log|3e837de6cc32700de6b448c7af80e45a7a6b8be51f8682cd66319aca1c758731
evidence/snapshots/rest-standard-rules.txt|c25c0ac19c222cdda1f385843bac616e00d06f41c2a2f5a6c1403009c0145e65
evidence/snapshots/autometrics.registry.json|ddd9e988bbf7b02199d187149c57721feffe63a906636be4f43f022b960c8843
evidence/snapshots/axum-otel-metrics.registry.json|d974c0e7e4c6acf71efea096b613f94f15081ec14e9ec9175862d69279233640
evidence/snapshots/axum-prometheus.registry.json|501143a79ec3f0942d13f718d3b86beec44ed990d62fe61c08732bdfe7e9fa45
evidence/snapshots/measured.registry.json|46ade5290641bacc70bb8def9f52324938446599eef3ce290d889bbdb15d16d5
evidence/snapshots/metrics-exporter-prometheus.registry.json|bccd6c8080202bd1eec6b910afea5ffaaf745308ac378e7113b9033e57a0df8a
evidence/snapshots/metrics-rs__metrics.github.json|27fa632b9a2d84dbc8968d34e6d2f29b2f4b7cdc71bd8244ff33d9ca5d78f33d
evidence/snapshots/metrics.registry.json|750927d9cfa76363d43d5e7fb894d74cb3fc7179583bbfae5c4ef6f535f6ba1c
evidence/snapshots/open-telemetry__opentelemetry-rust.github.json|52873505d32b07b73a20c52c8532d63a11f6560990bae17b8bfe9b5efebd2d9f
evidence/snapshots/opentelemetry-prometheus.registry.json|18d8c0392b37becd8df51edf60fa72e6b2e57aa4e1ed6247e1c8c4dddbd6fa7a
evidence/snapshots/prometheus__client_rust.github.json|e3b8788522d75a53f8e0335ae9b2673416dea3136aee5dae5b4f51b6b37b93f2
evidence/snapshots/prometheus-client.registry.json|dfbbea245957ca0133df155cc3178e7cfd8314b190186b3e6f02185152c55e70
evidence/snapshots/prometheus.registry.json|25d16ea185e62ca03c564756bc5293c8ad6a09262dccab92938a51621a8f0ee2
evidence/snapshots/Ptrskay3__axum-prometheus.github.json|9c1dfe74c86d31c912f77f2ee09838ec369da8d8b83abb6473de0e1f19b41d77
evidence/snapshots/tikv__rust-prometheus.github.json|6c4dec558d191fae6df9a51c6b1b051e7157cc106b4cd2d0c299de762ecf895d
evidence/locks/baseA-default.lock|3c96ae66083c0d32ce44d8d8418363195ea0e9ddea1f2d7c20670ae0620b89fe
evidence/locks/baseA-nodefault.lock|94d63402f7cad6b7fa5e93442c5efcebe9c64fd1f812bf83ca4f028a1cde620e
evidence/locks/baseB.lock|8db61dbf9da9e9a7dac0c589b97e63e34c520621749386301cca5c832112af46
evidence/locks/baseC.lock|bb5697e1bbf65fd9a167a12e76f533b6ac2a67f48b30ed1e68da5b3be15d19ba
R79-r2-snapshot.md|1551c96d483f7be26ca0d50d1df2caa32d4542ccf66e0423ad40e5827ae2e215
PINS
}
while IFS='|' read -r rel want; do
  [ -n "$rel" ] || continue
  if [ ! -f "$review/$rel" ]; then
    fail "pinned artifact missing: review/$rel"
    continue
  fi
  got="$(shasum -a 256 "$review/$rel" | awk '{print $1}')"
  if [ "$got" = "$want" ]; then
    pass "review/$rel equals its pinned sha256 ${want:0:16}..."
  else
    fail "review/$rel sha256 is $got, not the pinned $want"
  fi
done < <(emit_pinned)
lock_count="$(find "$here/locks" -maxdepth 1 -name '*.lock' 2>/dev/null | wc -l | tr -d ' ')"
snap_count="$(find "$here/snapshots" -maxdepth 1 -name '*.json' 2>/dev/null | wc -l | tr -d ' ')"
if [ "$lock_count" = "4" ] && [ "$snap_count" = "14" ]; then
  pass "locks/ holds exactly the four revision-1 lockfiles and snapshots/ the fourteen JSON snapshots"
else
  fail "locks/ holds $lock_count lockfiles and snapshots/ $snap_count JSON snapshots, not 4 and 14"
fi
if [ -f "$R2_SNAPSHOT" ] && [ "$(shasum -a 256 "$R2_SNAPSHOT" | awk '{print $1}')" = "$R2_SHA" ] \
   && "$GREP" -qF "$R2_SHA" "$DECISION"; then
  pass "the decision's revision note names the revision-2 sha256 the snapshot is pinned at"
else
  fail "the decision does not name the revision-2 sha256 $R2_SHA"
fi
# The superseded scripts must still be the ones their revisions wrote.
if "$GREP" -q 'decision (revision 1)' "$here/decision-self-check.sh" \
   && "$GREP" -q 'decision (revision 2)' "$here/rest-conformance-r2.sh"; then
  pass "decision-self-check.sh still asserts revision 1's H1 and rest-conformance-r2.sh revision 2's: both unedited"
else
  fail "a superseded self-check no longer asserts its own revision's H1 -- it was edited"
fi
echo

# ==================================================== the two engine reports ==
echo "== the engine reports this decision synthesizes =="
raw_actual="$(shasum -a 256 "$RAW" | awk '{print $1}')"
if [ "$raw_actual" = "$RAW_SHA" ]; then
  pass "raw/opus.md matches its collected sha256 ${RAW_SHA:0:16}..."
else
  fail "raw/opus.md sha256 is $raw_actual, not $RAW_SHA"
fi
if [ -f "$run/raw/opus-$RAW_SHA.md" ]; then
  if cmp -s "$RAW" "$run/raw/opus-$RAW_SHA.md"; then
    pass "raw/opus.md is byte-identical to its content-addressed twin"
  else
    fail "raw/opus.md differs from its content-addressed twin"
  fi
else
  skip "content-addressed twin comparison (raw/opus-<sha>.md is not present in this extraction)"
fi
muse_actual="$(shasum -a 256 "$MUSE" | awk '{print $1}')"
if [ "$muse_actual" = "$MUSE_SHA" ]; then
  pass "raw/muse.md is the exact file this decision adjudicates (${MUSE_SHA:0:16}...)"
else
  fail "raw/muse.md sha256 is $muse_actual, not the $MUSE_SHA this decision adjudicates"
fi
if "$GREP" -qF "$MUSE_SHA" "$DECISION" && "$GREP" -qF "$RAW_SHA" "$DECISION"; then
  pass "## Engines names both report hashes"
else
  fail "the decision does not name both report hashes"
fi
raw_report_count="$(find "$run/raw" -maxdepth 1 -name '*.md' ! -name "*-$RAW_SHA.md" | wc -l | tr -d ' ')"
if [ "$raw_report_count" = "2" ] && [ -f "$run/raw/opus.md" ] && [ -f "$run/raw/muse.md" ]; then
  pass "exactly two non-content-addressed engine reports are present: muse.md and opus.md"
else
  fail "the raw/ directory holds $raw_report_count engine reports, not muse.md and opus.md"
fi
for report in "$RAW" "$MUSE"; do
  name="raw/${report##*/}"
  if python3 - "$report" <<'PY' > "$scratch/answer.txt" 2>&1
import sys, pathlib
scripts = pathlib.Path(sys.argv[1]).resolve().parents[5] / "scripts"
sys.path.insert(0, str(scripts))
from research_validation import validate_answer_text
errors = validate_answer_text(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), "crate")
for line in errors:
    print(line)
sys.exit(1 if errors else 0)
PY
  then
    pass "validate_answer_text($name, \"crate\") returns no diagnostics"
  else
    if "$GREP" -q "ModuleNotFoundError\|No module named" "$scratch/answer.txt"; then
      skip "validate_answer_text($name) (scripts/research_validation.py is not importable from this extraction)"
    else
      fail "validate_answer_text($name, \"crate\") reported diagnostics"
    fi
    sed 's/^/    /' "$scratch/answer.txt"
  fi
done
echo

# ========================== engine substitution and input-prompt freshness ====
echo "== engine-substitution authority and input freshness (read-only) =="
PROMPT_LIVE="$root/research/topics/79-prometheus-metrics/prompts/prometheus-metrics.prompt.md"
PROMPT_RUN="$run/inputs/prompt.md"
MANIFEST="$run/manifest.json"
if [ -f "$PROMPT_LIVE" ] && [ -f "$PROMPT_RUN" ] && [ -f "$MANIFEST" ]; then
  live_sha="$(shasum -a 256 "$PROMPT_LIVE" | awk '{print $1}')"
  run_sha="$(shasum -a 256 "$PROMPT_RUN" | awk '{print $1}')"
  manifest_sha="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["input_hashes"]["prompt"])' "$MANIFEST")"
  if [ "$live_sha" = "$run_sha" ] && [ "$run_sha" = "$manifest_sha" ]; then
    pass "inputs/prompt.md, the live prompt and manifest input_hashes.prompt are one sha256 (${run_sha:0:16}...)"
  else
    fail "prompt hashes disagree: live $live_sha, run $run_sha, manifest $manifest_sha"
  fi
  if "$GREP" -qF "$run_sha" "$DECISION"; then
    pass "the decision names that prompt sha256"
  else
    fail "the decision does not name the prompt sha256 $run_sha"
  fi
  if "$GREP" -qx -- '- engines: muse, opus' "$PROMPT_RUN"; then
    pass "the run's prompt reads '- engines: muse, opus'"
  else
    fail "the run's prompt does not read '- engines: muse, opus'"
  fi
  required="$(python3 -c 'import json,sys; print(",".join(json.load(open(sys.argv[1]))["required_engines"]))' "$MANIFEST")"
  if [ "$required" = "muse,opus" ]; then
    pass "manifest.json required_engines is [muse, opus]"
  else
    fail "manifest.json required_engines is [$required]"
  fi
  if "$GREP" -qF 'bulk substitution (owner decision Q5.A 2026-09-21)' "$MANIFEST"; then
    pass "manifest.json records the codex-to-muse migration under owner decision Q5.A"
  else
    fail "manifest.json does not record the Q5.A migration the decision cites"
  fi
  muse_state="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["operations"]["muse"]["state"])' "$MANIFEST")"
  printf 'volatile: manifest.json operations.muse.state = %s\n' "$muse_state"
  if [ "$muse_state" = "succeeded" ]; then
    pass "the Muse leg is collected in manifest.json"
  else
    pass "the Muse leg is not yet collected ($muse_state), and the decision records that registration gap"
    if ! "$GREP" -qF 'Registration gap' "$DECISION"; then
      fail "the Muse leg is uncollected and the decision does not record the registration gap"
    fi
  fi
else
  skip "the prompt-freshness chain (a prompt copy or manifest.json is not present in this extraction)"
fi
EXECUTION="$root/research/EXECUTION.json"
if [ -f "$EXECUTION" ]; then
  over="$(python3 -c 'import json,sys; print(",".join(json.load(open(sys.argv[1]))["engine_overrides"]["R79"]))' "$EXECUTION")"
  if [ "$over" = "muse,opus" ]; then
    pass "research/EXECUTION.json engine_overrides.R79 is [muse, opus]"
  else
    fail "research/EXECUTION.json engine_overrides.R79 is [$over]"
  fi
else
  skip "the engine_overrides check (research/EXECUTION.json is not present in this extraction)"
fi
RUNBOOK="$root/research/RUNBOOK.md"
if [ -f "$RUNBOOK" ]; then
  if awk '/^## 2\./,/^## 3\./' "$RUNBOOK" | tr '\n' ' ' | "$GREP" -qE 'R76, R77, R79, R80' \
     && awk '/^## 2\./,/^## 3\./' "$RUNBOOK" | "$GREP" -qF 'Q17.A (2026-09-27)'; then
    pass "RUNBOOK.md section 2 names R79 in the bulk substitution set and records Q17.A"
  else
    fail "RUNBOOK.md section 2 no longer names R79 in the bulk set, or no longer records Q17.A"
  fi
  if awk '/^## 2\./,/^## 3\./' "$RUNBOOK" | tr '\n' ' ' | sed 's/.*extends the substitution to//' \
       | sed 's/(muse+opus.*//' | "$GREP" -qE 'R79([^0-9]|$)'; then
    fail "Q17.A's list now includes R79; the decision says it does not"
  else
    pass "Q17.A's own list does not include R79, as the decision states"
  fi
else
  skip "the RUNBOOK substitution checks (research/RUNBOOK.md is not present in this extraction)"
fi
echo

# ============================================================ decision shape ==
echo "== decision shape (revision 1's block, retargeted to revision 3) =="
expected_h1='# 2026-09-18 — R79 — prometheus-metrics (crate, Focused) — decision (revision 3)'
actual_h1="$(head -1 "$DECISION")"
if [ "$actual_h1" = "$expected_h1" ]; then
  pass "H1 is the date-first revision-3 form"
else
  fail "H1 is '$actual_h1', not '$expected_h1'"
fi
"$GREP" -n '^## ' "$DECISION" > "$scratch/h2.txt" || true
sed 's/^/    /' "$scratch/h2.txt"
h2_list="$(awk -F'^[0-9]+:## ' '{print $2}' "$scratch/h2.txt" | paste -sd'|' -)"
if [ "$h2_list" = "Decision|Parameters|Empirical check|Engines" ]; then
  pass "H2 sections are exactly Decision, Parameters, Empirical check, Engines, in order"
else
  fail "H2 sections are '$h2_list'"
fi
if "$GREP" -q '^## Supersedes' "$DECISION"; then
  fail "no revision of this decision has been published, so there must be no '## Supersedes'"
else
  pass "no '## Supersedes' section, as no revision has been published"
fi
h3_principles="$("$GREP" -c '^### Principles and implementation$' "$DECISION" || true)"
if [ "$h3_principles" = "1" ]; then
  pass "exactly one '### Principles and implementation' H3"
else
  fail "found $h3_principles '### Principles and implementation' headings, expected exactly 1"
fi
principles_line="$("$GREP" -n '^### Principles and implementation$' "$DECISION" | head -1 | cut -d: -f1)"
parameters_line="$("$GREP" -n '^## Parameters$' "$DECISION" | head -1 | cut -d: -f1)"
if [ -n "$principles_line" ] && [ -n "$parameters_line" ] && [ "$principles_line" -lt "$parameters_line" ]; then
  pass "'### Principles and implementation' sits inside '## Decision' (line $principles_line < $parameters_line)"
else
  fail "'### Principles and implementation' is not inside '## Decision'"
fi
reverify_n="$("$GREP" -c '^re-verify:' "$DECISION" || true)"
if [ "$reverify_n" = "1" ]; then
  pass "exactly one line begins 're-verify:'"
else
  fail "found $reverify_n lines beginning 're-verify:', expected exactly 1"
fi
reverify_line="$("$GREP" -n '^re-verify:' "$DECISION" | head -1 | cut -d: -f1)"
last_decision_line="$(awk -v stop="$parameters_line" 'NR < stop && NF { n = NR } END { print n }' "$DECISION")"
if [ "$reverify_line" = "$last_decision_line" ]; then
  pass "the re-verify line is the final content line of '## Decision' (line $reverify_line)"
else
  fail "the final content line of '## Decision' is $last_decision_line, not the re-verify line at $reverify_line"
fi
if sed -n "${reverify_line}p" "$DECISION" | "$GREP" -qF "$STD_BLOB" \
   && sed -n "${reverify_line}p" "$DECISION" | "$GREP" -qF "$MUSE_SHA" \
   && sed -n "${reverify_line}p" "$DECISION" | "$GREP" -qF 'BASELINE-REVIEW: F326'; then
  pass "the re-verify line triggers on the standard's blob, the Muse leg's hash and the BASELINE-REVIEW ruling"
else
  fail "the re-verify line lacks a trigger on the standard's blob, the Muse hash or BASELINE-REVIEW: F326"
fi
if "$GREP" -q 'proposal validated in the implementation phase' "$DECISION"; then
  pass "'## Decision' records that this is a proposal validated in the implementation phase"
else
  fail "'## Decision' does not record the 2026-09-10 proposal-validated-in-P03 ruling"
fi
if "$GREP" -qE '^`BASELINE-REVIEW: F326 — ' "$DECISION"; then
  pass "a 'BASELINE-REVIEW: F326' line is raised (audit-fable F3)"
else
  fail "no 'BASELINE-REVIEW: F326' line is raised"
fi
if python3 - "$DECISION" <<'DECISION_SHAPE' > "$scratch/decision-shape.txt" 2>&1
import sys, pathlib
path = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(path.parents[5] / "scripts"))
import research_validation as rv
text = path.read_text(encoding="utf-8")
triggers = [l.strip() for l in text.splitlines() if l.strip().startswith("re-verify:")]
if len(triggers) != 1:
    print("expected exactly one re-verify line, found %d" % len(triggers))
    sys.exit(1)
errors = []
rv._validate_decision_text(text, "R79", {"reverify": triggers[0][len("re-verify: "):]}, errors)
for line in errors:
    print(line)
sys.exit(1 if errors else 0)
DECISION_SHAPE
then
  pass "_validate_decision_text(DECISION.md, \"R79\") returns no diagnostics"
else
  if "$GREP" -q "ModuleNotFoundError\|No module named" "$scratch/decision-shape.txt"; then
    skip "_validate_decision_text (scripts/research_validation.py is not importable from this extraction)"
  else
    fail "_validate_decision_text(DECISION.md, \"R79\") reported diagnostics"
  fi
  sed 's/^/    /' "$scratch/decision-shape.txt"
fi
echo

# ========================================================== the licence gate ==
echo "== fitness gate 1, under owner ruling 2026-09-12 (Q7.B) =="
if "$GREP" -qF "$GATE1" "$DECISION"; then
  pass "the exact gate-1 'inapplicable' string is recorded"
else
  fail "the exact gate-1 'inapplicable' string is missing"
fi
"$GREP" -niE 'licen|MIT|Apache|GPL|copyleft|permissive|patent grant|gate 1' "$DECISION" \
  > "$scratch/licence-lines.txt" || true
printf 'lines carrying a licence subject: %s\n' "$(wc -l < "$scratch/licence-lines.txt" | tr -d ' ')"
if "$GREP" -niE '(licen[cs]e[^|]*(—|-) *pass)|(gate 1[^|]*pass)|(licen[cs]e compatible[^|]*pass)' "$DECISION" \
     > "$scratch/gate1-verdicts.txt"; then
  fail "a gate-1 PASS verdict survives; the ruling strikes the gate rather than passing it"
  sed 's/^/    /' "$scratch/gate1-verdicts.txt"
else
  pass "no line asserts a gate-1 pass verdict anywhere in the decision"
fi
if "$GREP" -q '^- assumes license = MIT OR Apache-2.0$' "$DECISION"; then
  pass "the fixed 'license' parameter line survives the ruling, as it must"
else
  fail "the fixed 'license' parameter line is missing"
fi
echo

# ================================================================ parameters ==
echo "== parameter lines, byte-compared with docs/port/PARAMETERS.md =="
awk -F'|' 'NF >= 6 {
  name = $2; gsub(/^[ \t]+|[ \t]+$/, "", name)
  value = $5; gsub(/^[ \t]+|[ \t]+$/, "", value)
  if (name ~ /^[a-z0-9-]+$/ && name != "param") print name "\t" value
}' "$REGISTRY" > "$scratch/registry.tsv"
owns_n="$("$GREP" -c '^- owns ' "$DECISION" || true)"
if [ "$owns_n" = "0" ]; then
  pass "no '- owns' line, matching the prompt's empty '- owns:' coupling"
else
  fail "found $owns_n '- owns' lines; R79's prompt owns no parameter"
fi
assumes_names="$("$GREP" '^- assumes ' "$DECISION" | sed 's/^- assumes \([a-z0-9-]*\) = .*/\1/' | sort | paste -sd',' -)"
if [ "$assumes_names" = "license,msrv-policy,rust-edition,target-os-matrix" ]; then
  pass "the assumed parameter set is exactly the four fixed parameters (the prompt's '- consumes:' line is empty)"
else
  fail "the assumed parameter set is '$assumes_names', not the four fixed parameters"
fi
while IFS= read -r line; do
  name="$(printf '%s' "$line" | sed 's/^- assumes \([a-z0-9-]*\) = .*/\1/')"
  value="$(printf '%s' "$line" | sed 's/^- assumes [a-z0-9-]* = //')"
  registry_value="$(awk -F'\t' -v want="$name" '$1 == want { print $2 }' "$scratch/registry.tsv")"
  if [ -z "$registry_value" ]; then
    fail "parameter '$name' has no row in docs/port/PARAMETERS.md"
  elif [ "$value" = "$registry_value" ]; then
    pass "'$name' is byte-identical to its registry row (${#value} bytes)"
  else
    fail "'$name' differs from its registry row"
  fi
  case "$value" in
    *'`'*) fail "'$name' carries a backtick; the validator compares the raw bytes after '= '" ;;
    *)     pass "'$name' carries no backtick or inline citation" ;;
  esac
done < <("$GREP" '^- assumes ' "$DECISION")
web_value="$(awk -F'\t' '$1 == "web-extra-surface" { print $2 }' "$scratch/registry.tsv")"
for fragment in \
  'otel = ["web", ...] for R78 and metrics = ["web", ...] for R79' \
  'tower 0.5.3 is a dev-dependency only' \
  'web = ["dep:axum", "dep:tokio"]' \
  'src/web/'; do
  if printf '%s' "$web_value" | "$GREP" -qF -- "$fragment" \
     && "$GREP" -qF -- "$fragment" "$DECISION"; then
    pass "the decision uses the registry's own revision-9 web-extra-surface bytes: \"${fragment:0:44}...\""
  else
    fail "the fragment \"${fragment:0:44}...\" is not present in both the registry row and the decision"
  fi
done
if "$GREP" -q '^- assumes web-extra-surface' "$DECISION"; then
  fail "web-extra-surface appears as an '- assumes' line; R79's '- consumes:' is empty and publication would fail"
else
  pass "web-extra-surface is consumed in prose, not declared as an '- assumes' line"
fi
if [ -f "$run/inputs/prerequisites.json" ] \
   && "$GREP" -qF 'd4507f5b' "$run/inputs/prerequisites.json" \
   && [ -f "$root/research/topics/69-web-framework-stack/DECISION.md" ] \
   && head -1 "$root/research/topics/69-web-framework-stack/DECISION.md" | "$GREP" -qF '(revision 9,' \
   && [ "$(shasum -a 256 "$root/research/topics/69-web-framework-stack/DECISION.md" | awk '{print $1}')" \
        = d4507f5b2ca4201d9837caf013de16f30070cb3e2f5558eb66f7ded9dfd2c10d ]; then
  pass "the run's prerequisite pins R69 d4507f5b..., which is the published R69 decision at revision 9 (audit-fable F5)"
elif [ -f "$run/inputs/prerequisites.json" ] && [ -f "$root/research/topics/69-web-framework-stack/DECISION.md" ]; then
  fail "the published R69 decision is no longer the revision-9 file the run pins: re-verify trigger (1) has fired"
else
  skip "the R69 prerequisite check (inputs/prerequisites.json or the published R69 decision is not present)"
fi
echo
# ================ the REST blocks of rest-conformance-r2.sh, copied with two ==
# marked edits (PORT EDIT 1: the census exclusion; PORT EDIT 2: the volatile sha print).
echo "== the REST API Design Standard v2.0.0, at the pinned blob =="
printf 'named by owner ruling W2-REST: commit %s, blob %s\n' "$STD_COMMIT" "$STD_BLOB"

std=""
if [ -d "$STD_REPO" ] && command -v git > /dev/null 2>&1; then
  if git -C "$STD_REPO" cat-file -e "$STD_BLOB" 2> /dev/null; then
    git -C "$STD_REPO" cat-file blob "$STD_BLOB" > "$scratch/std.md"
    std="$scratch/std.md"
    printf 'blob read: %s lines, sha256 %s\n' \
      "$(wc -l < "$std" | tr -d ' ')" "$(shasum -a 256 "$std" | awk '{print $1}')"
    pass "the pinned blob $STD_BLOB exists in $STD_REPO and was read"
    # The blob id IS a content hash, so re-deriving it proves the bytes.
    derived="$(git -C "$STD_REPO" hash-object -t blob "$std")"
    if [ "$derived" = "$STD_BLOB" ]; then
      pass "re-hashing the bytes reproduces the pinned blob id (content identity, not a filename)"
    else
      fail "re-hashing the bytes gives $derived, not the pinned $STD_BLOB"
    fi
    if git -C "$STD_REPO" cat-file -e "$STD_COMMIT" 2> /dev/null; then
      pass "the pinned commit $STD_COMMIT exists in $STD_REPO"
    else
      fail "the pinned commit $STD_COMMIT is not in $STD_REPO"
    fi
  else
    skip "reading the standard at its blob (the clone exists but does not contain blob $STD_BLOB)"
  fi
else
  skip "reading the standard at its blob (the sibling clone $STD_REPO is not present on this machine)"
fi
echo

# The rules this decision quotes: line number, rule id, and a distinctive
# fragment of the rule's own text that must appear on that exact line or within
# the rule's own paragraph.
#
#   <line>|<rule id>|<verbatim fragment that must be found at or below that line>
emit_rules() {
  cat <<'ROWS'
219|R1.5|Every rule in this standard applies at every tier unless the rule itself
233|R1.6|MUST carry a stated reason in the conformance
237|R1.6|The switch vocabulary: `webhooks` · `async-operations` · `bulk-operations` ·
258|R1.6|A switch never waives a guard.
271|R1.7|No silent deviation.
275|R1.7|silent deviation from any rule strength is nonconformance
291|R1.7|<rule ID> · <rule strength> · what differs · why · approver · date
312|R1.8|A conforming API MUST NOT use a reserved
319|R1.9|a mutating request carrying the `dry_run` parameter
443|R2.1|An API MUST present a resource-oriented surface
447|R2.1|There is no RPC carve-out for any service class.
456|R2.2|Collection resources MUST use plural nouns
477|R2.4|Path segments MUST use kebab-case
488|R2.5|MUST NOT reference more
499|R2.6|Canonical URIs have no trailing slash
525|R2.9|Path segments identify resources; query parameters modify the
533|R2.10|Personally identifiable information MUST NOT appear in any URI
542|R2.11|A non-CRUD operation MUST use the sub-path verb form
599|R3.3|logging and metrics side effects do not violate safety.
693|R3.10|A resource that supports conditional update MUST emit a strong
695|R3.10|Exception:** resources never updated by clients.
742|R4.1|Every API MUST publish an OpenAPI document as the contract source
762|R4.3|Every JSON response body MUST have an object at the top level
763|R4.3|Exception:** non-JSON media types.
846|R4.10|The default media type — served when a request carries no
850|R4.10|406 Not Acceptable
856|R4.11|Every response whose content was selected by a request header
858|R4.11|Exception:** responses with no negotiation.
864|R4.17|Where an API serves cross-origin browser clients
1259|R7.1|Every response MUST carry an explicit `Cache-Control` header
1283|R7.3|Authenticated or mutable resources default to
1286|R7.3|no-store` is reserved for genuinely sensitive payloads
1317|R8.1|APIs MUST be served only over TLS 1.2 or higher
1323|R8.2|Access tokens MUST NOT be accepted or emitted in URI query
1356|R8.6|Every request MUST be authorized against the specific object
1422|R8.12|Secrets, credentials, and PII MUST NOT appear in problem
1435|R9.1|An API MUST use one uniform version-marker placement
1752|R11.7|Every response, including errors, MUST carry the `request-id`
1759|R11.8|W3C Trace Context `traceparent` MUST be propagated
1935|R13.3|`stream` is a reserved request-modifier name
1938|R13.3|MUST reject the request with `400`
2218|R4.10|R4.10's default clause carries no BCP 14 keyword
2799|AppB|Attempt conformance first.
2805|AppB|requirement-strength rules go to the standard's owner
ROWS
}

echo "== every rule this decision quotes, asserted at its line in the blob =="
if [ -n "$std" ]; then
  : > "$scratch/extract.txt"
  while IFS='|' read -r line rule fragment; do
    [ -n "$line" ] || continue
    actual="$(sed -n "${line}p" "$std")"
    printf '%s|%s|%s\n' "$line" "$rule" "$actual" >> "$scratch/extract.txt"
    if printf '%s' "$actual" | "$GREP" -qF -- "$fragment"; then
      pass "$rule at :$line — \"$(printf '%.58s' "$fragment")\""
    else
      fail "$rule at :$line — the blob's line does not contain the quoted fragment"
      printf '      | expected fragment: %s\n' "$fragment"
      printf '      | blob line %s:      %s\n' "$line" "$actual"
    fi
  done < <(emit_rules)

  if [ -f "$SNAPSHOT" ]; then
    if diff -u "$SNAPSHOT" "$scratch/extract.txt" > "$scratch/snapdiff.txt"; then
      pass "the committed snapshot of the quoted rule lines is byte-identical to the blob"
    else
      fail "the committed snapshot differs from the blob — the standard moved, or the snapshot is stale"
      sed 's/^/    /' "$scratch/snapdiff.txt"
    fi
  else
    mkdir -p "$(dirname "$SNAPSHOT")"
    cp "$scratch/extract.txt" "$SNAPSHOT"
    pass "wrote the first snapshot of the quoted rule lines to snapshots/rest-standard-rules.txt"
  fi
else
  skip "asserting the quoted rule lines against the blob (the blob was not readable above)"
  if [ -f "$SNAPSHOT" ]; then
    n_snap="$(wc -l < "$SNAPSHOT" | tr -d ' ')"
    n_rules="$(emit_rules | "$GREP" -c '|')"
    if [ "$n_snap" = "$n_rules" ]; then
      pass "the committed snapshot carries all $n_rules quoted rule lines"
    else
      fail "the committed snapshot carries $n_snap lines, not the $n_rules rules this decision quotes"
    fi
  else
    fail "neither the blob nor the committed snapshot is available; no rule text can be asserted"
  fi
fi
echo

echo "== the rule text, as this decision quotes it, printed from the snapshot =="
if [ -f "$SNAPSHOT" ]; then
  awk -F'|' '{ printf "      | %-6s :%-5s %s\n", $2, $1, $3 }' "$SNAPSHOT"
else
  skip "printing the quoted rule text (no snapshot on disk)"
fi
echo

# ============================================= the scope finding, at the blob ==
echo "== the scope finding: the standard has no vocabulary for an operational endpoint =="
if [ -n "$std" ]; then
  for term in Prometheus telemetry scrape exposition healthz readyz liveness readiness monitoring instrumentation; do
    n="$("$GREP" -ci -- "$term" "$std" || true)"
    if [ "$n" = "0" ]; then
      pass "the word '$term' is absent from all $(wc -l < "$std" | tr -d ' ') lines of the standard"
    else
      fail "the word '$term' occurs $n times in the standard — the scope finding must be re-read"
      "$GREP" -ni -- "$term" "$std" | sed 's/^/      | /'
    fi
  done
  # `metrics` occurs exactly once inside a rule, and it is R3.3's safety exception.
  metrics_hits="$("$GREP" -ci 'metric' "$std" || true)"
  printf '      | occurrences of the stem "metric": %s (lines below)\n' "$metrics_hits"
  "$GREP" -ni 'metric' "$std" | sed 's/^/      | /'
  if "$GREP" -n 'logging and metrics side effects do not violate safety' "$std" > /dev/null; then
    pass "the only rule-bearing use of 'metrics' is R3.3's safety exception at :599"
  else
    fail "R3.3's 'logging and metrics side effects' exception is not where this decision cites it"
  fi
  # The switch vocabulary must still be the closed four-name set.
  # shellcheck disable=SC2016  # the backticks are the standard's own literal text, not a substitution
  if sed -n '237,238p' "$std" | "$GREP" -qF 'webhooks` · `async-operations` · `bulk-operations`'; then
    pass "the applicability-switch vocabulary is still the closed four-name set (no operational switch)"
  else
    fail "the applicability-switch vocabulary moved; the no-carve-out argument must be re-read"
  fi
else
  skip "the absent-vocabulary sweep (the blob was not readable above)"
fi
echo

# ====================================== the decision's own conformance claims ==
echo "== the decision's own conformance claims =="
if [ ! -f "$DECISION" ]; then
  fail "DECISION.md is missing at $DECISION"
  echo
  echo "== summary =="
  printf 'PASS=%s FAIL=%s SKIP=%s TOTAL=%s\n' \
    "$pass_count" "$fail_count" "$skip_count" "$((pass_count + fail_count + skip_count))"
  exit 1
fi
# PORT EDIT 2: the decision's own digest cannot be asserted by its own self-check.
printf 'volatile: DECISION.md sha256 %s\n' "$(shasum -a 256 "$DECISION" | awk '{print $1}')"

# R2.4: the literal path segment must satisfy the standard's own regex.
segment=metrics
# The standard writes the class as [a-z\-0-9]; in an ERE bracket expression the
# hyphen must be last or it forms a range, so it is written [a-z0-9-] here. The
# accepted character set is identical.
if printf '%s' "$segment" | "$GREP" -qE '^[a-z][a-z0-9-]*$'; then
  pass "R2.4 — the path segment '$segment' satisfies the standard's kebab-case pattern"
else
  fail "R2.4 — the path segment '$segment' fails the standard's kebab-case pattern"
fi
# R2.5: one resource segment, well inside the ceiling of three.
depth="$(printf '/%s' "$segment" | awk -F/ '{print NF-1}')"
if [ "$depth" -le 3 ]; then
  pass "R2.5 — /$segment references $depth resource segment(s), within the ceiling of three"
else
  fail "R2.5 — /$segment references $depth resource segments, above the ceiling of three"
fi
# R1.8: the segment must not collide with a reserved action verb.
for verb in cancel archive restore approve reject publish unpublish duplicate; do
  if [ "$segment" = "$verb" ]; then
    fail "R1.8 — '$segment' collides with the reserved action verb '$verb'"
  fi
done
pass "R1.8 — '$segment' collides with none of the eight reserved action verbs"

# Each disposition the decision claims must actually be written in it.
claim() { # needle label
  if "$GREP" -qF -- "$1" "$DECISION"; then
    pass "$2"
  else
    fail "$2 -- the decision does not carry: $1"
  fi
}
claim 'Cache-Control: private, no-cache' \
  "R7.1/R7.3 — the decision names the explicit Cache-Control value the handler sets"
# shellcheck disable=SC2016  # the backticks are the standard's own literal text, not a substitution
claim 'MUST reject the request with `400`' \
  "R13.3 — the decision quotes the stream rejection guard it now implements"
claim 'stream' \
  "R13.3 — the decision names the reserved modifier the handler rejects"
claim 'request-id' \
  "R11.7 — the decision names the correlation header /metrics must carry"
claim 'traceparent' \
  "R11.8 — the decision names the trace header that must be propagated"
claim 'text/plain; version=0.0.4' \
  "OV-07(a) — the decision names the exposition media type it serves instead of JSON"
claim 'OVERRIDE (OV-07)' "the controller-allocated OV-07 is recorded as an override"
claim 'OV-07(a)' "OV-07's first departure is labelled"
claim 'OV-07(b)' "OV-07's second departure is labelled"
claim '**Argument:**' "each override carries an **Argument:**"
claim '**Options:**' "each override carries an **Options:**"
claim 'W2-REST' "the decision names the owner ruling that occasioned this revision"
claim "$STD_BLOB" "the decision pins the standard's blob id"
claim "$STD_COMMIT" "the decision pins the standard's commit"

# The controller allocates override numbers centrally as of 2026-09-18 and
# issued OV-07 to R79. No other number may appear as an OVERRIDE heading here.
# Count HEADING lines only: the conformance table also references the override
# from its R4.10 and R8.6 rows, and those are pointers, not declarations.
n="$("$GREP" -cE '^\*\*OVERRIDE \(OV-07\)' "$DECISION" || true)"
if [ "$n" = "1" ]; then
  pass "exactly one OVERRIDE heading, and it carries the controller-allocated OV-07"
else
  fail "found $n 'OVERRIDE (OV-07)' heading lines, expected exactly 1"
  "$GREP" -nE '^\*\*OVERRIDE' "$DECISION" | sed 's/^/      | /'
fi
refs="$("$GREP" -cE '\*\*OVERRIDE \(OV-07\)\((a|b)\)\*\*' "$DECISION" || true)"
if [ "$refs" = "2" ]; then
  pass "the conformance table points at both departures of OV-07 from their own rule rows"
else
  fail "the conformance table carries $refs pointers to OV-07(a)/OV-07(b), expected 2"
fi
if "$GREP" -qE '^\*\*OVERRIDE \(OV-(0[1-689]|1[0-9])\)' "$DECISION"; then
  fail "an OVERRIDE heading carries a number other than the allocated OV-07"
  "$GREP" -nE '^\*\*OVERRIDE \(OV-[0-9]+\)' "$DECISION" | sed 's/^/      | /'
else
  pass "no OVERRIDE heading carries a number other than the allocated OV-07"
fi

# The §1.9 deviation-note shape: rule ID · strength · what differs · why · approver · date.
for ov_rule in R4.10 R8.6; do
  if "$GREP" -qE "^\`- $ov_rule · (MUST|SHOULD)" "$DECISION"; then
    pass "a §1.9-shaped deviation row is recorded for $ov_rule"
  else
    fail "no §1.9-shaped deviation row (\`- $ov_rule · <strength> · …\`) is recorded"
  fi
done

echo "-- the OV allocation search, re-executed --"
# PORT EDIT 1: exclude this run's own review/ directory, not only DECISION.md: the
# revision-2 snapshot and this item's audits name OV-07 as R79's, and are not another item.
if find "$root/research" "$root/docs" -type f -name '*.md' -print0 2>/dev/null \
    | xargs -0 "$GREP" -noE "\bOV-[0-9]+\b" 2>/dev/null \
    | "$GREP" -v "^$review/" \
    | "$GREP" -v "/docs/planning/p02/execution-ledger.md:" > "$scratch/ov.txt"; then
  # The census LISTING is deliberately not printed. It enumerates other items'
  # decision files, several of which are uncommitted work by other agents in
  # this shared worktree, so it differs between the worktree and a `git archive`
  # extraction and would make an honest rerun's log differ. What is printed is
  # the assertion outcome, which is what the decision actually relies on.
  printf '      | census computed over the markdown corpus; listing withheld because it varies\n'
  printf '      | with other agents uncommitted work. The assertions below are what is claimed.\n'
  if "$GREP" -qE "\bOV-0?7\b" "$scratch/ov.txt"; then
    fail "OV-07 is claimed by another item — the controller's allocation must be re-issued"
    "$GREP" -nE "\bOV-0?7\b" "$scratch/ov.txt" | sed 's/^/      | /'
  else
    pass "the controller-allocated OV-07 is claimed by no other item"
  fi
  # The allocator's register must itself still say OV-07 belongs to R79.
  ledger="$root/docs/planning/p02/execution-ledger.md"
  if [ -f "$ledger" ]; then
    if "$GREP" -qF 'OV-07 R79' "$ledger"; then
      pass "the controller's allocation table still reads 'OV-07 R79'"
      "$GREP" -noE 'OV-07 R79' "$ledger" | sed 's/^/      | ledger: /'
    else
      fail "the controller's allocation table no longer assigns OV-07 to R79"
    fi
  else
    skip "the allocation-table check (docs/planning/p02/execution-ledger.md is not in this extraction)"
  fi
else
  fail "the OV census came back empty, which is what the FIRST, truncated search wrongly reported; OV-01..OV-06 are known to be in use, so an empty result means the search is broken, not that the numbers are free"
fi

echo "-- the owner ruling is where this decision cites it --"
if [ -f "$OWNER_REVIEW" ]; then
  if "$GREP" -n 'the REST API Design Standard binds the HTTP surface (W2-REST)' "$OWNER_REVIEW" \
      | "$GREP" -q '^187:'; then
    pass "W2-REST is at docs/port/OWNER-REVIEW.md:187, the line this decision cites"
  else
    fail "W2-REST is no longer at docs/port/OWNER-REVIEW.md:187"
    "$GREP" -n 'W2-REST' "$OWNER_REVIEW" | sed 's/^/      | /'
  fi
  if "$GREP" -q "$STD_BLOB" "$OWNER_REVIEW" || "$GREP" -q '71bd813c' "$OWNER_REVIEW"; then
    pass "the owner ruling itself names the blob this script reads"
  else
    fail "the owner ruling does not name the blob this script reads"
  fi
else
  skip "the W2-REST line check (docs/port/OWNER-REVIEW.md is not present in this extraction)"
fi
echo

# ======================== every measured figure, cross-checked with its log ===
echo "== every measured figure the decision quotes, cross-checked with its own log =="
# check_figure <figure as the decision writes it> <log> <label>
# The decision writes large numbers with thousands separators and the tools print
# them bare, so the decision is searched for the separated form and the log for
# the same digits with the separators removed. Both must hit.
check_figure() {
  local needle="$1" log="$2" label="$3" bare
  bare="$(printf '%s' "$needle" | tr -d ',')"
  if [ ! -f "$log" ]; then
    fail "$label (log not present: ${log##*/})"
    return
  fi
  if ! "$GREP" -qF -- "$needle" "$DECISION"; then
    fail "$label -- '$needle' is not in the decision"
    return
  fi
  if ! "$GREP" -qE "(^|[^0-9])$bare([^0-9]|$)" "$log"; then
    fail "$label -- '$bare' is not in ${log##*/}"
    return
  fi
  pass "$label (decision '$needle' = ${log##*/} '$bare')"
}
p1="$here/cargo-probes.log"
p3="$here/cargo-probes-r3.log"
s1="$here/crate-sources.log"
s3="$here/crate-sources-r3.log"
g1="$here/github-api.log"
g3="$here/github-api-r3.log"
echo "-- revision-1 figures the decision quotes as history, against revision 1's logs --"
check_figure "1,307,968"   "$p1" "revision 1 stripped binary, --features off"
check_figure "1,686,016"   "$p1" "revision 1 stripped binary, --features metrics"
check_figure "378,048"     "$p1" "revision 1 binary delta"
check_figure "1,251"       "$p1" "revision 1 advisory-database size"
check_figure "1,199"       "$s1" "metrics reverse dependencies as retrieved 2026-09-18"
check_figure "460"         "$s1" "exporter reverse dependencies as retrieved 2026-09-18"
check_figure "20,185,758"  "$s1" "metrics 90-day downloads as retrieved 2026-09-18"
check_figure "108,173,967" "$s1" "metrics all-time downloads as retrieved 2026-09-18"
check_figure "13,007,165"  "$s1" "exporter 90-day downloads as retrieved 2026-09-18"
check_figure "47,578,577"  "$s1" "exporter all-time downloads as retrieved 2026-09-18"
for spec in \
  "$g1|metrics-rs/metrics|open issues (search total_count)=51 [|is 83]|51 against 83" \
  "$g3|metrics-rs/metrics|open issues (search total_count)=51 [|is 84]|84 open issues against the search API's 51"; do
  IFS='|' read -r log repo a b dec <<< "$spec"
  if "$GREP" -F -- "$repo " "$log" | "$GREP" -F -- "$a" | "$GREP" -qF -- "$b" && "$GREP" -qF -- "$dec" "$DECISION"; then
    pass "${log##*/}: $repo search total 51, repository object ${b#is } -- as the decision states"
  else
    fail "${log##*/}: the $repo issue counts do not match the decision's '$dec'"
  fi
done
echo "-- revision-3 figures, against the revision-3 logs --"
check_figure "1,307,936"   "$p3" "revision 3 stripped binary, --features web"
check_figure "1,702,752"   "$p3" "revision 3 stripped binary, --features metrics"
check_figure "394,816"     "$p3" "revision 3 binary delta"
check_figure "1,271"       "$p3" "revision 3 advisory-database size (volatile)"
check_figure "1,220"       "$s3" "metrics reverse dependencies on the revision-3 rerun"
check_figure "465"         "$s3" "exporter reverse dependencies on the revision-3 rerun"
for pair in \
  "E2 crate count with default-features = false (= 37):37 versus 81" \
  "E2 crate count with the exporter defaults on (= 81):37 versus 81" \
  "E3 crate count with --features web (= 51):51 → 79" \
  "E3 crate count with --features metrics (= 79):51 → 79" \
  "runner-up crate count (= 82):**82** crates" \
  "E4 every crate of the E4 graph was found in cargo metadata at its exact version:**78 of 78**" \
  "E4 highest declared rust-version in the graph (1.85.0):hashbrown 0.17.1\` at **1.85.0**" \
  "E6 _count of the templated route is 51:\`_count\` 51" \
  "E6 the unmatched counter reads 1:http_server_unmatched_requests_total 1" \
  "E8 captured a full scrape from the acceptance test (41 lines):41-line verbatim capture" \
  "E3 the metrics delta is within +/-10% of revision 1's +378048 B:within ±10% of revision 1's"; do
  log_needle="${pair%%:*}"
  dec_needle="${pair#*:}"
  if "$GREP" -qF -- "PASS  $log_needle" "$p3" && "$GREP" -qF -- "$dec_needle" "$DECISION"; then
    pass "cargo-probes-r3.log PASS '$log_needle' is what the decision states"
  else
    fail "cargo-probes-r3.log PASS '$log_needle' and the decision's '$dec_needle' do not both hold"
  fi
done
for needle in \
  "packages in locks-r3/baseB-msrv.lock : 119" \
  "UNDECLARED 12 packages in the graph declare no rust-version" \
  "Locking 118 packages to latest Rust 1.96 compatible versions" \
  "added by metrics           : 28" \
  "Scanning Cargo.lock for vulnerabilities (119 crate dependencies)" \
  "resolved: metrics-util v0.20.4"; do
  if "$GREP" -qF -- "$needle" "$p3"; then
    pass "cargo-probes-r3.log carries: $needle"
  else
    fail "cargo-probes-r3.log does not carry: $needle"
  fi
done
for needle in "the lock holds 119 packages" "**12** crates in that graph declare none" \
              "\`Locking 118 packages to latest Rust 1.96 compatible versions\`" "(**+28**"; do
  if "$GREP" -qF -- "$needle" "$DECISION"; then
    pass "the decision states: $needle"
  else
    fail "the decision does not state: $needle"
  fi
done
for needle in "27 in \`src/cow.rs\`" "5 in \`src/recorder/cell.rs\`" "3 in \`src/recorder/mod.rs\`"; do
  if "$GREP" -qF -- "$needle" "$DECISION"; then
    pass "the corrected unsafe figure is recorded in the decision: $needle"
  else
    fail "the corrected unsafe figure is missing from the decision: $needle"
  fi
done
for log in "$s1" "$s3"; do
  if "$GREP" -q "total across src/: 35 ; in src/cow.rs alone: 27" "$log"; then
    pass "the corrected unsafe figures are backed by ${log##*/}"
  else
    fail "${log##*/} does not carry the corrected unsafe measurement"
  fi
done
echo

# ================================ each script count against its log summary ==
echo "== every script count the decision's table states, against the log's own summary =="
# <log>|<PASS>|<FAIL>|<SKIP> as the decision's ## Empirical check table states them.
# The self-check's own row is compared with its count by the run that follows.
emit_counts() {
  cat <<'COUNTS'
cargo-probes-r3.log|54|0|0
cargo-probes-r3.run2.log|54|0|0
crate-sources-r3.log|66|0|0
github-api-r3.log|5|0|0
rustsec-method-r3.log|9|0|0
cargo-probes.log|34|0|0
crate-sources.log|66|0|0
github-api.log|5|0|0
decision-self-check.log|70|0|0
rest-conformance-r2.log|122|0|0
COUNTS
}
while IFS='|' read -r log want_p want_f want_s; do
  [ -n "$log" ] || continue
  if [ ! -f "$here/$log" ]; then
    fail "$log is missing"
    continue
  fi
  line="$(tail -1 "$here/$log")"
  if [ "$line" = "PASS=$want_p FAIL=$want_f SKIP=$want_s TOTAL=$((want_p + want_f + want_s))" ]; then
    pass "$log summary is $want_p/$want_f/$want_s"
  else
    fail "$log summary is '$line', not $want_p/$want_f/$want_s"
  fi
  if "$GREP" -qF -- "\`review/evidence/$log\`" "$DECISION" || "$GREP" -qF -- "\`$log\` ($want_p/$want_f/$want_s)" "$DECISION"; then
    pass "the decision cites $log with that count"
  else
    fail "the decision does not cite $log"
  fi
done < <(emit_counts)
# shellcheck disable=SC2016  # the backticks are the decision's own literal markdown
for row in \
  '`./cargo-probes-r3.sh` | 54 | 0 | 0 | `review/evidence/cargo-probes-r3.log`' \
  '`env -u CARGO_TARGET_DIR ./cargo-probes-r3.sh` | 54 | 0 | 0 | `review/evidence/cargo-probes-r3.run2.log`' \
  '`./crate-sources.sh` | 66 | 0 | 0 | `review/evidence/crate-sources-r3.log`' \
  '`./github-api.sh` | 5 | 0 | 0 | `review/evidence/github-api-r3.log`' \
  '`./rustsec-method-r3.sh` | 9 | 0 | 0 | `review/evidence/rustsec-method-r3.log`'; do
  if "$GREP" -qF -- "$row" "$DECISION"; then
    pass "the table row is present: ${row:0:60}..."
  else
    fail "the table row is missing or its count differs: $row"
  fi
done
# The two reruns differ only in volatile lines and in the one lock-creation line.
if [ -f "$p3" ] && [ -f "$here/cargo-probes-r3.run2.log" ]; then
  "$GREP" -v '^volatile:' "$p3" > "$scratch/run1.txt"
  "$GREP" -v '^volatile:' "$here/cargo-probes-r3.run2.log" > "$scratch/run2.txt"
  diff "$scratch/run1.txt" "$scratch/run2.txt" > "$scratch/runs.diff" || true
  if [ "$(cat "$scratch/runs.diff")" = "$(printf '%s\n%s\n%s\n%s' '165c165' \
       '< lock: created snapshot locks-r3/baseB-msrv.lock' '---' \
       '> lock: reused snapshot locks-r3/baseB-msrv.lock')" ]; then
    pass "outside volatile: lines the two probe runs differ only in the created/reused lock line"
  else
    fail "the two probe runs differ beyond volatile: lines and the lock-creation line"
    sed 's/^/    /' "$scratch/runs.diff"
  fi
  if "$GREP" -qF 'CARGO_TARGET_DIR in the environment = /tmp/' "$p3" \
     && "$GREP" -qF 'CARGO_TARGET_DIR in the environment = <unset>' "$here/cargo-probes-r3.run2.log"; then
    pass "one probe run had CARGO_TARGET_DIR set and the other had it unset (audit-claude EA-1)"
  else
    fail "the two probe runs do not cover CARGO_TARGET_DIR set and unset"
  fi
fi
echo

# ============================= revision 3's executed behaviour and its module ==
echo "== the module the decision quotes, and the behaviour the probes executed =="
awk '/^```rust$/ { n++; if (n == 1) { on = 1; next } } on && /^```$/ { exit } on' "$DECISION" > "$scratch/quoted.rs"
if cmp -s "$scratch/quoted.rs" "$here/r3-obs-metrics.rs"; then
  pass "the first rust block in the decision is byte-identical to r3-obs-metrics.rs"
else
  fail "the quoted module differs from r3-obs-metrics.rs"
  diff "$here/r3-obs-metrics.rs" "$scratch/quoted.rs" | sed 's/^/    /' || true
fi
module_sha="$(shasum -a 256 "$here/r3-obs-metrics.rs" | awk '{print $1}')"
if "$GREP" -qF "module under test: r3-obs-metrics.rs, sha256 $module_sha" "$p3"; then
  pass "cargo-probes-r3.log compiled and tested exactly this module (${module_sha:0:16}...)"
else
  fail "cargo-probes-r3.log records a different module digest than r3-obs-metrics.rs has now"
fi
if "$GREP" -qF 'obs::metrics::instrument(business)' "$DECISION" \
   && "$GREP" -qF 'obs::metrics::instrument(business)' "$here/cargo-probes-r3.sh"; then
  pass "the composition-root snippet the decision shows is the probe's own build_router branch"
else
  fail "the composition-root snippet is not the probe's build_router branch"
fi
for needle in \
  "PASS  R7.1/R7.3 Cache-Control: private, no-cache and the exposition Content-Type on a 200 with no Accept" \
  "PASS  OV-07(a) Accept: application/json still gets 200 and the exposition format, never 406" \
  "PASS  R13.3 GET /metrics?stream=1 answers 400, still carrying Cache-Control" \
  "PASS  R13.3 GET /metrics?stream answers 400, still carrying Cache-Control" \
  "PASS  R13.3 GET /metrics?a=1&stream= answers 400, still carrying Cache-Control" \
  "PASS  R13.3 GET /metrics?stream=false answers 400, still carrying Cache-Control" \
  "PASS  R13.3 the guard matches the parameter name exactly (streaming=1 is 200)" \
  "PASS  F1 with the setting false, /metrics is not registered" \
  "PASS  F1 with the setting false, the business routes still serve" \
  "PASS  F1 with the setting false, no global recorder was installed" \
  "PASS  F3 under R69's registered value, --features web without metrics answers 404 at /metrics" \
  "PASS  E1 cargo check --features web (metrics off) compiled" \
  "PASS  E1 cargo check with no feature compiled (the library without the web tree)" \
  "PASS  E8 promtool check metrics accepted the exposition text" \
  "PASS  E8 the Prometheus 3.14.0 tarball matches the release's own sha256sums.txt"; do
  if "$GREP" -qF -- "$needle" "$p3"; then
    pass "cargo-probes-r3.log records: ${needle#PASS  }"
  else
    fail "cargo-probes-r3.log does not record: ${needle#PASS  }"
  fi
done
if [ -f "$here/scrape-sample-r3.txt" ] && [ "$(wc -l < "$here/scrape-sample-r3.txt" | tr -d ' ')" = "41" ]; then
  pass "the exposition text promtool parsed is committed at scrape-sample-r3.txt (41 lines)"
else
  fail "scrape-sample-r3.txt is missing or is not the 41-line capture"
fi
if [ -f "$here/scrape-sample.txt" ] && [ -f "$p1" ] \
   && "$GREP" -q "promtool check metrics accepted the exposition text" "$p1"; then
  pass "revision 1's promtool parse and its capture scrape-sample.txt are still on disk"
else
  fail "revision 1's promtool record or scrape-sample.txt is missing"
fi
if [ -f "$here/locks-r3/baseB-msrv.lock" ]; then
  pass "E4's own lock snapshot locks-r3/baseB-msrv.lock is committed beside the probes"
else
  fail "locks-r3/baseB-msrv.lock is missing"
fi
r3log="$here/rustsec-method-r3.log"
if "$GREP" -qF "PASS  metrics-util's page answers 200: per-package pages are live, not retired" "$r3log" \
   && "$GREP" -qF "PASS  metrics-util's page names RUSTSEC-2021-0113" "$r3log"; then
  pass "rustsec-method-r3.log settles Engines item vii: RustSec package pages are live"
else
  fail "rustsec-method-r3.log does not settle Engines item vii"
fi
echo

# ================================================ citations into other files ==
echo "== every cross-item and source line citation the decision makes =="
# cite_line <file> <line> <fixed fragment> <label>
cite_line() {
  local file="$1" line="$2" fragment="$3" label="$4"
  if [ ! -f "$file" ]; then
    skip "$label (${file#"$root"/} is not present in this extraction)"
    return
  fi
  if sed -n "${line}p" "$file" | "$GREP" -qF -- "$fragment"; then
    pass "$label (${file#"$root"/}:$line)"
  else
    fail "$label -- ${file#"$root"/}:$line does not carry: $fragment"
  fi
}
cite_line "$COMMONALITY" 330 '| F326 | Prometheus RED metrics exposed at /metrics, on by default |' "F326 is at COMMONALITY.md:330"
cite_line "$COMMONALITY" 307 '| F303 |' "F303 is at COMMONALITY.md:307"
cite_line "$OWNER_REVIEW" 187 'the REST API Design Standard binds the HTTP surface (W2-REST)' "W2-REST heading is at OWNER-REVIEW.md:187"
cite_line "$OWNER_REVIEW" 198 'R70 R72 R73 R74 R76' "the W2-REST enumeration that omits R79 is at OWNER-REVIEW.md:198"
if [ -f "$OWNER_REVIEW" ] && sed -n 198p "$OWNER_REVIEW" | "$GREP" -qE 'R79([^0-9]|$)'; then
  fail "OWNER-REVIEW.md:198 now names R79; the enumeration-gap paragraph must be revisited"
else
  pass "OWNER-REVIEW.md:198 still does not name R79"
fi
LEDGER="$root/docs/planning/p02/execution-ledger.md"
cite_line "$LEDGER" 1073 'Resolution: OV numbers are allocated by the controller from now on.' "the OV collision and central-allocation entry is at execution-ledger.md:1073"
cite_line "$LEDGER" 1073 'OV-07 R79' "the allocation table at execution-ledger.md:1073 reserves OV-07 for R79"
cite_line "$LEDGER" 1074 'OV-07 R79' "the corrected allocation at execution-ledger.md:1074 leaves OV-07 with R79"
cite_line "$LEDGER" 1074 'R73 → OV-16, R74 → OV-17' "the correction at execution-ledger.md:1074 moves R73 and R74, as the decision states"
REFERENCE="$run/inputs/owner-reference-axum-companion-stack-2026-09-16.md"
cite_line "$REFERENCE" 110 '### C10 Observability on GCP' "the owner reference's C10 section is at line 110"
# shellcheck disable=SC2016  # the backticks are the reference's own literal markdown
cite_line "$REFERENCE" 111 'start with log-based metrics/Cloud Monitoring; add the `metrics` crate + exporter only when needed' "the owner reference's C10 metrics clause is in the paragraph at line 111"
cite_line "$REFERENCE" 68 'tracing + tracing-subscriber (JSON)' "the owner reference's C10 logs/traces row is at line 68"
cite_line "$REFERENCE" 69 'sentry + sentry-tower' "the owner reference's C10 error-reporting row is at line 69"
R69R10="$root/research/runs/R69/2026-09-18T020601Z-f304731ab06f/review/DECISION.md"
cite_line "$R69R10" 1791 '- owns web-extra-surface = ' "R69 revision 10's owns line is at :1791"
cite_line "$R69R10" 54 '| # | Superseded wording (revision 9, verbatim) | Revision-10 wording |' "R69 revision 10's substitution table starts at :54"
cite_line "$R69R10" 61 '| 6 | Revision 9:' "R69 revision 10's substitution table ends at :61"
R80RAW="$(find "$root/research/runs/R80" -path '*/raw/opus.md' 2>/dev/null | head -1)"
if [ -n "$R80RAW" ] && [ -f "$R80RAW" ]; then
  if sed -n 357p "$R80RAW" | "$GREP" -qF 'No position' \
     && sed -n 166p "$R80RAW" | "$GREP" -qF 'second listener' \
     && sed -n '1030,1034p' "$R80RAW" | "$GREP" -qF '.merge(ops::router())' \
     && sed -n '1084,1089p' "$R80RAW" | "$GREP" -qF 'crates/web/src/routes/ops.rs'; then
    pass "R80's raw report: the second listener at :166, 'No position' at :357, the merge at :1030-:1034, ops.rs at :1084-:1089"
  else
    fail "R80's raw report lines :166, :357, :1030-:1034 or :1084-:1089 moved"
  fi
else
  skip "the R80 raw-report citations (research/runs/R80/*/raw/opus.md is not present)"
fi
R77DEC="$root/research/runs/R77/2026-09-17T034011Z-5884fd6b6366/review/DECISION.md"
# shellcheck disable=SC2016  # the backticks are R77's own literal markdown
R77_ROW='| `METRICS_ENABLED` | not decided | R79 |'
if [ -e "$root/.git" ] && command -v git > /dev/null 2>&1 \
   && git -C "$root" cat-file -e 1e3cdb5b 2> /dev/null; then
  git -C "$root" show "1e3cdb5b:research/runs/R77/2026-09-17T034011Z-5884fd6b6366/review/DECISION.md" > "$scratch/r77-r3.md"
  if head -1 "$scratch/r77-r3.md" | "$GREP" -qF '(revision 3)' \
     && sed -n 663p "$scratch/r77-r3.md" | "$GREP" -qF 'RSLBP_WEB_METRICS_ENABLED' \
     && sed -n 684p "$scratch/r77-r3.md" | "$GREP" -qF "$R77_ROW"; then
    pass "R77 revision 3 at 1e3cdb5b carries RSLBP_WEB_METRICS_ENABLED at :663 and the deferral row at :684"
  else
    fail "R77 revision 3 at 1e3cdb5b no longer carries the cited lines :663 and :684"
  fi
else
  skip "R77 revision 3's committed lines (no .git, no git, or commit 1e3cdb5b absent)"
fi
if [ -f "$R77DEC" ] && "$GREP" -qF 'RSLBP_WEB_METRICS_ENABLED' "$R77DEC" \
   && "$GREP" -qF "$R77_ROW" "$R77DEC"; then
  pass "R77's working-tree decision still names RSLBP_WEB_METRICS_ENABLED and defers its semantics to R79"
  printf 'volatile: R77 working tree: %s; the variable at :%s, the deferral row at :%s\n' \
    "$(head -1 "$R77DEC" | sed 's/.*— decision //')" \
    "$("$GREP" -n 'RSLBP_WEB_METRICS_ENABLED' "$R77DEC" | head -1 | cut -d: -f1)" \
    "$("$GREP" -nF "$R77_ROW" "$R77DEC" | head -1 | cut -d: -f1)"
else
  fail "R77's decision no longer names RSLBP_WEB_METRICS_ENABLED or no longer defers its semantics to R79"
fi
VALIDATION="$root/scripts/research_validation.py"
if [ -f "$VALIDATION" ]; then
  # <fragment in the module>~<fragment in the decision>
  while IFS='~' read -r in_module in_decision; do
    [ -n "$in_module" ] || continue
    if "$GREP" -qF -- "$in_module" "$VALIDATION" && "$GREP" -qF -- "$in_decision" "$DECISION"; then
      pass "scripts/research_validation.py carries the name the decision cites: ${in_decision:0:70}"
    else
      fail "the cited validator name is missing from the module or the decision: $in_decision"
    fi
  done <<'NAMES'
def _validate_decision_text(~`_validate_decision_text`
def validate_answer_text(~`validate_answer_text(text, "crate")`
expected_assumptions = expected_fixed | expected_consumed~`expected_assumptions = expected_fixed | expected_consumed`
DECISION.md current assumed parameter set does not match fixed and consumed values~"DECISION.md current assumed parameter set does not match fixed and consumed values"
NAMES
  if "$GREP" -qE 'research_validation\.py[^|]*:[0-9]{3}' "$DECISION"; then
    fail "the decision still cites scripts/research_validation.py by line number (audit-fable F7)"
  else
    pass "the decision cites scripts/research_validation.py by name only (audit-fable F7)"
  fi
else
  skip "the validator-name citations (scripts/research_validation.py is not present)"
fi
if [ -d "$PY_REPO" ] && command -v git > /dev/null 2>&1 \
   && git -C "$PY_REPO" cat-file -e "$PY_PIN" 2> /dev/null; then
  py_show() { git -C "$PY_REPO" show "${PY_PIN}:$1" | sed -n "$2p"; }
  # <path>|<line>|<fixed fragment>
  while IFS='|' read -r path line fragment; do
    [ -n "$path" ] || continue
    if py_show "$path" "$line" | "$GREP" -qF -- "$fragment"; then
      pass "py at ${PY_PIN:0:8}: ${path##*/}:$line carries '$fragment'"
    else
      fail "py at ${PY_PIN:0:8}: ${path##*/}:$line does not carry '$fragment'"
    fi
  done <<'PYLINES'
src/py_launch_blueprint/web/settings.py|38|ENV_PREFIX: str = f"{APP_NAME.upper()}_WEB_"
src/py_launch_blueprint/web/settings.py|44|env_prefix=ENV_PREFIX
src/py_launch_blueprint/web/settings.py|63|#: Expose Prometheus RED metrics at /metrics (WEB-11).
src/py_launch_blueprint/web/settings.py|64|metrics_enabled: bool = True
src/py_launch_blueprint/web/app.py|148|if settings.metrics_enabled:
src/py_launch_blueprint/web/app.py|149|instrument_metrics(app)
src/py_launch_blueprint/core/paths.py|58|APP_NAME = "plbp"
src/py_launch_blueprint/web/telemetry.py|47|excluded_handlers=["/metrics", "/healthz", "/readyz"],
src/py_launch_blueprint/web/telemetry.py|48|include_in_schema=False
pyproject.toml|56|web = [
pyproject.toml|62|prometheus-fastapi-instrumentator>=7.0.0
pyproject.toml|64|otel = [
PYLINES
else
  skip "the py-pin citations (the sibling clone $PY_REPO or pin $PY_PIN is not present)"
fi
echo

# ======================================================= hygiene (r1 and r2) ==
echo "== hygiene =="
if "$GREP" -rnE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
     "$DECISION" "$here"/*.sh > "$scratch/emails.txt"; then
  fail "an email address appears in the decision or an evidence script"
  sed 's/^/    /' "$scratch/emails.txt"
else
  pass "no email address in the decision or any evidence script"
fi
# Match a token VALUE, not a bare prefix, or this line would match itself.
if "$GREP" -rnE 'gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{20,}' \
     "$DECISION" "$here"/*.sh "$here"/*.log > "$scratch/tokens.txt"; then
  fail "something that looks like a GitHub token appears in a committed artefact"
  sed 's/^/    /' "$scratch/tokens.txt"
else
  pass "no token-shaped bytes in the decision, the scripts or the logs"
fi
for script in crate-sources.sh cargo-probes-r3.sh rustsec-method-r3.sh; do
  if "$GREP" -qF 'https://github.com/smorinlabs/rs-launch-blueprint' "$here/$script"; then
    pass "$script identifies itself with the repository URL, not a person"
  else
    fail "$script's network User-Agent does not use the repository URL"
  fi
done
if find "$here" -name target -type d -o -name '.git' | "$GREP" -q .; then
  fail "a target/ tree or a nested .git is present under review/evidence/"
else
  pass "no target/ tree and no nested repository under review/evidence/"
fi
echo "-- every evidence script ends in a counted summary and a non-zero exit on FAIL --"
for script in "$here"/*.sh; do
  name="$(basename "$script")"
  if "$GREP" -q 'PASS=%s FAIL=%s SKIP=%s TOTAL=%s' "$script" \
     && "$GREP" -q 'set -euo pipefail' "$script"; then
    pass "$name sets 'set -euo pipefail' and prints a counted summary"
  else
    fail "$name is missing 'set -euo pipefail' or its counted summary"
  fi
done
if command -v shellcheck > /dev/null 2>&1; then
  shellcheck --version | head -2 | tail -1 | sed 's/^/volatile: shellcheck /'
  if shellcheck "$here"/*.sh > "$scratch/shellcheck.txt" 2>&1; then
    pass "every evidence script, revisions 1 to 3, is shellcheck-clean"
  else
    fail "shellcheck reported findings"
    sed 's/^/    /' "$scratch/shellcheck.txt"
  fi
else
  skip "shellcheck (not installed in this environment)"
fi
if [ -f "$INDEX" ] && "$GREP" -qE '^\| R79 \| prometheus-metrics \| crate \|' "$INDEX"; then
  pass "research/CLAUDE.md row R79 is 'prometheus-metrics', kind 'crate'"
else
  fail "research/CLAUDE.md row R79 no longer matches this decision's item, slug and kind"
fi

summary_and_exit
