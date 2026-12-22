#!/usr/bin/env bash
# R31 (standalone-security-analyzer) empirical check E1 — THE RULE SET.
#
# Purpose: extract sgconfig.yml, the five rules and their five test files
# from review/DECISION.md (the fenced blocks whose first line is
# "# path: <file>") into a throwaway fixture under $TMPDIR, then execute them:
#   E1.1 ast-grep test (every valid/invalid case) exits 0
#   E1.2 a clean template-shaped tree scans to exit 0
#   E1.3 one seeded finding per rule in shipped code: exit 1, rule named
#   E1.4 the same seeds under tests/, benches/, fuzz/: 0 findings, including
#        when each file is named explicitly on the command line
#   E1.5 alternate call forms (qualified, imported) are flagged and safe
#        counterparts are not; the variable-carried misses are shown
#   E1.6 the Opus leg's original patterns over the same probe file, to show
#        which forms they miss (adjudication evidence for Disagreement 9)
#   E1.7 an inline ast-grep-ignore comment suppresses exactly one site
#   E1.8 a broken rule makes ast-grep test fail (the placebo guard)
#
# Writes nothing into the repository. Prints to stdout only; the committed
# log is this script's stdout+stderr, so a rerun never overwrites evidence.
# Run from anywhere: bash r31-e1-rules.sh > /tmp/r31-e1.rerun.log 2>&1

set -uo pipefail

HERE="$(cd -- "$(dirname -- "$0")" && pwd)"
DECISION="$HERE/../DECISION.md"
FIX="$(mktemp -d "${TMPDIR:-/tmp}/r31-e1.XXXXXX")"
trap 'rm -rf "$FIX"' EXIT

echo "# R31 E1 — rule set — $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "# host: $(uname -srm); $(sw_vers -productName 2>/dev/null) $(sw_vers -productVersion 2>/dev/null)"
echo "# ast-grep: $(command -v ast-grep) — $(ast-grep --version)"
echo "# fixture: \$TMPDIR/r31-e1.XXXXXX (removed on exit)"

extract() { # extract <decision> <dest-dir>: write every "# path:" fenced block
  awk -v dest="$2" '
    /^```/ && !inblk { pending=1; next }
    pending && /^# path: / { f=dest "/" substr($0, 9); cmd="mkdir -p \"$(dirname \"" f "\")\""; system(cmd); inblk=1; pending=0; print > f; next }
    pending { pending=0; next }
    inblk && /^```/ { close(f); inblk=0; next }
    inblk { print >> f }
  ' "$1"
}

extract "$DECISION" "$FIX"
echo "# extracted config digest (sha256 over the sorted extracted files): $(cd "$FIX" && find . -type f | LC_ALL=C sort | xargs cat | shasum -a 256 | cut -d' ' -f1)"
cd "$FIX" || exit 2
echo
echo "## extracted files"
find . -type f | sort

run() { # run <label> <cmd...>: print the command, its output and exit code
  local label="$1"; shift
  echo
  echo "## $label"
  echo "\$ $*"
  "$@" 2>&1
  echo "exit=$?"
}

ids() { # ids <files...>: "<rule> <file>:<line>" per match, sorted
  ast-grep scan --json=compact "$@" 2>/dev/null |
    python3 -c 'import json,sys
for m in json.load(sys.stdin): print(m["ruleId"], "%s:%d" % (m["file"], m["range"]["start"]["line"]+1))' | sort
}

run "E1.1 ast-grep test (rule self-tests)" ast-grep test --skip-snapshot-tests

mkdir -p src crates/web/src tests benches fuzz/fuzz_targets
cat > src/main.rs <<'EOF'
use std::process::Command;
fn main() {
    let status = Command::new("git").arg("status").status();
    println!("{status:?}");
}
EOF
cat > crates/web/src/lib.rs <<'EOF'
pub async fn get(pool: &sqlx::PgPool, id: i64) {
    let _ = sqlx::query("SELECT * FROM t WHERE id = $1").bind(id).fetch_one(pool).await;
    let _ = tempfile::NamedTempFile::new();
    let _ = sha2::Sha256::new();
}
EOF
run "E1.2 clean template-shaped tree" ast-grep scan --error

cat > src/seeded.rs <<'EOF'
fn seeded(id: i64) {
    let _ = std::process::Command::new("sh").arg("-c").arg("ls");
    let _ = sqlx::query(sqlx::AssertSqlSafe(format!("SELECT * FROM t WHERE id = {id}")));
    let _ = md5::compute(b"x");
    let _ = reqwest::Client::builder().danger_accept_invalid_certs(true);
    let _ = std::env::temp_dir().join("app.lock");
}
EOF
run "E1.3a seeded shipped file: scan --error exit code" ast-grep scan --error src/seeded.rs
echo "matches (rule file:line):"; ids src/seeded.rs
rm src/seeded.rs

for d in tests benches fuzz/fuzz_targets; do
  sed 's/fn seeded/fn seeded_copy/' > "$d/seeded.rs" <<'EOF'
fn seeded(id: i64) {
    let _ = std::process::Command::new("sh").arg("-c").arg("ls");
    let _ = sqlx::query(sqlx::AssertSqlSafe(format!("SELECT * FROM t WHERE id = {id}")));
    let _ = md5::compute(b"x");
    let _ = reqwest::Client::builder().danger_accept_invalid_certs(true);
    let _ = std::env::temp_dir().join("app.lock");
}
EOF
done
run "E1.4a same seeds under tests/ benches/ fuzz/: full-tree scan" ast-grep scan --error
run "E1.4b same seeds, each file named explicitly" ast-grep scan --error tests/seeded.rs benches/seeded.rs fuzz/fuzz_targets/seeded.rs
echo
echo "## E1.4c control: the rule-level ignores are what suppress these findings"
sed '/^ignores:/,/fuzz/d' rules/security/rs-tls-verification-disabled.yml > "$FIX/tls-noignore.yml"
echo "control: rs-tls-verification-disabled with its ignores removed, over tests/seeded.rs:"
ast-grep scan -r "$FIX/tls-noignore.yml" --json=compact tests/seeded.rs 2>/dev/null | python3 -c 'import json,sys; print(" matches:", len(json.load(sys.stdin)))'
rm -f tests/seeded.rs benches/seeded.rs fuzz/fuzz_targets/seeded.rs

cat > src/probe.rs <<'EOF'
use std::env;
use std::env::temp_dir;
use std::process::Command;
use sqlx::{query, AssertSqlSafe};
use std::process::Command as Cmd;
fn probes(sh: &str, sql: String, conn: &rusqlite::Connection) {
    let _ = Command::new("sh");                                          // L7  flag
    let _ = std::process::Command::new("sh");                            // L8  flag
    let _ = tokio::process::Command::new("bash");                        // L9  flag
    let _ = Command::new("/bin/sh");                                     // L10  flag
    let _ = std::env::temp_dir();                                        // L11 flag
    let _ = env::temp_dir();                                             // L12 flag
    let _ = temp_dir();                                                  // L13 flag
    let _ = md5::Md5::new();                                             // L14 flag
    let _ = sha1::Sha1::new();                                           // L15 flag
    let _ = Sha1::default();                                             // L16 flag
    let _ = md5::compute(b"x");                                          // L17 flag
    let _ = sqlx::query(AssertSqlSafe(format!("x {}", 1)));              // L18 flag
    let _ = query(sqlx::AssertSqlSafe(format!("x {}", 1)));              // L19 flag
    let _ = conn.execute(format!("x {}", 1).as_str(), []);               // L20 flag
    let _ = reqwest::Client::builder().danger_accept_invalid_certs(true); // L21 flag
    let _ = Sha256::new();                                               // L22 safe
    let _ = Command::new("git");                                         // L23 safe
    let _ = sqlx::query("select $1").bind(1);                            // L24 safe
    let _ = tempfile::NamedTempFile::new();                              // L25 safe
    let _ = reqwest::Client::builder().danger_accept_invalid_certs(false); // L26 safe
    let _ = Command::new(sh);                                            // L27 known miss: shell name in a variable
    let _ = conn.execute(&sql, []);                                      // L28 known miss: SQL built earlier
    let _ = Cmd::new("sh");                                              // L29 known miss: renamed import
}
EOF
echo
echo "## E1.5 probe file, recommended rules (expected: L7-L21 flagged, L22-L29 not)"
ids src/probe.rs
echo "flagged lines: $(ids src/probe.rs | wc -l | tr -d ' ') (expected 15)"

cat > "$FIX/opus-original.yml" <<'EOF'
id: rs-shell-invocation
language: rust
severity: error
rule:
  pattern: Command::new($SH)
constraints:
  SH:
    regex: '^"(sh|bash|zsh|cmd|cmd\.exe|powershell)"$'
---
id: rs-tls-verification-disabled
language: rust
severity: error
rule:
  any:
    - pattern: $B.danger_accept_invalid_certs(true)
    - pattern: $B.danger_accept_invalid_hostnames(true)
---
id: rs-weak-hash
language: rust
severity: error
rule:
  any:
    - pattern: md5::compute($$$)
    - pattern: Md5::new()
    - pattern: Sha1::new()
---
id: rs-sql-format
language: rust
severity: error
rule:
  pattern: $Q(&format!($$$))
constraints:
  Q:
    regex: '(^|::)(query|query_as|query_scalar|execute)$'
---
id: rs-predictable-temp
language: rust
severity: error
rule:
  pattern: std::env::temp_dir()
EOF
echo
echo "## E1.6 same probe file, the Opus leg's patterns as stated at raw/opus.md:287-295"
ast-grep scan -r "$FIX/opus-original.yml" --json=compact src/probe.rs 2>/dev/null |
  python3 -c 'import json,sys
for m in sorted(json.load(sys.stdin), key=lambda m: m["range"]["start"]["line"]): print(m["ruleId"], "src/probe.rs:%d" % (m["range"]["start"]["line"]+1))'
echo "flagged lines: $(ast-grep scan -r "$FIX/opus-original.yml" --json=compact src/probe.rs 2>/dev/null | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))') of the 15 insecure lines"
rm src/probe.rs

cat > src/suppressed.rs <<'EOF'
fn f() {
    // ast-grep-ignore: rs-weak-hash
    let _ = md5::compute(b"cache key, not security relevant");
    let _ = md5::compute(b"unsuppressed");
}
EOF
echo
echo "## E1.7 inline suppression (expected: only line 4 flagged)"
ids src/suppressed.rs
rm src/suppressed.rs

sed -i.bak 's/danger_accept_invalid_certs(true)/danger_accept_invalid_certs(maybe)/' rules/security/rs-tls-verification-disabled.yml
run "E1.8 placebo guard: rs-tls pattern broken, ast-grep test must fail" ast-grep test --skip-snapshot-tests
mv rules/security/rs-tls-verification-disabled.yml.bak rules/security/rs-tls-verification-disabled.yml
