# AGENTS.md — rs-launch-blueprint charter

`AGENTS.md` is the single canonical AI-assistant instruction hub for this
repository (read directly by Cursor, Devin, Codex, and Antigravity, and
imported via `@AGENTS.md` in `CLAUDE.md`; no `.cursor/`, `.windsurf/`, or
`.devin/` rule directories are committed per `R43`).

Read, in order: `README.md`, `docs/port/README.md` (verdict vocabulary),
`research/CLAUDE.md` (research index) before touching anything.

## Governing Principles

- Research engineering principles and ecosystem best practices first (spec §2,
  owner amendment A5). Existing py/ts implementations are evidence, not winners
  by default. Preserve the intended outcomes using justified native designs.
- Track departures from recorded patterns as `OVERRIDE (OV-nn)` with
  `**Argument:**` and `**Options:**`; agreement alone is not evidence of fitness.
- Never assign a verdict from memory; cite the files in both source repos.
- Work in a worktree branched from `origin/main`; never commit to `main`.
- Remove your worktree once its pull request has merged: with `brot object clean`
  if [`brot`](https://github.com/smorinlabs/bitrot-sanitation) is installed,
  otherwise with `git worktree remove`. Never share one `target/` between worktrees.
- Run audits and probes without credentials in the environment, and never print
  the full environment. Scan transcripts for secrets before keeping or sharing
  them; being ignored by Git does not make them safe.
- Returning to P01/P02 research maintenance after an interruption, start with
  `uv run --offline --no-project --no-python-downloads --no-cache python3 scripts/research_scan.py --todo`.
  Run `bash scripts/check-research-tree.sh --require-owner-review` before opening a PR.

## CI runners: change variables, not workflows

Every job picks its runner through a repository variable with a GitHub-hosted default. To run a
private repository's CI on Luxor, Blacksmith, or another provider, set `RUNNER_UBUNTU` or
`RUNNER_MACOS`: `gh variable set NAME --repo OWNER/REPO --body LABEL`. To return to GitHub,
delete them.

- Never edit `runs-on` to change provider, and never run `luxor runners migrate`.
- Set variables on one repository, never on the organization.
- In a public repository, including the template itself, leave every runner variable unset.
- Leave `RUNNER_PROTECTED_*` unset everywhere. Those jobs can receive release or AI keys, or
  publish, and stay on GitHub.
- A new job uses the same expressions as its neighbors; `just check-workflows` enforces them
  ([ADR 0006](docs/adr/0006-runner-labels-from-repository-variables.md)).

## Canonical Development Commands (`just`)

Two-level setup (`R42`): `Makefile` is Level 1 bootstrap (`rustup` + `just`);
`Justfile` is Level 2 for every day-to-day task.

- `make bootstrap` — install Level 1 base toolchain (`rustup` + `just`)
- `make check` / `make hook-check` — verify base toolchain / report-only git-hook readiness
- `just setup` — activate pinned toolchain, install declared dev tools, wire `lefthook` hooks, and configure `.gitmessage`
- `just check-deps` — verify that dev tools are at their pinned version or newer, Python is 3.11 or newer, and `rustup` components are installed
- `just check` — run all read-only quality gates in parallel (`format-check`, `check-files`, `security`, `check-hygiene`, `check-shell`, `check-tool-drift`, `check-unused-deps`, `check-features`, `lint`, `typecheck`, `test`, `deny`)
- `just check-tool-drift` — check that `Justfile`, `mise.toml`, the Flox environment, and CI name the same tool versions
- `just build [profile]` — build with the everyday `dev` profile, or with `debugging` (full debug info), `profiling`, `release`, or `dist`
- `just test-changed [base]` — fast diff-scoped inner-loop tests via `cargo-nextest` `[profile.tdd]` (staged, unstaged, untracked; clean-tree fallback `<merge-base>..HEAD`; includes `crates/web` and `ci-contracts` routing; exits `0` on non-contract docs-only; supports `--dry-run`, `--list-packages`, `--json`)
- `just test-prepush` — outer-loop pre-push regression gate: single-pass workspace tests + doctests (`live` excluded; default ON in `lefthook` `pre-push` with docs-only fast-skip)
- `just check-fast` — run Clippy and the tests once while editing
- `just mutants [options]` — report bugs the tests would miss in `crates/core` (about 20 minutes; run it by hand)
- `just clean` / `just clean-all` — remove this project's own build output and the check folders / remove everything (never run plain `cargo clean`: it can break a running build)
- `just seed-target <checkout>` — in a new worktree, before the first build: copy the third-party packages compiled in another checkout
- `just ci-local` — run the CI steps locally in `target/ci-local`, which is deleted after a pass
- `just doctor` — report tool version drift, build output size, and leftover worktrees
- `just format` / `just format-files` — format Rust (`cargo fmt`) and non-code files (`dprint fmt`)
- `just security` — run `ast-grep` security rule self-tests and full-tree scan (`R31`)
- `just check-hygiene` — run `editorconfig-checker`, `ryl`, `typos`, and `actionlint` (`R40`)
- `just check-large-files` / `just check-lockfile` — run the 1 MiB blob guard (`R14`) / `Cargo.lock` freshness guard (`R41`)
- `just hooks-install` / `just hooks-run` — wire `lefthook` hooks / run pre-commit suite over all files
- `just docs-build` / `just docs-dev` / `just docs-clean` — build, live-serve, or clean the `mdBook` documentation site (`R81`)
- `just docs-check` / `just docs-api` — verify offline Markdown links (`lychee`) and build strict rustdoc API docs across all features (`R82`)
- `just blaze-check` / `just blaze-test` / `just blaze-status` — opt-in Blaze local edit-loop accelerator (automatic Cargo fallback)
- `just debug-info` — print environment, toolchain, and workspace diagnostics
- `just --list` — list every recipe and alias

## `Justfile` Conventions (`R42`, `R43`)

- Invoke `cargo-<sub>` executables (including `rustfmt` and `clippy`) as `cargo <sub>` and all other dev tools as bare executables on `PATH`. Never add provisioner prefixes (`mise exec`, `cargo bin`, `uv run`) or Cargo `[alias]` entries.
- Keep one authoritative tool table in `Justfile`. When a version changes there, change it in `mise.toml` and `.flox/env/manifest.toml` too, then run `flox activate` once to update `manifest.lock` ([ADR 0003](docs/adr/0003-optional-mise-and-flox-setups.md)).
- Every recipe carries a `[group(...)]` attribute and concise comment.
- Keep `[parallel] @check` strictly read-only (`format-check` first, `check-files` second, ahead of compile-heavy legs).
- Opt-in fixers (`format`, `lint-fix`) stay separate from check-only gates.

## project-harness — project workflow skills

This repo uses the `project-harness` plugin. Project state lives
in `PROJECTS.md` (the trunk) and `projects/P<NN>-*.md` (per-project
files). When the user mentions a project, plan, milestone, or
backlog, route through one of:

- `using-project-harness` — bootstrap and orientation
- `project-next` — what's in progress / next / recently touched
- `project-add` — capture an idea (≤4 questions, atomic ID reserve)
- `project-refine` — flesh out / scope / decompose / refine
  references
- `project-audit` — verify state matches conventions; fix per
  finding

**Schema (self-describing for external tools).** Trunk rows use
the standard markdown-link format
`- [<glyph>] **P<NN>** — [<title>](projects/P<NN>-<slug>.md)`.
Every non-`[?]` per-project file has a `**References**` block at
the top whose first bullet is
`- **Trunk:** [PROJECTS.md](../PROJECTS.md)` — the back-pointer
to the trunk — followed by canonical labels (`Spec`, `Design`,
`Plan`, `Depends on`, `Successor of`, `Tracking`, `Discussion`,
`Prior art`). Bidirectional links mean a tool that lands on
either file can navigate to the other without prior knowledge of
the conventions. See project-audit's references-block format
(project-audit skill, project-harness plugin) for the full format
and the discovery helper.
