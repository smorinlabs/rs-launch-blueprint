# rs-launch-blueprint Level 2 task runner (R42, R27–R35, R37–R41, R50, R02, py P11, Blaze §3.3).
# Level 1 base-toolchain bootstrap (`rustup` + `just`) lives in `Makefile`.
# Every tool invocation follows R42: `cargo <sub>` for `cargo-<sub>` executables
# (including rustup components `rustfmt` and `clippy`), bare `<tool>` on PATH
# otherwise, with no provisioner prefix and no Cargo aliases.

package_name := "rs-launch-blueprint"
app_name := "rslbp"

# Single authoritative declared dev-tool table (R42).
# Format: <executable>:<install-tool spec>
# `check-deps` and `setup` read this list directly. mise.toml and .flox/env/manifest.toml repeat it
# for people who use mise or Flox, and `just check-tool-drift` fails when they differ (ADR 0003).
cargo_binstall_version := "1.23.0"
ubi_cli_version := "0.12.0"
lefthook_version := "2.1.14"
committed_version := "1.1.11"
python_minimum := "3.11.0"
cargo_mutants_version := "27.1.0"
openapi_to_rust_version := "0.17.0"
oasdiff_version := "v1.32.1"
contributors_runner := "npx --yes contributors-please@1.4.3"
rustup_components := "rustfmt clippy llvm-tools-preview"
cargo_tools := "cargo-deny:cargo-deny@0.20.2 cargo-audit:cargo-audit@0.22.2 cargo-nextest:cargo-nextest@0.9.146 cargo-insta:cargo-insta@1.48.0 cargo-llvm-cov:cargo-llvm-cov@0.9.1 cargo-hack:cargo-hack@0.6.46 cargo-machete:cargo-machete@0.10.1 cargo-semver-checks:cargo-semver-checks@0.51.0 dprint:dprint@0.57.4 ast-grep:ast-grep@0.45.3 committed:committed@1.1.11 typos:typos-cli@1.50.3 ryl:ryl@0.22.0 mdbook:mdbook@0.5.4"
ubi_tools := "lefthook:ubi:evilmartians/lefthook@v2.1.14 gitleaks:ubi:gitleaks/gitleaks@v8.30.1 editorconfig-checker:ubi:editorconfig-checker/editorconfig-checker@v4.0.2 actionlint:ubi:rhysd/actionlint@v1.7.12 zizmor:ubi:zizmorcore/zizmor@v1.30.1 lychee:ubi:lycheeverse/lychee@lychee-v0.24.2"

# Coverage floors (LLVM metrics). The ONLY place the threshold values live (R35).
coverage_fail_under := "--fail-under-lines 95 --fail-under-functions 95 --fail-under-regions 90"

# `just doctor` warns when `target/debug` is larger than this. A clean `just check` leaves about
# 3,350 MiB, so a larger folder holds output from older versions.
debug_size_limit_mib := "4096"

# List all available recipes
[group('help')]
@default:
    just --list --unsorted

# ================================
# SETUP & TOOLCHAIN (R42, R37)
# ================================

# Check whether required dev tools and rustup components are installed
[group('setup'), group('debug')]
check-deps:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    missing=0
    for cmd in rustup cargo just; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            printf 'MISSING %s -> RUN make bootstrap\n' "$cmd"
            missing=$((missing + 1))
        fi
    done
    if command -v rustup >/dev/null 2>&1; then
        installed_components=$(rustup component list --installed)
        for comp in {{rustup_components}}; do
            prefix="${comp%-preview}"
            if ! grep -q "^${prefix}-" <<<"$installed_components"; then
                printf 'MISSING %s -> RUN rustup component add %s\n' "$comp" "$comp"
                missing=$((missing + 1))
            fi
        done
    fi
    for entry in {{cargo_tools}} {{ubi_tools}}; do
        tool="${entry%%:*}"
        spec="${entry#*:}"
        if ! command -v "$tool" >/dev/null 2>&1; then
            printf 'MISSING %s -> RUN just install-tool %s\n' "$tool" "$spec"
            missing=$((missing + 1))
            continue
        fi
        # `committed` needs its exact version, which is checked below.
        [ "$tool" != "committed" ] || continue
        pin="${spec##*@}"
        pin="${pin##*v}"
        if ! got=$(bash scripts/tool-is-current.sh "$tool" "$pin"); then
            printf 'TOO OLD %s (got %s, need %s or newer) -> RUN just install-tool %s\n' "$tool" "$got" "$pin" "$spec"
            missing=$((missing + 1))
        fi
    done
    if ! command -v python3 >/dev/null 2>&1; then
        printf 'MISSING python3 -> INSTALL Python %s or newer\n' "{{python_minimum}}"
        missing=$((missing + 1))
    elif ! got=$(bash scripts/tool-is-current.sh python3 "{{python_minimum}}"); then
        printf 'TOO OLD python3 (got %s, need %s or newer) -> INSTALL a newer Python\n' "$got" "{{python_minimum}}"
        missing=$((missing + 1))
    fi
    if command -v committed >/dev/null 2>&1; then
        got_cm=$(committed --version 2>/dev/null | awk '{print $2}' || true)
        if [ "$got_cm" != "{{committed_version}}" ]; then
            printf 'PIN MISMATCH committed (got %s, want %s) -> RUN just install-tool committed@%s\n' "$got_cm" "{{committed_version}}" "{{committed_version}}"
            missing=$((missing + 1))
        fi
    fi
    if ! command -v shellcheck >/dev/null 2>&1; then
        printf 'MISSING shellcheck -> RUN bash scripts/install-shellcheck.sh\n'
        missing=$((missing + 1))
    fi
    if [ "$missing" -ne 0 ]; then
        exit 1
    fi
    echo "All required tools and rustup components are installed."

alias c := check-deps

# Install a pinned dev tool from crates.io via cargo-binstall (R42) or ubi:<project>@<version>
[group('setup'), group('install')]
install-tool spec:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    spec="{{spec}}"
    case "$spec" in
        ubi:*)
            if ! command -v ubi >/dev/null 2>&1; then
                just install-tool "ubi-cli@{{ubi_cli_version}}"
            fi
            rest="${spec#ubi:}"
            project="${rest%@*}"
            version="${rest#*@}"
            mkdir -p "${HOME}/.local/bin"
            ubi --project "$project" --tag "$version" --in "${HOME}/.local/bin"
            ;;
        *)
            if ! command -v cargo-binstall >/dev/null 2>&1; then
                echo "Installing cargo-binstall@{{cargo_binstall_version}}..."
                cargo install --locked cargo-binstall --version "{{cargo_binstall_version}}"
            fi
            cargo binstall --locked --no-confirm "$spec"
            ;;
    esac

# Assert that lefthook is the pinned version or newer before writing any git hook (R37)
_lefthook-minimum:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    if ! bash scripts/tool-is-current.sh lefthook "{{lefthook_version}}" >/dev/null; then
        echo "lefthook {{lefthook_version}} or newer required; run: just install-tool ubi:evilmartians/lefthook@v{{lefthook_version}}" >&2
        exit 1
    fi

# Re-wire git hooks via lefthook and set the Conventional Commits template (F145, F159, R37)
[group('setup')]
hooks-install: _lefthook-minimum
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    lefthook install
    if [ -f .gitmessage ]; then
        git config commit.template .gitmessage
    fi

# Run the pre-commit hook suite over the whole tree without wiring hooks (F175, R37)
[group('dev'), group('test')]
hooks-run:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    lefthook run pre-commit --all-files --no-auto-install

# Report-only hook-toolchain readiness doctor (F186, R37)
[group('setup'), group('debug')]
hook-check:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v make >/dev/null 2>&1; then
        make --no-print-directory hook-check
    else
        export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
        for tool in lefthook dprint ast-grep committed gitleaks editorconfig-checker ryl typos actionlint shellcheck; do
            if command -v "$tool" >/dev/null 2>&1; then
                printf '[ok] %s\n' "$tool"
            else
                printf '[missing] %s\n' "$tool"
            fi
        done
    fi

# Advisory doctor: toolchain & CI-pin version drift (RP-15), build output size, and leftover worktrees
[group('setup'), group('debug')]
doctor:
    #!/usr/bin/env bash
    set -euo pipefail
    plain_cargo=$(command -v cargo || true)
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    python3 - "{{cargo_tools}}" "{{ubi_tools}}" "{{openapi_to_rust_version}}" "$plain_cargo" "{{debug_size_limit_mib}}" "{{python_minimum}}" <<'PY'
    # Python before 3.10 can't evaluate the type hints below, and this report must still run there.
    from __future__ import annotations

    import os, pathlib, re, shutil, subprocess, sys

    cargo_tools_spec, ubi_tools_spec, openapi_to_rust_pin, plain_cargo, size_limit, python_minimum = sys.argv[1:7]
    semver_re = re.compile(r"(?<![0-9.])v?(\d+\.\d+\.\d+)\b")

    def read_if_exists(rel: str) -> str:
        p = pathlib.Path(rel)
        return p.read_text(encoding="utf-8") if p.is_file() else ""

    ci_text = "\n".join(
        text
        for text in (
            read_if_exists(".github/workflows/ci.yml"),
            read_if_exists(".github/actions/setup-ci-tools/action.yml"),
            read_if_exists("scripts/install-shellcheck.sh"),
        )
        if text
    )

    fallback_pins: dict[str, str] = {"openapi-to-rust": openapi_to_rust_pin}
    for entry in f"{cargo_tools_spec} {ubi_tools_spec}".split():
        if ":" not in entry:
            continue
        tool, spec = entry.split(":", 1)
        m = semver_re.search(spec.rsplit("@", 1)[-1])
        if m:
            fallback_pins[tool] = m.group(1)

    ci_patterns: dict[str, list[str]] = {
        "actionlint": [
            r"actionlint/releases/download/v?(\d+\.\d+\.\d+)",
            r"ACTIONLINT_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"actionlint[@_=:\s]+v?(\d+\.\d+\.\d+)",
        ],
        "ast-grep": [
            r"ast-grep/releases/download/v?(\d+\.\d+\.\d+)",
            r"AST_GREP_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"ast-grep[@_=:\s]+v?(\d+\.\d+\.\d+)",
        ],
        "ryl": [
            r"ryl/releases/download/v?(\d+\.\d+\.\d+)",
            r"RYL_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"\bryl[@_=:\s]+v?(\d+\.\d+\.\d+)",
        ],
        "editorconfig-checker": [
            r"editorconfig-checker/releases/download/v?(\d+\.\d+\.\d+)",
            r"EDITORCONFIG_CHECKER_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"editorconfig-checker[@_=:\s]+v?(\d+\.\d+\.\d+)",
        ],
        "lefthook": [
            r"lefthook/releases/download/v?(\d+\.\d+\.\d+)",
            r"LEFTHOOK_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"lefthook[@_=:\s]+v?(\d+\.\d+\.\d+)",
        ],
        "zizmor": [
            r"zizmor@v?(\d+\.\d+\.\d+)",
            r"zizmor/releases/download/v?(\d+\.\d+\.\d+)",
        ],
        "dprint": [
            r"dprint@v?(\d+\.\d+\.\d+)",
        ],
        "typos": [
            r"typos(?:-cli)?@v?(\d+\.\d+\.\d+)",
        ],
        "lychee": [
            r"lycheeVersion:\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"lychee/releases/download/(?:lychee-)?v?(\d+\.\d+\.\d+)",
            r"lychee@v?(\d+\.\d+\.\d+)",
        ],
        "cargo-nextest": [
            r"cargo-nextest@v?(\d+\.\d+\.\d+)",
        ],
        "cargo-deny": [
            r"cargo-deny@v?(\d+\.\d+\.\d+)",
        ],
        "mdbook": [
            r"mdBook/releases/download/v?(\d+\.\d+\.\d+)",
            r"MDBOOK_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"mdbook[@_=:\s]+v?(\d+\.\d+\.\d+)",
        ],
        "committed": [
            r"crate-ci/committed@[0-9a-f]+\s*#\s*v?(\d+\.\d+\.\d+)",
            r"committed@v?(\d+\.\d+\.\d+)",
        ],
        "shellcheck": [
            r"shellcheck/releases/download/v?(\d+\.\d+\.\d+)",
            r"SHELLCHECK_VERSION\s*=\s*['\"]?v?(\d+\.\d+\.\d+)",
            r"^version=(\d+\.\d+\.\d+)$",
        ],
        "gitleaks": [
            r"gitleaks/releases/download/v?(\d+\.\d+\.\d+)",
            r"gitleaks@v?(\d+\.\d+\.\d+)",
        ],
    }

    def resolve_pin(tool: str) -> tuple[str | None, str]:
        for pat in ci_patterns.get(tool, []):
            m = re.search(pat, ci_text, flags=re.MULTILINE)
            if m:
                return m.group(1), "CI"
        if tool in fallback_pins:
            return fallback_pins[tool], "Justfile"
        return None, ""

    def probe_version(tool: str) -> tuple[bool, str | None]:
        if shutil.which(tool) is None:
            return False, None
        if tool == "lefthook":
            cmd = ["lefthook", "version"]
        elif tool == "cargo-nextest":
            cmd = ["cargo", "nextest", "--version"]
        elif tool == "cargo-deny":
            cmd = ["cargo", "deny", "--version"]
        else:
            cmd = [tool, "--version"]
        try:
            proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        except OSError:
            return True, None
        combined = f"{proc.stdout}\n{proc.stderr}"
        m = semver_re.search(combined)
        return True, m.group(1) if m else None

    print("=== Base Toolchain ===")
    for base in ("rustup", "cargo", "just"):
        present, ver = probe_version(base)
        if present:
            print(f"[ok]      {base:<22} {ver or 'present'}")
        else:
            print(f"[missing] {base:<22} (run `make bootstrap`)")
    python = ".".join(map(str, sys.version_info[:3]))
    if sys.version_info[:3] >= tuple(map(int, python_minimum.split("."))):
        print(f"[ok]      {'python3':<22} {python}")
    else:
        print(f"[warn]    {'python3':<22} {python} is older than {python_minimum}")

    print("")
    print("=== Pinned CI & Dev Tools ===")
    tools = [
        ("actionlint", False),
        ("ast-grep", False),
        ("ryl", False),
        ("editorconfig-checker", False),
        ("lefthook", False),
        ("zizmor", False),
        ("dprint", False),
        ("typos", False),
        ("lychee", False),
        ("cargo-nextest", False),
        ("cargo-deny", False),
        ("mdbook", False),
        ("committed", False),
        ("gitleaks", False),
        ("shellcheck", False),
        ("openapi-to-rust", True),
    ]
    ok_count = 0
    drift_count = 0
    missing_count = 0
    for tool, optional in tools:
        pin, source = resolve_pin(tool)
        present, installed = probe_version(tool)
        if not present:
            opt_tag = "optional; " if optional else ""
            pin_desc = f"{opt_tag}{source} pin {pin}" if pin else opt_tag.rstrip("; ")
            suffix = f" ({pin_desc})" if pin_desc else ""
            print(f"[missing] {tool:<22}{suffix}")
            if not optional:
                missing_count += 1
            continue
        if pin is None:
            print(f"[ok]      {tool:<22} {installed or 'present'}")
            ok_count += 1
        elif installed == pin:
            print(f"[ok]      {tool:<22} {installed} (matches {source} pin {pin})")
            ok_count += 1
        else:
            got = installed or "unknown"
            print(f"[warn]    {tool:<22} {got} != {source} pin {pin} (version drift)")
            drift_count += 1

    print("")
    print(
        f"Doctor summary: {ok_count} ok, {drift_count} version drift warning(s), "
        f"{missing_count} missing required tool(s) (advisory)."
    )

    def output_of(*cmd: str) -> str:
        try:
            proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        except OSError:
            return ""
        return proc.stdout.strip()

    def folder_mib(path: str) -> int:
        fields = output_of("du", "-sk", path).split()
        return int(fields[0]) // 1024 if fields else 0

    print("")
    print("=== Build Output ===")
    rust_pin = re.search(r'^channel = "([^"]+)"', read_if_exists("rust-toolchain.toml"), re.M)
    plain = semver_re.search(output_of(plain_cargo, "--version")) if plain_cargo else None
    if rust_pin and plain:
        if plain.group(1) == rust_pin.group(1):
            print(f"[ok]      plain `cargo` is the pinned {rust_pin.group(1)}")
        else:
            print(
                f"[warn]    plain `cargo` is {plain.group(1)}, not the pinned "
                f"{rust_pin.group(1)}: {plain_cargo}"
            )
    debug_mib = folder_mib("target/debug")
    if debug_mib > int(size_limit):
        print(
            f"[warn]    target/debug is {debug_mib:,} MiB, over {int(size_limit):,}: "
            "run `just clean`"
        )
    else:
        print(f"[ok]      target/debug is {debug_mib:,} MiB")
    hook = output_of("git", "rev-parse", "--git-path", "hooks/post-merge")
    if hook and "lefthook" in read_if_exists(hook):
        print("[ok]      cleanup after a version change is installed")
    else:
        print("[missing] cleanup after a version change (run `just hooks-install`)")

    print("")
    print("=== Worktrees (size of target/) ===")
    total_mib = 0
    listing = output_of("git", "worktree", "list", "--porcelain").splitlines()
    worktrees = [line.removeprefix("worktree ") for line in listing if line.startswith("worktree ")]
    for index, path in enumerate(worktrees):
        target_mib = folder_mib(f"{path}/target")
        total_mib += target_mib
        # Git lists the main checkout first, and that one is never a leftover. For the others this
        # is only a hint: a worktree that was just created looks the same as a finished one.
        looks_finished = (
            index > 0
            and os.path.realpath(path) != os.path.realpath(".")
            and output_of("git", "-C", path, "rev-list", "--count", "origin/main..HEAD") == "0"
            and not output_of("git", "-C", path, "status", "--porcelain")
        )
        note = "  looks finished: nothing uncommitted or unmerged" if looks_finished else ""
        print(f"{target_mib:>7,} MiB  {path}{note}")
    print(f"{total_mib:>7,} MiB  total")
    PY

# Level 2 project setup — verify base toolchain, install pinned dev tools, and wire git hooks
[group('setup'), group('quick start')]
setup:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v make >/dev/null 2>&1; then
        make --no-print-directory check
    else
        for cmd in rustup cargo just; do
            if ! command -v "$cmd" >/dev/null 2>&1; then
                echo "error: $cmd not found — run \`make bootstrap\` first." >&2
                exit 1
            fi
        done
    fi
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    echo "[1/4] Activating pinned toolchain from rust-toolchain.toml..."
    rustc --version
    rustup component add {{rustup_components}}
    echo "[2/4] Installing declared crates.io and release dev tools..."
    for entry in {{cargo_tools}} {{ubi_tools}}; do
        tool="${entry%%:*}"
        spec="${entry#*:}"
        need_install=0
        if ! command -v "$tool" >/dev/null 2>&1; then
            need_install=1
        elif [ "$tool" = "committed" ]; then
            [ "$(committed --version 2>/dev/null | awk '{print $2}' || true)" = "{{committed_version}}" ] || need_install=1
        else
            pin="${spec##*@}"
            bash scripts/tool-is-current.sh "$tool" "${pin##*v}" >/dev/null || need_install=1
        fi
        if [ "$need_install" -eq 1 ]; then
            just install-tool "$spec"
        fi
    done
    if ! command -v shellcheck >/dev/null 2>&1; then
        echo "Installing ShellCheck..."
        bash scripts/install-shellcheck.sh
    fi
    echo "[3/4] Installing git hooks and commit template..."
    if [ -f PROJECTS.md ] && [ ! -d projects ]; then
        mkdir -p projects
        : > projects/.gitkeep
    fi
    just hooks-install
    echo "[4/4] Verifying tool inventory..."
    just check-deps
    echo "Setup complete. Run \`just check\` to verify the workspace."

# ================================
# FORMAT, LINT, TYPECHECK, SECURITY & TEST
# ================================

# Format every Rust and non-code file in the repository in place (R27, R29)
[group('dev')]
format:
    cargo fmt --all
    dprint fmt

alias f := format

# Format non-Rust files (TOML, YAML, JSON/JSONC, Markdown) with dprint (R29)
[group('dev')]
format-files:
    dprint fmt

# Check Rust formatting without writing; also fail on ignored rustfmt.toml keys or unreached tracked .rs files (R27)
[group('dev')]
format-check:
    #!/usr/bin/env bash
    set -euo pipefail
    rc=0
    out=$(cargo fmt --all -- --check --verbose 2>&1) || rc=$?
    grep -v -e '^Formatting ' -e '^Using rustfmt config file ' -e '^Spent ' <<<"$out" || true
    if [ "$rc" -ne 0 ]; then
        exit "$rc"
    fi
    if grep -q "can't set" <<<"$out"; then
        echo "error: rustfmt.toml sets a key this toolchain ignores" >&2
        exit 1
    fi
    root=$(pwd -P)
    # Exclude archived P01/P02 research fixtures under research/ (stripped in stamped child repos).
    unreached=$(LC_ALL=C comm -23 \
        <(git ls-files -- '*.rs' ':!research/' | LC_ALL=C sort) \
        <(sed -n "s|^Formatting $root/||p" <<<"$out" | LC_ALL=C sort -u))
    if [ -n "$unreached" ]; then
        printf 'error: tracked .rs files that cargo fmt does not reach:\n%s\n' "$unreached" >&2
        exit 1
    fi

# Check Rust formatting (shorthand alias recipe for format-check)
[group('dev')]
@fmt: format-check

# Check non-Rust file formatting with dprint (R29)
[group('dev')]
check-files:
    dprint check

# Run ast-grep security rule self-tests and full-tree scan with zero-file / zero-rule guards (R31)
[group('dev')]
[positional-arguments]
security *args:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    format="${1:-}"
    ast-grep test --skip-snapshot-tests
    if ! summary=$(ast-grep scan --error --inspect summary 2>&1 >/dev/null); then
        if [ "${format}" = "github" ]; then
            ast-grep scan --error --format=github
        else
            ast-grep scan --error
        fi
        exit 1
    fi
    files=$(printf '%s\n' "$summary" | sed -n 's/.*scannedFileCount=\([0-9]*\).*/\1/p')
    rules=$(printf '%s\n' "$summary" | sed -n 's/.*effectiveRuleCount=\([0-9]*\).*/\1/p')
    if [ "${files:-0}" -eq 0 ]; then echo "security: scanned 0 files" >&2; exit 1; fi
    if [ "${rules:-0}" -eq 0 ]; then echo "security: loaded 0 rules" >&2; exit 1; fi
    echo "security: ${files} files, ${rules} rules, 0 findings"

# Run auxiliary non-compiling hygiene gates: editorconfig, YAML lint, spell check, workflow lint (R40)
[group('dev')]
check-hygiene:
    editorconfig-checker
    ryl .
    typos
    actionlint

# Check blobs against the 1 MiB large-file guard (R14; defaults to origin/main..HEAD + staged)
[group('dev')]
[positional-arguments]
check-large-files *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$#" -gt 0 ]; then
        exec sh scripts/check-large-files.sh "$@"
    fi
    base=""
    for candidate in origin/main refs/remotes/origin/HEAD; do
        if git rev-parse --verify --quiet "${candidate}^{commit}" >/dev/null 2>&1; then
            base="${candidate}"
            break
        fi
    done
    if [ -z "${base}" ]; then
        echo "[check-large-files] ERROR: origin/main (and origin/HEAD) not found; fetch origin/main or pass --staged / --range <base> <head>." >&2
        exit 1
    fi
    rc=0
    ahead=$(git rev-list --count "${base}..HEAD")
    if [ "${ahead}" -gt 0 ]; then
        sh scripts/check-large-files.sh --range "${base}" HEAD || rc=$?
    fi
    sh scripts/check-large-files.sh --staged || rc=$?
    exit "$rc"

# Reject committed/staged press/press-receipt.toml in the blueprint template (passes in stamped children)
[group('dev')]
check-template-receipt:
    #!/usr/bin/env bash
    set -euo pipefail
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if git cat-file -e :.github/workflows/template-receipt-guard.yml 2>/dev/null \
            && git cat-file -e :press/press-receipt.toml 2>/dev/null; then
            echo "error: press/press-receipt.toml staged/committed in template repository (template-receipt-guard.yml is active)" >&2
            exit 1
        fi
    elif [ -f .github/workflows/template-receipt-guard.yml ] && [ -f press/press-receipt.toml ]; then
        echo "error: press/press-receipt.toml committed in template repository (template-receipt-guard.yml is active)" >&2
        exit 1
    fi
    echo "check-template-receipt passed."

# press:template-only start
# Verify Template Press drift invariants against press/press-source.toml and press/press-rules.toml (R15)
[group('dev')]
press-verify:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    # Match template CI on supported hosts. Windows ARM64 needs a source build.
    if [ -f .github/workflows/bootstrap-acceptance.yml ] && [[ "${OS:-}:${PROCESSOR_ARCHITECTURE:-}" != Windows_NT:ARM64 ]]; then
        exec uvx --prerelease disallow --isolated --refresh-package template-press --from 'template-press>=8,<9' press verify
    fi
    if [ -x .venv/bin/press ]; then
        exec .venv/bin/press verify
    fi
    if command -v press >/dev/null 2>&1; then
        exec press verify
    fi
    if ! command -v uv >/dev/null 2>&1; then
        echo "press / uv not found on PATH — install uv (https://docs.astral.sh/uv/) or provision press to run press verify" >&2
        exit 1
    fi
    tmpdir=$(mktemp -d)
    trap 'rm -rf "$tmpdir"' EXIT
    uv venv --python 3.13 "${tmpdir}/venv"
    if ! uv pip sync --python "${tmpdir}/venv/bin/python" press/requirements.txt; then
        version=$(sed -n 's/^template-press==//p' press/requirements.in)
        echo "If uv found no wheel for this platform (for example, Windows ARM64), run: cargo install --locked template-press-cli --version ${version}" >&2
        exit 1
    fi
    "${tmpdir}/venv/bin/press" verify

# press:template-only end
# Scan staged changes and commits ahead of origin/main for secrets with gitleaks (R39)
[group('dev')]
[positional-arguments]
check-gitleaks *args:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    base="${1:-origin/main}"
    if ! command -v gitleaks >/dev/null 2>&1; then
        echo "gitleaks not found on PATH — install with: just install-tool ubi:gitleaks/gitleaks@v8.30.1" >&2
        exit 1
    fi
    gitleaks git --pre-commit --staged --no-banner --redact --config .gitleaks.toml .
    if git rev-parse --verify --quiet "${base}^{commit}" >/dev/null 2>&1; then
        ahead=$(git rev-list --count "${base}..HEAD")
        if [ "${ahead}" -gt 0 ]; then
            gitleaks git --no-banner --redact --config .gitleaks.toml --log-opts="${base}..HEAD" .
        fi
    fi

# Lint Conventional Commits ahead of origin/main via committed (skips cleanly when ahead == 0) (R38)
[group('dev')]
[positional-arguments]
check-committed *args:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    base="${1:-origin/main}"
    if ! git rev-parse --verify --quiet "${base}^{commit}" >/dev/null 2>&1; then
        echo "[check-committed] SKIP: base ref '${base}' not found."
        exit 0
    fi
    ahead=$(git rev-list --count "${base}..HEAD")
    if [ "${ahead}" -eq 0 ]; then
        echo "[check-committed] SKIP: 0 commits ahead of ${base}."
        exit 0
    fi
    if ! command -v committed >/dev/null 2>&1; then
        echo "committed {{committed_version}} not found on PATH — install with: just install-tool committed@{{committed_version}}" >&2
        exit 1
    fi
    committed -vv --no-merge-commit "${base}..HEAD"

# Verify declared MSRV floor from Cargo.toml compiles across workspace targets (R11, F033)
[group('dev')]
msrv-check:
    #!/usr/bin/env bash
    set -euo pipefail
    msrv=$(sed -n 's/^rust-version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' Cargo.toml | head -n 1)
    if [ -z "$msrv" ]; then
        echo "error: rust-version not found in Cargo.toml" >&2
        exit 1
    fi
    if ! command -v rustup >/dev/null 2>&1; then
        echo "rustup not found on PATH — run: make bootstrap" >&2
        exit 1
    fi
    if ! rustup toolchain list | grep -qE "^${msrv}([.-]|$)"; then
        echo "MSRV toolchain ${msrv} not installed — run: rustup toolchain install ${msrv} --profile minimal --no-self-update" >&2
        exit 1
    fi
    RUSTUP_TOOLCHAIN="$msrv" cargo check --locked -p {{package_name}}-core -p {{package_name}} --no-default-features
    RUSTUP_TOOLCHAIN="$msrv" cargo check --locked --workspace --all-targets
    RUSTUP_TOOLCHAIN="$msrv" cargo check --locked --workspace --all-targets --all-features

# Check Cargo.lock freshness across every workspace root (R41)
[group('dev')]
check-lockfile:
    bash scripts/check-cargo-lock.sh --all

# Run Clippy check-only across workspace targets (default, --no-default-features library crates, and --all-features) (R28, OV-18)
[group('dev')]
lint:
    cargo clippy --workspace --all-targets --locked -- -D warnings
    cargo clippy -p rs-launch-blueprint-core --no-default-features --locked -- -D warnings
    cargo clippy -p rs-launch-blueprint --no-default-features --locked -- -D warnings
    cargo clippy --workspace --all-targets --locked --all-features -- -D warnings

alias l := lint

# Apply machine-applicable Clippy fixes on a clean working tree (opt-in, R28)
[group('dev')]
lint-fix:
    cargo clippy --fix --workspace --all-targets

# Quick check while editing: Clippy and nextest once, with default features (`just check` stays the full gate)
[group('dev'), group('quick start')]
check-fast:
    cargo clippy --workspace --all-targets --locked -- -D warnings
    cargo nextest run --locked --workspace

# Build with a Cargo profile: dev, debugging, profiling, release, or dist (e.g. `just build debugging --workspace`)
[group('build'), group('dev')]
[positional-arguments]
build profile="dev" *args:
    cargo build --locked --profile "$@"

# Remove this workspace's own build output and the check folders; everyday third-party packages stay
[group('build'), group('dev')]
clean:
    python3 scripts/clean_target.py workspace

# Remove all build output, including compiled third-party packages
[group('build')]
clean-all:
    python3 scripts/clean_target.py all

# Fill a new worktree's empty cache with the third-party packages compiled in another checkout
[group('build'), group('dev')]
[positional-arguments]
seed-target checkout:
    python3 -B scripts/seed_target.py "$1"

# Type-check every target in default, --no-default-features library, and --all-features configurations; warnings fail (R30, OV-18)
[group('dev')]
typecheck:
    CARGO_BUILD_WARNINGS=deny cargo check --workspace --all-targets --locked --keep-going
    CARGO_BUILD_WARNINGS=deny cargo check -p rs-launch-blueprint-core --no-default-features --locked --keep-going
    CARGO_BUILD_WARNINGS=deny cargo check -p rs-launch-blueprint --no-default-features --locked --keep-going
    CARGO_BUILD_WARNINGS=deny cargo check --workspace --all-targets --all-features --locked --keep-going

alias tc := typecheck

# Check library crates across their Cargo feature powerset (depth 2)
[group('dev')]
check-features:
    cargo hack check --locked --feature-powerset --depth 2 --lib --examples -p rs-launch-blueprint-core -p rs-launch-blueprint

# Verify standalone library normal/build dependency isolation and minimal doctests (OV-18, RP-10)
[group('check')]
check-boundaries:
    #!/usr/bin/env bash
    set -euo pipefail
    forbidden='^(rs-launch-blueprint-web|rs-launch-blueprint-cli|tokio|axum|clap|anyhow|tracing-subscriber|opentelemetry) '
    root_tree=$(cargo tree -p rs-launch-blueprint --no-default-features -e normal,build --prefix none)
    if grep -Eq "$forbidden" <<<"$root_tree"; then
        echo "check-boundaries: rs-launch-blueprint (--no-default-features) leaked forbidden normal/build dependency:" >&2
        grep -E "$forbidden" <<<"$root_tree" >&2
        exit 1
    fi
    core_tree=$(cargo tree -p rs-launch-blueprint-core -e normal,build --prefix none)
    if grep -Eq "$forbidden" <<<"$core_tree"; then
        echo "check-boundaries: rs-launch-blueprint-core leaked forbidden normal/build dependency:" >&2
        grep -E "$forbidden" <<<"$core_tree" >&2
        exit 1
    fi
    cargo check -p rs-launch-blueprint --no-default-features
    cargo test -p rs-launch-blueprint --no-default-features --doc
    echo "check-boundaries passed: root (--no-default-features) and core have zero CLI/web/OTel normal or build deps"

# Scan workspace manifests for unused direct dependencies with cargo-machete
[group('dev')]
check-unused-deps:
    #!/usr/bin/env bash
    set -euo pipefail
    # Clear inherited CARGO_PKG_NAME (e.g. from `cargo test`) so cargo-machete recognizes subcommand mode.
    unset CARGO_PKG_NAME
    cargo machete --with-metadata --skip-target-dir --skip-patterns research --skip-patterns clients

# Check published library crates for SemVer breaks across default, minimal, and all-features
[group('dev'), group('releases')]
semver-check baseline="":
    #!/usr/bin/env bash
    set -euo pipefail
    base_args=()
    if [ -n "{{baseline}}" ]; then
        base_args=(--baseline-rev "{{baseline}}")
    fi
    for pkg in rs-launch-blueprint-core rs-launch-blueprint; do
        cargo semver-checks check-release -p "$pkg" --default-features "${base_args[@]}"
        cargo semver-checks check-release -p "$pkg" --only-explicit-features "${base_args[@]}"
        cargo semver-checks check-release -p "$pkg" --all-features "${base_args[@]}"
    done

# Run workspace unit, integration, and doc tests with cargo-nextest (R32 rev 3; covers default, minimal library, and all-features)
[group('test'), group('dev')]
test *options:
    cargo nextest run --locked -p rs-launch-blueprint-core -p rs-launch-blueprint --no-default-features {{options}}
    cargo nextest run --locked --workspace {{options}}
    cargo nextest run --locked --workspace --all-features {{options}}
    cargo test --doc --locked -p rs-launch-blueprint-core --no-default-features
    cargo test --doc --locked -p rs-launch-blueprint --no-default-features
    cargo test --doc --locked --workspace
    cargo test --doc --locked --workspace --all-features

alias t := test

# Run diff-scoped selective tests for changed crates or repo contracts (fast inner loop; pass [base] or --dry-run/--list-packages/--json)
[group('test'), group('dev'), group('quick start')]
[positional-arguments]
test-changed *args:
    python3 -B scripts/test_changed.py "$@"

# Run outer-loop pre-push regression gate: single-pass workspace tests + doctests (live tests excluded)
[group('test'), group('dev')]
test-prepush:
    cargo nextest run --locked --workspace
    cargo test --doc --locked --workspace

# Run ignored slow tests only (R32 M5)
[group('test')]
test-slow:
    cargo nextest run --locked --workspace --run-ignored only -E 'test(/(^|::)slow::/)'

# Run R83 OpenAPI 3.1 contract-fuzzing proptest suite (excluded from default fast run)
[group('test'), group('web')]
test-contract:
    cargo nextest run --locked -p rs-launch-blueprint-web --test contract_fuzz --run-ignored all

# Run ignored live tests only (R32 M5)
[group('test')]
test-live:
    cargo nextest run --locked --workspace --run-ignored only -E 'test(/(^|::)live::/)'

# Run all workspace tests including slow, live, and doc tests (R32 rev 3)
[group('test')]
test-all:
    cargo nextest run --locked --workspace --all-features --run-ignored all
    cargo test --doc --locked --workspace --all-features

# Run workspace tests under repeated cargo-nextest stress iterations to catch flakes (RP-13)
[group('test')]
test-stress count="3":
    cargo nextest run --locked --workspace --all-features --stress-count {{count}}

# One instrumented run, three reports, gate last so the reports exist when it fails (R35).
# Every report line carries --workspace: without it, report measures the root package only.
# NEXTEST_PROFILE=ci-code runs code tests in parallel via nextest (skipping feature-invariant
# repo-contract subprocess tests that add 0 lines of src/ coverage).
# Pass `just coverage non-web` to measure core/root/cli without compiling the web crate.
# Clears RUSTC_WRAPPER (as ci.yml does) so sccache never interferes with llvm-cov instrumentation.
[group('test'), group('dev')]
coverage scope="all":
    #!/usr/bin/env bash
    set -euo pipefail
    export RUSTC_WRAPPER=""
    cargo llvm-cov clean --workspace
    if [ "{{scope}}" = "non-web" ]; then
        NEXTEST_PROFILE=ci-code cargo llvm-cov nextest --no-report --locked --workspace --exclude rs-launch-blueprint-web --all-features
        cargo llvm-cov report --workspace --ignore-filename-regex 'crates/web/' --html
        cargo llvm-cov report --workspace --ignore-filename-regex 'crates/web/' --lcov --output-path "${CARGO_TARGET_DIR:-target}/llvm-cov/lcov.info"
        cargo llvm-cov report --workspace --ignore-filename-regex 'crates/web/' --show-missing-lines {{coverage_fail_under}}
    elif [ "{{scope}}" = "all" ]; then
        NEXTEST_PROFILE=ci-code cargo llvm-cov nextest --no-report --locked --workspace --all-features
        cargo llvm-cov report --workspace --html
        cargo llvm-cov report --workspace --lcov --output-path "${CARGO_TARGET_DIR:-target}/llvm-cov/lcov.info"
        cargo llvm-cov report --workspace --show-missing-lines {{coverage_fail_under}}
    else
        echo "error: unknown coverage scope '{{scope}}' (expected 'all' or 'non-web')" >&2
        exit 2
    fi

# Report bugs the tests would miss in crates/core (about 20 minutes; opt-in, not part of `check`).
# cargo-mutants makes small deliberate bugs in a copy of the repo and runs the tests on each one.
# Pass its options to narrow the run, for example `just mutants --file crates/core/src/secrets.rs`.
[group('test')]
[positional-arguments]
mutants *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v cargo-mutants >/dev/null 2>&1; then
        echo "cargo-mutants not found; run: just install-tool cargo-mutants@{{cargo_mutants_version}}" >&2
        exit 1
    fi
    mkdir -p target
    status=0
    # The excluded tests check repository files, not crates/core.
    cargo mutants --package rs-launch-blueprint-core \
        --test-package rs-launch-blueprint-core,rs-launch-blueprint \
        --test-tool nextest --all-features --timeout 120 --jobs 3 --output target "$@" \
        -- --locked -E 'not binary(/^(bootstrap_acceptance|contracts|parity_audit)$/)' \
        || status=$?
    # 2 means some bugs were missed and 3 means some timed out. Both are results, not failures.
    case "$status" in
        2 | 3) echo "Review the missed bugs in target/mutants.out/missed.txt and timeout.txt" ;;
        *) exit "$status" ;;
    esac

# Pack standalone library .crate archives, extract outside the repo, and verify downstream consumption (OV-18)
[group('build'), group('releases'), group('test')]
lib-check:
    #!/usr/bin/env bash
    set -euo pipefail
    meta=$(cargo metadata --no-deps --format-version 1)
    ver=$(python3 -c 'import json,sys; m=json.load(sys.stdin); print(next(p["version"] for p in m["packages"] if p["name"]=="rs-launch-blueprint"))' <<<"$meta")
    target_dir=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["target_directory"])' <<<"$meta")
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT

    cargo package -p rs-launch-blueprint-core -p rs-launch-blueprint --locked --allow-dirty --no-verify
    for pkg in rs-launch-blueprint-core rs-launch-blueprint; do
        archive="${target_dir}/package/${pkg}-${ver}.crate"
        test -f "$archive"
        tar -xzf "$archive" -C "$scratch"
    done

    # 1. Downstream consumer with default features (http + config)
    mkdir -p "${scratch}/consumer-default/src"
    cat > "${scratch}/consumer-default/Cargo.toml" <<EOF
    [package]
    name = "downstream-default"
    version = "0.1.0"
    edition = "2024"

    [dependencies]
    rs-launch-blueprint = "${ver}"

    [patch.crates-io]
    rs-launch-blueprint-core = { path = "${scratch}/rs-launch-blueprint-core-${ver}" }
    rs-launch-blueprint = { path = "${scratch}/rs-launch-blueprint-${ver}" }
    EOF
    cat > "${scratch}/consumer-default/src/main.rs" <<'EOF'
    use rs_launch_blueprint::{
        CreateProjectInput, HttpProjectsPort, PathRoots, Paths, ProjectQuery, Token,
        in_memory_service, workspace_info,
    };

    fn main() {
        let info = workspace_info();
        assert_eq!(info.version, rs_launch_blueprint::VERSION);
        let svc = in_memory_service([]);
        let created = svc
            .create_project(&CreateProjectInput::new("smoke"))
            .expect("create project");
        assert_eq!(svc.list_projects(&ProjectQuery::default()).unwrap().len(), 1);
        svc.delete_project(&created.id).expect("delete project");
        let _port = HttpProjectsPort::new("http://127.0.0.1:1", Token::new("tok"));
        let _paths = Paths::from_roots(PathRoots::under("/tmp/rslbp-smoke"));
    }
    EOF
    cargo run --manifest-path "${scratch}/consumer-default/Cargo.toml" --target-dir "${target_dir}/lib-check"

    # 2. Downstream consumer with default-features = false (minimal core + traits)
    mkdir -p "${scratch}/consumer-minimal/src"
    cat > "${scratch}/consumer-minimal/Cargo.toml" <<EOF
    [package]
    name = "downstream-minimal"
    version = "0.1.0"
    edition = "2024"

    [dependencies]
    rs-launch-blueprint = { version = "${ver}", default-features = false }

    [patch.crates-io]
    rs-launch-blueprint-core = { path = "${scratch}/rs-launch-blueprint-core-${ver}" }
    rs-launch-blueprint = { path = "${scratch}/rs-launch-blueprint-${ver}" }
    EOF
    cat > "${scratch}/consumer-minimal/src/main.rs" <<'EOF'
    use rs_launch_blueprint::{CreateProjectInput, ErrorCode, ProjectQuery, in_memory_service};

    fn main() {
        let svc = in_memory_service([]);
        let created = svc
            .create_project(&CreateProjectInput {
                name: "minimal".to_owned(),
                workspace: None,
            })
            .expect("create project");
        assert_eq!(svc.get_project(&created.id).unwrap().name, "minimal");
        assert_eq!(
            svc.get_project("missing").unwrap_err().error_code(),
            ErrorCode::NotFound
        );
        assert_eq!(svc.list_projects(&ProjectQuery::default()).unwrap().len(), 1);
    }
    EOF
    cargo run --manifest-path "${scratch}/consumer-minimal/Cargo.toml" --target-dir "${target_dir}/lib-check"
    tree=$(cargo tree --manifest-path "${scratch}/consumer-minimal/Cargo.toml" --edges normal,build --prefix none)
    for forbidden in "ureq " "toml " "toml_edit " "etcetera " "serde " "serde_core " "serde_derive " "clap " "axum " "tokio " "arboard "; do
        if grep -q "$forbidden" <<<"$tree"; then
            echo "lib-check: minimal consumer pulled forbidden crate '${forbidden}'" >&2
            exit 1
        fi
    done

    # 3. Private module visibility boundary check (must fail to compile)
    cat > "${scratch}/consumer-minimal/src/main.rs" <<'EOF'
    use rs_launch_blueprint::internal::InternalMarker;
    fn main() {
        let _ = InternalMarker;
    }
    EOF
    if cargo check --manifest-path "${scratch}/consumer-minimal/Cargo.toml" --target-dir "${target_dir}/lib-check" >/dev/null 2>&1; then
        echo "lib-check: private module rs_launch_blueprint::internal unexpectedly compiled" >&2
        exit 1
    fi
    echo "lib-check passed: default + minimal consumers and private-module boundary verified (v${ver})"

# Package publishable .crate archives, extract outside the repo, install CLI into a throwaway root, and verify --version (R50, OV-18)
[group('build'), group('releases')]
install-check mode="":
    #!/usr/bin/env bash
    set -euo pipefail
    mode="{{mode}}"
    if [ -n "$mode" ] && [ "$mode" != "web" ]; then
        echo "usage: just install-check [web]" >&2
        exit 2
    fi
    meta=$(cargo metadata --no-deps --format-version 1)
    ver=$(python3 -c 'import json,sys; m=json.load(sys.stdin); print(next(p["version"] for p in m["packages"] if p["name"]=="rs-launch-blueprint"))' <<<"$meta")
    target_dir=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["target_directory"])' <<<"$meta")
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT

    if [ "$mode" = "web" ]; then
        cargo build --locked -p rs-launch-blueprint-web --bin {{app_name}}-serve --target-dir "${target_dir}/install-check"
        serve_bin="${target_dir}/install-check/debug/{{app_name}}-serve"
        test -x "$serve_bin"
        got=$("$serve_bin" --version)
        want="{{app_name}}-serve ${ver}"
        if [ "$got" != "$want" ]; then
            echo "install-check (web): expected '${want}', got '${got}'" >&2
            exit 1
        fi
        echo "install-check (web) passed: ${got}"
        exit 0
    fi

    cargo package -p rs-launch-blueprint-core -p rs-launch-blueprint -p rs-launch-blueprint-cli --locked --no-verify
    for pkg in rs-launch-blueprint-core rs-launch-blueprint rs-launch-blueprint-cli; do
        archive="${target_dir}/package/${pkg}-${ver}.crate"
        test -f "$archive"
        tar -xzf "$archive" -C "$scratch"
    done

    cat > "${scratch}/patch.toml" <<EOF
    [patch.crates-io]
    rs-launch-blueprint-core = { path = "${scratch}/rs-launch-blueprint-core-${ver}" }
    rs-launch-blueprint = { path = "${scratch}/rs-launch-blueprint-${ver}" }
    EOF

    cargo install \
        --path "${scratch}/rs-launch-blueprint-cli-${ver}" \
        --root "${scratch}/root" \
        --locked \
        --debug \
        --no-track \
        --target-dir "${target_dir}/install-check" \
        --config "${scratch}/patch.toml"

    test -x "${scratch}/root/bin/{{app_name}}"
    got=$("${scratch}/root/bin/{{app_name}}" --version)
    want="{{app_name}} ${ver}"
    if [ "$got" != "$want" ]; then
        echo "install-check: expected '${want}', got '${got}'" >&2
        exit 1
    fi
    if [ -e "${scratch}/root/bin/{{app_name}}-serve" ]; then
        echo "install-check: unexpected rslbp-serve binary installed from CLI crate" >&2
        exit 1
    fi
    echo "install-check (default) passed: ${got}"

# Run all R26 packed `.crate` content and metadata guards across workspace packages
[group('build'), group('releases')]
check-packaging *args:
    bash scripts/check-packed-artifacts.sh --allow-dirty --no-verify --offline {{args}}

# Print the compiled CLI binary version (F080)
[group('releases'), group('debug')]
version:
    cargo run --quiet --locked --bin {{app_name}} -- --version

# Inspect version lockstep across workspace Cargo.toml manifests, release-please manifest, and latest v* tag (F079)
[group('releases'), group('debug')]
release-status:
    #!/usr/bin/env bash
    set -euo pipefail
    meta=$(cargo metadata --no-deps --format-version 1 --offline --locked)
    python3 - "$meta" <<'PY'
    import json, pathlib, subprocess, sys
    meta = json.loads(sys.argv[1])
    pkgs = {p["name"]: p["version"] for p in meta["packages"]}
    manifest = json.loads(pathlib.Path(".release-please-manifest.json").read_text(encoding="utf-8"))
    manifest_ver = manifest.get(".")
    tag = subprocess.run(
        ["git", "describe", "--tags", "--abbrev=0", "--match", "v*"],
        capture_output=True, text=True, check=False,
    ).stdout.strip() or "(none)"
    print("Workspace versions:")
    for name in sorted(pkgs):
        print(f"  {name}: {pkgs[name]}")
    print(f"Release-Please manifest (.): {manifest_ver or '(unreleased / {})'}")
    print(f"Latest v* git tag:           {tag}")
    unique = set(pkgs.values())
    if len(unique) != 1:
        print(f"ERROR: workspace package versions diverged: {sorted(unique)}", file=sys.stderr)
        sys.exit(1)
    root_ver = next(iter(unique))
    if manifest_ver is not None and manifest_ver != root_ver:
        print(f"ERROR: .release-please-manifest.json ({manifest_ver}) != Cargo.toml ({root_ver})", file=sys.stderr)
        sys.exit(1)
    print(f"OK: workspace manifests are in lockstep at {root_ver}")
    PY

# Enforce workspace dependency bans, advisories, licenses, and sources across all features (R02)
[group('dev')]
deny:
    cargo deny --workspace --all-features check

# Run RustSec advisory audit against Cargo.lock with warnings denied (R13)
[group('dev')]
audit:
    cargo audit --deny warnings

# Check every tracked shell script with ShellCheck
[group('dev')]
check-shell:
    bash scripts/check-shell.sh

# Check that mise.toml, the Flox environment, and the other version pins agree (ADR 0003)
[group('dev')]
check-tool-drift:
    python3 -B -m unittest discover -s scripts -p 'test_tool_drift.py'
    python3 -B scripts/check_tool_drift.py

# Validate GitHub Actions workflows with actionlint, zizmor, R08 permissions, and R20 SHA-pin comments
[group('dev')]
check-workflows:
    actionlint
    zizmor .github/
    bash scripts/check-workflow-permissions.sh
    bash scripts/check-action-pin-comments.sh
    python3 -B scripts/check_runner_labels.py

# Run all non-compiling CI hygiene gates (formatting, ast-grep security, workflows, shell, mdBook, lychee)
[group('dev')]
ci-hygiene: format-check check-files security check-hygiene check-shell check-tool-drift check-workflows
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    bash scripts/test-check-shell.sh
    if [ -f scripts/test_ci_scripts.py ]; then
        python3 -m unittest discover -s scripts -p 'test_ci_scripts.py' -v
    fi
    if [ -f scripts/test_test_changed.py ]; then
        python3 -m unittest discover -s scripts -p 'test_test_changed.py' -v
    fi
    if [ -f scripts/test_remove_web_crate.py ]; then
        python3 -m unittest discover -s scripts -p 'test_remove_web_crate.py' -v
    fi
    if [ -f scripts/test-chain-next.sh ]; then
        bash scripts/test-chain-next.sh
    fi
    if [ -f scripts/check-research-tree.sh ]; then
        bash scripts/check-research-tree.sh --require-owner-review
    fi
    if [ -f scripts/test-check-research-tree.sh ]; then
        bash scripts/test-check-research-tree.sh
    fi
    tmpdir=$(mktemp -d)
    trap 'rm -rf "$tmpdir"' EXIT
    just docs-build "${tmpdir}/docs-book"
    just docs-check

# Run local CI parity checks for the current OS (override via LOCAL_CI_OS_OVERRIDE=Linux|Darwin; pass --dry-run to preview)
[group('workflow')]
[positional-arguments]
ci-local *args:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    dry_run=0
    for arg in "$@"; do
        case "$arg" in
            --dry-run) dry_run=1 ;;
            *) echo "Unknown option for ci-local: $arg (supported: --dry-run)" >&2; exit 2 ;;
        esac
    done
    raw_os="${LOCAL_CI_OS_OVERRIDE:-$(uname -s)}"
    case "$raw_os" in
        Darwin|darwin|macOS|macos) target_os="macos" ;;
        Linux|linux)               target_os="linux" ;;
        *) echo "Unsupported OS for ci-local: ${raw_os}" >&2; exit 1 ;;
    esac

    echo "[ci-local] target_os=${target_os} (raw=${raw_os})"

    has_openapi_changes() {
        if [ -f openapi/openapi.json ] && git rev-parse --verify --quiet "origin/main^{commit}" >/dev/null 2>&1; then
            ! git diff --quiet origin/main -- openapi/openapi.json openapi/oasdiff-levels.txt openapi/breaking-accepted.txt
        else
            return 1
        fi
    }

    semver_baseline_tag() {
        local tag
        while IFS= read -r tag; do
            [ -n "${tag}" ] || continue
            if git cat-file -e "${tag}:Cargo.toml" 2>/dev/null \
                && git cat-file -e "${tag}:crates/core/Cargo.toml" 2>/dev/null \
                && git cat-file -e "${tag}:src/lib.rs" 2>/dev/null; then
                printf '%s\n' "${tag}"
                return 0
            fi
        done < <(git tag --list 'v*' --sort=-version:refname --merged HEAD 2>/dev/null || true)
        return 1
    }

    if [ "$dry_run" -eq 1 ]; then
        echo "[ci-local] dry-run plan:"
        echo "  - prereq checks for target_os=${target_os}"
        echo "  - just ci-hygiene"
        echo "  - just check-lockfile"
        echo "  - just check-large-files"
        echo "  - just check-template-receipt"
        # press:template-only start
        echo "  - just press-verify"
        # press:template-only end
        echo "  - just check-gitleaks"
        echo "  - just check-committed"
        echo "  - just deny"
        echo "  - just check-boundaries"
        echo "  - just check-unused-deps"
        echo "  - just lint"
        echo "  - just typecheck"
        echo "  - just test"
        echo "  - just docs-api"
        echo "  - just check-packaging"
        echo "  - just lib-check"
        echo "  - just install-check"
        echo "  - just install-check web"
        if has_openapi_changes; then
            echo "  - just api-breaking"
        else
            echo "  - [ci-local] SKIP (openapi unchanged): api-breaking"
        fi
        if [ "$target_os" = "linux" ]; then
            echo "  - just check-features"
            echo "  - just msrv-check"
            if semver_tag=$(semver_baseline_tag); then
                echo "  - just semver-check ${semver_tag}"
            else
                echo "  - [ci-local] SKIP (no prior v* release tag): semver-check"
            fi
            echo "  - just coverage"
            echo "  - just docker-web {{app_name}}-serve:ci linux/amd64"
        else
            echo "  - [ci-local] SKIP (Linux-only): check-features (ci.yml check runs cargo-hack on ubuntu-latest)"
            echo "  - [ci-local] SKIP (Linux-only): msrv-check (ci.yml msrv-floor runs on ubuntu-latest)"
            echo "  - [ci-local] SKIP (Linux-only): semver-check (ci.yml semver-checks runs on ubuntu-latest)"
            echo "  - [ci-local] SKIP (Linux-only): coverage (ci.yml coverage runs on ubuntu-latest)"
            echo "  - [ci-local] SKIP (Linux-only): docker-web (ci.yml docker-web builds linux/amd64 container on ubuntu-latest)"
        fi
        exit 0
    fi

    # Prerequisite checks (fail fast with actionable install commands)
    missing=0
    require_cmd() {
        local cmd="$1"
        local hint="$2"
        if ! command -v "$cmd" >/dev/null 2>&1; then
            printf '[ci-local] MISSING %s -> %s\n' "$cmd" "$hint" >&2
            missing=$((missing + 1))
        fi
    }
    require_cmd rustup "make bootstrap"
    require_cmd cargo "make bootstrap"
    require_cmd just "make bootstrap"
    if command -v rustup >/dev/null 2>&1; then
        installed_components=$(rustup component list --installed)
        for comp in rustfmt clippy; do
            if ! grep -q "^${comp}-" <<<"$installed_components"; then
                printf '[ci-local] MISSING rustup component %s -> rustup component add %s\n' "$comp" "$comp" >&2
                missing=$((missing + 1))
            fi
        done
        if [ "$target_os" = "linux" ]; then
            if ! grep -q '^llvm-tools-' <<<"$installed_components"; then
                printf '[ci-local] MISSING rustup component llvm-tools-preview -> rustup component add llvm-tools-preview\n' >&2
                missing=$((missing + 1))
            fi
            msrv=$(sed -n 's/^rust-version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' Cargo.toml | head -n 1)
            if [ -n "$msrv" ] && ! rustup toolchain list | grep -qE "^${msrv}([.-]|$)"; then
                printf '[ci-local] MISSING MSRV toolchain %s -> rustup toolchain install %s --profile minimal --no-self-update\n' "$msrv" "$msrv" >&2
                missing=$((missing + 1))
            fi
        fi
    fi
    for entry in \
        "cargo-nextest:just install-tool cargo-nextest@0.9.146" \
        "cargo-deny:just install-tool cargo-deny@0.20.2" \
        "cargo-machete:just install-tool cargo-machete@0.10.1" \
        "dprint:just install-tool dprint@0.57.4" \
        "ast-grep:just install-tool ast-grep@0.45.3" \
        "editorconfig-checker:just install-tool ubi:editorconfig-checker/editorconfig-checker@v4.0.2" \
        "ryl:just install-tool ryl@0.22.0" \
        "typos:just install-tool typos-cli@1.50.3" \
        "actionlint:just install-tool ubi:rhysd/actionlint@v1.7.12" \
        "zizmor:just install-tool ubi:zizmorcore/zizmor@v1.30.1" \
        "shellcheck:bash scripts/install-shellcheck.sh" \
        "mdbook:just install-tool mdbook@0.5.4" \
        "lychee:just install-tool ubi:lycheeverse/lychee@lychee-v0.24.2" \
        "gitleaks:just install-tool ubi:gitleaks/gitleaks@v8.30.1"
    do
        cmd="${entry%%:*}"
        hint="${entry#*:}"
        require_cmd "$cmd" "$hint"
    done
    # press:template-only start
    if ! [ -x .venv/bin/press ] && ! command -v press >/dev/null 2>&1 && ! command -v uv >/dev/null 2>&1; then
        printf '[ci-local] MISSING press / uv -> install uv (https://docs.astral.sh/uv/) for press verify\n' >&2
        missing=$((missing + 1))
    fi
    # press:template-only end
    if git rev-parse --verify --quiet "origin/main^{commit}" >/dev/null 2>&1; then
        ahead=$(git rev-list --count "origin/main..HEAD")
        if [ "${ahead}" -gt 0 ]; then
            require_cmd committed "just install-tool committed@{{committed_version}}"
        fi
    fi
    if has_openapi_changes; then
        require_cmd oasdiff "install oasdiff {{oasdiff_version}} from https://github.com/oasdiff/oasdiff/releases/tag/{{oasdiff_version}}"
    fi
    if [ "$target_os" = "linux" ]; then
        require_cmd cargo-hack "just install-tool cargo-hack@0.6.46"
        require_cmd cargo-llvm-cov "just install-tool cargo-llvm-cov@0.9.1"
        if semver_baseline_tag >/dev/null; then
            require_cmd cargo-semver-checks "just install-tool cargo-semver-checks@0.51.0"
        fi
        if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
            printf '[ci-local] MISSING docker daemon -> install/start Docker for docker-web\n' >&2
            missing=$((missing + 1))
        fi
    fi
    if [ "$missing" -ne 0 ]; then
        echo "[ci-local] Aborting: ${missing} required prerequisite(s) missing." >&2
        exit 1
    fi

    # Build with ci.yml's settings in a separate folder. A pass cleans that folder. A failure keeps
    # it, so that a retry is fast.
    export CARGO_TARGET_DIR="${PWD}/target/ci-local" CARGO_INCREMENTAL=0 CARGO_PROFILE_DEV_DEBUG=0

    just ci-hygiene
    just check-lockfile
    just check-large-files
    just check-template-receipt
    # press:template-only start
    just press-verify
    # press:template-only end
    just check-gitleaks
    just check-committed
    just deny
    just check-boundaries
    just check-unused-deps
    just lint
    just typecheck
    just test
    just docs-api
    just check-packaging
    just lib-check
    just install-check
    just install-check web
    if has_openapi_changes; then
        just api-breaking
    else
        echo "[ci-local] SKIP (openapi unchanged): api-breaking"
    fi
    if [ "$target_os" = "linux" ]; then
        just check-features
        just msrv-check
        if semver_tag=$(semver_baseline_tag); then
            just semver-check "${semver_tag}"
        else
            echo "[ci-local] SKIP (no prior v* release tag): semver-check"
        fi
        just coverage
        just docker-web {{app_name}}-serve:ci linux/amd64
    else
        echo "[ci-local] SKIP (Linux-only): check-features (ci.yml check runs cargo-hack on ubuntu-latest)"
        echo "[ci-local] SKIP (Linux-only): msrv-check (ci.yml msrv-floor runs on ubuntu-latest)"
        echo "[ci-local] SKIP (Linux-only): semver-check (ci.yml semver-checks runs on ubuntu-latest)"
        echo "[ci-local] SKIP (Linux-only): coverage (ci.yml coverage runs on ubuntu-latest)"
        echo "[ci-local] SKIP (Linux-only): docker-web (ci.yml docker-web builds linux/amd64 container on ubuntu-latest)"
    fi
    # CARGO_TARGET_DIR limits this to `target/ci-local`.
    python3 scripts/clean_target.py all
    echo "[ci-local] All ${target_os} CI parity checks passed!"

# Run all read-only workspace quality gates in parallel (py P11; format-check then check-files first per R27/R29)
[group('test'), group('dev'), group('quick start')]
[parallel]
@check: format-check check-files security check-hygiene check-shell check-tool-drift check-unused-deps check-features lint typecheck test deny
    echo "All checks passed!"

alias ca := check

# ================================
# OPTIONAL WEB SERVICE DEV LOOP (R69 F339)
# ================================

# Run the optional web service with bacon live-reload and graceful SIGTERM drain (R69)
[group('web'), group('dev')]
serve:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v bacon >/dev/null 2>&1; then
        echo "bacon not found on PATH — install with \`cargo binstall --locked bacon\` or run \`just serve-once\`" >&2
        exit 1
    fi
    exec bacon --job run-long

# Run the optional web service once via cargo without a file watcher (R69)
[group('web'), group('dev')]
[positional-arguments]
serve-once *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$#" -gt 0 ]; then
        exec cargo run -p rs-launch-blueprint-web --bin {{app_name}}-serve -- "$@"
    fi
    exec cargo run -p rs-launch-blueprint-web --bin {{app_name}}-serve

# ================================
# OPENAPI CONTRACTS, CLIENT GEN & CONTAINER IMAGE (R51, R71, R84)
# ================================

# Regenerate the committed OpenAPI 3.1 contract snapshot at openapi/openapi.json (R71 F332)
[group('web'), group('build')]
export-openapi:
    mkdir -p openapi
    EXPECTORATE=overwrite cargo test --locked -p rs-launch-blueprint-web --test openapi openapi_snapshot_is_current

# Verify zero drift between code and committed openapi/openapi.json plus F307/F312 invariants (R71)
[group('web'), group('test')]
check-openapi:
    cargo nextest run --locked -p rs-launch-blueprint-web --test openapi

# Compare working openapi/openapi.json against a base ref with oasdiff (R71 F333)
[group('web'), group('test')]
api-breaking base="origin/main":
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v oasdiff >/dev/null 2>&1; then
        echo "oasdiff {{oasdiff_version}} not found on PATH — install from https://github.com/oasdiff/oasdiff/releases/tag/{{oasdiff_version}}" >&2
        exit 1
    fi
    if ! git rev-parse --verify --quiet "{{base}}^{commit}" >/dev/null; then
        echo "error: base ref '{{base}}' does not resolve to a commit (fetch it first or pass a valid ref)" >&2
        exit 1
    fi
    if ! git cat-file -e "{{base}}:openapi/openapi.json" 2>/dev/null; then
        echo "base ref {{base}} has no openapi/openapi.json; this branch introduces the contract"
        exit 0
    fi
    mkdir -p target
    git show "{{base}}:openapi/openapi.json" > target/openapi.base.json
    oasdiff breaking target/openapi.base.json openapi/openapi.json \
        --allow-external-refs=false \
        --fail-on ERR \
        --severity-levels openapi/oasdiff-levels.txt \
        --err-ignore openapi/breaking-accepted.txt

# Internal: invoke openapi-to-rust and write standalone clients/rust/Cargo.toml
[group('web'), group('build')]
_generate-client-raw:
    #!/usr/bin/env bash
    set -euo pipefail
    openapi-to-rust generate --config openapi-to-rust.toml --quiet
    printf '%s\n' \
        '[package]' \
        'name = "rs-launch-blueprint-client"' \
        'version = "0.0.0"' \
        'edition = "2024"' \
        'rust-version = "1.98"' \
        'license = "MIT OR Apache-2.0"' \
        'publish = false' \
        '' \
        '[lib]' \
        'path = "src/mod.rs"' \
        '' \
        '[workspace]' \
        '' > clients/rust/Cargo.toml
    sed -n '/^\[dependencies\]/,$p' clients/rust/src/REQUIRED_DEPS.toml >> clients/rust/Cargo.toml
    echo "client written to clients/rust"

# Generate a standalone typed async Rust client from openapi/openapi.json via idempotent sync (R84, OV-11, RP-09)
[group('web'), group('build')]
[positional-arguments]
generate-client *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "${RSLBP_CLIENT_SYNCED:-}" != "1" ] && ! command -v openapi-to-rust >/dev/null 2>&1; then
        echo "openapi-to-rust {{openapi_to_rust_version}} not found on PATH — install with: just install-tool openapi-to-rust@{{openapi_to_rust_version}}" >&2
        exit 1
    fi
    cmd=(
        python3 scripts/sync_generated.py
        --inputs openapi/openapi.json
        --inputs openapi-to-rust.toml
        --inputs Justfile
        --output-dir clients/rust
        --stamp target/.openapi-client.sha256
        --version-cmd "openapi-to-rust --version"
        --required-file Cargo.toml
        --exclude target
        --exclude Cargo.lock
        --sync-env-var RSLBP_CLIENT_SYNCED
        --gen-cmd "just _generate-client-raw"
    )
    for arg in "$@"; do
        case "$arg" in
            --force|force) cmd+=(--force) ;;
            --check|check) cmd+=(--check) ;;
            *)
                echo "usage: just generate-client [--force|--check]" >&2
                exit 2
                ;;
        esac
    done
    "${cmd[@]}"

alias client-rust := generate-client

# Build the production multi-stage container image for rslbp-serve (R51; GHCR publish via owner 1a-A override in P11)
[group('web'), group('build')]
docker-web tag="rslbp-web:dev" platform="":
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v docker >/dev/null 2>&1; then
        echo "docker not found on PATH — install Docker or OrbStack/Colima to build {{tag}}" >&2
        exit 1
    fi
    if ! docker info >/dev/null 2>&1; then
        echo "docker daemon is not running — start Docker/OrbStack/Colima to build {{tag}}" >&2
        exit 1
    fi
    args=(-t "{{tag}}")
    if [ -n "{{platform}}" ]; then
        args=(--platform "{{platform}}" "${args[@]}")
    fi
    DOCKER_BUILDKIT=1 docker build "${args[@]}" .

# ================================
# BLAZE LOCAL ACCELERATOR (OPT-IN)
# ================================

# Fast local edit-loop check on default workspace via Blaze, falling back cleanly to Cargo
[group('blaze')]
blaze-check:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v blaze >/dev/null 2>&1; then
        exec blaze check
    fi
    echo "blaze not found on PATH — falling back to cargo check (install: just install-blaze)" >&2
    exec cargo check --workspace --all-targets --locked

# Fast local edit-loop test on default workspace via Blaze, falling back cleanly to Cargo
[group('blaze')]
[positional-arguments]
blaze-test *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v blaze >/dev/null 2>&1; then
        if [ "$#" -gt 0 ]; then
            exec blaze test "$@"
        fi
        exec blaze test
    fi
    echo "blaze not found on PATH — falling back to cargo test (install: just install-blaze)" >&2
    if [ "$#" -gt 0 ]; then
        exec cargo test --workspace --locked "$@"
    fi
    exec cargo test --workspace --locked

# Fast local run of the rslbp CLI binary via Blaze, falling back cleanly to Cargo
[group('blaze')]
[positional-arguments]
blaze-run *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v blaze >/dev/null 2>&1; then
        if [ "$#" -gt 0 ]; then
            exec blaze run --bin {{app_name}} -- "$@"
        fi
        exec blaze run --bin {{app_name}}
    fi
    echo "blaze not found on PATH — falling back to cargo run (install: just install-blaze)" >&2
    if [ "$#" -gt 0 ]; then
        exec cargo run --bin {{app_name}} -- "$@"
    fi
    exec cargo run --bin {{app_name}}

# Show Blaze version vs. rust-toolchain.toml and probe default + optional feature compatibility (P09)
[group('blaze'), group('debug')]
blaze-status:
    #!/usr/bin/env bash
    set -euo pipefail
    channel=$(sed -n 's/^channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' rust-toolchain.toml 2>/dev/null || echo "unknown")
    echo "=== Blaze Local Accelerator Status ==="
    echo "rust-toolchain.toml channel : ${channel} (Cargo-authoritative for CI, MSRV, clippy, rustfmt, releases)"
    if ! command -v blaze >/dev/null 2>&1; then
        echo "blaze                       : not installed (optional; run \`just install-blaze\` for instructions)"
        exit 0
    fi
    blaze_ver=$(blaze --version 2>&1 || echo "unknown")
    echo "blaze                       : ${blaze_ver}"
    echo ""
    probe_blaze() {
        local label="$1"
        shift
        local out rc
        rc=0
        out=$(blaze "$@" 2>&1) || rc=$?
        if [ "$rc" -eq 0 ]; then
            printf '  %-25s : PASS\n' "$label"
        elif grep -q "unknown flag \`--features\`" <<<"$out"; then
            printf '  %-25s : UNSUPPORTED BY CLI (blaze rejects --features; Cargo-authoritative)\n' "$label"
        elif grep -q "crate :: routes" <<<"$out"; then
            printf '  %-25s : BLOCKED (utoipa-axum routes! macro-call-failed in crates/web; Cargo-authoritative)\n' "$label"
        else
            local first_err
            first_err=$(grep -m1 "error" <<<"$out" || printf 'exit %d' "$rc")
            printf '  %-25s : FAIL (%s; fall back to Cargo)\n' "$label" "$first_err"
        fi
    }
    echo "Live compatibility probes:"
    probe_blaze "default workspace" check
    probe_blaze "core crate" check -p rs-launch-blueprint-core
    probe_blaze "root library crate" check -p rs-launch-blueprint
    probe_blaze "web crate" check -p rs-launch-blueprint-web
    echo ""
    echo "Upstream issue & feature policy (re-probed in P09 on blaze 0.20261127.0):"
    echo "  #598 (utoipa-gen 6.0.1)   : RESOLVED in isolated probe; web crate check still blocked by utoipa-axum 0.3.0 routes! macro"
    echo "  #1826 (metrics-util/prom) : RESOLVED in isolated probe (metrics 0.24.6 + metrics-exporter-prometheus 0.18.3 pass)"
    echo "  otel (0.33 / t-otel 0.34) : PASS in isolated probe; CLI lacks --features so Cargo remains authoritative"
    echo "  core/library loop         : \`blaze test -p rs-launch-blueprint-core\` and \`blaze build -p rs-launch-blueprint-cli --bin rslbp\` pass"
    echo "  http_adapter_boundary     : Cargo-authoritative while blaze hits async-lock easy_wrapper! macro resolution"
    echo "  cli binary/insta/proptest : Cargo-authoritative while blaze skips ring C objs and virtualizes CARGO_MANIFEST_DIR"

# Print official Blaze installer instructions and caveats (pass `apply` to run the installer)
[group('blaze'), group('install')]
install-blaze mode="":
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Blaze (https://github.com/indexable-inc/blaze) is an OPTIONAL local edit-loop accelerator."
    echo ""
    echo "Official installer:"
    echo "  curl -fsSL https://ix.dev/blaze | sh"
    echo ""
    echo "Caveats:"
    echo "  - Supported platforms: macOS Apple Silicon (arm64) and Linux (x86_64 / arm64, glibc >= 2.34)."
    echo "  - Builds with Blaze's own pinned nightly toolchain (ignores rust-toolchain.toml and MSRV)."
    echo "  - Cargo remains authoritative for CI, MSRV, clippy, rustfmt, coverage, deny, and releases."
    echo "  - Optional web/metrics features stay on Cargo while upstream #598 and #1826 remain open."
    if [ "{{mode}}" = "apply" ] || [ "{{mode}}" = "--apply" ]; then
        echo ""
        echo "Running official Blaze installer..."
        curl -fsSL https://ix.dev/blaze | sh
        if [ ! -d "${BLAZE_HOME:-$HOME/.blaze}/v2/toolchain" ]; then
            echo ""
            echo "Note: upstream indexable-inc/blaze#2465 — if \`blaze check\` reports a missing" >&2
            echo "toolchain manifest under ~/.blaze/v2/toolchain, extract the \`toolchain/\`" >&2
            echo "directory from the matching release tarball into ~/.blaze/v2/toolchain/." >&2
        fi
    else
        echo ""
        echo "Run \`just install-blaze apply\` to execute the installer directly."
    fi

# ================================
# DOCUMENTATION & API DOCS (R81, R82)
# ================================

# Build the mdBook documentation site into book/ (or an explicit dest dir) (R81)
[group('docs')]
[positional-arguments]
docs-build *args:
    #!/usr/bin/env bash
    set -euo pipefail
    dest="${1:-}"
    if [ -n "$dest" ]; then
        mdbook build --dest-dir "$dest"
    else
        mdbook build
    fi

# Serve the mdBook documentation locally with live reload (R81 F351)
[group('docs')]
docs-dev:
    mdbook serve --open

# Initialize a new mdBook scaffold (new-book-only; never pass --theme per R81 F352)
[group('docs')]
docs-init:
    mdbook init

# Remove generated mdBook output under book/ (R81)
[group('docs')]
docs-clean:
    mdbook clean

# Verify offline internal Markdown links across the repository with lychee (R82 F349)
[group('docs'), group('dev')]
docs-check:
    lychee --offline --no-progress --root-dir "$(pwd)" .

# Build public docs.rs-faithful library docs across feature sets and workspace rustdoc with warnings denied (R82 F353)
[group('docs'), group('dev')]
docs-api:
    RUSTDOCFLAGS="-D warnings" cargo doc --locked --no-deps -p rs-launch-blueprint-core -p rs-launch-blueprint --no-default-features
    RUSTDOCFLAGS="-D warnings" cargo doc --locked --no-deps -p rs-launch-blueprint-core -p rs-launch-blueprint
    RUSTDOCFLAGS="-D warnings" cargo doc --locked --no-deps -p rs-launch-blueprint-core -p rs-launch-blueprint --all-features
    RUSTDOCFLAGS="-D warnings" cargo doc --locked --workspace --no-deps --all-features --document-private-items

# ================================
# COMMUNITY & CONTRIBUTORS (R47)
# ================================

# Update CONTRIBUTORS.md locally via contributors-please (render if state exists, else non-interactive init)
[group('docs'), group('dev')]
update-contributors:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -f .contributors.jsonl ]; then
        {{contributors_runner}} render --config-file .contributors.yml
    else
        origin_url=$(git remote get-url origin 2>/dev/null || true)
        owner_repo=$(printf '%s\n' "$origin_url" | sed -E 's#^(https?://[^/]+/|ssh://git@[^/]+/|git@[^:]+:)##; s#\.git$##')
        owner="${owner_repo%%/*}"
        repo="${owner_repo#*/}"
        if [ -z "$owner" ] || [ -z "$repo" ] || [ "$owner" = "$repo" ]; then
            owner="smorinlabs"
            repo="{{package_name}}"
        fi
        server_args=()
        if [ -n "${GITHUB_SERVER_URL:-}" ]; then
            server_args=(--github-server-url "${GITHUB_SERVER_URL}")
        fi
        {{contributors_runner}} init --non-interactive \
            --owner "$owner" \
            --repo "$repo" \
            --config-file .contributors.yml \
            "${server_args[@]}"
    fi

alias contributors := update-contributors

# ================================
# DEBUG & DIAGNOSTICS
# ================================

# Collect system, toolchain, and workspace information for debugging
[group('debug')]
debug-info:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="${HOME}/.local/bin:${CARGO_HOME:-$HOME/.cargo}/bin:${PATH}"
    echo "## Debug Information"
    echo ""
    echo "### System"
    echo "- Date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "- OS: $(uname -s) $(uname -r)"
    echo "- Arch: $(uname -m)"
    echo "- Git branch: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo 'unknown')"
    echo ""
    echo "### Rust & Dev Tools"
    echo "- rustc: $(rustc --version 2>/dev/null || echo 'not found')"
    echo "- cargo: $(cargo --version 2>/dev/null || echo 'not found')"
    echo "- active toolchain: $(rustup show active-toolchain 2>/dev/null || echo 'not found')"
    echo "- clippy: $(cargo clippy --version 2>/dev/null || echo 'not found')"
    echo "- rustfmt: $(cargo fmt --version 2>/dev/null || echo 'not found')"
    echo "- cargo-deny: $(cargo deny --version 2>/dev/null || echo 'not found')"
    echo "- cargo-audit: $(cargo audit --version 2>/dev/null || echo 'not found')"
    echo "- cargo-nextest: $(cargo nextest --version 2>/dev/null | head -n 1 || echo 'not found')"
    echo "- cargo-insta: $(cargo insta --version 2>/dev/null || echo 'not found')"
    echo "- cargo-llvm-cov: $(cargo llvm-cov --version 2>/dev/null || echo 'not found')"
    echo "- cargo-hack: $(cargo hack --version 2>/dev/null || echo 'not found')"
    echo "- cargo-machete: $(cargo machete --version 2>/dev/null || echo 'not found')"
    echo "- cargo-semver-checks: $(cargo semver-checks --version 2>/dev/null || echo 'not found')"
    echo "- just: $(just --version 2>/dev/null || echo 'not found')"
    echo "- lefthook: $(lefthook version 2>/dev/null || echo 'not found')"
    echo "- dprint: $(dprint --version 2>/dev/null || echo 'not found')"
    echo "- ast-grep: $(ast-grep --version 2>/dev/null || echo 'not found')"
    echo "- committed: $(committed --version 2>/dev/null || echo 'not found')"
    echo "- gitleaks: $(gitleaks --version 2>/dev/null || echo 'not found')"
    echo "- editorconfig-checker: $(editorconfig-checker --version 2>/dev/null || echo 'not found')"
    echo "- ryl: $(ryl --version 2>/dev/null || echo 'not found')"
    echo "- typos: $(typos --version 2>/dev/null || echo 'not found')"
    echo "- actionlint: $(actionlint --version 2>/dev/null | head -n 1 || echo 'not found')"
    echo "- zizmor: $(zizmor --version 2>/dev/null || echo 'not found')"
    echo "- shellcheck: $(shellcheck --version 2>/dev/null | sed -n '2p' || echo 'not found')"
    echo "- mdbook: $(mdbook --version 2>/dev/null || echo 'not found')"
    echo "- lychee: $(lychee --version 2>/dev/null || echo 'not found')"
    echo "- blaze (optional): $(blaze --version 2>/dev/null || echo 'not installed')"
    echo ""
    echo "### Workspace Manifest"
    echo "- Package: {{package_name}}"
    echo "- Primary binary: {{app_name}}"
    echo "- Toolchain file: $(tr '\n' ' ' < rust-toolchain.toml 2>/dev/null || echo 'missing')"
