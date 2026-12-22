#!/usr/bin/env bash
# R39 evidence — every live figure and maintainer-document claim the decision relies
# on, asserted OFFLINE against snapshots/ (captured by r39-snapshot.sh, endpoints and
# UTC times in snapshots/PROVENANCE.tsv). Nothing here touches the network.
set -euo pipefail
cd "$(dirname "$0")/snapshots"
PASS=0; FAIL=0
check() { if [ "$3" = "$4" ]; then PASS=$((PASS+1)); printf 'PASS %s  %s  (%s)\n' "$1" "$2" "$4"; else FAIL=$((FAIL+1)); printf 'FAIL %s  %s  (expected=%s observed=%s)\n' "$1" "$2" "$3" "$4"; fi; }
has() { /usr/bin/grep -qF -- "$2" "$1" && echo yes || echo no; }            # has <file> <literal>
line() { sed -n "${2}p" "$1"; }                                            # line <file> <n>
jq_() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2],{"d":d}))' "$1" "$2"; }
echo "python3: $(python3 --version)"

echo "== integrity"
check SRC0 "SHA256SUMS verifies every snapshot" ok "$(LC_ALL=C shasum -a 256 -c SHA256SUMS >/dev/null 2>&1 && echo ok || echo mismatch)"

echo "== gitleaks maintenance state (resolves Muse 'dependability anchor' vs Opus 'at-risk')"
check SRC1 "README:12 maintenance notice" yes "$(line gitleaks-README.md 12 | /usr/bin/grep -qF "Gitleaks is feature complete. I'm not merging new features into Gitleaks. Future releases will be security patches only. I'm shifting my focus to [Betterleaks]" && echo yes || echo no)"
check SRC2 "latest release tag" v8.30.1 "$(jq_ gitleaks-release-latest.json 'd["tag_name"]')"
check SRC3 "latest release date" 2026-03-21 "$(jq_ gitleaks-release-latest.json 'd["published_at"][:10]')"
check SRC4 "newest default-branch commit date" 2026-07-22 "$(jq_ gitleaks-commits.json 'd[0]["commit"]["committer"]["date"][:10]')"
check SRC5 "8 newest commits are Dependabot bumps or their merges" 8 "$(jq_ gitleaks-commits.json 'sum(1 for c in d if "dependabot" in c["commit"]["message"].lower())')"
check SRC6 "repository security advisories" 0 "$(jq_ gitleaks-advisories.json 'len(d)')"
check SRC7 "gitleaks archived" False "$(jq_ gitleaks-repo.json 'd["archived"]')"
check SRC8 "gitleaks licence" MIT "$(jq_ gitleaks-repo.json 'd["license"]["spdx_id"]')"
check SRC9 "gitleaks stars (live figure)" 29499 "$(jq_ gitleaks-repo.json 'd["stargazers_count"]')"
check SRC10 "gitleaks open issues (search total_count)" 269 "$(jq_ gitleaks-open-issues.json 'd["total_count"]')"

echo "== gitleaks command and config semantics (README, hook file, default rules at v8.30.1)"
# shellcheck disable=SC2016  # backticks are literal README text, not command substitution
check SRC11 "README:168 detect/protect deprecated in v8.19.0" yes "$(line gitleaks-README.md 168 | /usr/bin/grep -qF 'v8.19.0 introduced a change that deprecated `detect` and `protect`' && echo yes || echo no)"
# shellcheck disable=SC2016  # backticks are literal README text, not command substitution
check SRC12 "README:357 [allowlist] replaced by [[allowlists]] in v8.25.0" yes "$(line gitleaks-README.md 357 | /usr/bin/grep -qF 'In v8.25.0 `[allowlist]` was replaced with `[[allowlists]]`' && echo yes || echo no)"
check SRC13 "README:138-139 GITLEAKS_CONFIG / _TOML rank below --config" yes "$( (line gitleaks-README.md 138; line gitleaks-README.md 139) | /usr/bin/grep -c 'env var GITLEAKS_CONFIG' | /usr/bin/grep -qx 2 && echo yes || echo no)"
check SRC14 "README .gitleaksignore section flags the feature experimental" yes "$(has gitleaks-README.md 'this feature is experimental and is subject to change in the future')"
check SRC15 "maintainer hook entry" "entry: gitleaks git --pre-commit --redact --staged --verbose" "$(line gitleaks-pre-commit-hooks.yaml 4 | sed 's/^ *//')"
check SRC16 "default config: [[rules]] count at v8.30.1" 222 "$(/usr/bin/grep -c '^\[\[rules\]\]$' gitleaks-default-config-v8.30.1.toml)"
check SRC17 "default config:22 global table still singular [allowlist]" "[allowlist]" "$(line gitleaks-default-config-v8.30.1.toml 22)"
check SRC18 "default config:219 aws-access-token rule allowlists .+EXAMPLE\$" "'''.+EXAMPLE\$'''," "$(line gitleaks-default-config-v8.30.1.toml 219 | sed 's/^ *//')"
check SRC19 "default config:217 is that rule's [[rules.allowlists]]" "[[rules.allowlists]]" "$(line gitleaks-default-config-v8.30.1.toml 217)"
check SRC20 "the rule above line 217 is aws-access-token" 'id = "aws-access-token"' "$(sed -n '1,217p' gitleaks-default-config-v8.30.1.toml | /usr/bin/grep '^id = ' | tail -1)"

check SRC20b "default config:25 global allowlist covers the config file itself" "'''gitleaks\\.toml'''," "$(line gitleaks-default-config-v8.30.1.toml 25 | sed 's/^ *//')"
check SRC20c "default config:24-50 global path list has no Cargo.lock entry" 0 "$(sed -n '24,50p' gitleaks-default-config-v8.30.1.toml | /usr/bin/grep -c 'Cargo' || true)"

echo "== gitleaks v8.30.1 release assets (gate 4: both runner architectures, checksums)"
for a in darwin_arm64 darwin_x64 linux_x64 linux_arm64; do
  check "SRC21-$a" "asset gitleaks_8.30.1_${a}.tar.gz published" yes "$(jq_ gitleaks-release-v8.30.1.json "'yes' if any(x['name']=='gitleaks_8.30.1_${a}.tar.gz' for x in d['assets']) else 'no'")"
done
check SRC22 "checksums asset published" yes "$(jq_ gitleaks-release-v8.30.1.json "'yes' if any(x['name']=='gitleaks_8.30.1_checksums.txt' for x in d['assets']) else 'no'")"

echo "== Betterleaks (Opus runner-up; absent from the Muse leg)"
check SRC23 "betterleaks created" 2026-02-03 "$(jq_ betterleaks-repo.json 'd["created_at"][:10]')"
check SRC24 "betterleaks licence" MIT "$(jq_ betterleaks-repo.json 'd["license"]["spdx_id"]')"
check SRC25 "betterleaks newest release" "v1.8.1 2026-08-18" "$(jq_ betterleaks-releases.json 'd[0]["tag_name"]+" "+d[0]["published_at"][:10]')"
check SRC26 "README:7 maintained by gitleaks' original author" yes "$(line betterleaks-README.md 7 | /usr/bin/grep -qF 'maintained by the folks who made Gitleaks, including the original author' && echo yes || echo no)"
check SRC27 "README:92 filter language moved CEL -> Expr" yes "$(line betterleaks-README.md 92 | /usr/bin/grep -qF 'Previously this logic was implemented in CEL' && echo yes || echo no)"
check SRC28 "cmd/root.go:285 reads .betterleaks.toml then .gitleaks.toml" yes "$(line betterleaks-root.go 285 | /usr/bin/grep -qF '[]string{".betterleaks.toml", ".gitleaks.toml"}' && echo yes || echo no)"
check SRC29 "cmd/root.go:297 reads .betterleaksignore then .gitleaksignore" yes "$(line betterleaks-root.go 297 | /usr/bin/grep -qF '[]string{".betterleaksignore", ".gitleaksignore"}' && echo yes || echo no)"
check SRC30 "config/translate_filters.go:20 translates legacy allowlists" yes "$(line betterleaks-translate_filters.go 20 | /usr/bin/grep -qF 'func (c *Config) TranslateLegacyFilters() error' && echo yes || echo no)"

echo "== Kingfisher (Muse runner-up)"
check SRC31 "kingfisher licence" Apache-2.0 "$(jq_ kingfisher-repo.json 'd["license"]["spdx_id"]')"
check SRC32 "README:184 offline scan needs --no-validate" yes "$(line kingfisher-README.md 184 | /usr/bin/grep -qF -- '--no-validate' && echo yes || echo no)"
check SRC33 "README:187 staged scan" "kingfisher scan . --staged" "$(line kingfisher-README.md 187)"
check SRC34 "README:127 Betterleaks is its main rule catalog" yes "$(line kingfisher-README.md 127 | /usr/bin/grep -qF 'Betterleaks is the main catalog' && echo yes || echo no)"

echo "== ripsecrets, Nosey Parker, TruffleHog"
check SRC35 "ripsecrets README:50 hook passes working-tree file names" yes "$(line ripsecrets-README.md 50 | /usr/bin/grep -qF 'git diff --cached --name-only --diff-filter=ACM' && echo yes || echo no)"
check SRC36 "ripsecrets README:123 has a [secrets] literal-value section" "[secrets]" "$(line ripsecrets-README.md 123)"
check SRC37 "ripsecrets newest crate version" 0.1.11 "$(jq_ crates-ripsecrets.json 'd["crate"]["max_stable_version"]')"
check SRC38 "ripsecrets last pushed" 2025-12-15 "$(jq_ ripsecrets-repo.json 'd["pushed_at"][:10]')"
check SRC39 "noseyparker archived" True "$(jq_ noseyparker-repo.json 'd["archived"]')"
check SRC40 "trufflehog licence" AGPL-3.0 "$(jq_ trufflehog-repo.json 'd["license"]["spdx_id"]')"
check SRC41 "ripgrep Cargo.lock snapshot line count" 592 "$(wc -l < ripgrep-Cargo.lock | tr -d ' ')"

echo "== ubi (R42's residue backend; revision 2: the dropped checksum requirement)"
check SRC42 "ubi README: checksum-verification term count" 0 "$(/usr/bin/grep -c -i -E 'checksum|sha256|verif|signature|hash|digest|integrity|attest' ubi-README.md || true)"
check SRC43 "ubi issue 84 state" open "$(jq_ ubi-issue-84.json 'd["state"]')"
check SRC44 "ubi issue 84 title" "\`ubi\` should verify checksums by default" "$(jq_ ubi-issue-84.json 'd["title"]')"
check SRC45 "ubi latest release" "v0.12.0 2026-08-31" "$(jq_ ubi-release-latest.json 'd["tag_name"]+" "+d["published_at"][:10]')"
check SRC46 "ubi latest release notes mention checksum" False "$(jq_ ubi-release-latest.json '"checksum" in (d.get("body") or "").lower()')"

printf '\nTOTAL PASS=%d FAIL=%d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
