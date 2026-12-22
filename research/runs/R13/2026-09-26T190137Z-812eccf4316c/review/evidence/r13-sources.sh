#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok/bad/skip always exit 0 (final echo), so the && / || chain cannot misfire.
# R13 revision-1 synthesis — source-figure checks (S-series) + live pinned-content
# re-fetch checks (L-series). Snapshot asserts are offline; L-checks fetch
# immutable pinned content and byte-compare to snapshots (SKIP on network failure).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SNAP="$HERE/snapshots"
PASS=0; FAIL=0; SKIP=0

ok()   { PASS=$((PASS+1)); echo "PASS $1: $2"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }
skip() { SKIP=$((SKIP+1)); echo "SKIP $1: $2"; }

# S0: integrity of every committed evidence byte.
if (cd "$HERE" && shasum -a 256 -c SHA256SUMS-r13 > /dev/null 2>&1); then
  N="$(wc -l < "$HERE/SHA256SUMS-r13" | tr -d ' ')"
  ok "S0" "SHA256SUMS-r13 verifies ($N files)"
else
  bad "S0" "SHA256SUMS-r13 mismatch"
fi

# S1-S17 + S41-S44: JSON snapshot asserts (offline).
python3 - "$SNAP" > "$HERE/.sources.out" 2>&1 <<'PYEOF' || true
import json, sys
from datetime import datetime
S = sys.argv[1]
def J(n): return json.load(open(f'{S}/{n}'))
fails = []
def check(i, cond, msg):
    print(('PASS ' if cond else 'FAIL ') + f'{i}: {msg}')
    if not cond: fails.append(i)
a = J('crates-cargo-audit.json')['crate']; d = J('crates-cargo-deny.json')['crate']
check('S1', (a['downloads'], a['recent_downloads'], a.get('max_version')) == (12341859, 3546867, '0.22.2'), f"cargo-audit {a['downloads']}/{a['recent_downloads']}/{a.get('max_version')}")
check('S2', (d['downloads'], d['recent_downloads'], d.get('max_version')) == (5947631, 1721281, '0.20.2'), f"cargo-deny {d['downloads']}/{d['recent_downloads']}/{d.get('max_version')}")
av = J('crates-cargo-audit-versions.json')['versions'][0]; dv = J('crates-cargo-deny-versions.json')['versions'][0]
check('S3', av['num'] == '0.22.2' and av['created_at'].startswith('2026-06-05T12:33:04') and av['yanked'] is False and av.get('rust_version') == '1.88', f"audit newest {av['num']} {av['created_at']} rust {av.get('rust_version')}")
check('S4', dv['num'] == '0.20.2' and dv['created_at'].startswith('2026-07-09T17:58:09') and dv['yanked'] is False and dv.get('rust_version') == '1.88.0', f"deny newest {dv['num']} {dv['created_at']} rust {dv.get('rust_version')}")
r = J('gh-rustsec_rustsec.json'); e = J('gh-EmbarkStudios_cargo-deny.json'); o = J('gh-google_osv-scanner.json')
check('S5', (r['stargazers_count'], r['archived'], r['pushed_at']) == (1956, False, '2026-09-25T09:35:20Z'), 'rustsec/rustsec 1956/false/2026-09-25')
check('S6', (e['stargazers_count'], e['archived'], e['pushed_at']) == (2434, False, '2026-09-18T11:59:03Z'), 'cargo-deny 2434/false/2026-09-18')
check('S7', (o['stargazers_count'], o['archived']) == (11092, False), f"osv-scanner 11092/false (pushed {o['pushed_at']})")
check('S8', J('issues-open-rustsec_rustsec.json')['total_count'] == 102, 'rustsec open issues 102')
check('S9', J('issues-open-EmbarkStudios_cargo-deny.json')['total_count'] == 81, 'deny open issues 81')
check('S10', J('issues-open-google_osv-scanner.json')['total_count'] == 92, 'osv open issues 92')
rl = lambda n: J(n)
check('S11', (rl('rel-latest-EmbarkStudios_cargo-deny-action.json')['tag_name'], rl('rel-latest-EmbarkStudios_cargo-deny-action.json')['published_at'][:10]) == ('v2.1.1', '2026-07-13'), 'deny-action latest v2.1.1 2026-07-13')
check('S12', (rl('rel-latest-google_osv-scanner-action.json')['tag_name'], rl('rel-latest-google_osv-scanner-action.json')['published_at'][:10]) == ('v2.6.0', '2026-09-14'), 'osv-action latest v2.6.0 2026-09-14')
check('S13', (rl('rel-latest-rustsec_audit-check.json')['tag_name'], rl('rel-latest-rustsec_audit-check.json')['published_at'][:10]) == ('v2.0.0', '2024-09-23'), 'audit-check latest v2.0.0 2024-09-23')
check('S14', (rl('rel-latest-taiki-e_install-action.json')['tag_name'], rl('rel-latest-taiki-e_install-action.json')['published_at'][:10]) == ('v2.87.21', '2026-09-26'), 'install-action latest v2.87.21 2026-09-26')
aa = J('rel-audit-0222-assets.json')['assets']; oa = J('rel-osv-260-assets.json')['assets']; da = J('rel-deny-0202-assets.json')['assets']
check('S15', any('aarch64-apple-darwin' in x for x in aa) and any('x86_64-unknown-linux-gnu' in x for x in aa), 'audit 0.22.2 darwin+linux assets')
check('S16', 'osv-scanner_darwin_arm64' in oa and 'osv-scanner_linux_amd64' in oa, 'osv 2.6.0 darwin+linux assets')
check('S17', any('aarch64-apple-darwin' in x for x in da) and any('x86_64-unknown-linux-musl' in x for x in da), 'deny 0.20.2 darwin+linux assets')
# S41-S43: responsiveness recomputed from slim snapshots (maintainer method).
def ts(s): return datetime.fromisoformat(s.replace('Z', '+00:00')).timestamp()
def resp(n, extra):
    d = J(f'resp-{n}.json'); lat, un = [], []
    for it in d:
        m = [c for c in it['comments'] if (c['assoc'] in ('OWNER', 'MEMBER', 'COLLABORATOR') or c['login'] in extra) and c['login'] != it['author']]
        if m: lat.append(round((ts(m[0]['created_at']) - ts(it['created_at'])) / 86400, 3))
        else: un.append(it['number'])
    lat.sort(); return lat, un
ld, ud = resp('EmbarkStudios_cargo-deny', {'Jake-Shadle', 'repi'})
check('S41', ld == [] and ud == [898, 896, 894, 892, 891, 889, 878, 874, 873, 869], f'deny 0/10 maintainer-answered')
lr, ur = resp('rustsec_rustsec', {'tarcieri', 'Shnatsel', 'djc'})
check('S42', len(lr) == 7 and lr[3] == 0.013 and set(ur) == {1681, 1602, 1601}, f'rustsec 7/10 median {lr[3] if lr else None} unanswered {sorted(ur)}')
lo, uo = resp('google_osv-scanner', {'G-Rath', 'another-rex', 'cuixq', 'michaelkedar', 'hogo6002'})
check('S43', len(lo) == 7 and lo[3] == 1.369 and set(uo) == {3099, 3093, 3086}, f'osv 7/10 median {lo[3] if lo else None} unanswered {sorted(uo)}')
g = J('ghsa-5hq8.json')
check('S44', g['severity'] == 'high' and g['published_at'].startswith('2026-09-15') and g['aliases'] is None, 'GHSA-5hq8 high 2026-09-15 aliases-null')
sys.exit(1 if fails else 0)
PYEOF
cat "$HERE/.sources.out"
PASS=$((PASS + $(grep -c "^PASS" "$HERE/.sources.out" || true)))
FAIL=$((FAIL + $(grep -c "^FAIL" "$HERE/.sources.out" || true)))
rm -f "$HERE/.sources.out"

# S18-S40: text snapshot asserts (offline).
grep -q 'using: "docker"' "$SNAP/action-deny-v211.yml" && grep -q 'image: "Dockerfile"' "$SNAP/action-deny-v211.yml" && ok "S18" "deny-action v2.1.1 is Docker (image: Dockerfile)" || bad "S18" "deny action runs mismatch"
grep -q 'using: "docker"' "$SNAP/action-osv-v260.yml" && grep -q 'image: "docker://ghcr.io/google/osv-scanner-action:v2.6.0"' "$SNAP/action-osv-v260.yml" && grep -q "might change in a minor patch update" "$SNAP/action-osv-v260.yml" && ok "S19" "osv-action v2.6.0 is Docker (ghcr image) + minor-patch warning" || bad "S19" "osv action runs mismatch"
grep -q "using: 'node20'" "$SNAP/action-auditcheck-v200.yml" && ok "S20" "audit-check v2.0.0 runs node20" || bad "S20" "audit-check v2.0.0 runtime mismatch"
grep -q "using: 'node24'" "$SNAP/action-auditcheck-main.yml" && ok "S21" "audit-check main runs node24 (unreleased fix)" || bad "S21" "audit-check main runtime mismatch"
grep -q -- "- \`all\` (default) - Any crate that matches an unmaintained advisory will fail" "$SNAP/deny-cfg-0202.md" && ok "S22" "deny default unmaintained=all fails" || bad "S22" "unmaintained default mismatch"
grep -q -- "- \`workspace\` (default) - Unsound advisories will only fail" "$SNAP/deny-cfg-0202.md" && ok "S23" "deny default unsound=workspace" || bad "S23" "unsound default mismatch"
grep -q '"cargo-audit.json"' "$SNAP/installaction-manifest-meta.json" && ok "S24" "install-action v2.87.21 ships cargo-audit manifest" || bad "S24" "manifest meta mismatch"
grep -q "use \`@version\` syntax" "$SNAP/installaction-readme-pin.txt" && grep -q 'tool: cargo-hack@0.5.24' "$SNAP/installaction-readme-pin.txt" && ok "S25" "install-action README documents tool@version form" || bad "S25" "README pin syntax mismatch"
grep -q '^62:| Rust' "$SNAP/osv-rust-support.txt" && grep -q 'Cargo.lock' "$SNAP/osv-rust-support.txt" && ok "S26" "osv docs line 62: Rust -> Cargo.lock" || bad "S26" "osv rust support mismatch"
grep -qi "WILL NOT.*be able to create Checks for Pull Requests from the forked repositories" "$SNAP/auditcheck-readme-limits.txt" && ok "S27" "audit-check README fork-PR limitation" || bad "S27" "audit-check README mismatch"
grep -q "must use a Linux runner" "$SNAP/ghdocs-docker-runners.md" && grep -q "must use an Ubuntu runner" "$SNAP/ghdocs-docker-runners.md" && ok "S28" "GitHub docs: Docker actions need Linux/Ubuntu runner" || bad "S28" "docker runner doc mismatch"
grep -q '^176:.*Dependency graph:.*Not enabled by default' "$SNAP/ghdocs-defaults.txt" && grep -q '^178:.*dependabot_alerts.*Not enabled by default' "$SNAP/ghdocs-defaults.txt" && ok "S29" "graph (176) + alerts (178) not enabled by default" || bad "S29" "defaults doc mismatch"
grep -q "cron: '0 2 \* \* \*'" "$SNAP/practice-tokio-audit.yml" && grep -q "EmbarkStudios/cargo-deny-action@v2" "$SNAP/practice-tokio-audit.yml" && grep -q "runs-on: ubuntu-latest" "$SNAP/practice-tokio-audit.yml" && ok "S30" "tokio daily deny-action audit" || bad "S30" "tokio audit.yml mismatch"
[ "$(wc -c < "$SNAP/practice-tokio-denytoml.txt" | tr -d ' ')" = "329" ] && grep -q "all-features = true" "$SNAP/practice-tokio-denytoml.txt" && ! grep -q "\[advisories\]" "$SNAP/practice-tokio-denytoml.txt" && grep -q "^\[licenses\]" "$SNAP/practice-tokio-denytoml.txt" && grep -q "^\[bans\]" "$SNAP/practice-tokio-denytoml.txt" && grep -q "^\[sources\]" "$SNAP/practice-tokio-denytoml.txt" && ok "S31" "tokio deny.toml 329B all-features, licenses/bans/sources, no [advisories]" || bad "S31" "tokio deny.toml mismatch"
grep -q "EmbarkStudios/cargo-deny-action@3c6349835b2b7b196a839186cb8b78e02f7b5f25  # v2.1.1" "$SNAP/practice-cargo-audit.yml" && grep -q "continue-on-error: \${{ matrix.checks == 'advisories' }}" "$SNAP/practice-cargo-audit.yml" && grep -q "Prevent sudden announcement of a new advisory from failing ci" "$SNAP/practice-cargo-audit.yml" && ok "S32" "cargo SHA-pinned deny + non-gating advisories" || bad "S32" "cargo audit.yml mismatch"
grep -q "cron: '0 16 \* \* Mon'" "$SNAP/practice-hyper-audit.yml" && grep -q "rustsec/audit-check@v2" "$SNAP/practice-hyper-audit.yml" && ok "S33" "hyper weekly cargo-audit schedule" || bad "S33" "hyper audit.yml mismatch"
grep -q "check licenses" "$SNAP/practice-ruff-deny.txt" && grep -q "check bans" "$SNAP/practice-ruff-deny.txt" && ! grep -q "advisories" "$SNAP/practice-ruff-deny.txt" && ok "S34" "ruff deny licenses/sources/bans, no advisories" || bad "S34" "ruff deny mismatch"
grep -q "Always-on SCA gate (D-022(7))" "$SNAP/ts-ci-scaffold.txt" && grep -q "never runs in a forked-PR context" "$SNAP/ts-ci-scaffold.txt" && grep -q "pnpm audit --audit-level high" "$SNAP/ts-ci-scaffold.txt" && ok "S35" "ts F049 scaffold + guard rationale + one-liner" || bad "S35" "ts scaffold mismatch"
grep -q "google/osv-scanner-action/osv-scanner-action@9a498708959aeaef5ef730655706c5a1df1edbc2 # v2.3.8" "$SNAP/ts-manual-scan.txt" && grep -q -- "--format=markdown" "$SNAP/ts-manual-scan.txt" && grep -q -- "--recursive" "$SNAP/ts-manual-scan.txt" && ok "S36" "ts manual osv pin v2.3.8 + scan-args" || bad "S36" "ts manual scan mismatch"
grep -q "'\`\`\`'," "$SNAP/ts-manual-fence.txt" && grep -q "report," "$SNAP/ts-manual-fence.txt" && ok "S37" "ts report wrapped in code fence" || bad "S37" "ts fence mismatch"
grep -q "runs-on: ubuntu-latest" "$SNAP/ts-manual-trigger.txt" && grep -q "environment: security-review" "$SNAP/ts-manual-trigger.txt" && ok "S38" "ts manual ubuntu + security-review env" || bad "S38" "ts trigger mismatch"
grep -q "pyupio/safety replacement" "$SNAP/ts-d022.txt" && grep -q "Commented always-on SCA job" "$SNAP/ts-d022.txt" && ok "S39" "D-022(6)+(7) recorded" || bad "S39" "D-022 mismatch"
grep -q "cron: '0 5 \* \* 1'" "$SNAP/py-depaudit-head.txt" && grep -q "a CVE published against an already-pinned" "$SNAP/py-depaudit-head.txt" && grep -q "just audit.*runs the identical pipeline" "$SNAP/py-depaudit-head.txt" && grep -q "pip-audit --strict --disable-pip" "$SNAP/py-depaudit-cmd.txt" && grep -q "OSV + PyPI advisory DBs" "$SNAP/py-depaudit-head.txt" && ok "S40" "py weekly --strict + rationale + just-audit parity + OSV breadth" || bad "S40" "py dep-audit mismatch"

# L-series: live re-fetch of immutable pinned content, byte-compared to snapshots.
fetch_b64() { # $1 = api path -> stdout decoded bytes; rc 0 on success
  gh api "$1" --jq '.content' 2>/dev/null | base64 -d 2>/dev/null
}
cmp_live() { # $1 id $2 api-path $3 snapshot $4 label
  if OUT="$(fetch_b64 "$2" 2>/dev/null)" && [ -n "$OUT" ]; then
    if [ "$OUT" = "$(cat "$3")" ]; then ok "$1" "$4 live==snapshot"; else bad "$1" "$4 live differs from snapshot"; fi
  else
    skip "$1" "$4 fetch failed (network/auth)"
  fi
}
cmp_live "L01" "repos/EmbarkStudios/cargo-deny-action/contents/action.yml?ref=v2.1.1" "$SNAP/action-deny-v211.yml" "deny action.yml@v2.1.1"
cmp_live "L02" "repos/google/osv-scanner-action/contents/osv-scanner-action/action.yml?ref=v2.6.0" "$SNAP/action-osv-v260.yml" "osv action.yml@v2.6.0"
cmp_live "L03" "repos/rustsec/audit-check/contents/action.yml?ref=v2.0.0" "$SNAP/action-auditcheck-v200.yml" "audit-check action.yml@v2.0.0"
cmp_live "L05" "repos/EmbarkStudios/cargo-deny/contents/docs/src/checks/advisories/cfg.md?ref=0.20.2" "$SNAP/deny-cfg-0202.md" "deny cfg.md@0.20.2"
if R="$(fetch_b64 "repos/rustsec/audit-check/contents/README.md?ref=v2.0.0" 2>/dev/null)" && [ -n "$R" ]; then
  echo "$R" | sed -n 63,72p | cmp -s - "$SNAP/auditcheck-readme-limits.txt" && ok "L12" "audit-check README limits live==snapshot" || bad "L12" "audit-check README limits live differs"
else skip "L12" "audit-check README fetch failed"; fi

# L04: tag SHAs resolve (immutable once the tag exists).
for SPEC in "EmbarkStudios/cargo-deny-action v2.1.1 3c6349835b2b7b196a839186cb8b78e02f7b5f25" "google/osv-scanner-action v2.6.0 a345acffa64b0eaede81a3d9aae6141214d9c8fc" "taiki-e/install-action v2.87.21 4cef1412cce204788f482e778a0b9187f9626a29"; do
  # shellcheck disable=SC2086
  set -- $SPEC
  if GOT="$(gh api "repos/$1/commits/$2" --jq '.sha' 2>/dev/null)" && [ -n "$GOT" ]; then
    if [ "$GOT" = "$3" ]; then ok "L04" "$1 $2 -> $3"; else bad "L04" "$1 $2 -> $GOT, want $3"; fi
  else
    skip "L04" "$1 $2 resolve failed"
  fi
done

# L06-L09: live doc greps at pins.
if T="$(fetch_b64 "repos/google/osv-scanner/contents/docs/supported_languages_and_lockfiles.md?ref=v2.6.0" 2>/dev/null)" && [ -n "$T" ]; then
  echo "$T" | grep -q "| Rust.*\`Cargo.lock\`" && ok "L06" "osv Rust->Cargo.lock live" || bad "L06" "osv rust line live mismatch"
else skip "L06" "osv docs fetch failed"; fi
if gh api "repos/taiki-e/install-action/contents/manifests/cargo-audit.json?ref=v2.87.21" --jq '.name' 2>/dev/null | grep -q "cargo-audit.json"; then
  ok "L07" "install-action cargo-audit manifest live"
else skip "L07" "manifest fetch failed"; fi
if N="$(gh api repos/nodejs/Release/contents/schedule.json --jq '.content' 2>/dev/null | base64 -d 2>/dev/null | python3 -c "import json,sys; print(json.load(sys.stdin)['v20']['end'])")" && [ -n "$N" ]; then
  [ "$N" = "2026-04-30" ] && ok "L08" "node v20 end 2026-04-30 live" || bad "L08" "node v20 end $N"
else skip "L08" "node schedule fetch failed"; fi
if D="$(fetch_b64 "repos/github/docs/contents/data/reusables/actions/docker-container-os-support.md?ref=18945a31a4f2d97beb6c5c1a7479102e23c25727" 2>/dev/null)" && [ -n "$D" ]; then
  echo "$D" | grep -q "must use a Linux runner" && ok "L09a" "docker-runner doc live" || bad "L09a" "docker-runner doc live mismatch"
else skip "L09a" "docker doc fetch failed"; fi
if G="$(fetch_b64 "repos/github/docs/contents/content/code-security/concepts/supply-chain-security/supply-chain-security.md?ref=18945a31a4f2d97beb6c5c1a7479102e23c25727" 2>/dev/null)" && [ -n "$G" ]; then
  echo "$G" | grep -q "Dependency graph:.*Not enabled by default" && ok "L09b" "graph default live" || bad "L09b" "graph default live mismatch"
else skip "L09b" "supply-chain doc fetch failed"; fi

# L10-L11: practice + ts/py snapshots byte-match live at pins.
while read -r REPO FILE REF SNAPF; do
  if [ -z "$REPO" ]; then continue; fi
  cmp_live "L10" "repos/$REPO/contents/$FILE?ref=$REF" "$SNAP/$SNAPF" "$REPO $FILE@$REF"
done <<'PINS'
tokio-rs/tokio .github/workflows/audit.yml facc6fc47eb2ba13a465a3179f8e34db620561ec practice-tokio-audit.yml
rust-lang/cargo .github/workflows/audit.yml 07b80494920f3824e2515e536b76ff282e23993e practice-cargo-audit.yml
hyperium/hyper .github/workflows/cargo-audit.yml e60932da8fb37c0060ff929bfc9dc234e2e44e8b practice-hyper-audit.yml
PINS

# L11: ts/py excerpts match live at programme pins.
TS="cb1cbcb2e88b898e8c081b0abbfabc1630079c00"
PY="b08bccfb55d05f15e46a83b52c5660b1881d19f5"
cmp_excerpt() { # $1 api-path $2 range $3 snapshot $4 label
  if R="$(fetch_b64 "$1" 2>/dev/null)" && [ -n "$R" ]; then
    # shellcheck disable=SC2086
    echo "$R" | sed -n $2 | cmp -s - "$3" && ok "L11" "$4 live==snapshot" || bad "L11" "$4 live differs"
  else skip "L11" "$4 fetch failed"; fi
}
cmp_excerpt "repos/smorinlabs/ts-launch-blueprint/contents/.github/workflows/ci.yml?ref=$TS" "119,126p" "$SNAP/ts-ci-scaffold.txt" "ts ci scaffold"
cmp_excerpt "repos/smorinlabs/ts-launch-blueprint/contents/.github/workflows/manual-pr-security-scan.yml?ref=$TS" "74,83p" "$SNAP/ts-manual-scan.txt" "ts manual scan"
cmp_excerpt "repos/smorinlabs/ts-launch-blueprint/contents/.github/workflows/manual-pr-security-scan.yml?ref=$TS" "126,131p" "$SNAP/ts-manual-fence.txt" "ts manual fence"
cmp_excerpt "repos/smorinlabs/ts-launch-blueprint/contents/.github/workflows/manual-pr-security-scan.yml?ref=$TS" "49,58p" "$SNAP/ts-manual-trigger.txt" "ts manual trigger"
cmp_excerpt "repos/smorinlabs/ts-launch-blueprint/contents/docs/port/TS_PORT_DECISIONS.md?ref=$TS" "276,277p" "$SNAP/ts-d022.txt" "ts D-022"
cmp_excerpt "repos/smorinlabs/py-launch-blueprint/contents/.github/workflows/dep-audit.yml?ref=$PY" "1,20p" "$SNAP/py-depaudit-head.txt" "py dep-audit head"
cmp_excerpt "repos/smorinlabs/py-launch-blueprint/contents/.github/workflows/dep-audit.yml?ref=$PY" "48,51p" "$SNAP/py-depaudit-cmd.txt" "py dep-audit cmd"

# L13: GHSA spot record live.
if A="$(gh api advisories/GHSA-5hq8-qhww-jm7q --jq '{severity, aliases}' 2>/dev/null)" && [ -n "$A" ]; then
  echo "$A" | grep -q '"high"' && echo "$A" | grep -q '"aliases": *null' && ok "L13" "GHSA-5hq8 high, aliases null live" || bad "L13" "GHSA-5hq8 live: $A"
else skip "L13" "GHSA fetch failed"; fi

# L14: advisory absence = 404s in the advisory-db repo (live).
for CRATE in libp2p-quic cargo-audit cargo-deny; do
  if gh api "repos/RustSec/advisory-db/contents/crates/$CRATE" >/dev/null 2>&1; then
    bad "L14" "advisory-db has crates/$CRATE (expected 404)"
  else
    ok "L14" "advisory-db crates/$CRATE 404"
  fi
done

# L15: per-crate rustsec.org pages 404 (both legs' observation).
if curl -s -m 20 -o /dev/null -w "%{http_code}" "https://rustsec.org/packages/cargo-audit.html" | grep -q "404"; then
  ok "L15" "rustsec.org/packages/cargo-audit.html 404"
else
  bad "L15" "rustsec.org per-crate page no longer 404"
fi

echo "sources: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
[ "$FAIL" -eq 0 ]
