//! Standalone Rust library facade for `rs-launch-blueprint`.
//!
//! This crate is a pure `[lib]` package with zero CLI (`clap`, `inquire`, `arboard`, `anyhow`)
//! and zero web (`axum`, `tokio`, `opentelemetry`) dependencies. Add it to any Rust project with
//! `cargo add rs-launch-blueprint` (or `--no-default-features` for the minimal domain-only core).
//!
//! All implementation modules are private and the curated public surface is re-exported inline
//! from this crate root.
//!
//! # Feature flags
//!
//! - `serde` *(default)*: enables `serde::Serialize` / `serde::Deserialize` derives on domain
//!   models, error envelopes, and diagnostics types.
//! - `http` *(default; implies `serde`)*: blocking HTTP [`ProjectsPort`] adapter
//!   (`HttpProjectsPort`) backed by `ureq`, plus `production_service`.
//! - `config` *(default; implies `serde`)*: XDG path discovery (`Paths`, `PathRoots`), layered
//!   TOML configuration loading and decor-preserving editing, and file-backed
//!   `FileCredentialStore`.
//! - `keychain`: optional native OS keychain [`CredentialStore`] (`KeychainCredentialStore`).
//! - `mock`: enables `mockall`-generated `MockProjectsPort` for unit testing.
//! - `test-util`: alias for `mock` following Rust ecosystem conventions.
//!
//! # Runtime and blocking I/O
//!
//! All APIs in this crate are synchronous. Callers executing inside an async runtime (such as
//! `tokio`) should run blocking HTTP or filesystem calls (`HttpProjectsPort`, `load_config`,
//! `set_config_value`, `resolve_token`, `FileCredentialStore`, `KeychainCredentialStore`) on a
//! blocking thread pool (for example, `tokio::task::spawn_blocking`).
//!
//! # Minimum Supported Rust Version (MSRV)
//!
//! This crate targets the Rust version declared in `package.rust-version` (`1.93.0`). Bumping
//! MSRV is treated as a minor change while `0.x` and a documented minor or major change after
//! `1.0`.
//!
//! # Semantic Versioning
//!
//! This crate follows Semantic Versioning. Public extensible enums carry `#[non_exhaustive]` so
//! new variants may be added in minor releases without breaking downstream `match` expressions.
//!
//! # Examples
//!
//! ```
//! use rs_launch_blueprint::{Project, ProjectQuery, in_memory_service, workspace_info};
//!
//! # fn main() -> Result<(), rs_launch_blueprint::DomainError> {
//! let info = workspace_info();
//! assert_eq!(info.version, rs_launch_blueprint::VERSION);
//! assert_eq!(info.package, "rs-launch-blueprint");
//!
//! let service = in_memory_service([Project {
//!     id: "1".to_owned(),
//!     name: "Demo".to_owned(),
//!     workspace: None,
//! }]);
//! assert_eq!(service.list_projects(&ProjectQuery::default())?.len(), 1);
//! # Ok(())
//! # }
//! ```
//!
//! Private modules cannot be deep-imported by external consumers:
//!
//! ```compile_fail,E0603
//! use rs_launch_blueprint::internal::InternalMarker;
//! let _ = std::mem::size_of::<InternalMarker>();
//! ```
//!
//! ```compile_fail,E0603
//! let _ = rs_launch_blueprint::composition::workspace_info();
//! ```

#![cfg_attr(docsrs, feature(doc_cfg))]
#![cfg_attr(not(test), deny(clippy::print_stdout, clippy::print_stderr))]

mod composition;
#[cfg(feature = "http")]
mod http_adapter;
mod internal;
#[cfg(feature = "keychain")]
mod keychain;

/// The version of this library package, from `Cargo.toml`.
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

#[cfg(feature = "config")]
#[cfg_attr(docsrs, doc(cfg(feature = "config")))]
pub use composition::default_credential_store;
#[cfg(feature = "keychain")]
#[cfg_attr(docsrs, doc(cfg(feature = "keychain")))]
pub use composition::keychain_credential_store;
#[cfg(feature = "http")]
#[cfg_attr(docsrs, doc(cfg(feature = "http")))]
pub use composition::production_service;
pub use composition::{
    DEFAULT_API_BASE_URL, build_projects_service, in_memory_service, workspace_info,
};
#[cfg(feature = "http")]
#[cfg_attr(docsrs, doc(cfg(feature = "http")))]
pub use http_adapter::{DEFAULT_HTTP_TIMEOUT, HttpProjectsPort};
#[cfg(feature = "keychain")]
#[cfg_attr(docsrs, doc(cfg(feature = "keychain")))]
pub use keychain::KeychainCredentialStore;
#[cfg(feature = "mock")]
#[cfg_attr(docsrs, doc(cfg(feature = "mock")))]
#[doc(inline)]
pub use rs_launch_blueprint_core::MockProjectsPort;
#[doc(inline)]
pub use rs_launch_blueprint_core::{
    AuthError, CORE_NAME, Check, CheckStatus, ConfigError, CreateProjectInput, CredentialStore,
    CredentialWarning, CredentialWarningKind, DEFAULT_PROJECT_LIMIT, Diagnostics,
    DiagnosticsContext, DomainError, ErasedProjectsService, ErrorBody, ErrorCode, ErrorEnvelope,
    InMemoryCredentialStore, InMemoryProjectsPort, PermissionCheck, PortCall, PortError, Project,
    ProjectQuery, ProjectsPort, ProjectsService, RecordingPort, ResolvedToken, TOKEN_ENV_VAR,
    Token, TokenResolution, TokenResolutionInputs, TokenSource, WorkspaceInfo,
    assert_projects_port_contract, inspect_file_permissions, resolve_token, run_diagnostics,
};
#[cfg(feature = "config")]
#[cfg_attr(docsrs, doc(cfg(feature = "config")))]
#[doc(inline)]
pub use rs_launch_blueprint_core::{
    CONFIG_FILE_NAME, CRASH_LOG_FILE_NAME, CREDENTIALS_FILE_NAME, ColorPreference,
    ConfigDiscoveryInputs, ConfigFile, ConfigOverrides, ConfigSource, ConfigTier, ConfigWarning,
    ConfigWarningKind, ExplicitOrigin, FileCredentialStore, FileLogFormat, LOG_FILE_NAME,
    LoadedConfig, LogLevel, LoggingConfig, MERGE_STRATEGY_DOC, OutputConfig, OutputFormat,
    PRECEDENCE_CHAIN_DOC, PROJECT_CONFIG_DIR, PathRoots, Paths, TOOL_NAME, UnvalidatedConfig,
    ValidConfig, ValidationIssue, ValidationReport, WRITABLE_KEYS, discover_config_sources,
    discover_project_config_file, discover_system_config_files, load_config, read_config_file_key,
    set_config_value, validate_config_assignment,
};

#[cfg(all(doctest, feature = "http", feature = "config"))]
#[doc = include_str!("../README.md")]
#[expect(dead_code, reason = "compile-tests README code blocks during doctest")]
struct RootReadmeDoctests;
