# P16 — CI limits and update coverage

**References**
- **Trunk:** [PROJECTS.md](../PROJECTS.md)
- **Depends on:** P10
- **Prior art:** [R11 CI job structure](../research/topics/11-ci-workflow-job-structure/DECISION.md), [R19 Dependabot config](../research/topics/19-dependabot-config-shape/DECISION.md)

**Status:** `[~]` in progress. Each part has its own pull request.

**Goal/Requirement**: Stop stuck CI jobs early, and keep the container images and Rust toolchain up to date.
- Every workflow job has a time limit well above its usual duration.
- Dependabot proposes updates for the `Dockerfile` images and `rust-toolchain.toml`.
- The `Dockerfile` and `rust-toolchain.toml` use the same Rust version.

**Out of Scope**
- `difftree-pr-comment.yml`, which must stay identical to its upstream copy
- The dev container image: Dependabot updates only dev container features, and this one has none

### Tests & Tasks
- [x] [P16-TS01] Test that every workflow job has a time limit (`tests/workflows_contract.rs`)
- [x] [P16-T01] Set the missing limits, based on recent run times
- [x] [P16-TS02] Test that a different Rust version in the `Dockerfile` is reported (`scripts/test_tool_drift.py`)
- [x] [P16-T02] Add the `docker` and `rust-toolchain` updates, and align the `Dockerfile`
- [x] Regression Test Status

### Automated Verification
- `just check` and `just check-workflows` pass

### Manual Verification
- The first Dependabot pull request for the images updates the `RUST_IMAGE` value in the `Dockerfile`
