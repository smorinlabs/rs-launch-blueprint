//! Generative property-based tests at serialization, config, secret, and path seams (`R33` F122).
//!
//! Example-based tests verify cases we thought of; these verify round-trip, redaction,
//! precedence, and path-isolation invariants across the input space with automatic shrinking
//! and committed `proptest-regressions/` replay.

#[cfg(feature = "config")]
use std::ffi::OsStr;
use std::fs;
#[cfg(feature = "config")]
use std::num::NonZeroU32;
use std::path::Path;
#[cfg(feature = "config")]
use std::path::PathBuf;
#[cfg(feature = "config")]
use std::str::FromStr;

use proptest::prelude::*;
#[cfg(feature = "config")]
use rs_launch_blueprint::{
    CONFIG_FILE_NAME, CRASH_LOG_FILE_NAME, CREDENTIALS_FILE_NAME, ColorPreference,
    ConfigDiscoveryInputs, CredentialStore, FileCredentialStore, FileLogFormat, LOG_FILE_NAME,
    LogLevel, OutputFormat, PathRoots, Paths, TOOL_NAME, discover_config_sources,
    discover_system_config_files, load_config, set_config_value,
};
use rs_launch_blueprint::{
    ErrorCode, InMemoryCredentialStore, ResolvedToken, Token, TokenResolutionInputs, TokenSource,
    resolve_token,
};
#[cfg(feature = "serde")]
use rs_launch_blueprint::{ErrorEnvelope, Project};
use tempfile::TempDir;

/// Non-empty token strings (`8..=48` ASCII chars) prefixed with a marker (`"sec~"`) absent from
/// fixed debug placeholders (`Token`, `REDACTED`, `<redacted>`) and error text.
fn secret_token_strategy() -> impl Strategy<Value = String> {
    "sec~[A-Za-z0-9_.-]{4,44}"
}

/// Short non-empty token strings (`1..=7`) that always collapse to `"***"` under `Display`.
fn short_token_strategy() -> impl Strategy<Value = String> {
    "[A-Za-z0-9_.-]{1,7}"
}

fn line_ending_strategy() -> impl Strategy<Value = &'static str> {
    prop_oneof![Just(""), Just("\n"), Just("\r\n")]
}

fn unset_env_strategy() -> impl Strategy<Value = Option<&'static str>> {
    prop_oneof![
        Just(None),
        Just(Some("")),
        Just(Some("\n")),
        Just(Some("\r\n"))
    ]
}

/// Non-control Unicode text strategy matching py's alphabet narrowing so
/// properties test our serialization round-trip rather than control-byte quirks.
#[cfg(feature = "serde")]
fn safe_text() -> impl Strategy<Value = String> {
    proptest::collection::vec(
        any::<char>().prop_filter("non-control char", |c| !c.is_control()),
        0..48,
    )
    .prop_map(|chars| chars.into_iter().collect())
}

#[cfg(feature = "serde")]
fn non_empty_safe_text() -> impl Strategy<Value = String> {
    proptest::collection::vec(
        any::<char>().prop_filter("non-control char", |c| !c.is_control()),
        1..48,
    )
    .prop_map(|chars| chars.into_iter().collect())
}

#[cfg(feature = "config")]
fn output_format_strategy() -> impl Strategy<Value = OutputFormat> {
    prop_oneof![
        Just(OutputFormat::Table),
        Just(OutputFormat::Json),
        Just(OutputFormat::Markdown),
        Just(OutputFormat::Name),
    ]
}

#[cfg(feature = "config")]
fn color_pref_strategy() -> impl Strategy<Value = ColorPreference> {
    prop_oneof![
        Just(ColorPreference::Auto),
        Just(ColorPreference::Always),
        Just(ColorPreference::Never),
    ]
}

#[cfg(feature = "config")]
fn log_level_strategy() -> impl Strategy<Value = LogLevel> {
    prop_oneof![
        Just(LogLevel::Off),
        Just(LogLevel::Error),
        Just(LogLevel::Warn),
        Just(LogLevel::Info),
        Just(LogLevel::Debug),
        Just(LogLevel::Trace),
    ]
}

#[cfg(feature = "config")]
fn file_log_format_strategy() -> impl Strategy<Value = FileLogFormat> {
    prop_oneof![Just(FileLogFormat::Text), Just(FileLogFormat::Json)]
}

#[cfg(feature = "config")]
fn path_segment_strategy() -> impl Strategy<Value = String> {
    "[a-z0-9][a-z0-9_-]{0,11}"
}

#[cfg(feature = "config")]
fn absolute_path_strategy() -> impl Strategy<Value = PathBuf> {
    proptest::collection::vec(path_segment_strategy(), 1..=4).prop_map(|segments| {
        #[cfg(unix)]
        let mut path = PathBuf::from("/");
        #[cfg(windows)]
        let mut path = PathBuf::from(r"C:\");
        for seg in segments {
            path.push(seg);
        }
        path
    })
}

#[cfg(feature = "config")]
fn relative_or_empty_path_strategy() -> impl Strategy<Value = PathBuf> {
    prop_oneof![
        Just(PathBuf::new()),
        proptest::collection::vec(path_segment_strategy(), 1..=3)
            .prop_map(|segments| segments.into_iter().collect()),
    ]
}

proptest! {
    #[test]
    fn token_debug_display_and_resolution_inputs_never_leak_raw_secret(
        raw in secret_token_strategy(),
        short_raw in short_token_strategy(),
    ) {
        let token = Token::new(raw.clone());
        prop_assert_eq!(token.expose_secret(), raw.as_str());

        let dbg_str = format!("{token:?}");
        prop_assert!(!dbg_str.contains(&raw), "Token Debug leaked raw secret: {dbg_str}");

        let disp_str = format!("{token}");
        prop_assert!(!disp_str.contains(&raw), "Token Display leaked raw secret: {disp_str}");
        let expected_preview = format!("***{}", &raw[raw.len() - 4..]);
        prop_assert_eq!(disp_str, expected_preview);

        let resolved = ResolvedToken {
            token,
            source: TokenSource::Env,
        };
        let resolved_dbg = format!("{resolved:?}");
        prop_assert!(
            !resolved_dbg.contains(&raw),
            "ResolvedToken Debug leaked raw secret: {resolved_dbg}"
        );

        let store = InMemoryCredentialStore::new();
        let inputs = TokenResolutionInputs {
            token_file: Some(Path::new("/tmp/token.txt")),
            stdin_token: Some(&raw),
            env_token: Some(&raw),
            store: Some(&store),
        };
        let inputs_dbg = format!("{inputs:?}");
        prop_assert!(
            !inputs_dbg.contains(&raw),
            "TokenResolutionInputs Debug leaked raw secret: {inputs_dbg}"
        );
        prop_assert!(inputs_dbg.contains("<redacted>"));

        let short_token = Token::new(short_raw.clone());
        prop_assert_eq!(short_token.expose_secret(), short_raw.as_str());
        prop_assert_eq!(format!("{short_token}"), "***");
        prop_assert_eq!(short_token.masked(), "***");
    }

    #[test]
    fn token_resolution_enforces_three_tier_precedence(
        file_tok in secret_token_strategy(),
        env_tok in secret_token_strategy(),
        stored_tok in secret_token_strategy(),
        ending in line_ending_strategy(),
        unset_env in unset_env_strategy(),
    ) {
        let tmp = TempDir::new().expect("temp dir");
        let file_path = tmp.path().join("explicit.tok");
        let file_content = format!("{file_tok}{ending}");
        fs::write(&file_path, &file_content).expect("write token file");
        let env_with_ending = format!("{env_tok}{ending}");
        let store = InMemoryCredentialStore::with_token(Token::new(stored_tok.clone()));

        // Tier 1 (explicit token file) beats both env and stored credential.
        let res_file = resolve_token(&TokenResolutionInputs {
            token_file: Some(&file_path),
            stdin_token: None,
            env_token: Some(&env_with_ending),
            store: Some(&store),
        })
        .expect("resolve explicit file");
        let resolved_file = res_file.resolved.expect("file token present");
        prop_assert_eq!(resolved_file.source, TokenSource::TokenFile);
        prop_assert_eq!(resolved_file.token.expose_secret(), file_tok.as_str());

        // Tier 1 (`-` stdin) beats both env and stored credential.
        let res_stdin = resolve_token(&TokenResolutionInputs {
            token_file: Some(Path::new("-")),
            stdin_token: Some(&file_content),
            env_token: Some(&env_with_ending),
            store: Some(&store),
        })
        .expect("resolve stdin");
        let resolved_stdin = res_stdin.resolved.expect("stdin token present");
        prop_assert_eq!(resolved_stdin.source, TokenSource::Stdin);
        prop_assert_eq!(resolved_stdin.token.expose_secret(), file_tok.as_str());

        // Missing or empty explicit token file fails closed without falling through.
        let missing_path = tmp.path().join("does-not-exist.tok");
        let err_missing = resolve_token(&TokenResolutionInputs {
            token_file: Some(&missing_path),
            stdin_token: None,
            env_token: Some(&env_with_ending),
            store: Some(&store),
        })
        .expect_err("missing explicit token file must not fall through");
        prop_assert_eq!(err_missing.error_code(), ErrorCode::CredentialsAbsent);
        let err_text = format!("{err_missing} {err_missing:?}");
        prop_assert!(!err_text.contains(&env_tok));
        prop_assert!(!err_text.contains(&stored_tok));

        let empty_path = tmp.path().join("empty.tok");
        fs::write(&empty_path, format!("   {ending}")).expect("write empty token file");
        let err_empty = resolve_token(&TokenResolutionInputs {
            token_file: Some(&empty_path),
            stdin_token: None,
            env_token: Some(&env_with_ending),
            store: Some(&store),
        })
        .expect_err("empty explicit token file must not fall through");
        prop_assert_eq!(err_empty.error_code(), ErrorCode::CredentialsAbsent);

        // Tier 2 (env) beats Tier 3 (stored) when Tier 1 is absent.
        let res_env = resolve_token(&TokenResolutionInputs {
            token_file: None,
            stdin_token: None,
            env_token: Some(&env_with_ending),
            store: Some(&store),
        })
        .expect("resolve env");
        let resolved_env = res_env.resolved.expect("env token present");
        prop_assert_eq!(resolved_env.source, TokenSource::Env);
        prop_assert_eq!(resolved_env.token.expose_secret(), env_tok.as_str());

        // Tier 3 (stored) wins when Tier 1 is absent and Tier 2 is unset or blank.
        let res_stored = resolve_token(&TokenResolutionInputs {
            token_file: None,
            stdin_token: None,
            env_token: unset_env,
            store: Some(&store),
        })
        .expect("resolve stored");
        let resolved_stored = res_stored.resolved.expect("stored token present");
        prop_assert_eq!(resolved_stored.source, TokenSource::Stored);
        prop_assert_eq!(resolved_stored.token.expose_secret(), stored_tok.as_str());

        // Empty store with absent higher tiers returns Ok(None).
        let empty_store = InMemoryCredentialStore::new();
        let res_none = resolve_token(&TokenResolutionInputs {
            token_file: None,
            stdin_token: None,
            env_token: unset_env,
            store: Some(&empty_store),
        })
        .expect("empty resolution");
        prop_assert!(res_none.resolved.is_none());
    }
}

#[cfg(feature = "serde")]
proptest! {
    #[test]
    fn project_json_wire_round_trip(
        id in non_empty_safe_text(),
        name in safe_text(),
        workspace in prop::option::of(safe_text()),
    ) {
        let original = Project { id, name, workspace };
        let encoded = serde_json::to_string(&original).expect("serialize Project");
        let decoded: Project = serde_json::from_str(&encoded).expect("deserialize Project");
        prop_assert_eq!(decoded, original);
    }

    #[test]
    fn error_envelope_json_round_trip_and_hint_omission(
        idx in 0..ErrorCode::ALL.len(),
        message in safe_text(),
        hint in prop::option::of(safe_text()),
    ) {
        let code = ErrorCode::ALL[idx];
        let envelope = ErrorEnvelope::new(code, message, hint.clone());
        let encoded = serde_json::to_string(&envelope).expect("serialize envelope");
        let value: serde_json::Value = serde_json::from_str(&encoded).expect("parse value");
        if hint.is_none() {
            prop_assert!(value["error"].get("hint").is_none());
        } else {
            prop_assert_eq!(value["error"]["hint"].as_str(), hint.as_deref());
        }
        let decoded: ErrorEnvelope = serde_json::from_str(&encoded).expect("deserialize envelope");
        prop_assert_eq!(decoded, envelope);
    }
}

#[cfg(feature = "config")]
proptest! {
    #[test]
    fn config_enum_display_from_str_round_trip(
        fmt in output_format_strategy(),
        color in color_pref_strategy(),
        level in log_level_strategy(),
        file_fmt in file_log_format_strategy(),
    ) {
        prop_assert_eq!(OutputFormat::from_str(fmt.as_str()).unwrap(), fmt);
        prop_assert_eq!(ColorPreference::from_str(color.as_str()).unwrap(), color);
        prop_assert_eq!(LogLevel::from_str(level.as_str()).unwrap(), level);
        prop_assert_eq!(FileLogFormat::from_str(file_fmt.as_str()).unwrap(), file_fmt);
    }

    #[test]
    fn config_write_then_load_round_trip_preserves_values_and_comments(
        fmt in output_format_strategy(),
        color in color_pref_strategy(),
        limit in 1u32..=10_000u32,
        level in log_level_strategy(),
        file_fmt in file_log_format_strategy(),
        comment_body in "[A-Za-z0-9 _-]{1,24}",
    ) {
        let tmp = TempDir::new().expect("temp dir");
        let cfg_path = tmp.path().join("rslbp_config.toml");
        let header_comment = format!("# {comment_body}");
        fs::write(&cfg_path, format!("{header_comment}\n[output]\nformat = \"table\"\n"))
            .expect("seed config");

        set_config_value(&cfg_path, "output.format", fmt.as_str()).expect("set format");
        set_config_value(&cfg_path, "output.color", color.as_str()).expect("set color");
        set_config_value(&cfg_path, "output.limit", &limit.to_string()).expect("set limit");
        set_config_value(&cfg_path, "logging.level", level.as_str()).expect("set level");
        set_config_value(&cfg_path, "logging.file-format", file_fmt.as_str())
            .expect("set file-format");

        let raw = fs::read_to_string(&cfg_path).expect("read config");
        prop_assert!(raw.contains(&header_comment), "header comment must survive edits");

        let paths = Paths::from_roots(PathRoots::under(tmp.path()));
        let loaded = load_config(&ConfigDiscoveryInputs {
            explicit_flag: Some(&cfg_path),
            explicit_env: None,
            cwd: tmp.path(),
            paths: &paths,
            xdg_config_dirs: None,
        })
        .expect("reload config");

        prop_assert!(loaded.warnings.is_empty(), "warnings: {:?}", loaded.warnings);
        let cfg = loaded.config.as_config();
        prop_assert_eq!(cfg.output.format, fmt);
        prop_assert_eq!(cfg.output.color, color);
        prop_assert_eq!(cfg.output.limit, NonZeroU32::new(limit));
        prop_assert_eq!(cfg.logging.level, level);
        prop_assert_eq!(cfg.logging.file_format, file_fmt);
    }

    #[test]
    fn file_credential_store_save_load_delete_round_trip(raw in secret_token_strategy()) {
        let tmp = TempDir::new().expect("temp dir");
        let cred_path = tmp.path().join("state/credentials.toml");
        let store = FileCredentialStore::new(&cred_path);

        store.save(&Token::new(raw.clone())).expect("save token");
        let res = resolve_token(&TokenResolutionInputs {
            token_file: None,
            stdin_token: None,
            env_token: None,
            store: Some(&store),
        })
        .expect("load saved token");
        prop_assert!(res.warnings.is_empty(), "0600 file must emit no warnings");
        let resolved = res.resolved.expect("saved token present");
        prop_assert_eq!(resolved.source, TokenSource::Stored);
        prop_assert_eq!(resolved.token.expose_secret(), raw.as_str());

        prop_assert!(store.delete().expect("delete existing"));
        prop_assert!(!store.delete().expect("delete absent"));
        prop_assert!(store.load().expect("load after delete").0.is_none());
    }

    #[test]
    fn paths_from_roots_namespaces_absolute_overrides_under_tool_name(
        cfg_root in absolute_path_strategy(),
        data_root in absolute_path_strategy(),
        state_root in absolute_path_strategy(),
        cache_root in absolute_path_strategy(),
        shared_root in absolute_path_strategy(),
    ) {
        let paths = Paths::from_roots(PathRoots::new(
            cfg_root.clone(),
            data_root.clone(),
            state_root.clone(),
            cache_root.clone(),
        ));

        prop_assert_eq!(paths.config_dir(), cfg_root.join(TOOL_NAME));
        prop_assert_eq!(paths.data_dir(), data_root.join(TOOL_NAME));
        prop_assert_eq!(paths.state_dir(), state_root.join(TOOL_NAME));
        prop_assert_eq!(paths.cache_dir(), cache_root.join(TOOL_NAME));

        prop_assert!(paths.config_dir().is_absolute());
        prop_assert!(paths.data_dir().is_absolute());
        prop_assert!(paths.state_dir().is_absolute());
        prop_assert!(paths.cache_dir().is_absolute());

        prop_assert_eq!(paths.config_file(), paths.config_dir().join(CONFIG_FILE_NAME));
        prop_assert_eq!(
            paths.credentials_file(),
            paths.state_dir().join(CREDENTIALS_FILE_NAME)
        );
        prop_assert_eq!(paths.log_file(), paths.state_dir().join(LOG_FILE_NAME));
        prop_assert_eq!(
            paths.crash_log_file(),
            paths.state_dir().join(CRASH_LOG_FILE_NAME)
        );

        let under = Paths::from_roots(PathRoots::under(&shared_root));
        let explicit = Paths::from_roots(PathRoots::new(
            shared_root.join("config"),
            shared_root.join("data"),
            shared_root.join("state"),
            shared_root.join("cache"),
        ));
        prop_assert_eq!(under, explicit);
    }

    #[test]
    fn xdg_config_dirs_resolves_absolute_overrides_and_falls_back_on_relative_or_empty(
        entries in proptest::collection::vec(
            prop_oneof![
                absolute_path_strategy().prop_map(|p| (true, p)),
                relative_or_empty_path_strategy().prop_map(|p| (false, p)),
            ],
            0..=8,
        ),
        user_root in absolute_path_strategy(),
    ) {
        let joined = std::env::join_paths(entries.iter().map(|(_, p)| p))
            .expect("join synthetic XDG_CONFIG_DIRS entries");
        let resolved = discover_system_config_files(Some(&joined));

        let expected_abs: Vec<PathBuf> = entries
            .iter()
            .filter(|(is_abs, _)| *is_abs)
            .map(|(_, dir)| dir.join(TOOL_NAME).join(CONFIG_FILE_NAME))
            .collect();
        let default_fallback = vec![
            PathBuf::from("/etc/xdg")
                .join(TOOL_NAME)
                .join(CONFIG_FILE_NAME),
        ];

        if expected_abs.is_empty() {
            prop_assert_eq!(&resolved, &default_fallback);
        } else {
            prop_assert_eq!(&resolved, &expected_abs);
        }

        for path in &resolved {
            prop_assert!(path.is_absolute(), "resolved path must be absolute: {path:?}");
            prop_assert!(
                path.ends_with(Path::new(TOOL_NAME).join(CONFIG_FILE_NAME)),
                "resolved path must end with <app>/<config>: {path:?}"
            );
        }

        // Empty explicit env must never suppress discovered system + user layers.
        let paths = Paths::from_roots(PathRoots::under(&user_root));
        let sources = discover_config_sources(&ConfigDiscoveryInputs {
            explicit_flag: None,
            explicit_env: Some(OsStr::new("")),
            cwd: Path::new("/"),
            paths: &paths,
            xdg_config_dirs: Some(&joined),
        });
        prop_assert!(
            sources.iter().any(|src| src.path == paths.config_file()),
            "empty explicit env must preserve discovered user tier"
        );
    }
}
