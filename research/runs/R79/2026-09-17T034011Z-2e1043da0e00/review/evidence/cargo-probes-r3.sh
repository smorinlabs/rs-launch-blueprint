#!/usr/bin/env bash
# R79 prometheus-metrics, revision 3 -- the cargo probes, re-shaped and repaired.
#
# What changed from cargo-probes.sh (revision 1, kept byte-identical beside this
# file as the record of the revision-1 run):
#   - Every cargo build/check/test passes --target-dir "$d/target", so a
#     CARGO_TARGET_DIR in the environment cannot move the binaries away from the
#     path the size probe reads (audit-claude EA-1). Sizes are read with
#     `wc -c <`, which is portable; an unreadable size is a counted FAIL, never
#     an abort.
#   - E4 resolves against its OWN snapshotted lock (locks-r3/baseB-msrv.lock),
#     walks its OWN `cargo tree` graph, and FAILs if any crate of that graph is
#     missing from `cargo metadata` at the same version, instead of silently
#     skipping it (EA-2).
#   - Binary bytes are toolchain-bound: the toolchain is printed beside them and
#     the delta is asserted against a stated tolerance, not quoted as exact (EA-3).
#   - cargo's progress lines are filtered, the advisory-db path is redacted, and
#     every value that legitimately moves between honest reruns is printed on a
#     line that begins `volatile:` (EA-5).
#   - promtool is fetched at the pinned Prometheus 3.14.0 release and verified
#     against the release's sha256sums.txt (and, on darwin-arm64, a literal pin)
#     when none is on PATH, so E8 re-executes on a stock host (EA-6).
#   - The probe package now has R69 revision 9's single-package shape: optional
#     axum and tokio behind `web`, and `metrics = ["web", "dep:metrics",
#     "dep:metrics-exporter-prometheus"]` (audit-fable F5).
#   - The metrics module is copied verbatim from r3-obs-metrics.rs, the file the
#     decision quotes byte for byte, and new tests assert its HTTP behaviour:
#     Cache-Control, Content-Type, the R13.3 400, and Accept-independence (F4);
#     the metrics_enabled = false path (F1); and `--features web` alone (F3).
#
# It builds only throwaway probe packages under a $TMPDIR subdirectory it creates
# and deletes. It writes exactly two kinds of file beside itself: lock snapshots
# under locks-r3/ (only when missing) and the verbatim scrape promtool parses,
# scrape-sample-r3.txt. It never writes locks/ or scrape-sample.txt.
#
# Exits non-zero if any check FAILs. Every SKIP is named.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
locks_r1="$here/locks"
locks="$here/locks-r3"
mkdir -p "$locks"

GREP=/usr/bin/grep
UA='rs-launch-blueprint research (https://github.com/smorinlabs/rs-launch-blueprint)'

METRICS_V=0.24.6
EXPORTER_V=0.18.3
AXUM_V=0.8.9
TOKIO_V=1.53.1
TOWER_V=0.5.3
AXUM_PROM_V=0.10.1
MSRV=1.96
PROM_V=3.14.0
PROM_SHA_DARWIN_ARM64=a9623f7f4fe65b1b171b423c1a72bbf23dfdf41a171dcb33e7dd302af80dc01c
# Revision 1 measured +378,048 B on rustc 1.98.0; the empirical audit measured
# +378,016 B on rustc 1.98.1. Bytes move with the compiler, so the delta is
# asserted inside +/-10% of revision 1's figure rather than quoted as exact.
DELTA_REF=378048
DELTA_MIN=340243
DELTA_MAX=415853

pass_count=0
fail_count=0
skip_count=0

pass() { pass_count=$((pass_count + 1)); printf 'PASS  %s\n' "$*"; }
fail() { fail_count=$((fail_count + 1)); printf 'FAIL  %s\n' "$*"; }
skip() { skip_count=$((skip_count + 1)); printf 'SKIP  %s\n' "$*"; }

assert_contains() { # file needle label
  if [ -f "$1" ] && "$GREP" -qF -- "$2" "$1"; then
    pass "$3"
  else
    fail "$3 -- expected substring not found: $2"
  fi
}

assert_absent() { # file needle label
  if [ -f "$1" ] && "$GREP" -qF -- "$2" "$1"; then
    fail "$3 -- substring present but must be absent: $2"
  else
    pass "$3"
  fi
}

assert_eq() { # actual expected label
  if [ "$1" = "$2" ]; then
    pass "$3 (= $2)"
  else
    fail "$3 -- observed '$1', expected '$2'"
  fi
}

# cargo's progress chatter depends on the state of CARGO_HOME and on other
# processes holding the registry lock; none of it is a result.
drop_noise() {
  "$GREP" -vE '^[[:space:]]*(Blocking waiting for file lock|Updating crates\.io index|Updating `|Downloading crates|Downloaded |Compiling |Checking |Finished |Running |Fetching advisory database|Locking [0-9]+ packages|Adding |Unpacking )' || true
}

scratch="$(mktemp -d "${TMPDIR:-/tmp}/rslb-r79-probe-r3.XXXXXX")"
# shellcheck disable=SC2329  # invoked indirectly by the EXIT trap below
cleanup() { rm -rf "$scratch"; }
trap cleanup EXIT

echo "== toolchain and environment (header: these lines differ between hosts and runs) =="
printf 'volatile: %s\n' "$(rustc --version)"
printf 'volatile: %s\n' "$(cargo --version)"
printf 'volatile: %s\n' "$("$GREP" --version | head -1)"
printf 'volatile: uname %s %s\n' "$(uname -s)" "$(uname -m)"
printf 'volatile: date-utc %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'volatile: scratch %s\n' "$scratch"
printf 'volatile: CARGO_TARGET_DIR in the environment = %s (ignored: every build passes --target-dir)\n' \
  "${CARGO_TARGET_DIR:-<unset>}"
echo

stable_minor="$(rustc --version | sed -n 's/^rustc 1\.\([0-9][0-9]*\)\..*$/\1/p')"
if [ -n "$stable_minor" ]; then
  floor_minor=$((stable_minor - 2))
  assert_eq "1.$floor_minor" "$MSRV" "floor derived from the live toolchain (stable minus 2) equals the probed MSRV"
else
  skip "msrv floor derivation (could not parse rustc --version)"
fi
echo

# ---------------------------------------------------------------- helpers ----

count_tree() { # <dir> <extra cargo tree args...> -> distinct "name vX.Y.Z" lines
  local dir="$1"
  shift
  ( cd "$dir" && cargo tree -e normal --prefix none "$@" 2> "$scratch/cargo-stderr.txt" ) \
    | sed 's/ (\*)$//' \
    | sed 's/ (proc-macro)$//' \
    | awk 'NF >= 2 { print $1" "$2 }' \
    | sort -u
  drop_noise < "$scratch/cargo-stderr.txt" >&2
}

resolve() { # <dir> <lock-dir> <name> : reuse a snapshotted lock, or create one.
  local dir="$1" from="$2" name="$3"
  if [ -f "$from/$name.lock" ]; then
    cp "$from/$name.lock" "$dir/Cargo.lock"
    printf 'lock: reused snapshot %s/%s.lock\n' "$(basename "$from")" "$name"
  else
    ( cd "$dir" && cargo generate-lockfile ) > "$scratch/gen-$name.log" 2>&1
    cp "$dir/Cargo.lock" "$locks/$name.lock"
    printf 'lock: created snapshot locks-r3/%s.lock\n' "$name"
  fi
}

binary_size() { # <path> -> bytes, or empty if unreadable
  if [ -f "$1" ]; then
    wc -c < "$1" | tr -d ' '
  fi
}

# ------------------------------------------------- base A: exporter only ----
for variant in nodefault default; do
  d="$scratch/baseA-$variant"
  mkdir -p "$d/src"
  if [ "$variant" = nodefault ]; then
    exporter_line="metrics-exporter-prometheus = { version = \"$EXPORTER_V\", default-features = false }"
  else
    exporter_line="metrics-exporter-prometheus = { version = \"$EXPORTER_V\" }"
  fi
  cat > "$d/Cargo.toml" <<EOF
[package]
name = "probe-a-$variant"
version = "0.0.0"
edition = "2024"
rust-version = "$MSRV"
publish = false

[dependencies]
metrics = "$METRICS_V"
$exporter_line
EOF
  echo 'pub fn probe() {}' > "$d/src/lib.rs"
  resolve "$d" "$locks_r1" "baseA-$variant"
  count_tree "$d" --locked > "$scratch/treeA-$variant.txt"
done

a_off="$(wc -l < "$scratch/treeA-nodefault.txt" | tr -d ' ')"
a_on="$(wc -l < "$scratch/treeA-default.txt" | tr -d ' ')"
echo "== E2 : exporter default features, minimal base (revision-1 locks, read-only) =="
printf 'crates with default-features = false : %s\n' "$a_off"
printf 'crates with the exporter defaults on : %s\n' "$a_on"
assert_eq "$a_off" "37" "E2 crate count with default-features = false"
assert_eq "$a_on" "81" "E2 crate count with the exporter defaults on"
assert_contains "$scratch/treeA-default.txt" "aws-lc-sys" "E2 aws-lc-sys is pulled in by the exporter defaults"
assert_absent "$scratch/treeA-nodefault.txt" "aws-lc-sys" "E2 aws-lc-sys is absent with default-features = false"
assert_absent "$scratch/treeA-nodefault.txt" "rustls" "E2 rustls is absent with default-features = false"
assert_absent "$scratch/treeA-nodefault.txt" "tokio " "E2 no tokio edge with default-features = false"
echo

# ------------------------- base B: R69 revision 9's single-package shape -----
d="$scratch/baseB"
mkdir -p "$d/src/bin" "$d/src/web/obs" "$d/tests"
cat > "$d/Cargo.toml" <<EOF
[package]
name = "probe-web"
version = "0.0.0"
edition = "2024"
rust-version = "$MSRV"
publish = false

[lib]
name = "probe_web"
path = "src/lib.rs"

[[bin]]
name = "probe-serve"
path = "src/bin/probe-serve.rs"
required-features = ["web"]

[dependencies]
axum = { version = "$AXUM_V", optional = true }
tokio = { version = "$TOKIO_V", optional = true, features = ["rt-multi-thread", "net", "signal", "macros", "time", "sync"] }
metrics = { version = "$METRICS_V", optional = true }
metrics-exporter-prometheus = { version = "$EXPORTER_V", optional = true, default-features = false }

[dev-dependencies]
tower = { version = "$TOWER_V", features = ["util"] }
http-body-util = "0.1"

[features]
web = ["dep:axum", "dep:tokio"]
metrics = ["web", "dep:metrics", "dep:metrics-exporter-prometheus"]

[profile.release]
strip = true
EOF

cat > "$d/src/lib.rs" <<'RS'
#[cfg(feature = "web")]
pub mod web;
RS

cat > "$d/src/web/mod.rs" <<'RS'
use axum::{Router, http::StatusCode, routing::get};

#[cfg(feature = "metrics")]
pub mod obs;

async fn ok_handler() -> &'static str {
    "ok"
}

async fn boom_handler() -> (StatusCode, &'static str) {
    (StatusCode::INTERNAL_SERVER_ERROR, "boom")
}

async fn not_found() -> StatusCode {
    #[cfg(feature = "metrics")]
    obs::metrics::count_unmatched();
    StatusCode::NOT_FOUND
}

/// `metrics_enabled` stands for R77's `WebSettings::metrics_enabled`, read from
/// `RSLBP_WEB_METRICS_ENABLED` and `true` by default. The branch sits at the
/// composition root, as py's does at `app.py:148`.
pub fn build_router(metrics_enabled: bool) -> Router {
    let business = Router::new()
        .route("/v1/projects/{id}", get(ok_handler))
        .route("/v1/boom", get(boom_handler));
    #[cfg(feature = "metrics")]
    let business = if metrics_enabled {
        obs::metrics::instrument(business)
    } else {
        business
    };
    #[cfg(not(feature = "metrics"))]
    let _ = metrics_enabled;
    business.fallback(not_found)
}
RS

cat > "$d/src/web/obs/mod.rs" <<'RS'
pub mod metrics;
RS
cp "$here/r3-obs-metrics.rs" "$d/src/web/obs/metrics.rs"
printf 'module under test: r3-obs-metrics.rs, sha256 %s\n' \
  "$(shasum -a 256 "$here/r3-obs-metrics.rs" | awk '{print $1}')"

cat > "$d/src/bin/probe-serve.rs" <<'RS'
#[tokio::main]
async fn main() -> std::process::ExitCode {
    let router = probe_web::web::build_router(true);
    #[cfg(feature = "metrics")]
    {
        tokio::spawn(probe_web::web::obs::metrics::run_upkeep(
            probe_web::web::obs::metrics::recorder(),
        ));
    }
    if std::env::var_os("PROBE_SERVE_BIND").is_none() {
        return std::process::ExitCode::from(0);
    }
    let listener = match tokio::net::TcpListener::bind("127.0.0.1:0").await {
        Ok(listener) => listener,
        Err(_) => return std::process::ExitCode::from(1),
    };
    match axum::serve(listener, router)
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await
    {
        Ok(()) => std::process::ExitCode::from(0),
        Err(_) => std::process::ExitCode::from(1),
    }
}
RS

cat > "$d/tests/common.rs" <<'RS'
#![allow(dead_code)]
use axum::{Router, body::Body, http::Request, http::Response};
use http_body_util::BodyExt;
use tower::ServiceExt;

pub async fn send(app: &Router, uri: &str, accept: Option<&str>) -> (Response<()>, String) {
    let mut builder = Request::builder().uri(uri);
    if let Some(accept) = accept {
        builder = builder.header("accept", accept);
    }
    let response = app
        .clone()
        .oneshot(builder.body(Body::empty()).unwrap())
        .await
        .unwrap();
    let (parts, body) = response.into_parts();
    let bytes = body.collect().await.unwrap().to_bytes();
    (Response::from_parts(parts, ()), String::from_utf8_lossy(&bytes).into_owned())
}
RS

cat > "$d/tests/metrics.rs" <<'RS'
#![cfg(feature = "metrics")]
mod common;
use axum::http::{StatusCode, header};
use common::send;
use std::collections::BTreeSet;

fn distinct_http_route_values(body: &str) -> BTreeSet<String> {
    let mut found = BTreeSet::new();
    for piece in body.split("http_route=\"").skip(1) {
        if let Some(end) = piece.find('"') {
            found.insert(piece[..end].to_string());
        }
    }
    found
}

#[tokio::test(flavor = "multi_thread")]
async fn red_metrics_acceptance() {
    let app = probe_web::web::build_router(true);

    assert_eq!(send(&app, "/v1/projects/7", None).await.0.status(), StatusCode::OK);
    assert_eq!(
        send(&app, "/v1/boom", None).await.0.status(),
        StatusCode::INTERNAL_SERVER_ERROR
    );
    assert_eq!(
        send(&app, "/nope/deep/path", None).await.0.status(),
        StatusCode::NOT_FOUND
    );
    for i in 0..50 {
        let _ = send(&app, &format!("/v1/projects/{i}"), None).await;
    }

    assert_eq!(send(&app, "/metrics", None).await.0.status(), StatusCode::OK);
    let (response, body) = send(&app, "/metrics", None).await;
    assert_eq!(response.status(), StatusCode::OK);

    assert!(
        body.contains(
            "http_server_request_duration_seconds_count{http_request_method=\"GET\",http_route=\"/v1/projects/{id}\",http_response_status_code=\"200\"} 51"
        ),
        "missing templated _count series; body was:\n{body}"
    );
    assert!(body.contains("http_route=\"/v1/boom\",http_response_status_code=\"500\""));
    assert!(body.contains("http_server_request_duration_seconds_bucket"));
    assert!(body.contains("http_server_request_duration_seconds_sum"));
    assert!(body.contains("http_server_unmatched_requests_total 1"));
    assert!(!body.contains("http_route=\"/metrics\""));
    let routes = distinct_http_route_values(&body);
    assert_eq!(
        routes,
        BTreeSet::from(["/v1/boom".to_string(), "/v1/projects/{id}".to_string()]),
        "unexpected http_route label set"
    );

    println!("PROBE distinct http_route label values = {routes:?}");
    println!("SCRAPE-BEGIN");
    for line in body.lines() {
        println!("SCRAPE {line}");
    }
    println!("SCRAPE-END");
}

#[tokio::test(flavor = "multi_thread")]
async fn scrape_http_behaviour() {
    let app = probe_web::web::build_router(true);
    let header_of = |response: &axum::http::Response<()>, name| {
        response
            .headers()
            .get(name)
            .map(|v| v.to_str().unwrap().to_string())
            .unwrap_or_else(|| "<absent>".to_string())
    };

    for accept in [None, Some("application/json"), Some("text/plain;version=0.0.4;q=0.5,*/*;q=0.1")] {
        let (response, _) = send(&app, "/metrics", accept).await;
        let cache = header_of(&response, header::CACHE_CONTROL);
        let content = header_of(&response, header::CONTENT_TYPE);
        println!(
            "PROBE GET /metrics accept={} -> {} cache-control=[{cache}] content-type=[{content}]",
            accept.unwrap_or("<none>"),
            response.status().as_u16()
        );
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(cache, "private, no-cache");
        assert_eq!(content, "text/plain; version=0.0.4; charset=utf-8");
    }
    for uri in ["/metrics?stream=1", "/metrics?stream", "/metrics?a=1&stream=", "/metrics?stream=false"] {
        let (response, _) = send(&app, uri, None).await;
        let cache = header_of(&response, header::CACHE_CONTROL);
        println!("PROBE GET {uri} -> {} cache-control=[{cache}]", response.status().as_u16());
        assert_eq!(response.status(), StatusCode::BAD_REQUEST);
        assert_eq!(cache, "private, no-cache");
    }
    for uri in ["/metrics?streaming=1", "/metrics?a=1"] {
        let (response, _) = send(&app, uri, None).await;
        println!("PROBE GET {uri} -> {}", response.status().as_u16());
        assert_eq!(response.status(), StatusCode::OK);
    }
}
RS

cat > "$d/tests/metrics_disabled.rs" <<'RS'
#![cfg(feature = "metrics")]
// A separate test target is a separate process, so the process-global recorder
// state observed here belongs to the metrics_enabled = false path alone.
mod common;
use axum::http::StatusCode;
use common::send;

#[tokio::test(flavor = "multi_thread")]
async fn metrics_enabled_false_skips_instrumentation() {
    let app = probe_web::web::build_router(false);
    let metrics = send(&app, "/metrics", None).await.0.status();
    let business = send(&app, "/v1/projects/7", None).await.0.status();
    let unmatched = send(&app, "/nope", None).await.0.status();
    println!("PROBE metrics_enabled=false: GET /metrics -> {}", metrics.as_u16());
    println!("PROBE metrics_enabled=false: GET /v1/projects/7 -> {}", business.as_u16());
    println!("PROBE metrics_enabled=false: GET /nope -> {}", unmatched.as_u16());
    assert_eq!(metrics, StatusCode::NOT_FOUND);
    assert_eq!(business, StatusCode::OK);
    assert_eq!(unmatched, StatusCode::NOT_FOUND);
    let installed = metrics_exporter_prometheus::PrometheusBuilder::new().install_recorder();
    println!(
        "PROBE metrics_enabled=false: a fresh install_recorder() afterwards -> {}",
        if installed.is_ok() { "Ok (no global recorder had been installed)" } else { "Err" }
    );
    assert!(installed.is_ok());
}
RS

cat > "$d/tests/web_only.rs" <<'RS'
#![cfg(all(feature = "web", not(feature = "metrics")))]
mod common;
use axum::http::StatusCode;
use common::send;

#[tokio::test(flavor = "multi_thread")]
async fn features_web_alone_serves_no_metrics() {
    let app = probe_web::web::build_router(true);
    let metrics = send(&app, "/metrics", None).await.0.status();
    println!("PROBE --features web alone, metrics_enabled=true: GET /metrics -> {}", metrics.as_u16());
    assert_eq!(metrics, StatusCode::NOT_FOUND);
}
RS

tgt="$d/target"

echo "== E1 : R69 revision 9's feature spelling compiles =="
resolve "$d" "$locks_r1" "baseB"
if ( cd "$d" && cargo check --locked --target-dir "$tgt" --features metrics --all-targets ) > "$scratch/e1.log" 2>&1; then
  pass "E1 cargo check --features metrics compiled: metrics = [\"web\", \"dep:metrics\", ...] is legal beside an optional dependency named metrics"
else
  fail "E1 cargo check --features metrics failed"
  drop_noise < "$scratch/e1.log" | tail -40 | sed 's/^/    /'
fi
if ( cd "$d" && cargo check --locked --target-dir "$tgt" --features web --all-targets ) > "$scratch/e1-web.log" 2>&1; then
  pass "E1 cargo check --features web (metrics off) compiled"
else
  fail "E1 cargo check --features web failed"
  drop_noise < "$scratch/e1-web.log" | tail -40 | sed 's/^/    /'
fi
if ( cd "$d" && cargo check --locked --target-dir "$tgt" ) > "$scratch/e1-none.log" 2>&1; then
  pass "E1 cargo check with no feature compiled (the library without the web tree)"
else
  fail "E1 cargo check with no feature failed"
fi
( cd "$d" && cargo tree -e normal --locked --features metrics --prefix none 2> /dev/null ) > "$scratch/e1-tree.txt"
assert_contains "$scratch/e1-tree.txt" "metrics v$METRICS_V" "E1 the optional dependency metrics $METRICS_V resolved"
assert_contains "$scratch/e1-tree.txt" "metrics-exporter-prometheus v$EXPORTER_V" "E1 the exporter $EXPORTER_V resolved"
echo

echo "== E3/E7 : dependency graph and stripped binary, --features web versus --features metrics =="
count_tree "$d" --locked --features metrics > "$scratch/treeB-on.txt"
count_tree "$d" --locked --features web > "$scratch/treeB-off.txt"
b_on="$(wc -l < "$scratch/treeB-on.txt" | tr -d ' ')"
b_off="$(wc -l < "$scratch/treeB-off.txt" | tr -d ' ')"
printf 'crates, --features web     : %s\n' "$b_off"
printf 'crates, --features metrics : %s\n' "$b_on"
printf 'added by metrics           : %s\n' "$((b_on - b_off))"
echo "-- crates the metrics feature adds --"
comm -13 "$scratch/treeB-off.txt" "$scratch/treeB-on.txt" | sed 's/^/    /'
assert_eq "$b_off" "51" "E3 crate count with --features web"
assert_eq "$b_on" "79" "E3 crate count with --features metrics"
assert_absent "$scratch/treeB-on.txt" "tower-http " "E3 tower-http does NOT join the runtime graph with metrics on"
assert_contains "$scratch/treeB-off.txt" "tower " "E3 tower is already a runtime crate of the axum base (not added by metrics)"
assert_absent "$scratch/treeB-off.txt" "metrics-exporter-prometheus " "E7 the exporter is absent with --features web alone"

size_off=""
size_on=""
if ( cd "$d" && cargo build --locked --release --target-dir "$tgt" --features web --bin probe-serve ) > "$scratch/build-off.log" 2>&1; then
  size_off="$(binary_size "$tgt/release/probe-serve")"
  if [ -n "$size_off" ]; then
    pass "E7 release build with --features web succeeded and the binary is at the pinned --target-dir"
  else
    fail "E7 release build succeeded but no binary at $tgt/release/probe-serve"
  fi
else
  fail "E7 release build with --features web failed"
  drop_noise < "$scratch/build-off.log" | tail -30 | sed 's/^/    /'
fi
if ( cd "$d" && cargo build --locked --release --target-dir "$tgt" --features metrics --bin probe-serve ) > "$scratch/build-on.log" 2>&1; then
  size_on="$(binary_size "$tgt/release/probe-serve")"
  if [ -n "$size_on" ]; then
    pass "E3 release build with --features metrics succeeded and the binary is at the pinned --target-dir"
  else
    fail "E3 release build succeeded but no binary at $tgt/release/probe-serve"
  fi
else
  fail "E3 release build with --features metrics failed"
  drop_noise < "$scratch/build-on.log" | tail -30 | sed 's/^/    /'
fi
if [ -n "$size_off" ] && [ -n "$size_on" ]; then
  delta=$((size_on - size_off))
  printf 'volatile: stripped release binary, --features web     : %s B (%s)\n' "$size_off" "$(rustc --version)"
  printf 'volatile: stripped release binary, --features metrics : %s B (%s)\n' "$size_on" "$(rustc --version)"
  printf 'volatile: delta : %s B, %s%% (revision 1 on rustc 1.98.0: +%s B)\n' \
    "$delta" "$(awk -v a="$size_off" -v b="$delta" 'BEGIN { printf "%.1f", 100 * b / a }')" "$DELTA_REF"
  if [ "$delta" -ge "$DELTA_MIN" ] && [ "$delta" -le "$DELTA_MAX" ]; then
    pass "E3 the metrics delta is within +/-10% of revision 1's +$DELTA_REF B (tolerance $DELTA_MIN..$DELTA_MAX B)"
  else
    fail "E3 the metrics delta $delta B is outside the stated tolerance $DELTA_MIN..$DELTA_MAX B"
  fi
else
  fail "E3 binary-size delta could not be computed (a size above was unreadable)"
fi
echo

echo "== E6 : the in-process acceptance and HTTP-behaviour tests (--features metrics) =="
if ( cd "$d" && cargo test --locked --target-dir "$tgt" --features metrics --test metrics -- --nocapture --test-threads=1 ) > "$scratch/e6.log" 2>&1; then
  pass "E6 cargo test --test metrics passed"
else
  fail "E6 cargo test --test metrics failed"
  drop_noise < "$scratch/e6.log" | tail -60 | sed 's/^/    /'
fi
{ "$GREP" -oE '(PROBE .*|test result: .*)$' "$scratch/e6.log" || true; } \
  | sed 's/finished in [0-9.]*s/finished in <elapsed>/' \
  | sed 's/^/    /'
echo "-- canonical scrape (sorted; bucket occupancy and _sum redacted; scrape-sample-r3.txt is the verbatim capture) --"
{ "$GREP" '^SCRAPE ' "$scratch/e6.log" || true; } \
  | sed 's/^SCRAPE //' \
  | sed 's/^\(http_server_request_duration_seconds_bucket{.*}\) [0-9][0-9]*$/\1 <occupancy>/' \
  | sed 's/^\(http_server_request_duration_seconds_sum{.*}\) [0-9.e-]*$/\1 <duration>/' \
  | sort \
  | sed 's/^/    /'
# With --nocapture, cargo prints a test's own output between "test <name> ..." and
# its "ok", so the pass evidence is the per-name start line plus the result line.
assert_contains "$scratch/e6.log" 'test red_metrics_acceptance ... ' "E6 red_metrics_acceptance ran"
assert_contains "$scratch/e6.log" 'test scrape_http_behaviour ... ' "E6 scrape_http_behaviour ran"
assert_contains "$scratch/e6.log" 'test result: ok. 2 passed; 0 failed' "E6 both tests passed and none failed"
assert_contains "$scratch/e6.log" 'PROBE distinct http_route label values = {"/v1/boom", "/v1/projects/{id}"}' \
  "E6 51 requests over 50 distinct ids produced exactly two route label values"
assert_contains "$scratch/e6.log" 'http_server_request_duration_seconds_count{http_request_method="GET",http_route="/v1/projects/{id}",http_response_status_code="200"} 51' \
  "E6 _count of the templated route is 51"
assert_contains "$scratch/e6.log" 'SCRAPE http_server_unmatched_requests_total 1' "E6 the unmatched counter reads 1"
echo "-- F4 : the /metrics HTTP behaviour revision 2 claimed and did not execute --"
assert_contains "$scratch/e6.log" 'PROBE GET /metrics accept=<none> -> 200 cache-control=[private, no-cache] content-type=[text/plain; version=0.0.4; charset=utf-8]' \
  "R7.1/R7.3 Cache-Control: private, no-cache and the exposition Content-Type on a 200 with no Accept"
assert_contains "$scratch/e6.log" 'PROBE GET /metrics accept=application/json -> 200 cache-control=[private, no-cache] content-type=[text/plain; version=0.0.4; charset=utf-8]' \
  "OV-07(a) Accept: application/json still gets 200 and the exposition format, never 406"
for uri in '/metrics?stream=1' '/metrics?stream' '/metrics?a=1&stream=' '/metrics?stream=false'; do
  assert_contains "$scratch/e6.log" "PROBE GET $uri -> 400 cache-control=[private, no-cache]" \
    "R13.3 GET $uri answers 400, still carrying Cache-Control"
done
assert_contains "$scratch/e6.log" 'PROBE GET /metrics?streaming=1 -> 200' "R13.3 the guard matches the parameter name exactly (streaming=1 is 200)"
echo

echo "== F1 : metrics_enabled = false (R77's RSLBP_WEB_METRICS_ENABLED, default true) =="
if ( cd "$d" && cargo test --locked --target-dir "$tgt" --features metrics --test metrics_disabled -- --nocapture --test-threads=1 ) > "$scratch/f1.log" 2>&1; then
  pass "F1 cargo test --test metrics_disabled passed"
else
  fail "F1 cargo test --test metrics_disabled failed"
  drop_noise < "$scratch/f1.log" | tail -40 | sed 's/^/    /'
fi
{ "$GREP" -oE 'PROBE .*$' "$scratch/f1.log" || true; } | sed 's/^/    /'
assert_contains "$scratch/f1.log" 'PROBE metrics_enabled=false: GET /metrics -> 404' "F1 with the setting false, /metrics is not registered"
assert_contains "$scratch/f1.log" 'PROBE metrics_enabled=false: GET /v1/projects/7 -> 200' "F1 with the setting false, the business routes still serve"
assert_contains "$scratch/f1.log" 'PROBE metrics_enabled=false: a fresh install_recorder() afterwards -> Ok' "F1 with the setting false, no global recorder was installed"
echo

echo "== F3 : --features web alone serves no /metrics (the fact behind BASELINE-REVIEW: F326) =="
if ( cd "$d" && cargo test --locked --target-dir "$tgt" --features web --test web_only -- --nocapture --test-threads=1 ) > "$scratch/f3.log" 2>&1; then
  pass "F3 cargo test --features web --test web_only passed"
else
  fail "F3 cargo test --features web --test web_only failed"
  drop_noise < "$scratch/f3.log" | tail -40 | sed 's/^/    /'
fi
{ "$GREP" -oE 'PROBE .*$' "$scratch/f3.log" || true; } | sed 's/^/    /'
assert_contains "$scratch/f3.log" 'PROBE --features web alone, metrics_enabled=true: GET /metrics -> 404' \
  "F3 under R69's registered value, --features web without metrics answers 404 at /metrics"
echo

echo "== E8 : promtool conformance parse of the exposition text =="
sed -n '/^SCRAPE-BEGIN$/,/^SCRAPE-END$/p' "$scratch/e6.log" \
  | sed '1d;$d' \
  | sed 's/^SCRAPE //; s/^SCRAPE$//' > "$here/scrape-sample-r3.txt"
sample_lines="$(wc -l < "$here/scrape-sample-r3.txt" | tr -d ' ')"
printf 'scrape captured to evidence/scrape-sample-r3.txt : %s lines\n' "$sample_lines"
if [ "$sample_lines" -ge 20 ]; then
  pass "E8 captured a full scrape from the acceptance test ($sample_lines lines)"
else
  fail "E8 the captured scrape is implausibly short ($sample_lines lines)"
fi

promtool_bin="${PROMTOOL:-$(command -v promtool || true)}"
if [ -z "$promtool_bin" ]; then
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  case "$(uname -m)" in
    arm64 | aarch64) arch=arm64 ;;
    x86_64 | amd64) arch=amd64 ;;
    *) arch="$(uname -m)" ;;
  esac
  tarname="prometheus-$PROM_V.$os-$arch.tar.gz"
  cache="${TMPDIR:-/tmp}/r79-promtool-$PROM_V"
  mkdir -p "$cache"
  base="https://github.com/prometheus/prometheus/releases/download/v$PROM_V"
  echo "promtool: none on PATH or in \$PROMTOOL; fetching the pinned release $tarname"
  if { [ -f "$cache/$tarname" ] || curl -sSfL -A "$UA" -o "$cache/$tarname" "$base/$tarname"; } \
     && curl -sSfL -A "$UA" -o "$cache/sha256sums.txt" "$base/sha256sums.txt"; then
    got="$(shasum -a 256 "$cache/$tarname" | awk '{print $1}')"
    want="$(awk -v f="$tarname" '$2 == f { print $1 }' "$cache/sha256sums.txt")"
    printf 'promtool tarball sha256 %s\n' "$got"
    if [ -n "$want" ] && [ "$got" = "$want" ]; then
      pass "E8 the Prometheus $PROM_V tarball matches the release's own sha256sums.txt"
      verified=yes
      if [ "$os-$arch" = "darwin-arm64" ]; then
        assert_eq "$got" "$PROM_SHA_DARWIN_ARM64" "E8 the darwin-arm64 tarball matches the literal pin"
      fi
    else
      fail "E8 the Prometheus tarball does not match sha256sums.txt (got $got, listed ${want:-<none>})"
      verified=no
    fi
    if [ "$verified" = yes ]; then
      tar -xzf "$cache/$tarname" -C "$cache" "prometheus-$PROM_V.$os-$arch/promtool"
      promtool_bin="$cache/prometheus-$PROM_V.$os-$arch/promtool"
    fi
  else
    skip "E8 promtool fetch (the release download failed; set PROMTOOL=<path> to run the parse)"
    fetch_skipped=yes
  fi
fi
if [ -n "$promtool_bin" ] && [ -x "$promtool_bin" ]; then
  "$promtool_bin" --version 2>&1 | head -1 | sed 's/^/    /'
  if "$promtool_bin" check metrics < "$here/scrape-sample-r3.txt" > "$scratch/promtool.log" 2>&1; then
    pass "E8 promtool check metrics accepted the exposition text"
  else
    fail "E8 promtool check metrics rejected the exposition text"
  fi
  sed 's/^/    /' "$scratch/promtool.log"
  if "$GREP" -qiE "error|invalid|parse" "$scratch/promtool.log"; then
    fail "E8 promtool printed an error/invalid/parse line"
  else
    pass "E8 promtool printed no error, invalid or parse complaint"
  fi
elif [ "${fetch_skipped:-no}" = no ]; then
  skip "E8 promtool check metrics (no verified promtool binary is available)"
fi
echo

echo "== E4 : MSRV-aware resolution at rust-version = $MSRV, on its own snapshotted lock =="
e4="$scratch/baseB-msrv"
mkdir -p "$e4"
cp "$d/Cargo.toml" "$e4/Cargo.toml"
cp -R "$d/src" "$e4/src"
cp -R "$d/tests" "$e4/tests"
resolve "$e4" "$locks" "baseB-msrv"
# The resolver's own message is printed only when a lock is generated, and the
# count it prints tracks the live registry, so it is taken from a throwaway copy
# and marked volatile. The assertion is that the MSRV-aware resolver ran at all.
live="$scratch/baseB-msrv-live"
mkdir -p "$live"
cp "$d/Cargo.toml" "$live/Cargo.toml"
cp -R "$d/src" "$live/src"
( cd "$live" && cargo generate-lockfile ) > "$scratch/e4-live.log" 2>&1 || true
locking_line="$({ "$GREP" -E 'Locking [0-9]+ packages' "$scratch/e4-live.log" || true; } | sed 's/^[[:space:]]*//' | head -1)"
printf 'volatile: live resolution today: %s\n' "${locking_line:-<no Locking line>}"
if printf '%s' "$locking_line" | "$GREP" -qE "to latest Rust $MSRV compatible versions"; then
  pass "E4 cargo's MSRV-aware resolver ran at Rust $MSRV"
else
  fail "E4 cargo did not report MSRV-aware resolution at Rust $MSRV"
fi
lock_packages="$("$GREP" -c '^\[\[package\]\]$' "$e4/Cargo.lock" | tr -d ' ')"
printf 'packages in locks-r3/baseB-msrv.lock : %s\n' "$lock_packages"

count_tree "$e4" --locked --features metrics > "$scratch/treeE4.txt"
printf 'crates in the E4 runtime graph (cargo tree -e normal --features metrics, its own lock) : %s\n' \
  "$(wc -l < "$scratch/treeE4.txt" | tr -d ' ')"
( cd "$e4" && cargo metadata --locked --format-version 1 --features metrics \
    --filter-platform "$(rustc -vV | sed -n 's/^host: //p')" ) \
  > "$scratch/metadata.json" 2> /dev/null || true
if [ -s "$scratch/metadata.json" ]; then
  if python3 - "$scratch/metadata.json" "$scratch/treeE4.txt" <<'PY' > "$scratch/msrv.txt"; then
import json, sys
meta = json.load(open(sys.argv[1]))
have = {(p["name"], p["version"]): p for p in meta["packages"]}
wanted = []
with open(sys.argv[2]) as handle:
    for line in handle:
        parts = line.split()
        if len(parts) >= 2 and not parts[0].startswith("probe-"):
            wanted.append((parts[0], parts[1].lstrip("v")))
missing = [w for w in wanted if w not in have]
for name, version in missing:
    print(f"MISSING {name} {version} is in the cargo tree graph but not in cargo metadata")
rows, undeclared = [], []
for key in wanted:
    pkg = have.get(key)
    if pkg is None:
        continue
    rv = pkg.get("rust_version")
    if rv:
        rows.append((tuple(int(x) for x in rv.split(".")), rv, key[0], key[1]))
    else:
        undeclared.append(f"{key[0]} {key[1]}")
rows.sort(reverse=True)
for _, rv, name, version in rows[:6]:
    print(f"    {rv:10} {name} {version}")
print(f"HIGHEST {rows[0][1]} {rows[0][2]} {rows[0][3]}")
print(f"JOINED {len(wanted) - len(missing)} of {len(wanted)} graph crates found in cargo metadata at the same version")
print(f"UNDECLARED {len(undeclared)} packages in the graph declare no rust-version: {', '.join(sorted(undeclared))}")
sys.exit(1 if missing else 0)
PY
    pass "E4 every crate of the E4 graph was found in cargo metadata at its exact version (no silent drop)"
  else
    fail "E4 the join dropped crates (listed as MISSING below)"
  fi
  sed 's/^/    /' "$scratch/msrv.txt"
  highest="$({ "$GREP" '^HIGHEST ' "$scratch/msrv.txt" || true; } | awk '{print $2}')"
  hi_rest="${highest#*.}"
  hi_minor="${hi_rest%%.*}"
  if [ "${highest%%.*}" = "1" ] && [ "$hi_minor" -le "${MSRV#*.}" ]; then
    pass "E4 highest declared rust-version in the graph ($highest) is inside the $MSRV floor"
  else
    fail "E4 highest declared rust-version in the graph ($highest) exceeds the $MSRV floor"
  fi
else
  fail "E4 cargo metadata produced no output"
fi
echo

echo "== E5 : cargo audit over locks-r3/baseB-msrv.lock =="
if command -v cargo-audit > /dev/null 2>&1; then
  printf 'volatile: %s\n' "$(cargo audit --version)"
  if ( cd "$e4" && cargo audit --file Cargo.lock ) > "$scratch/audit.log" 2>&1; then
    pass "E5 cargo audit exited 0"
  else
    fail "E5 cargo audit reported findings"
  fi
  # The advisory database is live and grows; its size and path are volatile.
  drop_noise < "$scratch/audit.log" \
    | sed -E 's/Loaded ([0-9]+) security advisories \(from .*\)/Loaded \1 security advisories (from <advisory-db>)/' \
    | sed 's/^/volatile: audit | /'
  assert_contains "$scratch/audit.log" "Scanning Cargo.lock for vulnerabilities" "E5 audit scanned the lockfile"
  if "$GREP" -qE "^error:|[0-9]+ vulnerabilit(y|ies) found" "$scratch/audit.log"; then
    fail "E5 the audit log reports vulnerabilities"
  else
    pass "E5 the audit log reports no vulnerabilities"
  fi
  assert_absent "$scratch/audit.log" "RUSTSEC-2021-0113" "E5 RUSTSEC-2021-0113 (metrics-util) does not apply to the resolved tree"
  "$GREP" -E "^metrics-util " "$scratch/treeE4.txt" | sed 's/^/    resolved: /' || true
else
  skip "E5 cargo audit (cargo-audit is not installed on this machine)"
fi
echo

echo "== runner-up footprint : axum-prometheus $AXUM_PROM_V on the same axum base (revision-1 lock) =="
c="$scratch/baseC"
mkdir -p "$c/src"
cat > "$c/Cargo.toml" <<EOF
[package]
name = "probe-runner-up"
version = "0.0.0"
edition = "2024"
rust-version = "$MSRV"
publish = false

[dependencies]
axum = { version = "$AXUM_V" }
tokio = { version = "$TOKIO_V", features = ["rt-multi-thread", "net", "signal", "macros", "time", "sync"] }
axum-prometheus = "$AXUM_PROM_V"
EOF
echo 'pub fn probe() {}' > "$c/src/lib.rs"
resolve "$c" "$locks_r1" "baseC"
count_tree "$c" --locked > "$scratch/treeC.txt"
c_n="$(wc -l < "$scratch/treeC.txt" | tr -d ' ')"
printf 'crates, axum base + axum-prometheus : %s\n' "$c_n"
assert_eq "$c_n" "82" "runner-up crate count"
assert_contains "$scratch/treeC.txt" "tower-http " "runner-up adds tower-http to the runtime graph"
echo

echo "== summary =="
printf 'PASS=%s FAIL=%s SKIP=%s TOTAL=%s\n' \
  "$pass_count" "$fail_count" "$skip_count" "$((pass_count + fail_count + skip_count))"
if [ "$fail_count" -ne 0 ]; then
  exit 1
fi
exit 0
