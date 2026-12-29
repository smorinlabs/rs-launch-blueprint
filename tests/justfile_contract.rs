//! Contract tests for `Makefile`, `Justfile`, R42 invocation discipline, and Blaze fallback.

use std::env;
use std::ffi::OsStr;
use std::fs;
use std::io::{BufRead, BufReader};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new(prefix: &str) -> Result<Self, String> {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|err| format!("clock error: {err}"))?
            .as_nanos();
        let path = env::temp_dir().join(format!("{prefix}-{}-{nanos}", std::process::id()));
        fs::create_dir_all(&path)
            .map_err(|err| format!("failed to create temp dir {}: {err}", path.display()))?;
        Ok(Self { path })
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn repo_root() -> PathBuf {
    // Prefer runtime CARGO_MANIFEST_DIR before compile-time env!("CARGO_MANIFEST_DIR"):
    // Blaze v2 normalizes compile-time manifest paths for cross-worktree cache sharing.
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

fn find_executable_on_path(name: &str) -> Result<PathBuf, String> {
    let path_var = env::var_os("PATH").ok_or_else(|| "PATH is not set".to_owned())?;
    for dir in env::split_paths(&path_var) {
        let candidate = dir.join(name);
        if candidate.is_file() {
            return Ok(candidate);
        }
    }
    Err(format!("executable `{name}` not found on PATH"))
}

/// The Python program itself. `python3` on `PATH` can be a version manager's launcher, which stops
/// working when a test changes `HOME`.
fn find_python() -> PathBuf {
    let output = Command::new("python3")
        .args(["-c", "import sys; print(sys.executable)"])
        .output()
        .expect("python3 must be installed");
    assert!(output.status.success(), "python3 must run: {output:?}");
    PathBuf::from(String::from_utf8_lossy(&output.stdout).trim())
}

fn write_executable(path: &Path, body: &str) -> Result<(), String> {
    fs::write(path, body).map_err(|err| format!("write {}: {err}", path.display()))?;
    let mut perms = fs::metadata(path)
        .map_err(|err| format!("metadata {}: {err}", path.display()))?
        .permissions();
    perms.set_mode(0o755);
    fs::set_permissions(path, perms).map_err(|err| format!("chmod {}: {err}", path.display()))
}

#[test]
fn justfile_lists_required_p04_recipes() {
    let output = Command::new("just")
        .arg("--summary")
        .current_dir(repo_root())
        .output()
        .expect("just --summary must run");
    assert!(
        output.status.success(),
        "just --summary failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    let summary = String::from_utf8_lossy(&output.stdout);
    let recipes: Vec<&str> = summary.split_whitespace().collect();

    for required in [
        "setup",
        "check-deps",
        "install-tool",
        "hooks-install",
        "hooks-run",
        "hook-check",
        "doctor",
        "check",
        "format",
        "format-files",
        "format-check",
        "check-files",
        "fmt",
        "security",
        "check-hygiene",
        "check-large-files",
        "check-lockfile",
        "check-features",
        "check-boundaries",
        "check-unused-deps",
        "semver-check",
        "lint",
        "lint-fix",
        "typecheck",
        "test",
        "test-changed",
        "test-prepush",
        "test-slow",
        "test-live",
        "test-all",
        "test-stress",
        "coverage",
        "mutants",
        "lib-check",
        "install-check",
        "deny",
        "check-shell",
        "debug-info",
        "build",
        "check-fast",
        "clean",
        "clean-all",
        "seed-target",
        "ci-local",
        "blaze-check",
        "blaze-test",
        "blaze-run",
        "blaze-status",
        "install-blaze",
        "serve",
        "serve-once",
        "export-openapi",
        "check-openapi",
        "api-breaking",
        "test-contract",
        "generate-client",
        "docker-web",
    ] {
        assert!(
            recipes.contains(&required),
            "Justfile is missing required recipe `{required}`; found: {recipes:?}"
        );
    }
}

#[test]
fn justfile_uses_parallel_check_and_respects_r42_invocation_rules() {
    let root = repo_root();
    let justfile = fs::read_to_string(root.join("Justfile")).expect("read Justfile");

    assert!(
        justfile.contains("[parallel]"),
        "Justfile must declare [parallel] on the composite check recipe (py P11)"
    );

    let mut found_parallel_check = false;
    let lines: Vec<&str> = justfile.lines().collect();
    for window in lines.windows(2) {
        if window[0].trim() == "[parallel]"
            && (window[1].starts_with("check:") || window[1].starts_with("@check:"))
        {
            found_parallel_check = true;
            break;
        }
    }
    assert!(
        found_parallel_check,
        "Justfile [parallel] attribute must sit directly above the `check:` recipe"
    );

    // R42: no provisioner prefixes in Justfile recipes.
    // Trailing space on `cargo bin ` distinguishes the `cargo-run-bin` wrapper from `cargo binstall`.
    for forbidden in [
        "mise exec ",
        "cargo bin ",
        "nix develop -c",
        "flox activate",
        "uv run ",
    ] {
        assert!(
            !justfile.contains(forbidden),
            "Justfile must not contain forbidden provisioner prefix `{forbidden}` (R42)"
        );
    }

    // ADR 0003: mise.toml and .flox/ are optional, and `just check` compares their versions with
    // the tool table. Other version files would not be compared, so they stay forbidden.
    for absent_manifest in [".mise.toml", ".tool-versions"] {
        assert!(
            !root.join(absent_manifest).exists(),
            "R42 forbids provisioner manifest `{absent_manifest}`"
        );
    }
    let check = lines
        .iter()
        .find(|line| line.starts_with("@check:"))
        .expect("Justfile declares @check");
    assert!(
        check
            .split_whitespace()
            .any(|recipe| recipe == "check-tool-drift"),
        "`just check` must run check-tool-drift (ADR 0003)"
    );

    let cargo_config = root.join(".cargo/config.toml");
    if cargo_config.exists() {
        let text = fs::read_to_string(&cargo_config).expect("read .cargo/config.toml");
        assert!(
            !text.contains("[alias]"),
            "R42 forbids Cargo [alias] tables in .cargo/config.toml"
        );
    }
}

#[test]
fn makefile_provides_level1_bootstrap_contract() {
    let makefile = fs::read_to_string(repo_root().join("Makefile")).expect("read Makefile");
    assert!(
        makefile.contains("SHELL := /bin/bash"),
        "Makefile must pin SHELL := /bin/bash"
    );
    for target in [
        ".PHONY:",
        "bootstrap:",
        "check:",
        "hook-check:",
        "install-rust:",
        "install-just:",
        "help:",
    ] {
        assert!(
            makefile.contains(target),
            "Makefile missing Level-1 target `{target}`"
        );
    }
}

#[test]
fn blaze_recipes_use_blaze_when_present_and_fallback_when_absent() {
    let just_bin = find_executable_on_path("just").expect("just must be installed");
    let tmp = TempDir::new("rslbp-blaze-contract").expect("create temp dir");
    let log_file = tmp.path().join("invocations.log");

    // Helper script template that logs every invocation to $TEST_LOG.
    let stub_cargo = "#!/bin/sh\nprintf 'CARGO:%s\\n' \"$*\" >> \"$TEST_LOG\"\n";
    let stub_blaze = "#!/bin/sh\nif [ \"$1\" = \"--version\" ]; then\n  echo 'blaze 0.20261127.0 (stub)'\n  exit 0\nfi\nprintf 'BLAZE:%s\\n' \"$*\" >> \"$TEST_LOG\"\n";

    // Case 1: `blaze` PRESENT on isolated PATH.
    let bin_with_blaze = tmp.path().join("with-blaze");
    fs::create_dir_all(&bin_with_blaze).expect("create with-blaze dir");
    std::os::unix::fs::symlink(&just_bin, bin_with_blaze.join("just")).expect("symlink just");
    write_executable(&bin_with_blaze.join("cargo"), stub_cargo).expect("write stub cargo");
    write_executable(&bin_with_blaze.join("blaze"), stub_blaze).expect("write stub blaze");
    let path_with_blaze = format!("{}:/usr/bin:/bin", bin_with_blaze.display());

    for (recipe, extra_args, expected_line) in [
        ("blaze-check", &[][..], "BLAZE:check"),
        ("blaze-test", &[][..], "BLAZE:test"),
        (
            "blaze-run",
            &["--version"][..],
            "BLAZE:run --bin rslbp -- --version",
        ),
    ] {
        let _ = fs::remove_file(&log_file);
        let mut cmd = Command::new(&just_bin);
        cmd.arg(recipe)
            .args(extra_args)
            .current_dir(repo_root())
            .env("PATH", &path_with_blaze)
            .env("TEST_LOG", &log_file);
        let out = cmd.output().expect("run just with blaze present");
        assert!(
            out.status.success(),
            "`just {recipe}` with blaze present failed: stdout={} stderr={}",
            String::from_utf8_lossy(&out.stdout),
            String::from_utf8_lossy(&out.stderr)
        );
        let log = fs::read_to_string(&log_file).expect("read invocation log");
        assert!(
            log.lines().any(|line| line == expected_line),
            "`just {recipe}` expected `{expected_line}`, got:\n{log}"
        );
        assert!(
            !log.contains("CARGO:"),
            "`just {recipe}` must not invoke cargo when blaze is present:\n{log}"
        );
    }

    let status_present = Command::new(&just_bin)
        .arg("blaze-status")
        .current_dir(repo_root())
        .env("PATH", &path_with_blaze)
        .env("TEST_LOG", &log_file)
        .output()
        .expect("run just blaze-status with blaze present");
    assert!(
        status_present.status.success(),
        "just blaze-status (present) failed: {}",
        String::from_utf8_lossy(&status_present.stderr)
    );
    let status_present_out = String::from_utf8_lossy(&status_present.stdout);
    assert!(
        status_present_out.contains("blaze 0.20261127.0")
            && status_present_out.contains("rust-toolchain.toml"),
        "just blaze-status must report blaze version and rust-toolchain.toml comparison:\n{status_present_out}"
    );

    // Case 2: `blaze` ABSENT from isolated PATH — must gracefully fall back to Cargo.
    let bin_without_blaze = tmp.path().join("without-blaze");
    fs::create_dir_all(&bin_without_blaze).expect("create without-blaze dir");
    std::os::unix::fs::symlink(&just_bin, bin_without_blaze.join("just")).expect("symlink just");
    write_executable(&bin_without_blaze.join("cargo"), stub_cargo).expect("write stub cargo");
    let path_without_blaze = format!("{}:/usr/bin:/bin", bin_without_blaze.display());

    for (recipe, extra_args, expected_prefix) in [
        ("blaze-check", &[][..], "CARGO:check"),
        ("blaze-test", &[][..], "CARGO:test"),
        (
            "blaze-run",
            &["--version"][..],
            "CARGO:run --bin rslbp -- --version",
        ),
    ] {
        let _ = fs::remove_file(&log_file);
        let out = Command::new(&just_bin)
            .arg(recipe)
            .args(extra_args)
            .current_dir(repo_root())
            .env("PATH", &path_without_blaze)
            .env("TEST_LOG", &log_file)
            .output()
            .expect("run just with blaze absent");
        assert!(
            out.status.success(),
            "`just {recipe}` fallback failed: stdout={} stderr={}",
            String::from_utf8_lossy(&out.stdout),
            String::from_utf8_lossy(&out.stderr)
        );
        let combined = format!(
            "{}{}",
            String::from_utf8_lossy(&out.stdout),
            String::from_utf8_lossy(&out.stderr)
        );
        assert!(
            combined
                .to_ascii_lowercase()
                .contains("falling back to cargo"),
            "`just {recipe}` must print a fallback notice when blaze is absent; got:\n{combined}"
        );
        let log = fs::read_to_string(&log_file).expect("read invocation log");
        assert!(
            log.lines().any(|line| line.starts_with(expected_prefix)),
            "`just {recipe}` fallback expected line starting with `{expected_prefix}`, got:\n{log}"
        );
    }

    let status_absent = Command::new(&just_bin)
        .arg("blaze-status")
        .current_dir(repo_root())
        .env("PATH", &path_without_blaze)
        .env("TEST_LOG", &log_file)
        .output()
        .expect("run just blaze-status with blaze absent");
    assert!(
        status_absent.status.success(),
        "just blaze-status (absent) must exit 0: {}",
        String::from_utf8_lossy(&status_absent.stderr)
    );
    let status_absent_out = String::from_utf8_lossy(&status_absent.stdout);
    assert!(
        status_absent_out
            .to_ascii_lowercase()
            .contains("not installed")
            && status_absent_out.contains("just install-blaze"),
        "just blaze-status (absent) must report blaze is not installed and mention install-blaze:\n{status_absent_out}"
    );
}

#[test]
fn justfile_boundary_stress_sync_and_doctor_contracts_hold() {
    let root = repo_root();
    let justfile = fs::read_to_string(root.join("Justfile")).expect("read Justfile");

    // RP-10: standalone `check-boundaries` and normal,build edges everywhere.
    for required in [
        "check-boundaries:",
        "cargo tree -p rs-launch-blueprint --no-default-features -e normal,build",
        "cargo tree -p rs-launch-blueprint-core -e normal,build",
        "cargo check -p rs-launch-blueprint --no-default-features",
        "cargo test -p rs-launch-blueprint --no-default-features --doc",
        "--edges normal,build",
    ] {
        assert!(
            justfile.contains(required),
            "Justfile missing RP-10 boundary clause `{required}`"
        );
    }
    assert!(
        !justfile.contains("--edges normal "),
        "Justfile must not use `--edges normal` without `,build`"
    );

    // RP-13: `test-stress` recipe runs nextest stress count across workspace + all features.
    assert!(
        justfile.contains("test-stress ")
            && justfile
                .contains("cargo nextest run --locked --workspace --all-features --stress-count"),
        "Justfile must define `test-stress` using cargo-nextest `--stress-count`"
    );

    // RP-09: `generate-client` delegates to idempotent `scripts/sync_generated.py`.
    for required in [
        "python3 scripts/sync_generated.py",
        "--inputs openapi/openapi.json",
        "--inputs openapi-to-rust.toml",
        "--inputs Justfile",
        "--output-dir clients/rust",
        "--stamp target/.openapi-client.sha256",
        "--version-cmd \"openapi-to-rust --version\"",
        "--required-file Cargo.toml",
        "--exclude target",
        "--exclude Cargo.lock",
        "--sync-env-var RSLBP_CLIENT_SYNCED",
        "--gen-cmd",
    ] {
        assert!(
            justfile.contains(required),
            "Justfile `generate-client` missing RP-09 sync clause `{required}`"
        );
    }

    // RP-15: `doctor` compares local tool versions against CI workflow / composite action pins.
    for required in [
        "doctor:",
        ".github/workflows/ci.yml",
        ".github/actions/setup-ci-tools/action.yml",
        "actionlint",
        "ast-grep",
        "editorconfig-checker",
        "lefthook",
        "zizmor",
        "dprint",
        "typos",
        "lychee",
        "cargo-nextest",
        "cargo-deny",
    ] {
        assert!(
            justfile.contains(required),
            "Justfile `doctor` missing RP-15 pin-aware check `{required}`"
        );
    }

    // Behavioral check: `just doctor` is advisory (exit 0), reports `[ok]` on pin match,
    // `[warn]` on local-vs-CI version drift (including newer local lefthook), and `[missing]`.
    let just_bin = find_executable_on_path("just").expect("just must be installed");
    let python_bin = find_python();
    let tmp = TempDir::new("rslbp-doctor-contract").expect("create temp dir");
    let bin_dir = tmp.path().join("bin");
    let fake_home = tmp.path().join("home");
    let fake_cargo_home = tmp.path().join("cargo");
    fs::create_dir_all(&bin_dir).expect("create bin dir");
    fs::create_dir_all(&fake_home).expect("create fake home");
    fs::create_dir_all(&fake_cargo_home).expect("create fake cargo home");

    std::os::unix::fs::symlink(&just_bin, bin_dir.join("just")).expect("symlink just");
    std::os::unix::fs::symlink(&python_bin, bin_dir.join("python3")).expect("symlink python3");
    write_executable(&bin_dir.join("actionlint"), "#!/bin/sh\necho '1.7.12'\n")
        .expect("write stub actionlint");
    write_executable(&bin_dir.join("dprint"), "#!/bin/sh\necho 'dprint 0.1.0'\n")
        .expect("write stub dprint");
    write_executable(&bin_dir.join("lefthook"), "#!/bin/sh\necho '2.2.2'\n")
        .expect("write stub lefthook");

    let isolated_path = format!("{}:/usr/bin:/bin", bin_dir.display());
    let output = Command::new(&just_bin)
        .arg("doctor")
        .current_dir(&root)
        .env("PATH", &isolated_path)
        .env("HOME", &fake_home)
        .env("CARGO_HOME", &fake_cargo_home)
        .output()
        .expect("run just doctor");
    assert!(
        output.status.success(),
        "`just doctor` must exit 0 (advisory) even on version drift or missing tools: stderr={}",
        String::from_utf8_lossy(&output.stderr)
    );
    let stdout = String::from_utf8_lossy(&output.stdout);
    assert!(
        stdout
            .lines()
            .any(|l| l.contains("[ok]") && l.contains("actionlint") && l.contains("1.7.12")),
        "just doctor must report `[ok]` for matching actionlint pin:\n{stdout}"
    );
    assert!(
        stdout.lines().any(|l| {
            l.contains("[warn]")
                && l.contains("dprint")
                && l.contains("0.1.0")
                && l.contains("version drift")
        }),
        "just doctor must report `[warn]` version drift for mismatched dprint:\n{stdout}"
    );
    assert!(
        stdout.lines().any(|l| {
            l.contains("[warn]")
                && l.contains("lefthook")
                && l.contains("2.2.2")
                && l.contains("version drift")
        }),
        "just doctor must warn without failing on newer local lefthook 2.2.2:\n{stdout}"
    );
    assert!(
        stdout
            .lines()
            .any(|l| l.contains("[missing]") && l.contains("cargo-nextest")),
        "just doctor must report `[missing]` for absent cargo-nextest:\n{stdout}"
    );

    // Behavioral check: `RSLBP_CLIENT_SYNCED=1 just generate-client` delegates to
    // `scripts/sync_generated.py` and short-circuits cleanly without needing `openapi-to-rust`.
    let sync_skip = Command::new(&just_bin)
        .arg("generate-client")
        .current_dir(&root)
        .env("PATH", &isolated_path)
        .env("RSLBP_CLIENT_SYNCED", "1")
        .output()
        .expect("run just generate-client with RSLBP_CLIENT_SYNCED=1");
    assert!(
        sync_skip.status.success(),
        "`RSLBP_CLIENT_SYNCED=1 just generate-client` failed: stdout={} stderr={}",
        String::from_utf8_lossy(&sync_skip.stdout),
        String::from_utf8_lossy(&sync_skip.stderr)
    );
}

/// P14-TS02: `just check-fast` runs one lint and one test pass, and `just coverage` builds with
/// the everyday settings, as ci.yml's coverage job does.
#[test]
fn justfile_check_fast_and_coverage_commands_hold() {
    let dry_run = |args: &[&str]| {
        let output = Command::new("just")
            .arg("--dry-run")
            .args(args)
            .current_dir(repo_root())
            .output()
            .expect("just --dry-run must run");
        // `just --dry-run` prints the commands to stderr.
        let commands = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        assert!(
            output.status.success(),
            "just --dry-run {args:?} failed: {commands}"
        );
        commands
    };

    assert_eq!(
        dry_run(&["check-fast"]),
        "cargo clippy --workspace --all-targets --locked -- -D warnings\n\
         cargo nextest run --locked --workspace"
    );
    let coverage = dry_run(&["coverage"]);
    assert!(
        !coverage.contains("CARGO_PROFILE_DEV_DEBUG"),
        "`just coverage` must not add debug info: it doubles the build and changes no line count"
    );
    assert!(
        coverage.contains("export RUSTC_WRAPPER=\"\""),
        "`just coverage` must clear RUSTC_WRAPPER so local sccache cannot interfere with llvm-cov"
    );
}

/// P14-TS02: `just build` defaults to the everyday profile and hands every other argument to
/// Cargo unchanged, including one that contains a space.
#[test]
fn justfile_build_passes_its_profile_and_arguments_to_cargo() {
    let just_bin = find_executable_on_path("just").expect("just must be installed");
    let tmp = TempDir::new("rslbp-build-contract").expect("create temp dir");
    let log_file = tmp.path().join("arguments.log");
    write_executable(
        &tmp.path().join("cargo"),
        "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$TEST_LOG\"\n",
    )
    .expect("write stub cargo");

    for (args, expected) in [
        (&[][..], &["dev"][..]),
        (
            &["debugging", "--workspace"][..],
            &["debugging", "--workspace"][..],
        ),
        (
            &["dev", "--target-dir", "/tmp/profile output"][..],
            &["dev", "--target-dir", "/tmp/profile output"][..],
        ),
    ] {
        let output = Command::new(&just_bin)
            .arg("build")
            .args(args)
            .current_dir(repo_root())
            .env("PATH", format!("{}:/usr/bin:/bin", tmp.path().display()))
            .env("TEST_LOG", &log_file)
            .output()
            .expect("run just build");
        assert!(
            output.status.success(),
            "`just build {args:?}` failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        let log = fs::read_to_string(&log_file).expect("read recorded arguments");
        let received: Vec<&str> = log.lines().collect();
        assert_eq!(
            received,
            [&["build", "--locked", "--profile"][..], expected].concat()
        );
    }
}

/// A command that runs in `dir`, free of the settings that `just ci-local` and Git hooks export.
/// Without this, a test started from a Git hook would act on the real repository.
fn isolated_command(program: impl AsRef<OsStr>, dir: &Path) -> Command {
    let mut command = Command::new(program);
    command.current_dir(dir);
    for name in [
        "CARGO_TARGET_DIR",
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
    ] {
        command.env_remove(name);
    }
    command
}

/// Run a command to its end, require success, and return what it printed.
fn run_ok(command: &mut Command) -> String {
    let output = command.output().expect("command must start");
    let text = format!(
        "{}{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    assert!(output.status.success(), "{command:?} failed:\n{text}");
    text
}

fn git(dir: &Path, args: &[&str]) -> String {
    let identity = [
        "-c",
        "user.name=test",
        "-c",
        "user.email=test@example.invalid",
        "-c",
        "commit.gpgsign=false",
        "-c",
        "core.hooksPath=/dev/null",
    ];
    run_ok(isolated_command("git", dir).args(identity).args(args))
}

/// This repository's `Justfile`, run in another folder.
fn just_in(dir: &Path) -> Command {
    let just_bin = find_executable_on_path("just").expect("just must be installed");
    let mut command = isolated_command(just_bin, dir);
    command
        .arg("--justfile")
        .arg(repo_root().join("Justfile"))
        .arg("--working-directory")
        .arg(dir);
    command
}

/// A committed workspace with one package, `demo`, which depends on `outside`, a package that
/// isn't part of the workspace. Returns the workspace folder.
fn cleanup_workspace(tmp: &TempDir) -> PathBuf {
    let repo = tmp.path().join("repo");
    for dir in ["repo/src", "repo/scripts", "outside/src"] {
        fs::create_dir_all(tmp.path().join(dir)).expect("create fixture folder");
    }
    let write = |path: &str, text: &str| {
        fs::write(tmp.path().join(path), text).expect("write fixture file");
    };
    write(
        "outside/Cargo.toml",
        "[package]\nname = \"outside\"\nversion = \"0.1.0\"\nedition = \"2024\"\n",
    );
    write("outside/src/lib.rs", "");
    write(
        "repo/Cargo.toml",
        "[package]\nname = \"demo\"\nversion = \"0.1.0\"\nedition = \"2024\"\n\n\
         [dependencies]\noutside = { path = \"../outside\" }\n\n[workspace]\n",
    );
    write("repo/src/main.rs", "fn main() {}\n");
    write("repo/.gitignore", "/target\n/started\n/go\n");
    for script in ["clean_target.py", "seed_target.py"] {
        fs::copy(
            repo_root().join("scripts").join(script),
            repo.join("scripts").join(script),
        )
        .expect("copy a build output script");
    }
    git(&repo, &["init", "--quiet"]);
    run_ok(&mut cargo_build(&repo));
    commit_all(&repo, "first");
    repo
}

fn cargo_build(repo: &Path) -> Command {
    let mut command = isolated_command(option_env!("CARGO").unwrap_or("cargo"), repo);
    command.args(["build", "--offline"]);
    command
}

/// Commit a build script that holds the build open until the test writes `go`, for 30 s at most.
/// Then start that build, and return once it is running.
fn start_held_build(repo: &Path) -> Child {
    fs::write(
        repo.join("build.rs"),
        "fn main() {\n    std::fs::write(\"started\", \"\").unwrap();\n    \
         for _ in 0..600 {\n        if std::path::Path::new(\"go\").exists() { return; }\n        \
         std::thread::sleep(std::time::Duration::from_millis(50));\n    }\n    \
         panic!(\"never released\");\n}\n",
    )
    .expect("write build script");
    commit_all(repo, "held build");

    let build = cargo_build(repo)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("start cargo build");
    for _ in 0..400 {
        if repo.join("started").exists() {
            break;
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    assert!(repo.join("started").exists(), "the build must have started");
    build
}

fn commit_all(repo: &Path, message: &str) {
    git(repo, &["add", "--all"]);
    git(repo, &["commit", "--quiet", "--message", message]);
}

/// What the `post-merge` hook in `lefthook.yml` runs after a pull.
fn clean_after_move(repo: &Path, old: &str, new: &str) -> String {
    run_ok(isolated_command("python3", repo).args(["scripts/clean_target.py", "version", old, new]))
}

fn set_demo_version(repo: &Path, old: &str, new: &str) {
    let manifest = repo.join("Cargo.toml");
    let text = fs::read_to_string(&manifest).expect("read fixture manifest");
    fs::write(
        &manifest,
        text.replace(
            &format!("version = \"{old}\""),
            &format!("version = \"{new}\""),
        ),
    )
    .expect("write fixture manifest");
}

/// P14-TS04: `just clean` and the version-change hook remove this workspace's own output and keep
/// compiled packages from outside it. The hook does nothing while the version stays the same.
#[test]
fn just_clean_and_the_version_hook_keep_outside_packages() {
    let tmp = TempDir::new("rslbp-clean").expect("create temp dir");
    let repo = cleanup_workspace(&tmp);
    let rebuilt = || {
        let text = run_ok(&mut cargo_build(&repo));
        ["demo", "outside"].map(|name| text.contains(&format!("Compiling {name} ")))
    };

    fs::write(repo.join("notes.md"), "").expect("write notes");
    commit_all(&repo, "same version");
    clean_after_move(&repo, "HEAD~1", "HEAD");
    assert_eq!(rebuilt(), [false, false], "same version: nothing to clean");

    set_demo_version(&repo, "0.1.0", "0.2.0");
    run_ok(&mut cargo_build(&repo));
    commit_all(&repo, "new version");
    let text = clean_after_move(&repo, "HEAD~1", "HEAD");
    assert!(text.contains("version changed"), "{text}");
    assert_eq!(rebuilt(), [true, false], "new version: only `demo` goes");

    let check_folders = ["lib-check", "install-check", "llvm-cov-target", "ci-local"];
    for folder in check_folders {
        let folder = repo.join("target").join(folder);
        fs::create_dir_all(&folder).expect("create check folder");
        fs::copy(
            repo.join("target/CACHEDIR.TAG"),
            folder.join("CACHEDIR.TAG"),
        )
        .expect("tag check folder");
    }
    run_ok(just_in(&repo).arg("clean"));
    for folder in check_folders {
        assert!(!repo.join("target").join(folder).exists(), "{folder} stays");
    }
    assert_eq!(rebuilt(), [true, false], "`just clean`: only `demo` goes");
}

/// P14-TS04: the cleanup only touches folders that Cargo made. Pointed at anything else, it
/// changes nothing and fails.
#[test]
fn cleanup_refuses_a_folder_that_cargo_did_not_make() {
    let tmp = TempDir::new("rslbp-clean-guard").expect("create temp dir");
    let repo = cleanup_workspace(&tmp);
    let notes = tmp.path().join("notes");
    fs::create_dir_all(notes.join("debug")).expect("create notes folder");
    fs::write(notes.join("debug/keep.md"), "").expect("write note");

    for recipe in ["clean", "clean-all"] {
        let output = just_in(&repo)
            .arg(recipe)
            .env("CARGO_TARGET_DIR", &notes)
            .output()
            .expect("run just");
        let stderr = String::from_utf8_lossy(&output.stderr);
        assert!(!output.status.success(), "`just {recipe}` must fail");
        assert!(stderr.contains("CACHEDIR.TAG"), "{stderr}");
        assert!(notes.join("debug/keep.md").exists(), "{recipe} kept it");
    }
    assert!(repo.join("target/debug").exists(), "the real one stays too");

    let untagged = repo.join("target/lib-check");
    fs::create_dir_all(&untagged).expect("create untagged folder");
    let printed = run_ok(just_in(&repo).arg("clean"));
    assert!(untagged.exists(), "an untagged check folder stays");
    assert!(
        printed.contains("target/lib-check: it has no CACHEDIR.TAG"),
        "{printed}"
    );

    // Cargo's own configuration can move the folder. The check must follow it.
    fs::create_dir_all(repo.join(".cargo")).expect("create config folder");
    fs::write(
        repo.join(".cargo/config.toml"),
        format!("[build]\ntarget-dir = {:?}\n", notes),
    )
    .expect("write config");
    for recipe in ["clean", "clean-all"] {
        let output = just_in(&repo).arg(recipe).output().expect("run just");
        assert!(!output.status.success(), "`just {recipe}` must fail");
    }
    let left: Vec<_> = fs::read_dir(notes.join("debug"))
        .expect("read notes")
        .map(|entry| entry.expect("read entry").file_name())
        .collect();
    assert_eq!(left, ["keep.md"], "Cargo never touched the other folder");
}

/// P14-TS04: `cargo clean` breaks a build that is running. `just clean-all` waits for it, and the
/// version-change hook leaves everything alone.
#[test]
fn cleanup_does_not_break_a_running_build() {
    let tmp = TempDir::new("rslbp-clean-all").expect("create temp dir");
    let repo = cleanup_workspace(&tmp);
    set_demo_version(&repo, "0.1.0", "0.2.0");
    let build = start_held_build(&repo);

    let text = clean_after_move(&repo, "HEAD~1", "HEAD");
    assert!(text.contains("a build is running"), "{text}");

    let mut clean = just_in(&repo)
        .arg("clean-all")
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("start just clean-all");
    // Keep this open to the end: a build has several locks, so a second message can follow.
    let mut messages = BufReader::new(clean.stdout.take().expect("piped stdout"));
    let mut line = String::new();
    messages
        .read_line(&mut line)
        .expect("read from just clean-all");
    assert!(line.contains("Waiting for a running build"), "{line}");
    assert!(repo.join("target/debug").exists(), "nothing removed yet");

    fs::write(repo.join("go"), "").expect("release the build");
    let build = build.wait_with_output().expect("wait for cargo build");
    assert!(
        build.status.success(),
        "the build must finish: {}",
        String::from_utf8_lossy(&build.stderr)
    );
    let clean = clean.wait_with_output().expect("wait for just clean-all");
    drop(messages);
    assert!(
        clean.status.success(),
        "`just clean-all` must succeed: {}",
        String::from_utf8_lossy(&clean.stderr)
    );
    assert!(!repo.join("target").exists(), "`just clean-all` removes it");
}

/// Run `just seed-target <source>` in `dir`, expect it to refuse, and return what it said.
fn seed_refusal(dir: &Path, source: &Path) -> String {
    let output = just_in(dir)
        .arg("seed-target")
        .arg(source)
        .output()
        .expect("run just seed-target");
    let stderr = String::from_utf8_lossy(&output.stderr).into_owned();
    assert!(!output.status.success(), "it must refuse: {stderr}");
    stderr
}

/// P14-TS05: a new worktree gets the compiled outside packages of another checkout, but none of
/// the workspace's own output, so it always runs its own code.
#[test]
fn seed_target_copies_only_outside_packages() {
    let tmp = TempDir::new("rslbp-seed").expect("create temp dir");
    let repo = cleanup_workspace(&tmp);
    let worktree = tmp.path().join("worktree");
    git(&repo, &["worktree", "add", "--quiet", "../worktree"]);
    fs::write(
        worktree.join("src/main.rs"),
        "fn main() { println!(\"from the worktree\"); }\n",
    )
    .expect("change the worktree");

    run_ok(just_in(&worktree).arg("seed-target").arg("../repo"));
    let mut left: Vec<_> = fs::read_dir(worktree.join("target"))
        .expect("read target")
        .map(|entry| entry.expect("read entry").file_name())
        .collect();
    left.sort();
    assert_eq!(left, [".rustc_info.json", "CACHEDIR.TAG", "debug"]);

    let text = run_ok(&mut cargo_build(&worktree));
    assert!(text.contains("Compiling demo "), "{text}");
    assert!(!text.contains("Compiling outside "), "{text}");
    let printed = run_ok(&mut isolated_command(
        worktree.join("target/debug/demo"),
        &worktree,
    ));
    assert!(printed.contains("from the worktree"), "{printed}");
    let text = run_ok(&mut cargo_build(&repo));
    assert!(!text.contains("Compiling"), "the source is intact: {text}");
}

/// P14-TS05: `just seed-target` refuses when this worktree has a `target`, when the source isn't
/// another checkout of this repository or was never built, and while a build is running there.
/// A refusal changes nothing.
#[test]
fn seed_target_refuses_unsafe_sources() {
    let tmp = TempDir::new("rslbp-seed-guard").expect("create temp dir");
    let repo = cleanup_workspace(&tmp);
    let worktree = tmp.path().join("worktree");
    git(&repo, &["worktree", "add", "--quiet", "../worktree"]);
    let target = worktree.join("target");

    let stderr = seed_refusal(&repo, &worktree);
    assert!(stderr.contains("already has"), "{stderr}");
    let stderr = seed_refusal(&worktree, &worktree);
    assert!(stderr.contains("nothing to copy"), "{stderr}");
    let stderr = seed_refusal(&worktree, &tmp.path().join("outside"));
    assert!(stderr.contains("not a checkout of this"), "{stderr}");

    let build = start_held_build(&repo);
    let stderr = seed_refusal(&worktree, &repo);
    assert!(stderr.contains("a build is running"), "{stderr}");
    assert!(!target.exists(), "a refusal leaves nothing behind");
    fs::write(repo.join("go"), "").expect("release the build");
    let build = build.wait_with_output().expect("wait for cargo build");
    assert!(build.status.success(), "the build must finish");

    // A failure part of the way through must not leave output that Cargo would trust.
    fs::write(worktree.join("Cargo.lock"), "not a lock file").expect("break the lock file");
    seed_refusal(&worktree, &repo);
    assert!(!target.join("debug").exists(), "no half-finished output");
}

/// P14-TS04: every step of `just ci-local` uses GitHub CI's build settings and its own folder,
/// which is removed after a pass and kept after a failure.
#[test]
fn ci_local_builds_in_its_own_folder_and_removes_it_after_a_pass() {
    let tmp = TempDir::new("rslbp-ci-local").expect("create temp dir");
    let repo = cleanup_workspace(&tmp);
    // `just ci-local` looks for its tools here first.
    let bin = tmp.path().join("home/.local/bin");
    fs::create_dir_all(&bin).expect("create stub folder");
    // The last step removes the folder with the real Cargo, which needs `rustc` beside it.
    for tool in ["cargo", "rustc"] {
        let real = Path::new(env!("CARGO")).with_file_name(tool);
        std::os::unix::fs::symlink(real, bin.join(tool)).expect("symlink toolchain program");
    }
    let python_bin = find_python();
    std::os::unix::fs::symlink(python_bin, bin.join("python3")).expect("symlink python3");
    for tool in [
        "cargo-nextest",
        "cargo-deny",
        "cargo-machete",
        "dprint",
        "ast-grep",
        "editorconfig-checker",
        "ryl",
        "typos",
        "actionlint",
        "zizmor",
        "shellcheck",
        "mdbook",
        "lychee",
        "gitleaks",
        "uv",
    ] {
        write_executable(&bin.join(tool), "#!/bin/sh\n").expect("write stub tool");
    }
    write_executable(
        &bin.join("rustup"),
        "#!/bin/sh\necho rustfmt-stub\necho clippy-stub\n",
    )
    .expect("write stub rustup");
    write_executable(
        &bin.join("just"),
        "#!/bin/sh\n\
         echo \"$1|$CARGO_TARGET_DIR|$CARGO_INCREMENTAL|$CARGO_PROFILE_DEV_DEBUG\" >> \"$TEST_LOG\"\n\
         mkdir -p \"$CARGO_TARGET_DIR\"\n\
         cp target/CACHEDIR.TAG \"$CARGO_TARGET_DIR\"\n\
         [ \"$1\" != \"$TEST_FAILING_STEP\" ]\n",
    )
    .expect("write stub just");

    let log_file = tmp.path().join("steps.log");
    // macOS reports its temp folder `/var` as `/private/var`.
    let repo = fs::canonicalize(repo).expect("resolve fixture folder");
    let own_folder = repo.join("target/ci-local");
    let run = |failing_step: &str| {
        let _ = fs::remove_file(&log_file);
        let output = just_in(&repo)
            .arg("ci-local")
            .env("HOME", tmp.path().join("home"))
            .env("CARGO_HOME", tmp.path().join("home/cargo"))
            .env("PATH", format!("{}:/usr/bin:/bin", bin.display()))
            // A compiler wrapper from the caller, such as `sccache`, isn't in the stub folder.
            .env("RUSTC_WRAPPER", "")
            .env("LOCAL_CI_OS_OVERRIDE", "macos")
            .env("TEST_LOG", &log_file)
            .env("TEST_FAILING_STEP", failing_step)
            .output()
            .expect("run just ci-local");
        let stderr = String::from_utf8_lossy(&output.stderr).into_owned();
        let steps = fs::read_to_string(&log_file)
            .unwrap_or_else(|err| panic!("just ci-local ran no step ({err}): {stderr}"));
        (output.status.success(), steps, stderr)
    };

    let (passed, steps, _) = run("test");
    assert!(!passed, "a failing step must fail the run");
    assert!(
        own_folder.is_dir(),
        "a failure keeps the folder for a retry"
    );
    assert!(steps.lines().any(|step| step.starts_with("lint|")));

    let (passed, steps, stderr) = run("");
    assert!(passed, "every step passed, so the run must too:\n{stderr}");
    assert!(!own_folder.exists(), "a pass removes the folder");
    assert!(repo.join("target/debug").is_dir(), "everyday builds stay");
    let settings = format!("|{}|0|0", own_folder.display());
    for step in steps.lines() {
        assert!(step.ends_with(&settings), "{step} must end with {settings}");
    }
}

/// P14-TS04: `just doctor` reports the size of `target/debug`, a plain `cargo` that isn't the
/// pinned version, a missing version-change hook, and worktrees that look finished.
#[test]
fn just_doctor_reports_disk_use_and_leftover_worktrees() {
    let tmp = TempDir::new("rslbp-doctor-disk").expect("create temp dir");
    let repo = tmp.path().join("repo");
    let bin = tmp.path().join("bin");
    fs::create_dir_all(&bin).expect("create stub folder");
    fs::create_dir_all(repo.join("target/debug")).expect("create target folder");
    fs::write(repo.join("target/debug/program"), vec![1_u8; 3 << 20]).expect("write 3 MiB");
    fs::write(repo.join(".gitignore"), "/target\n").expect("write .gitignore");
    fs::write(
        repo.join("rust-toolchain.toml"),
        "[toolchain]\nchannel = \"1.100.1\"\n",
    )
    .expect("write toolchain pin");
    git(&repo, &["init", "--quiet"]);
    commit_all(&repo, "first");
    git(&repo, &["update-ref", "refs/remotes/origin/main", "HEAD"]);
    for name in ["finished", "edited", "unmerged"] {
        let path = format!("../{name}");
        git(&repo, &["worktree", "add", "--quiet", "-b", name, &path]);
    }
    fs::write(tmp.path().join("edited/draft.md"), "").expect("write draft");
    fs::write(tmp.path().join("unmerged/work.md"), "").expect("write work");
    commit_all(&tmp.path().join("unmerged"), "work");

    let python_bin = find_python();
    std::os::unix::fs::symlink(python_bin, bin.join("python3")).expect("symlink python3");
    write_executable(&bin.join("cargo"), "#!/bin/sh\necho 'cargo 1.90.0'\n")
        .expect("write stub cargo");
    let report = run_ok(
        just_in(&repo)
            .args(["--set", "debug_size_limit_mib", "2", "doctor"])
            .env("HOME", tmp.path())
            .env("CARGO_HOME", tmp.path().join("cargo"))
            .env("PATH", format!("{}:/usr/bin:/bin", bin.display())),
    );

    let from_worktree = run_ok(just_in(&tmp.path().join("edited")).arg("doctor"));
    assert!(
        from_worktree
            .lines()
            .all(|line| !(line.contains("/repo") && line.contains("looks finished"))),
        "the main checkout is not a leftover:\n{from_worktree}"
    );

    let line_with = |parts: &[&str]| {
        report
            .lines()
            .any(|line| parts.iter().all(|part| line.contains(part)))
    };
    assert!(
        line_with(&["[warn]", "target/debug", "just clean"]),
        "{report}"
    );
    assert!(line_with(&["[warn]", "1.90.0", "1.100.1"]), "{report}");
    assert!(line_with(&["[missing]", "just hooks-install"]), "{report}");
    assert!(line_with(&["/finished", "looks finished"]), "{report}");
    for name in ["/repo", "/edited", "/unmerged"] {
        assert!(line_with(&[name]), "{name} must be listed:\n{report}");
        assert!(!line_with(&[name, "looks finished"]), "{name}:\n{report}");
    }
}

/// P14-TS06: a `lefthook` newer than the pin is fine. An older or unreadable one is not, and the
/// message says how to install the right one.
#[test]
fn hook_checks_accept_the_pinned_lefthook_or_newer() {
    let tmp = TempDir::new("rslbp-lefthook").expect("create temp dir");
    // The recipe looks for its tools here first.
    let bin = tmp.path().join(".local/bin");
    fs::create_dir_all(&bin).expect("create bin dir");
    let just_bin = find_executable_on_path("just").expect("just must be installed");

    for (version, accepted) in [
        ("2.1.14", true),
        ("2.1.15", true),
        ("2.3.3", true),
        ("10.0.0", true),
        ("2.1.9", false),
        ("1.99.99", false),
        ("unknown", false),
    ] {
        write_executable(
            &bin.join("lefthook"),
            &format!("#!/bin/sh\necho '{version}'\n"),
        )
        .expect("write stub lefthook");
        let output = Command::new(&just_bin)
            .arg("_lefthook-minimum")
            .current_dir(repo_root())
            .env("HOME", tmp.path())
            .output()
            .expect("run just");
        let stderr = String::from_utf8_lossy(&output.stderr);
        assert_eq!(output.status.success(), accepted, "{version}: {stderr}");
        assert!(
            accepted || stderr.contains("just install-tool"),
            "{version}: {stderr}"
        );
    }
}

/// `just check-deps` compares versions, so an old tool or an old Python can't pass as installed.
#[test]
fn check_deps_rejects_tools_older_than_their_pin() {
    let tmp = TempDir::new("rslbp-check-deps").expect("create temp dir");
    // The recipe looks for its tools here first.
    let bin = tmp.path().join(".local/bin");
    fs::create_dir_all(&bin).expect("create bin dir");
    for (tool, body) in [
        ("rustup", "exit 0"),
        ("cargo", "exec \"cargo-$1\" --version"),
        ("cargo-machete", "echo 0.9.2"),
        ("cargo-hack", "echo 'cargo-hack 99.0.0'"),
        ("lychee", "echo 'lychee unknown'"),
        ("python3", "echo 'Python 3.9.6'"),
    ] {
        write_executable(&bin.join(tool), &format!("#!/bin/sh\n{body}\n")).expect("write stub");
    }
    let output = Command::new(find_executable_on_path("just").expect("just must be installed"))
        .arg("check-deps")
        .current_dir(repo_root())
        .env("HOME", tmp.path())
        .env("CARGO_HOME", tmp.path().join("cargo"))
        .env("PATH", "/usr/bin:/bin")
        .output()
        .expect("run just check-deps");
    let report = String::from_utf8_lossy(&output.stdout);
    assert!(!output.status.success(), "{report}");
    for tool in ["cargo-machete", "lychee", "python3"] {
        assert!(
            report.contains(&format!("TOO OLD {tool} ")),
            "{tool}:\n{report}"
        );
    }
    assert!(!report.contains("cargo-hack"), "newer is fine:\n{report}");
}

/// `just setup` installs every rustup component that `just check-deps` requires.
#[test]
fn setup_installs_the_rustup_components_check_deps_requires() {
    let tmp = TempDir::new("rslbp-setup").expect("create temp dir");
    let bin = tmp.path().join(".local/bin");
    fs::create_dir_all(&bin).expect("create bin dir");
    // `rustup component add` fails here, which also stops the recipe before it installs any tools.
    for (tool, body) in [
        (
            "rustup",
            "echo \"rustup $*\"\n[ \"$1 $2\" != \"component add\" ]",
        ),
        ("rustc", "exit 0"),
        ("cargo", "exit 0"),
        ("just", "exit 0"),
        ("shellcheck", "exit 0"),
    ] {
        write_executable(&bin.join(tool), &format!("#!/bin/sh\n{body}\n")).expect("write stub");
    }
    let output = Command::new(find_executable_on_path("just").expect("just must be installed"))
        .arg("setup")
        .current_dir(repo_root())
        .env("HOME", tmp.path())
        .env("CARGO_HOME", tmp.path().join("cargo"))
        .env("PATH", format!("{}:/usr/bin:/bin", bin.display()))
        .output()
        .expect("run just setup");
    let report = String::from_utf8_lossy(&output.stdout);
    assert!(
        report.contains("rustup component add rustfmt clippy llvm-tools-preview\n"),
        "{report}"
    );
    assert!(!output.status.success(), "a failed install must stop setup");
}

#[test]
fn agents_md_lists_every_step_of_just_check() {
    let justfile = fs::read_to_string(repo_root().join("Justfile")).expect("read Justfile");
    let agents = fs::read_to_string(repo_root().join("AGENTS.md")).expect("read AGENTS.md");
    let steps = justfile
        .lines()
        .find_map(|line| line.strip_prefix("@check: "))
        .expect("Justfile must have a `check` recipe");
    let documented = agents
        .lines()
        .find(|line| line.starts_with("- `just check` "))
        .expect("AGENTS.md must describe `just check`");
    for step in steps.split_whitespace() {
        assert!(
            documented.contains(&format!("`{step}`")),
            "AGENTS.md must list `{step}`"
        );
    }
}
