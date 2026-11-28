//! Typed configuration schema, enums, overrides, and typestate validation wrapper.

use std::fmt;
use std::num::NonZeroU32;
use std::path::PathBuf;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::config::validate::{self, is_prohibited_secret_key};
use crate::config::writer::WRITABLE_KEYS;
use crate::error::ConfigError;

/// Default human/machine output format (`[output].format`).
#[non_exhaustive]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum OutputFormat {
    /// Human-readable table output (default).
    #[default]
    Table,
    /// Machine-readable JSON output.
    Json,
    /// One resource name per line.
    Name,
    /// Markdown table output.
    Markdown,
}

impl OutputFormat {
    /// Canonical lowercase wire representation.
    #[must_use]
    pub const fn as_str(&self) -> &'static str {
        match self {
            Self::Table => "table",
            Self::Json => "json",
            Self::Name => "name",
            Self::Markdown => "markdown",
        }
    }
}

impl fmt::Display for OutputFormat {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl FromStr for OutputFormat {
    type Err = ConfigError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim().to_ascii_lowercase().as_str() {
            "table" => Ok(Self::Table),
            "json" => Ok(Self::Json),
            "name" => Ok(Self::Name),
            "markdown" => Ok(Self::Markdown),
            _ => Err(ConfigError::InvalidValue {
                path: None,
                key: "output.format".to_owned(),
                detail: format!("expected one of: table, json, name, markdown (got '{s}')"),
            }),
        }
    }
}

/// Terminal color policy (`[output].color`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ColorPreference {
    /// Enable color when stderr/stdout is a TTY and `NO_COLOR` is unset (default).
    #[default]
    Auto,
    /// Force ANSI color output.
    Always,
    /// Disable ANSI color output.
    Never,
}

impl ColorPreference {
    /// Canonical lowercase wire representation.
    #[must_use]
    pub const fn as_str(&self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Always => "always",
            Self::Never => "never",
        }
    }
}

impl fmt::Display for ColorPreference {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl FromStr for ColorPreference {
    type Err = ConfigError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim().to_ascii_lowercase().as_str() {
            "auto" => Ok(Self::Auto),
            "always" => Ok(Self::Always),
            "never" => Ok(Self::Never),
            _ => Err(ConfigError::InvalidValue {
                path: None,
                key: "output.color".to_owned(),
                detail: format!("expected one of: auto, always, never (got '{s}')"),
            }),
        }
    }
}

/// Diagnostic log level (`[logging].level`, `[logging].file-level`).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[serde(rename_all = "lowercase")]
pub enum LogLevel {
    /// Disable all diagnostic logging.
    Off,
    /// Errors only.
    Error,
    /// Warnings and errors (default baseline).
    #[default]
    Warn,
    /// Informational operational milestones and above.
    Info,
    /// Detailed debugging diagnostics and above.
    Debug,
    /// Verbose trace-level diagnostics and above.
    Trace,
}

impl LogLevel {
    /// Canonical lowercase wire representation.
    #[must_use]
    pub const fn as_str(&self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::Error => "error",
            Self::Warn => "warn",
            Self::Info => "info",
            Self::Debug => "debug",
            Self::Trace => "trace",
        }
    }
}

impl fmt::Display for LogLevel {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl FromStr for LogLevel {
    type Err = ConfigError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim().to_ascii_lowercase().as_str() {
            "off" => Ok(Self::Off),
            "error" => Ok(Self::Error),
            "warn" | "warning" => Ok(Self::Warn),
            "info" => Ok(Self::Info),
            "debug" => Ok(Self::Debug),
            "trace" => Ok(Self::Trace),
            _ => Err(ConfigError::InvalidValue {
                path: None,
                key: "logging.level".to_owned(),
                detail: format!(
                    "expected one of: off, error, warn, info, debug, trace (got '{s}')"
                ),
            }),
        }
    }
}

/// File sink serialization format (`[logging].file-format`).
#[non_exhaustive]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum FileLogFormat {
    /// Plain ANSI-free human-readable text lines (default).
    #[default]
    Text,
    /// Newline-delimited structured JSON objects.
    Json,
}

impl FileLogFormat {
    /// Canonical lowercase wire representation.
    #[must_use]
    pub const fn as_str(&self) -> &'static str {
        match self {
            Self::Text => "text",
            Self::Json => "json",
        }
    }
}

impl fmt::Display for FileLogFormat {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl FromStr for FileLogFormat {
    type Err = ConfigError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim().to_ascii_lowercase().as_str() {
            "text" => Ok(Self::Text),
            "json" => Ok(Self::Json),
            _ => Err(ConfigError::InvalidValue {
                path: None,
                key: "logging.file-format".to_owned(),
                detail: format!("expected one of: text, json (got '{s}')"),
            }),
        }
    }
}

/// `[output]` configuration section.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct OutputConfig {
    /// Default output format.
    pub format: OutputFormat,
    /// Color preference.
    pub color: ColorPreference,
    /// Optional positive cap on list results.
    pub limit: Option<NonZeroU32>,
}

/// `[logging]` configuration section.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct LoggingConfig {
    /// Default console diagnostic log level.
    pub level: LogLevel,
    /// Optional rotating file log destination.
    pub file: Option<PathBuf>,
    /// File sink format (`text` or `json`).
    #[serde(rename = "file-format")]
    pub file_format: FileLogFormat,
    /// Optional independent file sink diagnostic level.
    #[serde(rename = "file-level")]
    pub file_level: Option<LogLevel>,
}

/// Top-level typed configuration document.
///
/// Deliberately contains no `token` or secret field and uses no `#[serde(flatten)]`.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct ConfigFile {
    /// `[output]` settings.
    pub output: OutputConfig,
    /// `[logging]` settings.
    pub logging: LoggingConfig,
}

/// Sparse overrides applied from environment variables or command-line flags.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
pub struct ConfigOverrides {
    /// Override for `[output].format`.
    pub output_format: Option<OutputFormat>,
    /// Override for `[output].color`.
    pub output_color: Option<ColorPreference>,
    /// Override for `[output].limit`.
    pub output_limit: Option<NonZeroU32>,
    /// Override for `[logging].level`.
    pub logging_level: Option<LogLevel>,
    /// Override for `[logging].file`.
    pub logging_file: Option<PathBuf>,
    /// Override for `[logging].file-format`.
    pub logging_file_format: Option<FileLogFormat>,
    /// Override for `[logging].file-level`.
    pub logging_file_level: Option<LogLevel>,
}

/// Unvalidated TOML configuration table prior to schema validation.
#[derive(Debug, Clone, PartialEq)]
pub struct UnvalidatedConfig {
    table: toml::Table,
}

impl UnvalidatedConfig {
    /// Wrap a parsed `toml::Table` for schema validation inside the config subsystem.
    #[must_use]
    pub(crate) const fn from_table(table: toml::Table) -> Self {
        Self { table }
    }

    /// Parse a raw TOML string into an [`UnvalidatedConfig`].
    ///
    /// # Errors
    ///
    /// Returns [`ConfigError::Unparsable`] if `raw` is not a valid TOML document.
    pub fn parse_str(raw: &str) -> Result<Self, ConfigError> {
        let table: toml::Table = toml::from_str(raw).map_err(|err| ConfigError::Unparsable {
            path: PathBuf::from("<memory>"),
            detail: err.message().to_owned(),
            span: err.span(),
            source: Some(Box::new(err)),
        })?;
        Ok(Self { table })
    }

    /// Return `true` if `key` (top-level or dotted section path, e.g. `"output"` or
    /// `"output.format"`) is present in the parsed document.
    #[must_use]
    pub fn has_key(&self, key: &str) -> bool {
        let mut segments = key.split('.');
        let Some(first) = segments.next() else {
            return false;
        };
        let Some(mut current) = self.table.get(first) else {
            return false;
        };
        for seg in segments {
            let Some(next) = current.as_table().and_then(|t| t.get(seg)) else {
                return false;
            };
            current = next;
        }
        true
    }

    /// Validate every key in deterministic sorted order, collecting all issues and unknown keys.
    #[must_use]
    pub fn validate(self) -> ValidationReport {
        validate::validate_table(&self.table)
    }
}

impl FromStr for UnvalidatedConfig {
    type Err = ConfigError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        Self::parse_str(s)
    }
}

/// Validated configuration guaranteed to have passed schema validation.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
pub struct ValidConfig {
    inner: ConfigFile,
}

impl ValidConfig {
    /// Construct a [`ValidConfig`] holding built-in defaults.
    #[must_use]
    pub fn defaults() -> Self {
        Self::default()
    }

    /// Construct from a validated [`ConfigFile`] inside the config subsystem.
    pub(crate) const fn from_validated(inner: ConfigFile) -> Self {
        Self { inner }
    }

    /// Borrow the underlying typed [`ConfigFile`].
    #[must_use]
    pub const fn as_config(&self) -> &ConfigFile {
        &self.inner
    }

    /// Consume the wrapper and return the owned [`ConfigFile`].
    #[must_use]
    pub fn into_inner(self) -> ConfigFile {
        self.inner
    }

    /// Read a schema-checked dotted configuration key (for example, `"output.format"`).
    ///
    /// Returns `Ok(None)` for optional keys that are unset (such as `"output.limit"` or
    /// `"logging.file"`).
    ///
    /// # Errors
    ///
    /// Returns [`ConfigError::ProhibitedSecretChannel`] if `key` names a secret channel, or
    /// [`ConfigError::UnknownKey`] if `key` is not in [`WRITABLE_KEYS`].
    pub fn value(&self, key: &str) -> Result<Option<String>, ConfigError> {
        if is_prohibited_secret_key(key) {
            return Err(ConfigError::ProhibitedSecretChannel {
                key: key.to_owned(),
            });
        }
        let cfg = &self.inner;
        match key {
            "output.format" => Ok(Some(cfg.output.format.as_str().to_owned())),
            "output.color" => Ok(Some(cfg.output.color.as_str().to_owned())),
            "output.limit" => Ok(cfg.output.limit.map(|n| n.to_string())),
            "logging.level" => Ok(Some(cfg.logging.level.as_str().to_owned())),
            "logging.file" => Ok(cfg
                .logging
                .file
                .as_ref()
                .map(|p| p.to_string_lossy().into_owned())),
            "logging.file-format" => Ok(Some(cfg.logging.file_format.as_str().to_owned())),
            "logging.file-level" => Ok(cfg.logging.file_level.map(|l| l.as_str().to_owned())),
            _ => Err(ConfigError::UnknownKey {
                key: key.to_owned(),
                valid_keys: WRITABLE_KEYS.to_vec(),
            }),
        }
    }

    /// Return a new [`ValidConfig`] with any `Some` fields in `overrides` applied on top.
    #[must_use]
    pub fn apply_overrides(&self, overrides: &ConfigOverrides) -> Self {
        let mut next = self.inner.clone();
        if let Some(format) = overrides.output_format {
            next.output.format = format;
        }
        if let Some(color) = overrides.output_color {
            next.output.color = color;
        }
        if let Some(limit) = overrides.output_limit {
            next.output.limit = Some(limit);
        }
        if let Some(level) = overrides.logging_level {
            next.logging.level = level;
        }
        if let Some(file) = &overrides.logging_file {
            next.logging.file = Some(file.clone());
        }
        if let Some(file_format) = overrides.logging_file_format {
            next.logging.file_format = file_format;
        }
        if let Some(file_level) = overrides.logging_file_level {
            next.logging.file_level = Some(file_level);
        }
        Self { inner: next }
    }
}

impl AsRef<ConfigFile> for ValidConfig {
    fn as_ref(&self) -> &ConfigFile {
        &self.inner
    }
}

impl From<ValidConfig> for ConfigFile {
    fn from(valid: ValidConfig) -> Self {
        valid.inner
    }
}

/// A single schema validation diagnostic anchored to a dotted TOML key path.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct ValidationIssue {
    /// Dotted configuration key path (for example, `"output.format"` or `"output"`).
    pub path: String,
    /// Diagnostic reason describing why the value failed validation.
    pub message: String,
}

impl fmt::Display for ValidationIssue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.path, self.message)
    }
}

/// Aggregated validation outcome produced by [`UnvalidatedConfig::validate`].
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct ValidationReport {
    /// Validated configuration with invalid leaves fallen back to defaults.
    pub config: ValidConfig,
    /// Schema issues in deterministic sorted key order.
    pub issues: Vec<ValidationIssue>,
    /// Unrecognized keys in deterministic sorted key order.
    pub unknown_keys: Vec<String>,
    /// Prohibited secret keys detected in the config table (values never captured).
    pub prohibited_secret_keys: Vec<String>,
}

impl ValidationReport {
    /// Return `true` if validation produced no issues, no unknown keys, and no secret keys.
    #[must_use]
    pub fn is_clean(&self) -> bool {
        self.issues.is_empty()
            && self.unknown_keys.is_empty()
            && self.prohibited_secret_keys.is_empty()
    }
}

#[cfg(test)]
mod tests {
    use std::error::Error as _;
    use std::str::FromStr;

    use super::{ConfigError, ConfigFile, OutputFormat, UnvalidatedConfig, ValidConfig};

    #[test]
    fn unvalidated_config_parses_inspects_keys_and_preserves_parse_source() {
        let parsed: UnvalidatedConfig = "[output]\nformat = \"json\"\n".parse().expect("parse");
        assert!(parsed.has_key("output"));
        assert!(parsed.has_key("output.format"));
        assert!(!parsed.has_key("output.missing"));
        assert!(!parsed.has_key("logging"));

        let err = UnvalidatedConfig::from_str("[broken").expect_err("invalid toml");
        assert!(matches!(err, ConfigError::Unparsable { .. }));
        assert!(err.source().is_some());

        let report = parsed.validate();
        assert!(report.is_clean());
        assert_eq!(report.config.as_ref().output.format, OutputFormat::Json);
        let owned: ConfigFile = report.config.into();
        assert_eq!(owned.output.format, OutputFormat::Json);
    }

    #[test]
    fn from_table_validates_non_table_sections_and_defaults() {
        let bad_section: toml::Table =
            toml::from_str("output = 5\nlogging = \"bad\"\n").expect("toml");
        let report = UnvalidatedConfig::from_table(bad_section).validate();
        assert_eq!(report.issues.len(), 2);
        assert_eq!(report.config, ValidConfig::default());
    }
}
