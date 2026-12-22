#!/usr/bin/env bash
# R40 synthesis, revision 2 — one fresh, ordered pass over every evidence
# script. Removes the scratch-installed tools first (cargo uninstall from the
# private CARGO_HOME; the release-asset directory), so r40-install.sh rebuilds
# them, then runs each script into its own .log and prints the totals.
# Run from the repository root:
#   bash research/runs/R40/2026-09-26T190249Z-a9da32655556/review/evidence/r40-rerun-all.sh \
#     > research/runs/R40/2026-09-26T190249Z-a9da32655556/review/evidence/r40-rerun-all.log 2>&1
set -euo pipefail

: "${CARGO_HOME:?private CARGO_HOME must be set}"
E=research/runs/R40/2026-09-26T190249Z-a9da32655556/review/evidence
[ -d "$E" ] || { echo "run from the repository root"; exit 1; }

echo "started_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "== reset scratch tools"
cargo uninstall --quiet typos-cli ryl 2> /dev/null || true
rm -rf /tmp/r40-synth-tools
ls "$CARGO_HOME/bin" 2> /dev/null || echo "(CARGO_HOME/bin empty)"

echo "== shellcheck"
shellcheck "$E"/r40-*.sh && echo "shellcheck: clean over $(find "$E" -name 'r40-*.sh' | wc -l | tr -d ' ') scripts"

overall=0
for s in install ec yaml typos actionlint insta compose figures citations; do
  rc=0
  bash "$E/r40-$s.sh" > "$E/r40-$s.log" 2>&1 || rc=$?
  total=$(grep '^TOTAL' "$E/r40-$s.log" || echo "TOTAL n/a (no assertions; last line: $(tail -n 1 "$E/r40-$s.log"))")
  echo "r40-$s.sh exit=$rc $total"
  [ "$rc" -eq 0 ] || overall=1
done
echo "finished_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
exit "$overall"
