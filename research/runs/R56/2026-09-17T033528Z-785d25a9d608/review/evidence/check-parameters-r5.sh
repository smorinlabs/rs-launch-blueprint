#!/usr/bin/env bash
# R56 evidence, revision 5 — `check-parameters-r4.sh` reissued as a NEW file, for the same
# reason revision 4 reissued revision 3's: PA6 and PA6c pin the title's and the revision
# note's revision number, so retitling DECISION.md to revision 5 makes the revision-4
# script fail PA6. The revision-4 script and its log are NOT edited or rerun into place;
# they stay as the record of what revision 4 ran.
# Changes from revision 4, and nothing else:
#   PA6/PA6c  re-pinned to revision 5.
#   PA17.n    sha256 pins, asserted, for the six revision-4 evidence artifacts.
#   PA18      the revision-4 snapshot hashes to revision 4's sha256 (145ac5d7...).
# Everything else is carried over unchanged: the `- assumes` diff against the live
# registry (PA1-PA3), the H2 set (PA4-PA7), the sensitive-pattern search over every file
# under review/ (PA8), the fixture rules (PA9-PA10c) with auditor files and frozen
# snapshots excluded from the census by pattern, and the revision-1/-2/-3 pins
# (PA12-PA16).
# Every assertion id is unique: per-fixture repeats carry `.1`/`.2` suffixes.
# Repo-internal: no network, no .git needed.
set -euo pipefail
set -o pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../../.." && pwd)"
decision="$(cd "$here/.." && pwd)/DECISION.md"
cd "$root"

review_root="$(cd "$here/.." && pwd)"
fail=0
ok()   { printf 'PASS %s — %s\n' "$1" "$2"; }
bad()  { printf 'FAIL %s — %s\n' "$1" "$2"; fail=$((fail + 1)); }
want() { if [ "$2" = "$3" ]; then ok "$1" "$3"; else bad "$1" "expected [$2], got [$3]"; fi; }

printf 'date-utc: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
# Printed relative to the repository root, so this log does not differ between a working
# tree and a `git archive HEAD` extraction.
printf 'decision: %s\n' "${decision#"$root"/}"
printf 'decision sha256: %s\n' "$(shasum -a 256 "$decision" | cut -d' ' -f1)"

work="$(mktemp -d "${TMPDIR:-/tmp}/r56params-r5-XXXXXX")"
trap 'rm -rf "$work"' EXIT

# 1. Regenerate the expected lines from the registry, with the validator's own table parser.
python3 - "$work/expected.txt" <<'PY'
import sys, pathlib
text = pathlib.Path("docs/port/PARAMETERS.md").read_text()
header, values = None, {}
for line in text.splitlines():
    cells = [p.strip() for p in line.strip().strip("|").split("|")]
    if {"param", "kind", "owner", "value"}.issubset(cells):
        header = {n: i for i, n in enumerate(cells)}
    elif header is not None and len(cells) >= len(header) and cells[header["param"]]:
        values[cells[header["param"]]] = {n: cells[i] for n, i in header.items()}
fixed = [p for p, r in values.items() if r["kind"] == "fixed"]
consumed = ["error-taxonomy-exit-codes"]   # the prompt's only `- consumes:` entry
order = ["msrv-policy", "rust-edition", "target-os-matrix", "license"] + consumed
assert sorted(fixed) == sorted(order[:4]), "the registry's fixed set moved: %s" % sorted(fixed)
pathlib.Path(sys.argv[1]).write_text(
    "".join("- assumes %s = %s\n" % (p, values[p]["value"]) for p in order))
PY

# 2. Extract the decision's own `- assumes` lines, in file order.
/usr/bin/grep '^- assumes ' "$decision" > "$work/actual.txt"

want 'PA1 assumes-line-count' '5' "$(/usr/bin/wc -l < "$work/actual.txt" | tr -d ' ')"
if diff -u "$work/expected.txt" "$work/actual.txt" > "$work/params.diff"; then
  ok 'PA2 assumes-byte-identical-to-registry' 'diff against lines regenerated from docs/port/PARAMETERS.md is empty'
else
  bad 'PA2 assumes-byte-identical-to-registry' "$(cat "$work/params.diff")"
fi

# 3. This item owns nothing, so `## Parameters` must carry no `- owns` line at all.
want 'PA3 no-owns-line' '0' "$(/usr/bin/grep -c '^- owns ' "$decision" || true)"

# 4. The H2 set the packaging validator requires, in order, and nothing else.
/usr/bin/grep '^## ' "$decision" > "$work/h2.txt"
printf '## Decision\n## Parameters\n## Empirical check\n## Engines\n' > "$work/h2-expected.txt"
if diff -u "$work/h2-expected.txt" "$work/h2.txt" > "$work/h2.diff"; then
  ok 'PA4 h2-set' 'Decision, Parameters, Empirical check, Engines — in order, with no Supersedes'
else
  bad 'PA4 h2-set' "$(cat "$work/h2.diff")"
fi
want 'PA5 principles-h3' '1' "$(/usr/bin/grep -c '^### Principles and implementation$' "$decision" || true)"
want 'PA6 title' '1' \
  "$(/usr/bin/grep -c '^# 2026-09-27 — R56 — config-secret-policy (bundle, Deep) — decision (revision 5)$' "$decision" || true)"
want 'PA6b no-supersedes' '0' "$(/usr/bin/grep -c '^## Supersedes' "$decision" || true)"
want 'PA6c revision-note' '1' "$(/usr/bin/grep -c '^\*\*Revision note (revision 5)\.\*\*' "$decision" || true)"
want 'PA6d revision-history' '1' "$(/usr/bin/grep -c '^\*\*Revision history\.\*\*' "$decision" || true)"
want 'PA7 one-re-verify-line' '1' "$(/usr/bin/grep -c '^re-verify: ' "$decision" || true)"

# 5. No personal email and no real credential bytes anywhere in the committed review tree.
#    The synthetic probe fixture is a separate rule: it is not a credential, but it must
#    appear in NO log, which is what "no credential bytes in any log" actually asks.
leak=0
# The assertion ids are numbered rather than named, and the messages never echo the
# pattern, so THIS script's own log can never match its own search on a later rerun —
# a self-reference that would otherwise make the check fail the second time it is run.
i=0
for pattern in 'steve@conceptm.com' 'ghp_' 'github_pat_' 'AKIA' 'xox'; do
  i=$((i + 1))
  hits="$(/usr/bin/grep -rl -- "$pattern" "$review_root" 2> /dev/null | /usr/bin/grep -v 'check-parameters' || true)"
  n="$(printf '%s' "$hits" | /usr/bin/grep -c . || true)"
  if [ "$n" = "0" ]; then
    ok "PA8.${i} sensitive-pattern-absent" 'no file under review/ contains it, excluding the check-parameters scripts, which name the patterns they search for (binary /usr/bin/grep)'
  else
    bad "PA8.${i} sensitive-pattern-absent" "$n file(s) under review/ contain pattern ${i}: $hits"
    leak=$((leak + 1))
  fi
done

# Census exclusions, by pattern (EA-1): auditor-owned files and frozen prior-revision
# snapshots at the top of review/. The pattern is anchored so no other file can match it.
census_exclude='^(audit-[^/]*\.md|R56-r[0-9]+-snapshot\.md)$'
census() {
  /usr/bin/grep -rl -- "$1" "$review_root" 2> /dev/null | /usr/bin/grep -v 'check-parameters' \
    | sed "s|^${review_root}/||" | { /usr/bin/grep -Ev "$census_exclude" || true; } | sort | tr '\n' ' '
}

# The probe fixture string. It is a synthetic value invented for this run, never a real
# credential, and it is legitimately present in exactly three non-log, non-auditor files:
# the probe source that defines it, the check script that runs the leak census for it, and
# the decision sentence that quotes that census command. It must be in no log at all.
fixture='sk_live_R56PROBE_DO_NOT_LOG'
log_hits="$(/usr/bin/grep -rl -- "$fixture" "$here"/*.log 2> /dev/null || true)"
log_n="$(printf '%s' "$log_hits" | /usr/bin/grep -c . || true)"
want 'PA9 fixture-absent-from-every-log' '0' "$log_n"
want 'PA10 fixture-only-in-the-three-expected-files' \
  'DECISION.md evidence/check-probe.sh evidence/probe/src/main.rs ' "$(census "$fixture")"

# Revision 2's probe has two fixtures of its own. Same rule: in no log, and outside auditor
# files and snapshots in only the files that must name them — which at revision 3 includes
# the reissued probe check, whose header names both.
i=0
for f2 in sk_live_R56R2_STORED_DO_NOT_LOG sk_live_R56R2_CONFIG_DO_NOT_LOG; do
  i=$((i + 1))
  l2="$(/usr/bin/grep -rl -- "$f2" "$here"/*.log 2> /dev/null || true)"
  want "PA10b.${i} r2-fixture-absent-from-every-log" '0' "$(printf '%s' "$l2" | /usr/bin/grep -c . || true)"
  want "PA10c.${i} r2-fixture-only-in-the-four-expected-files" \
    'DECISION.md evidence/check-probe-r2.sh evidence/check-probe-r3.sh evidence/probe-r2/src/main.rs ' "$(census "$f2")"
done

want 'PA11 no-leaks' '0' "$leak"

# EA-3: prior-revision artifacts must be byte-identical to what their revision committed.
# Each value is pinned here and ASSERTED; revision 2 only printed them. The revision-1
# values are the ones revision 2's log recorded; the revision-2 values were read at
# revision 3 and match the blobs at HEAD e0b0d1c1.
pin() {
  local id="$1" rel="$2" sha="$3"
  if [ -f "$here/$rel" ]; then
    want "$id sha256 $rel" "$sha" "$(shasum -a 256 "$here/$rel" | cut -d' ' -f1)"
  else
    bad "$id sha256 $rel" 'file is missing'
  fi
}
i=0
while read -r rel sha; do
  i=$((i + 1)); pin "PA12.${i}" "$rel" "$sha"
done << 'PINS'
check-standard.sh 04bf4f067001db2e090098b3512925a7f3a682d85739597c47b5b7dbcb4b847a
check-standard.log 568253018c581bb98d189c55787276a48dd4ceb1af62dbd048dbc03c58a8fb69
check-siblings.sh 672483deee1f095d4225847f08a63b79d748c417a3a42b6ecd04d83d56c57a02
check-siblings.log 5a9634b5ff4e7843c45c04848309f69e6bbb78445f1dadec0a2d7ab76afc7d79
check-registry.sh 17156fcb53f0dcc005613a44fa056dd4bbdbe8eab292d49934f6b19c3229acf1
check-registry.log d5765ea8ed197f368f82e265a0dd428046667dc8a57865249bff78b99c611a70
check-probe.sh 7ab23442ec1a170d11ac92771fed2318931f47dd8a15361424b910608eb7653c
check-probe.log ec5bf07be3f421e8d4db63f57b586b290db8500e08b61b2e85adb90e9f1f1a26
check-parameters.sh 1b09b4d2cb9ff844ffeaa23a796941d28256f8302a3cc9e6c5525544bacafe77
check-parameters.log 50ddf40ef017334ccbb08c2d1266ae90a44a3a603fe39583bb3700586b223b2b
refresh-snapshots.sh bf5c34cbd1d8f3edfa7788afd40416afaabe832e725f1b2130b8d6eb40bd58b2
probe/Cargo.toml 5c1c4c8f2694d16c0a2e570a98a7aa12991055b76ae0d9935d7b1aa2a1ded4cd
probe/Cargo.lock 0748393d7ab4708fe84ab7fe785b3c71881f2a7fe55a8f8ed354b99e8ccbde72
probe/src/main.rs f252c136dd484c44cfb54e28afad1e11581de1fa17ed94abfff668483d557ef3
PINS
i=0
while read -r rel sha; do
  i=$((i + 1)); pin "PA13.${i}" "$rel" "$sha"
done << 'PINS'
check-parameters-r2.sh 0e2e08cc83fc29ce36c3d2c09ebf6ddf7d869f84088cb722d66c054d9414652b
check-parameters-r2.log f7491d208253335af35fd8a78dd0faccb8ab5095ea2b33bac66af6b4f717c743
check-probe-r2.sh 18e5bf4d7a621c9d2d7168d3433b82191a95854a0492d309e97730b40facb2d1
check-probe-r2.log 0d1b5f1adef500995652f766a8b4f27e425da74b4513c3cd1c7f713b059119e0
probe-r2/Cargo.toml 25d5d4a5ba212e0955a668615cfe5837b781fa2f5333d07bc26445b506d137d5
probe-r2/Cargo.lock ac16a56f1f8d001a2e79170f227491ffdffdcbc130352fd71de88e81fc9922ba
probe-r2/src/main.rs a7ce2f4d2fa2c6a73acd9e8214d0454bf014207c5eb76d5a9d401ca6886e9bc9
PINS

# The revision-2 snapshot is the verbatim decision revision 2 audits were bound to.
want 'PA14 r2-snapshot-sha256' 'c2b4da75656ec364cc6c1fc019de7eee1eb76dbe081617c9d0510c19aa91c058' \
  "$(shasum -a 256 "$review_root/R56-r2-snapshot.md" 2> /dev/null | cut -d' ' -f1)"

# Revision 3's evidence, pinned at the bytes revision 3's audits reran (read before any
# revision-4 run). check-parameters-r3.log carries revision 3's own sha256 on its line 3.
i=0
while read -r rel sha; do
  i=$((i + 1)); pin "PA15.${i}" "$rel" "$sha"
done << 'PINS'
check-parameters-r3.sh 1a17a2d98f4ee67847f3385730782454ff7cd9b8c694401cc07a4a5ac4582006
check-parameters-r3.log d7c7ac22a76ac2c3de9d7fee0b9123ff1411d6277963523e6e932428c9db15df
check-probe-r3.sh 42e3a9fcc0c91a9932c913c6bc09da9888ae7313cea2f21bb53b072230e18c3e
check-probe-r3.log 13def55fd97386846f084ba4e955e9beab1a1abef1ea9642811075dbbfd7cd7e
check-probe-r3.unset.log dce90ed3f59e186c91a7892261ea0440461cba7013ed59dccbf5262dd1d16a9b
check-r3-mutation.sh ce58b513ac847e773e13e3e1869f7f20193bdb8ad1cc1b720780d62784107d89
check-r3-mutation.log d759d9791ba4fc9c9c7a688941738cda422b1f92018adb6a5f4bcbca57ae0d27
PINS

# The revision-3 snapshot is the verbatim decision revision 3's audits were bound to.
want 'PA16 r3-snapshot-sha256' '289422e82973520f0e1c2d6e0da83159f0ad5e0ebcbd303f6db6d1d3ccbd9dd1' \
  "$(shasum -a 256 "$review_root/R56-r3-snapshot.md" 2> /dev/null | cut -d' ' -f1)"

# Revision 4's evidence, pinned at the bytes revision 4's audits read and reran (read
# before any revision-5 run). check-parameters-r4.log carries revision 4's own sha256 on
# its line 3.
i=0
while read -r rel sha; do
  i=$((i + 1)); pin "PA17.${i}" "$rel" "$sha"
done << 'PINS'
check-parameters-r4.sh c8bb4f2d9852cd9f6b2e1819086da6e2f3d098da25efed5f2279c4446b316280
check-parameters-r4.log 91349c8791de44495e019080df2456b7fe4cd4a9a66df961fc7a3a5c209d4722
check-r4-mutation.sh bd3a3ca73cf8142d10284e2c4c838742ce74ef9d198c4e63a0e86aa702d3d986
check-r4-mutation.log c4417d03ed61285b80df78362632989b08c3b5ab7d1bcb0a4ac8116e9c4f3a0c
check-r4-couplings.sh 36493c9fa0f89d039dfae4d9be33d27e4c5abc38e767f49244a1c6da1329b135
check-r4-couplings.log a6a3f774cb23a5c59300dcd0846708d8a7281e9e0d4af6bd156a66c7f3eff952
PINS

# The revision-4 snapshot is the verbatim decision revision 4's audits were bound to.
want 'PA18 r4-snapshot-sha256' '145ac5d7c64819a8a55cda7780e83e913c073b37e18a5acf8f52268a2fb7a776' \
  "$(shasum -a 256 "$review_root/R56-r4-snapshot.md" 2> /dev/null | cut -d' ' -f1)"

printf 'CHECK_FAILURES=%s\n' "$fail"
[ "$fail" -eq 0 ]
