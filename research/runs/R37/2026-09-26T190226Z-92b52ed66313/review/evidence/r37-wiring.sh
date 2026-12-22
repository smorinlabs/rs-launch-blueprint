#!/usr/bin/env bash
# R37 revision 1 — wiring (F144) and CI re-run (F174) behaviour of the candidate
# lefthook.yml on the pinned lefthook, in a throwaway scratch tree.
# Offline: git, cargo init/fmt and lefthook only; nothing outside a mktemp directory
# is written. The candidate config is r37-lefthook.candidate.yml next to this script.
# Behavioural cases use it with ONE substitution — the compiles-tagged clippy job's
# run line becomes a marker that prints CLIPPY-RAN and fails — so a case can prove
# whether that job executed. W11 validates the candidate unmodified.
# Usage: bash r37-wiring.sh > r37-wiring.log 2>&1
set -euo pipefail

PIN=2.1.14
HERE=$(cd "$(dirname "$0")" && pwd)
CANDIDATE="$HERE/r37-lefthook.candidate.yml"
CI_FLAGS=(--all-files --no-auto-install --no-tty --fail-on-changes --colors off)
pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'PASS %s\n' "$1"; }
ko() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; }
expect() { # expect <id> <description> <expected-rc> <actual-rc>
  if [[ $3 == "$4" ]]; then ok "$1 $2 (exit $4)"; else ko "$1 $2 (expected exit $3, got $4)"; fi
}
count() { grep -c -- "$1" <<<"$2" || true; }
show() { printf '%s\n' "$1" | LC_ALL=C sed -e $'s/\x1b\\[[0-9;]*m//g' -e $'s/\x1b(B//g'; } # log without terminal colour codes
check() { # check <pass-message> <fail-message> <test-command...>
  local pm=$1 fm=$2
  shift 2
  if "$@"; then ok "$pm"; else ko "$fm"; fi
}

unset LEFTHOOK LEFTHOOK_EXCLUDE LEFTHOOK_BIN LEFTHOOK_CONFIG CI
S=$(mktemp -d)
trap 'rm -rf "$S"' EXIT
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$S/gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" user.name "R37 probe"
git config --file "$GIT_CONFIG_GLOBAL" user.email "r37-probe@example.invalid"
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main

printf 'host %s\n' "$(uname -srm)"
printf 'git %s | %s | %s | lefthook %s at %s\n' "$(git --version)" "$(cargo --version)" "$(cargo fmt --version)" "$(lefthook version)" "$(command -v lefthook)"
printf 'candidate sha256 %s\n' "$(shasum -a 256 "$CANDIDATE" | cut -d' ' -f1)"
[[ $(lefthook version) == "$PIN" ]] || { ko "W00 lefthook version is not the pin $PIN"; exit 1; }
ok "W00 lefthook version equals the pin $PIN"

# Seed repository: an edition-2024 library crate plus the marker variant of the candidate.
mkdir "$S/seed"
cd "$S/seed"
git init -q
cargo init -q --lib --edition 2024 --vcs none --name probe
sed 's|run: cargo clippy --workspace --all-targets --locked -- -D warnings|run: echo CLIPPY-RAN; exit 1|' "$CANDIDATE" >lefthook.yml
[[ $(diff "$CANDIDATE" lefthook.yml | grep -c '^[<>]') == 2 ]] || { ko "W00 marker substitution changed other than one line"; exit 1; }
git add -A
git commit -q -m "seed"
git clone -q --bare "$S/seed" "$S/origin.git"

# W01/W02 — a fresh clone is unwired until `lefthook install` (the `just hooks-install` body).
git clone -q "$S/origin.git" "$S/clone"
cd "$S/clone"
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W01 "fresh clone: check-install reports not installed" 1 "$rc"
out=$(lefthook install 2>&1)
show "$out"
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W02 "after lefthook install: check-install reports installed" 0 "$rc"
if [[ -x .git/hooks/pre-commit ]]; then ok "W02 .git/hooks/pre-commit written"; else ko "W02 .git/hooks/pre-commit missing"; fi

# W03 — the wired hook rejects a misformatted commit; W03b — --no-verify bypasses it.
printf 'pub fn  f( )->u8{1}\n' >src/lib.rs
git add src/lib.rs
rc=0; out=$(LEFTHOOK_EXCLUDE=compiles git commit -m "bad format" 2>&1) || rc=$?
show "$out"
expect W03 "wired hook rejects the misformatted commit" 1 "$rc"
check "W03 commit count unchanged (1)" "W03 commit landed" test "$(git rev-list --count HEAD)" = 1
git commit -q --no-verify -m "bad format, hook bypassed"
check "W03b --no-verify lands the commit (count 2)" "W03b bypass did not land" test "$(git rev-list --count HEAD)" = 2
git push -q origin main

# W04 — CI's command in an unwired clone catches the bypassed violation, skips the compiles job, writes no hook.
git clone -q "$S/origin.git" "$S/ci"
cd "$S/ci"
rc=0; out=$(CI=true LEFTHOOK_EXCLUDE=compiles lefthook run pre-commit "${CI_FLAGS[@]}" 2>&1) || rc=$?
show "$out"
expect W04 "CI command fails on the bypassed violation" 1 "$rc"
check "W04 compiles-tagged job not executed (CLIPPY-RAN count 0)" "W04 compiles-tagged job executed" test "$(count CLIPPY-RAN "$out")" = 0
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W04 "CI command leaves the clone unwired" 1 "$rc"
check "W04 no .git/hooks/pre-commit written" "W04 a pre-commit hook was written" test ! -e .git/hooks/pre-commit
rc=0; out=$(CI=true lefthook run pre-commit "${CI_FLAGS[@]}" 2>&1) || rc=$?
check "W04b without LEFTHOOK_EXCLUDE the compiles job runs (CLIPPY-RAN count 1)" "W04b compiles job count $(count CLIPPY-RAN "$out")" test "$(count CLIPPY-RAN "$out")" = 1

# W04c — positive control: after the fix lands, the same CI command passes.
cd "$S/clone"
cargo fmt --all
git add src/lib.rs
LEFTHOOK_EXCLUDE=compiles git commit -q -m "fix format" >/dev/null 2>&1
git push -q origin main
git clone -q "$S/origin.git" "$S/ci2"
cd "$S/ci2"
rc=0; out=$(CI=true LEFTHOOK_EXCLUDE=compiles lefthook run pre-commit "${CI_FLAGS[@]}" 2>&1) || rc=$?
show "$out"
expect W04c "CI command passes on the fixed tree" 0 "$rc"

# W05 — min_version above the running binary refuses to run.
sed -i.bak 's/^min_version: .*/min_version: 9.9.9/' lefthook.yml
rc=0; out=$(LEFTHOOK_EXCLUDE=compiles lefthook run pre-commit --no-auto-install --no-tty 2>&1) || rc=$?
show "$out"
expect W05 "min_version 9.9.9 refuses lefthook $PIN" 1 "$rc"
check "W05 message names the version floor" "W05 floor message missing" test "$(count "higher than current" "$out")" -ge 1
mv lefthook.yml.bak lefthook.yml

# W06 — without --no-auto-install, `lefthook run` wires hooks as a side effect.
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W06 "ci2 is unwired before the run" 1 "$rc"
LEFTHOOK_EXCLUDE=compiles lefthook run pre-commit --all-files --no-tty --colors off >/dev/null 2>&1 || true
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W06 "a run without --no-auto-install installed the hooks" 0 "$rc"

# W07 — editing lefthook.yml makes the wiring stale.
cd "$S/clone"
printf '\npost-checkout:\n  jobs:\n    - name: noop\n      run: "true"\n' >>lefthook.yml
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W07 "an added hook makes check-install report stale" 1 "$rc"
git checkout -q lefthook.yml

# W08 — assert_lefthook_installed decides whether a vanished binary fails or passes the hook.
for assert in true false; do
  d="$S/w8-$assert"
  git clone -q "$S/origin.git" "$d"
  cd "$d"
  sed -i.bak "s/^assert_lefthook_installed: .*/assert_lefthook_installed: $assert/" lefthook.yml
  rm lefthook.yml.bak
  mkdir -p "$S/bin-$assert"
  cp "$(command -v lefthook)" "$S/bin-$assert/lefthook"
  "$S/bin-$assert/lefthook" install >/dev/null
  rm "$S/bin-$assert/lefthook"
  rc=0; out=$(env -u LEFTHOOK_BIN PATH=/usr/bin:/bin .git/hooks/pre-commit 2>&1) || rc=$?
  printf '[assert_lefthook_installed: %s] %s\n' "$assert" "$out"
  if [[ $assert == true ]]; then
    expect W08 "assert_lefthook_installed: true — hook fails when the binary is gone" 1 "$rc"
  else
    expect W08 "assert_lefthook_installed: false — hook passes silently when the binary is gone" 0 "$rc"
  fi
done

# W09/W10 — a job that rewrites files passes silently unless --fail-on-changes is set.
mkdir "$S/w9"
cd "$S/w9"
git init -q
cargo init -q --lib --edition 2024 --vcs none --name probe9
printf 'pre-commit:\n  jobs:\n    - name: fmt-fix\n      run: cargo fmt --all\n' >lefthook.yml
printf 'pub fn  g( )->u8{2}\n' >src/lib.rs
git add -A
git commit -q -m "seed w9"
rc=0; lefthook run pre-commit --all-files --no-auto-install --no-tty --colors off >/dev/null 2>&1 || rc=$?
expect W09 "rewriting job without --fail-on-changes" 0 "$rc"
check "W09 the file was rewritten silently" "W09 file not rewritten" test -n "$(git status --porcelain src/lib.rs)"
git checkout -q src/lib.rs
rc=0; out=$(lefthook run pre-commit --all-files --no-auto-install --no-tty --fail-on-changes --colors off 2>&1) || rc=$?
show "$out"
expect W10 "rewriting job with --fail-on-changes" 1 "$rc"

# W11 — the candidate config, unmodified, validates.
mkdir "$S/w11"
cd "$S/w11"
git init -q
cp "$CANDIDATE" lefthook.yml
rc=0; out=$(lefthook validate 2>&1) || rc=$?
show "$out"
expect W11 "lefthook validate accepts the unmodified candidate" 0 "$rc"

# W12 — isolate W04/W06: in CI mode (CI=true) WITHOUT --no-auto-install, does `lefthook run` wire hooks?
git clone -q "$S/origin.git" "$S/w12"
cd "$S/w12"
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
expect W12 "w12 is unwired before the run" 1 "$rc"
CI=true LEFTHOOK_EXCLUDE=compiles lefthook run pre-commit --all-files --no-tty --colors off >/dev/null 2>&1 || true
rc=0; lefthook check-install >/dev/null 2>&1 || rc=$?
printf 'W12 observed: check-install exit %s after a CI=true run without --no-auto-install\n' "$rc"
expect W12 "CI=true alone does not suppress auto-install, so --no-auto-install is needed in CI" 0 "$rc"

printf 'TOTAL pass=%d fail=%d\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
