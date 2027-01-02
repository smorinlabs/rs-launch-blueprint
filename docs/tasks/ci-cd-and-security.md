# CI/CD and Security Workflows

Every workflow in `.github/workflows/` follows uniform hardening rules (`R08`,
`R09`, `R20`): top-level `permissions: {}` with minimal per-job re-grants,
`persist-credentials: false` on every `actions/checkout`, runner labels
from repository variables with GitHub-hosted defaults, and 40-hex SHA pinning with version comments (`# vX.Y.Z`) on all
third-party actions.

Validate all workflows locally before pushing:

```bash
just check-workflows    # actionlint + zizmor + R08 permissions + R20 pin comments + R09 runners
```

## Main Pull-Request Pipeline (`ci.yml`, `R11`, `R12`)

`ci.yml` never uses trigger-level `paths:` filters (which leave required checks
stuck in `Pending`). Instead, a fast, fail-closed `plan` job on `ubuntu-slim`
computes literal `true`/`false` surface outputs (`code`, `core`, `root`, `cli`,
`web`, `contracts`, `docker`, `packaging`, `openapi`, `workflows`, `docs`,
`release`, `ci_full`) plus a dynamic `check_matrix` so unrelated jobs skip
cleanly and report success:

| Tier   | Job             | Runner / Trigger Condition                                                       | Purpose                                                                                                                                                                                                                                                                                                        |
| ------ | --------------- | -------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Tier 0 | `plan`          | `RUNNER_UBUNTU` (Always)                                                         | Fail-closed surface detector (`--no-renames`), `docs/*` / `projects/*` / `research/*` docs-only fast path, verified `release-please` fast path, and `ci:full` / `CI_PR_MODE` / `CI_PR_OS_MATRIX`.                                                                                                              |
| Tier 1 | `hygiene`       | `RUNNER_UBUNTU` (Always, no `needs:`)                                            | `.github/actions/setup-ci-tools`, `rustfmt`, `ast-grep`, `zizmor`, `actionlint` + R09/R12 guards, parallel `dprint`/`editorconfig`/`ryl`/`typos`/ShellCheck/R08/R20/`mdbook`/R14 large-files/`scripts/test_ci_scripts.py`/`just check-tool-drift`, `committed` (`R38`), `oasdiff` (`R71`), `lychee --offline`. |
| Tier 2 | `check`         | `check_matrix` (`code \|\| contracts \|\| docker`)                               | Surface-scoped `cargo-deny`, `cargo-machete`, `cargo-hack` (`core`/`root`), Clippy (`CARGO_BUILD_WARNINGS=deny`), nextest (`ci-code` + 1x `ci-contracts`), doctests, `rslbp-serve`, strict `rustdoc`.                                                                                                          |
| Tier 2 | `msrv-floor`    | `RUNNER_UBUNTU` (`core \|\| root \|\| cli \|\| web`)                             | Verifies `Cargo.toml` declared `rust-version` (`1.98`) compiles across affected targets/features.                                                                                                                                                                                                              |
| Tier 2 | `semver-checks` | `RUNNER_UBUNTU` (`core \|\| root`)                                               | `cargo-semver-checks` across default, minimal, and `--all-features` on changed published library crates (`R04`).                                                                                                                                                                                               |
| Tier 2 | `install-smoke` | `RUNNER_UBUNTU` (`core \|\| root \|\| cli \|\| web \|\| packaging \|\| release`) | Surface-gated `just lib-check`, CLI/web `just install-check`, and checksum-verified `cargo-dist 0.33.0` `dist plan` (`R50`, `R68`).                                                                                                                                                                            |
| Tier 2 | `coverage`      | `RUNNER_UBUNTU` (`core \|\| root \|\| cli \|\| web`)                             | `just coverage` (or `just coverage non-web` when `web` is unchanged) + artifact upload (`R35`).                                                                                                                                                                                                                |
| Tier 2 | `docker-web`    | `RUNNER_UBUNTU` (`core \|\| root \|\| web \|\| docker`)                          | Non-root distroless BuildKit image build + `/healthz` + `SIGTERM` `143` smoke tests (`R51`).                                                                                                                                                                                                                   |
| Gate   | `ci-ok`         | `RUNNER_UBUNTU` (Always, `needs:` every job above)                               | Single required branch-protection check folding all jobs via positive `jq` allow-list (`R12`) and rendering a Pattern C Markdown summary.                                                                                                                                                                      |

### Selective CI Controls & Escape Hatches

- **Force full suite on any PR:** add the `ci:full` label (and push a commit, as
  GitHub re-runs replay the original event payload) or set repository variable
  `CI_PR_MODE=full`.
- **Cross-OS PR matrix:** code PRs run on `[ubuntu, macos]` by
  default. Cost-constrained private child repositories may set repository
  variable `CI_PR_OS_MATRIX=linux-only` to run PRs on Linux while
  keeping full cross-OS coverage on `merge_group`, `push` to `main`, `ci:full`,
  and `CI_PR_MODE=full`.

### Choosing a Runner Provider

Change repository variables, not workflow files. For example, to run a private repository's
ordinary Linux jobs on another provider:

```bash
gh variable set RUNNER_UBUNTU --repo <owner>/<repo> --body <label>
```

To return to GitHub, run `gh variable delete RUNNER_UBUNTU --repo <owner>/<repo>`. A new value
applies to runs that start afterwards. Check which runner the next run used, because a mistyped
label leaves the job waiting instead of failing. Leave every variable unset in a public
repository, including the template itself, and leave `RUNNER_PROTECTED_*` unset everywhere. The variables and their defaults are
listed in [ADR 0006](../adr/0006-runner-labels-from-repository-variables.md).

### Compile Speed, Caching & Arch-Aware CI Tools

- **Debug stripping & incremental off:** `ci.yml`,
  `bootstrap-acceptance.yml`, and `canary.yml` declare workflow-level
  `CARGO_INCREMENTAL=0` and `CARGO_PROFILE_DEV_DEBUG=0`, retaining full Rust
  `file:line` panic locations via `#[track_caller]` while shrinking
  `target/debug/deps` (measured `-34.5%` in multi-crate workspaces) and Cargo
  caches (`-18%`). `[profile.dev]` in the root `Cargo.toml` sets the same
  `debug = 0` for local builds. Coverage uses it too: line counts come from
  separate instrumentation, so debug info only makes that build larger.
- **Linux `mold` fast linker (and when to add `sccache`):** Linux compile/test
  jobs (`check` on Linux, `install-smoke`, `msrv-floor`, and
  `bootstrap-acceptance`) use `mold` (`-C linker=clang -C link-arg=-fuse-ld=mold`)
  to speed up multi-binary linking without altering macOS lanes. `sccache`
  (`SCCACHE_GHA_ENABLED=true`) is intentionally **not** enabled on the default
  4-crate template: live CI benchmarking on PR #36 showed that `cargo-hack`
  powersets and multi-tier smoke builds emit `1,500+` sub-second `rustc` calls
  (averaging `0.20–0.63 s` locally), which is faster than a GitHub Actions Cache
  HTTP round-trip (`0.25–0.50 s`) and triggers GHA Cache API write throttling.
  Reserve `sccache` for the **10–30 crate scaling tier** below (where individual
  crates take `5–35 s` to compile), and always keep `RUSTC_WRAPPER=""` on
  `coverage` so `sccache` never interferes with `cargo-llvm-cov` instrumentation.
- **Cached, arch-aware, SHA-256-verified tool installer (`.github/actions/setup-ci-tools`):**
  Consolidates external binary installs (`ast-grep`, `ryl`, `editorconfig-checker`,
  `actionlint`, `mdbook`, `shellcheck`, `lefthook`) into one composite action with
  `Linux:X64` and `Linux:ARM64` checksum tables, a single `~/.cache/ci-tools`
  `actions/cache@v6` key per OS/arch/pin set, `curl --retry 3 --retry-delay 2`
  atomic downloads on cache miss, and **unconditional `sha256sum -c` verification
  on both cache hit and cache miss** to prevent GitHub Actions cache poisoning.
- **ARM64 Linux runner option (`ubuntu-24.04-arm`, `R09`):** set the repository variable
  `RUNNER_UBUNTU=ubuntu-24.04-arm` for lower private-repo runner cost and 4-vCPU ARM64
  throughput. This moves every ordinary Linux job. `.github/actions/setup-ci-tools`, `mold`, and
  `taiki-e/install-action` are arch-aware, and the Linux-only steps in the matrix `check` job are
  gated on `runner.os == 'Linux'`. Keep `docker-web` and `cargo-dist` release targets aligned
  with their target architecture.
- **Docs-only fast path (`R11`):** `plan` classifies `docs/*`, `projects/*`, and
  `research/*` as docs-only (keeping packaged `README.md` and `CHANGELOG.md`
  fail-closed), skipping Tier-2 Rust, macOS, and Docker jobs on planning,
  research, and doc PRs while `hygiene` still runs unconditionally.
- **Tier-1 Python CI & workflow guards (`scripts/test_ci_scripts.py`):** Runs in
  `<1 s` inside `hygiene`'s parallel runner (`scripts/ci-run-parallel.sh`) before
  any compilation, unit-testing shipped CI scripts (`ci_step_summary.py`,
  `ci-run-parallel.sh`, `reset_workspace_version.py`, `sync_generated.py`),
  enforcing `PbtDependencyHygieneSpec`, running `bash -n` on every literal `run:`
  block in `.github/actions/*/action.yml` (closing `actionlint`'s composite-action
  blind spot), guarding mandatory steps against accidental `if:` /
  `continue-on-error:` bypasses, and checking workspace member coverage.

### Scaling Selective Testing in Larger Child Workspaces

This 4-crate blueprint uses path-based Cargo DAG gating with cache-aligned
feature unification (`main` warms `Swatinem/rust-cache` via `save-if`). As a
stamped child repository grows beyond ~10 crates, step up along this ladder:

| Workspace Size                              | Recommended Tooling                                                                                                 | Why                                                                                                                                        |
| ------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| 4–10 crates                                 | Built-in `ci.yml` `plan` + `nextest` profiles + `Swatinem/rust-cache`                                               | Zero extra manifests; deterministic cache reuse.                                                                                           |
| 10–30 crates (or excluded generated crates) | Live-hash dependency-only Cargo cache pruning + shard-before-lock keys + `mold`/`sccache` + optional `cargo-hakari` | Preserves excluded generated local crates, prunes stale hashes, prevents cross-shard invalidation, and avoids `build` vs. `test` rebuilds. |
| 30–50 crates                                | `cargo-hakari` (workspace-hack crate) + `cargo-affected` / `cargo-nextest`                                          | Eliminates feature-unification rebuilds across many leaf crates and computes reverse-DAG crate selection automatically.                    |
| 50+ crates / polyglot                       | `moon` or `Bazel` (with remote build cache)                                                                         | Content-addressed per-target caching and fine-grained affected graphs across languages.                                                    |

For the **10–30 crate scaling tier**, add `cargo-hakari` early whenever
`[dev-dependencies]` feature divergence causes `cargo build` and `cargo test` to
compile the dependency graph twice, and use two cache mechanics to bridge the
gap between `Swatinem/rust-cache` and `Bazel`:

1. **Live-hash dependency-only Cargo cache pruning:** `Swatinem/rust-cache` evicts
   excluded local path crates (such as generated SDKs or `clients/rust`) and can
   retain stale dependency generations across lockfile churn. Pair
   `actions/cache/restore@v6` + gated `actions/cache/save@v6` (`main` /
   `workflow_dispatch` / `ci:full`) with a live-hash pruner that inspects
   `cargo metadata` and Cargo's `--message-format=json-render-diagnostics` output
   to retain only active non-workspace dependency artifacts and explicitly
   preserved excluded local crates while evicting workspace crates, test binaries,
   and stale hashes (cutting a 15-crate `target/` tree from `4,424.3 MiB` to
   `859.7 MiB` uncompressed).
2. **Shard-before-lock cache keys:** Place the shard or lane name **before** the
   lockfile hash in both `key` and `restore-keys` — for example
   `cargo-<os>-<arch>-<shard>-${{ hashFiles('Cargo.lock') }}` with prefix fallback
   `cargo-<os>-<arch>-<shard>-`. Putting the lockfile hash first lets an unrelated
   shard win prefix fallback on lockfile updates and causes 55–113 crate
   cross-shard invalidations.

### Idempotent Generated-Code Sync & Workspace Boundary Checks

- **Dual-hash idempotent codegen sync (`scripts/sync_generated.py`):** Zero-dependency
  Python 3.11+ helper wired into `just generate-client` (and reusable in child
  repos for OpenAPI, Protobuf, SQLx, GraphQL, or BAML code generation). It writes
  a canonical JSON stamp (`{"inputs": "<sha256>", "output": "<sha256>"}`, such as
  `target/.openapi-client.sha256`) hashing both `(tool --version, sorted inputs)`
  and the entire generated directory tree (rejecting symlinks and paths outside
  the repository root). Verified matches skip regeneration in `~5 ms` without
  modifying file mtimes (saving `22–28 s` of generated-crate recompilation on warm
  runs); any input change, tool-version bump, output tamper, or corrupt stamp
  performs a clean wipe and rebuild without advancing the stamp on failure. Pass
  `--check` for CI freshness gates, `--force` for explicit rebuilds, or a
  step-scoped `--sync-env-var` (`=1`) to avoid repeating work within one step.
- **Fast standalone boundary checks (`just check-boundaries`):** Runs
  `cargo tree -e normal,build` (covering both normal **and** `[build-dependencies]`
  edges so build-script dependencies cannot silently leak across crate boundaries)
  on `rs-launch-blueprint` (`--no-default-features`) and
  `rs-launch-blueprint-core`, plus `cargo check -p rs-launch-blueprint --no-default-features`
  and `cargo test -p rs-launch-blueprint --no-default-features --doc` to verify
  minimal-feature compilation and doctests in sub-second local runs.

### CI Benchmarking, Telemetry & Local Tool Drift

- **Local-vs-CI version drift (`just doctor`):** Run `just doctor` to compare
  locally installed versions of pinned CI tools (`actionlint`, `ast-grep`, `ryl`,
  `editorconfig-checker`, `lefthook`, `zizmor`, `dprint`, `typos`, `lychee`,
  `cargo-nextest`, `cargo-deny`) against the versions pinned in CI workflows and
  `.github/actions/setup-ci-tools/action.yml`, surfacing drift before pushing.
  It also reports build output size and leftover worktrees.
- **Local CI run (`just ci-local`):** Runs the CI steps with the same
  `CARGO_INCREMENTAL=0` and `CARGO_PROFILE_DEV_DEBUG=0`, in `target/ci-local`.
- **Completion-record telemetry template:** Record before/after measurements on
  CI optimization PRs using a compact table so wall-clock regressions and
  per-minute billing cliffs remain visible:

```markdown
| Metric / Job                 | Before | After | Delta | Notes                                       |
| ---------------------------- | -----: | ----: | ----: | ------------------------------------------- |
| Wall clock (warm)            |    0 s |   0 s |   0 s | Critical-path job                           |
| Billable minutes (warm)      |  0 min | 0 min | 0 min | Per-minute billing cliffs                   |
| `hygiene`                    |    0 s |   0 s |   0 s | Setup + parallel checks                     |
| `check` (Linux / macOS)      |    0 s |   0 s |   0 s | `mold` on Linux, `debug=0`                  |
| `install-smoke` / `coverage` |    0 s |   0 s |   0 s | `debug=0`; `RUSTC_WRAPPER=""` on `coverage` |
| Cargo cache size (total)     |  0 MiB | 0 MiB | 0 MiB | Compressed / uncompressed                   |
| `sccache` hit rate           |     0% |    0% |    0% | Warm PR push telemetry                      |
```

## Security & Companion Workflows

- **`press-verify.yml` (`R15`):** standalone required check verifying Template
  Press drift invariants (with fast-path skip for removed-only and verified
  `release-please` PRs). Template CI, `just press-verify` in the template and project creation use the newest
  stable Press release below version 8. The generated project uses its hash-pinned
  `press/requirements.txt` in CI. PyPI has no `template-press` wheel for Windows ARM64.
  On Windows ARM64, install a source build before running `just press-verify`.
  Use `cargo install --locked template-press-cli --version '<8'` for the template
  and `--version 7.1.0` for a project with that fixed version.
- **`dep-audit.yml` (`R13`):** weekly Monday (`05:00 UTC`) `cargo-audit`,
  `cargo-deny`, and OSV-Scanner audit (`weekly-audit`).
- **`dependency-review.yml` (`F046`):** blocks PRs introducing vulnerable Cargo
  dependencies on public repositories.
- **`codeql.yml` (`R16`):** Rust CodeQL (`build-mode: none`, `security-extended`
  via `.github/codeql/codeql-config.yml`, which skips tests, benches, fuzz
  targets, and the archived `research/` evidence), gated on `ubuntu-slim` preflight so
  private repos spend zero PR minutes and repos with default setup skip cleanly.
- **`secret-scan.yml` (`R17`):** full-history cosign-verified TruffleHog OSS CLI
  (`--only-verified --fail --fail-on-scan-errors`).
- **`manual-pr-security-scan.yml` (`F047`):** environment-gated
  (`security-review`) manual workflow-dispatch security scan.
- **`docs.yml` (`R81`) & `canary.yml` (`R34`, `R82`):** `docs.yml` deploys the
  mdBook site to GitHub Pages on `push` to `main` / manual dispatch (PR
  `mdbook build` runs in `ci.yml:hygiene`); `canary.yml` runs the weekly
  freshness canary and scheduled external URL check.

## Optional AI Review & Audit-Triage Workflows (`R18`, `R86`, `1b-A`)

Every AI workflow uses a positive `credential-preflight` job so repositories and
forks without API secrets stay green and never fail:

- **Claude (`claude-code-review.yml`, `claude.yml`):** automated PR review and
  `@claude` follow-ups when `ANTHROPIC_API_KEY`, `CLAUDE_CODE_OAUTH_TOKEN`, or
  OIDC federation variables are set.
- **Codex (`codex-code-review.yml`, `codex.yml`):** three-job split (`preflight`
  -> `:read-only` `drop-sudo` model job -> credential-free poster job) gated on
  `OPENAI_API_KEY`.
- **Muse Audit Triage (`audit-triage.yml`):** Organization-gated triage of
  `weekly-audit` failures gated on `META_MUSE_CI_API_KEY`.

Delete any unused AI workflow file to opt out permanently. For the full release
pipeline (`release-please.yml`, `publish.yml`, `release.yml`,
`publish-container.yml`), see [Release Process](../RELEASE.md).

### Template Press version selection

**OVERRIDE (OV-23)** applies to R15 when creating a project and testing the template.

**Argument:** A fixed generator forces a change to each template after every
release. Template CI now tests the newest stable version below 8, which new projects use.
Each generation run installs Press once so preview and apply agree.

The limit below 8 exists because `template-press` 8.0.0 is a breaking release
that this template does not support yet. The template's 8.0.0 update removes it.
The `uvx` commands pass `--isolated`, which ignores an installed `template-press`
tool, and `--refresh-package`, which rechecks PyPI instead of trusting uv's cache.

**Options:** Pinning the generator would keep testing an older version.
Using the newest release in generated projects would change their checks
without a project change. They keep the hash-pinned requirements instead.
