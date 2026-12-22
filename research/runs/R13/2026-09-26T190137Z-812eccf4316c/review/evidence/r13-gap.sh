#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok/bad/skip always exit 0 (final echo), so the && / || chain cannot misfire.
# R13 revision-1 synthesis — GHSA-vs-RustSec coverage-gap recount (G-series).
# The match re-runs offline from committed inputs; two live spot checks confirm
# the gap is real today.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
GAP="$HERE/gap"
PASS=0; FAIL=0; SKIP=0

ok()   { PASS=$((PASS+1)); echo "PASS $1: $2"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }
skip() { SKIP=$((SKIP+1)); echo "SKIP $1: $2"; }

# G0: gap inputs are among the integrity-guarded bytes (S0 covers content).
for F in ghsa-slim.json ghsa-unmatched.json rustsec-ids.json advisory-db-head.txt; do
  if grep -q "gap/$F" "$HERE/SHA256SUMS-r13" 2>/dev/null; then ok "G0" "$F guarded by SHA256SUMS-r13"; else bad "G0" "$F not in SHA256SUMS-r13"; fi
done

# G1-G6: offline re-match (independent implementation of the opus heuristic).
python3 - "$GAP" > "$HERE/.gap.out" 2>&1 <<'PYEOF' || true
import json, re, sys
G = sys.argv[1]
fails = []
def check(i, cond, msg):
    print(('PASS ' if cond else 'FAIL ') + f'{i}: {msg}')
    if not cond: fails.append(i)
recs = json.load(open(f'{G}/ghsa-slim.json'))
ids = json.load(open(f'{G}/rustsec-ids.json'))
check('G1', len(recs) == 1578, f'{len(recs)} reviewed rust advisories in slim input')
CG, CC, CR = set(ids['ghsa']), set(ids['cve']), set(ids['rustsec'])
rs_re = re.compile(r'RUSTSEC-\d{4}-\d{4}')
un = []
for a in recs:
    cg = {a['ghsa_id']} | {x for x in (a.get('aliases') or []) if x.startswith('GHSA-')}
    cc = ({a['cve_id']} if a.get('cve_id') else set()) | {x for x in (a.get('aliases') or []) if x.startswith('CVE-')}
    rr = set()
    for r in (a.get('references') or []):
        rr.update(rs_re.findall(r if isinstance(r, str) else r.get('url', '')))
    if not ((cg & CG) or (cc & CC) or (rr & CR)):
        un.append(a)
check('G2', len(un) == 663, f'{len(un)} GHSA-reviewed advisories with no RustSec alias')
from collections import Counter
sev = Counter(x.get('severity') for x in un)
check('G3', dict(sev) == {'medium': 296, 'high': 226, 'critical': 48, 'low': 93}, f'severity {dict(sev)}')
y26 = sum(1 for x in un if (x.get('published_at') or '') >= '2026-01-01')
check('G4', y26 == 379, f'{y26} unmatched published in 2026')
have = {x['ghsa_id'] for x in un}
check('G5', 'GHSA-5hq8-qhww-jm7q' in have and 'GHSA-33f5-2c5q-wgwj' in have, 'spot IDs unmatched')
check('G6', ids['head'] == 'e2111519ba6d14a5da59a7b2e5c8083ae8a37c01' and ids['files'] == 1251, f"advisory-db {ids['head'][:8]} {ids['files']} files")
disk = {x['ghsa_id'] for x in json.load(open(f'{G}/ghsa-unmatched.json'))}
check('G6b', disk == have, 'committed unmatched.json equals recomputed set')
sys.exit(1 if fails else 0)
PYEOF
cat "$HERE/.gap.out"
PASS=$((PASS + $(grep -c "^PASS" "$HERE/.gap.out" || true)))
FAIL=$((FAIL + $(grep -c "^FAIL" "$HERE/.gap.out" || true)))
rm -f "$HERE/.gap.out"

# G7: live spot — GHSA-5hq8 is high-severity with no alias (RustSec cannot link it).
if A="$(gh api advisories/GHSA-5hq8-qhww-jm7q --jq '{severity, aliases}' 2>/dev/null)" && [ -n "$A" ]; then
  echo "$A" | grep -q '"high"' && echo "$A" | grep -q '"aliases": *null' && ok "G7" "GHSA-5hq8 high + aliases-null live" || bad "G7" "GHSA-5hq8 live: $A"
else skip "G7" "GHSA fetch failed"; fi

# G8: live spot — RustSec carries no libp2p-quic advisory directory.
if gh api "repos/RustSec/advisory-db/contents/crates/libp2p-quic" >/dev/null 2>&1; then
  bad "G8" "advisory-db gained crates/libp2p-quic (gap spot closed)"
else
  ok "G8" "advisory-db crates/libp2p-quic still 404"
fi

echo "gap: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
[ "$FAIL" -eq 0 ]
