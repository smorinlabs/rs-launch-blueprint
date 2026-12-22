#!/usr/bin/env bash
# R48 mocking-crates — revision 4, narrowed C14 compatibility claim (E-1).
# Prose-narrowing revision otherwise; this script gathers no new evidence about
# any crate's fitness and changes no gate, member or version.
#
# Why it exists. Check C14 in `r48-claims-check.sh` counts two bare version-
# requirement lines in contentauth/c2pa-rs sdk/Cargo.toml — `mockall = "0.15.0"`
# and `httpmock = "0.8.3"` — but its PASS line says both members "resolve in one
# lockfile in a shipping project", and revision 3's prose repeated the stronger
# form ("resolving both crates at exactly these versions in one manifest").
# Those lines are Cargo semver requirements, not pins, and the c2pa-rs
# repository commits no Cargo.lock at all, so there are no jointly resolved
# pins to cite. The underlying co-declaration fact is true; only the
# resolution wording overstates it:
#
#     declares both version requirements in one manifest  -> C14 (re-asserted), H01 here
#     commits no Cargo.lock, so no joint pins exist      -> H02 here
#
# Script 1 (`r48-claims-check.sh`) and its log are committed artifacts that the
# round-1 empirical audit reproduced and the round-3 audits quote, so neither
# is edited. This script re-runs C14's fetch and asserts the narrowed claim
# directly, plus the lockfile-absence negative that carries the narrowing.
# Where the two logs disagree in wording, THIS one is correct and the revision
# note says so. This is the same repair shape revision 3 used for JF-9.
#
# Scope. Two HTTPS reads and a lint; nothing is built, no Rust is compiled, no
# repository state is touched. Outside this repository the script reaches two
# network hosts and nothing else: `raw.githubusercontent.com` (H01) and
# `api.github.com` through the machine's authenticated `gh` (H02).
#
# Determinism contract
# --------------------
#   * Every line beginning "# " is volatile (retrieval date, host banner).
#   * Every PASS / FAIL / SKIP line asserts a stable fact and reproduces
#     byte-for-byte:
#         bash r48-r4-c14-narrow.sh > new.log
#         diff <(grep -v '^# ' new.log) <(grep -v '^# ' r48-r4-c14-narrow.log)
#     must be empty.
#   * No download counter, star count, open-issue count, tree size or active
#     repository's pushed_at literal is printed; those drift by the hour.
#   * H02 deliberately asserts a frozen absence (contentauth/c2pa-rs commits no
#     Cargo.lock). A future FAIL there means the repository gained a lockfile,
#     which strengthens rather than weakens the compatibility story — but the
#     narrowed prose must then be re-read, not the old PASS line revived.
#   * H02 prints SKIP when `gh` is absent, so the script is runnable from a
#     clean `git archive HEAD` extraction on a machine without it.
#
# Usage: bash r48-r4-c14-narrow.sh    (runnable from any working directory)

set -uo pipefail

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
UA='rs-launch-blueprint-research/1.0'
GREP=/usr/bin/grep

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

FAILED=0
pass() { printf 'PASS %s: %s\n' "$1" "$2"; }
fail() { printf 'FAIL %s: %s\n' "$1" "$2"; FAILED=$((FAILED + 1)); }
skip() { printf 'SKIP %s: %s\n' "$1" "$2"; }

# fetch <url> <outfile> -> prints the HTTP status code, returns curl's status
fetch() {
  curl -sS -A "$UA" -o "$2" -w '%{http_code}' "$1"
}

printf '# R48 mocking-crates — revision 4 narrowed C14 compatibility claim (E-1)\n'
printf '# retrieved: %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf '# host: %s %s\n' "$(uname -s)" "$(uname -m)"
printf '# grep binary: %s (%s)\n' "$GREP" "$("$GREP" --version 2>/dev/null | head -n 1)"
printf '# This log supersedes the WORDING of the C14 PASS line in r48-claims-check.log,\n'
printf '# which says both members "resolve in one lockfile in a shipping project". That\n'
printf '# log is a committed artifact and is not edited; its line counts (1 and 1) were\n'
printf '# correct as written, and only the resolution wording overstated them.\n'
printf '#\n'

# ---------------------------------------------------------------------------
# H01 — the narrowed positive: c2pa-rs DECLARES both version requirements in
# one manifest. Same fetch and same line counts as C14; only the claim is
# narrowed from joint resolution to co-declaration.
# ---------------------------------------------------------------------------
code=$(fetch "https://raw.githubusercontent.com/contentauth/c2pa-rs/main/sdk/Cargo.toml" "$WORK/c2pa.toml") || {
  fail H01 "raw.githubusercontent.com/contentauth/c2pa-rs/main/sdk/Cargo.toml — curl failed"
  code="000"
}
if [ "$code" = "200" ]; then
  nm=$("$GREP" -c '^mockall = "0\.15\.0"$' "$WORK/c2pa.toml")
  nh=$("$GREP" -c '^httpmock = "0\.8\.3"$' "$WORK/c2pa.toml")
  if [ "$nm" = "1" ] && [ "$nh" = "1" ]; then
    pass H01 "contentauth/c2pa-rs sdk/Cargo.toml declares 1 'mockall = \"0.15.0\"' version-requirement line and 1 'httpmock = \"0.8.3\"' version-requirement line (counts by $GREP -c) — both members are co-declared in one shipping manifest as semver requirements, which is compatibility evidence short of a jointly resolved lockfile"
  else
    fail H01 "c2pa-rs sdk/Cargo.toml: mockall-0.15.0 lines $nm, httpmock-0.8.3 lines $nh (counts by $GREP -c), expected 1 and 1"
  fi
elif [ "$code" != "000" ]; then
  fail H01 "c2pa-rs sdk/Cargo.toml returned HTTP $code, expected 200"
fi

# ---------------------------------------------------------------------------
# H02 — the negative that carries the narrowing: the c2pa-rs repository
# commits no Cargo.lock, so C14's requirement lines have no jointly resolved
# pins behind them. Fail-closed: an empty or truncated tree response FAILs
# rather than passing vacuously, and a future lockfile FAILs as a tripwire.
# ---------------------------------------------------------------------------
if command -v gh > /dev/null 2>&1; then
  if gh api "repos/contentauth/c2pa-rs/git/trees/main?recursive=1" > "$WORK/tree.json" 2> /dev/null; then
    got=$(python3 - "$WORK/tree.json" <<'PY'
import json, sys
with open(sys.argv[1]) as fh:
    data = json.load(fh)
tree = data.get("tree", [])
tr = data.get("truncated", "MISSING")
locks = [t for t in tree if t.get("path", "").split("/")[-1] == "Cargo.lock"]
print("%s|%d|%d" % (tr, len(locks), len(tree)))
PY
    ) || got=""
    if [ -z "$got" ]; then
      fail H02 "could not parse the contentauth/c2pa-rs main tree payload"
    else
      tr=${got%%|*}
      rest=${got#*|}
      locks=${rest%%|*}
      total=${rest##*|}
      if [ "$tr" = "False" ] && [ "$locks" = "0" ] && [ "$total" -gt "0" ]; then
        pass H02 "api.github.com repos/contentauth/c2pa-rs main tree: truncated = false, 0 paths ending in Cargo.lock — the repository commits no lockfile, so the H01 requirement lines are semver requirements with no jointly resolved pins to cite, and C14's 'resolve in one lockfile' wording is superseded"
      elif [ "$tr" = "True" ]; then
        fail H02 "the main tree response is truncated, so lockfile absence cannot be established; refusing to pass vacuously"
      elif [ "$tr" = "MISSING" ] || [ "$total" = "0" ]; then
        fail H02 "the main tree response is empty or unparseable; refusing to pass vacuously"
      else
        fail H02 "the main tree holds $locks Cargo.lock path(s); the repository now commits a lockfile, so the narrowed prose must be re-read rather than the old C14 wording revived"
      fi
    fi
  else
    fail H02 "gh api repos/contentauth/c2pa-rs/git/trees/main?recursive=1 failed"
  fi
else
  skip H02 "gh not on PATH; api.github.com repos/contentauth/c2pa-rs/git/trees/main not queried"
fi

# ---------------------------------------------------------------------------
# H03 — the lint guarantee, extended to the script revision 4 adds. Check E05
# covers the three scripts that existed in revision 2 and check G03 the four
# that existed in revision 3; both are frozen at those numbers. This covers
# all five.
# ---------------------------------------------------------------------------
if command -v shellcheck > /dev/null 2>&1; then
  sc_out="$WORK/shellcheck.txt"
  : > "$sc_out"
  sc_fail=0
  sc_n=0
  for s in r48-claims-check.sh r48-r2-msrv-macos-spike.sh r48-r2-citations-check.sh r48-r3-tree-msrv-relabel.sh r48-r4-c14-narrow.sh; do
    if [ -f "$SCRIPT_DIR/$s" ]; then
      sc_n=$((sc_n + 1))
      shellcheck "$SCRIPT_DIR/$s" >> "$sc_out" 2>&1 || sc_fail=$((sc_fail + 1))
    fi
  done
  lines=$(wc -l < "$sc_out" | tr -d ' ')
  if [ "$sc_n" = "5" ] && [ "$sc_fail" = "0" ] && [ "$lines" = "0" ]; then
    pass H03 "shellcheck reports no findings and exits 0 for all 5 evidence scripts in this run (r48-claims-check.sh, r48-r2-msrv-macos-spike.sh, r48-r2-citations-check.sh, r48-r3-tree-msrv-relabel.sh, r48-r4-c14-narrow.sh); its output was 0 lines long"
  else
    fail H03 "shellcheck: scripts found $sc_n (expected 5), non-zero exits $sc_fail (expected 0), output lines $lines (expected 0)"
  fi
else
  skip H03 "shellcheck is not on PATH; the evidence scripts were not linted here"
fi

printf '#\n'
if [ "$FAILED" = "0" ]; then
  printf 'RESULT: all checks passed (0 FAIL)\n'
else
  printf 'RESULT: %s check(s) FAILED\n' "$FAILED"
fi
exit "$FAILED"
