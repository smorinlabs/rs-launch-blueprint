//! Contract tests for the template's own Template Press check (`R15`).
//!
//! Template-only: listed in `[self_remove] files` of `press/press-rules.toml`, so a new
//! project has neither this file nor the workflow that it tests.

use std::env;
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use super::press_source::assert_python311_available;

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
        template.contains("uvx --prerelease disallow --isolated --refresh-package template-press --from 'template-press>=8,<9' press verify")
    );

    // press-verify.yml carries NO source identity literals so it ships verbatim to children (R15 P3).
    let wf = read_text(&root, ".github/workflows/press-verify.yml");
    for required in [
        "permissions: {}",
        "runs-on: ${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}",
        "persist-credentials: false",
        "astral-sh/setup-uv@",
        ".github/workflows/bootstrap-acceptance.yml",
        "uvx --prerelease disallow --isolated --refresh-package template-press --from 'template-press>=8,<9' press verify",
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
