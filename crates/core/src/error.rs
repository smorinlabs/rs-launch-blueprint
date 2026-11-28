//! Error taxonomy, stable `RSLB###` error catalog, and typed library errors.
//!
//! Process exit codes and surface-specific error variants (such as CLI clipboard and prompt
//! interruptions) belong to front-end crates, keeping the core library transport- and
//! presentation-neutral.

use std::borrow::Cow;
use std::fmt;
use std::io;
use std::ops::Range;
use std::path::PathBuf;

#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Stable, append-only `error-contract/v1` error code catalog.
///
/// Wire tokens are produced exclusively by [`ErrorCode::as_str`] using explicit string literals,
/// never derived from variant names, `Debug`, or discriminants. New variants are only appended
/// to [`ErrorCode::ALL`].
#[non_exhaustive]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ErrorCode {
    /// `RSLB000` — unexpected or internal error.
    Unexpected,
    /// `RSLB101` — local I/O or unavailable resource error.
    Io,
    /// `RSLB102` — network transport failure (DNS/connect/timeout/TLS).
    Transport,
    /// `RSLB103` — remote API protocol/status/schema failure.
    RemoteApi,
    /// `RSLB104` — explicit configuration layer unreadable.
    ConfigUnreadable,
    /// `RSLB201` — invalid caller input or usage error.
    Usage,
    /// `RSLB202` — explicit configuration document unparsable.
    ConfigUnparsable,
    /// `RSLB203` — configuration value or key invalid.
    ConfigInvalid,
    /// `RSLB204` — secret supplied through a prohibited channel.
    ProhibitedSecretChannel,
    /// `RSLB205` — required non-auth input or consent unavailable.
    InputUnavailable,
    /// `RSLB301` — requested resource not found.
    NotFound,
    /// `RSLB401` — required credentials absent.
    CredentialsAbsent,
    /// `RSLB402` — credentials rejected by remote service.
    CredentialsRejected,
    /// `RSLB501` — conflict or precondition failed.
    Conflict,
    /// `RSLB901` — process interrupted by `SIGINT`.
    SigInt,
    /// `RSLB902` — process terminated by `SIGTERM`.
    SigTerm,
    /// `RSLB903` — interactive prompt interrupted by Ctrl-C.
    PromptInterrupted,
}

impl ErrorCode {
    /// Every registered [`ErrorCode`] variant in append-only registration order.
    pub const ALL: &'static [Self] = &[
        Self::Unexpected,
        Self::Io,
        Self::Transport,
        Self::RemoteApi,
        Self::ConfigUnreadable,
        Self::Usage,
        Self::ConfigUnparsable,
        Self::ConfigInvalid,
        Self::ProhibitedSecretChannel,
        Self::InputUnavailable,
        Self::NotFound,
        Self::CredentialsAbsent,
        Self::CredentialsRejected,
        Self::Conflict,
        Self::SigInt,
        Self::SigTerm,
        Self::PromptInterrupted,
    ];

    /// Return the stable wire code string (`RSLBddd`).
    #[must_use]
    pub const fn as_str(&self) -> &'static str {
        match self {
            Self::Unexpected => "RSLB000",
            Self::Io => "RSLB101",
            Self::Transport => "RSLB102",
            Self::RemoteApi => "RSLB103",
            Self::ConfigUnreadable => "RSLB104",
            Self::Usage => "RSLB201",
            Self::ConfigUnparsable => "RSLB202",
            Self::ConfigInvalid => "RSLB203",
            Self::ProhibitedSecretChannel => "RSLB204",
            Self::InputUnavailable => "RSLB205",
            Self::NotFound => "RSLB301",
            Self::CredentialsAbsent => "RSLB401",
            Self::CredentialsRejected => "RSLB402",
            Self::Conflict => "RSLB501",
            Self::SigInt => "RSLB901",
            Self::SigTerm => "RSLB902",
            Self::PromptInterrupted => "RSLB903",
        }
    }
}

impl fmt::Display for ErrorCode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// Transport and adapter error vocabulary.
///
/// Deliberately carries **no** `NotFound` variant: absence on a by-identity read is returned as
/// `Ok(None)` and translated to [`DomainError::NotFound`] by the application use case.
#[non_exhaustive]
#[derive(Debug, Error)]
pub enum PortError {
    /// Local I/O error inside an adapter (`RSLB101`).
    #[error("local I/O error: {source}")]
    Io {
        /// Underlying I/O error.
        #[source]
        source: io::Error,
    },
    /// Transport failure such as DNS, connect, timeout, or TLS error (`RSLB102`).
    #[error("transport failed: {source}")]
    Transport {
        /// Type-erased underlying transport cause so no HTTP-client type leaks into the core API.
        #[source]
        source: Box<dyn std::error::Error + Send + Sync + 'static>,
    },
    /// Remote API error: unexpected HTTP status or unparsable/drifted payload (`RSLB103`).
    #[error("remote API failure: {detail}")]
    RemoteApi {
        /// Sanitized human-readable summary of the upstream failure.
        detail: String,
        /// Optional underlying decode or protocol cause.
        #[source]
        source: Option<Box<dyn std::error::Error + Send + Sync + 'static>>,
    },
    /// Remote API rejected credentials (`401` / `403`, `RSLB402`).
    #[error("authentication rejected by remote API: {detail}")]
    Unauthorized {
        /// Sanitized explanation.
        detail: String,
        /// Optional underlying cause.
        #[source]
        source: Option<Box<dyn std::error::Error + Send + Sync + 'static>>,
    },
    /// Remote API reported a conflict or failed precondition (`409`, `RSLB501`).
    #[error("remote API conflict: {detail}")]
    Conflict {
        /// Sanitized conflict description.
        detail: String,
        /// Optional underlying cause.
        #[source]
        source: Option<Box<dyn std::error::Error + Send + Sync + 'static>>,
    },
    /// Adapter internal state is unavailable (e.g., poisoned lock, `RSLB101`).
    #[error("adapter unavailable: {detail}")]
    Unavailable {
        /// Description of the unavailable state.
        detail: String,
    },
}

impl PortError {
    /// Return the stable [`ErrorCode`] for this port error.
    #[must_use]
    pub const fn error_code(&self) -> ErrorCode {
        match self {
            Self::Io { .. } | Self::Unavailable { .. } => ErrorCode::Io,
            Self::Transport { .. } => ErrorCode::Transport,
            Self::RemoteApi { .. } => ErrorCode::RemoteApi,
            Self::Unauthorized { .. } => ErrorCode::CredentialsRejected,
            Self::Conflict { .. } => ErrorCode::Conflict,
        }
    }

    /// Return `true` if the failure is transient and typically safe to retry with backoff.
    #[must_use]
    pub const fn is_retryable(&self) -> bool {
        matches!(self, Self::Transport { .. } | Self::Unavailable { .. })
    }

    /// Return `true` if the remote API rejected credentials.
    #[must_use]
    pub const fn is_unauthorized(&self) -> bool {
        matches!(self, Self::Unauthorized { .. })
    }

    /// Return `true` if the remote API reported a conflict or failed precondition.
    #[must_use]
    pub const fn is_conflict(&self) -> bool {
        matches!(self, Self::Conflict { .. })
    }

    /// Optional actionable next step for error envelopes.
    #[must_use]
    pub fn hint(&self) -> Option<Cow<'_, str>> {
        match self {
            Self::Unauthorized { .. } => Some(Cow::Borrowed(
                "verify credentials or refresh your authentication token",
            )),
            Self::Transport { .. } => Some(Cow::Borrowed(
                "verify network connectivity and endpoint URL",
            )),
            Self::Io { .. }
            | Self::RemoteApi { .. }
            | Self::Conflict { .. }
            | Self::Unavailable { .. } => None,
        }
    }
}

/// Configuration read, parse, validation, and write errors.
#[non_exhaustive]
#[derive(Debug, Error)]
pub enum ConfigError {
    /// An explicitly specified configuration file could not be read (`RSLB104`).
    #[error("cannot read config file '{}': {source}", path.display())]
    Unreadable {
        /// Path that failed to open or read.
        path: PathBuf,
        /// Underlying filesystem I/O error.
        #[source]
        source: io::Error,
    },
    /// An explicitly specified or writable configuration file failed TOML parsing (`RSLB202`).
    #[error("invalid TOML in config file '{}': {detail}", path.display())]
    Unparsable {
        /// Path of the unparsable file.
        path: PathBuf,
        /// Parser diagnostic message.
        detail: String,
        /// Optional byte range of the offending token.
        span: Option<Range<usize>>,
        /// Optional underlying parser error.
        #[source]
        source: Option<Box<dyn std::error::Error + Send + Sync + 'static>>,
    },
    /// A configuration key's value violated schema constraints (`RSLB203`).
    #[error("invalid value for config key '{key}': {detail}")]
    InvalidValue {
        /// Optional path of the file containing the invalid value.
        path: Option<PathBuf>,
        /// Dotted configuration key name.
        key: String,
        /// Validation diagnostic message.
        detail: String,
    },
    /// An unknown configuration key was passed to a schema-checked operation (`RSLB203`).
    #[error("unknown config key '{key}'")]
    UnknownKey {
        /// Offending dotted key name.
        key: String,
        /// Allowed writable keys.
        valid_keys: Vec<&'static str>,
    },
    /// Caller attempted to write a secret into a layered configuration file (`RSLB204`).
    #[error("refusing to store secret key '{key}' in configuration file")]
    ProhibitedSecretChannel {
        /// Offending secret key name.
        key: String,
    },
    /// Writing the configuration file atomically failed (`RSLB101`).
    #[error("failed to write config file '{}': {source}", path.display())]
    WriteFailed {
        /// Target configuration file path.
        path: PathBuf,
        /// Underlying I/O error.
        #[source]
        source: io::Error,
    },
    /// The platform home directory could not be determined (`RSLB101`).
    #[error("cannot determine home directory: {source}")]
    HomeDirUnavailable {
        /// Underlying home-directory resolution error.
        #[source]
        source: Box<dyn std::error::Error + Send + Sync + 'static>,
    },
}

impl ConfigError {
    /// Return the stable [`ErrorCode`] for this configuration error.
    #[must_use]
    pub const fn error_code(&self) -> ErrorCode {
        match self {
            Self::Unreadable { .. } => ErrorCode::ConfigUnreadable,
            Self::Unparsable { .. } => ErrorCode::ConfigUnparsable,
            Self::InvalidValue { .. } | Self::UnknownKey { .. } => ErrorCode::ConfigInvalid,
            Self::ProhibitedSecretChannel { .. } => ErrorCode::ProhibitedSecretChannel,
            Self::WriteFailed { .. } | Self::HomeDirUnavailable { .. } => ErrorCode::Io,
        }
    }

    /// Optional actionable next step for error envelopes.
    #[must_use]
    pub fn hint(&self) -> Option<Cow<'_, str>> {
        match self {
            Self::ProhibitedSecretChannel { .. } => Some(Cow::Borrowed(
                "supply credentials via a token file, RSLBP_TOKEN, or a dedicated credential store",
            )),
            Self::UnknownKey { valid_keys, .. } if !valid_keys.is_empty() => Some(Cow::Owned(
                format!("settable keys: {}", valid_keys.join(", ")),
            )),
            Self::Unparsable { path, .. } => Some(Cow::Owned(format!(
                "fix the TOML syntax in '{}' or remove the file",
                path.display()
            ))),
            Self::HomeDirUnavailable { .. } => Some(Cow::Borrowed(
                "set HOME or XDG_CONFIG_HOME, or supply explicit directory roots",
            )),
            Self::Unreadable { .. }
            | Self::InvalidValue { .. }
            | Self::UnknownKey { .. }
            | Self::WriteFailed { .. } => None,
        }
    }
}

/// Credential storage and resolution errors.
#[non_exhaustive]
#[derive(Debug, Error)]
pub enum AuthError {
    /// Required credential is missing or empty (`RSLB401`).
    #[error("credentials absent: {detail}")]
    CredentialsAbsent {
        /// Explanation naming the missing credential source without revealing any secret.
        detail: String,
    },
    /// Local filesystem I/O failure while reading or writing credentials (`RSLB101`).
    #[error("credential file I/O error for '{}': {source}", path.display())]
    Io {
        /// Credential or token file path.
        path: PathBuf,
        /// Underlying filesystem I/O error.
        #[source]
        source: io::Error,
    },
    /// Credential backend (e.g., OS keychain) failed or is unavailable (`RSLB101`).
    #[error("credential store unavailable: {detail}")]
    StoreUnavailable {
        /// Sanitized backend error summary.
        detail: String,
        /// Optional underlying backend error.
        #[source]
        source: Option<Box<dyn std::error::Error + Send + Sync + 'static>>,
    },
}

impl AuthError {
    /// Return the stable [`ErrorCode`] for this auth error.
    #[must_use]
    pub const fn error_code(&self) -> ErrorCode {
        match self {
            Self::CredentialsAbsent { .. } => ErrorCode::CredentialsAbsent,
            Self::Io { .. } | Self::StoreUnavailable { .. } => ErrorCode::Io,
        }
    }

    /// Optional actionable next step.
    #[must_use]
    pub fn hint(&self) -> Option<Cow<'_, str>> {
        match self {
            Self::CredentialsAbsent { .. } => Some(Cow::Borrowed(
                "provide a token via a token file, RSLBP_TOKEN, or a dedicated credential store",
            )),
            Self::Io { .. } | Self::StoreUnavailable { .. } => None,
        }
    }
}

/// Top-level typed domain error returned by application services.
#[non_exhaustive]
#[derive(Debug, Error)]
pub enum DomainError {
    /// Requested resource was authoritatively absent (`RSLB301`).
    #[error("{kind} '{id}' not found")]
    NotFound {
        /// Resource kind (e.g., `"project"`).
        kind: &'static str,
        /// Offending resource identifier.
        id: String,
    },
    /// Driven-I/O port failure, preserving the underlying `source()` chain.
    #[error(transparent)]
    Port(#[from] PortError),
    /// Configuration loading or mutation error.
    #[error(transparent)]
    Config(#[from] ConfigError),
    /// Authentication or credential-resolution error.
    #[error(transparent)]
    Auth(#[from] AuthError),
    /// Invalid caller input or domain usage error (`RSLB201`).
    #[error("{message}")]
    Usage {
        /// Human-readable error message.
        message: String,
        /// Optional remediation hint.
        hint: Option<String>,
    },
    /// Required non-auth input or confirmation unavailable (`RSLB205`).
    #[error("{message}")]
    InputUnavailable {
        /// Human-readable error message.
        message: String,
        /// Optional remediation hint.
        hint: Option<String>,
    },
    /// Resource or file conflict / precondition failed (`RSLB501`).
    #[error("{message}")]
    Conflict {
        /// Human-readable error message.
        message: String,
        /// Optional remediation hint.
        hint: Option<String>,
    },
}

impl DomainError {
    /// Return the stable [`ErrorCode`] for this domain error.
    #[must_use]
    pub const fn error_code(&self) -> ErrorCode {
        match self {
            Self::NotFound { .. } => ErrorCode::NotFound,
            Self::Port(err) => err.error_code(),
            Self::Config(err) => err.error_code(),
            Self::Auth(err) => err.error_code(),
            Self::Usage { .. } => ErrorCode::Usage,
            Self::InputUnavailable { .. } => ErrorCode::InputUnavailable,
            Self::Conflict { .. } => ErrorCode::Conflict,
        }
    }

    /// Return `true` when the error represents an authoritatively absent resource.
    #[must_use]
    pub const fn is_not_found(&self) -> bool {
        matches!(self, Self::NotFound { .. })
    }

    /// Return `true` when the failure is transient and typically safe to retry with backoff.
    #[must_use]
    pub const fn is_retryable(&self) -> bool {
        matches!(self, Self::Port(err) if err.is_retryable())
    }

    /// Return `true` when the failure was caused by missing, invalid, or rejected credentials.
    #[must_use]
    pub const fn is_auth(&self) -> bool {
        matches!(
            self,
            Self::Auth(_) | Self::Port(PortError::Unauthorized { .. })
        )
    }

    /// Return `true` when the failure originated in configuration loading or mutation.
    #[must_use]
    pub const fn is_config(&self) -> bool {
        matches!(self, Self::Config(_))
    }

    /// Return `true` when the caller supplied invalid input or lacked required input.
    #[must_use]
    pub const fn is_usage(&self) -> bool {
        matches!(self, Self::Usage { .. } | Self::InputUnavailable { .. })
    }

    /// Return `true` when the operation failed due to a conflict or unmet precondition.
    #[must_use]
    pub const fn is_conflict(&self) -> bool {
        matches!(
            self,
            Self::Conflict { .. } | Self::Port(PortError::Conflict { .. })
        )
    }

    /// Return an optional structured hint naming a concrete next step.
    #[must_use]
    pub fn hint(&self) -> Option<Cow<'_, str>> {
        match self {
            Self::NotFound { .. } => None,
            Self::Port(err) => err.hint(),
            Self::Config(err) => err.hint(),
            Self::Auth(err) => err.hint(),
            Self::Usage { hint, .. }
            | Self::InputUnavailable { hint, .. }
            | Self::Conflict { hint, .. } => hint.as_deref().map(Cow::Borrowed),
        }
    }

    /// Build the canonical `error-contract/v1` error envelope for this error.
    #[must_use]
    pub fn to_envelope(&self) -> ErrorEnvelope {
        ErrorEnvelope::new(
            self.error_code(),
            self.to_string(),
            self.hint().map(Cow::into_owned),
        )
    }
}

/// Inner payload of [`ErrorEnvelope`] (`{"code","message","hint"?}`).
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct ErrorBody {
    /// Stable `RSLBddd` error code token.
    pub code: String,
    /// Human-readable error message.
    pub message: String,
    /// Optional structured next-step hint, omitted (never `null`) when absent.
    #[cfg_attr(feature = "serde", serde(skip_serializing_if = "Option::is_none"))]
    pub hint: Option<String>,
}

/// Machine-readable error envelope defined by `error-contract/v1`.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct ErrorEnvelope {
    /// Nested error object (`{"error": { ... }}`).
    pub error: ErrorBody,
}

impl ErrorEnvelope {
    /// Construct a new [`ErrorEnvelope`] from a stable [`ErrorCode`], message, and optional hint.
    #[must_use]
    pub fn new(code: ErrorCode, message: impl Into<String>, hint: Option<String>) -> Self {
        Self {
            error: ErrorBody {
                code: code.as_str().to_owned(),
                message: message.into(),
                hint,
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use std::error::Error as _;
    use std::io;

    use super::{AuthError, ConfigError, DomainError, ErrorCode, PortError};

    #[test]
    fn predicates_classify_domain_and_port_errors() {
        let not_found = DomainError::NotFound {
            kind: "project",
            id: "missing".to_owned(),
        };
        assert!(not_found.is_not_found());
        assert!(!not_found.is_retryable());
        assert!(!not_found.is_auth());

        let transport = PortError::Transport {
            source: Box::new(io::Error::new(io::ErrorKind::TimedOut, "timeout")),
        };
        assert!(transport.is_retryable());
        assert!(!transport.is_unauthorized());
        assert!(!transport.is_conflict());
        let domain_transport = DomainError::from(transport);
        assert!(domain_transport.is_retryable());

        let unauth = PortError::Unauthorized {
            detail: "bad token".to_owned(),
            source: None,
        };
        assert!(unauth.is_unauthorized());
        assert!(DomainError::from(unauth).is_auth());

        let conflict = PortError::Conflict {
            detail: "dup".to_owned(),
            source: None,
        };
        assert!(conflict.is_conflict());
        assert!(DomainError::from(conflict).is_conflict());

        let home_err = ConfigError::HomeDirUnavailable {
            source: Box::new(io::Error::new(io::ErrorKind::NotFound, "no home")),
        };
        assert_eq!(home_err.error_code(), ErrorCode::Io);
        assert!(home_err.hint().is_some());
        assert!(home_err.source().is_some());
        assert!(DomainError::from(home_err).is_config());

        let auth_err = AuthError::CredentialsAbsent {
            detail: "missing".to_owned(),
        };
        assert!(DomainError::from(auth_err).is_auth());

        let usage = DomainError::Usage {
            message: "bad".to_owned(),
            hint: None,
        };
        assert!(usage.is_usage());

        let domain_conflict = DomainError::Conflict {
            message: "exists".to_owned(),
            hint: None,
        };
        assert!(domain_conflict.is_conflict());
    }
}
