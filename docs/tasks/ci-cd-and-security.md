# CI/CD and Security Workflows

Every workflow in `.github/workflows/` follows uniform hardening rules (`R08`,
`R09`, `R20`): top-level `permissions: {}` with minimal per-job re-grants,
`persist-credentials: false` on every `actions/checkout`, literal GitHub-hosted
runner labels (`ubuntu-latest` / `macos-latest` / `ubuntu-slim`), and 40-hex
SHA pinning with version comments (`# vX.Y.Z`) on all third-party actions.

Validate all workflows locally before pushing:

```bash
just check-workflows    # actionlint + zizmor + R08 permissions + R20 pin comments
```

## Main Pull-Request Pipeline (`ci.yml`, `R11`, `R12`)

`ci.yml` never uses trigger-level `paths:` filters (which leave required checks
stuck in `Pending`). Instead, a fast, fail-closed `plan` job on `ubuntu-slim`
computes literal `true`/`false` surface outputs (`code`, `core`, `root`, `cli`,
`web`, `contracts`, `docker`, `packaging`, `openapi`, `workflows`, `docs`,
`release`, `ci_full`) plus a dynamic `check_matrix` so unrelated jobs skip
cleanly and report success:

| Tier   | Job             | Runner / Trigger Condition                                                       | Purpose                                                                                                                                                                                                                 |
| ------ | --------------- | -------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Tier 0 | `plan`          | `ubuntu-slim` (Always)                                                           | Fail-closed surface detector (`--no-renames`), verified `release-please` fast path, strictly docs-only `push`/`merge_group` fast path, and `ci:full` / `CI_PR_MODE` / `CI_PR_OS_MATRIX`.                                |
| Tier 1 | `hygiene`       | `ubuntu-latest` (Always, no `needs:`)                                            | `rustfmt`, `ast-grep`, `zizmor`, `actionlint` + R09/R12 guards, parallel `dprint`/`editorconfig`/`ryl`/`typos`/ShellCheck/R08/R20/`mdbook`/R14 large-files, `committed` (`R38`), `oasdiff` (`R71`), `lychee --offline`. |
| Tier 2 | `check`         | `check_matrix` (`code \|\| contracts \|\| docker`)                               | Surface-scoped `cargo-deny`, `cargo-machete`, `cargo-hack` (`core`/`root`), Clippy (`CARGO_BUILD_WARNINGS=deny`), nextest (`ci-code` + 1x `ci-contracts`), doctests, `rslbp-serve`, strict `rustdoc`.                   |
| Tier 2 | `msrv-floor`    | `ubuntu-latest` (`core \|\| root \|\| cli \|\| web`)                             | Verifies `Cargo.toml` declared `rust-version` (`1.98`) compiles across affected targets/features.                                                                                                                       |
| Tier 2 | `semver-checks` | `ubuntu-latest` (`core \|\| root`)                                               | `cargo-semver-checks` across default, minimal, and `--all-features` on changed published library crates (`R04`).                                                                                                        |
| Tier 2 | `install-smoke` | `ubuntu-latest` (`core \|\| root \|\| cli \|\| web \|\| packaging \|\| release`) | Surface-gated `just lib-check`, CLI/web `just install-check`, and checksum-verified `cargo-dist 0.33.0` `dist plan` (`R50`, `R68`).                                                                                     |
| Tier 2 | `coverage`      | `ubuntu-latest` (`core \|\| root \|\| cli \|\| web`)                             | `just coverage` (or `just coverage non-web` when `web` is unchanged) + artifact upload (`R35`).                                                                                                                         |
| Tier 2 | `docker-web`    | `ubuntu-latest` (`core \|\| root \|\| web \|\| docker`)                          | Non-root distroless BuildKit image build + `/healthz` + `SIGTERM` `143` smoke tests (`R51`).                                                                                                                            |
| Gate   | `ci-ok`         | `ubuntu-slim` (Always, `needs:` every job above)                                 | Single required branch-protection check folding all jobs via positive `jq` allow-list (`R12`) and rendering a Pattern C Markdown summary.                                                                               |

### Selective CI Controls & Escape Hatches

- **Force full suite on any PR:** add the `ci:full` label (and push a commit, as
  GitHub re-runs replay the original event payload) or set repository variable
  `CI_PR_MODE=full`.
- **Cross-OS PR matrix:** code PRs run on `[ubuntu-latest, macos-latest]` by
  default. Cost-constrained private child repositories may set repository
  variable `CI_PR_OS_MATRIX=linux-only` to run PRs on `ubuntu-latest` while
  keeping full cross-OS coverage on `merge_group`, `push` to `main`, `ci:full`,
  and `CI_PR_MODE=full`.

### Scaling Selective Testing in Larger Child Workspaces

This 4-crate blueprint uses path-based Cargo DAG gating with cache-aligned
feature unification (`main` warms `Swatinem/rust-cache` via `save-if`). As a
stamped child repository grows beyond ~10 crates, consider stepping up along
this ladder:

| Workspace Size        | Recommended Tooling                                                            | Why                                                                                                                     |
| --------------------- | ------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------- |
| 4–15 crates           | Built-in `ci.yml` `plan` + `nextest` profiles + `Swatinem/rust-cache`          | Zero extra manifests; deterministic cache reuse.                                                                        |
| 15–40 crates          | Add `cargo-hakari` (workspace-hack crate) + `cargo-affected` / `cargo-nextest` | Eliminates feature-unification rebuilds across many leaf crates and computes reverse-DAG crate selection automatically. |
| 40+ crates / polyglot | `moon` or `Bazel` (with remote build cache)                                    | Content-addressed per-target caching and fine-grained affected graphs across languages.                                 |

## Security & Companion Workflows

- **`press-verify.yml` (`R15`):** standalone required check verifying Template
  Press drift invariants (with fast-path skip for removed-only and verified
  `release-please` PRs).
- **`dep-audit.yml` (`R13`):** weekly Monday (`05:00 UTC`) `cargo-audit`,
  `cargo-deny`, and OSV-Scanner audit (`weekly-audit`).
- **`dependency-review.yml` (`F046`):** blocks PRs introducing vulnerable Cargo
  dependencies on public repositories.
- **`codeql.yml` (`R16`):** Rust CodeQL (`build-mode: none`, `security-extended`
  via `.github/codeql/codeql-config.yml`), gated on `ubuntu-slim` preflight so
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
