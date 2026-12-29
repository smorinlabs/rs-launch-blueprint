# ADR 0005 — Default-ON Pre-Push Gate and Diff-Scoped TIA (`OVERRIDE (OV-21)`)

- **Status:** Accepted
- **Date:** 2026-12-28
- **Related:** [Design Decisions](../about/design-decisions.md) (`R32`, `R37`),
  [Testing and Coverage](../tasks/testing-and-coverage.md)

## Context

`R32` (`F173`, `M6`, `P10` in `research/topics/32-test-harness-and-execution/DECISION.md`)
recorded the `lefthook` `pre-push` test hook as opt-in and default-skip
(`RS_PROJECTS_PREPUSH_TESTS:-0`), invoking the full `just test` suite when opted in.
During P03–P12 implementation, `just test` grew into a 7-pass feature/target test matrix
(~37 s locally), while day-to-day agent and developer iteration lacked a fast diff-scoped inner
loop (`just test-changed`) and pushes ran zero local regression tests by default.

## Decision

Record **`OVERRIDE (OV-21)`**, which supersedes only the opt-in / default-skip clause of
`R32` (`F173`, `M6`, `P10`) and its `R37` `lefthook` hook default in favor of a two-loop local
testing contract:

1. **Inner loop (`just test-changed [base]`):** zero-dependency `scripts/test_changed.py` using
   `cargo metadata --no-deps` and `cargo-nextest` (`[profile.tdd]`) to run affected workspace
   crates (including non-default `crates/web`) and `ci-contracts` for repo-contract edits,
   exiting `0` on non-contract docs-only diffs (`--no-tests=pass`).
2. **Outer loop (`lefthook` `pre-push`):** flip `RS_PROJECTS_PREPUSH_TESTS` from default-skip
   (`:-0`) to default-ON (`:-1`), running a fast single-pass regression gate (`just test-prepush`:
   `cargo nextest run --locked --workspace` + `cargo test --doc --locked --workspace`, excluding
   `live` tests) with:
   - non-doctest docs-only and delete-only fast-skip (`README.md` / crate README edits still run
     workspace doctests),
   - `RS_PROJECTS_PREPUSH_TESTS=full` opt-in for the 7-pass `just test` matrix,
   - `RS_PROJECTS_PREPUSH_TESTS=0` (or `LEFTHOOK_EXCLUDE=test`) escape hatches that always keep
     the sequential `gitleaks` push scan active (`parallel: false`).

**Argument:** A single-pass workspace test + doctest gate with docs-only fast-skip catches
broken pushes before CI (~14–21 s locally vs ~37 s for the 7-pass matrix, and <0.2 s on
non-doctest docs-only pushes) while leaving the exhaustive 7-pass feature matrix to `just test`,
`just ci-local`, and CI. Retaining `RS_PROJECTS_PREPUSH_TESTS=0` and `LEFTHOOK_EXCLUDE=test`
preserves an explicit low-friction escape hatch without weakening secret scanning.

**Options:**

- **Default-ON single-pass `just test-prepush` with docs-only skip + escape hatch + inner-loop
  `just test-changed` (chosen):** catches regressions before push with bounded latency, skips
  non-doctest doc pushes, and keeps `gitleaks` mandatory.
- **Keep `R32` (`F173`, `M6`, `P10`) opt-in / default-skip unchanged:** zero push latency, but
  leaves pushes completely untested locally unless every contributor manually exports
  `RS_PROJECTS_PREPUSH_TESTS=1`.
- **Default-ON 7-pass `just test` matrix on every push:** duplicates full CI feature-matrix
  coverage locally (~2.7x slower than single-pass), increasing pressure to bypass hooks with
  `--no-verify`.
- **External TIA tool (`cargo-rail`, `cargo-affected`, `dokono-test`) in the inner loop:** adds
  extra toolchain/cache/coverage-build overhead and misses non-Rust repo-contract tests
  (`ci-contracts`), whereas zero-dep `scripts/test_changed.py` handles workspace reverse-deps,
  `crates/web`, and repo-contract routing with zero extra binaries.

## Consequences

- **Positive:** Code pushes verify unit, integration, and doc tests across all workspace crates
  before CI; inner-loop edits run only affected targets in `[profile.tdd]`; non-doctest doc
  pushes and branch deletions fast-skip in under 0.2 s.
- **Trade-offs / Risks:** Code pushes incur a single-pass test run (~14–21 s warm) unless opted
  out via `RS_PROJECTS_PREPUSH_TESTS=0` or `LEFTHOOK_EXCLUDE=test`. Feature-matrix edge cases
  (`--no-default-features`, `--features otel,metrics`) remain covered by `just test`,
  `just ci-local`, and CI (`RS_PROJECTS_PREPUSH_TESTS=full` when desired locally).
- **Reversal:** Restore `${RS_PROJECTS_PREPUSH_TESTS:-0}` in `lefthook.yml`, remove the
  `test-prepush` / `test-changed` recipes and `scripts/test_changed.py`, and revert the
  `tests/repo_hygiene.rs` pre-push assertions.
