#!/usr/bin/env bash
# R72 api-pagination — every rule of the org REST API Design Standard this
# decision relies on, read at the pin owner ruling W2-REST names, quoted at its
# own line number, and asserted on its text.
#
#   repository  https://github.com/smorinlabs/rest-standards
#   commit      0850d43e45d919ef5e37f7174c4212b46013c49f
#   file blob   71bd813c1cf61286586b4ee41ed83ff065e5c8d9  rest-api-standard.md
#
# The blob id is content-addressed, so asserting it proves the quoted bytes are
# the bytes the owner pinned. Every quote is cut from the blob with `git show`,
# never from a working tree and never from memory.
#
# Usage:  bash r72-standard.sh [path-to-rest-standards-clone]
# Exit:   0 when every check passes, 1 when any check fails.
# The expected strings are markdown carrying literal backticks; single quotes
# are deliberate so nothing expands. SC2016 would flag every one of them.
# shellcheck disable=SC2016

set -euo pipefail

GREP=/usr/bin/grep
STD_REPO=${1:-/Users/stevemorin/c/rest-standards}
COMMIT=0850d43e45d919ef5e37f7174c4212b46013c49f
BLOB=71bd813c1cf61286586b4ee41ed83ff065e5c8d9
PASS=0
FAIL=0
SKIP=0

pass() { printf 'PASS %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL=$((FAIL + 1)); }
skip() { printf 'SKIP %s\n' "$1"; SKIP=$((SKIP + 1)); }

printf '## environment\n'
printf 'grep: %s\n' "$("$GREP" --version | head -1)"
printf 'git:  %s\n' "$(git --version)"

if ! git -C "$STD_REPO" cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
  skip "the rest-standards clone is not at $STD_REPO — no rule can be read"
  printf '\n## totals\nPASS %d\nFAIL %d\nSKIP %d\n' "$PASS" "$FAIL" "$SKIP"
  exit 0
fi

STD=$(mktemp)
trap 'rm -f "$STD"' EXIT
git -C "$STD_REPO" show "$COMMIT:rest-api-standard.md" > "$STD"

printf '\n## the pin\n'
actual_blob=$(git hash-object "$STD")
printf 'blob re-hashed from the extracted bytes: %s\n' "$actual_blob"
if [ "$actual_blob" = "$BLOB" ]; then
  pass "S01 the extracted bytes hash to the pinned blob $BLOB"
else
  fail "S01 extracted blob $actual_blob is not the pinned $BLOB"
fi
printf 'sha256 of the extracted file: %s\n' "$(shasum -a 256 "$STD" | cut -d' ' -f1)"
printf 'lines: %s\n' "$(wc -l < "$STD" | tr -d ' ')"

# assert_line <id> <line> <substring> — the numbered line must contain the text.
assert_line() {
  local id=$1 line=$2 want=$3 got
  got=$(sed -n "${line}p" "$STD")
  printf '  :%s %s\n' "$line" "$got"
  case "$got" in
    *"$want"*) pass "$id line $line carries: $want" ;;
    *) fail "$id line $line does NOT carry: $want" ;;
  esac
}

# assert_absent <id> <pattern> <what> — the pattern must not occur at all.
assert_absent() {
  local id=$1 pattern=$2 what=$3 n
  n=$("$GREP" -c -- "$pattern" "$STD" || true)
  printf '  occurrences of %s: %s\n' "$pattern" "$n"
  if [ "$n" -eq 0 ]; then
    pass "$id $what"
  else
    fail "$id $what — found $n"
  fi
}

printf '\n## version\n'
assert_line S02 3 '**Version 2.0.0.**'

printf '\n## 1.9 deviations — the instrument an override must use\n'
assert_line S03 271 '**R1.7 — No silent deviation.**'
assert_line S04 272 'writing. Every deviation from a **SHOULD** MUST be recorded'
assert_line S05 273 'conformance note with its reason. A deviation from a **MUST** makes the API'
assert_line S06 274 'nonconformant unless it is recorded as an approved exception in the'
assert_line S07 275 'conformance note; silent deviation from any rule strength is nonconformance'

printf '\n## 1.10 reserved names — R1.8 and the query-parameter register\n'
assert_line S08 312 '**R1.8 — Reservation discipline.** A conforming API MUST NOT use a reserved'
assert_line S09 313 'name for any purpose other than the meaning registered here, and when it'
assert_line S10 314 'offers the corresponding capability it MUST use the reserved name rather'
assert_line S11 315 'than a synonym (same concept, same name — everywhere). Reserved names are'
assert_line S12 336 '| `cursor` | Opaque pagination position | Request-side name for cursor pagination'
assert_line S13 337 '| `limit` | Requested page size | Request-side name; each collection documents its default and maximum'

printf '\n## the register does not name a page index\n'
# The whole reason a page/size contract cannot simply be spelled conformantly.
assert_absent S14 '`page`' 'the standard nowhere reserves or names a `page` query parameter'
assert_absent S15 '`offset`' 'the standard nowhere reserves or names an `offset` query parameter'
assert_absent S16 '`size`' 'the standard nowhere reserves or names a `size` query parameter'

printf '\n## 6.1 the collection envelope\n'
assert_line S17 1129 '## 6. Collections, pagination, filtering, and sorting'
assert_line S18 1133 '**R6.1** Every collection response MUST return a top-level object carrying'
assert_line S19 1134 'both the items and the continuation state — never a bare array — so that'
assert_line S20 1135 'metadata can be added without a breaking change.'
assert_line S21 1154 '**R6.2** An empty collection returns `200 OK` with an empty items array —'
assert_line S22 1155 'never `404 Not Found`.'

printf '\n## 6.2 pagination\n'
assert_line S23 1170 '**R6.3** Pagination SHOULD use opaque, non-constructable cursors — offset'
assert_line S24 1171 'pagination is incorrect under concurrent mutation. **Exception:** small or'
assert_line S25 1172 'stable collections; UI requiring jump-to-page. The exception applies only'
assert_line S26 1173 'where the contract documents the property claimed — a bounded size or an'
assert_line S27 1174 'append-only/immutable mutation pattern.'
assert_line S28 1180 '**R6.4** Pagination state lives only in the body representation — the'
assert_line S29 1182 'RFC 8288 `Link` headers MUST NOT be emitted for pagination'
assert_line S30 1194 '**R6.5** The pagination request parameters are `cursor` and `limit`'
assert_line S31 1195 '(§1.10). Each collection MUST document its default and maximum `limit`'
assert_line S32 1196 '(the enforcement obligation is R11.1).'

printf '\n## 6.3 ordering\n'
assert_line S33 1207 '**R6.6** Every collection MUST document a total, stable default order,'
assert_line S34 1208 'with ties broken by an immutable key (`id`). A cursor over'
assert_line S35 1209 'nondeterministic order silently skips or duplicates rows, so this rule is'

printf '\n## what "non-constructable" means in this standard — a contract, not cryptography\n'
# R6.3 names its own counterpart, the register ties the property to AC-013, and
# AC-013 is one criterion traced to both rules: the server half and the client half.
assert_line S56 1175 'obligation not to construct or modify cursors is R12.5.'
assert_line S57 336 'cursors are opaque and non-constructable (`AC-013`)'
assert_line S58 2497 '| `AC-013` | R6.3, R12.5 | B2 |'
# The standard's own conforming example cursor (S51) is plain base64 of readable
# text. Decoding it is the direct evidence the standard does not mean a signed or
# encrypted token when it says "non-constructable".
example=$(sed -n '3050p' "$STD" | sed -E 's/.*"next_cursor": "([^"]*)".*/\1/')
decoded=$(printf '%s' "$example" | base64 -d 2>/dev/null || true)
printf '  example cursor %s decodes to: %s\n' "$example" "$decoded"
if [ "$decoded" = 'opaque-not-constructable' ]; then
  pass 'S59 the standard example cursor at line 3050 is plain base64 of the text opaque-not-constructable'
else
  fail "S59 the example cursor decodes to '$decoded', not opaque-not-constructable"
fi

printf '\n## the one section 6 MUST NOT with no capability here to bind\n'
assert_line S60 1235 '**R6.9** Filter parameters MUST NOT expose storage or query-engine'
assert_line S61 2499 '| `AC-015` | R6.9 | B2 |'

printf '\n## section 6 rules this item does not exercise: R6.7 and R6.10 are MAY; R6.8\n'
printf '## fixes the filter grammar and carries no MAY (revision 3, audit finding 5)\n'
assert_line S36 1215 '**R6.7** Offering sorting is MAY.'
assert_line S37 1226 '**R6.8** Collection list endpoints filter via per-field equality'
assert_line S38 1244 '**R6.10** Offering sparse fieldsets is MAY'
r68=$(sed -n '1226,1230p' "$STD")
printf '%s\n' "$r68" | sed 's/^/  | /'
n=$(printf '%s\n' "$r68" | "$GREP" -cE 'MAY|MUST|SHOULD' || true)
printf '  RFC 2119 keywords in R6.8 (lines 1226-1230): %s\n' "$n"
if [ "$n" -eq 0 ]; then
  pass 'S62 R6.8 at lines 1226-1230 carries no MAY, MUST or SHOULD — it is not a MAY rule'
else
  fail "S62 R6.8 at lines 1226-1230 carries $n RFC 2119 keyword lines"
fi

printf '\n## what the conformance note records under N/A declarations\n'
assert_line S63 293 'N/A declarations:'
assert_line S64 294 '- <rule ID or switch> · why it cannot apply'
assert_line S65 2934 'N/A declarations: none beyond the switch reasons above.'
assert_line S66 233 'rules as not applicable — MUST carry a stated reason in the conformance'
assert_line S67 286 '  (every switch declared off carries a one-line reason)'

printf '\n## 5.3 which status a rejected window carries\n'
assert_line S39 939 '**R5.3** `422 Unprocessable Content` SHOULD be used for semantically'
assert_line S40 940 'invalid but well-formed requests'
assert_line S41 941 'current resource state; `400 Bad Request` remains correct for malformed'
assert_line S42 942 'syntax.'
assert_line S43 2847 '| Malformed syntax | 400 |'
assert_line S44 2853 '| Semantically invalid | 422 |'

printf '\n## 11.1 the enforcement obligation behind the maximum\n'
assert_line S45 1678 '**R11.1** An API MUST publish and enforce a maximum page size, expansion'
assert_line S46 1679 'depth, and bulk item count.'

printf '\n## 12.5 the client obligation that makes a cursor opaque\n'
assert_line S47 1807 '**R12.5** Clients MUST treat cursors (R6.3) as opaque: never construct,'

printf '\n## how the standard itself renders a conforming collection\n'
assert_line S48 2861 '**Collections.** `cursor` + `limit` in; `items` + continuation out;'
assert_line S49 2895 '| R6.1, R6.5 | A shared collection envelope schema (`items` + continuation member); shared `cursor`/`limit` query parameters with documented default and maximum |'
assert_line S50 3039 '  "items": ['
assert_line S51 3050 '  "next_cursor": "b3BhcXVlLW5vdC1jb25zdHJ1Y3RhYmxl"'
assert_line S52 3058 '`GET /v1/orders?cursor=…&limit=50` and the cursor is opaque (R6.3,'
assert_line S53 3414 '| Empty collection | List with a filter matching nothing | 200 + empty `items` | R6.2 |'
assert_line S54 2718 '| R6.5 | `cursor` and `limit` names; default and maximum documented'
assert_line S55 2716 '| R6.3 | Cursor pagination (recommendation-strength, with documented bounded/append-only and jump-to-page exceptions); cursors opaque and non-constructable |'

printf '\n## R13.3, the stream rejection guard: not scoped by the streaming switch,\n'
printf '## bound per endpoint (revision 4, audit finding 1)\n'
assert_line S68 258 '**A switch never waives a guard.**'
assert_line S69 262 '`R1.9` (the `dry_run` rejection guard) and `R13.3` (the `stream` rejection'
assert_line S70 263 'guard). Both bind **per endpoint**, not per API'
assert_line S71 1896 '**Switch scope.** Rules R13.1, R13.2, R13.4–R13.11, and R13.12–R13.17 are'
assert_line S72 1898 '`streaming` applicability switch (§1.8), as is R12.10. **R13.3 is not**'
assert_line S73 1899 'binds **every endpoint that does not implement streaming, whatever the API'"'"'s'
assert_line S74 1935 '**R13.3** `stream` is a reserved request-modifier name (§1.10)'
assert_line S75 1937 'streaming and receives `stream` — as a query parameter or a request-body'
assert_line S76 1938 'member, with any value — MUST reject the request with `400`, and MUST NOT'
assert_line S77 1939 'silently answer with a non-streamed response.'
assert_line S78 2776 '| R13.3 | `stream` on a non-streaming endpoint rejected with `400`, never silently ignored;'
assert_line S79 3422 '| Stream guard | `stream=true` to an endpoint without streaming | 400, never a silently non-streamed 200 | R13.3 |'

printf '\n## R7.1 and R11.7, headers every response must carry, which other items\n'
printf '## add and this item'"'"'s tests must not constrain (revision 5, audit JA4-02)\n'
assert_line S80 1259 '**R7.1** Every response MUST carry an explicit `Cache-Control` header —'
assert_line S81 1752 '**R11.7** Every response, including errors, MUST carry the `request-id`'
assert_line S82 1753 'correlation header (§1.10).'

printf '\n## totals\nPASS %d\nFAIL %d\nSKIP %d\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
