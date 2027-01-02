//! Template Press source-config and drift-guard contract tests (`R15`).
//!
//! Ships to stamped child repositories: every assertion derives expected values
//! from `press/press-source.toml` and `cargo metadata` so the same test validates
//! both the blueprint and every derived project.

use std::env;
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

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

#[test]
fn press_verify_workflow_ships_clean_and_requirements_are_hash_pinned() {
    let root = repo_root();

    // press/requirements.in and hash-pinned press/requirements.txt (R15).
    let req_in = read_text(&root, "press/requirements.in");
    assert!(
        req_in.contains("template-press=="),
        "press/requirements.in must pin an exact template-press version"
    );

    let req_txt = read_text(&root, "press/requirements.txt");
    assert!(
        req_txt.contains("template-press=="),
        "press/requirements.txt must pin template-press"
    );
    assert!(
        req_txt.contains("--hash=sha256:"),
        "press/requirements.txt must carry --hash=sha256: digests (uv pip compile --generate-hashes)"
    );

    let recipe = read_text(&root, "Justfile");
    let template = recipe
        .split_once("\npress-verify:\n")
        .unwrap()
        .1
        .split_once("if [ -x .venv/bin/press ]")
        .unwrap()
        .0;
    assert!(template.contains(".github/workflows/bootstrap-acceptance.yml"));
    assert!(
        template.contains("uvx --prerelease disallow --isolated --refresh-package template-press --from 'template-press<8' press verify")
    );

    // press-verify.yml carries NO source identity literals so it ships verbatim to children (R15 P3).
    let wf = read_text(&root, ".github/workflows/press-verify.yml");
    for required in [
        "permissions: {}",
        "runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}",
        "persist-credentials: false",
        "astral-sh/setup-uv@",
        ".github/workflows/bootstrap-acceptance.yml",
        "uvx --prerelease disallow --isolated --refresh-package template-press --from 'template-press<8' press verify",
        "press/requirements.txt",
        "press verify",
    ] {
        assert!(
            wf.contains(required),
            ".github/workflows/press-verify.yml missing required R15/R08/R09/R20 clause `{required}`"
        );
    }

    let source_doc: toml::Value =
        toml::from_str(&read_text(&root, "press/press-source.toml")).expect("parse source config");
    let identity = source_doc["identity"].as_table().expect("[identity]");
    for field in [
        "package_name",
        "repo_name",
        "app_name",
        "owner",
        "email",
        "author",
        "display_name",
    ] {
        let val = identity[field].as_str().expect("identity string");
        assert!(
            !wf.contains(val),
            ".github/workflows/press-verify.yml must carry NO source identity literal (found `{field}` = `{val}`)"
        );
    }
}

const INHERITED_GIT_ENV_VARS: &[&str] = &[
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_COMMON_DIR",
    "GIT_PREFIX",
];

struct GateEvent<'a> {
    event_name: &'a str,
    base_sha: &'a str,
    head_ref: &'a str,
    head_repo: &'a str,
    repository: &'a str,
}

fn extract_gate_script(workflow: &str) -> String {
    let mut in_gate = false;
    let mut in_run = false;
    let mut base_indent: Option<usize> = None;
    let mut body = Vec::new();

    for line in workflow.lines() {
        let trimmed = line.trim();
        if !in_gate {
            if trimmed == "id: gate" {
                in_gate = true;
            }
            continue;
        }
        if !in_run {
            if trimmed == "run: |" {
                in_run = true;
                continue;
            }
            if trimmed.starts_with("- name:") || trimmed.starts_with("- uses:") {
                break;
            }
            continue;
        }
        if trimmed.is_empty() {
            body.push("");
            continue;
        }
        let indent = line.len() - line.trim_start_matches(' ').len();
        let block_indent = *base_indent.get_or_insert(indent);
        if indent < block_indent {
            break;
        }
        body.push(&line[block_indent..]);
    }

    while body.last() == Some(&"") {
        body.pop();
    }
    assert!(
        !body.is_empty(),
        "failed to extract `run: |` body from `id: gate` step in .github/workflows/press-verify.yml"
    );
    body.join("\n")
}

fn git_in(dir: &Path, args: &[&str], stdin_bytes: Option<&[u8]>) -> String {
    let mut cmd = Command::new("git");
    cmd.args(["-c", "commit.gpgSign=false"])
        .args(args)
        .current_dir(dir)
        .env("GIT_AUTHOR_NAME", "Test User")
        .env("GIT_AUTHOR_EMAIL", "test@example.com")
        .env("GIT_COMMITTER_NAME", "Test User")
        .env("GIT_COMMITTER_EMAIL", "test@example.com")
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    for var in INHERITED_GIT_ENV_VARS {
        cmd.env_remove(var);
    }
    if stdin_bytes.is_some() {
        cmd.stdin(Stdio::piped());
    }

    let mut child = cmd.spawn().expect("spawn git");
    if let Some(bytes) = stdin_bytes {
        let mut stdin = child.stdin.take().expect("git stdin pipe");
        stdin.write_all(bytes).expect("write git stdin");
    }
    let out = child.wait_with_output().expect("wait for git");
    assert!(
        out.status.success(),
        "git {args:?} failed ({:?}):\nstdout={}\nstderr={}",
        out.status.code(),
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
    String::from_utf8_lossy(&out.stdout).trim().to_owned()
}

fn assert_python311_available() {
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
                "press_verify_gate_handles_large_diffs_without_arg_max_overflow requires Python 3.11+ \
                 (stdlib `tomllib`) on PATH to execute `.github/workflows/press-verify.yml`'s `gate` script; \
                 found {version_desc} (stderr: {})",
                String::from_utf8_lossy(&out.stderr).trim()
            );
        }
        Err(err) => {
            panic!(
                "press_verify_gate_handles_large_diffs_without_arg_max_overflow requires `python3` (3.11+ with \
                 stdlib `tomllib`) on PATH to execute `.github/workflows/press-verify.yml`'s `gate` script: {err}"
            );
        }
    }
}

fn run_gate(script: &str, repo: &Path, event: &GateEvent<'_>) -> String {
    let out_dir = tempfile::tempdir().expect("create GITHUB_OUTPUT temp dir");
    let out_file = out_dir.path().join("github-output.txt");
    fs::write(&out_file, "").expect("init GITHUB_OUTPUT file");

    let mut cmd = Command::new("bash");
    cmd.args(["-c", script])
        .current_dir(repo)
        .env("GITHUB_OUTPUT", &out_file)
        .env("EVENT_NAME", event.event_name)
        .env("BASE_SHA", event.base_sha)
        .env("HEAD_REF", event.head_ref)
        .env("HEAD_REPO", event.head_repo)
        .env("REPOSITORY", event.repository);
    for var in INHERITED_GIT_ENV_VARS {
        cmd.env_remove(var);
    }

    let out = cmd.output().expect("execute press-verify gate script");
    assert!(
        out.status.success(),
        "press-verify gate failed (event={}, head_ref={}, exit={:?}):\nstdout={}\nstderr={}",
        event.event_name,
        event.head_ref,
        out.status.code(),
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
    let raw = fs::read_to_string(&out_file).expect("read GITHUB_OUTPUT");
    raw.lines()
        .find_map(|line| line.strip_prefix("run="))
        .unwrap_or_else(|| panic!("gate script did not write `run=` to GITHUB_OUTPUT: `{raw}`"))
        .to_owned()
}

fn commit_synthetic_paths<P: AsRef<[u8]>>(
    repo: &Path,
    base_sha: &str,
    blob_sha: &str,
    paths: &[P],
) -> String {
    git_in(repo, &["read-tree", base_sha], None);
    let mut index_info = Vec::with_capacity(paths.len() * 240);
    for path in paths {
        write!(index_info, "100644 blob {blob_sha}\t").expect("format index-info prefix");
        index_info.extend_from_slice(path.as_ref());
        index_info.push(b'\n');
    }
    git_in(repo, &["update-index", "--index-info"], Some(&index_info));
    let tree = git_in(repo, &["write-tree"], None);
    let commit = git_in(
        repo,
        &[
            "commit-tree",
            &tree,
            "-p",
            base_sha,
            "-m",
            "chore: large diff",
        ],
        None,
    );
    git_in(repo, &["update-ref", "HEAD", &commit], None);
    commit
}

#[test]
fn press_verify_gate_handles_large_diffs_without_arg_max_overflow() {
    assert_python311_available();

    let root = repo_root();
    let wf = read_text(&root, ".github/workflows/press-verify.yml");
    let gate_script = extract_gate_script(&wf);

    let tmp = tempfile::tempdir().expect("create scratch git repo");
    let repo = tmp.path();
    git_in(repo, &["init", "-b", "main"], None);

    fs::create_dir_all(repo.join("press")).expect("create press dir");
    fs::create_dir_all(repo.join("src")).expect("create src dir");
    fs::create_dir_all(repo.join("crates/core")).expect("create crates/core dir");
    fs::write(
        repo.join("press/press-rules.toml"),
        "[[remove]]\ndir = \"research\"\n",
    )
    .expect("write press-rules.toml");
    fs::write(repo.join("src/lib.rs"), "pub fn base() {}\n").expect("write src/lib.rs");
    fs::write(
        repo.join(".release-please-manifest.json"),
        "{\".\": \"0.1.0\"}\n",
    )
    .expect("write manifest");
    fs::write(repo.join("CHANGELOG.md"), "# Changelog\n").expect("write changelog");
    fs::write(
        repo.join("Cargo.toml"),
        "[package]\nname = \"example-pkg\"\nversion = \"0.1.0\"\n[dependencies]\nexample-pkg-core = { version = \"0.1.0\", path = \"crates/core\", default-features = false }\n",
    )
    .expect("write Cargo.toml");
    fs::write(
        repo.join("crates/core/Cargo.toml"),
        "[package]\nname = \"example-pkg-core\"\nversion = \"0.1.0\"\n",
    )
    .expect("write crates/core/Cargo.toml");
    fs::write(
        repo.join("Cargo.lock"),
        "[[package]]\nname = \"example-pkg\"\nversion = \"0.1.0\"\n",
    )
    .expect("write Cargo.lock");
    git_in(repo, &["add", "."], None);
    git_in(repo, &["commit", "-m", "chore: base"], None);
    let base_sha = git_in(repo, &["rev-parse", "HEAD"], None);

    // 1. Non-PR events always run press verify.
    let push_run = run_gate(
        &gate_script,
        repo,
        &GateEvent {
            event_name: "push",
            base_sha: "",
            head_ref: "",
            head_repo: "example-org/example-app",
            repository: "example-org/example-app",
        },
    );
    assert_eq!(push_run, "true", "push event must set run=true");

    // 2. Same-repo release-please version bump skips press verify (verifies hoisted BASE_SHA).
    git_in(
        repo,
        &[
            "checkout",
            "-B",
            "release-please--branches--main",
            &base_sha,
        ],
        None,
    );
    fs::write(
        repo.join(".release-please-manifest.json"),
        "{\".\": \"0.2.0\"}\n",
    )
    .expect("bump manifest");
    fs::write(repo.join("CHANGELOG.md"), "# Changelog\n## 0.2.0\n").expect("bump changelog");
    fs::write(
        repo.join("Cargo.toml"),
        "[package]\nname = \"example-pkg\"\nversion = \"0.2.0\"\n[dependencies]\nexample-pkg-core = { version = \"0.2.0\", path = \"crates/core\", default-features = false }\n",
    )
    .expect("bump Cargo.toml");
    fs::write(
        repo.join("crates/core/Cargo.toml"),
        "[package]\nname = \"example-pkg-core\"\nversion = \"0.2.0\"\n",
    )
    .expect("bump crates/core/Cargo.toml");
    fs::write(
        repo.join("Cargo.lock"),
        "[[package]]\nname = \"example-pkg\"\nversion = \"0.2.0\"\n",
    )
    .expect("bump Cargo.lock");
    git_in(repo, &["add", "-A"], None);
    git_in(repo, &["commit", "-m", "chore: release 0.2.0"], None);
    let rp_run = run_gate(
        &gate_script,
        repo,
        &GateEvent {
            event_name: "pull_request",
            base_sha: &base_sha,
            head_ref: "release-please--branches--main",
            head_repo: "example-org/example-app",
            repository: "example-org/example-app",
        },
    );
    assert_eq!(
        rp_run, "false",
        "clean same-repo release-please version bump must set run=false"
    );

    // 3. Large diff (>1.1 MiB path list, exceeding both Linux MAX_ARG_STRLEN 128 KiB and
    //    macOS ARG_MAX 1 MiB) must not fail with `Argument list too long`.
    let blob_sha = git_in(repo, &["hash-object", "-w", "--stdin"], Some(b""));
    let seg_a = "a".repeat(64);
    let seg_b = "b".repeat(64);
    let path_count = 6_500usize;

    // 3a. Large PR touching only a removed directory fast-paths to run=false.
    let removed_paths: Vec<String> = (0..path_count)
        .map(|i| format!("research/{seg_a}/{seg_b}/item-{i:05}-padding-segment.txt"))
        .collect();
    commit_synthetic_paths(repo, &base_sha, &blob_sha, &removed_paths);
    let diff_bytes = git_in(
        repo,
        &["diff", "--name-only", &format!("{base_sha}...HEAD")],
        None,
    )
    .len();
    assert!(
        diff_bytes > 1_100_000,
        "synthetic diff list must exceed 1.1 MiB to cover Linux MAX_ARG_STRLEN and macOS ARG_MAX (got {diff_bytes} bytes)"
    );
    let large_removed_run = run_gate(
        &gate_script,
        repo,
        &GateEvent {
            event_name: "pull_request",
            base_sha: &base_sha,
            head_ref: "docs/large-research-import",
            head_repo: "example-org/example-app",
            repository: "example-org/example-app",
        },
    );
    assert_eq!(
        large_removed_run, "false",
        "large diff touching only removed directories must set run=false without ARG_MAX overflow"
    );

    // 3b. Large PR touching non-removed source paths (such as an initial stamped-repo PR)
    //     completes cleanly and sets run=true.
    let mut mixed_paths = removed_paths;
    mixed_paths.push("src/generated.rs".to_owned());
    commit_synthetic_paths(repo, &base_sha, &blob_sha, &mixed_paths);
    let large_mixed_run = run_gate(
        &gate_script,
        repo,
        &GateEvent {
            event_name: "pull_request",
            base_sha: &base_sha,
            head_ref: "feat/initial-stamp",
            head_repo: "example-org/example-app",
            repository: "example-org/example-app",
        },
    );
    assert_eq!(
        large_mixed_run, "true",
        "large diff touching non-removed files must set run=true without ARG_MAX overflow"
    );

    // 4. Non-UTF-8 filename bytes in removed directories decode via surrogateescape
    //    instead of raising UnicodeDecodeError.
    let non_utf8_paths: &[&[u8]] = &[b"research/example-\xff.txt"];
    commit_synthetic_paths(repo, &base_sha, &blob_sha, non_utf8_paths);
    let non_utf8_run = run_gate(
        &gate_script,
        repo,
        &GateEvent {
            event_name: "pull_request",
            base_sha: &base_sha,
            head_ref: "docs/non-utf8-path",
            head_repo: "example-org/example-app",
            repository: "example-org/example-app",
        },
    );
    assert_eq!(
        non_utf8_run, "false",
        "non-UTF-8 filename in removed directory must preserve bytes and set run=false"
    );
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
