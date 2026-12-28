# Development Workflow

`rs-launch-blueprint` uses a two-level task model (`R42`): `Makefile` handles
Level 1 base toolchain installation (`rustup` + `just`), and `Justfile` handles
every day-to-day task using bare executables on `PATH` and `cargo <sub>`
subcommands.

## Daily Edit Loop

1. **Format before checking:**
   ```bash
   just format          # cargo fmt --all && dprint fmt
   ```
2. **Run all read-only quality gates in parallel (`[parallel] @check`):**
   ```bash
   just check
   ```
   `just check` executes `format-check`, `check-files`, `security`,
   `check-hygiene`, `check-shell`, `check-tool-drift`, `lint`, `typecheck`,
   `test`, and `deny` without modifying any file.
3. **Fast local edit-test ladder:**
   - `just test-changed [base]` is the default inner loop: it diffs staged,
     unstaged, and untracked files (falling back to `<merge-base>..HEAD` on a
     clean tree), runs only affected crates (including `crates/web`) or
     `ci-contracts` under `.config/nextest.toml` `[profile.tdd]`, and exits `0`
     on pure docs-only edits. Pass `--list-packages` or `--json` for
     runner-decoupled output.
   - `just check-fast` runs Clippy and the full workspace test suite once, with
     default features. Run `just check` before opening a pull request.
   - Core/CLI iteration with opt-in Blaze (`just blaze-status`,
     `blaze test -p rs-launch-blueprint-core`, `just blaze-check`). See
     [Blaze Local Accelerator](../tools/blaze.md).
   - Web service hot reload with `bacon` (`just serve`) or foreground runs
     (`just serve-once`).

## Optional: Tools from mise or Flox

`just setup` installs every development tool. If you already use
[mise](https://mise.jdx.dev) or [Flox](https://flox.dev), you can get the same
versions from it instead:

| Tool manager | Command         | What it does                                                                   |
| ------------ | --------------- | ------------------------------------------------------------------------------ |
| mise         | `mise install`  | Installs the versions in `mise.toml`. On Intel Macs, `ryl` has no release.     |
| Flox         | `flox activate` | Opens a shell with the tools in `.flox/env/manifest.toml`. Not for Intel Macs. |

Both are optional. Rust itself always comes from `rustup`, and `just setup` still
adds the Rust components and Git hooks.

If mise already manages your shell, it reads `mise.toml` as soon as you enter the
folder, and it can download a listed tool the first time you run it.

To change a tool's version:

1. Change it in `Justfile`, `mise.toml`, and `.flox/env/manifest.toml`. CI pins
   some tools too.
2. Run `flox activate` once, which updates `.flox/env/manifest.lock`.
3. Run `just check-tool-drift`, which names any file that still differs. It needs
   neither mise nor Flox, and also runs in `just check` and CI.

`ryl` isn't in Flox's catalog, so `.flox/env/manifest.toml` points to a small
recipe in this repository, `nix/ryl/flake.nix`, at a fixed commit. To
update it, change the recipe, push it, and use the new commit in the manifest.

## Build Profiles

`just build <profile>` builds the library, core, and CLI. To include the web
service, add `--workspace` after the profile, as in `just build dev --workspace`.
Each profile writes to its own folder in `target/`.

| Command                | Use it for                                | Output              |
| ---------------------- | ----------------------------------------- | ------------------- |
| `just build`           | Everyday builds, with no debug info       | `target/debug/`     |
| `just build debugging` | A debugger, or complete backtraces        | `target/debugging/` |
| `just build profiling` | A profiler: optimized, with line tables   | `target/profiling/` |
| `just build release`   | The optimized program                     | `target/release/`   |
| `just build dist`      | The build `cargo-dist` uses for a release | `target/dist/`      |

In everyday builds, a panic still reports its file and line, but the other
backtrace frames show only function names. To run the tests with full debug
info, use `just test --cargo-profile debugging`.

## Disk Use

Everything in `target/` is a cache that Cargo can rebuild. Cargo never removes
output from older versions of this project, so the folder grows.

| Command          | What it removes                                                              |
| ---------------- | ---------------------------------------------------------------------------- |
| `just clean`     | This project's own output, and the local check folders described below.      |
| `just clean-all` | Everything. The next build starts from nothing.                              |
| `just doctor`    | Nothing. It reports the size of `target/debug` and of each worktree's cache. |

`just clean` keeps the third-party packages compiled for everyday builds. It
removes the separate folders of `just lib-check`, `just install-check`,
`just coverage`, and `just ci-local` whole. It leaves builds for another
platform (`--target`) alone; use `just clean-all` for those.

`just clean` and `just clean-all` wait for a running build. Plain `cargo clean`
does not, and can break one.

- **After a version change:** once Git hooks are installed, a pull that changes
  the project version removes this project's old output. Compiled third-party
  packages stay. After a rebase or a branch switch, run `just clean` yourself.
- **Local CI:** `just ci-local` builds in `target/ci-local`. A pass deletes that
  folder. A failure keeps it, so a retry is fast.
- **Worktrees:** each has its own `target/`. Don't share one between worktrees,
  because their builds would wait for each other. When a worktree's pull request
  has merged, remove the worktree.
- **A faster first build:** in a new worktree, run `just seed-target <checkout>`,
  where `<checkout>` is another checkout of this repository that you have built.
  It copies the third-party packages compiled there, so the first build compiles
  only this project's own and any that differ. It refuses if a build is running
  there, or if the new worktree already has a `target/`.

## Git Hooks (`lefthook`, `R37`–`R41`)

`just setup` wires `lefthook.yml` and sets `git config commit.template .gitmessage`:

- **`pre-commit` (parallel):** `cargo fmt --all --check`, `dprint check`,
  `cargo clippy --workspace --all-targets --locked -- -D warnings` (tagged
  `compiles`, when `.rs` or `.toml` files are staged), `ast-grep scan --error`,
  ShellCheck (`scripts/check-shell.sh`), `gitleaks` staged scan,
  `scripts/check-large-files.sh --staged` (`1 MiB`),
  `scripts/check-cargo-lock.sh`, `editorconfig-checker`, `ryl`, `typos`, and
  `actionlint`. Run `just check-openapi` separately after changing web routes or
  schemas to verify `openapi/openapi.json` has not drifted.
- **`commit-msg`:** `committed --fixup --wip --commit-file {1}` enforcing
  Conventional Commits (11 allowed types, 50/72/72 soft-line caps).
- **`pre-push`:** `gitleaks` scan of the commits being pushed, not of other
  local branches (`scripts/scan-pushed-commits.sh`), plus a default-ON outer
  regression gate (`RS_PROJECTS_PREPUSH_TESTS:-1`) that fast-skips strictly
  docs-only pushes and otherwise runs `just test-prepush` (single-pass
  `--workspace` tests + `--doc` doctests, excluding `live` tests). Set
  `RS_PROJECTS_PREPUSH_TESTS=full` to run the 7-pass `just test` matrix on
  push, or bypass only the test job while keeping `gitleaks` running via
  `RS_PROJECTS_PREPUSH_TESTS=0 git push` or `LEFTHOOK_EXCLUDE=test git push`.
- **`post-merge`:** removes this project's old build output when a pull changes
  the project version (see [Disk Use](#disk-use)). It skips the cleanup while a
  build is running, and never makes a pull fail. There is no `post-checkout`
  hook, because it would run the commands of any branch you switch to.

Run the entire pre-commit suite across all tracked files at any time:

```bash
just hooks-run
just hook-check        # Report-only readiness check for hook binaries
```

## DevContainer (`R44`) & VS Code (`R28`)

- `.devcontainer/devcontainer.json` uses a digest-pinned Debian Trixie Rust
  image (`mcr.microsoft.com/devcontainers/rust:2.1.1-trixie@sha256:...`) and
  runs `.devcontainer/post-create.sh` (`rustup toolchain install`,
  `make bootstrap`, `just setup`).
- `.vscode/` configures `rust-analyzer` with Clippy as its check command,
  recommends `rust-lang.rust-analyzer` and `vadimcn.vscode-lldb`, and provides
  ready-to-run LLDB launch targets for `rslbp` and `rslbp-serve`, built with the
  `debugging` profile.

## Updating Dependencies & Packaging Checks

After editing `Cargo.toml` or workspace member manifests:

```bash
just check-lockfile     # Verify Cargo.lock is synchronized across workspace roots
just deny               # Check bans, advisories, licenses, and sources
just check-packaging    # Run all 4 R26 packed .crate content and metadata guards
just install-check      # Pack -> extract -> cargo install into throwaway root -> --version
just install-check web  # Same smoke check with --features web (verifies rslbp-serve)
```
