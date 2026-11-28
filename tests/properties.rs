//! Generative property-based tests at serialization and config seams (`R33` F122).
//!
//! Example-based tests verify cases we thought of; these verify round-trip
//! invariants across the input space with automatic shrinking and committed
//! `proptest-regressions/` replay.

#![cfg(any(feature = "serde", feature = "config"))]

#[cfg(feature = "config")]
use std::fs;
#[cfg(feature = "config")]
use std::num::NonZeroU32;
#[cfg(feature = "config")]
use std::str::FromStr;

use proptest::prelude::*;
#[cfg(feature = "config")]
use rs_launch_blueprint::{
    ColorPreference, ConfigDiscoveryInputs, FileLogFormat, LogLevel, OutputFormat, PathRoots,
    Paths, load_config, set_config_value,
};
#[cfg(feature = "serde")]
use rs_launch_blueprint::{ErrorCode, ErrorEnvelope, Project};
#[cfg(feature = "config")]
use tempfile::TempDir;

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
}
