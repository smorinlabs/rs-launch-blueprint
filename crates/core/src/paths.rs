//! XDG-compliant per-user directory resolution.
//!
//! Resolves the four per-user directory kinds (config, data, state, cache) once using XDG
//! conventions on Linux and macOS (and platform defaults on Windows), namespaced under
//! [`TOOL_NAME`] (`rslbp`).
//!
//! Resolution is completely pure: it never creates directories or touches the filesystem.

use std::path::{Path, PathBuf};

use etcetera::base_strategy::{BaseStrategy, choose_base_strategy};

use crate::error::ConfigError;

/// Single namespace segment under every XDG base directory.
pub const TOOL_NAME: &str = "rslbp";

/// Canonical configuration filename across system, user, and project tiers.
pub const CONFIG_FILE_NAME: &str = "rslbp_config.toml";

/// Project-local configuration directory walked upward from the working directory.
pub const PROJECT_CONFIG_DIR: &str = ".rslbp";

/// Dedicated stored-credentials filename under [`Paths::state_dir`].
pub const CREDENTIALS_FILE_NAME: &str = "credentials.toml";

/// Default rotating log filename under [`Paths::state_dir`].
pub const LOG_FILE_NAME: &str = "rslbp.log";

/// Default crash-record filename under [`Paths::state_dir`].
pub const CRASH_LOG_FILE_NAME: &str = "rslbp_crash.jsonl";

/// Explicit un-namespaced base directory roots passed to [`Paths::from_roots`].
///
/// Each base root has [`TOOL_NAME`] appended when constructing [`Paths`].
///
/// # Examples
///
/// ```
/// use std::path::Path;
/// use rs_launch_blueprint_core::{PathRoots, Paths};
///
/// let paths = Paths::from_roots(PathRoots::under("/tmp/app-sandbox"));
/// assert_eq!(paths.config_dir(), Path::new("/tmp/app-sandbox/config/rslbp"));
/// assert_eq!(paths.state_dir(), Path::new("/tmp/app-sandbox/state/rslbp"));
/// ```
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct PathRoots {
    /// Base configuration directory (analogous to `$XDG_CONFIG_HOME`).
    pub config: PathBuf,
    /// Base data directory (analogous to `$XDG_DATA_HOME`).
    pub data: PathBuf,
    /// Base state directory (analogous to `$XDG_STATE_HOME`).
    pub state: PathBuf,
    /// Base cache directory (analogous to `$XDG_CACHE_HOME`).
    pub cache: PathBuf,
}

impl PathRoots {
    /// Construct explicit base roots for config, data, state, and cache directories.
    #[must_use]
    pub fn new(
        config: impl Into<PathBuf>,
        data: impl Into<PathBuf>,
        state: impl Into<PathBuf>,
        cache: impl Into<PathBuf>,
    ) -> Self {
        Self {
            config: config.into(),
            data: data.into(),
            state: state.into(),
            cache: cache.into(),
        }
    }

    /// Place `config`, `data`, `state`, and `cache` subdirectories under a single base `root`.
    #[must_use]
    pub fn under(root: impl AsRef<Path>) -> Self {
        let root = root.as_ref();
        Self {
            config: root.join("config"),
            data: root.join("data"),
            state: root.join("state"),
            cache: root.join("cache"),
        }
    }
}

/// Resolved per-user directories for `rslbp`.
///
/// Construct once at the composition root and pass down; no other module reads raw `XDG_*`
/// variables for per-user directories.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct Paths {
    config: PathBuf,
    data: PathBuf,
    state: PathBuf,
    cache: PathBuf,
}

impl Paths {
    /// Resolve all four namespaced directories from an `etcetera` [`BaseStrategy`].
    ///
    /// Pure: touches no filesystem. When `strategy.state_dir()` returns `None` (non-XDG
    /// strategies such as Windows), state collapses onto the data directory so the accessor
    /// stays total.
    #[must_use]
    pub(crate) fn from_strategy(strategy: &impl BaseStrategy) -> Self {
        let data = strategy.data_dir().join(TOOL_NAME);
        let state = strategy
            .state_dir()
            .map_or_else(|| data.clone(), |dir| dir.join(TOOL_NAME));
        Self {
            config: strategy.config_dir().join(TOOL_NAME),
            state,
            cache: strategy.cache_dir().join(TOOL_NAME),
            data,
        }
    }

    /// Construct [`Paths`] from explicit un-namespaced base directory roots.
    ///
    /// Appends [`TOOL_NAME`] to each base root. Useful for deterministic tests and library
    /// embedders.
    #[must_use]
    pub fn from_roots(roots: PathRoots) -> Self {
        Self {
            config: roots.config.join(TOOL_NAME),
            data: roots.data.join(TOOL_NAME),
            state: roots.state.join(TOOL_NAME),
            cache: roots.cache.join(TOOL_NAME),
        }
    }

    /// Resolve per-user directories from the current process environment.
    ///
    /// # Errors
    ///
    /// Returns [`ConfigError::HomeDirUnavailable`] when the platform home directory cannot be
    /// determined (for example, a container running under a numeric UID absent from `/etc/passwd`).
    pub fn from_process_env() -> Result<Self, ConfigError> {
        let strategy = choose_base_strategy().map_err(|err| ConfigError::HomeDirUnavailable {
            source: Box::new(err),
        })?;
        Ok(Self::from_strategy(&strategy))
    }

    /// User configuration directory (`$XDG_CONFIG_HOME/rslbp`).
    #[must_use]
    pub fn config_dir(&self) -> &Path {
        &self.config
    }

    /// User data directory (`$XDG_DATA_HOME/rslbp`).
    #[must_use]
    pub fn data_dir(&self) -> &Path {
        &self.data
    }

    /// User state directory (`$XDG_STATE_HOME/rslbp`).
    #[must_use]
    pub fn state_dir(&self) -> &Path {
        &self.state
    }

    /// User cache directory (`$XDG_CACHE_HOME/rslbp`).
    #[must_use]
    pub fn cache_dir(&self) -> &Path {
        &self.cache
    }

    /// User configuration file path (`<config_dir>/rslbp_config.toml`).
    #[must_use]
    pub fn config_file(&self) -> PathBuf {
        self.config.join(CONFIG_FILE_NAME)
    }

    /// Dedicated credential store file path (`<state_dir>/credentials.toml`).
    #[must_use]
    pub fn credentials_file(&self) -> PathBuf {
        self.state.join(CREDENTIALS_FILE_NAME)
    }

    /// Default rotating log file path (`<state_dir>/rslbp.log`).
    #[must_use]
    pub fn log_file(&self) -> PathBuf {
        self.state.join(LOG_FILE_NAME)
    }

    /// Default crash-record file path (`<state_dir>/rslbp_crash.jsonl`).
    #[must_use]
    pub fn crash_log_file(&self) -> PathBuf {
        self.state.join(CRASH_LOG_FILE_NAME)
    }
}

#[cfg(test)]
mod tests {
    use std::path::{Path, PathBuf};

    use etcetera::base_strategy::BaseStrategy;

    use super::{PathRoots, Paths};

    struct FakeStrategy {
        home: PathBuf,
        state: Option<PathBuf>,
    }

    impl BaseStrategy for FakeStrategy {
        fn home_dir(&self) -> &Path {
            &self.home
        }
        fn config_dir(&self) -> PathBuf {
            self.home.join(".config")
        }
        fn data_dir(&self) -> PathBuf {
            self.home.join(".local/share")
        }
        fn cache_dir(&self) -> PathBuf {
            self.home.join(".cache")
        }
        fn state_dir(&self) -> Option<PathBuf> {
            self.state.clone()
        }
        fn runtime_dir(&self) -> Option<PathBuf> {
            None
        }
    }

    #[test]
    fn from_strategy_uses_state_dir_when_present_and_falls_back_to_data_when_absent() {
        let strategy_with = FakeStrategy {
            home: PathBuf::from("/tmp/fake-home"),
            state: Some(PathBuf::from("/tmp/fake-home/.local/state")),
        };
        assert_eq!(strategy_with.home_dir(), Path::new("/tmp/fake-home"));
        assert!(strategy_with.runtime_dir().is_none());
        let with_state = Paths::from_strategy(&strategy_with);
        assert_eq!(
            with_state.state_dir(),
            Path::new("/tmp/fake-home/.local/state/rslbp")
        );

        let without_state = Paths::from_strategy(&FakeStrategy {
            home: PathBuf::from("/tmp/fake-home"),
            state: None,
        });
        assert_eq!(without_state.state_dir(), without_state.data_dir());
    }

    #[test]
    fn path_roots_new_and_under_build_namespaced_paths() {
        let under = Paths::from_roots(PathRoots::under("/tmp/sandbox"));
        let explicit = Paths::from_roots(PathRoots::new(
            "/tmp/sandbox/config",
            "/tmp/sandbox/data",
            "/tmp/sandbox/state",
            "/tmp/sandbox/cache",
        ));
        assert_eq!(under, explicit);
        assert_eq!(under.config_dir(), Path::new("/tmp/sandbox/config/rslbp"));
        assert_eq!(under.data_dir(), Path::new("/tmp/sandbox/data/rslbp"));
        assert_eq!(under.state_dir(), Path::new("/tmp/sandbox/state/rslbp"));
        assert_eq!(under.cache_dir(), Path::new("/tmp/sandbox/cache/rslbp"));
    }
}
