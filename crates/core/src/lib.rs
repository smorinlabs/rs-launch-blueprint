//! Core domain library crate for `rs-launch-blueprint`.
//!
//! All internal modules are private and re-exported through the curated crate root.
//! `rs-launch-blueprint-core` is strictly transport-, CLI-, web-, and async-runtime-agnostic:
//! it carries zero dependencies on `tokio`, `axum`, `clap`, `anyhow`, `arboard`, `ureq`,
//! `tracing-subscriber`, or OS keyring crates.
//!
//! # Feature flags
//!
//! - `serde` *(default)*: enables `serde::Serialize` / `serde::Deserialize` derives on domain
//!   models, error envelopes, and diagnostics types.
//! - `config` *(default; implies `serde`)*: XDG path discovery (`Paths`, `PathRoots`), layered
//!   TOML configuration loading and decor-preserving editing, and file-backed
//!   `FileCredentialStore`. Disable with `default-features = false` for a minimal pure-domain
//!   dependency graph.
//! - `mock`: enables `mockall`-generated `MockProjectsPort` for unit testing.
//! - `test-util`: alias for `mock` following Rust ecosystem conventions.
//!
//! # Runtime and blocking I/O
//!
//! All APIs in this crate are synchronous. Callers executing inside an async runtime (such as
//! `tokio`) should run filesystem-backed operations (`load_config`, `set_config_value`,
//! `resolve_token`, `FileCredentialStore`) on a blocking thread pool (for example,
//! `tokio::task::spawn_blocking`).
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
//! use rs_launch_blueprint_core::{
//!     CORE_NAME, InMemoryProjectsPort, Project, ProjectQuery, ProjectsService, WorkspaceInfo,
//! };
//!
//! # fn main() -> Result<(), rs_launch_blueprint_core::DomainError> {
//! let info = WorkspaceInfo::new("rs-launch-blueprint", "0.1.0");
//! assert_eq!(CORE_NAME, "rs-launch-blueprint-core");
//! assert_eq!(info.package, "rs-launch-blueprint");
//!
//! let port = InMemoryProjectsPort::with_projects([Project {
//!     id: "1".to_owned(),
//!     name: "Demo".to_owned(),
//!     workspace: None,
//! }]);
//! let service = ProjectsService::new(port);
//! assert_eq!(service.list_projects(&ProjectQuery::default())?.len(), 1);
//! # Ok(())
//! # }
//! ```
//!
//! Internal modules cannot be imported directly by external consumers:
//!
//! ```compile_fail,E0603
//! use rs_launch_blueprint_core::metadata::WorkspaceInfo;
//! let _ = WorkspaceInfo::new("a", "0.1.0");
//! ```
//!
//! ```compile_fail,E0603
//! use rs_launch_blueprint_core::ports::ProjectsPort;
//! ```
//!
//! Incomplete implementations of [`ProjectsPort`] fail at compile time:
//!
//! ```compile_fail,E0046
//! use rs_launch_blueprint_core::{PortError, Project, ProjectQuery, ProjectsPort};
//!
//! struct Incomplete;
//! impl ProjectsPort for Incomplete {
//!     fn list(&self, _query: &ProjectQuery) -> Result<Vec<Project>, PortError> {
//!         Ok(Vec::new())
//!     }
//! }
//! ```

#![cfg_attr(docsrs, feature(doc_cfg))]
#![cfg_attr(not(test), deny(clippy::print_stdout, clippy::print_stderr))]

#[cfg(feature = "config")]
mod config;
mod diagnostics;
mod error;
mod metadata;
mod models;
#[cfg(feature = "config")]
mod paths;
mod ports;
mod secrets;
mod service;

#[cfg(feature = "config")]
#[cfg_attr(docsrs, doc(cfg(feature = "config")))]
pub use config::{
    ColorPreference, ConfigDiscoveryInputs, ConfigFile, ConfigOverrides, ConfigSource, ConfigTier,
    ConfigWarning, ConfigWarningKind, ExplicitOrigin, FileLogFormat, LoadedConfig, LogLevel,
    LoggingConfig, MERGE_STRATEGY_DOC, OutputConfig, OutputFormat, PRECEDENCE_CHAIN_DOC,
    UnvalidatedConfig, ValidConfig, ValidationIssue, ValidationReport, WRITABLE_KEYS,
    discover_config_sources, discover_project_config_file, discover_system_config_files,
    load_config, read_config_file_key, set_config_value, validate_config_assignment,
};
pub use diagnostics::{Check, CheckStatus, Diagnostics, DiagnosticsContext, run_diagnostics};
pub use error::{
    AuthError, ConfigError, DomainError, ErrorBody, ErrorCode, ErrorEnvelope, PortError,
};
pub use metadata::{CORE_NAME, VERSION, WorkspaceInfo};
pub use models::{CreateProjectInput, DEFAULT_PROJECT_LIMIT, Project, ProjectQuery};
#[cfg(feature = "config")]
#[cfg_attr(docsrs, doc(cfg(feature = "config")))]
pub use paths::{
    CONFIG_FILE_NAME, CRASH_LOG_FILE_NAME, CREDENTIALS_FILE_NAME, LOG_FILE_NAME,
    PROJECT_CONFIG_DIR, PathRoots, Paths, TOOL_NAME,
};
#[cfg(feature = "mock")]
#[cfg_attr(docsrs, doc(cfg(feature = "mock")))]
pub use ports::MockProjectsPort;
pub use ports::{
    InMemoryProjectsPort, PortCall, ProjectsPort, RecordingPort, assert_projects_port_contract,
};
#[cfg(feature = "config")]
#[cfg_attr(docsrs, doc(cfg(feature = "config")))]
pub use secrets::FileCredentialStore;
pub use secrets::{
    CredentialStore, CredentialWarning, CredentialWarningKind, InMemoryCredentialStore,
    PermissionCheck, ResolvedToken, TOKEN_ENV_VAR, Token, TokenResolution, TokenResolutionInputs,
    TokenSource, inspect_file_permissions, resolve_token,
};
pub use service::{ErasedProjectsService, ProjectsService};

#[cfg(doctest)]
#[doc = include_str!("../README.md")]
#[expect(dead_code, reason = "compile-tests README code blocks during doctest")]
struct CoreReadmeDoctests;
