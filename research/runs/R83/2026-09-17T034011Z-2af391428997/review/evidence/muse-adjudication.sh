#!/usr/bin/env bash
# R83 revision 2 evidence — the two Muse-leg disagreements that existing checks did not settle.
#
# Part 1, parser (M1..M5). The Muse report names `openapiv3` 2 as the parser and concedes it
# has "no 3.1/JSON-Schema drift handling". This part parses the committed probe document
# (OpenAPI 3.1.0) and two one-keyword 3.1 variants of it with `openapiv3` 2.2.0 and with
# `oas3` 0.22.0, and records which parser accepts which document.
#
# Part 2, module placement (M6..M8). The Muse report proposes a schema-to-strategy module in
# the library (`src/test_support/openapi_strategies.rs`) so that it is unit-tested in the
# fast tier. This part builds three throwaway packages with path dependencies only (no
# registry access) and records what Cargo lets an integration test see.
#
# Every package is created under a mktemp directory under $TMPDIR, built with its own
# CARGO_TARGET_DIR inside that directory, and removed on EXIT. Every check asserts on
# CONTENT. Exits non-zero if any check FAILs.
# The backticks inside single-quoted expected substrings are literal rustc output.
# shellcheck disable=SC2016
set -euo pipefail

GREP=/usr/bin/grep
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOC="$SCRIPT_DIR/contract-fuzz-probe/src/openapi.json"

PASS=0
FAIL=0
SKIP=0

check() { # check <name> <expected-substring> <file>
  if $GREP -qF -- "$2" "$3"; then
    printf 'PASS  %s\n' "$1"; PASS=$((PASS + 1))
  else
    printf 'FAIL  %s  (expected substring not found: %s)\n' "$1" "$2"; FAIL=$((FAIL + 1))
  fi
}
skip() { printf 'SKIP  %s  (%s)\n' "$1" "$2"; SKIP=$((SKIP + 1)); }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/r83-muse-XXXXXX")"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

printf '== environment ==\n'
printf 'grep: %s\n' "$($GREP --version | head -1)"
if ! command -v cargo >/dev/null 2>&1; then
  skip 'M1..M8 (every check)' 'cargo is not on PATH'
  printf '\n== totals ==\nPASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
  exit 0
fi
rustc --version
cargo --version

# ------------------------------------------------------------ part 1: parser -----------
printf '\n== part 1: which parser accepts an OpenAPI 3.1 document ==\n'
P1="$WORK/parser-contrast"
mkdir -p "$P1/src"
cat > "$P1/Cargo.toml" <<'TOML'
[package]
name = "r83-parser-contrast"
version = "0.0.0"
edition = "2024"
publish = false

[dependencies]
openapiv3 = "=2.2.0"
oas3 = "=0.22.0"
serde_json = "1"
TOML
cat > "$P1/src/main.rs" <<'RS'
fn main() {
    for path in std::env::args().skip(1) {
        let name = std::path::Path::new(&path).file_name().unwrap().to_string_lossy().into_owned();
        let text = std::fs::read_to_string(&path).unwrap();
        match serde_json::from_str::<openapiv3::OpenAPI>(&text) {
            Ok(d) => println!("{name}: openapiv3 Ok openapi={} paths={}", d.openapi, d.paths.paths.len()),
            Err(e) => println!("{name}: openapiv3 Err {e}"),
        }
        match oas3::from_json(&text) {
            Ok(s) => println!(
                "{name}: oas3 Ok validate_version={:?} operations={}",
                s.validate_version().map(|v| v.to_string()),
                s.operations().count()
            ),
            Err(e) => println!("{name}: oas3 Err {e}"),
        }
    }
}
RS
cp "$DOC" "$P1/probe-3.1.0.json"
# Two single-keyword variants, each a JSON Schema 2020-12 spelling that OpenAPI 3.1 adopted
# and OpenAPI 3.0 did not: a type array (3.1's nullable) and a numeric exclusiveMinimum.
python3 - "$P1" <<'PY'
import json, sys
root = sys.argv[1]
base = json.load(open(root + "/probe-3.1.0.json"))
def variant(name, edit):
    d = json.loads(json.dumps(base))
    edit(d["components"]["schemas"]["ProjectCreate"]["properties"]["limit"])
    json.dump(d, open(root + "/" + name, "w"), indent=1)
variant("type-array.json", lambda s: s.__setitem__("type", ["integer", "null"]))
variant("numeric-exclusive-minimum.json", lambda s: s.__setitem__("exclusiveMinimum", 0))
PY
if ! (cd "$P1" && CARGO_TARGET_DIR="$WORK/target-parser" cargo run --quiet -- \
        probe-3.1.0.json type-array.json numeric-exclusive-minimum.json) >"$WORK/parser.out" 2>"$WORK/parser.err"; then
  printf 'cargo run failed; last lines of stderr:\n'; tail -5 "$WORK/parser.err"
  skip 'M1..M5 (parser contrast)' 'the parser-contrast package did not build or run; the crate registry may be unreachable'
else
  cat "$WORK/parser.out"
  check 'M1 openapiv3 2.2.0 accepts the probe document labelled 3.1.0 (it does not refuse on the version label)' \
    'probe-3.1.0.json: openapiv3 Ok openapi=3.1.0 paths=2' "$WORK/parser.out"
  check 'M2 openapiv3 2.2.0 rejects a 3.1 type array ["integer","null"]' \
    'type-array.json: openapiv3 Err invalid type: sequence, expected a string' "$WORK/parser.out"
  check 'M3 oas3 0.22.0 accepts the same type-array document and validates it as 3.1.0' \
    'type-array.json: oas3 Ok validate_version=Ok("3.1.0") operations=2' "$WORK/parser.out"
  check 'M4 openapiv3 2.2.0 rejects a numeric exclusiveMinimum (3.0 spells it as a boolean)' \
    'numeric-exclusive-minimum.json: openapiv3 Err invalid type: integer `0`, expected a boolean' "$WORK/parser.out"
  check 'M5 oas3 0.22.0 accepts the same numeric-exclusiveMinimum document' \
    'numeric-exclusive-minimum.json: oas3 Ok validate_version=Ok("3.1.0") operations=2' "$WORK/parser.out"
fi

# ---------------------------------------------------- part 2: module placement ---------
printf '\n== part 2: where a schema-to-strategy module can live ==\n'
# mkpkg <dir> <src/lib.rs body>: a package `web` with one [dev-dependencies] path crate
# `helper`, standing in for oas3/proptest as dev-dependencies of crates/web.
mkpkg() {
  mkdir -p "$1/src" "$1/tests" "$1/helper/src"
  printf '[package]\nname = "helper"\nversion = "0.0.0"\nedition = "2024"\npublish = false\n' > "$1/helper/Cargo.toml"
  printf 'pub fn boundary() -> i64 { 0 }\n' > "$1/helper/src/lib.rs"
  printf '[package]\nname = "web"\nversion = "0.0.0"\nedition = "2024"\npublish = false\n\n[dev-dependencies]\nhelper = { path = "helper" }\n' > "$1/Cargo.toml"
  printf '%s\n' "$2" > "$1/src/lib.rs"
}

# M6: a #[cfg(test)] module in src/ is compiled only into the library's own unit-test
# binary, never into the library an integration test links against.
mkpkg "$WORK/cfg-test" '#[cfg(test)] pub mod test_support { pub fn strategy() -> i64 { 0 } }'
printf '#[test] fn t() { assert_eq!(web::test_support::strategy(), 0); }\n' > "$WORK/cfg-test/tests/contract_fuzz.rs"
(cd "$WORK/cfg-test" && CARGO_TARGET_DIR="$WORK/target-cfg-test" cargo test --offline --quiet) >"$WORK/m6.out" 2>&1 || true
$GREP -E '^error' "$WORK/m6.out" | head -2
check 'M6 an integration test cannot see a #[cfg(test)] module of src/' \
  'cannot find `test_support` in `web`' "$WORK/m6.out"

# M7: a non-test module in src/ is part of the normal library build, where
# [dev-dependencies] are not available.
mkpkg "$WORK/src-module" 'pub mod test_support { pub fn strategy() -> i64 { helper::boundary() } }'
(cd "$WORK/src-module" && CARGO_TARGET_DIR="$WORK/target-src-module" cargo build --offline --quiet) >"$WORK/m7.out" 2>&1 || true
$GREP -E '^error' "$WORK/m7.out" | head -2
check 'M7 a src/ module that uses a [dev-dependencies] crate does not build as a library' \
  'could not compile `web` (lib)' "$WORK/m7.out"

# M8: a tests/common/ module shared by two integration-test targets sees the
# dev-dependencies, so a fast mapper target and an excluded fuzz target can share it.
# #[ignore] below is only a stand-in for whichever exclusion mechanism R32 selects.
mkpkg "$WORK/tests-common" 'pub fn build_router() {}'
mkdir -p "$WORK/tests-common/tests/common"
printf 'pub fn strategy() -> i64 { helper::boundary() }\n' > "$WORK/tests-common/tests/common/mod.rs"
printf 'mod common;\n#[test] fn mapper_hits_declared_boundary() { assert_eq!(common::strategy(), 0); }\n' \
  > "$WORK/tests-common/tests/contract_mapper.rs"
printf 'mod common;\n#[test] #[ignore] fn contract_fuzz() { assert_eq!(common::strategy(), 0); }\n' \
  > "$WORK/tests-common/tests/contract_fuzz.rs"
(cd "$WORK/tests-common" && CARGO_TARGET_DIR="$WORK/target-tests-common" cargo test --offline) >"$WORK/m8.out" 2>&1 || true
$GREP -E '^     Running tests/|^test result' "$WORK/m8.out" \
  | sed -E -e 's#\(.*/deps/([a-z_]+)-[0-9a-f]+\)#(\1)#' -e 's/finished in [0-9]+\.[0-9]+s/finished in <duration>/'
if $GREP -qF 'Running tests/contract_mapper.rs' "$WORK/m8.out" \
   && $GREP -qF 'test result: ok. 1 passed; 0 failed; 0 ignored' "$WORK/m8.out" \
   && $GREP -qF 'test result: ok. 0 passed; 0 failed; 1 ignored' "$WORK/m8.out"; then
  printf 'PASS  %s\n' 'M8 tests/common/ shared by two targets: the mapper target runs (1 passed), the fuzz target is excluded (1 ignored)'
  PASS=$((PASS + 1))
else
  printf 'FAIL  %s\n' 'M8 tests/common/ sharing did not produce 1 passed + 1 ignored'
  FAIL=$((FAIL + 1))
fi

printf '\n== totals ==\n'
printf 'PASS=%d FAIL=%d SKIP=%d TOTAL=%d\n' "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))"
[ "$FAIL" -eq 0 ]
