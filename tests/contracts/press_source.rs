//! Template Press source-config contract tests (`R15`).
//!
//! Ships to stamped child repositories: every assertion derives expected values
//! from `press/press-source.toml` and `cargo metadata` so the same test validates
//! both the blueprint and every derived project.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

fn repo_root() -> PathBuf {
    if let Some(dir) = env::var_os("CARGO_MANIFEST_DIR") {
        let candidate = PathBuf::from(dir);
        if candidate.join("Cargo.toml").is_file() {
            return candidate;
        }
    }
    let compile_time = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if compile_time.join("Cargo.toml").is_file() {
        return compile_time;
    }
    env::current_dir().expect("resolve workspace root from cwd")
}

fn read_text(root: &Path, rel: &str) -> String {
    let path = root.join(rel);
    fs::read_to_string(&path).unwrap_or_else(|err| panic!("read {}: {err}", path.display()))
}

#[test]
fn press_source_agrees_with_cargo_metadata() {
    let root = repo_root();
    let source_raw = read_text(&root, "press/press-source.toml");
    let source_doc: toml::Value =
        toml::from_str(&source_raw).expect("parse press/press-source.toml");
    let identity = source_doc
        .get("identity")
        .and_then(toml::Value::as_table)
        .expect("press/press-source.toml must declare [identity]");

    let req = |key: &str| -> String {
        identity
            .get(key)
            .and_then(toml::Value::as_str)
            .filter(|v| !v.trim().is_empty())
            .unwrap_or_else(|| panic!("press/press-source.toml [identity] missing `{key}`"))
            .to_owned()
    };

    let package_name = req("package_name");
    let repo_name = req("repo_name");
    let app_name = req("app_name");
    let author = req("author");
    let email = req("email");
    let owner = req("owner");
    let _display_name = req("display_name");

    let cargo = option_env!("CARGO").unwrap_or("cargo");
    let output = Command::new(cargo)
        .args([
            "metadata",
            "--no-deps",
            "--format-version",
            "1",
            "--offline",
        ])
        .current_dir(&root)
        .output()
        .expect("run cargo metadata");
    assert!(
        output.status.success(),
        "cargo metadata failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );

    let meta: serde_json::Value =
        serde_json::from_slice(&output.stdout).expect("parse cargo metadata JSON");
    let packages = meta["packages"]
        .as_array()
        .expect("cargo metadata packages array");
    let root_pkg = packages
        .iter()
        .find(|pkg| pkg["name"].as_str() == Some(repo_name.as_str()))
        .unwrap_or_else(|| {
            let names: Vec<&str> = packages.iter().filter_map(|p| p["name"].as_str()).collect();
            panic!(
                "press-source.toml disagrees with cargo metadata:\n  \
                 no workspace package matches repo_name `{repo_name}` (found {names:?})"
            )
        });

    let targets = root_pkg["targets"]
        .as_array()
        .expect("root package targets array");

    let lib_targets: Vec<&str> = targets
        .iter()
        .filter(|t| {
            t["kind"]
                .as_array()
                .is_some_and(|kinds| kinds.iter().any(|k| k.as_str() == Some("lib")))
        })
        .filter_map(|t| t["name"].as_str())
        .collect();
    assert!(
        lib_targets.contains(&package_name.as_str()),
        "press-source.toml disagrees with cargo metadata:\n  \
         lib targets {lib_targets:?} do not include package_name `{package_name}`"
    );

    let cli_pkg_name = format!("{repo_name}-cli");
    let cli_pkg = packages
        .iter()
        .find(|pkg| pkg["name"].as_str() == Some(cli_pkg_name.as_str()))
        .unwrap_or_else(|| {
            let names: Vec<&str> = packages.iter().filter_map(|p| p["name"].as_str()).collect();
            panic!(
                "press-source.toml disagrees with cargo metadata:\n  \
                 no workspace package matches CLI crate `{cli_pkg_name}` (found {names:?})"
            )
        });
    let bin_targets: Vec<&str> = cli_pkg["targets"]
        .as_array()
        .expect("CLI package targets array")
        .iter()
        .filter(|t| {
            t["kind"]
                .as_array()
                .is_some_and(|kinds| kinds.iter().any(|k| k.as_str() == Some("bin")))
        })
        .filter_map(|t| t["name"].as_str())
        .collect();
    assert!(
        bin_targets.contains(&app_name.as_str()),
        "press-source.toml disagrees with cargo metadata:\n  \
         CLI bin targets {bin_targets:?} do not include app_name `{app_name}`"
    );

    let authors: Vec<&str> = root_pkg["authors"]
        .as_array()
        .expect("root package must declare authors matching press-source.toml (R15)")
        .iter()
        .filter_map(serde_json::Value::as_str)
        .collect();
    assert!(
        authors
            .iter()
            .any(|entry| entry.contains(&author) && entry.contains(&email)),
        "press-source.toml disagrees with cargo metadata:\n  \
         authors {authors:?} do not include `{author}` and `{email}`"
    );

    let repository = root_pkg["repository"]
        .as_str()
        .expect("root package must declare repository");
    let expected_suffix = format!("/{owner}/{repo_name}");
    assert!(
        repository.trim_end_matches('/').ends_with(&expected_suffix),
        "press-source.toml disagrees with cargo metadata:\n  \
         repository `{repository}` does not end with `{expected_suffix}`"
    );
}

pub(super) fn assert_python311_available() {
    let check = Command::new("python3")
        .args([
            "-c",
            "import sys; sys.stdout.write(f'{sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}'); import tomllib",
        ])
        .output();
    match check {
        Ok(out) if out.status.success() => {}
        Ok(out) => {
            let version = String::from_utf8_lossy(&out.stdout);
            let version_desc = if version.is_empty() {
                "unknown version".to_owned()
            } else {
                format!("Python {version}")
            };
            panic!(
                "this test requires Python 3.11+ (stdlib `tomllib`) on PATH; \
                 found {version_desc} (stderr: {})",
                String::from_utf8_lossy(&out.stderr).trim()
            );
        }
        Err(err) => {
            panic!("this test requires `python3` (3.11+ with stdlib `tomllib`) on PATH: {err}");
        }
    }
}

#[test]
fn reset_workspace_version_resets_package_and_path_deps_only() {
    assert_python311_available();

    let root = repo_root();
    let script = root.join("scripts/reset_workspace_version.py");
    assert!(
        script.is_file(),
        "expected scripts/reset_workspace_version.py to exist"
    );

    let tmp = tempfile::tempdir().expect("create scratch dir");
    let manifest = tmp.path().join("Cargo.toml");
    fs::write(
        &manifest,
        r#"[package]
name = "example-app"
version = "1.2.3"
edition = "2024"

[dependencies]
example-core = { version = "1.2.3", path = "crates/core", default-features = false }
example-util = { path = "crates/util", version = "1.2.3" }
serde = { version = "1.0.210", features = ["derive"] }
ureq = "3.4.2"

[dev-dependencies]
example-test = { version = "1.2.3", path = "crates/test" }
tempfile = "3.20.0"
"#,
    )
    .expect("write Cargo.toml fixture");

    let output = Command::new("python3")
        .arg(&script)
        .arg(&manifest)
        .output()
        .expect("run reset_workspace_version.py");
    assert!(
        output.status.success(),
        "reset_workspace_version.py failed:\nstdout: {}\nstderr: {}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );

    let updated = fs::read_to_string(&manifest).expect("read updated Cargo.toml");
    let doc: toml::Value = toml::from_str(&updated).expect("parse updated Cargo.toml");
    assert_eq!(doc["package"]["version"].as_str(), Some("0.1.0"));
    assert_eq!(
        doc["dependencies"]["example-core"]["version"].as_str(),
        Some("0.1.0")
    );
    assert_eq!(
        doc["dependencies"]["example-util"]["version"].as_str(),
        Some("0.1.0")
    );
    assert_eq!(
        doc["dependencies"]["serde"]["version"].as_str(),
        Some("1.0.210"),
        "third-party dependency versions must stay untouched"
    );
    assert_eq!(doc["dependencies"]["ureq"].as_str(), Some("3.4.2"));
    assert_eq!(
        doc["dev-dependencies"]["example-test"]["version"].as_str(),
        Some("0.1.0")
    );
    assert_eq!(doc["dev-dependencies"]["tempfile"].as_str(), Some("3.20.0"));
}
