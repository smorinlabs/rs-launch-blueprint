#!/usr/bin/env bash
# shellcheck disable=SC2016  # the needles are the sources' own backtick-bearing text, quoted verbatim; nothing is meant to expand
# R56 evidence, revision 5 — the one fact revision 5 corrects, asserted at its source.
#   JA4-1  R54's status: owner-accepted at revision 3 (2026-09-18), adopting the
#          `.rslbp/rslbp_config.toml` project tier, pinned on its OWNER-ACCEPTANCES.md row
#          the way `check-r4-couplings.sh` K6 pins R55's; index-`open`; and the project tier
#          still present in R54's current working decision.
# IDs continue at K56 so every K-id is unique across the revision-4 and revision-5 checks.
# R54's current working decision is under revision, so its title and sha256 are printed as
# a detail line, never asserted, and its project-tier row is located by content, not by
# line number: a later R54 revision is a re-verify trigger, not a defect.
# Every needle is a fixed string (`/usr/bin/grep -F`). Repo-internal: no network, no .git
# needed. No absolute path is printed.
set -euo pipefail
set -o pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../../.." && pwd)"
cd "$root"

fail=0
ok()   { printf 'PASS %s — %s\n' "$1" "$2"; }
bad()  { printf 'FAIL %s — %s\n' "$1" "$2"; fail=$((fail + 1)); }
# has ID FILE NEEDLE — the fixed-string NEEDLE occurs somewhere in FILE; prints its line(s).
has() {
  local lines
  lines="$(/usr/bin/grep -n -F -- "$3" "$2" | cut -d: -f1 | tr '\n' ' ' || true)"
  if [ -n "$lines" ]; then ok "$1" "$2 carries it (line ${lines% }): $3"; else bad "$1" "$2 does not carry: $3"; fi
}
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

printf 'date-utc: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# --- JA4-1: R54 is owner-accepted at revision 3, and that acceptance adopts the project tier.
has 'K56 r54-owner-acceptance-row' docs/port/OWNER-ACCEPTANCES.md \
  '| R54 | 3 | `1348f6b314dbb938552f6aae844cb9d68b5b3b753151cc18f287cc291c96ef49` | accept | 2026-09-18 |'
has 'K57 r54-acceptance-adopts-project-tier' docs/port/OWNER-ACCEPTANCES.md \
  'project tier: the nearest .rslbp/rslbp_config.toml walking up from the working directory, stopping inclusively at the first ancestor carrying .git or a Cargo.toml that declares [workspace]'
has 'K58 r54-index-open' research/CLAUDE.md \
  '| R54 | config-discovery-tiers | bundle | py-only | DIVERGENT | — | [prompt](topics/54-config-discovery-tiers/prompts/config-discovery-tiers.prompt.md) | open |'

# --- R54's current working decision still carries the project tier.
r54=research/runs/R54/2026-09-17T033527Z-8dfef31d60fc/review/DECISION.md
has 'K59 r54-working-decision-project-tier' "$r54" \
  '| 3 | Project | nearest `.rslbp/rslbp_config.toml`, walking up from the working directory, stopping *inclusively* at the first ancestor carrying a boundary marker |'
printf 'K59-detail R54 working decision: %s; sha256 %s\n' "$(sed -n 1p "$r54")" "$(sha "$r54")"

printf 'CHECK_FAILURES=%s\n' "$fail"
[ "$fail" -eq 0 ]
