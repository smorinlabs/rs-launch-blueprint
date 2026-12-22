#!/usr/bin/env bash
# R40 synthesis, revision 2 — install the three tools this host lacks at the
# versions the decision recommends, into scratch locations only:
#   typos-cli 1.50.3 and ryl 0.22.0  -> cargo install --locked into the private
#                                        CARGO_HOME (never ~/.cargo)
#   editorconfig-checker 4.0.2       -> release asset fetched through the named
#                                        api.github.com endpoint
# Also lists the ec tarball to settle the executable-name disagreement
# (raw/muse.md hook body `ec -config ...` vs raw/opus.md `editorconfig-checker`).
# Usage: bash r40-install.sh > r40-install.log 2>&1
set -euo pipefail

: "${CARGO_HOME:?private CARGO_HOME must be set}"
case "$CARGO_HOME" in
  "$HOME/.cargo"*) echo "FAIL: CARGO_HOME points at the user cargo home"; exit 1 ;;
esac
TOOLS=/tmp/r40-synth-tools
mkdir -p "$TOOLS/bin"

echo "== host"
uname -srm
sw_vers -productVersion
rustc -V
cargo -V
echo "CARGO_HOME=$CARGO_HOME"
echo "CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-unset}"

install_crate() {
  local spec=$1 start end
  local td
  td=$(mktemp -d /tmp/r40-install-target.XXXXXX)   # a throwaway target dir, so every run compiles from scratch
  start=$(date +%s)
  cargo install --locked --quiet --target-dir "$td" "$spec"
  end=$(date +%s)
  rm -rf "$td"
  echo "installed $spec in $((end - start)) s (wall, full source build into an empty target dir; crate sources cached in CARGO_HOME)"
}

echo "== crates.io tools (cargo install --locked, private CARGO_HOME)"
install_crate typos-cli@1.50.3
install_crate ryl@0.22.0
"$CARGO_HOME/bin/typos" --version
"$CARGO_HOME/bin/ryl" --version

echo "== editorconfig-checker 4.0.2 release asset (api.github.com)"
REL=repos/editorconfig-checker/editorconfig-checker/releases/tags/v4.0.2
echo "GET https://api.github.com/$REL"
ASSET_ID=$(gh api "$REL" --jq '.assets[] | select(.name == "editorconfig-checker-darwin-all.tar.gz") | .id')
echo "asset editorconfig-checker-darwin-all.tar.gz id=$ASSET_ID"
echo "GET https://api.github.com/repos/editorconfig-checker/editorconfig-checker/releases/assets/$ASSET_ID (Accept: application/octet-stream)"
gh api -H 'Accept: application/octet-stream' \
  "repos/editorconfig-checker/editorconfig-checker/releases/assets/$ASSET_ID" > "$TOOLS/ec-darwin-all.tar.gz"
shasum -a 256 "$TOOLS/ec-darwin-all.tar.gz"
echo "-- tarball listing (executable name)"
tar -tzf "$TOOLS/ec-darwin-all.tar.gz"
tar -xzf "$TOOLS/ec-darwin-all.tar.gz" -C "$TOOLS"
EC_BIN=$(find "$TOOLS" -type f -name 'editorconfig-checker*' ! -name '*.tar.gz' | head -n 1)
echo "extracted: ${EC_BIN#"$TOOLS"/}"
cp "$EC_BIN" "$TOOLS/bin/editorconfig-checker"
chmod +x "$TOOLS/bin/editorconfig-checker"
if find "$TOOLS" -type f -name 'ec' | grep -q .; then
  echo "an executable named ec IS present"
else
  echo "no executable named ec in the 4.0.2 darwin-all tarball"
fi
"$TOOLS/bin/editorconfig-checker" --version
lipo -archs "$TOOLS/bin/editorconfig-checker" 2>/dev/null || file "$TOOLS/bin/editorconfig-checker"

echo "== tools already on this host (used as instruments, versions as run)"
actionlint --version | head -n 1
"$HOME/.local/share/mise/installs/pipx-yamllint/1.38.0/bin/yamllint" --version
"$HOME/.local/share/mise/installs/pipx-codespell/2.4.2/bin/codespell" --version
lefthook version
shellcheck --version | sed -n 2p
echo "DONE"
