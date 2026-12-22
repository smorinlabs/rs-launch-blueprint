#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok/bad/skip always exit 0 (final echo), so the && / || chain cannot misfire.
# R13 revision-1 synthesis — tool execution checks (T-series).
# Runs cargo-audit, osv-scanner and cargo-deny against committed fixtures.
# Needs network (advisory DB, crates.io index, api.osv.dev, release downloads).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FIX="$HERE/fixtures"
PASS=0; FAIL=0; SKIP=0

ok()   { PASS=$((PASS+1)); echo "PASS $1: $2"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }
skip() { SKIP=$((SKIP+1)); echo "SKIP $1: $2"; }

# run_case DIR TAG CMD... — run CMD in DIR, capturing TAG.log + TAG.exit.
# Never trips set -e: the subshell sits in an || list by construction.
run_case() {
  local d="$1" tag="$2"; shift 2
  local rc=0
  (cd "$d" && "$@" > "$d/$tag.log" 2>&1) || rc=$?
  echo "$rc" > "$d/$tag.exit"
}

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/r13-tools.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
export CARGO_HOME="$SCRATCH/cargo-home" RUSTUP_HOME="$SCRATCH/rustup-home"
mkdir -p "$CARGO_HOME" "$RUSTUP_HOME"
TOOLS="$SCRATCH/tools"; mkdir -p "$TOOLS"

# T0: host + toolchain record.
echo "INFO T0: $(uname -srm) | $(cargo --version) | $(rustc --version) | cargo-audit $(cargo-audit --version 2>/dev/null || echo MISSING)"
cargo --version | grep -q "cargo 1.98.1" && ok "T0" "cargo 1.98.1" || bad "T0" "cargo version drift"
case "$(uname -sm)" in
  "Darwin arm64") OSV_ASSET="osv-scanner_darwin_arm64"; DENY_ASSET="cargo-deny-0.20.2-aarch64-apple-darwin.tar.gz"; A22_ASSET="cargo-audit-aarch64-apple-darwin-v0.22.2.tgz" ;;
  "Darwin x86_64") OSV_ASSET="osv-scanner_darwin_amd64"; DENY_ASSET="cargo-deny-0.20.2-x86_64-apple-darwin.tar.gz"; A22_ASSET="cargo-audit-x86_64-apple-darwin-v0.22.2.tgz" ;;
  "Linux x86_64") OSV_ASSET="osv-scanner_linux_amd64"; DENY_ASSET="cargo-deny-0.20.2-x86_64-unknown-linux-musl.tar.gz"; A22_ASSET="cargo-audit-x86_64-unknown-linux-gnu-v0.22.2.tgz" ;;
  "Linux aarch64") OSV_ASSET="osv-scanner_linux_arm64"; DENY_ASSET="cargo-deny-0.20.2-aarch64-unknown-linux-musl.tar.gz"; A22_ASSET="cargo-audit-aarch64-unknown-linux-gnu-v0.22.2.tgz" ;;
  *) bad "T0" "unsupported platform $(uname -sm)"; echo "tools: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"; exit 1 ;;
esac
CARGO_BIN="$(command -v cargo)"

# T1: fixture provenance (pins + v4 locks).
grep -q 'smallvec = "=1.6.0"' "$FIX/vuln/Cargo.toml" && grep -q '^version = 4' "$FIX/vuln/Cargo.lock" && ok "T1a" "vuln fixture pins smallvec 1.6.0, v4 lock" || bad "T1a" "vuln fixture drift"
grep -q 'smallvec = "1.16"' "$FIX/clean/Cargo.toml" && grep -q '^version = 4' "$FIX/clean/Cargo.lock" && ok "T1b" "clean fixture pins smallvec 1.16, v4 lock" || bad "T1b" "clean fixture drift"
grep -q 'libp2p-quic = "=0.13.0"' "$FIX/quic/Cargo.toml" && grep -q '^version = 4' "$FIX/quic/Cargo.lock" && grep -q 'name = "windows-targets"' "$FIX/quic/Cargo.lock" && ok "T1c" "quic fixture pins libp2p-quic 0.13.0, v4 lock, cross-platform graph" || bad "T1c" "quic fixture drift"
grep -q 'all-features = true' "$FIX/quic-cfg/deny.toml" && ! grep -q "\[advisories\]" "$FIX/quic-cfg/deny.toml" && ok "T1d" "minimal deny.toml (tokio shape)" || bad "T1d" "deny.toml drift"

# Stage fixtures into scratch (deny runs cargo metadata, so each crate needs src/).
for F in vuln clean quic; do
  mkdir -p "$SCRATCH/$F/src"
  cp "$FIX/$F/Cargo.toml" "$FIX/$F/Cargo.lock" "$SCRATCH/$F/"
  printf 'fn main() {}\n' > "$SCRATCH/$F/src/main.rs"
done
mkdir -p "$SCRATCH/quic-cfg/src"
cp "$FIX/quic/Cargo.toml" "$FIX/quic/Cargo.lock" "$SCRATCH/quic-cfg/"
cp "$FIX/quic-cfg/deny.toml" "$SCRATCH/quic-cfg/"
printf 'fn main() {}\n' > "$SCRATCH/quic-cfg/src/main.rs"

# T2-T4: cargo-audit (host copy) on the three fixtures.
AUDIT_VER="$(cargo-audit --version 2>/dev/null || true)"
case "$AUDIT_VER" in cargo-audit*\ 0.*) ok "T2a" "host $AUDIT_VER (pinned-binary parity at T14)" ;; *) bad "T2a" "host cargo-audit $AUDIT_VER" ;; esac
run_case "$SCRATCH/vuln" audit-vuln cargo-audit audit
[ "$(cat "$SCRATCH/vuln/audit-vuln.exit")" = "1" ] && grep -q "RUSTSEC-2021-0003" "$SCRATCH/vuln/audit-vuln.log" && ok "T2" "audit vuln: exit 1, RUSTSEC-2021-0003" || bad "T2" "audit vuln: exit $(cat "$SCRATCH/vuln/audit-vuln.exit")"
run_case "$SCRATCH/clean" audit-clean cargo-audit audit
[ "$(cat "$SCRATCH/clean/audit-clean.exit")" = "0" ] && ok "T3" "audit clean: exit 0" || bad "T3" "audit clean: exit $(cat "$SCRATCH/clean/audit-clean.exit")"
run_case "$SCRATCH/quic" audit-quic cargo-audit audit
[ "$(cat "$SCRATCH/quic/audit-quic.exit")" = "0" ] && ! grep -q "GHSA-5hq8" "$SCRATCH/quic/audit-quic.log" && ok "T4" "audit quic: exit 0, GHSA-5hq8 invisible" || bad "T4" "audit quic: exit $(cat "$SCRATCH/quic/audit-quic.exit")"

# T5: no builtin cargo audit (empty CARGO_HOME + plugin-free PATH).
mkdir -p "$SCRATCH/empty-home"
if PATH=/usr/bin:/bin:/opt/homebrew/bin CARGO_HOME="$SCRATCH/empty-home" "$CARGO_BIN" audit --version > "$SCRATCH/no-builtin.log" 2>&1; then
  bad "T5" "cargo audit resolved without the plugin"
else
  grep -q "no such command" "$SCRATCH/no-builtin.log" && ok "T5" "cargo audit is plugin-only (no such command)" || bad "T5" "unexpected no-builtin output"
fi

# Fetch pinned tool binaries (verified downloads).
gh release download v2.6.0 --repo google/osv-scanner --pattern "$OSV_ASSET" --dir "$TOOLS" --clobber >/dev/null 2>&1 \
  && ok "T6a" "osv-scanner 2.6.0 binary fetched" || { bad "T6a" "osv-scanner download failed"; echo "tools: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"; exit 1; }
chmod +x "$TOOLS/$OSV_ASSET"
"$TOOLS/$OSV_ASSET" --version 2>&1 | grep -q "osv-scanner version: 2.6.0" && ok "T6b" "osv-scanner 2.6.0 runs" || bad "T6b" "osv-scanner version mismatch"
OSV="$TOOLS/$OSV_ASSET"
gh release download 0.20.2 --repo EmbarkStudios/cargo-deny --pattern "$DENY_ASSET*" --dir "$TOOLS" --clobber >/dev/null 2>&1 \
  && ok "T6c" "cargo-deny 0.20.2 tarball fetched" || { bad "T6c" "cargo-deny download failed"; echo "tools: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"; exit 1; }
WANT_SHA="$(tr -d '[:space:]' < "$TOOLS/$DENY_ASSET.sha256")"
GOT_SHA="$(shasum -a 256 "$TOOLS/$DENY_ASSET" | awk '{print $1}')"
if [ "$WANT_SHA" = "$GOT_SHA" ]; then ok "T6d" "cargo-deny tarball sha256 $GOT_SHA"; else bad "T6d" "cargo-deny sha256 $GOT_SHA vs $WANT_SHA"; fi
tar xzf "$TOOLS/$DENY_ASSET" -C "$TOOLS"
DENY_BIN="$(find "$TOOLS" -name cargo-deny -type f | head -n 1)"
chmod +x "$DENY_BIN"
"$DENY_BIN" --version | grep -q "cargo-deny 0.20.2" && ok "T6e" "cargo-deny 0.20.2 runs" || bad "T6e" "cargo-deny version mismatch"
gh release download cargo-audit/v0.22.2 --repo rustsec/rustsec --pattern "$A22_ASSET" --dir "$TOOLS" --clobber >/dev/null 2>&1 || true
A22_TGZ="$(find "$TOOLS" -name "$A22_ASSET" | head -n 1)"
if [ -n "$A22_TGZ" ]; then
  tar xzf "$A22_TGZ" -C "$TOOLS"
  A22_BIN="$(find "$TOOLS" -path "*v0.22.2/cargo-audit" -type f | head -n 1)"
  chmod +x "$A22_BIN"
  "$A22_BIN" --version | grep -q "cargo-audit 0.22.2" && ok "T6f" "pinned cargo-audit 0.22.2 binary runs" || bad "T6f" "0.22.2 version mismatch"
else
  bad "T6f" "cargo-audit 0.22.2 asset missing for this platform"
  A22_BIN=""
fi

# T7-T9: osv-scanner on the three fixtures (v4 lockfiles).
run_case "$SCRATCH/vuln" osv-vuln "$OSV" scan source --lockfile Cargo.lock --format table
[ "$(cat "$SCRATCH/vuln/osv-vuln.exit")" = "1" ] && grep -q "RUSTSEC-2021-0003" "$SCRATCH/vuln/osv-vuln.log" && ok "T7" "osv vuln: exit 1, RUSTSEC-2021-0003 via OSV" || bad "T7" "osv vuln: exit $(cat "$SCRATCH/vuln/osv-vuln.exit")"
run_case "$SCRATCH/clean" osv-clean "$OSV" scan source --lockfile Cargo.lock --format table
[ "$(cat "$SCRATCH/clean/osv-clean.exit")" = "0" ] && grep -q "No issues found" "$SCRATCH/clean/osv-clean.log" && ok "T8" "osv clean: exit 0, no issues" || bad "T8" "osv clean: exit $(cat "$SCRATCH/clean/osv-clean.exit")"
run_case "$SCRATCH/quic" osv-quic "$OSV" scan source --lockfile Cargo.lock --format table
[ "$(cat "$SCRATCH/quic/osv-quic.exit")" = "1" ] && grep -q "GHSA-5hq8-qhww-jm7q" "$SCRATCH/quic/osv-quic.log" && grep -q "RUSTSEC-2024-0436" "$SCRATCH/quic/osv-quic.log" && ok "T9" "osv quic: exit 1, GHSA-5hq8 + informational RUSTSEC-2024-0436" || bad "T9" "osv quic: exit $(cat "$SCRATCH/quic/osv-quic.exit")"
run_case "$SCRATCH/quic" osv-recursive "$OSV" scan source --recursive ./ --format table
[ "$(cat "$SCRATCH/quic/osv-recursive.exit")" = "1" ] && grep -q "GHSA-5hq8-qhww-jm7q" "$SCRATCH/quic/osv-recursive.log" && ok "T9b" "osv --recursive ./ (action scan-args): exit 1, GHSA-5hq8" || bad "T9b" "osv recursive: exit $(cat "$SCRATCH/quic/osv-recursive.exit")"
run_case "$SCRATCH/vuln" osv-md "$OSV" scan source --format=markdown --output=osv-results.md --recursive ./
[ "$(cat "$SCRATCH/vuln/osv-md.exit")" = "1" ] && grep -q "RUSTSEC-2021-0003" "$SCRATCH/vuln/osv-results.md" && grep -q "|" "$SCRATCH/vuln/osv-results.md" && ok "T9c" "osv markdown report (manual-tier form): table naming RUSTSEC-2021-0003" || bad "T9c" "osv markdown: exit $(cat "$SCRATCH/vuln/osv-md.exit")"

# T10-T12: cargo-deny check advisories (default config, then minimal deny.toml).
run_case "$SCRATCH/vuln" deny-vuln "$DENY_BIN" check advisories
[ "$(cat "$SCRATCH/vuln/deny-vuln.exit")" = "1" ] && grep -q "RUSTSEC-2021-0003" "$SCRATCH/vuln/deny-vuln.log" && ok "T10" "deny vuln: exit 1, RUSTSEC-2021-0003" || bad "T10" "deny vuln: exit $(cat "$SCRATCH/vuln/deny-vuln.exit")"
run_case "$SCRATCH/clean" deny-clean "$DENY_BIN" check advisories
[ "$(cat "$SCRATCH/clean/deny-clean.exit")" = "0" ] && grep -q "advisories ok" "$SCRATCH/clean/deny-clean.log" && ok "T11" "deny clean: exit 0, advisories ok" || bad "T11" "deny clean: exit $(cat "$SCRATCH/clean/deny-clean.exit")"
run_case "$SCRATCH/quic" deny-quic "$DENY_BIN" check advisories
[ "$(cat "$SCRATCH/quic/deny-quic.exit")" = "1" ] && grep -q "error\[unmaintained\]" "$SCRATCH/quic/deny-quic.log" && grep -q "RUSTSEC-2024-0436" "$SCRATCH/quic/deny-quic.log" && ! grep -q "GHSA-5hq8" "$SCRATCH/quic/deny-quic.log" && ok "T12a" "deny quic defaults: exit 1 on unmaintained only, GHSA-5hq8 invisible" || bad "T12a" "deny quic: exit $(cat "$SCRATCH/quic/deny-quic.exit")"
run_case "$SCRATCH/quic-cfg" deny-quic-cfg "$DENY_BIN" check advisories
[ "$(cat "$SCRATCH/quic-cfg/deny-quic-cfg.exit")" = "1" ] && grep -q "error\[unmaintained\]" "$SCRATCH/quic-cfg/deny-quic-cfg.log" && ok "T12b" "deny quic minimal-toml: same strict default" || bad "T12b" "deny quic-cfg: exit $(cat "$SCRATCH/quic-cfg/deny-quic-cfg.exit")"
grep -q "falling back to default config" "$SCRATCH/vuln/deny-vuln.log" && ok "T12c" "deny runs without deny.toml (warns, defaults)" || bad "T12c" "deny no-config behavior drift"
if grep -q "Downloaded smallvec" "$SCRATCH/vuln/deny-vuln.log" || [ -n "$(find "$CARGO_HOME/registry/cache" -name 'smallvec-1.6.0.crate' 2>/dev/null)" ]; then
  ok "T12d" "deny resolves via cargo (.crate fetch observed; audit reads the lock only)"
else
  bad "T12d" "deny registry fetch not observed"
fi

# T13: advisory-DB unreachable fails closed (exit 1).
run_case "$SCRATCH/vuln" db-down cargo-audit audit --db "$SCRATCH/no-db" --url https://invalid.invalid/advisory-db.git
[ "$(cat "$SCRATCH/vuln/db-down.exit")" = "1" ] && grep -qi "couldn't fetch advisory database" "$SCRATCH/vuln/db-down.log" && ok "T13" "DB unreachable: exit 1, fails closed" || bad "T13" "DB-down: exit $(cat "$SCRATCH/vuln/db-down.exit")"

# T14: pinned cargo-audit 0.22.2 binary parity on vuln + clean.
if [ -n "$A22_BIN" ]; then
  run_case "$SCRATCH/vuln" a22-vuln "$A22_BIN" audit
  run_case "$SCRATCH/clean" a22-clean "$A22_BIN" audit
  [ "$(cat "$SCRATCH/vuln/a22-vuln.exit")" = "1" ] && grep -q "RUSTSEC-2021-0003" "$SCRATCH/vuln/a22-vuln.log" && [ "$(cat "$SCRATCH/clean/a22-clean.exit")" = "0" ] && ok "T14" "0.22.2 binary: vuln exit 1 + clean exit 0" || bad "T14" "0.22.2 parity failed"
else
  skip "T14" "0.22.2 binary unavailable"
fi

# T15: the recommended scheduled-lane flag --deny warnings (0.22.2 binary).
if [ -n "$A22_BIN" ]; then
  run_case "$SCRATCH/clean" a22-dw-clean "$A22_BIN" audit --deny warnings
  run_case "$SCRATCH/quic" a22-dw-quic "$A22_BIN" audit --deny warnings
  [ "$(cat "$SCRATCH/clean/a22-dw-clean.exit")" = "0" ] && [ "$(cat "$SCRATCH/quic/a22-dw-quic.exit")" = "1" ] && grep -q "RUSTSEC-2024-0436" "$SCRATCH/quic/a22-dw-quic.log" && ok "T15" "--deny warnings: clean exit 0, quic exit 1 on unmaintained" || bad "T15" "--deny warnings: clean $(cat "$SCRATCH/clean/a22-dw-clean.exit") quic $(cat "$SCRATCH/quic/a22-dw-quic.exit")"
else
  skip "T15" "0.22.2 binary unavailable"
fi

echo "tools: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
[ "$FAIL" -eq 0 ]
