#!/usr/bin/env bash
# R71 revision 1 — executed probe of the recommended OpenAPI pipeline and of every contested
# alternative the engine legs disagree on. Builds a throwaway crate in a temp directory OUTSIDE
# the repository (sources below, as heredocs), on stable and on the msrv-policy floor.
# Revision 4 — adapted to R69 revision 11's layout: the root package's `web` feature names one
# optional workspace member, crates/web, which declares axum, tokio, utoipa and utoipa-axum
# non-optionally; the web tests live in crates/web/tests/ with no file-level cfg; the snapshot
# path is anchored on CARGO_MANIFEST_DIR; every test run of crates/web passes --workspace.
# Network: only Cargo's own index/download host (index.crates.io, static.crates.io).
# Writes oasdiff fixture pairs derived from the probe's document into
#   <this dir>/oasdiff-fixtures/  (consumed by r71-oasdiff.sh).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIX="$HERE/oasdiff-fixtures"
P="$(mktemp -d "${TMPDIR:-/tmp}/r71-probe.XXXXXX")"
trap 'rm -rf "$P"' EXIT
cd "$P"

step() { printf '\n## %s\n' "$*"; }
# run LABEL CMD... — run a command, print its exit status, never abort the script.
run() { local label="$1"; shift; set +e; "$@" > "$P/.out" 2>&1; local rc=$?; set -e; echo "$label exit=$rc"; }
# pick REGEX — lines of the last run's output matching REGEX; no match is not an error.
pick() { grep -E -- "$1" "$P/.out" || true; }

step "P0 toolchain and environment"
echo "P0 date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ) host=$(uname -sm)"
echo "P0 rustc=$(rustc --version)"
echo "P0 cargo=$(cargo --version)"
echo "P0 floor=$(rustup run 1.96 cargo --version)"
echo "P0 CARGO_HOME=${CARGO_HOME:-unset}"

mkdir -p src crates/web/src crates/web/tests examples openapi
cat > Cargo.toml <<'EOF'
[package]
name = "r71-probe"
version = "0.1.0"
edition = "2024"
rust-version = "1.96"
publish = false

[workspace]
members = ["crates/web"]

[features]
web = ["dep:r71-probe-web"]

[dependencies]
serde = { version = "1", features = ["derive"] }
serde_json = "1"
r71-probe-web = { path = "crates/web", optional = true }

[[example]]
name = "export-openapi"
required-features = ["web"]
EOF

cat > crates/web/Cargo.toml <<'EOF'
[package]
name = "r71-probe-web"
version = "0.1.0"
edition = "2024"
rust-version = "1.96"
publish = false

[dependencies]
serde = { version = "1", features = ["derive"] }
serde_json = "1"
axum = "=0.8.9"
tokio = { version = "=1.53.1", features = ["rt-multi-thread", "net", "signal", "macros", "time", "sync"] }
utoipa = "=6.0.0"
utoipa-axum = "=0.3.0"

[dev-dependencies]
expectorate = "=1.3.0"
tower = { version = "=0.5.3", features = ["util"] }
EOF

cat > src/lib.rs <<'EOF'
pub fn core() {}
EOF

cat > crates/web/src/lib.rs <<'EOF'
//! Probe of the R71 pipeline: utoipa + utoipa-axum, a post-merge problem pass, curated ids.
use std::sync::atomic::{AtomicUsize, Ordering};

use axum::{Json, extract::Path};
use serde::Serialize;
use utoipa::openapi::{ContentBuilder, OpenApi as Doc, Ref, RefOr, ResponseBuilder};
use utoipa::{Modify, OpenApi, ToSchema};
use utoipa_axum::{router::OpenApiRouter, routes};

pub const PROBLEM_CONTENT_TYPE: &str = "application/problem+json";
/// The document's own version (OpenAPI 3.1.1 `info.version`), not the crate version.
pub const API_DOCUMENT_VERSION: &str = "0.0.0";

/// Placeholder for R70's envelope; R70 owns the real fields.
#[derive(Serialize, ToSchema)]
pub struct Problem {
    pub r#type: String,
    pub title: String,
    pub status: u16,
    pub detail: Option<String>,
}

#[derive(Serialize, ToSchema)]
pub struct Project {
    pub id: u32,
    pub name: String,
}

/// Records how many paths a doc-level `Modify` can see when it runs.
pub static ROUTED_SEEN: AtomicUsize = AtomicUsize::new(usize::MAX);
pub static LISTED_SEEN: AtomicUsize = AtomicUsize::new(usize::MAX);
struct CountRouted;
impl Modify for CountRouted {
    fn modify(&self, doc: &mut Doc) {
        ROUTED_SEEN.store(doc.paths.paths.len(), Ordering::SeqCst);
    }
}
struct CountListed;
impl Modify for CountListed {
    fn modify(&self, doc: &mut Doc) {
        LISTED_SEEN.store(doc.paths.paths.len(), Ordering::SeqCst);
    }
}

#[derive(OpenApi)]
#[openapi(
    info(title = "r71-probe", version = "0.0.0"),
    tags((name = "projects")),
    components(schemas(Problem)),
    modifiers(&CountRouted)
)]
pub struct ApiDoc;

/// The same root, but listing paths in the derive instead of registering them on the router.
#[derive(OpenApi)]
#[openapi(paths(list_projects, get_project), modifiers(&CountListed))]
pub struct ListedDoc;

#[utoipa::path(get, path = "/v1/projects", tag = "projects",
    operation_id = "projects-list_projects",
    responses((status = 200, body = Vec<Project>)))]
pub async fn list_projects() -> Json<Vec<Project>> {
    Json(vec![Project { id: 1, name: "one".into() }])
}

#[utoipa::path(get, path = "/v1/projects/{id}", tag = "projects",
    operation_id = "projects-get_project",
    params(("id" = u32, Path, description = "Project id")),
    responses(
        (status = 200, body = Project),
        (status = 404, body = Problem, content_type = "application/problem+json")))]
pub async fn get_project(Path(id): Path<u32>) -> Json<Project> {
    Json(Project { id, name: "one".into() })
}

/// No operation_id attribute: shows utoipa's default.
#[utoipa::path(get, path = "/v1/uncurated", tag = "projects", responses((status = 200)))]
pub async fn uncurated_handler() {}

/// The merged document as utoipa-axum produces it, before any R71 pass.
pub fn raw() -> (axum::Router, Doc) {
    OpenApiRouter::with_openapi(ApiDoc::openapi())
        .routes(routes!(list_projects))
        .routes(routes!(get_project))
        .split_for_parts()
}

/// Router plus the finished contract: the R71 passes run on the merged document.
pub fn build() -> (axum::Router, Doc) {
    let (router, mut doc) = raw();
    declare_problem_responses(&mut doc);
    doc.info.version = API_DOCUMENT_VERSION.to_owned();
    (router, doc)
}

/// Canonical serialization of the committed contract: pretty JSON plus one newline.
pub fn openapi_json() -> String {
    let (_, doc) = build();
    serde_json::to_string_pretty(&doc).expect("OpenAPI serializes") + "\n"
}

/// F307: every operation that takes input documents the framework-rejection status
/// with the problem media type and a $ref to the envelope schema.
pub fn declare_problem_responses(doc: &mut Doc) {
    for item in doc.paths.paths.values_mut() {
        for op in [&mut item.get, &mut item.put, &mut item.post, &mut item.delete, &mut item.patch]
            .into_iter()
            .flatten()
        {
            let takes_input =
                op.parameters.as_ref().is_some_and(|p| !p.is_empty()) || op.request_body.is_some();
            if takes_input {
                op.responses.responses.entry("400".into()).or_insert_with(|| {
                    RefOr::T(
                        ResponseBuilder::new()
                            .description("Invalid request (RFC 9457)")
                            .content(
                                PROBLEM_CONTENT_TYPE,
                                ContentBuilder::new()
                                    .schema(Some(Ref::from_schema_name("Problem")))
                                    .build(),
                            )
                            .build(),
                    )
                });
            }
        }
    }
}
EOF

cat > examples/export-openapi.rs <<'EOF'
//! The Muse leg's regenerator shape: an example target (not a [[bin]]), printing the contract.
fn main() {
    print!("{}", r71_probe_web::openapi_json());
}
EOF

cat > crates/web/tests/openapi.rs <<'EOF'
use std::collections::BTreeSet;
use std::sync::atomic::Ordering;

use r71_probe_web as web;
use utoipa::OpenApi;

const SNAPSHOT: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../openapi/openapi.json");

fn ops(doc: &utoipa::openapi::OpenApi) -> Vec<(String, &utoipa::openapi::path::Operation)> {
    let mut v = Vec::new();
    for (path, item) in &doc.paths.paths {
        for (m, op) in [("get", &item.get), ("put", &item.put), ("post", &item.post),
                        ("delete", &item.delete), ("patch", &item.patch)] {
            if let Some(op) = op { v.push((format!("{m} {path}"), op)); }
        }
    }
    v
}

#[test]
fn doc_level_modifier_runs_before_routes_are_merged() {
    let (_, doc) = web::raw();
    let seen = web::ROUTED_SEEN.load(Ordering::SeqCst);
    println!("routed: modifier saw {seen} paths; merged document has {}", doc.paths.paths.len());
    assert_eq!(seen, 0);
    assert_eq!(doc.paths.paths.len(), 2);
}

#[test]
fn doc_level_modifier_sees_paths_listed_in_the_derive() {
    let doc = web::ListedDoc::openapi();
    let seen = web::LISTED_SEEN.load(Ordering::SeqCst);
    println!("listed: modifier saw {seen} paths");
    assert_eq!(seen, doc.paths.paths.len());
    assert_eq!(seen, 2);
}

#[test]
fn raw_document_declares_no_framework_error_response() {
    let (_, doc) = web::raw();
    for (k, op) in ops(&doc) {
        let codes: Vec<_> = op.responses.responses.keys().cloned().collect();
        println!("raw {k} responses={codes:?}");
        assert!(!codes.iter().any(|c| c == "400" || c == "422"), "{k} already documents 400/422");
    }
}

#[test]
fn default_operation_id_is_the_function_name() {
    #[derive(OpenApi)]
    #[openapi(paths(r71_probe_web::uncurated_handler))]
    struct Uncurated;
    let doc = Uncurated::openapi();
    let id = doc.paths.paths["/v1/uncurated"].get.as_ref().unwrap().operation_id.clone();
    println!("default operationId={id:?}");
    assert_eq!(id.as_deref(), Some("uncurated_handler"));
}

#[test]
fn operation_ids_are_present_unique_and_tag_prefixed() {
    let (_, doc) = web::build();
    let mut seen = BTreeSet::new();
    for (k, op) in ops(&doc) {
        let id = op.operation_id.as_deref().unwrap_or_else(|| panic!("{k}: no operationId"));
        let tag = op.tags.as_ref().and_then(|t| t.first()).unwrap_or_else(|| panic!("{k}: no tag"));
        assert!(id.starts_with(&format!("{tag}-")), "{k}: operationId {id:?} lacks the `{tag}-` prefix");
        assert!(seen.insert(id.to_owned()), "{k}: duplicate operationId {id}");
    }
    println!("operationIds={seen:?}");
}

#[test]
fn every_input_taking_operation_documents_problem_400() {
    let (_, doc) = web::build();
    let v = serde_json::to_value(&doc).unwrap();
    for (k, op) in ops(&doc) {
        if op.parameters.as_ref().is_some_and(|p| !p.is_empty()) || op.request_body.is_some() {
            let (m, p) = k.split_once(' ').unwrap();
            let r = &v["paths"][p][m]["responses"]["400"]["content"]["application/problem+json"]["schema"]["$ref"];
            println!("{k} 400 -> {r}");
            assert_eq!(r, "#/components/schemas/Problem");
        }
    }
}

#[test]
fn document_version_is_the_document_constant_not_the_crate_version() {
    let (_, doc) = web::build();
    println!("info.version={} CARGO_PKG_VERSION={}", doc.info.version, env!("CARGO_PKG_VERSION"));
    assert_eq!(doc.info.version, web::API_DOCUMENT_VERSION);
}

/// Staleness test, expectorate form. Regenerate with:
///   EXPECTORATE=overwrite cargo test --locked --workspace --features web --test openapi
#[test]
fn openapi_snapshot_is_current() {
    expectorate::assert_contents(SNAPSHOT, &web::openapi_json());
}

/// Staleness test, hand-rolled form (three legs' proposal), kept for the failure-output comparison.
#[test]
fn openapi_snapshot_is_current_handrolled() {
    let committed = std::fs::read_to_string(SNAPSHOT).expect("committed snapshot");
    assert_eq!(committed, web::openapi_json(), "openapi/openapi.json is stale; run `just export-openapi`");
}

#[tokio::test]
async fn runtime_rejection_is_not_yet_problem_json() {
    use tower::ServiceExt;
    let (router, _) = web::build();
    let res = router
        .oneshot(axum::http::Request::get("/v1/projects/not-a-number").body(axum::body::Body::empty()).unwrap())
        .await
        .unwrap();
    println!("runtime status={} content-type={:?}", res.status(), res.headers().get("content-type"));
    assert_eq!(res.status(), 400);
}
EOF

pristine="$P/.pristine"; mkdir -p "$pristine"; cp -R src crates Cargo.toml "$pristine/"
restore() { rm -rf src crates; cp -R "$pristine/src" "$pristine/crates" .; cp "$pristine/Cargo.toml" .; }

step "P1 resolve (MSRV-aware resolver, rust-version = 1.96)"
cargo generate-lockfile 2>&1 | grep -E 'Locking|Adding' | head -3 | sed 's/^/P1 /'
cargo tree --features web -e normal --prefix none 2>/dev/null \
  | sed 's/ (\*)$//' | grep -E '^(axum|tokio|utoipa|utoipa-gen|utoipa-axum|serde_json|syn) v' | sort -u | sed 's/^/P1 tree: /'
echo "P1 Cargo.lock sha256=$(shasum -a 256 Cargo.lock | cut -d' ' -f1) packages=$(grep -c '^name = ' Cargo.lock)"
dups="$(cargo tree --features web -d -e normal 2>/dev/null | grep -c ' v' || true)"
echo "P1 duplicate-crate lines on normal edges (cargo tree -d -e normal): $dups"

step "P2 first regeneration writes the snapshot, then a plain run passes"
rmdir openapi
run "P2 overwrite-without-dir" env EXPECTORATE=overwrite cargo test --locked --workspace --features web --test openapi openapi_snapshot_is_current -- --exact
pick 'unable to write|No such file|test result' | head -3 | cut -c1-200 | sed 's/^/P2   /'
mkdir -p openapi
run "P2 overwrite" env EXPECTORATE=overwrite cargo test --locked --workspace --features web --test openapi openapi_snapshot_is_current -- --exact
pick '^test result|FAILED|panicked' | sed 's/^/P2   /'
sha1="$(shasum -a 256 openapi/openapi.json | cut -d' ' -f1)"
echo "P2 snapshot bytes=$(wc -c < openapi/openapi.json | tr -d ' ') sha256=$sha1"
run "P2 plain" cargo test --locked --workspace --features web --test openapi -- --nocapture --test-threads 1
pick '^test |^test result|routed:|listed:|^raw |default operationId|operationIds=|400 ->|info.version|runtime status' | sed 's/^/P2   /'
cp openapi/openapi.json "$HERE/r71-probe-openapi.json"

step "P3 idempotence: a second regeneration is byte-identical"
run "P3 overwrite-again" env EXPECTORATE=overwrite cargo test --locked --workspace --features web --test openapi openapi_snapshot_is_current
sha2="$(shasum -a 256 openapi/openapi.json | cut -d' ' -f1)"
echo "P3 sha256 first=$sha1 second=$sha2 identical=$([ "$sha1" = "$sha2" ] && echo yes || echo no)"

step "P4 the committed document"
jq -r '"P4 openapi=\(.openapi) info.version=\(.info.version)",
       (.paths | to_entries[] | .key as $p | .value | to_entries[] | "P4 \(.key) \($p) operationId=\(.value.operationId) responses=\(.value.responses | keys)"),
       "P4 components.schemas=\(.components.schemas | keys)"' openapi/openapi.json

step "P5 mutation: rename the path parameter {id} -> {project_id} (route and document move together)"
sed -i.bak 's|path = "/v1/projects/{id}"|path = "/v1/projects/{project_id}"|; s|params(("id" = u32|params(("project_id" = u32|' crates/web/src/lib.rs
run "P5 expectorate" cargo test --locked --workspace --features web --test openapi openapi_snapshot_is_current -- --exact
pick '^\s*[-+] |EXPECTORATE|test result' | head -12 | sed 's/^/P5   /'
run "P5 handrolled" cargo test --locked --workspace --features web --test openapi openapi_snapshot_is_current_handrolled -- --exact
{ awk '/panicked at/{f=1} f' "$P/.out" || true; } | head -4 | cut -c1-240 | sed 's/^/P5   /'
echo "P5 handrolled panic message bytes=$(awk '/panicked at/{f=1} /^note:/{f=0} f' "$P/.out" | wc -c | tr -d ' ')"
restore

step "P6 mutation: delete get_project's operation_id attribute"
sed -i.bak '/operation_id = "projects-get_project",/d' crates/web/src/lib.rs
run "P6 conformance" cargo test --locked --workspace --features web --test openapi operation_ids_are_present_unique_and_tag_prefixed
pick 'lacks the|no operationId|test result' | head -3 | cut -c1-200 | sed 's/^/P6   /'
restore

step "P7 mutation: rename the handler function (public operationId unchanged) — criterion A4"
sed -i.bak 's/pub async fn get_project(/pub async fn fetch_project(/; s/routes!(get_project)/routes!(fetch_project)/; s/paths(list_projects, get_project)/paths(list_projects, fetch_project)/' crates/web/src/lib.rs
run "P7 snapshot" cargo test --locked --workspace --features web --test openapi openapi_snapshot_is_current -- --exact
pick 'test result' | sed 's/^/P7   /'
restore

step "P8 mutation: bump the crate version 0.1.0 -> 0.2.0 in both manifests (a release must not stale the contract)"
sed -i.bak 's/^version = "0.1.0"/version = "0.2.0"/' Cargo.toml crates/web/Cargo.toml
run "P8 snapshot" cargo test --workspace --features web --test openapi openapi_snapshot_is_current -- --exact
pick 'test result' | sed 's/^/P8   /'
restore
cargo generate-lockfile -q

step "P9 feature off: no generator in the graph, no web tests, in the -p run scoped to the non-web package"
echo "P9 utoipa crates on normal edges of -p r71-probe without --features web: $(cargo tree -p r71-probe -e normal --prefix none 2>/dev/null | grep -c '^utoipa' || true)"
run "P9 test -p r71-probe" cargo test --locked -p r71-probe
pick '^\s+Running|^test result' | sed 's/^/P9   /'
run "P9 counter-case test --workspace without web" cargo test --locked --workspace
pick '^\s+Running|^test result' | sed 's/^/P9   /'

step "P10 example-target regenerator (the Muse form): not a [[bin]], output equals the committed file"
cargo run -q --locked --features web --example export-openapi > "$P/.example.json"
echo "P10 example output identical to committed snapshot: $(cmp -s "$P/.example.json" openapi/openapi.json && echo yes || echo no)"
run "P10 without-feature" cargo run --locked --example export-openapi
pick 'requires the features|required-features' | head -2 | sed 's/^/P10   /'

step "P11 clippy -D warnings, whole workspace, all targets, feature on"
run "P11 clippy" cargo clippy --locked --workspace --features web --all-targets -- -D warnings
pick '^(warning|error)' | head -5 | sed 's/^/P11   /'

step "P12 msrv-policy floor: the whole web test file on 1.96"
run "P12 floor" rustup run 1.96 cargo test --locked --workspace --features web --test openapi
pick '^test result|error' | head -3 | sed 's/^/P12   /'

step "P13 clean debug build cost with --features web (qualitative gate 6)"
cargo clean -q
start=$(date +%s)
cargo build -q --locked --features web
echo "P13 clean debug build --features web wall_seconds=$(( $(date +%s) - start )) (macOS arm64, 1 run, private CARGO_HOME with warm registry)"

step "P14 oasdiff fixture pairs derived from this document (for r71-oasdiff.sh)"
mkdir -p "$FIX"
cp openapi/openapi.json "$FIX/base.json"
jq 'del(.paths["/v1/projects/{id}"])' openapi/openapi.json > "$FIX/head-removed-operation.json"
jq '.components.schemas.Project.properties.tagline = {"type": ["string", "null"]}' openapi/openapi.json > "$FIX/head-additive-optional-property.json"
jq '.paths["/v1/projects/{id}"].get.operationId = "projects-fetch_project"' openapi/openapi.json > "$FIX/head-operation-id-renamed.json"
printf 'api-operation-id-removed err\n' > "$FIX/oasdiff-levels.txt"
: > "$FIX/breaking-accepted.txt"
( cd "$FIX" && shasum -a 256 ./*.json ./*.txt ) | sed 's/^/P14 /'

step "P15 unsafe posture (gate 3): the unsafe keyword in the downloaded registry sources"
for c in utoipa-6.0.0 utoipa-gen-6.0.1 utoipa-axum-0.3.0 expectorate-1.3.0; do
  d="$(find "${CARGO_HOME:?}/registry/src" -maxdepth 2 -type d -name "$c" | head -1)"
  u="$({ grep -rw --include='*.rs' 'unsafe' "$d/src" || true; } | wc -l | tr -d ' ')"
  f="$({ grep -rw --include='*.rs' 'fn' "$d/src" || true; } | wc -l | tr -d ' ')"
  fb="$({ grep -rn --include='*.rs' 'forbid(unsafe_code)' "$d/src" || true; } | wc -l | tr -d ' ')"
  echo "P15 $c unsafe_lines=$u fn_lines_control=$f forbid_unsafe_code=$fb"
done
echo "# done"
