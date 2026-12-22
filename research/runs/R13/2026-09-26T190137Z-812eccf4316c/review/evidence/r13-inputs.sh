#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok/bad/skip always exit 0 (final echo), so the && / || chain cannot misfire.
# R13 revision-1 synthesis — programme-input checks (I-series).
# All reads are local files. Fails the process on any FAIL.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUN="$(cd "$HERE/../.." && pwd)"
ROOT="$(cd "$RUN/../../../.." && pwd)"
DEC="$RUN/review/DECISION.md"
PASS=0; FAIL=0; SKIP=0

ok()   { PASS=$((PASS+1)); echo "PASS $1: $2"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }
skip() { SKIP=$((SKIP+1)); echo "SKIP $1: $2"; }

# I01: prompt bytes hash to the manifest's recorded prompt hash.
GOT_PROMPT="$(shasum -a 256 "$RUN/inputs/prompt.md" | awk '{print $1}')"
WANT_PROMPT="$(python3 -c "import json; print(json.load(open('$RUN/manifest.json'))['input_hashes']['prompt'])")"
if [ "$GOT_PROMPT" = "$WANT_PROMPT" ] && [ "$GOT_PROMPT" = "de076d46d1f8ad670158ee85664f50049d0f630836469f2d151b39f5a26ed5bb" ]; then
  ok "I01" "prompt sha256 $GOT_PROMPT"
else
  bad "I01" "prompt $GOT_PROMPT vs manifest $WANT_PROMPT"
fi

# I02-I06: assumes lines byte-identical to the live registries.
python3 - "$ROOT" "$DEC" "$RUN/inputs/parameters.json" > "$HERE/.assumes.out" 2>&1 <<'PYEOF' || true
import json, sys
root, dec, params = sys.argv[1], sys.argv[2], sys.argv[3]
fails = []
# Live registry values from docs/port/PARAMETERS.md (single table, one row per param).
reg = {}
for line in open(root + '/docs/port/PARAMETERS.md', encoding='utf-8'):
    if line.startswith('| ') and not line.startswith('| param |') and not line.startswith('|---'):
        f = [c.strip() for c in line.strip().split('|')]
        if len(f) >= 6:
            reg[f[1]] = f[4]
# DECISION assumes lines.
got = {}
in_params = False
for line in open(dec, encoding='utf-8'):
    if line.startswith('## Parameters'):
        in_params = True
        continue
    if in_params and line.startswith('## '):
        break
    s = line.strip()
    if in_params and s.startswith('- assumes '):
        body = s[len('- assumes '):]
        p, v = body.split(' = ', 1)
        got[p] = v
ids = {'msrv-policy': 'I02', 'rust-edition': 'I03', 'target-os-matrix': 'I04', 'license': 'I05', 'ci-job-structure': 'I06'}
for p, i in ids.items():
    if p not in got:
        print(f'FAIL {i}: assumes {p} missing from DECISION'); fails.append(i)
    elif p not in reg:
        print(f'FAIL {i}: {p} missing from registry'); fails.append(i)
    elif got[p] != reg[p]:
        print(f'FAIL {i}: assumes {p} differs from registry ({len(got[p])} vs {len(reg[p])} bytes)'); fails.append(i)
    else:
        print(f'PASS {i}: assumes {p} byte-identical ({len(got[p])} bytes)')
# ci-job-structure also matches the run's parameters.json snapshot.
pj = {e['param']: e['value'] for e in json.load(open(params, encoding='utf-8'))}
if pj.get('ci-job-structure') != reg.get('ci-job-structure'):
    print('FAIL I06b: parameters.json R11 value differs from registry'); fails.append('I06b')
else:
    print(f"PASS I06b: parameters.json R11 value matches registry ({len(pj['ci-job-structure'])} bytes)")
sys.exit(1 if fails else 0)
PYEOF
cat "$HERE/.assumes.out"
PASS=$((PASS + $(grep -c "^PASS" "$HERE/.assumes.out" || true)))
FAIL=$((FAIL + $(grep -c "^FAIL" "$HERE/.assumes.out" || true)))
rm -f "$HERE/.assumes.out"

# I07: prerequisites pin the accepted R11 decision; R11 topic DECISION exists.
R11PIN="$(python3 -c "import json; print(json.load(open('$RUN/inputs/prerequisites.json'))['R11']['decision'])")"
if [ -f "$ROOT/research/topics/11-ci-workflow-job-structure/DECISION.md" ]; then
  R11LIVE="$(shasum -a 256 "$ROOT/research/topics/11-ci-workflow-job-structure/DECISION.md" | awk '{print $1}')"
  if [ "$R11PIN" = "$R11LIVE" ]; then
    ok "I07" "R11 prerequisite current: $R11PIN"
  else
    bad "I07" "R11 prerequisite pin $R11PIN vs live $R11LIVE"
  fi
else
  bad "I07" "R11 topic DECISION missing"
fi

# I08: no CONFLICT action lines in either raw report (line-start match only).
if grep -q "^CONFLICT:" "$RUN/raw/muse.md" "$RUN/raw/opus.md" 2>/dev/null; then
  bad "I08" "raw reports carry a CONFLICT line"
else
  ok "I08" "no ^CONFLICT: lines in raw/muse.md or raw/opus.md"
fi

# I09: no BASELINE-REVIEW action lines in either raw report.
if grep -q "^BASELINE-REVIEW:" "$RUN/raw/muse.md" "$RUN/raw/opus.md" 2>/dev/null; then
  bad "I09" "raw reports carry a BASELINE-REVIEW line"
else
  ok "I09" "no ^BASELINE-REVIEW: lines in raw reports"
fi

# I10: both raw reports exist and are nonempty; engine self-identification.
if [ -s "$RUN/raw/muse.md" ] && [ -s "$RUN/raw/opus.md" ]; then
  ok "I10" "raw/muse.md + raw/opus.md present ($(wc -l < "$RUN/raw/muse.md")+$(wc -l < "$RUN/raw/opus.md") lines)"
else
  bad "I10" "raw report missing or empty"
fi
grep -q "Engine: \`muse\`" "$RUN/raw/muse.md" && ok "I11" "muse leg self-identifies" || bad "I11" "muse identity line missing"
grep -q "claude-opus-5-5" "$RUN/raw/opus.md" && ok "I12" "opus leg self-identifies claude-opus-5-5" || bad "I12" "opus identity line missing"

# I13-I15: cited raw-report anchors exist.
grep -q "cargo-deny 0.20.2\` via \`EmbarkStudios/cargo-deny-action v2.1.1" "$RUN/raw/muse.md" && ok "I13" "muse recommendation anchor" || bad "I13" "muse anchor missing"
grep -q "One stack, three tiers — A2" "$RUN/raw/opus.md" && ok "I14" "opus recommendation anchor" || bad "I14" "opus anchor missing"
grep -q "662 GHSA-reviewed" "$RUN/raw/opus.md" && ok "I15" "opus 662-gap anchor" || bad "I15" "opus gap anchor missing"

# I16: DECISION shape — exactly the four H2s, in order (revision 1: no Supersedes).
H2S="$(grep "^## " "$DEC" | tr '\n' '|')"
if [ "$H2S" = "## Decision|## Parameters|## Empirical check|## Engines|" ]; then
  ok "I16" "DECISION H2 shape exact"
else
  bad "I16" "H2 shape: $H2S"
fi

# I17-I18: ledger rows cited.
grep -q "| R13 dependency-vulnerability-scanning |" "$ROOT/docs/port/DIVERGENCE-ANALYSIS.md" && ok "I17" "DIVERGENCE R13 row" || bad "I17" "DIVERGENCE R13 row missing"
grep -q "| F049 | Always-on SCA audit" "$ROOT/docs/port/COMMONALITY.md" && ok "I18" "COMMONALITY F049 row" || bad "I18" "F049 row missing"

# I19: R11 slot row for R13 (step of check unless...) — the adjudicated tension.
grep -q "a \*\*step\*\* of \`check\` unless it needs \`cargo metadata\`" "$ROOT/research/topics/11-ci-workflow-job-structure/DECISION.md" && ok "I19" "R11 slot row text" || bad "I19" "R11 slot row missing"

# I20: R11 owned-value partition rule routes non-compiling checks to hygiene.
grep -q "a check that compiles nothing is a step of hygiene" "$ROOT/docs/port/PARAMETERS.md" && ok "I20" "registry partition rule" || bad "I20" "partition rule missing from registry"

# I21: R20 full-SHA rule for non-actions/github owners.
grep -q "pinned to a full 40-character commit SHA" "$ROOT/research/topics/20-third-party-action-pinning-policy/DECISION.md" && ok "I21" "R20 SHA rule" || bad "I21" "R20 rule missing"

# I22: R34 names R13 as schedule owner.
grep -q "R13 owns the vulnerability-scan schedule" "$ROOT/research/topics/34-scheduled-freshness-lanes/DECISION.md" && ok "I22" "R34 schedule ownership" || bad "I22" "R34 handoff missing"

# I23: R19 github-actions ecosystem entry exists.
grep -q 'package-ecosystem: "github-actions"' "$ROOT/research/topics/19-dependabot-config-shape/DECISION.md" && ok "I23" "R19 github-actions entry" || bad "I23" "R19 entry missing"

# I24: R42 generic install-tool recipe over a declared tool table.
grep -q "generic.*\`install-tool <spec>\` recipe" "$ROOT/research/topics/42-dev-toolchain-provisioning/DECISION.md" && ok "I24" "R42 install-tool shape" || bad "I24" "R42 shape missing"

# I25: R02 still open (bans re-verify trigger live).
if [ -f "$ROOT/research/topics/02-crate-boundary-enforcement/DECISION.md" ]; then
  bad "I25" "R02 DECISION now exists — re-verify trigger fired"
else
  ok "I25" "R02 open (no DECISION.md)"
fi

# I26: R11 fixture puts hygiene on ubuntu-latest (single runner).
HYG="$(grep -A2 "^  hygiene:" "$ROOT/research/runs/R11/2026-09-18T215915Z-7fbece2a29a7/review/evidence/ci.candidate.r2.yml" | grep "runs-on:")"
if [ "$HYG" = "    runs-on: ubuntu-latest" ]; then
  ok "I26" "hygiene runs-on ubuntu-latest"
else
  bad "I26" "hygiene runner: $HYG"
fi

# I27: R42 presence-test precedent ran cargo audit (cross-confirmation).
grep -q "cargo audit --version.*cargo-audit-audit 0.22.1" "$ROOT/research/topics/42-dev-toolchain-provisioning/DECISION.md" && ok "I27" "R42 cargo-audit precedent" || bad "I27" "R42 audit line missing"

# I28: R11 anticipates install-action entering through slots.
grep -q 'taiki-e/install-action` are examples' "$ROOT/research/topics/11-ci-workflow-job-structure/DECISION.md" && ok "I28" "R11 install-action slot anticipation" || bad "I28" "R11 install-action line missing"

# I29: owner licence ruling for tools recorded in the execution ledger.
grep -q "OWNER RULING, 2026-09-12" "$ROOT/docs/planning/p02/execution-ledger.md" && grep -q "no licence check for any tool or library" "$ROOT/docs/planning/p02/execution-ledger.md" && ok "I29" "2026-09-12 no-licence-check ruling" || bad "I29" "licence ruling missing"

echo "inputs: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
[ "$FAIL" -eq 0 ]
