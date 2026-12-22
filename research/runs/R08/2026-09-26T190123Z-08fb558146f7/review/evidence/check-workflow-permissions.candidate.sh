#!/usr/bin/env bash
# R08 candidate: scripts/check-workflow-permissions.sh
#
# Enforces the two workflow-token rules that zizmor's default persona does
# not cover (R08 decision, pattern "uniform default-deny workflow tokens"):
#   1. every template-authored workflow declares top-level `permissions: {}`
#      (deny-all-plus-re-grant; the contributors-bot workflow included);
#   2. every explicit `persist-credentials` value other than `false` is an
#      exception and carries a non-empty trailing reason comment. The script
#      checks only that the comment is non-empty; that it names the later
#      step needing the credential is checked in review. "Other than false"
#      covers every spelling actions/checkout reads as true (it upper-cases
#      the input and compares with TRUE, src/input-helper.ts:167-168 at v7):
#      `true`, `'true'`, `"true"`, `True`, `TRUE`, and a `${{ ... }}`
#      expression.
# The third rule — every actions/checkout step sets persist-credentials
# (default false) — is owned by R20's existing `zizmor .github/` step at the
# default persona (artipacked audit), non-SARIF, with no min-severity above
# low. Each rule has exactly one owning check.
#
# zizmor's default persona is NOT a backstop for rule 2. artipacked matches
# the parsed value: `true`, `'true'`, `"true"` and `True` all parse to "true"
# and are auditor-only, and a `${{ ... }}` expression is pedantic-only
# (artipacked.rs:132-141 at v1.30.1).
#
# Usage: bash check-workflow-permissions.sh [workflows-dir]
# Exit: 0 clean; 1 policy violation (names file[:line]); 2 usage error.
#
# Limitation, stated: the checks are line-based over block-style YAML, the
# style the template's workflows are written in. Rule 1 accepts only the
# literal `permissions: {}` at column 0, so any other top-level spelling (a
# flow map such as `permissions: {contents: read}`, an alias, or no key) is
# rejected rather than evaded. Rule 2 cannot read a value inside a flow-style
# map, so it rejects `persist-credentials` in a flow map outright
# (`with: {persist-credentials: true}`); the template writes block style.
# Rule 2 accepts any non-empty comment (`# ok` passes): a line check cannot
# tell whether the comment names a real later step, so review owns that.
set -euo pipefail

dir="${1:-.github/workflows}"

# Vendor-canonical files adopted byte-identical ("copy it verbatim") keep
# their upstream top-level grant and are exempt from rule 1 only, by exact
# file name. This mirrors R20's per-file exemption for the same file
# (F062 byte identity; R20 DECISION, difftree exemption). Rule 2 still
# applies to them. Empty this list if the template adopts no such file.
except_verbatim="difftree-pr-comment.yml"

if [ ! -d "$dir" ]; then
  echo "error: workflows directory not found: $dir" >&2
  exit 2
fi

fail=0
count=0
for f in "$dir"/*.yml "$dir"/*.yaml; do
  [ -e "$f" ] || continue
  count=$((count + 1))
  base="$(basename "$f")"

  # Rule 1: top-level deny-all, unless vendor-canonical verbatim.
  if [ "$base" != "$except_verbatim" ]; then
    if ! grep -Eq '^permissions:[[:space:]]*\{\}[[:space:]]*(#.*)?$' "$f"; then
      echo "$f: top-level permissions is not deny-all ({})"
      fail=1
    fi
  fi

  # Rule 2: an explicit value other than false (any quoting, any case, or an
  # expression) is never uncommented. An empty value is checkout's default
  # (false) and is not an exception.
  hits="$(grep -En '^[[:space:]]*(-[[:space:]]+)?persist-credentials:' "$f" \
    | grep -Eiv "persist-credentials:[[:space:]]*([\"']?false[\"']?)?[[:space:]]*(#.*)?\$" \
    | grep -Ev 'persist-credentials:.*[[:space:]]#[[:space:]]*[^[:space:]]' \
    | cut -d: -f1 || true)"
  if [ -n "$hits" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "$f:$line: persist-credentials is not false and has no trailing reason comment"
      fail=1
    done <<EOF
$hits
EOF
  fi
  flow="$(grep -En '\{[^#]*persist-credentials' "$f" | cut -d: -f1 || true)"
  if [ -n "$flow" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "$f:$line: persist-credentials inside a flow-style map; write it in block style"
      fail=1
    done <<EOF
$flow
EOF
  fi
done

if [ "$count" -eq 0 ]; then
  echo "error: no workflow files in $dir" >&2
  exit 2
fi
exit "$fail"
