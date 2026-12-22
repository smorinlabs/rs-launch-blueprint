#!/usr/bin/env bash
# R71 revision 2 — fitness gates 3–6 for the two selected members revision 1 left unanswered
# (judgment audit JF-2): the oasdiff v1.32.1 binary (gates 3, 4, 5, 6) and expectorate 1.3.0
# (gate 5). Read-only GETs against the topic's named endpoints only: api.github.com and
# crates.io/api/v1. Source lines print as `<label> <repo>@<ref>:<path>:<line>:` so the decision
# can cite them; the helper is r71-sources.sh's `show`, unchanged. Run from anywhere.
set -euo pipefail

UA="rs-launch-blueprint-R71-synthesis"
OAS=oasdiff/oasdiff
TAG=v1.32.1

echo "# retrieved_at_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "# host=$(uname -sm)"

# show REPO REF PATH PATTERN [LABEL] — print matching lines, numbered, of one file.
show() {
  local repo="$1" ref="$2" path="$3" pat="$4" label="${5:-S}"
  local body
  body="$(gh api "repos/$repo/contents/$path?ref=$ref" --jq '.content' | base64 -d)"
  printf '%s\n' "$body" | grep -n -E -- "$pat" | sed "s|^|$label $repo@$ref:$path:|" || echo "$label $repo@$ref:$path: NO MATCH for /$pat/"
}

crate_json() { curl -sS --fail -A "$UA" "https://crates.io/api/v1/crates/$1${2:-}"; }

echo
echo "## X. oasdiff gate 3 — published security advisories (GET api.github.com/repos/$OAS/security-advisories)"
gh api "repos/$OAS/security-advisories" --jq '.[] | "X advisory \(.ghsa_id) severity=\(.severity) published=\(.published_at) state=\(.state) summary=\(.summary)", (.vulnerabilities[] | "X advisory-range \(.package.name) vulnerable=\(.vulnerable_version_range) patched=\(.patched_versions)")'
echo "X pin=$TAG"

echo
echo "## X. oasdiff gate 3 posture — how the release binary is built (cgo off, targets)"
show "$OAS" "$TAG" .goreleaser.yml 'goos|goarch|- darwin|- linux|- windows|- amd64|- arm64|CGO_ENABLED' X
show "$OAS" "$TAG" go.mod '^module|^go ' X

echo
echo "## X. oasdiff gate 5 — the flags \`oasdiff breaking\` inherits, with their defaults"
show "$OAS" "$TAG" internal/breaking_changes.go 'Use: +"breaking|addCommonDiffFlags|addCommonBreakingFlags|"fail-on"' X
show "$OAS" "$TAG" internal/cmd_flags.go 'func addCommonDiffFlags|func addCommonBreakingFlags|"match-path"|"unmatch-path"|"include-path-params"|"allow-external-refs"|"fetch"|"err-ignore"|"severity-levels"|"deprecation-days-(beta|stable)"' X

echo
echo "## X. oasdiff gate 5 — configuration-file lookup and flag binding"
show "$OAS" "$TAG" internal/viper.go 'func RunViper|readConfFile\(cmd, v\)|bindFlags\(cmd, v\)|Default cwd lookup|\.oasdiff\.\{json|SetConfigName\(name\)|AddConfigPath\("\."\)|explicitly set the corresponding CLI flag|func bindFlags|BindPFlag' X
show "$OAS" "$TAG" internal/run.go '"config"' X

echo
echo "## X. oasdiff gates 4 and 6 — every $TAG release asset, with its size in bytes"
gh api "repos/$OAS/releases/tags/$TAG" --jq '"X release \(.tag_name) prerelease=\(.prerelease) published_at=\(.published_at) assets=\(.assets | length)", (.assets[] | "X asset \(.name) size=\(.size)")'

echo
echo "## Y. expectorate 1.3.0 gate 5 — features and dependencies (GET crates.io/api/v1)"
crate_json expectorate /1.3.0 | jq -r '"Y expectorate 1.3.0 features=\(.version.features | tojson) rust_version=\(.version.rust_version)"'
crate_json expectorate /1.3.0/dependencies | jq -r '.dependencies[] | "Y expectorate 1.3.0 dep \(.crate_id) req=\(.req) kind=\(.kind) optional=\(.optional) default_features=\(.default_features)"'

echo "# done"
