#!/usr/bin/env bash
# R72 api-pagination — the empirical check. It builds the recommended contract
# on the published R69 stack (axum 0.8.9) plus base64 0.23.1 and nothing else,
# then asserts the behaviour the decision claims: the documented default and
# maximum window, the rejection statuses, the cursor round trip, the empty
# window, the untouched domain item, the absent pagination headers, one
# extractor over two collection routes, the stability keyset pagination buys
# over offset pagination, and the `stream` rejection guard (standard R13.3).
#
# The crate is written into a scratch directory under $TMPDIR and removed
# afterwards: no Rust source is added to this repository, which is still a
# research tree.
#
# Usage:  bash r72-probe.sh
# Exit:   0 when the probe builds and every test passes on both toolchains.
# The build runs --offline, so the crates must be in the local cargo cache.
# shellcheck disable=SC2016

set -euo pipefail

FLOOR=1.96.0
PASS=0
FAIL=0
SKIP=0

pass() { printf 'PASS %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL=$((FAIL + 1)); }
skip() { printf 'SKIP %s\n' "$1"; SKIP=$((SKIP + 1)); }

printf '## environment\n'
printf 'host rustc:  %s\n' "$(rustc -V)"
printf 'host cargo:  %s\n' "$(cargo -V)"
if rustup toolchain list | grep -q "^$FLOOR"; then
  printf 'floor rustc: %s\n' "$(rustup run "$FLOOR" rustc -V)"
else
  printf 'floor rustc: not installed\n'
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/r72probe.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src" "$WORK/tests"

cat > "$WORK/Cargo.toml" <<'TOML_EOF'
[package]
name = "r72probe"
version = "0.0.0"
edition = "2024"
rust-version = "1.96"
publish = false

[dependencies]
axum = "0.8.9"
base64 = { version = "0.23.1", default-features = false, features = ["std"] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
tokio = { version = "1.53.1", features = ["rt-multi-thread", "macros"] }

[dev-dependencies]
tower = { version = "0.5.3", features = ["util"] }
TOML_EOF

cat > "$WORK/src/lib.rs" <<'RUST_EOF'
//! R72 probe — the recommended cursor/limit pagination contract, built on the
//! published R69 stack (axum 0.8.9) plus base64 0.23.1, with nothing else.
//!
//! Two layers, exactly as the decision splits them:
//!   * domain layer  — `Limit`, `PageRequest`, `Page<T>`, `seek_page`
//!   * web layer     — `PaginationLimits` in state, one `FromRequestParts`
//!                     extractor, `ListResponse<T>`, the base64url codec

use axum::extract::{FromRef, FromRequestParts, Path};
use axum::http::StatusCode;
use axum::http::request::Parts;
use axum::routing::get;
use axum::{Json, Router};
use base64::Engine as _;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use serde::{Deserialize, Serialize};
use std::sync::{Arc, Mutex};

// ---------------------------------------------------------------- domain ---

/// The template's own domain type. The probe mirrors py's `core.models.Project`
/// (`id: str`, `name: str`, `workspace: str | None`) so the serialized item can
/// be compared byte for byte against the unpaginated rendering.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Project {
    pub id: String,
    pub name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub workspace: Option<String>,
}

/// A page size that cannot be out of range: the only constructor enforces the
/// documented window, so no handler can be handed an unbounded limit.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Limit(u16);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LimitOutOfRange {
    pub requested: u64,
    pub max: u16,
}

impl Limit {
    pub fn new(requested: u64, max: u16) -> Result<Self, LimitOutOfRange> {
        if requested >= 1 && requested <= u64::from(max) {
            Ok(Limit(requested as u16))
        } else {
            Err(LimitOutOfRange { requested, max })
        }
    }
    pub fn get(self) -> usize {
        usize::from(self.0)
    }
}

/// A validated request for one window of a collection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PageRequest {
    pub after: Option<String>,
    pub limit: Limit,
}

/// One window of a collection. `T` is the caller's own type, untouched.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Page<T> {
    pub items: Vec<T>,
    pub next: Option<String>,
}

/// Keyset ("seek") window over rows in their documented total order: ascending
/// `id`, which is the immutable tiebreak key. The window is defined by the key
/// of the last row of the previous page, never by a row offset.
///
/// # Precondition
///
/// `rows` MUST already be sorted ascending by `id`. The binary search that
/// finds the window is only correct over the documented order, which is why
/// the standard makes that order a soundness requirement for cursors (R6.6)
/// rather than a presentation choice. `ordered` below establishes it, and the
/// handlers call it; `debug_assert` catches a caller that forgets.
pub fn seek_page(rows: &[Project], req: &PageRequest) -> Page<Project> {
    debug_assert!(
        rows.windows(2).all(|w| w[0].id <= w[1].id),
        "seek_page requires rows in the documented total order (ascending id)"
    );
    let start = match req.after.as_deref() {
        None => 0,
        Some(key) => rows.partition_point(|p| p.id.as_str() <= key),
    };
    let window: Vec<Project> = rows.iter().skip(start).take(req.limit.get()).cloned().collect();
    let more = start + window.len() < rows.len();
    let next = if more {
        window.last().map(|p| p.id.clone())
    } else {
        None
    };
    Page { items: window, next }
}

/// The documented total order: ascending `id`, ties impossible because `id` is
/// unique. Every collection route applies it before taking a window.
pub fn ordered(rows: &[Project]) -> Vec<Project> {
    let mut sorted = rows.to_vec();
    sorted.sort_by(|a, b| a.id.cmp(&b.id));
    sorted
}

/// Offset window, present only so the probe can measure what the standard's
/// R6.3 rationale asserts. It is not part of the recommendation.
pub fn offset_page(rows: &[Project], page: usize, size: usize) -> Vec<Project> {
    rows.iter().skip((page - 1) * size).take(size).cloned().collect()
}

// ------------------------------------------------------------------- web ---

/// The documented default and maximum page size. Declared once, in application
/// state — this is the Rust realization of py's one app-wide `add_pagination`
/// call: one value, read by one extractor, used by every collection route.
#[derive(Debug, Clone, Copy)]
pub struct PaginationLimits {
    pub default: u16,
    pub max: u16,
}

impl Default for PaginationLimits {
    fn default() -> Self {
        // py `fastapi_pagination/default.py`: `size: int = Query(50, ge=1, le=100)`
        PaginationLimits { default: 50, max: 100 }
    }
}

#[derive(Clone)]
pub struct AppState {
    pub rows: Arc<Mutex<Vec<Project>>>,
    pub limits: PaginationLimits,
}

impl FromRef<AppState> for PaginationLimits {
    fn from_ref(state: &AppState) -> Self {
        state.limits
    }
}

/// The wire shape. Only reserved names (§1.10): `cursor` and `limit`, plus
/// `stream`, read only so that it can be refused (R13.3).
#[derive(Debug, Deserialize)]
struct PageQuery {
    cursor: Option<String>,
    limit: Option<u64>,
    stream: Option<String>,
}

/// The response envelope: a top-level object carrying `items` plus the
/// continuation state, and nothing else.
#[derive(Debug, Serialize)]
pub struct ListResponse<T> {
    pub items: Vec<T>,
    pub next_cursor: Option<String>,
}

pub fn encode_cursor(key: &str) -> String {
    URL_SAFE_NO_PAD.encode(key.as_bytes())
}

pub fn decode_cursor(raw: &str) -> Result<String, ()> {
    let bytes = URL_SAFE_NO_PAD.decode(raw).map_err(|_| ())?;
    String::from_utf8(bytes).map_err(|_| ())
}

/// The one extractor every collection route takes. It reads the limits from
/// state, so the policy is declared once and cannot drift per route.
#[derive(Debug)]
pub struct Pagination(pub PageRequest);

impl<S> FromRequestParts<S> for Pagination
where
    S: Send + Sync,
    PaginationLimits: FromRef<S>,
{
    // The probe returns a bare status because the problem body is R70's.
    type Rejection = StatusCode;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Self, Self::Rejection> {
        let limits = PaginationLimits::from_ref(state);
        let query = parts.uri.query().unwrap_or("");
        // A query string that does not parse as the declared shape (`limit=abc`)
        // is malformed syntax: 400 (standard R5.3).
        let raw: PageQuery = serde_urlencoded_compat(query).ok_or(StatusCode::BAD_REQUEST)?;
        // This route does not stream, so `stream` with any value is refused with
        // 400 rather than silently answered with a non-streamed body (R13.3).
        if raw.stream.is_some() {
            return Err(StatusCode::BAD_REQUEST);
        }

        let limit = match raw.limit {
            None => Limit::new(u64::from(limits.default), limits.max).expect("default within max"),
            // Well formed but outside the documented window: 422 (R5.3).
            Some(n) => Limit::new(n, limits.max).map_err(|_| StatusCode::UNPROCESSABLE_ENTITY)?,
        };
        let after = match raw.cursor.as_deref() {
            None => None,
            // An undecodable cursor is malformed syntax: 400 (R5.3).
            Some(c) => Some(decode_cursor(c).map_err(|()| StatusCode::BAD_REQUEST)?),
        };
        Ok(Pagination(PageRequest { after, limit }))
    }
}

/// axum's own `Query` extractor uses `serde_urlencoded`; the probe avoids
/// adding that crate by name and parses the same grammar through `serde_json`
/// only for the two scalar fields it declares.
fn serde_urlencoded_compat(query: &str) -> Option<PageQuery> {
    let mut cursor = None;
    let mut limit = None;
    let mut stream = None;
    for pair in query.split('&').filter(|s| !s.is_empty()) {
        let (k, v) = pair.split_once('=')?;
        match k {
            "cursor" => cursor = Some(v.to_owned()),
            "limit" => limit = Some(v.parse::<u64>().ok()?),
            "stream" => stream = Some(v.to_owned()),
            _ => {}
        }
    }
    Some(PageQuery { cursor, limit, stream })
}

async fn list_projects(
    axum::extract::State(state): axum::extract::State<AppState>,
    Pagination(req): Pagination,
) -> Json<ListResponse<Project>> {
    let rows = ordered(&state.rows.lock().expect("probe lock"));
    let page = seek_page(&rows, &req);
    Json(ListResponse {
        items: page.items,
        next_cursor: page.next.as_deref().map(encode_cursor),
    })
}

/// A second collection route, present only to show the same extractor and the
/// same envelope serve every collection with no per-route configuration.
async fn list_workspace_projects(
    axum::extract::State(state): axum::extract::State<AppState>,
    Path(workspace): Path<String>,
    Pagination(req): Pagination,
) -> Json<ListResponse<Project>> {
    let rows = state.rows.lock().expect("probe lock");
    let filtered: Vec<Project> = ordered(&rows)
        .into_iter()
        .filter(|p| p.workspace.as_deref() == Some(workspace.as_str()))
        .collect();
    let page = seek_page(&filtered, &req);
    Json(ListResponse {
        items: page.items,
        next_cursor: page.next.as_deref().map(encode_cursor),
    })
}

pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/v1/projects", get(list_projects))
        .route("/v1/workspaces/{workspace}/projects", get(list_workspace_projects))
        .with_state(state)
}
RUST_EOF

cat > "$WORK/tests/contract.rs" <<'RUST_EOF'
//! R72 probe — the acceptance check. Every assertion names the rule or the
//! source precedent it proves.

use axum::body::Body;
use axum::http::{Request, StatusCode};
use r72probe::*;
use std::sync::{Arc, Mutex};
use tower::ServiceExt as _;

fn rows(n: usize) -> Vec<Project> {
    (0..n)
        .map(|i| Project {
            id: format!("prj_{i:04}"),
            name: format!("project {i}"),
            workspace: Some(if i % 2 == 0 { "alpha".into() } else { "beta".into() }),
        })
        .collect()
}

fn state(n: usize) -> AppState {
    AppState { rows: Arc::new(Mutex::new(rows(n))), limits: PaginationLimits::default() }
}

async fn call(state: AppState, uri: &str) -> (StatusCode, Vec<(String, String)>, String) {
    let response = build_router(state)
        .oneshot(Request::builder().uri(uri).body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = response.status();
    let headers = response
        .headers()
        .iter()
        .map(|(k, v)| (k.as_str().to_owned(), v.to_str().unwrap_or("<bin>").to_owned()))
        .collect();
    let bytes = axum::body::to_bytes(response.into_body(), 1 << 20).await.unwrap();
    (status, headers, String::from_utf8(bytes.to_vec()).unwrap())
}

/// P01 — the documented default `limit` is applied when the client sends none,
/// and it is the value declared once in state (py's `Query(50, …)`).
#[tokio::test]
async fn p01_default_limit_comes_from_state() {
    let (status, _, body) = call(state(120), "/v1/projects").await;
    assert_eq!(status, StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(v["items"].as_array().unwrap().len(), 50, "default limit is 50");
}

/// P02 — the published maximum is enforced (R11.1), and an over-maximum value
/// is rejected rather than clamped, as py's `le=100` rejects.
#[tokio::test]
async fn p02_over_maximum_limit_is_rejected_422() {
    let (status, _, _) = call(state(120), "/v1/projects?limit=101").await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    let (status, _, _) = call(state(120), "/v1/projects?limit=100").await;
    assert_eq!(status, StatusCode::OK, "the maximum itself is accepted");
}

/// P03 — `limit=0` is well formed and semantically invalid: 422 (R5.3).
#[tokio::test]
async fn p03_zero_limit_is_422() {
    let (status, _, _) = call(state(10), "/v1/projects?limit=0").await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
}

/// P04 — `limit=abc` is malformed syntax: 400, not 422 (R5.3).
#[tokio::test]
async fn p04_non_numeric_limit_is_400() {
    let (status, _, _) = call(state(10), "/v1/projects?limit=abc").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

/// P05 — an undecodable cursor is malformed syntax: 400 (R5.3).
#[tokio::test]
async fn p05_undecodable_cursor_is_400() {
    let (status, _, _) = call(state(10), "/v1/projects?cursor=!!!not-base64!!!").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

/// P06 — the cursor round-trips: following `next_cursor` yields the next
/// window, the two windows are disjoint, and together they cover the rows in
/// the documented order (R6.6).
#[tokio::test]
async fn p06_cursor_round_trips_and_windows_are_disjoint() {
    let st = state(7);
    let (_, _, first) = call(st.clone(), "/v1/projects?limit=3").await;
    let v1: serde_json::Value = serde_json::from_str(&first).unwrap();
    let cursor = v1["next_cursor"].as_str().expect("a next cursor").to_owned();
    let (_, _, second) = call(st.clone(), &format!("/v1/projects?limit=3&cursor={cursor}")).await;
    let v2: serde_json::Value = serde_json::from_str(&second).unwrap();

    let ids = |v: &serde_json::Value| -> Vec<String> {
        v["items"].as_array().unwrap().iter().map(|i| i["id"].as_str().unwrap().to_owned()).collect()
    };
    assert_eq!(ids(&v1), vec!["prj_0000", "prj_0001", "prj_0002"]);
    assert_eq!(ids(&v2), vec!["prj_0003", "prj_0004", "prj_0005"]);
    assert_eq!(cursor, encode_cursor("prj_0002"), "the cursor is the last key, base64url");
}

/// P07 — the final window reports no continuation, and a window past the end
/// is `200` with an empty array, never `404` (R6.2).
#[tokio::test]
async fn p07_exhausted_and_empty_windows() {
    let st = state(3);
    let (status, _, body) = call(st.clone(), "/v1/projects?limit=10").await;
    assert_eq!(status, StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert!(v["next_cursor"].is_null(), "no continuation on the last page");

    let past = encode_cursor("prj_9999");
    let (status, _, body) = call(st, &format!("/v1/projects?cursor={past}")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body, r#"{"items":[],"next_cursor":null}"#);
}

/// P08 — the items are the caller's own domain objects: the serialized item is
/// byte-identical to serializing the domain value directly (py's WEB-03
/// principle — only the wrapper is web-specific).
#[tokio::test]
async fn p08_items_are_the_plain_domain_type() {
    let (_, _, body) = call(state(2), "/v1/projects").await;
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    let direct = serde_json::to_value(&rows(2)).unwrap();
    assert_eq!(v["items"], direct, "the envelope adds nothing to the item");
    let decoded: Vec<Project> = serde_json::from_value(v["items"].clone()).unwrap();
    assert_eq!(decoded, rows(2));
}

/// P09 — pagination state lives only in the body: no `Link` header and no
/// `X-Total-Count` header is emitted (R6.4).
#[tokio::test]
async fn p09_no_pagination_headers() {
    let (_, headers, _) = call(state(120), "/v1/projects?limit=5").await;
    let names: Vec<&str> = headers.iter().map(|(k, _)| k.as_str()).collect();
    assert!(!names.iter().any(|n| n.eq_ignore_ascii_case("link")), "{names:?}");
    assert!(!names.iter().any(|n| n.eq_ignore_ascii_case("x-total-count")), "{names:?}");
    // Probe-scoped: this probe has no middleware, so axum sets only the two
    // headers below. P03 re-expresses P09 as the two absences above only,
    // because R7.1 and R11.7 require headers other items add to every response.
    assert_eq!(names, vec!["content-type", "content-length"]);
}

/// P10 — the envelope is a top-level object with exactly `items` plus the
/// continuation member (R6.1), never a bare array.
#[tokio::test]
async fn p10_envelope_is_an_object_with_items_plus_continuation() {
    let (_, _, body) = call(state(4), "/v1/projects?limit=2").await;
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    let obj = v.as_object().expect("a top-level object, not a bare array");
    let mut keys: Vec<&str> = obj.keys().map(String::as_str).collect();
    keys.sort_unstable();
    assert_eq!(keys, vec!["items", "next_cursor"]);
}

/// P11 — one extractor serves every collection route with no per-route
/// configuration: the second route behaves identically.
#[tokio::test]
async fn p11_the_same_extractor_serves_a_second_collection() {
    let (status, _, body) = call(state(10), "/v1/workspaces/alpha/projects?limit=2").await;
    assert_eq!(status, StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    let ids: Vec<&str> =
        v["items"].as_array().unwrap().iter().map(|i| i["id"].as_str().unwrap()).collect();
    assert_eq!(ids, vec!["prj_0000", "prj_0002"], "the alpha workspace only");
    let (status, _, _) = call(state(10), "/v1/workspaces/alpha/projects?limit=0").await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "same policy, no extra wiring");
}

/// P12 — the measurement behind R6.3: under an insertion between two requests,
/// the offset window skips a row that the keyset window still returns.
#[tokio::test]
async fn p12_keyset_is_stable_under_concurrent_insert_where_offset_is_not() {
    let mut before = rows(6);
    let mut after = before.clone();
    // A row sorting before the whole first page arrives between the two reads.
    after.insert(
        0,
        Project { id: "prj_0000a".into(), name: "inserted".into(), workspace: None },
    );
    after.sort_by(|a, b| a.id.cmp(&b.id));
    before.sort_by(|a, b| a.id.cmp(&b.id));

    let limit = Limit::new(3, 100).unwrap();
    let first = seek_page(&before, &PageRequest { after: None, limit });
    let ids = |v: &[Project]| -> Vec<String> { v.iter().map(|p| p.id.clone()).collect() };
    assert_eq!(ids(&first.items), vec!["prj_0000", "prj_0001", "prj_0002"]);

    let keyset_second =
        seek_page(&after, &PageRequest { after: first.next.clone(), limit });
    assert_eq!(
        ids(&keyset_second.items),
        vec!["prj_0003", "prj_0004", "prj_0005"],
        "keyset resumes after the last key it served: nothing skipped, nothing repeated"
    );

    let offset_second = offset_page(&after, 2, 3);
    assert_eq!(
        ids(&offset_second),
        vec!["prj_0002", "prj_0003", "prj_0004"],
        "offset repeats prj_0002 and, over the run, never returns prj_0005 in this window"
    );
    assert!(
        !ids(&offset_second).contains(&"prj_0005".to_owned()),
        "the row offset pagination loses"
    );
}

/// P13 — the limit type makes an out-of-range window unrepresentable, so no
/// handler can receive one however the transport is written.
#[tokio::test]
async fn p13_limit_cannot_be_constructed_out_of_range() {
    assert!(Limit::new(0, 100).is_err());
    assert!(Limit::new(101, 100).is_err());
    assert_eq!(Limit::new(1, 100).unwrap().get(), 1);
    assert_eq!(Limit::new(100, 100).unwrap().get(), 100);
}

/// P14 — the documented total order is established by the route, not assumed of
/// the source: an unordered collection still pages in ascending `id` (R6.6,
/// which the standard calls a soundness requirement for R6.3).
#[tokio::test]
async fn p14_the_route_establishes_the_documented_order() {
    let mut shuffled = rows(6);
    shuffled.reverse();
    shuffled.swap(1, 4);
    let st = AppState {
        rows: Arc::new(Mutex::new(shuffled)),
        limits: PaginationLimits::default(),
    };
    let (status, _, body) = call(st, "/v1/projects?limit=3").await;
    assert_eq!(status, StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    let ids: Vec<&str> =
        v["items"].as_array().unwrap().iter().map(|i| i["id"].as_str().unwrap()).collect();
    assert_eq!(ids, vec!["prj_0000", "prj_0001", "prj_0002"], "ascending id regardless of input order");
    assert_eq!(v["next_cursor"].as_str(), Some(encode_cursor("prj_0002")).as_deref());
}

/// P15 — a route that does not stream refuses `stream`, with any value, with
/// `400`, never a silently non-streamed `200` (R13.3; the standard's probe row
/// sends `stream=true`). The guard sits in the one extractor, so the second
/// collection route carries it with no extra wiring.
#[tokio::test]
async fn p15_stream_on_a_non_streaming_route_is_400() {
    for uri in [
        "/v1/projects?stream=true",
        "/v1/projects?stream=false",
        "/v1/projects?limit=5&stream=",
        "/v1/workspaces/alpha/projects?stream=true",
    ] {
        let (status, _, _) = call(state(10), uri).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{uri}");
    }
    let (status, _, _) = call(state(10), "/v1/projects?limit=5").await;
    assert_eq!(status, StatusCode::OK, "the same request without stream is served");
}
RUST_EOF

printf 'sources written (sha256):\n'
shasum -a 256 "$WORK/Cargo.toml" "$WORK/src/lib.rs" "$WORK/tests/contract.rs" |
  sed "s|$WORK/|  |"

printf '\n## the dependency the recommendation adds, and where it sits in the tree\n'
if ( cd "$WORK" && cargo tree --offline -e normal > "$WORK/tree.txt" 2>/dev/null ); then
  printf '  lines in cargo tree -e normal: %s\n' "$(grep -c . "$WORK/tree.txt")"
  n=$({ grep -c 'base64' "$WORK/tree.txt" || true; })
  printf '  occurrences of base64 in the normal tree: %s\n' "$n"
  if [ "$n" -eq 1 ]; then
    pass 'E01 base64 appears once: it is a direct dependency and nothing else pulls it in'
  else
    fail "E01 base64 appears $n times in the normal dependency tree"
  fi
  if grep -q 'axum v0.8.9' "$WORK/tree.txt"; then
    pass 'E02 the probe resolves axum 0.8.9, the version published R69 selects'
  else
    fail 'E02 the probe did not resolve axum 0.8.9'
  fi
  # The scratch path is redacted so the log is byte-reproducible across runs.
  # macOS resolves $TMPDIR through /private, so the printed path is matched by
  # shape rather than by the variable's own value.
  head -3 "$WORK/tree.txt" | sed -E -e 's|\(/.*r72probe\.[A-Za-z0-9]+\)|(<scratch>)|' -e 's/^/  /'
else
  skip 'E01/E02 cargo tree produced nothing — the offline cache is incomplete'
fi

printf '\n## the recommended feature selection, asserted on the manifest that built\n'
if grep -q 'default-features = false' "$WORK/Cargo.toml" && grep -q 'features = \["std"\]' "$WORK/Cargo.toml"; then
  pass 'E06 the probe builds base64 with default-features = false, features = ["std"]'
else
  fail 'E06 the probe manifest does not disable base64 default features'
fi

printf '\n## build and test on the host toolchain\n'
if ( cd "$WORK" && cargo test --offline ) > "$WORK/host.log" 2>&1; then
  grep -E 'test result:' "$WORK/host.log" | sed -E -e 's/finished in [0-9.]+s/finished in <elapsed>/' -e 's/^/  /'
  if grep -q 'test result: ok. 15 passed; 0 failed' "$WORK/host.log"; then
    pass 'E03 all 15 contract tests pass on the host toolchain'
  else
    fail 'E03 the host run did not report 15 passing contract tests'
  fi
else
  tail -30 "$WORK/host.log" | sed 's/^/  /'
  fail 'E03 the probe failed to build or test on the host toolchain'
fi

printf '\n## build and test at the MSRV floor\n'
if ! rustup toolchain list | grep -q "^$FLOOR"; then
  skip "E04 toolchain $FLOOR is not installed, so the floor was not exercised"
elif ( cd "$WORK" && CARGO_TARGET_DIR="$WORK/target-floor" rustup run "$FLOOR" cargo test --offline ) > "$WORK/floor.log" 2>&1; then
  grep -E 'test result:' "$WORK/floor.log" | sed -E -e 's/finished in [0-9.]+s/finished in <elapsed>/' -e 's/^/  /'
  if grep -q 'test result: ok. 15 passed; 0 failed' "$WORK/floor.log"; then
    pass "E04 all 15 contract tests pass at the $FLOOR floor"
  else
    fail "E04 the $FLOOR run did not report 15 passing contract tests"
  fi
else
  tail -30 "$WORK/floor.log" | sed 's/^/  /'
  fail "E04 the probe failed to build or test at the $FLOOR floor"
fi

printf '\n## the individual behaviours, named\n'
for t in \
  p01_default_limit_comes_from_state \
  p02_over_maximum_limit_is_rejected_422 \
  p03_zero_limit_is_422 \
  p04_non_numeric_limit_is_400 \
  p05_undecodable_cursor_is_400 \
  p06_cursor_round_trips_and_windows_are_disjoint \
  p07_exhausted_and_empty_windows \
  p08_items_are_the_plain_domain_type \
  p09_no_pagination_headers \
  p10_envelope_is_an_object_with_items_plus_continuation \
  p11_the_same_extractor_serves_a_second_collection \
  p12_keyset_is_stable_under_concurrent_insert_where_offset_is_not \
  p13_limit_cannot_be_constructed_out_of_range \
  p14_the_route_establishes_the_documented_order \
  p15_stream_on_a_non_streaming_route_is_400
do
  if grep -q "^test $t \.\.\. ok$" "$WORK/host.log"; then
    pass "E05.$t"
  else
    fail "E05.$t did not report ok"
  fi
done

printf '\n## totals\nPASS %d\nFAIL %d\nSKIP %d\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
