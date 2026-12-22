#!/usr/bin/env bash
# shellcheck disable=SC2016  # file-wide: backticks in single quotes are literal report text, not command substitution
# R39 evidence — the inputs and this decision's own form. Asserts: the raw reports
# hash to the values in DECISION.md; the run prompt equals the topic prompt; R11's
# prerequisite hashes match the published files; the seat facts in ## Engines
# (revision 2: the R39 muse-for-codex override is present, authorized by Q17.A);
# the R42 residue-backend lines this decision's hand-off cites; DECISION.md's
# title, H2 order, re-verify line and parameter lines (the five `assumes` values
# byte-identical to inputs/parameters.json); the two embedded files equal
# proposed/; every raw-report line reference the decision cites resolves to the
# quoted text; and every evidence ID the decision cites is a PASS in some log.
set -euo pipefail
EV="$(cd "$(dirname "$0")" && pwd)"
RUN="$(cd "$EV/../.." && pwd)"
ROOT="$(cd "$RUN/../../../.." && pwd)"
D="$RUN/review/DECISION.md"
PASS=0; FAIL=0
check() { if [ "$3" = "$4" ]; then PASS=$((PASS+1)); printf 'PASS %s  %s\n' "$1" "$2"; else FAIL=$((FAIL+1)); printf 'FAIL %s  %s  (expected=%s observed=%s)\n' "$1" "$2" "$3" "$4"; fi; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
at() { # at <id> <file> <line> <literal>: the cited line contains the literal
  check "$1" "$(basename "$2"):$3 contains: $4" yes "$(sed -n "${3}p" "$2" | /usr/bin/grep -qF -- "$4" && echo yes || echo no)"
}

echo "== raw reports and prompt"
check IN1 "raw/muse.md sha256" 4e9bcd701871feff069bcf9177acf79fe687a7905d876cbd0671841b3fde6cef "$(sha "$RUN/raw/muse.md")"
check IN2 "raw/opus.md sha256" bfc0f1db161bb838451f8a5b5ad146c0addd968e1753f3acc33ee9eb636d6140 "$(sha "$RUN/raw/opus.md")"
check IN2b "raw line counts" "255 1104" "$(wc -l < "$RUN/raw/muse.md" | tr -d ' ') $(wc -l < "$RUN/raw/opus.md" | tr -d ' ')"
check IN3 "inputs/prompt.md equals the topic prompt" same "$(cmp -s "$RUN/inputs/prompt.md" "$ROOT/research/topics/39-secret-scanning-hooks/prompts/secret-scanning-hooks.prompt.md" && echo same || echo differs)"

echo "== R11 prerequisite"
T11="$ROOT/research/topics/11-ci-workflow-job-structure"
check IN4 "R11 DECISION.md hash = prerequisites.json" "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["R11"]["decision"])' "$RUN/inputs/prerequisites.json")" "$(sha "$T11/DECISION.md")"
check IN5 "R11 acceptance.json hash = prerequisites.json" "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["R11"]["acceptance"])' "$RUN/inputs/prerequisites.json")" "$(sha "$T11/acceptance.json")"

echo "== seat facts"
check IN6 "manifest required_engines" "['codex', 'opus']" "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["required_engines"])' "$RUN/manifest.json")"
check IN7 "inputs/EXECUTION.json R39 engine override" "['muse', 'opus']" "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["engine_overrides"]["R39"])' "$RUN/inputs/EXECUTION.json")"
check IN7b "inputs/EXECUTION.json items.R39.engines" "['muse', 'opus']" "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["items"]["R39"]["engines"])' "$RUN/inputs/EXECUTION.json")"
at IN8 "$RUN/inputs/prompt.md" 23 "- engines: muse, opus"

echo "== DECISION.md form"
check IN9 "title line" "# 2026-09-26 — R39 — secret-scanning-hooks (bundle, Focused) — decision (revision 3)" "$(sed -n 1p "$D")"
check IN10 "H2 order" "## Decision|## Parameters|## Empirical check|## Engines" "$(/usr/bin/grep '^## ' "$D" | paste -sd'|' -)"
check IN11 "one re-verify: line, inside ## Decision" 1 "$(awk '/^## Parameters/{exit} /^re-verify: /{n++} END{print n+0}' "$D")"
check IN12 "no owns line" 0 "$(/usr/bin/grep -c '^- owns ' "$D" || true)"
check IN13 "exactly five assumes lines" 5 "$(/usr/bin/grep -c '^- assumes ' "$D")"
ASM="$(mktemp "${TMPDIR:-/tmp}/r39-assumes-XXXXXX")"
python3 - "$D" "$RUN/inputs/parameters.json" <<'PY' > "$ASM"
import json, sys
lines = [l.rstrip("\n") for l in open(sys.argv[1]) if l.startswith("- assumes ")]
reg = {p["param"]: p["value"] for p in json.load(open(sys.argv[2]))}
for l in lines:
    k, v = l[len("- assumes "):].split(" = ", 1)
    print(k, "identical" if reg.get(k) == v else "DIFFERS")
PY
while read -r k verdict; do check "IN14-$k" "assumes $k byte-identical to inputs/parameters.json" identical "$verdict"; done < "$ASM"
rm -f "$ASM"
at IN15 "$RUN/inputs/prompt.md" 20 "- owns:"
at IN16 "$RUN/inputs/prompt.md" 21 "- consumes: R11: ci-job-structure"
at IN17 "$RUN/inputs/prompt.md" 10 "is still open (no \`DECISION.md\` yet)"
at IN18 "$RUN/inputs/PARAMETERS.md" 14 "| package-manager-invocation | researched | R42 |"
at IN18b "$ROOT/research/RUNBOOK.md" 88 "| Synthesizer | Fresh Claude Fable context"
check IN18c "RUNBOOK synthesizer row, content-anchored" 88 "$(/usr/bin/grep -nF '| Synthesizer | Fresh Claude Fable context' "$ROOT/research/RUNBOOK.md" | cut -d: -f1)"

echo "== R42 hand-off lines and Q17.A authority cited by DECISION.md"
R42="$ROOT/research/topics/42-dev-toolchain-provisioning/DECISION.md"
at IN24 "$R42" 29 'Name **`ubi` 0.12.0**'
check IN25 "R42 DECISION.md:1701-1702 install form" yes "$(sed -n '1701,1702p' "$R42" | tr '\n' ' ' | /usr/bin/grep -qF 'ubi --project <owner>/<repo> --in ./bin' && sed -n '1701p' "$R42" | /usr/bin/grep -qF 'when R37, R39 or R40 selects a non-crates.io tool' && echo yes || echo no)"
check IN26 "RUNBOOK Q17.A extends the substitution to R39" yes "$(sed -n '69,77p' "$ROOT/research/RUNBOOK.md" | /usr/bin/grep -qF 'Q17.A' && sed -n '69,77p' "$ROOT/research/RUNBOOK.md" | /usr/bin/grep -qF 'R39' && echo yes || echo no)"

echo "== embedded files equal proposed/"
block() { awk -v f="$2" '$0=="```"f{on=1;next} on&&$0=="```"{exit} on' "$1"; }
check IN19 "embedded toml block = proposed/gitleaks.toml" same "$(diff -q <(block "$D" toml) "$EV/proposed/gitleaks.toml" >/dev/null && echo same || echo differs)"
check IN20 "embedded text block = proposed/gitleaksignore" same "$(diff -q <(block "$D" text) "$EV/proposed/gitleaksignore" >/dev/null && echo same || echo differs)"
check IN21 "cited sha256 of proposed/gitleaks.toml" yes "$(/usr/bin/grep -qF "$(sha "$EV/proposed/gitleaks.toml")" "$D" && echo yes || echo no)"
check IN22 "cited sha256 of proposed/gitleaksignore" yes "$(/usr/bin/grep -qF "$(sha "$EV/proposed/gitleaksignore")" "$D" && echo yes || echo no)"

echo "== raw-report line references cited by DECISION.md"
M="$RUN/raw/muse.md"; O="$RUN/raw/opus.md"
at M3   "$M" 3   "No check in this report was executed"
at M3b  "$M" 3   "Muse (Meta family)"
at M17  "$M" 17  "b55b8c26364c"
at M19  "$M" 19  "six mainstream, well-regarded Rust projects"
at M25  "$M" 25  "zero matches for gitleaks, trufflehog, or detect-secrets"
at M27  "$M" 27  "stage a canonical AWS example key outside an allowlisted path and the pre-commit job exits non-zero"
at M29  "$M" 29  "verified-only needs network calls"
at M33  "$M" 33  "pushes 3 days before retrieval is the dependability anchor"
at M35  "$M" 35  "AKIAIOSFODNN7EXAMPLE"
at M35b "$M" 35  'No `BASELINE-REVIEW:` finding'
at M49  "$M" 49  "has no range mode, no fingerprint file"
at M55  "$M" 55  "ripsecrets (Rust-native, MIT, pre-commit-first"
at M70  "$M" 70  "Kingfisher v2.7.0: Rust-native"
at M79  "$M" 79  'Template gains `scripts/install-gitleaks.sh`'
at M96  "$M" 96  "with fallback to \`origin/HEAD\` then \`origin/main\` plus a loud skip"
at M114 "$M" 114 "Port py's \`scripts/check-gitleaks.sh\`"
at M143 "$M" 143 "Candidate (b) risks a hard break"
at M161 "$M" 161 "py's four path entries and two example-key regexes"
at M176 "$M" 176 "old \`[allowlist]\` table"
at M193 "$M" 193 "gitleaks detect --no-banner --redact"
at M208 "$M" 208 "py's comment header ported verbatim"
at O3    "$O" 3    "claude-opus-5-5"
at O13   "$O" 13   "b08bccfb55d05f15e46a83b52c5660b1881d19f5"
at O113  "$O" 113  'ts: `git grep -i -E'
at O131  "$O" 131  "0 of 22 run a secret scanner at any git-hook tier"
at O200  "$O" 200  "R17 runs \`--only-verified\`"
at O221  "$O" 221  '**`at-risk`.**'
at O270  "$O" 270  "# regexes = ['''^test-only-''']"
at O293  "$O" 293  '--log-opts="--branches --tags HEAD --not --remotes" .'
at O350  "$O" 350  "AWS docs example keys under default rules only"
at O437  "$O" 437  "--results=verified"
at O440  "$O" 440  "private key block"
at O526  "$O" 526  "BASELINE-REVIEW: F163"
at O527  "$O" 527  "BASELINE-REVIEW: F164"
at O528  "$O" 528  "BASELINE-REVIEW: F165"
at O528b "$O" 528  "8.30.1 still honours it"
at O529  "$O" 529  "BASELINE-REVIEW: F166"
at O517  "$O" 517  "backend on both runners, with SHA-256 verification"
at O518  "$O" 518  "against \`gitleaks_8.30.1_checksums.txt\`"
at O537  "$O" 537  "installed as a pinned release binary through R42's"
at O538  "$O" 538  "release-only backend with its published SHA-256 verified"
at O550  "$O" 550  "**Ranked runner-up:** Betterleaks 1.8.1"
at O593  "$O" 593  "**ggshield**"
at O596  "$O" 596  "**ripsecrets**"
at O605  "$O" 605  "**detect-secrets**"
at O790  "$O" 790  '--log-opts="--branches --tags HEAD --not --remotes" .'
at O874  "$O" 874  "Build it fresh"
at O952  "$O" 952  "The header recommends"
at O1007 "$O" 1007 "assumes package-manager-invocation"
at O1019 "$O" 1019 "\`Justfile\` tool table (R42)"
at O1020 "$O" 1020 "**Not added.**"
at O1085 "$O" 1085 "unrelated \`mongrov/kingfisher\` 0.1.2"
at O1093 "$O" 1093 "The scripts and logs are not committed"
at O1100 "$O" 1100 "R42's \`ubi\` backend was not exercised for gitleaks"
at O1101 "$O" 1101 "checksums."

echo "== every evidence ID cited by DECISION.md is a PASS in a log"
LOGS=("$EV"/r39-staged.log "$EV"/r39-range.log "$EV"/r39-config.log "$EV"/r39-ignore.log "$EV"/r39-sources.log "$EV"/r39-selfscan.log)
missing=0; n=0
while read -r id; do
  # a bare two-digit R-number is a research item (R11, R39 ...), not an evidence ID
  if [[ "$id" =~ ^R[0-9]{2}$ ]]; then continue; fi
  n=$((n+1))
  if [ "${id%-\*}" != "$id" ]; then pat="^PASS ${id%-\*}-"; else pat="^PASS ${id} "; fi
  if ! /usr/bin/grep -q -- "$pat" "${LOGS[@]}"; then echo "  not found as PASS: $id"; missing=$((missing+1)); fi
done < <(/usr/bin/grep -oE '`(S|R|C|I|SS|SRC)[0-9]+[a-z]?(-[A-Za-z0-9_*-]+)?`' "$D" | tr -d '`' | LC_ALL=C sort -u)
echo "  distinct IDs cited: $n"
check IN23 "cited evidence IDs missing from the logs" 0 "$missing"

printf '\nTOTAL PASS=%d FAIL=%d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
