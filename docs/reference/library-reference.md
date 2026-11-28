# Standalone Library Reference (`rs-launch-blueprint`)

`rs-launch-blueprint` (Rust target `rs_launch_blueprint`) is a **standalone, runtime-agnostic
Rust library crate** (`[lib]`-only) published independently of the `rslbp` CLI (`crates/cli`)
and the optional `rslbp-serve` web service (`crates/web`).

It carries **zero** CLI frameworks, terminal UI libraries, HTTP servers, async runtimes,
`anyhow`, OpenTelemetry crates, or global `tracing-subscriber` initialization (`OV-18`).

## Adding the Library

Default features (`serde` + `http` + `config`):

```bash
cargo add rs-launch-blueprint
```

Minimal domain-only footprint (no `serde`, no HTTP client, no TOML/XDG config crates):

```bash
cargo add rs-launch-blueprint --no-default-features
```

Select individual features explicitly:

```toml
[dependencies]
rs-launch-blueprint = { version = "0.1", default-features = false, features = ["http"] }
```

## Cargo Feature Matrix

Measured unique normal dependency counts (`cargo tree -e normal --prefix none`):

| Crate & Feature Configuration                              | Normal Crates | Included Capabilities                                                                                                                                                                                           |
| ---------------------------------------------------------- | ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `rs-launch-blueprint --no-default-features`                | **14**        | Domain models (`Project`, `ProjectQuery`), `ProjectsPort`, `ProjectsService`, `InMemoryProjectsPort`, `RecordingPort`, `ErrorCode`, `DomainError`, `Token`, `InMemoryCredentialStore`, `Diagnostics`.           |
| `rs-launch-blueprint` (default: `serde`, `http`, `config`) | **56**        | Adds `serde` derives, synchronous `HttpProjectsPort` (`ureq`, closure-based `with_header_injector`), XDG `Paths` / `PathRoots`, layered TOML config (`load_config`, `set_config_value`), `FileCredentialStore`. |
| `rs-launch-blueprint --features mock` (or `test-util`)     | —             | Enables `mockall::automock` (`MockProjectsPort`) for unit tests (opt-in dev/test).                                                                                                                              |
| `rs-launch-blueprint --features keychain`                  | —             | Enables `KeychainCredentialStore` backed by the OS native keyring (`keyring-core`, hidden behind our own public type).                                                                                          |
| `rs-launch-blueprint --all-features`                       | **74**        | `serde`, `http`, `config`, `mock`, `test-util`, and `keychain` (still zero CLI, web, Tokio, or OTel).                                                                                                           |
| `rs-launch-blueprint-core --no-default-features`           | **13**        | Pure domain models, ports, errors, and secrets directly from the core crate.                                                                                                                                    |

## Quick Usage Examples

Runnable examples live in `examples/`:

```bash
cargo run --no-default-features --example minimal
cargo run --example http_client
```

### Minimal In-Memory Domain Service (`--no-default-features`)

```rust
use rs_launch_blueprint::{
    CreateProjectInput, DomainError, ErrorCode, ProjectQuery, in_memory_service,
};

fn main() -> Result<(), DomainError> {
    let service = in_memory_service([]);
    let created = service.create_project(
        &CreateProjectInput::new("Core Library").with_workspace("platform"),
    )?;

    let all = service.list_projects(&ProjectQuery::new().with_workspace("platform"))?;
    assert_eq!(all.len(), 1);
    assert_eq!(all[0].id, created.id);

    let err = service.get_project("missing").unwrap_err();
    assert!(err.is_not_found());
    assert_eq!(err.error_code(), ErrorCode::NotFound);
    Ok(())
}
```

### Synchronous HTTP Client & Custom Header Injection (`http` feature)

`HttpProjectsPort` uses a shared synchronous `ureq::Agent` (cheap to `.clone()`) and maps HTTP
`404` on by-id reads to `Ok(None)` (`R03`, `R05`). Callers that want distributed trace
propagation (such as W3C `traceparent`) or tenant headers can pass any `Send + Sync + 'static`
closure to `with_header_injector` without coupling the library to OpenTelemetry:

```rust
use rs_launch_blueprint::{HttpProjectsPort, ProjectsService, Token};

let port = HttpProjectsPort::new("https://api.example.com", Token::new("sk_live_..."))
    .with_header_injector(|| vec![("x-request-source".to_owned(), "my-service".to_owned())]);
let service = ProjectsService::new(port);
```

### Layered Configuration & Secret Policy (`config` feature)

- `Paths::from_process_env()` resolves XDG `config`, `data`, `state`, and `cache` directories
  without touching the filesystem, returning `ConfigError::HomeDirUnavailable` if the home
  directory cannot be determined (`R57`). For deterministic embedders and tests, construct
  `Paths::from_roots(PathRoots::under("/tmp/app"))` or `PathRoots::new(...)`.
- `load_config(&ConfigDiscoveryInputs { ... })` merges system, user, and ancestor project TOML
  layers recursively with provenance-aware tolerance (`R54`, `R55`).
- `loaded.config.value("output.format")` reads schema-checked dotted keys on `ValidConfig`.
- `set_config_value(path, key, value)` performs comment-preserving atomic `0600` TOML updates
  while refusing secret keys (`ErrorCode::ProhibitedSecretChannel`, `R52`, `R56`).
- `FileCredentialStore` and `resolve_token(&TokenResolutionInputs { ... })` isolate credentials
  in `0600` storage wrapped in `secrecy::SecretString` and unwind-safe `zeroize::Zeroizing`
  buffers (`R56`).

## Error Predicates & Source Chains

`DomainError` and `PortError` expose semantic helper predicates (`is_not_found()`,
`is_retryable()`, `is_auth()`, `is_config()`, `is_usage()`, `is_conflict()`) so callers can
branch on retryability or error category without deep pattern matching on `#[non_exhaustive]`
variants, while preserving underlying `std::error::Error::source()` chains across transport,
parse, home-dir, and credential-store errors.

## Runtime, MSRV, SemVer & Public API Guarantees (`R04`, `OV-18`)

- **Curated facade (`src/lib.rs`):** All internal modules are private and explicitly re-exported
  inline (`#[doc(inline)]`) at the crate root. `unreachable_pub`, `private_interfaces`,
  `private_bounds`, `missing_docs`, `missing_debug_implementations`, `missing_errors_doc`,
  `missing_panics_doc`, `result_large_err`, `return_self_not_must_use`,
  `rustdoc::broken_intra_doc_links`, and `rustdoc::private_intra_doc_links` are compile-time
  errors (`deny`).
- **Zero leaked third-party types:** Internal crates (`etcetera`, `toml`, `toml_edit`, `ureq`,
  `keyring-core`) never appear in public method signatures, allowing independent major upgrades
  without SemVer breaks.
- **No stdout/stderr pollution:** Both library crates deny `clippy::print_stdout` and
  `clippy::print_stderr` in non-test builds.
- **Safe-code guarantee (`R06`):** `unsafe_code = "forbid"` is enforced workspace-wide.
- **Synchronous API (`R05`):** All library methods are synchronous and runtime-agnostic. Async
  callers (for example, `tokio`) should run blocking HTTP or filesystem operations inside
  `tokio::task::spawn_blocking`.
- **No subscriber hijacking (`R58`):** The library emits `tracing` spans/events only and never
  installs a global subscriber or depends on `tracing-subscriber`.
- **No process termination (`R67`):** The library returns typed `thiserror` errors
  (`DomainError`, `PortError`, `ConfigError`, `AuthError`) carrying append-only `ErrorCode`
  tokens (`RSLB000`–`RSLB903`) and never calls `std::process::exit`.
- **MSRV & SemVer policy:** Targets `package.rust-version` (`1.93.0`, checked in CI on both
  default and `--no-default-features`). Extensible enums are marked `#[non_exhaustive]`.
- **Automated API & consumer verification:**
  - `cargo-semver-checks` guards both `rs-launch-blueprint-core` and `rs-launch-blueprint` across
    `--default-features`, `--only-explicit-features`, and `--all-features` on PRs (`ci.yml`) and
    release tags (`publish.yml`).
  - `cargo-hack --feature-powerset --depth 2` verifies every feature combination compiles cleanly.
  - `cargo-machete` catches unused direct dependencies.
  - `just lib-check` (and CI `install-smoke`) packs the `.crate` archives, unpacks them outside
    the repository, and compiles/runs downstream consumers with default features,
    `default-features = false`, and a negative private-module visibility check.
  - Both published library crates declare `[package.metadata.docs.rs] all-features = true` with
    `rustdoc-args = ["--cfg", "docsrs"]` so docs.rs renders accurate `Available on crate feature`
    badges and scraped examples.
