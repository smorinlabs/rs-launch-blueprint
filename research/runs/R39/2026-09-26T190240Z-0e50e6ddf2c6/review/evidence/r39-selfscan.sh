#!/usr/bin/env bash
# R39 evidence — what the recommended scanner reports on this run's own review/
# tree, i.e. what a repository-level gitleaks hook would see when the controller
# commits it. Records the findings; suppresses nothing (no ignore file is written).
# Expected: every finding lies in a third-party snapshot under snapshots/, and none
# in DECISION.md, a script, a log or proposed/.
set -euo pipefail
REVIEW="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
check() { if [ "$3" = "$4" ]; then PASS=$((PASS+1)); printf 'PASS %s  %s  (%s)\n' "$1" "$2" "$4"; else FAIL=$((FAIL+1)); printf 'FAIL %s  %s  (expected=%s observed=%s)\n' "$1" "$2" "$3" "$4"; fi; }
unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML
echo "gitleaks: $(command -v gitleaks) $(gitleaks version)"
REPORT="$(mktemp "${TMPDIR:-/tmp}/r39-selfscan-XXXXXX")"
trap 'rm -f "$REPORT"' EXIT

set +e
gitleaks dir "$REVIEW" --no-banner --redact --report-format json --report-path "$REPORT" >/dev/null 2>&1
RC=$?
set -e
check SS1 "gitleaks dir review/ -> exit 1 (findings present)" 1 "$RC"
python3 - "$REPORT" "$REVIEW" <<'PY' > "$REPORT.txt"
import json, os, sys
review = sys.argv[2]
for f in json.load(open(sys.argv[1])):
    print(os.path.relpath(f["File"], review), f["StartLine"], f["RuleID"])
PY
echo "== findings (path relative to review/, line, rule)"
LC_ALL=C sort "$REPORT.txt" | sed 's/^/    | /'
check SS2 "finding count" 5 "$(wc -l < "$REPORT.txt" | tr -d ' ')"
check SS3 "findings outside evidence/snapshots/" 0 "$(/usr/bin/grep -vc '^evidence/snapshots/' "$REPORT.txt" || true)"
check SS4 "findings in DECISION.md, scripts, logs or proposed/" 0 "$(/usr/bin/grep -cE '^(DECISION\.md|evidence/[^/]+\.(sh|log)|evidence/proposed/)' "$REPORT.txt" || true)"
rm -f "$REPORT.txt"
printf '\nTOTAL PASS=%d FAIL=%d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
