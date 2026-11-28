//! Public library API contract tests verifying Rust API Guidelines invariants across
//! `--no-default-features`, default features, and `--all-features`.
//!
//! Guards:
//! - Compile-time `Send + Sync + Unpin` auto-traits on every public library type (`C-SEND-SYNC`)
//! - `std::error::Error + Send + Sync + 'static` and compact stack size (`<= 128` bytes) on errors
//! - Unconditional `Debug` (including `ErasedProjectsService`) and redacting `Debug` on secrets
//! - Semantic error predicates, `#[source]` preservation, fluent builders, `Display`, and `Hash`

use std::collections::HashSet;
use std::error::Error as StdError;
use std::fmt::Debug;
use std::mem::size_of;
use std::num::NonZeroU32;
use std::path::Path;

use rs_launch_blueprint::{
    AuthError, Check, CheckStatus, ConfigError, CreateProjectInput, CredentialWarning,
    CredentialWarningKind, Diagnostics, DiagnosticsContext, DomainError, ErasedProjectsService,
    ErrorBody, ErrorCode, ErrorEnvelope, InMemoryCredentialStore, InMemoryProjectsPort,
    PermissionCheck, PortCall, PortError, Project, ProjectQuery, ProjectsService, RecordingPort,
    ResolvedToken, Token, TokenResolution, TokenResolutionInputs, TokenSource, WorkspaceInfo,
    in_memory_service, workspace_info,
};

fn assert_send_sync_unpin<T: Send + Sync + Unpin>() {}
fn assert_error_bounds<T: StdError + Send + Sync + 'static>() {}
fn assert_debug<T: Debug>() {}

#[test]
fn public_types_satisfy_auto_traits_and_debug_bounds() {
    assert_send_sync_unpin::<WorkspaceInfo>();
    assert_send_sync_unpin::<Project>();
    assert_send_sync_unpin::<ProjectQuery>();
    assert_send_sync_unpin::<CreateProjectInput>();
    assert_send_sync_unpin::<CheckStatus>();
    assert_send_sync_unpin::<Check>();
    assert_send_sync_unpin::<Diagnostics>();
    assert_send_sync_unpin::<DiagnosticsContext<'static>>();
    assert_send_sync_unpin::<ErrorCode>();
    assert_send_sync_unpin::<ErrorBody>();
    assert_send_sync_unpin::<ErrorEnvelope>();
    assert_send_sync_unpin::<PortError>();
    assert_send_sync_unpin::<ConfigError>();
    assert_send_sync_unpin::<AuthError>();
    assert_send_sync_unpin::<DomainError>();
    assert_send_sync_unpin::<InMemoryProjectsPort>();
    assert_send_sync_unpin::<PortCall>();
    assert_send_sync_unpin::<RecordingPort<InMemoryProjectsPort>>();
    assert_send_sync_unpin::<ProjectsService<InMemoryProjectsPort>>();
    assert_send_sync_unpin::<ErasedProjectsService>();
    assert_send_sync_unpin::<Token>();
    assert_send_sync_unpin::<TokenSource>();
    assert_send_sync_unpin::<ResolvedToken>();
    assert_send_sync_unpin::<CredentialWarningKind>();
    assert_send_sync_unpin::<CredentialWarning>();
    assert_send_sync_unpin::<TokenResolution>();
    assert_send_sync_unpin::<TokenResolutionInputs<'static>>();
    assert_send_sync_unpin::<PermissionCheck>();
    assert_send_sync_unpin::<InMemoryCredentialStore>();

    assert_error_bounds::<PortError>();
    assert_error_bounds::<ConfigError>();
    assert_error_bounds::<AuthError>();
    assert_error_bounds::<DomainError>();

    assert_debug::<ErasedProjectsService>();
    assert_debug::<TokenResolutionInputs<'_>>();

    #[cfg(feature = "config")]
    {
        use rs_launch_blueprint::{
            ColorPreference, ConfigDiscoveryInputs, ConfigFile, ConfigOverrides, ConfigSource,
            ConfigTier, ConfigWarning, ConfigWarningKind, ExplicitOrigin, FileCredentialStore,
            FileLogFormat, LoadedConfig, LogLevel, LoggingConfig, OutputConfig, OutputFormat,
            PathRoots, Paths, UnvalidatedConfig, ValidConfig, ValidationIssue, ValidationReport,
        };
        assert_send_sync_unpin::<PathRoots>();
        assert_send_sync_unpin::<Paths>();
        assert_send_sync_unpin::<ExplicitOrigin>();
        assert_send_sync_unpin::<ConfigTier>();
        assert_send_sync_unpin::<ConfigSource>();
        assert_send_sync_unpin::<ConfigDiscoveryInputs<'static>>();
        assert_send_sync_unpin::<ConfigWarningKind>();
        assert_send_sync_unpin::<ConfigWarning>();
        assert_send_sync_unpin::<LoadedConfig>();
        assert_send_sync_unpin::<OutputFormat>();
        assert_send_sync_unpin::<ColorPreference>();
        assert_send_sync_unpin::<LogLevel>();
        assert_send_sync_unpin::<FileLogFormat>();
        assert_send_sync_unpin::<OutputConfig>();
        assert_send_sync_unpin::<LoggingConfig>();
        assert_send_sync_unpin::<ConfigFile>();
        assert_send_sync_unpin::<ConfigOverrides>();
        assert_send_sync_unpin::<UnvalidatedConfig>();
        assert_send_sync_unpin::<ValidConfig>();
        assert_send_sync_unpin::<ValidationIssue>();
        assert_send_sync_unpin::<ValidationReport>();
        assert_send_sync_unpin::<FileCredentialStore>();
    }

    #[cfg(feature = "http")]
    {
        use rs_launch_blueprint::HttpProjectsPort;
        assert_send_sync_unpin::<HttpProjectsPort>();
        assert_debug::<HttpProjectsPort>();
    }

    #[cfg(feature = "keychain")]
    {
        use rs_launch_blueprint::KeychainCredentialStore;
        assert_send_sync_unpin::<KeychainCredentialStore>();
        assert_debug::<KeychainCredentialStore>();
    }
}

#[test]
fn error_types_stay_compact_on_the_stack() {
    assert!(
        size_of::<DomainError>() <= 128,
        "DomainError grew to {} bytes (> 128 byte Result budget)",
        size_of::<DomainError>()
    );
    assert!(
        size_of::<PortError>() <= 128,
        "PortError grew to {} bytes",
        size_of::<PortError>()
    );
    assert!(
        size_of::<ConfigError>() <= 128,
        "ConfigError grew to {} bytes",
        size_of::<ConfigError>()
    );
    assert!(
        size_of::<AuthError>() <= 128,
        "AuthError grew to {} bytes",
        size_of::<AuthError>()
    );
}

#[test]
fn secret_debug_redaction_and_erased_service_debug() {
    let store = InMemoryCredentialStore::new();
    let inputs = TokenResolutionInputs {
        token_file: Some(Path::new("/tmp/secret.tok")),
        stdin_token: Some("sk_live_stdin_must_not_appear"),
        env_token: Some("sk_live_env_must_not_appear"),
        store: Some(&store),
    };
    let dbg = format!("{inputs:?}");
    assert!(!dbg.contains("sk_live_stdin_must_not_appear"));
    assert!(!dbg.contains("sk_live_env_must_not_appear"));
    assert!(dbg.contains("<redacted>"));

    let service = in_memory_service([]);
    let svc_dbg = format!("{service:?}");
    assert!(svc_dbg.contains("ProjectsService"));
}

#[test]
fn fluent_builders_conversions_display_hash_and_predicates_work() {
    let info = workspace_info();
    assert_eq!(
        info.to_string(),
        format!("{} {}", info.package, info.version)
    );
    assert_eq!(CheckStatus::Ok.to_string(), "ok");
    assert_eq!(CheckStatus::Warn.to_string(), "warn");
    assert_eq!(CheckStatus::Error.to_string(), "error");
    assert!(Diagnostics::draining().has_error());

    let spy: RecordingPort<InMemoryProjectsPort> = RecordingPort::default();
    let service: ProjectsService<_> = ProjectsService::from(spy);
    let created = service
        .create_project(&CreateProjectInput::new("Alpha").with_workspace("eng"))
        .expect("create");
    let query = ProjectQuery::new()
        .with_workspace("eng")
        .with_limit(NonZeroU32::new(5).expect("non-zero"));
    let listed = service.list_projects(&query).expect("list");
    assert_eq!(listed, vec![created.clone()]);

    let mut set = HashSet::new();
    assert!(set.insert(created.clone()));
    assert!(!set.insert(created.clone()));

    let err = service
        .get_project("missing-id")
        .expect_err("absent project must fail");
    assert!(err.is_not_found());
    assert!(!err.is_retryable());
    assert!(!err.is_auth());

    let inner_spy = service.into_inner();
    assert_eq!(inner_spy.calls().len(), 3);
}

#[cfg(feature = "config")]
#[test]
fn config_ergonomics_and_parse_error_source_work() {
    use std::str::FromStr;

    use rs_launch_blueprint::{ConfigFile, PathRoots, Paths, UnvalidatedConfig, ValidConfig};

    let paths = Paths::from_roots(PathRoots::under("/tmp/rslbp-api-contract"));
    assert_eq!(
        paths.config_dir(),
        Path::new("/tmp/rslbp-api-contract/config/rslbp")
    );

    let parsed = UnvalidatedConfig::from_str("[output]\nformat = \"json\"\n").expect("parse");
    assert!(parsed.has_key("output"));
    assert!(parsed.has_key("output.format"));
    assert!(!parsed.has_key("logging.level"));

    let report = parsed.validate();
    assert!(report.is_clean());
    assert_eq!(
        report
            .config
            .value("output.format")
            .expect("value")
            .as_deref(),
        Some("json")
    );
    let as_ref: &ConfigFile = report.config.as_ref();
    assert_eq!(as_ref.output.format.as_str(), "json");
    let owned: ConfigFile = report.config.into();
    assert_eq!(owned.output.format.as_str(), "json");
    assert_eq!(ValidConfig::default(), ValidConfig::defaults());

    let parse_err = UnvalidatedConfig::parse_str("[broken").expect_err("invalid toml");
    assert!(parse_err.source().is_some());
    assert!(DomainError::from(parse_err).is_config());
}
