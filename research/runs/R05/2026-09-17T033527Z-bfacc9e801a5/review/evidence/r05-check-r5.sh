#!/usr/bin/env bash
# R05 sync-async-execution-model — revision 5 evidence checks (new file; the
# revision-1/2 script r05-check.sh and the revision-3 script r05-check-r3.sh are
# untouched, and V11 pins all ten prior artifacts by digest).
#
# Why this script exists.
#   The round-4 judgment audit found that a third engine leg - Muse (Meta),
#   substituted for Codex under the engine_overrides pilot - was collected on
#   2026-09-22 but was absent from the decision's `## Engines`. Muse recommends
#   the opposite answer (async end to end), executed its own probes, and read
#   R69 and R01. Revision 5 represents and adjudicates it. This script makes
#   every fact that adjudication rests on checkable:
#     V01-V04  the Muse leg's identity, the prompt's engine line, Muse's own
#              words, and a Muse-aware counterpart of r05-check.sh's C18;
#     V05      why Muse's package counts (30 / 118 / 136 / 115) differ from
#              the decision's (38 / 93 / 109): method and configuration;
#     V06      the run's input registry snapshot against the live registry
#              (the round-4 audit's F3);
#     V07-V08  Muse's recommended core dropped into R69 revision 9's and
#              revision 10's shapes - whether its "no CONFLICT:" reading holds,
#              and what it costs criterion 1;
#     V09-V10  Muse's reference-implementation and reqwest-source claims,
#              read through the GitHub contents API at pinned refs;
#     V11      the ten prior evidence artifacts are byte-identical.
#
# What it proves, and what it does not.
#   Nothing this decision recommends is built. Every probe is a throwaway
#   Cargo.toml with an empty main under a mktemp directory in $TMPDIR, deleted
#   on exit. No .git is created anywhere. V05's counts are TODAY's resolution
#   against lockfiles committed beside this script; Muse committed no lockfile,
#   so a one-package difference from Muse's reported figures on the
#   tokio-bearing configurations is printed and not explained away.
#
# Reproducibility of the committed log (r05-check-r5.log).
#   Every line is byte-stable on rerun EXCEPT:
#     * "retrieved-on:" - prints today's UTC date, so it advances daily;
#     * V00's "HEAD =" - advances with every commit to this shared branch.
#   V05/V07 resolve against committed lockfiles with --locked; V09/V10 read
#   immutable refs (a commit sha, a tag). No wall-clock timing is printed.
#
# Rerunning from a clean `git archive HEAD` extraction.
#   NOT yet supported, and deliberately so: V01-V04 read raw/muse.md and
#   operations/muse.json, which are untracked at the time of writing, and V02 and
#   V06 read input snapshots whose re-snapshotted form is uncommitted. An
#   extraction of HEAD would fail those checks for a reason that says nothing
#   about the claims. The archive proof is due once those files are committed.
#
# Requirements: bash, cargo (1.96 or newer), python3, shasum, gh (authenticated;
# V09/V10 only). Network access is required for V05/V07's first run (crates.io
# index) and for V09/V10 on every run (api.github.com). This script prints no
# token and no environment.

# The backticks inside single-quoted patterns below are literal Markdown code
# spans in the files being searched, never command substitutions.
# shellcheck disable=SC2016

set -o pipefail
set -u

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RUN_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
ROOT="$(cd -- "${SCRIPT_DIR}/../../../../../.." && pwd)"
GREP=/usr/bin/grep

MUSE_RAW="${RUN_DIR}/raw/muse.md"
MUSE_OP="${RUN_DIR}/operations/muse.json"
MUSE_SHA="7f1fd61df5925dd15c112d87d488d87c049f02d830ff4569766b9cba935d4d93"
PROMPT="${RUN_DIR}/inputs/prompt.md"
IN_EXEC="${RUN_DIR}/inputs/EXECUTION.json"
IN_PARAMS="${RUN_DIR}/inputs/PARAMETERS.md"
REGISTRY="${ROOT}/docs/port/PARAMETERS.md"
CRATESIO_REF="067b45e1a15fc1b97f7321792b86bdf8d6371d7c"
RUSTUP_REF="b32adec5ab613c26d7f35e398c8a54f4a46f585b"

PASSED=0
FAILED=0
SKIPPED=0

pass() { PASSED=$((PASSED + 1)); printf 'PASS %s — %s\n' "$1" "$2"; }
fail() { FAILED=$((FAILED + 1)); printf 'FAIL %s — %s\n' "$1" "$2"; }
skip() { SKIPPED=$((SKIPPED + 1)); printf 'SKIP %s — %s\n' "$1" "$2"; }
note() { printf '     %s\n' "$1"; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/r05-check-r5.XXXXXX")" || { echo "cannot create work dir"; exit 2; }
# shellcheck disable=SC2329  # invoked indirectly by the EXIT trap below
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

printf '== R05 sync-async-execution-model — revision 5 evidence checks ==\n'
printf 'repository root: %s\n' "$ROOT"
printf 'run directory:   %s\n' "$RUN_DIR"
printf 'toolchain:       %s\n' "$(rustc --version)"
printf 'cargo:           %s\n' "$(cargo --version)"
printf 'host:            %s %s %s\n' "$(uname -s)" "$(uname -r)" "$(uname -m)"
printf 'retrieved-on:    %s (UTC; one of the two lines that advance on rerun)\n' "$(date -u +%Y-%m-%d)"
printf 'grep binary:     %s\n' "$GREP"
printf '\n'

# ---------------------------------------------------------------------------
# V00 — provenance of the tree the content assertions read.
# ---------------------------------------------------------------------------
HAVE_GIT=0
if [ -e "${ROOT}/.git" ]; then   # a directory in a normal clone, a file in a git worktree
  HEAD_SHA="$(git -C "$ROOT" rev-parse HEAD)"
  rc=$?
  if [ "$rc" -eq 0 ] && [ -n "$HEAD_SHA" ]; then
    HAVE_GIT=1
    pass V00 "repository HEAD resolved"
    note "HEAD = ${HEAD_SHA}"
  else
    fail V00 "git rev-parse HEAD failed (exit ${rc})"
  fi
else
  skip V00 "no .git entry; V06's HEAD-snapshot half is skipped with it"
fi

# ---------------------------------------------------------------------------
# V01 — the Muse leg: collected, and the file read here is the file collected.
# ---------------------------------------------------------------------------
if [ -f "$MUSE_RAW" ] && [ -f "$MUSE_OP" ]; then
  raw_sha="$(shasum -a 256 "$MUSE_RAW" | awk '{print $1}')"
  twin="${RUN_DIR}/raw/muse-${MUSE_SHA}.md"
  twin_sha="$( [ -f "$twin" ] && shasum -a 256 "$twin" | awk '{print $1}')"
  python3 - "$MUSE_OP" > "${WORK}/muse-op.txt" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
for k in ("state", "model", "actual_model", "provider", "actual_provider", "actor", "collected_at", "raw_sha256"):
    print(f"{k}={d.get(k, '')}")
PYEOF
  op_state="$($GREP -c '^state=succeeded$' "${WORK}/muse-op.txt")"
  op_model="$($GREP -c '^actual_model=muse-spark$' "${WORK}/muse-op.txt")"
  op_sha="$($GREP -c "^raw_sha256=${MUSE_SHA}$" "${WORK}/muse-op.txt")"
  body_label="$($GREP -c '^Actor: `research-muse-2026-09-17T033527Z-bfacc9e801a5`\. Model: `Muse Code powered by Meta Muse Spark`' "$MUSE_RAW")"
  lines="$(wc -l < "$MUSE_RAW" | tr -d ' ')"
  if [ "$raw_sha" = "$MUSE_SHA" ] && [ "$twin_sha" = "$MUSE_SHA" ] && [ "$op_state" = "1" ] \
     && [ "$op_model" = "1" ] && [ "$op_sha" = "1" ] && [ "$body_label" = "1" ]; then
    pass V01 "raw/muse.md is the collected Muse report: its digest equals operations/muse.json's raw_sha256 and its content-addressed twin"
    while IFS= read -r l; do note "operations/muse.json ${l}"; done < "${WORK}/muse-op.txt"
    note "raw/muse.md sha256=${raw_sha}, ${lines} lines; the body's own model label (line 3) is 'Muse Code powered by Meta Muse Spark' - an embedded label, recorded beside the operation's resolved model, not as a CLI model ID"
  else
    fail V01 "raw=${raw_sha} twin=${twin_sha} state=${op_state} model=${op_model} op-sha=${op_sha} body-label=${body_label}"
  fi
else
  fail V01 "raw/muse.md or operations/muse.json is missing"
fi

# ---------------------------------------------------------------------------
# V02 — the prompt the decision calls binding names Muse as an engine.
# ---------------------------------------------------------------------------
eng_line="$($GREP -n '^- engines: muse, opus, doxa$' "$PROMPT" | cut -d: -f1)"
subst="$($GREP -c 'This item substitutes Muse (Meta) for Codex under the `engine_overrides` pilot; its mirrored `- engines:` line is authoritative\.' "$PROMPT")"
python3 - "$IN_EXEC" > "${WORK}/exec.txt" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
hits = []
def walk(node, path):
    if isinstance(node, dict):
        for k, v in node.items():
            if k == "R05":
                eng = v.get("engines") if isinstance(v, dict) else v
                hits.append(f"{'/'.join(path) or '<root>'}: {eng}")
            walk(v, path + [k])
walk(d, [])
print("\n".join(hits))
PYEOF
exec_hits="$($GREP -c "\['muse', 'opus', 'doxa'\]" "${WORK}/exec.txt")"
exec_total="$(awk 'NF' "${WORK}/exec.txt" | wc -l | tr -d ' ')"
if [ "$eng_line" = "22" ] && [ "$subst" = "1" ] && [ "$exec_total" -ge 1 ] && [ "$exec_hits" = "$exec_total" ]; then
  pass V02 "inputs/prompt.md line 22 reads '- engines: muse, opus, doxa' and states the Muse-for-Codex substitution; every R05 entry in inputs/EXECUTION.json agrees"
  while IFS= read -r l; do note "inputs/EXECUTION.json ${l}"; done < "${WORK}/exec.txt"
else
  fail V02 "engines line at '${eng_line}' (want 22), substitution sentence=${subst}, EXECUTION.json R05 entries naming muse/opus/doxa=${exec_hits} of ${exec_total}"
fi

# ---------------------------------------------------------------------------
# V03 — Muse's position, in its own words, at the lines the decision cites.
# ---------------------------------------------------------------------------
line_is() { # $1 line number, $2 fixed string that must occur on that line
  sed -n "${1}p" "$MUSE_RAW" | $GREP -cF -- "$2"
}
q_rev9="$(line_is 47 'R69 published decision rev 9')"
q_tax="$(line_is 136 'The async tax is real (~4x deps, ~2x')"
q_counts="$(line_is 132 '**30**')"
q_altA="$(line_is 175 "strands R69's tokio web feature behind per-handler bridging and splits the template into two I/O models")"
q_altD="$(line_is 178 'Rust'"'"'s is per-callsite and must be taught, tested, and never forgotten')"
q_rec="$(line_is 233 'Async end-to-end: **`tokio 1.53.1`**')"
q_trade="$(line_is 207 'wrong trade once R69 put tokio in the tree')"
q_rev10="$(line_is 223 'R69 revision 10 (accepted but unpublished at the time of')"
q_noconf="$(line_is 601 'No `CONFLICT:` line: the recommendation needs no registered value changed')"
q_crates="$(line_is 58 '**`rust-lang/crates.io`**')"
if [ "$q_rev9" = "1" ] && [ "$q_tax" = "1" ] && [ "$q_counts" = "1" ] && [ "$q_altA" = "1" ] \
   && [ "$q_altD" = "1" ] && [ "$q_rec" = "1" ] && [ "$q_trade" = "1" ] && [ "$q_rev10" = "1" ] \
   && [ "$q_noconf" = "1" ] && [ "$q_crates" = "1" ]; then
  pass V03 "Muse's recommendation, its objections to a sync core, its R69 reading and its no-CONFLICT line sit at the cited lines of raw/muse.md"
  note "line 47 cites R69 rev 9 as its authority; line 223 notes revision 10 in prose only"
  note "line 132/136: the measured counts and 'The async tax is real'; line 207: 'wrong trade once R69 put tokio in the tree'"
  note "line 175 (its alternative A) and line 178 (its alternative D): the two-I/O-models and per-callsite-bridge objections"
  note "line 233: 'Async end-to-end: tokio 1.53.1'; line 601: 'No CONFLICT: line'; line 58: rust-lang/crates.io as reference"
else
  fail V03 "rev9=${q_rev9} tax=${q_tax} counts=${q_counts} altA=${q_altA} altD=${q_altD} rec=${q_rec} trade=${q_trade} rev10=${q_rev10} noconf=${q_noconf} crates=${q_crates} (all want 1)"
fi

# ---------------------------------------------------------------------------
# V04 — Muse-aware counterpart of C18: unlike the three Doxa bodies (0 / 0 / 0),
#       the Muse body does see R69, R01's async-trait clause and the bridge.
# ---------------------------------------------------------------------------
m_r69="$($GREP -c 'R69' "$MUSE_RAW")"
m_dep="$($GREP -c 'dep:tokio' "$MUSE_RAW")"
m_at="$($GREP -c 'async-trait' "$MUSE_RAW")"
m_sb="$($GREP -c 'spawn_blocking' "$MUSE_RAW")"
m_r10="$($GREP -c 'revision 10\|rev 10' "$MUSE_RAW")"
m_exec="$($GREP -c '^Executed 2026-09-21' "$MUSE_RAW")"
if [ "$m_r69" = "26" ] && [ "$m_dep" = "0" ] && [ "$m_at" = "8" ] && [ "$m_sb" = "6" ] && [ "$m_r10" = "2" ] && [ "$m_exec" = "3" ]; then
  pass V04 "the Muse body cites R69, async-trait and spawn_blocking, and labels three validation blocks as executed; it never writes dep:tokio"
  note "${GREP} -c line counts in raw/muse.md: R69=${m_r69}, dep:tokio=${m_dep}, async-trait=${m_at}, spawn_blocking=${m_sb}, 'revision 10|rev 10'=${m_r10}, lines opening 'Executed 2026-09-21'=${m_exec}"
  note "contrast with r05-check.sh C18: each Doxa body carries 0 / 0 / 0 for dep:tokio, R69 and async-trait"
else
  fail V04 "R69=${m_r69} (want 26) dep:tokio=${m_dep} (0) async-trait=${m_at} (8) spawn_blocking=${m_sb} (6) rev10=${m_r10} (2) executed=${m_exec} (3)"
fi

# ---------------------------------------------------------------------------
# V05 — reconcile Muse's package counts with the decision's. Muse's four
#       configurations are transcribed from raw/muse.md lines 130-136 and
#       632-637; each is counted two ways:
#         muse method:     cargo tree --edges normal --prefix none | sort -u | wc -l
#         decision method: the same, after stripping cargo's " (*)" repeat marker
#       A package cargo has already printed is printed again with " (*)", and
#       sort -u keeps both spellings, so the muse method counts some packages twice.
# ---------------------------------------------------------------------------
mk_pkg() { # $1 name, $2 dependency block
  mkdir -p "${WORK}/$1/src"
  echo 'fn main() {}' > "${WORK}/$1/src/main.rs"
  printf '[package]\nname = "%s"\nversion = "0.0.0"\nedition = "2024"\nrust-version = "1.96"\n\n[dependencies]\n%s\n' "$1" "$2" > "${WORK}/$1/Cargo.toml"
}
use_lock() { # $1 package dir name under WORK, $2 lockfile name beside this script
  if [ -f "${SCRIPT_DIR}/$2" ]; then
    cp "${SCRIPT_DIR}/$2" "${WORK}/$1/Cargo.lock"
  else
    ( cd "${WORK}/$1" && cargo generate-lockfile -q 2>> "${WORK}/cargo.err" ) \
      && cp "${WORK}/$1/Cargo.lock" "${SCRIPT_DIR}/$2"
    note "first run: generated and snapshotted $2; later runs reuse it with --locked"
  fi
}
mk_pkg p_muse_ureq 'ureq = { version = "3.4.2", features = ["rustls"] }'
mk_pkg p_muse_async 'tokio = { version = "1.53.1", features = ["rt-multi-thread", "macros"] }
reqwest = { version = "0.13.5", default-features = false, features = ["rustls", "json"] }'
mk_pkg p_muse_async_defaults 'tokio = { version = "1.53.1", features = ["rt-multi-thread", "macros"] }
reqwest = { version = "0.13.5", features = ["json"] }'
mk_pkg p_muse_blocking 'reqwest = { version = "0.13.5", default-features = false, features = ["blocking", "rustls"] }'

v05_ok=1
while IFS=' ' read -r pkg reported want_muse want_dec want_tokio; do
  [ -n "$pkg" ] || continue
  use_lock "$pkg" "${pkg}.Cargo.lock"
  ( cd "${WORK}/${pkg}" && cargo tree --edges normal --prefix none --locked 2>> "${WORK}/cargo.err" ) > "${WORK}/${pkg}.tree"
  got_muse="$(sort -u "${WORK}/${pkg}.tree" | wc -l | tr -d ' ')"
  got_dec="$(sed 's/ (\*)$//' "${WORK}/${pkg}.tree" | awk 'NF' | sort -u | wc -l | tr -d ' ')"
  got_tokio="$($GREP -c '^tokio v1\.53\.1$' <(sed 's/ (\*)$//' "${WORK}/${pkg}.tree" | sort -u))"
  note "${pkg}: muse-method=${got_muse} (Muse reported ${reported}, today minus Muse = $((got_muse - reported))), decision-method=${got_dec}, tokio v1.53.1 present=${got_tokio}"
  if [ "$got_muse" != "$want_muse" ] || [ "$got_dec" != "$want_dec" ] || [ "$got_tokio" != "$want_tokio" ]; then
    v05_ok=0
    note "  expected muse-method=${want_muse}, decision-method=${want_dec}, tokio=${want_tokio}"
  fi
done <<'CONFIGS'
p_muse_ureq 30 30 28 0
p_muse_async 118 117 88 1
p_muse_async_defaults 136 135 104 1
p_muse_blocking 115 114 85 1
CONFIGS
if [ "$v05_ok" = "1" ]; then
  pass V05 "Muse's counts are reproduced to within one package by Muse's own method, and the decision's method gives 28 / 88 / 104 / 85 for the same four configurations"
  note "method: the muse method keeps cargo's ' (*)' repeat lines, which inflates every tokio-bearing tree by 29-31 lines; ureq's tree only by 2"
  note "configuration: the decision's C10/C11 scenarios add serde + serde_json (and ureq's json feature, or async-trait and tokio's six R69 features) to these bare clients, which is 38 - 28 = 10 on the sync side and 93 - 88 = 5 on the async side"
  note "the one-package shortfall against Muse on the three tokio-bearing trees is unexplained: Muse resolved on 2026-09-21 and committed no lockfile"
  note "the direction is the same under both methods and both configurations: the async client stacks are 3-4x the sync one, and reqwest::blocking carries tokio v1.53.1"
else
  fail V05 "at least one configuration moved; see the per-package lines above"
  note "captured cargo stderr: $(head -3 "${WORK}/cargo.err" 2>/dev/null)"
fi

# ---------------------------------------------------------------------------
# V06 — the round-4 audit's F3: the run's input registry snapshot against the
#       live registry, working tree and (historically) HEAD.
# ---------------------------------------------------------------------------
rows_differing() { # $1 file a, $2 file b -> parameter names whose rows differ
  python3 - "$1" "$2" <<'PYEOF'
import sys
def rows(p):
    out = {}
    for line in open(p, encoding="utf-8"):
        if line.startswith("| ") and line.count(" | ") >= 3:
            out[line.split(" | ")[0][2:].strip()] = line
    return out
a, b = rows(sys.argv[1]), rows(sys.argv[2])
print(" ".join(sorted(k for k in set(a) | set(b) if a.get(k) != b.get(k))) or "-")
PYEOF
}
wt_diff="$(rows_differing "$IN_PARAMS" "$REGISTRY")"
in_sha="$(shasum -a 256 "$IN_PARAMS" | awk '{print $1}')"
reg_sha="$(shasum -a 256 "$REGISTRY" | awk '{print $1}')"
if [ "$wt_diff" = "ci-job-structure" ]; then
  pass V06 "working tree: inputs/PARAMETERS.md and docs/port/PARAMETERS.md differ in exactly one row, ci-job-structure; web-extra-surface is identical in both"
  note "inputs/PARAMETERS.md sha256=${in_sha}; docs/port/PARAMETERS.md sha256=${reg_sha}"
else
  fail V06 "working-tree rows that differ: '${wt_diff}' (want 'ci-job-structure')"
fi
if [ "$HAVE_GIT" = "1" ]; then
  rel_in="${IN_PARAMS#"${ROOT}"/}"
  git -C "$ROOT" show "HEAD:${rel_in}" > "${WORK}/head-inputs.md" 2>/dev/null
  git -C "$ROOT" show "HEAD:docs/port/PARAMETERS.md" > "${WORK}/head-registry.md" 2>/dev/null
  head_diff="$(rows_differing "${WORK}/head-inputs.md" "${WORK}/head-registry.md")"
  head_in_sha="$(shasum -a 256 "${WORK}/head-inputs.md" | awk '{print $1}')"
  note "historical, at HEAD: rows that differ = '${head_diff}'; HEAD's inputs/PARAMETERS.md sha256=${head_in_sha}"
fi

# ---------------------------------------------------------------------------
# V07 — Muse's recommended core under R69 revision 10's shape: the root package
#       carries tokio non-optionally (raw/muse.md line 611), the web feature
#       names the optional member (T06's construction). Does it parse, and does
#       the runtime reach the root package's default tree?
# ---------------------------------------------------------------------------
mkdir -p "${WORK}/p_ws_rev10_muse/src" "${WORK}/p_ws_rev10_muse/crates/web/src"
cat > "${WORK}/p_ws_rev10_muse/Cargo.toml" <<'EOF'
[package]
name = "rs-launch-blueprint"
version = "0.0.0"
edition = "2024"
rust-version = "1.96"

[dependencies]
tokio = { version = "1.53.1", features = ["rt-multi-thread", "macros"] }
reqwest = { version = "0.13.5", features = ["json"] }
async-trait = "0.1.92"
serde = { version = "1.0.229", features = ["derive"] }
serde_json = "1.0.151"
rs-launch-blueprint-web = { path = "crates/web", optional = true }

[features]
web = ["dep:rs-launch-blueprint-web"]

[workspace]
members = ["crates/web"]
EOF
echo 'fn main() {}' > "${WORK}/p_ws_rev10_muse/src/main.rs"
cat > "${WORK}/p_ws_rev10_muse/crates/web/Cargo.toml" <<'EOF'
[package]
name = "rs-launch-blueprint-web"
version = "0.0.0"
edition = "2024"
rust-version = "1.96"

[dependencies]
axum = "0.8.9"
tokio = { version = "1.53.1", features = ["rt-multi-thread", "net", "signal", "macros", "time", "sync"] }
EOF
echo 'pub fn build_router() {}' > "${WORK}/p_ws_rev10_muse/crates/web/src/lib.rs"
use_lock p_ws_rev10_muse p_ws_rev10_muse.Cargo.lock
( cd "${WORK}/p_ws_rev10_muse" && cargo metadata --no-deps --format-version 1 ) > /dev/null 2>> "${WORK}/cargo.err"
m10_parse=$?
( cd "${WORK}/p_ws_rev10_muse" && cargo tree -i tokio -e normal --locked ) > "${WORK}/m10-tokio-off.txt" 2>&1
m10_tokio_rc=$?
m10_tokio_hit="$($GREP -c '^tokio v1\.53\.1$' "${WORK}/m10-tokio-off.txt")"
m10_off="$( ( cd "${WORK}/p_ws_rev10_muse" && cargo tree --prefix none -e normal --locked 2>> "${WORK}/cargo.err" ) | sed 's/ (\*)$//' | awk 'NF' | sort -u | wc -l | tr -d ' ')"
if [ "$m10_parse" -eq 0 ] && [ "$m10_tokio_rc" -eq 0 ] && [ "$m10_tokio_hit" = "1" ] && [ "$m10_off" = "106" ]; then
  pass V07 "under R69 revision 10's shape Muse's core parses (no CONFLICT: needed) and puts tokio v1.53.1 in the root package's DEFAULT tree (criterion 1 fails)"
  note "cargo metadata exit=${m10_parse}; cargo tree -i tokio -e normal (feature off) exit=${m10_tokio_rc}, ${GREP} matches for 'tokio v1.53.1'=${m10_tokio_hit}"
  note "root package default tree: ${m10_off} unique normal deps (decision method) against r05-check-r3.sh T06's 38 for the synchronous core in the same shape"
else
  fail V07 "parse=${m10_parse} tokio-rc=${m10_tokio_rc} tokio-hit=${m10_tokio_hit} default-deps=${m10_off} (want 0 / 0 / 1 / 106)"
  note "captured cargo stderr: $(head -3 "${WORK}/cargo.err" 2>/dev/null)"
fi

# ---------------------------------------------------------------------------
# V08 — the same core under R69 revision 9's form, the revision Muse cites as
#       its authority (raw/muse.md line 47): the root package carries both the
#       feature web = ["dep:axum", "dep:tokio"] and Muse's non-optional tokio.
# ---------------------------------------------------------------------------
mkdir -p "${WORK}/p_rev9_muse/src"
echo 'fn main() {}' > "${WORK}/p_rev9_muse/src/main.rs"
cat > "${WORK}/p_rev9_muse/Cargo.toml" <<'EOF'
[package]
name = "p_rev9_muse"
version = "0.0.0"
edition = "2024"
rust-version = "1.96"

[dependencies]
tokio = { version = "1.53.1", features = ["rt-multi-thread", "macros"] }
reqwest = { version = "0.13.5", features = ["json"] }
axum = { version = "0.8.9", optional = true }

[features]
web = ["dep:axum", "dep:tokio"]
EOF
( cd "${WORK}/p_rev9_muse" && cargo metadata --no-deps --format-version 1 --offline ) > /dev/null 2> "${WORK}/rev9.err"
r9_rc=$?
r9_diag="$($GREP -c 'feature `web` includes `dep:tokio`, but `tokio` is not an optional dependency' "${WORK}/rev9.err")"
if [ "$r9_rc" -ne 0 ] && [ "$r9_diag" = "1" ]; then
  pass V08 "under R69 revision 9's form Muse's non-optional tokio makes the owned feature string a manifest error, so against the revision Muse cites a CONFLICT: line would have been required"
  note "cargo metadata exit=${r9_rc}; ${GREP} -c for the dep:tokio diagnostic=${r9_diag}"
  note "diagnostic: $($GREP -m1 'dep:tokio' "${WORK}/rev9.err")"
else
  fail V08 "exit=${r9_rc} (want non-zero), diagnostic matches=${r9_diag} (want 1)"
fi

# ---------------------------------------------------------------------------
# V09 — Muse's reference implementations, at pinned commits through the GitHub
#       contents API: crates.io ships the async stack; rustup's entry point is a
#       sync fn main driving an explicit tokio runtime through block_on.
# ---------------------------------------------------------------------------
gh_file() { # $1 owner/repo, $2 path, $3 ref, $4 output
  gh api "repos/$1/contents/$2?ref=$3" --jq .content 2>> "${WORK}/gh.err" | base64 -d > "$4" 2>> "${WORK}/gh.err"
}
gh_file rust-lang/crates.io Cargo.toml "$CRATESIO_REF" "${WORK}/cio.toml"
gh_file rust-lang/rustup src/bin/rustup-init.rs "$RUSTUP_REF" "${WORK}/rustup-init.rs"
gh_file rust-lang/rustup Cargo.toml "$RUSTUP_REF" "${WORK}/rustup.toml"
c_at="$(sed -n 74p "${WORK}/cio.toml" | $GREP -cF 'async-trait = "=0.1.92"')"
c_axum="$(sed -n 82p "${WORK}/cio.toml" | $GREP -cF 'axum = { version = "=0.8.9"')"
c_req="$(sed -n 150p "${WORK}/cio.toml" | $GREP -cF 'reqwest = { version = "=0.13.5"')"
c_tokio="$(sed -n 163p "${WORK}/cio.toml" | $GREP -cF 'tokio = { version = "=1.53.1"')"
r_main="$($GREP -cF 'fn main() -> anyhow::Result<ExitCode> {' "${WORK}/rustup-init.rs")"
r_rt="$($GREP -cF 'tokio::runtime::Builder::new_multi_thread()' "${WORK}/rustup-init.rs")"
r_bo="$($GREP -cF 'runtime.block_on(async {' "${WORK}/rustup-init.rs")"
r_req="$(sed -n 79p "${WORK}/rustup.toml" | $GREP -cF '"blocking"')"
if [ "$c_at" = "1" ] && [ "$c_axum" = "1" ] && [ "$c_req" = "1" ] && [ "$c_tokio" = "1" ] \
   && [ "$r_main" = "1" ] && [ "$r_rt" = "1" ] && [ "$r_bo" = "1" ] && [ "$r_req" = "1" ]; then
  pass V09 "rust-lang/crates.io pins async-trait =0.1.92, axum =0.8.9, reqwest =0.13.5 and tokio =1.53.1; rustup-init is a sync fn main driving tokio through block_on"
  note "GET https://api.github.com/repos/rust-lang/crates.io/contents/Cargo.toml?ref=${CRATESIO_REF}: lines 74 / 82 / 150 / 163 (Muse cited :82, :151, :164 on its own date's main)"
  note "GET https://api.github.com/repos/rust-lang/rustup/contents/src/bin/rustup-init.rs?ref=${RUSTUP_REF}: fn main -> ExitCode=${r_main}, new_multi_thread=${r_rt}, block_on=${r_bo}; Cargo.toml line 79 reqwest with the blocking feature=${r_req}"
else
  fail V09 "crates.io async-trait=${c_at} axum=${c_axum} reqwest=${c_req} tokio=${c_tokio}; rustup main=${r_main} runtime=${r_rt} block_on=${r_bo} blocking=${r_req}"
  note "captured gh stderr: $(head -3 "${WORK}/gh.err" 2>/dev/null)"
fi

# ---------------------------------------------------------------------------
# V10 — Muse's source reading of reqwest::blocking's in-runtime guard, at the
#       immutable tag v0.13.5 (Muse cited wait.rs:77-86).
# ---------------------------------------------------------------------------
gh_file seanmonstar/reqwest src/blocking/wait.rs v0.13.5 "${WORK}/wait.rs"
w_fn="$(sed -n 81p "${WORK}/wait.rs" | $GREP -cxF 'fn enter() {')"
w_cfg="$(sed -n 83p "${WORK}/wait.rs" | $GREP -cF '#[cfg(debug_assertions)]')"
w_rt="$(sed -n 85p "${WORK}/wait.rs" | $GREP -cF 'tokio::runtime::Builder::new_current_thread()')"
if [ "$w_fn" = "1" ] && [ "$w_cfg" = "1" ] && [ "$w_rt" = "1" ]; then
  pass V10 "reqwest v0.13.5's blocking in-runtime guard is compiled only under debug_assertions"
  note "GET https://api.github.com/repos/seanmonstar/reqwest/contents/src/blocking/wait.rs?ref=v0.13.5: 'fn enter() {' at line 81, '#[cfg(debug_assertions)]' at 83, the shell runtime at 85 - Muse's cited range 77-86 is off by four lines; the substance holds"
else
  fail V10 "fn enter=${w_fn} cfg=${w_cfg} runtime=${w_rt} (all want 1)"
  note "captured gh stderr: $(head -3 "${WORK}/gh.err" 2>/dev/null)"
fi

# ---------------------------------------------------------------------------
# V11 — the ten revision-1 to revision-3 artifacts are untouched.
# ---------------------------------------------------------------------------
artifacts_ok=1
while IFS=' ' read -r want name; do
  [ -n "$name" ] || continue
  if [ ! -f "${SCRIPT_DIR}/${name}" ]; then
    artifacts_ok=0
    note "missing prior artifact: ${name}"
    continue
  fi
  got="$(shasum -a 256 "${SCRIPT_DIR}/${name}" | awk '{print $1}')"
  note "${name} sha256=${got}"
  [ "$got" = "$want" ] || artifacts_ok=0
done <<'ARTIFACTS'
e036bb2833c4263cd680627754f5ef792c87d82dea94e0e3e401ead1d1779459 r05-check.sh
610bf43d97c41039c6929f5daf1702f23618af5f3df217a50dedb9e85593df1e r05-check.log
c961172b3cd6e657462acf93d43913ab7dc97f903dd777c5a0c5e5f541ed6da5 r05-check-archive-r2.log
abcfd78e46fd7f2ff89a7bb3d43d4d62510a3aed9cf098c72ed82eee991850a1 p_scen_sync.Cargo.lock
4be720643bfcf535430f70f8e652eda51d746dcd7bd62bb86cc13d4892efcef9 p_scen_async.Cargo.lock
48d4aa737bdafbc28bb606a09849c32265381bb0c0db4b38263210ee8729961b p_scen_async_defaults.Cargo.lock
3225b798bb42e26c426b340b169f6c1e7515c3991db68890a543a87a42af7c67 r05-check-r3.sh
12d7caddb04d9b7d2125f955dc39efeffaf0d8d0eff012f9cf200ef3fcd6eaa5 r05-check-r3.log
620001fdcdc177e7ebe6534a232bbb5bdaef861c8d204680f2c4be39f66c4a9b r05-check-r3-archive.log
34a98f37f5493b9b55f15ba4c2b0e3c961c72a53b307f5ff64b7e5a238a88e90 p_ws_rev10.Cargo.lock
ARTIFACTS
if [ "$artifacts_ok" = "1" ]; then
  pass V11 "the ten revision-1 to revision-3 evidence artifacts are byte-identical to their committed digests"
else
  fail V11 "at least one prior artifact is missing or its digest moved; see the per-file lines above"
fi

printf '\n== summary ==\n'
printf 'passed=%d failed=%d skipped=%d\n' "$PASSED" "$FAILED" "$SKIPPED"
if [ "$FAILED" -gt 0 ]; then
  printf 'RESULT: FAIL\n'
  exit 1
fi
printf 'RESULT: PASS\n'
exit 0
