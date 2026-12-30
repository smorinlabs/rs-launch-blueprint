# ADR 0006 — Runner Labels from Repository Variables (`OVERRIDE (OV-22)`)

- **Status:** Accepted
- **Date:** 2026-12-29
- **Related:** [CI/CD and Security](../tasks/ci-cd-and-security.md)

## Context

`R09` allowed only fixed GitHub-hosted runner labels and banned `vars.RUNNER_*`. That is a rule of
this project family, not of GitHub, which accepts repository variables in `runs-on`. `R09` judged
that the indirection bought nothing, because every repository would run on GitHub anyway. The owner
now pays for another runner provider in some private repositories. Under fixed labels, moving one
repository meant editing about ten workflows, their tests, and the docs, and moving back meant the
same again. Projects generated from this template would inherit that cost.

## Decision

Record **`OVERRIDE (OV-22)`**, which reverses the `R09` ban on `vars.RUNNER_*`. No job changes
machine: this repository sets none of the variables, so every job keeps its GitHub-hosted runner.

Workflows name a variable and a GitHub-hosted default. The provider is a repository setting:

| Variable                  | Used by                                     | Default when unset |
| ------------------------- | ------------------------------------------- | ------------------ |
| `RUNNER_UBUNTU`           | ordinary Linux jobs                         | `ubuntu-latest`    |
| `RUNNER_MACOS`            | `check` and `canary` on macOS               | `macos-latest`     |
| `RUNNER_PROTECTED_UBUNTU` | Linux jobs that can receive keys or publish | `ubuntu-latest`    |
| `RUNNER_PROTECTED_MACOS`  | release builds on macOS                     | `macos-latest`     |

Small jobs default to `ubuntu-slim` instead.

- **This public template sets no variables.** Anyone can open a pull request here from a fork, and
  that code must run only on GitHub-hosted runners.
- **`RUNNER_PROTECTED_*` stays unset in every repository.** Those jobs can receive release or AI
  keys, or they publish crates, images, or the docs site.
- **Set variables on one repository, never on the organization.** An organization value would move
  every repository at once, including public templates.

`scripts/check_runner_labels.py` accepts only the exact expressions in use, and rejects an ordinary
runner variable in any workflow that uses a configured secret. `tests/workflows_contract.rs` pins
the jobs that publish without a configured secret. `actionlint` rejects a variable name missing from
`config-variables` in `.github/actionlint.yaml`. `difftree-pr-comment.yml` keeps its fixed label,
because it is an unmodified copy of a shared file whose header asks for that.

**Argument:** A provider change becomes a setting that takes effect on the next run and is undone
the same way. It also stops `luxor runners migrate` from moving key-holding jobs, because that
command rewrites fixed labels and leaves expressions alone.

**Options:** variables with GitHub defaults and separate protected variables (chosen), or the
alternatives below.

## Alternatives Considered

- **Fixed labels (`R09` as first decided):** a mistyped label fails the linter, but every provider
  change edits workflows in every repository.
- **Fixed `ubuntu-latest` for key-holding jobs only:** no setting can move them, but the migrate
  command can.

## Consequences

- **Positive:** Generated repositories run on GitHub by default, and can change provider without
  editing a workflow.
- **Trade-offs / Risks:** A mistyped value is not caught by the linter: the job waits for a runner
  that does not exist. After changing a value, check which runner the next run used. Someone could
  also set a `RUNNER_PROTECTED_*` variable to a third party; nothing in CI prevents that. To return
  to GitHub, delete the variables. To restore fixed labels, revert this change.
