#!/usr/bin/env bash
# shellcheck disable=SC2016  # the needles are the sources' own backtick-bearing text, quoted verbatim; nothing is meant to expand
# R56 evidence, revision 4 — the facts revision 4 adds or corrects, asserted at their source.
#   JA-1  the warning carrier: what the prompt asks, what R55 published for its own warnings,
#         what R58 owns, and what the two engines that answered the mechanism said
#         (OpenAI via Doxa, and Muse).
#   JA-2  R55's publication state, read from the published topic files rather than from
#         the run directory `check-siblings.sh` X9/X10 read.
#   Muse  the substituted engine leg: its raw report, its operation record, the manifest's
#         required engines, and each Muse position `## Engines` adjudicates.
# Every needle is a fixed string (`/usr/bin/grep -F`). Line-anchored assertions read one
# line with `sed -n`; ledger rows are located by content, because that file is appended to
# while this programme runs, and their current line numbers are printed as detail lines.
# Repo-internal: no network, no .git needed. No absolute path is printed.
set -euo pipefail
set -o pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../../.." && pwd)"
cd "$root"
run="${here#"$root"/}"
run="${run%/review/evidence}"

fail=0
ok()   { printf 'PASS %s — %s\n' "$1" "$2"; }
bad()  { printf 'FAIL %s — %s\n' "$1" "$2"; fail=$((fail + 1)); }
want() { if [ "$2" = "$3" ]; then ok "$1" "$3"; else bad "$1" "expected [$2], got [$3]"; fi; }
# at ID FILE LINE NEEDLE — the fixed-string NEEDLE occurs on line LINE of FILE.
at() {
  local n
  n="$(sed -n "${3}p" "$2" | /usr/bin/grep -c -F -- "$4" || true)"
  if [ "$n" = "1" ]; then ok "$1" "$2:$3 carries: $4"; else bad "$1" "$2:$3 does not carry: $4"; fi
}
# has ID FILE NEEDLE — the fixed-string NEEDLE occurs somewhere in FILE; prints its line(s).
has() {
  local lines
  lines="$(/usr/bin/grep -n -F -- "$3" "$2" | cut -d: -f1 | tr '\n' ' ' || true)"
  if [ -n "$lines" ]; then ok "$1" "$2 carries it (line ${lines% }): $3"; else bad "$1" "$2 does not carry: $3"; fi
}
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

printf 'date-utc: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# --- The prompt's MEDIUM question, both halves.
at 'K1 prompt-medium-question' research/topics/56-config-secret-policy/prompts/config-secret-policy.prompt.md 35 \
  'MEDIUM: What warning mechanism (see R58/R59'"'"'s eventual logging pipeline) surfaces the loose-permissions warning, and is it emitted once at config-load time or on every token read?'

# --- JA-2: R55 is published, at revision 3.
r55=research/topics/55-config-error-tolerance
at 'K2 r55-published-title' "$r55/DECISION.md" 1 '# 2026-09-17 — R55 — config-error-tolerance (bundle, Focused) — decision (revision 3)'
want 'K3 r55-published-decision-sha256' '5d358c1fda2a5ff2782b916f3ca81cf52bbbafd75748774b114345c72a6edd9b' "$(sha "$r55/DECISION.md")"
want 'K4 r55-acceptance-binds-that-sha' '5d358c1fda2a5ff2782b916f3ca81cf52bbbafd75748774b114345c72a6edd9b' \
  "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["decision_sha256"])' "$r55/acceptance.json")"
want 'K5 r55-acceptance-sha256' '017b9e96cfc7db6e3d912572a39606b9e661b9b9cab53498b5dfa2c227fd8301' "$(sha "$r55/acceptance.json")"
has 'K6 r55-owner-acceptance-row' docs/port/OWNER-ACCEPTANCES.md \
  '| R55 | 3 | `5d358c1fda2a5ff2782b916f3ca81cf52bbbafd75748774b114345c72a6edd9b` | accept | 2026-09-17 |'
has 'K7 r55-index-resolved' research/CLAUDE.md \
  '| R55 | config-error-tolerance | bundle | different | DIVERGENT | — | [prompt](topics/55-config-error-tolerance/prompts/config-error-tolerance.prompt.md) | resolved |'
has 'K8 r55-publication-ledger-row' docs/planning/p02/execution-ledger.md \
  'R55 + R57 + R62 PUBLISHED, 2026-09-23: all three empiricals approved on the claude seat'
has 'K9 r55-publication-transaction' docs/planning/p02/execution-ledger.md \
  'Packaged (acceptances 017b9e96/097f2c8b/594d3711) and published (transactions b8c70833/2b58f126/1a8a6a0d)'
printf 'K9-detail R55 topic DECISION.md modification time (local): %s\n' \
  "$(stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$r55/DECISION.md" 2> /dev/null || date -r "$r55/DECISION.md" '+%Y-%m-%d %H:%M')"

# --- JA-1: R55's published warning carrier and its R58 hand-off.
at 'K10 r55-unknown-keys-warn' "$r55/DECISION.md" 173 '**Unknown keys warn and never fail, in every layer.**'
at 'K11 r55-warnings-returned-as-data' "$r55/DECISION.md" 264 '`Result<(Config, Vec<ConfigWarning>), ConfigError>` with'
at 'K12 r55-warning-type' "$r55/DECISION.md" 265 '`ConfigWarning { source: ConfigSource, key: Option<String>, kind: ConfigWarningKind }`.'
at 'K13 r55-layering-ground' "$r55/DECISION.md" 267 'forbids the library crate from writing to any process stream, and **config loading'
at 'K14 r55-precedes-logger' "$r55/DECISION.md" 268 'precedes logger initialization** — R58 has not published, and a `tracing::warn!`'
at 'K15 r55-binary-renders-once' "$r55/DECISION.md" 270 'warnings once, after the logger exists, to **stderr** (R7.1), naming the offending'
at 'K16 r55-hands-r58-the-carrier' "$r55/DECISION.md" 561 '**R58** must accept a `Vec<ConfigWarning>` rendered by the binary after'

# --- JA-1: R58 and R59 are open, and R58 owns the pipeline contract, which R56 does not consume.
has 'K17 r58-open' research/CLAUDE.md \
  '| R58 | logging-pipeline-architecture | bundle | py-only | DIVERGENT | logging-pipeline-contract | [prompt](topics/58-logging-pipeline-architecture/prompts/logging-pipeline-architecture.prompt.md) | open |'
has 'K18 r59-open' research/CLAUDE.md \
  '| R59 | file-log-sink | bundle | py-only | DIVERGENT | — | [prompt](topics/59-file-log-sink/prompts/file-log-sink.prompt.md) | open |'
r58p=research/topics/58-logging-pipeline-architecture/prompts/logging-pipeline-architecture.prompt.md
at 'K19 r58-owns-pipeline-contract' "$r58p" 25 '- owns: logging-pipeline-contract'
at 'K20 r58-hands-file-sink-to-r59' "$r58p" 17 'R59 (`file-log-sink`) owns F255-F261'
pc_row="$(/usr/bin/grep -F '| logging-pipeline-contract |' docs/port/PARAMETERS.md || true)"
want 'K21 pipeline-contract-owner-r58' '1' "$(printf '%s' "$pc_row" | /usr/bin/grep -c -F '| logging-pipeline-contract | researched | R58 |' || true)"
want 'K22 pipeline-contract-consumers' '1' \
  "$(printf '%s' "$pc_row" | /usr/bin/grep -c -F 'consumed by R59 (file log sink), R75 (HTTP middleware stack) and R78' || true)"
want 'K23 r56-does-not-consume-it' '0' "$(printf '%s' "$pc_row" | /usr/bin/grep -c -F 'R56' || true)"

# --- JA-1: OpenAI's position on the carrier (Doxa provider normalization).
oa="$run/raw/doxa-openai.normalized.md"
at 'K24 openai-buffered-diagnostic' "$oa" 88 'The warning is buffered as a typed diagnostic and emitted once by the application'
at 'K25 openai-library-returns-typed' "$oa" 256 'R56 should return typed warnings from the library.'
at 'K26 openai-once-per-file-per-load' "$oa" 323 'typed, non-fatal, once per physical file per config load; application adapter emits through R58/R59.'
at 'K27 openai-direct-warn-ranked-lower' "$oa" 521 '| Direct `tracing::warn!` in loader | Depends on R58/R59 |'
at 'K28 openai-direct-warn-conditional' "$oa" 545 'A direct `tracing::warn!` call in the loader is acceptable only if R58/R59 guarantees a subscriber exists'
at 'K29 openai-assumes-adapter' "$oa" 557 'assumes R58/R59 logging pipeline = supplies a user-visible startup-warning adapter'

# --- Muse: the substituted leg exists, is collected, and is a required engine.
mu="$run/raw/muse.md"
want 'K30 muse-raw-sha256' '80472db40500ffae62fb833ffaf7b12b0d16ef08c9c3c46b6b774a580ac01969' "$(sha "$mu")"
want 'K31 muse-content-addressed-copy' '80472db40500ffae62fb833ffaf7b12b0d16ef08c9c3c46b6b774a580ac01969' \
  "$(sha "$run/raw/muse-80472db40500ffae62fb833ffaf7b12b0d16ef08c9c3c46b6b774a580ac01969.md")"
want 'K32 muse-operation-succeeded' 'succeeded muse-spark 80472db40500ffae62fb833ffaf7b12b0d16ef08c9c3c46b6b774a580ac01969' \
  "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["state"], d["model"], d["raw_sha256"])' "$run/operations/muse.json")"
want 'K33 manifest-required-engines' 'muse opus doxa' \
  "$(python3 -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["required_engines"]))' "$run/manifest.json")"
want 'K34 manifest-codex-migrated-to-muse' 'codex muse muse bulk substitution (owner decision Q5.A 2026-09-21)' \
  "$(python3 -c '
import json, sys
for e in json.load(open(sys.argv[1]))["events"]:
    m = e.get("migration")
    if m: print(m["from"], m["to"], m["reason"])
' "$run/manifest.json")"
has 'K35 owner-decision-q5a' docs/planning/p02/execution-ledger.md \
  'Owner decision (2026-09-21, Q5.A): Muse-bulk all 17 remaining legs'

# --- Muse: each position `## Engines` records.
at 'K36 muse-read-the-standard' "$mu" 56 '- The org CLI Design Standard v1.4.14 (local'
at 'K37 muse-read-r10-1' "$mu" 63 'R10.1 token-file > env > stored with'
at 'K38 muse-two-tier' "$mu" 204 '- A3 Recommended: S1 + S2-conformant two-tier `--token-file <path>` > env,'
at 'K39 muse-says-every-must' "$mu" 206 'Satisfies every MUST'
at 'K40 muse-credentials-file-deferred' "$mu" 213 'for the template; it is the natural form of the deferred stored tier.'
at 'K41 muse-stray-key-fatal' "$mu" 292 'is fatal `RSLB204`/2 with remedy hint; unreadable token file is'
at 'K42 muse-unreadable-rslb104' "$mu" 293 '`RSLB104`/1; missing token is `RSLB401`/4'
at 'K43 muse-rslb104-ground' "$mu" 241 '`--token-file` is `RSLB104`/1 (R8.2 "unreadable files", verbatim).'
at 'K44 muse-binary-renders-via-r58' "$mu" 301 'prints nothing (R67 layering); the binary renders once through R58'
at 'K45 muse-keyring-deferred' "$mu" 303 '4. Deferred, not shipped: `keyring 4.2.0` stored-credential tier (adopt'
at 'K46 muse-adopt-with-auth-login' "$mu" 304 'with an `auth login` surface) and `secrecy 0.10.3` in-memory wrapping'
at 'K47 muse-secrecy-deferred' "$mu" 223 '- A7 In-memory wrapper (`secrecy::SecretString`) for the resolved token.'
at 'K48 muse-once-at-load' "$mu" 649 'is produced exactly once, at config-load time, when the secret file is'
at 'K49 muse-no-library-eprintln' "$mu" 672 '`eprintln!` from the library (rejected — violates R67 layering and is'
at 'K50 muse-warnings-field' "$mu" 697 '`Config.warnings: Vec<String>` populated once at load, plus an optional'

# --- The standard's exit rule for an unreadable file (R8.2), read at the pinned blob.
std_repo="$root/../cli-standards"
if git -C "$std_repo" cat-file -e f9de0437baece3383e73ca2c5f48b7ab399b51c7 2> /dev/null; then
  want 'K51 r8-2-unreadable-files-exit-1' '1' \
    "$(git -C "$std_repo" cat-file -p f9de0437baece3383e73ca2c5f48b7ab399b51c7 | sed -n '461p' \
      | /usr/bin/grep -c -F 'use exit `1` for runtime input failures such as unreadable files' || true)"
else
  printf 'SKIP K51 r8-2-unreadable-files-exit-1 — the cli-standards repository is absent\n'
fi

# --- R67's catalog rows, as consumed in the `- assumes` line (live registry).
has 'K52 rslb101-row' docs/port/PARAMETERS.md '`RSLB101` I/O → 1'
has 'K53 rslb104-row' docs/port/PARAMETERS.md '`RSLB104` config layer unreadable → 1'

# --- The probe returns the permission finding as data, and only `main` writes it.
pm="$run/review/evidence/probe/src/main.rs"
at 'K54 probe-returns-finding-as-data' "$pm" 36 'fn permission_warning(p: &Path) -> Option<String> {'
main_line="$(/usr/bin/grep -n -F 'fn main() {' "$pm" | cut -d: -f1)"
first_eprint="$(/usr/bin/grep -n -F 'eprintln!' "$pm" | cut -d: -f1 | head -1)"
printf 'K55-detail fn main at line %s; first eprintln! at line %s\n' "$main_line" "$first_eprint"
if [ "$first_eprint" -gt "$main_line" ]; then
  ok 'K55 probe-writes-stderr-only-in-main' "every eprintln! in the probe is inside fn main (line $main_line onward)"
else
  bad 'K55 probe-writes-stderr-only-in-main' "an eprintln! precedes fn main"
fi

printf 'CHECK_FAILURES=%s\n' "$fail"
[ "$fail" -eq 0 ]
