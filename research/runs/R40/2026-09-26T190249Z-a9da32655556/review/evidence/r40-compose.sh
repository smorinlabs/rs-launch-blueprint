#!/usr/bin/env bash
# R40 synthesis, revision 2 — the bundle's minimal realistic example, composed.
# One scratch repository carrying every file this decision adds (.editorconfig,
# .editorconfig-checker.json, .yamllint, typos.toml) plus the four lefthook
# pre-commit jobs exactly as `## Decision` specifies, with all four tools on
# PATH at the recommended versions (neither leg ran more than two of them
# together). Proves: lefthook accepts the config; the clean tree passes the
# four CI whole-tree commands; one seeded defect per member fails that member's
# hook job and its CI command (hook/CI parity); the exemptions pass; a missing
# tool fails loudly; and the fixed tree passes again.
# Requires r40-install.sh. Usage: bash r40-compose.sh > r40-compose.log 2>&1
set -euo pipefail

: "${CARGO_HOME:?private CARGO_HOME must be set}"
export PATH="$CARGO_HOME/bin:/tmp/r40-synth-tools/bin:$PATH"
export NO_COLOR=1
W=$(mktemp -d /tmp/r40-compose.XXXXXX)
PASS=0
FAIL=0

check() { # check <id> <zero|nonzero> <cmd...>
  local id=$1 want=$2 rc=0 out
  shift 2
  out=$("$@" 2>&1) || rc=$?
  printf '%s\n' "$out" | { grep -v '^[[:space:]]*$' || true; } | sed 's/^/    /'
  if { [ "$want" = zero ] && [ "$rc" -eq 0 ]; } || { [ "$want" = nonzero ] && [ "$rc" -ne 0 ]; }; then
    PASS=$((PASS + 1)); echo "PASS $id (exit=$rc, expected $want)"
  else
    FAIL=$((FAIL + 1)); echo "FAIL $id (exit=$rc, expected $want)"
  fi
}
expect_in() { # expect_in <id> <fixed-string> <text>
  if grep -qF -- "$2" <<< "$3"; then PASS=$((PASS + 1)); echo "PASS $1 (output contains: $2)"
  else FAIL=$((FAIL + 1)); echo "FAIL $1 (output lacks: $2)"; fi
}

echo "== tool versions as resolved on PATH"
for t in editorconfig-checker ryl typos actionlint lefthook; do printf '%s -> %s\n' "$t" "$(command -v "$t")"; done
editorconfig-checker --version
ryl --version
typos --version
actionlint --version | head -n 1
lefthook version

cd "$W"
git init -q
git config user.email synth@example.invalid
git config user.name synth
mkdir -p src tests/snapshots .github/workflows .github/ISSUE_TEMPLATE

cat > .editorconfig <<'EOF'
# EditorConfig (https://editorconfig.org): the cross-editor baseline that
# editorconfig-checker enforces at pre-commit and in CI.
root = true

[*]
charset = utf-8
end_of_line = lf
insert_final_newline = true
trim_trailing_whitespace = true
indent_style = space
indent_size = 4

[*.{yml,yaml,json}]
indent_size = 2

[Makefile]
indent_style = tab

# Markdown: two trailing spaces are a hard line break; trimming them changes
# the rendered document.
[*.md]
trim_trailing_whitespace = false

# insta file snapshots (R33): trailing spaces inside a snapshot line are data,
# and an editor trim makes the snapshot test fail.
[*.snap]
trim_trailing_whitespace = false
EOF
cat > .editorconfig-checker.json <<'EOF'
{
  "Version": "v4.0.2",
  "Disable": {
    "Indentation": true,
    "IndentSize": true
  }
}
EOF
cat > .yamllint <<'EOF'
extends: default

rules:
  document-start: disable
  line-length: disable
  indentation: disable
  comments:
    min-spaces-from-content: 1
  truthy:
    level: error
    allowed-values: ["true", "false"]
    check-keys: false
EOF
cat > typos.toml <<'EOF'
[files]
# Walk .github/ too, so the CI whole-tree run checks what the hook checks.
ignore-hidden = false
extend-exclude = [".git/"]
EOF
cat > lefthook.yml <<'EOF'
pre-commit:
  parallel: true
  jobs:
    - name: editorconfig-checker
      run: editorconfig-checker {staged_files}
    - name: yaml-lint
      glob: "*.{yml,yaml}"
      run: ryl {staged_files}
    - name: typos
      run: typos --force-exclude {staged_files}
    - name: actionlint
      glob:
        - ".github/*.{yml,yaml}"
        - ".github/**/*.{yml,yaml}"
      run: actionlint
EOF
cat > .github/workflows/ci.yml <<'EOF'
name: ci
on:
  pull_request:
permissions: {}
jobs:
  plan:
    runs-on: ubuntu-latest
    steps:
      - run: echo plan
  hygiene:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@08eba0b27e820071cde6df949e0beb9ba4906955 # v4.3.0
      - run: typos
  check:
    needs: plan
    runs-on: ubuntu-latest
    steps:
      - run: cargo test --locked
EOF
printf 'version: 2\nupdates:\n  - package-ecosystem: cargo\n    directory: /\n    schedule:\n      interval: weekly\n' > .github/dependabot.yml
printf 'name: Bug report\ndescription: File a bug\nbody:\n  - type: textarea\n    attributes:\n      label: What happened\n' > .github/ISSUE_TEMPLATE/bug.yml
printf 'pub fn receive() -> u8 {\n    1\n}\n' > src/lib.rs
printf '# snapdemo\n\nfirst line  \nsecond line\n' > README.md
printf -- '---\nsource: src/lib.rs\n---\nUsage: app [OPTIONS]\n  -v, --verbose  \n  -q, --quiet\n' > tests/snapshots/cli__help.snap
printf 'check:\n    cargo check\n' > Justfile
git add -A
git commit -qm fixture

ci_all() { editorconfig-checker && ryl . && typos && actionlint; }

echo "== C1 lefthook accepts the four-job config"
check C1 zero lefthook validate

echo "== C2 clean tree: the four CI whole-tree commands (hygiene steps + workflow-lint)"
check C2 zero ci_all

echo "== C3 stage one defect per member, then run the pre-commit hook"
printf 'x  \n' >> Justfile                                                       # member 1
printf 'version: 2\nupdates:\n  - package-ecosystem: cargo\n    directory: /\n    schedule:\n      interval: weekly\n    schedule:\n      interval: daily\n' > .github/dependabot.yml   # member 2
sed -i '' 's/^      - run: typos$/      - run: typos # recieve/' .github/workflows/ci.yml   # member 3
sed -i '' 's/^    needs: plan$/    needs: nope/' .github/workflows/ci.yml             # member 4
git add -A
rc=0; out=$(lefthook run pre-commit --no-tty 2>&1) || rc=$?
printf '%s\n' "$out" | { grep -v '^[[:space:]]*$' || true; } | sed 's/^/    /'
echo "    lefthook exit=$rc"
if [ "$rc" -ne 0 ]; then PASS=$((PASS + 1)); echo "PASS C3-hook-blocks"; else FAIL=$((FAIL + 1)); echo "FAIL C3-hook-blocks"; fi
for j in editorconfig-checker yaml-lint typos actionlint; do expect_in "C3-$j-failed" "✗ $j" "$out"; done
expect_in C3-ec-names-Justfile "Justfile" "$out"
expect_in C3-ryl-key-duplicates "key-duplicates" "$out"
expect_in C3-typos-recieve "\`recieve\` should be \`receive\`" "$out"
expect_in C3-actionlint-needs "nope" "$out"

echo "== C4 the same defects through each CI whole-tree command (parity with C3)"
check C4-ec nonzero editorconfig-checker
check C4-ryl nonzero ryl .
check C4-typos nonzero typos
check C4-actionlint nonzero actionlint

echo "== C5 revert the defects: hook and CI pass; the Markdown hard break and the .snap line are exempt"
git reset -q --hard
printf '# snapdemo\n\nfirst line  \nsecond line\nthird line  \n' > README.md
git add README.md
check C5-hook zero lefthook run pre-commit --no-tty
check C5-ci zero ci_all
git reset -q --hard

echo "== C6 a missing tool fails loudly (the private CARGO_HOME/bin, holding ryl and typos, removed from PATH)"
printf 'a: 1\n' > extra.yml
git add extra.yml
rc=0; out=$(env PATH="/tmp/r40-synth-tools/bin:/usr/bin:/bin:/opt/homebrew/bin" lefthook run pre-commit --no-tty 2>&1) || rc=$?
printf '%s\n' "$out" | { grep -v '^[[:space:]]*$' || true; } | sed 's/^/    /'
echo "    lefthook exit=$rc"
expect_in C6-ryl-127 "exit status 127" "$out"
if [ "$rc" -ne 0 ]; then PASS=$((PASS + 1)); echo "PASS C6-hook-blocks"; else FAIL=$((FAIL + 1)); echo "FAIL C6-hook-blocks"; fi
git reset -q --hard
rm -f extra.yml

echo "== C7 wall time of the four CI commands over the clean tree (3 runs)"
for i in 1 2 3; do
  s=$(python3 -c 'import time; print(time.time())')
  ci_all > /dev/null 2>&1
  e=$(python3 -c 'import time; print(time.time())')
  python3 -c "print('    run $i: %.3f s' % ($e - $s))"
done

echo "TOTAL PASS=$PASS FAIL=$FAIL"
rm -rf "$W"
[ "$FAIL" -eq 0 ]
