#!/usr/bin/env bash
# R72 api-pagination — the programme inputs this decision rests on, asserted
# from the repository rather than from an agent's memory: the three collected
# engine reports at their pinned hashes, the four fixed parameter values, the
# prerequisite decision R69 at the hash prerequisites.json records, the layout
# the *published* R69 actually specifies, R01's handler observable, R03's port
# return type, and the py precedent read at the programme pin.
#
# Usage:  bash r72-inputs.sh [repo-root]
#         repo-root defaults to the tree this script was extracted into, so the
#         script runs unchanged from a `git archive HEAD` extraction.
# Exit:   0 when every check passes, 1 when any check fails.
# shellcheck disable=SC2016

set -euo pipefail

GREP=/usr/bin/grep
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=${1:-$(cd "$HERE/../../../../../.." && pwd)}
RUN=research/runs/R72/2026-09-18T215915Z-af997c2abb5a
PY_REPO=/Users/stevemorin/c/py-launch-blueprint
PY_PIN=b08bccfb55d05f15e46a83b52c5660b1881d19f5
PASS=0
FAIL=0
SKIP=0

pass() { printf 'PASS %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL=$((FAIL + 1)); }
skip() { printf 'SKIP %s\n' "$1"; SKIP=$((SKIP + 1)); }

# assert_sha <id> <file> <expected>
assert_sha() {
  local id=$1 file=$2 want=$3 got
  if [ ! -f "$ROOT/$file" ]; then fail "$id missing file $file"; return; fi
  got=$(shasum -a 256 "$ROOT/$file" | cut -d' ' -f1)
  printf '  %s\n  %s\n' "$file" "$got"
  if [ "$got" = "$want" ]; then pass "$id $file is $want"; else fail "$id $file is $got, expected $want"; fi
}

# assert_contains <id> <file> <substring>
assert_contains() {
  local id=$1 file=$2 want=$3
  if [ ! -f "$ROOT/$file" ]; then fail "$id missing file $file"; return; fi
  if "$GREP" -qF -- "$want" "$ROOT/$file"; then
    printf '  %s: %s\n' "$file" "$("$GREP" -nF -m1 -- "$want" "$ROOT/$file")"
    pass "$id $file carries: $want"
  else
    fail "$id $file does NOT carry: $want"
  fi
}

printf '## environment\n'
printf 'root: %s\n' "$ROOT"
printf 'grep: %s\n' "$("$GREP" --version | head -1)"

printf '\n## the three collected engine reports, at the hashes the run pinned\n'
assert_sha I01 "$RUN/raw/muse-107925801a224c71ad22e4d6ca4425223700e99163c709fd96d3fde558aca079.md" \
  107925801a224c71ad22e4d6ca4425223700e99163c709fd96d3fde558aca079
assert_sha I02 "$RUN/raw/opus-95db4ad7bf2bda0242c0bc7c4f7be2de289bde6da989fa3d126635af3ea332d0.md" \
  95db4ad7bf2bda0242c0bc7c4f7be2de289bde6da989fa3d126635af3ea332d0
assert_sha I03 "$RUN/raw/doxa-6f73f6c3bcca672d641c5cd77e178bbad8296d3feaa808e5c18ad5e0d62da540.md" \
  6f73f6c3bcca672d641c5cd77e178bbad8296d3feaa808e5c18ad5e0d62da540

printf '\n## the four fixed parameters, quoted at the bytes the run captured\n'
for pair in \
  'I04|"value": "2024"' \
  'I05|"param": "rust-edition"' \
  'I06|"value": "stable minus 2 minor versions, raised only in a minor release, declared as rust-version in Cargo.toml and tested in CI"' \
  'I07|"value": "ubuntu-latest, macos-latest"' \
  'I08|"value": "MIT OR Apache-2.0"'
do
  assert_contains "${pair%%|*}" "$RUN/inputs/parameters.json" "${pair#*|}"
done
printf '  every one of the four values is still live in the registry:\n'
# The standing rule is that an `assumes` line must be byte-identical to the live
# registry value, so all four are checked against docs/port/PARAMETERS.md, not
# three of them.
while IFS= read -r v; do
  [ -z "$v" ] && continue
  if "$GREP" -qF -- "$v" "$ROOT/docs/port/PARAMETERS.md"; then
    pass "I09 docs/port/PARAMETERS.md still carries: $v"
  else
    fail "I09 docs/port/PARAMETERS.md no longer carries: $v"
  fi
done <<'VALUES'
2024
ubuntu-latest, macos-latest
MIT OR Apache-2.0
stable minus 2 minor versions, raised only in a minor release, declared as rust-version in Cargo.toml and tested in CI
VALUES

printf '\n## the prompt declares no consumed parameter\n'
if "$GREP" -qE '^- consumes:[[:space:]]*$' "$ROOT/$RUN/inputs/prompt.md"; then
  pass 'I10 the prompt Couplings block has an empty `consumes:` list'
else
  fail 'I10 the prompt Couplings block does not have an empty `consumes:` list'
fi
assert_contains I11 "$RUN/inputs/prompt.md" '- engines: muse, opus, doxa'
assert_contains I12 "$RUN/inputs/prompt.md" '- effort: deep'

printf '\n## R69 — the prerequisite, at the hash prerequisites.json records\n'
assert_contains I13 "$RUN/inputs/prerequisites.json" 'd4507f5b2ca4201d9837caf013de16f30070cb3e2f5558eb66f7ded9dfd2c10d'
assert_sha I14 research/topics/69-web-framework-stack/DECISION.md \
  d4507f5b2ca4201d9837caf013de16f30070cb3e2f5558eb66f7ded9dfd2c10d

printf '\n## the published R69 places the web tree at src/web/, not crates/web/\n'
assert_contains I15 research/topics/69-web-framework-stack/DECISION.md '`src/web/mod.rs` (new)'
assert_contains I16 research/topics/69-web-framework-stack/DECISION.md '`src/web/routes/projects.rs` (new)'
assert_contains I17 research/topics/69-web-framework-stack/DECISION.md 'axum 0.8.9 optional and its default features on'
printf '  the published R69 mentions crates/web this many times:\n'
n=$("$GREP" -c 'crates/web' "$ROOT/research/topics/69-web-framework-stack/DECISION.md" || true)
printf '  %s\n' "$n"
if [ "$n" -eq 0 ]; then
  pass 'I18 the published R69 never says crates/web — the revision-10 layout is unpublished'
else
  fail "I18 the published R69 says crates/web $n times"
fi

printf '\n## R01 — the handler observable and the fake'"'"'s field (not a port signature), and no id type is named\n'
assert_contains I19 research/topics/01-ports-and-adapters-seam/DECISION.md 'Json<Vec<Project>>'
assert_contains I20 research/topics/01-ports-and-adapters-seam/DECISION.md 'std::sync::Mutex<Vec<Project>>'
printf '  occurrences of a declared Project id type in the published R01:\n'
n=$("$GREP" -c 'pub struct Project {' "$ROOT/research/topics/01-ports-and-adapters-seam/DECISION.md" || true)
printf '  %s\n' "$n"
if [ "$n" -eq 0 ]; then
  pass 'I21 no accepted decision declares the Project struct or its id type'
else
  fail "I21 the published R01 does declare the Project struct ($n times)"
fi

printf '\n## the py precedent, read at the programme pin\n'
if ! git -C "$PY_REPO" cat-file -e "$PY_PIN^{commit}" 2>/dev/null; then
  skip "the py checkout is not at $PY_REPO — the precedent cannot be read"
else
  # The blob is written to a temp file rather than piped: `grep -q` closes the
  # pipe on its first match, which SIGPIPEs `git show` on a large blob and, under
  # `pipefail`, would report a present string as absent.
  PY_TMP=$(mktemp)
  trap 'rm -f "$PY_TMP"' EXIT
  check_py() {
    local id=$1 file=$2 want=$3
    git -C "$PY_REPO" show "$PY_PIN:$file" > "$PY_TMP"
    if "$GREP" -qF -- "$want" "$PY_TMP"; then
      printf '  %s: %s\n' "$file" "$("$GREP" -nF -m1 -- "$want" "$PY_TMP")"
      pass "$id py $file carries: $want"
    else
      fail "$id py $file does NOT carry: $want"
    fi
  }
  check_py I22 src/py_launch_blueprint/web/routers/projects.py 'from fastapi_pagination import Page, paginate'
  check_py I23 src/py_launch_blueprint/web/routers/projects.py 'WEB-03: ``page``/``size`` query params, ``items``/``total`` body'
  # py's own design note says the shape it shipped is not the end state.
  check_py I24 src/py_launch_blueprint/web/routers/projects.py 'True pass-through pagination needs cursor support'
  check_py I25 src/py_launch_blueprint/web/app.py 'add_pagination(app)'
  check_py I26 src/py_launch_blueprint/core/models.py '    id: str'
  check_py I27 uv.lock 'version = "0.15.15"'
fi

printf '\n## fastapi-pagination 0.15.15 default window, read from the resolved install\n'
FP=$PY_REPO/.venv/lib/python3.12/site-packages/fastapi_pagination/default.py
if [ ! -f "$FP" ]; then
  skip 'the resolved fastapi-pagination install is not present'
else
  printf '  %s\n  sha256 %s\n' "$FP" "$(shasum -a 256 "$FP" | cut -d' ' -f1)"
  for pair in \
    'I28|    page: int = Query(1, ge=1, description="Page number")' \
    'I29|    size: int = Query(50, ge=1, le=100, description="Page size")'
  do
    id=${pair%%|*}; want=${pair#*|}
    if "$GREP" -qF -- "$want" "$FP"; then
      printf '  %s\n' "$("$GREP" -nF -m1 -- "$want" "$FP")"
      pass "$id fastapi-pagination declares: $want"
    else
      fail "$id fastapi-pagination does not declare: $want"
    fi
  done
fi

printf '\n## the owner ruling that binds the standard\n'
assert_contains I30 docs/port/OWNER-REVIEW.md '### 2026-09-18 — the REST API Design Standard binds the HTTP surface (W2-REST)'
assert_contains I31 docs/port/OWNER-REVIEW.md 'so py'
assert_contains I32 docs/port/OWNER-REVIEW.md 'stands. Every web item'
assert_contains I33 docs/port/OWNER-REVIEW.md '`0850d43e45d919ef5e37f7174c4212b46013c49f`'

printf '\n## the ledger rows this item settles\n'
assert_contains I34 docs/port/COMMONALITY.md 'F310'
assert_contains I35 docs/port/COMMONALITY.md 'F311'

printf '\n## R69 clause (4): a later web layer is gated by the same feature, and R69\n'
printf '## itself reads a later layer s dependency as leaving its value unchanged\n'
assert_contains I36 docs/port/PARAMETERS.md 'web = ["dep:axum", "dep:tokio"]'
assert_contains I37 docs/port/PARAMETERS.md "(4) every later web layer - R70's error envelope, R71's OpenAPI generation, R72 to R76's middleware"
assert_contains I38 docs/port/PARAMETERS.md 'as modules inside that same gated src/web/ tree, so they are on when web is on and absent when it is off'
assert_contains I39 research/topics/69-web-framework-stack/DECISION.md 'fixed by the owned parameter and needs no change here: `axum-extra` would be an **additive**'
assert_contains I40 research/topics/69-web-framework-stack/DECISION.md 'and the owned value is byte-identical.'
# Under R69 revision 10 the dependency is a plain line in the web member crate;
# R70's run decision already writes its own crate that way.
assert_contains I41 research/runs/R70/2026-09-17T034010Z-31ad2ef28df7/review/DECISION.md 'No `optional = true` — the whole member is already optional at the root'

printf '\n## R70 is still open: nothing is published under its topic directory\n'
if [ -e "$ROOT/research/topics/70-http-problem-envelope/DECISION.md" ]; then
  fail 'I42 research/topics/70-http-problem-envelope/DECISION.md exists — R70 has been published'
else
  printf '  %s\n' "$(cd "$ROOT/research/topics/70-http-problem-envelope" && ls)"
  pass 'I42 research/topics/70-http-problem-envelope/ carries no DECISION.md'
fi
assert_contains I43 research/CLAUDE.md '| R70 | http-problem-envelope | bundle | py-only | DIVERGENT | — | [prompt](topics/70-http-problem-envelope/prompts/http-problem-envelope.prompt.md) | open |'

# assert_at <id> <file> <line> <substring> — the numbered line must contain the text.
assert_at() {
  local id=$1 file=$2 line=$3 want=$4 got
  if [ ! -f "$ROOT/$file" ]; then fail "$id missing file $file"; return; fi
  got=$(sed -n "${line}p" "$ROOT/$file")
  printf '  :%s %s\n' "$line" "$got"
  case "$got" in
    *"$want"*) pass "$id $(basename "$file") line $line carries: $want" ;;
    *) fail "$id $(basename "$file") line $line does NOT carry: $want" ;;
  esac
}

printf '\n## revision 3, audit finding 1 — every CONFLICT line the raws carry\n'
DOXA=$RUN/raw/doxa-6f73f6c3bcca672d641c5cd77e178bbad8296d3feaa808e5c18ad5e0d62da540.md
assert_at I44 "$DOXA" 1420 'CONFLICT: R69 `web-framework-stack` — **needed value: one of `axum`, `actix-web`, or `rocket`** — **reason: `paginator-rs` currently provides integration crates only for these frameworks'
assert_at I45 "$DOXA" 1636 'CONFLICT: R69 `web-framework-stack` — **needed value: one of `axum`, `actix-web`, or `rocket`** — **reason: required for `paginator-rs` integration'
assert_at I46 "$DOXA" 2105 '`CONFLICT: R69 web-framework-stack — axum — The paginator-axum crate requires Axum as the host web framework'
assert_at I47 "$DOXA" 2151 '`CONFLICT: R69 web-framework-stack — axum — The paginator-axum crate requires Axum as the host web framework'
assert_at I48 "$DOXA" 749 'CONFLICT: none'
# Which leg each line sits in: the combined report's three H2 leg headers.
assert_at I49 "$DOXA" 15 '## Openai Results'
assert_at I50 "$DOXA" 1074 '## Perplexity Results'
assert_at I51 "$DOXA" 1758 '## Gemini Results'
printf '  CONFLICT lines naming an item, per raw:\n'
for f in "$DOXA" "$RUN/raw/muse-107925801a224c71ad22e4d6ca4425223700e99163c709fd96d3fde558aca079.md" \
  "$RUN/raw/opus-95db4ad7bf2bda0242c0bc7c4f7be2de289bde6da989fa3d126635af3ea332d0.md"; do
  printf '  %s %s\n' "$("$GREP" -c 'CONFLICT: R[0-9]' "$ROOT/$f" || true)" "$(basename "$f")"
done
n=$("$GREP" -c 'CONFLICT: R[0-9]' "$ROOT/$DOXA" || true)
if [ "$n" -eq 4 ]; then pass 'I52 the Doxa raw carries exactly four CONFLICT lines naming an item'; else fail "I52 the Doxa raw carries $n CONFLICT lines naming an item, not 4"; fi
n=$(cat "$ROOT/$RUN/raw/muse-107925801a224c71ad22e4d6ca4425223700e99163c709fd96d3fde558aca079.md" \
  "$ROOT/$RUN/raw/opus-95db4ad7bf2bda0242c0bc7c4f7be2de289bde6da989fa3d126635af3ea332d0.md" \
  | "$GREP" -c 'CONFLICT: R[0-9]' || true)
if [ "$n" -eq 0 ]; then pass 'I53 the Muse and Opus raws carry no CONFLICT line naming an item'; else fail "I53 the Muse and Opus raws carry $n CONFLICT lines"; fi
printf '  web-framework-stack is R69 s slug; the parameter R69 owns is web-extra-surface:\n'
assert_contains I54 research/CLAUDE.md '| R69 | web-framework-stack | bundle | py-only | DIVERGENT | web-extra-surface |'
n=$("$GREP" -c '^| web-framework-stack |' "$ROOT/docs/port/PARAMETERS.md" || true)
if [ "$n" -eq 0 ]; then pass 'I55 docs/port/PARAMETERS.md registers no parameter named web-framework-stack'; else fail "I55 docs/port/PARAMETERS.md registers web-framework-stack ($n rows)"; fi
assert_contains I56 docs/port/PARAMETERS.md '| web-extra-surface | researched | R69 |'

printf '\n## revision 3, audit finding 2 — R69 s axum-extra sentence in full, and the\n'
printf '## value s own partition of later items into clause (4) and heavier opt-ins\n'
R69D=research/topics/69-web-framework-stack/DECISION.md
assert_at I57 "$R69D" 2340 'they belong to whichever of **R72**–**R76** needs one. Either way the mechanism is already'
assert_at I58 "$R69D" 2341 'fixed by the owned parameter and needs no change here: `axum-extra` would be an **additive**'
assert_at I59 "$R69D" 2342 'dependency of a later layer nested inside the gated `src/web/` tree, under the clause'
assert_at I60 "$R69D" 2343 '*"heavier opt-ins nest on top rather than widening it"*. **This item neither selects nor'
assert_at I61 "$R69D" 2344 'excludes it on fitness** — no gate is answered for it, because it is not a candidate here —'
assert_at I62 "$R69D" 2345 'and the owned value is byte-identical.'
assert_contains I69 docs/port/PARAMETERS.md '(1) the library module src/web/ containing AppState, build_router, the per-resource route modules, the handlers'
assert_contains I63 docs/port/PARAMETERS.md "R77's settings, R80's probes - as modules inside that same gated src/web/ tree"
assert_contains I64 docs/port/PARAMETERS.md 'heavier opt-ins nest on top rather than widening it, as separate features that require web - otel = ["web", ...] for R78 and metrics = ["web", ...] for R79 - mirroring py'"'"'s web plus otel extras'
# No other run or published decision adds a dep: entry to the web array, so this
# item is the first thing-(4) layer to do so under the single-manifest layout.
# grep exits 1 when nothing matches, which is the expected answer here, so the
# find is wrapped rather than allowed to trip `pipefail`.
n=$({ find "$ROOT/research/topics" "$ROOT/research/runs" -name DECISION.md -not -path "*/$RUN/*" \
  -exec "$GREP" -hF -- '"dep:tokio", "dep:' {} + || true; } | wc -l | tr -d ' ')
printf '  web arrays with a third dep: entry in other decisions: %s\n' "$n"
if [ "$n" -eq 0 ]; then
  pass 'I70 no other run or published decision adds a dep: entry to the web feature array'
else
  fail "I70 $n lines in other decisions add a dep: entry to the web feature array"
fi
if ! git -C "$PY_REPO" cat-file -e "$PY_PIN^{commit}" 2>/dev/null; then
  skip "the py checkout is not at $PY_REPO — its extras cannot be read"
else
  # py's extras at the pin: pagination sits inside `web`; otel is its own extra.
  check_py I65 pyproject.toml 'web = ['
  check_py I66 pyproject.toml '  "fastapi-pagination>=0.12.26",              # WEB-03 pagination conventions'
  check_py I67 pyproject.toml 'otel = ['
  check_py I68 pyproject.toml '  "prometheus-fastapi-instrumentator>=7.0.0", # WEB-11 RED metrics + /metrics'
fi

printf '\n## revision 5, audit JA4-01 — Opus rejects an out-of-range limit with 400\n'
OPUS=$RUN/raw/opus-95db4ad7bf2bda0242c0bc7c4f7be2de289bde6da989fa3d126635af3ea332d0.md
assert_at I71 "$OPUS" 168 'item'"'"'s contract call, and it is made as **reject with `400`**'
assert_at I72 "$OPUS" 278 'rejects `limit=0`, `limit=101` and a malformed `cursor` with `400`'
assert_at I73 "$OPUS" 437 '**rejected with `400`, never clamped**.'
assert_at I74 "$OPUS" 1093 'CUSTOM limit=0                                -> 400 Bad Request'
assert_at I75 "$OPUS" 1094 'CUSTOM limit=101                              -> 400 Bad Request'

printf '\n## revision 5, audit JA4-02 — who owns the headers R7.1 and R11.7 require\n'
# R75's prompt scopes request-id propagation and its response header (R11.7).
R75P=research/topics/75-http-middleware-stack/prompts/http-middleware-stack.prompt.md
assert_contains I76 "$R75P" 'the web service request-id propagation'
assert_contains I77 "$R75P" '(`response.headers["x-request-id"] = request_id`)'
# No item prompt names the Cache-Control header R7.1 requires. grep exits 1 when
# nothing matches, which is the expected answer, so the find is wrapped.
n=$({ find "$ROOT/research/topics" -path '*/prompts/*.md' \
  -exec "$GREP" -liF -- 'cache-control' {} + || true; } | wc -l | tr -d ' ')
printf '  item prompts naming cache-control: %s\n' "$n"
if [ "$n" -eq 0 ]; then
  pass 'I78 no item prompt names the Cache-Control header, so R7.1 has no assigned owner'
else
  fail "I78 $n item prompts name the Cache-Control header"
fi

printf '\n## revision 5, audit JA4-03 — R01 behavior 6, and the port signature is R03'"'"'s\n'
R01D=research/topics/01-ports-and-adapters-seam/DECISION.md
assert_at I79 "$R01D" 53 '6. The web front end serializes the types the CLI renders. *Observable:* the handler returns `Json<Vec<Project>>` and `Json<Option<Project>>` from the library'"'"'s contract module, no mirror struct exists, and a real HTTP GET against a bound listener decodes into the library'"'"'s `Vec<Project>` and equals the CLI'"'"'s output.'
n=$({ "$GREP" -cF -e 'fn list' -e 'Result<Vec' "$ROOT/$R01D" || true; } | tr -d ' ')
printf '  lines of the published R01 carrying `fn list` or `Result<Vec`: %s\n' "$n"
if [ "$n" -eq 0 ]; then
  pass 'I80 the published R01 declares no port method signature'
else
  fail "I80 the published R01 carries $n port-signature lines"
fi
assert_contains I81 docs/port/OWNER-ACCEPTANCES.md '| R03 | 1 | `610e33381016a64c05efd6a1ba1196eb37807abb18d18c68e0d4e7d987586226` | accept | 2026-09-17 |'
R03D=research/runs/R03/2026-09-17T033527Z-cd9e6a9555b6/review/DECISION.md
assert_sha I82 "$R03D" 610e33381016a64c05efd6a1ba1196eb37807abb18d18c68e0d4e7d987586226
assert_at I83 "$R03D" 26 'collection returns `Result<Vec<T>, PortError>`, where an empty vector is a'
assert_at I84 "$R03D" 199 'fn list(&self, workspace: Option<&str>) -> Result<Vec<Project>, PortError>;'
# R01's one registered value; behavior 6 is an acceptance criterion, not a value.
assert_contains I86 docs/port/PARAMETERS.md '| http-transport-injection-seam | researched | R01 |'

printf '\n## revision 5, audit JA4-04 — serde is not gated by the web feature\n'
n=$("$GREP" -cF -- "it does not gate the CLI binary, the core library, R01's port and adapter seam, serde, serde_json" "$ROOT/docs/port/PARAMETERS.md" || true)
printf '  lines of docs/port/PARAMETERS.md carrying the ungated list: %s\n' "$n"
if [ "$n" -eq 1 ]; then
  pass "I85 R69's value: the web feature does not gate serde or serde_json"
else
  fail "I85 the ungated-list clause occurs $n times in docs/port/PARAMETERS.md"
fi

printf '\n## totals\nPASS %d\nFAIL %d\nSKIP %d\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
