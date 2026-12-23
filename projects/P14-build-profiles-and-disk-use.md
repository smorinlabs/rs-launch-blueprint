# P14 — Build profiles and disk use

**References**
- **Trunk:** [PROJECTS.md](../PROJECTS.md)
- **Depends on:** P04
- **Prior art:** [R68 release binary artifacts](../research/topics/68-release-binary-artifacts/DECISION.md)

**Status:** `[~]` in progress. Profiles and commands merged as #43, and cleanup as #45. The third pull request adds `just seed-target`.

**Goal/Requirement**: Keep `target/` small in everyday work, and give each kind of build one named command.
- Everyday builds carry no debug info, as in GitHub CI. A separate `debugging` profile has full debug info for workspace crates.
- `release`, `dist`, and CI's environment variables stay as they are, because `tests/release_contract.rs` and `tests/workflows_contract.rs` lock them.
- Projects made from the template get the same profiles, commands, and editor targets.

**Out of Scope**
- Merging the 16 root test programs. CI selects tests by those names, so that is a separate project.
- `cargo-sweep`, `cargo-hakari`, `sccache`, and thin link-time optimization for `release`

### Tests & Tasks

**Pull request 1: profiles and commands**
- [x] [P14-TS01] Test that `dev`, `debugging`, and `profiling` match their intended settings (`tests/release_contract.rs`)
- [x] [P14-TS02] Test the commands behind `just build`, `just check-fast`, and `just coverage` (`tests/justfile_contract.rs`)
- [x] [P14-TS03] Test that each VS Code launch target names a real package and program, and uses `debugging` (`tests/repo_hygiene.rs`)
- [x] [P14-T01] Add the `dev`, `debugging`, and `profiling` profiles to the root `Cargo.toml`
- [x] [P14-T02] Add `just build [profile]` and `just check-fast`
- [x] [P14-T03] Give `just coverage` the debug level that CI's coverage job uses (reversed by P14-T12)
- [x] [P14-T04] Fix the VS Code launch targets, which named a package that contains no programs
- [x] [P14-T05] Check `debugging` on Linux with `gdb`, `lldb`, and a panic

**Pull request 2: cleanup**
- [x] [P14-TS04] Test the version-change hook, the cleanup commands, local CI's settings, and the worktree list
- [x] [P14-T06] Remove old workspace output when a pull changes the version (not on a branch switch, which would run that branch's own hook commands)
- [x] [P14-T07] Add `just clean` and `just clean-all`
- [x] [P14-T08] Run `just ci-local` in its own `target/ci-local` folder, and delete it when the run passes
- [x] [P14-T09] Show the size of `target/debug` and any leftover worktrees in `just doctor`
- [x] [P14-T10] Document profiles, commands, and disk use in the docs and `AGENTS.md`
- [x] [P14-T12] Build coverage without debug info, locally and in CI: on Linux, an identical report from about half the disk space

**Follow-up: the hook tool check**
- [x] [P14-TS06] Test the `lefthook` version check with older, equal, newer, and unreadable versions
- [x] [P14-T13] Accept the pinned `lefthook` version or newer in `just check-deps`, `just setup`, `just hooks-install`, and `make hook-check`
- [x] [P14-TS07] Test that the `pre-push` secret scan checks every pushed branch and tag, and ignores local branches that are not pushed
- [x] [P14-T14] Scan only the pushed commits, so a finding in another local branch cannot block a push

**Pull request 3: faster new worktrees**
- [x] [P14-TS05] Test that `just seed-target` copies only third-party packages, and refuses while a build is running, or when `target/` already exists
- [x] [P14-T11] Add `just seed-target <checkout>`, which copies compiled third-party packages from another checkout
      2026-12-22, macOS arm64: a new worktree's first build of every target compiled 4 packages instead of 263, in 7 seconds instead of 16, copy included. It added 0.6 GB of disk instead of 1.4.

- [ ] Regression Test Status

### Deliverable
```bash
just build              # everyday build
just build debugging    # full debug info for a debugger
just check-fast         # Clippy and tests once, default features
just clean              # remove our own output, keep everyday third-party packages
just seed-target ../x   # start a new worktree with the packages compiled in ../x
```

### Automated Verification
- `just check`, `just press-verify`, and `just check-packaging` pass
- `cargo nextest run --test release_contract --test justfile_contract --test repo_hygiene` passes

### Manual Verification
- In VS Code, start "CLI: Launch" and confirm that a breakpoint in `crates/cli/src/main.rs` stops the program
