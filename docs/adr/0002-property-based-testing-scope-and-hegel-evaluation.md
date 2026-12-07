# ADR 0002 — Property-Based Testing Scope and Hegel Evaluation

- **Status:** Accepted
- **Date:** 2026-12-06
- **Related:** [Research Note 0001](../research/0001-property-based-testing-hegel-evaluation.md),
  [Design Decisions](../about/design-decisions.md) (`R33`, `R83`),
  [Testing and Coverage](../tasks/testing-and-coverage.md)

## Context

`rs-launch-blueprint` adopted `proptest 1.11.0` in `R33` for domain serialization and configuration
properties (`tests/properties.rs`) and extended it in `R83` to drive dynamic OpenAPI 3.1 contract
fuzzing (`crates/web/tests/common/mod.rs`, `crates/web/tests/contract_fuzz.rs`).

Two questions required an explicit architectural decision:

1. **Engine choice:** On 2026-12-01, the Hypothesis creators at Antithesis released **Hegel**
   (`libhegel 0.53.3` + 8 language frontends including Rust `hegeltest 0.54.3`), offering
   Hypothesis-style imperative generation (`tc.draw(...)`), native `#[tokio::test]` compatibility,
   `#[derive(DefaultGenerator)]`, and `#[hegel::state_machine]` testing. Should
   `rs-launch-blueprint` switch from `proptest` to `hegeltest` (or another Rust PBT crate)?
2. **Scope boundary:** Which seams in the workspace deserve generative property tests in the
   default fast test suite versus example-based unit/integration tests or slow-tier fuzzing?

Empirical registry, release, and operational evidence for this decision is recorded in
[Research Note 0001](../research/0001-property-based-testing-hegel-evaluation.md).

## Decision

1. **Keep `proptest` (`proptest = { version = "1.12.0", default-features = false, features = ["std", "bit-set", "handle-panics"] }` in `[workspace.dependencies]`) as the workspace PBT engine; defer `hegeltest` until `1.0.0`.**
   - Disabling `proptest` default features detaches `proptest` from the unneeded `rusty-fork`,
     `wait-timeout`, `quick-error`, and `fnv` transitive crates (dropping `rusty-fork` and
     `quick-error` from `Cargo.lock`, while leaving `wait-timeout` only where unrelated dev tools
     such as `assert_cmd` depend on it directly) and eliminates `fork()` undefined-behavior risk
     under multi-threaded Tokio (`crates/web`). Enabling `"std"` preserves `regex-syntax` so
     regex strategies continue working unchanged.
   - This boundary — strictly `[dev-dependencies]` placement, `default-features = false`, banned
     `fork`/`timeout` features and runtime flags (`PROPTEST_FORK`, `PROPTEST_TIMEOUT`), and
     absence of disallowed PBT crates (`hegeltest`, `bolero`, `arbtest`, `quickcheck`,
     `proptest-derive`) — is enforced automatically at Tier 1 by `PbtDependencyHygieneSpec` in
     `scripts/test_ci_scripts.py`.
   - `proptest` remains the single workspace PBT dependency (`[workspace.dependencies]`), keeping
     committed, git-reviewable `proptest-regressions/` replay, clean `opt-level = 0` execution
     under `cargo llvm-cov` (`R35`), and direct compatibility with the `R83` `BoxedStrategy`
     OpenAPI 3.1 contract mapper.
   - `hegeltest` is designated the **ranked runner-up** and will be re-evaluated only when all
     re-evaluation triggers below are met.
   - Sibling blueprints continue using their mature native PBT engines (`hypothesis 6.170.29` +
     `schemathesis 4.35.0` in `smorinlabs/py-launch-blueprint`; `fast-check 4.11.0` in
     `smorinlabs/ts-launch-blueprint`).

2. **Define an explicit PBT ROI scope across the workspace.**
   - **High-ROI seams (always candidates for default fast `proptest` suites):**
     - **Codec & serialization round-trips:** wire JSON models (`Project`, `ErrorEnvelope`), opaque
       base64 pagination cursors (`encode_cursor` / `decode_cursor`), `Display`/`FromStr` parsers
       (`OutputFormat`, `ColorPreference`, `LogLevel`, `FileLogFormat`, `RateLimitPolicy`), and
       comment-preserving TOML configuration writes.
     - **Never-panic untrusted-input parsers:** cursor decoding, `Pagination` query extraction, and
       rate-limit policy parsing over arbitrary UTF-8 strings and structured malformed inputs.
     - **Security & isolation invariants:** secret redaction across `Debug`/`Display` and
       `TokenResolutionInputs`, strict 3-tier credential precedence (explicit token file/stdin >
       `RSLBP_TOKEN` > stored credential) with fail-closed error paths, and absolute vs.
       relative/empty XDG path resolution.
     - **Deterministic stateful models & algorithms:** cursor pagination walks over arbitrary
       scrambled datasets, compare-and-set `InMemoryIdempotencyStore` reference-model verification
       with injected `FakeClock` (claim-token ownership, in-flight conflict, payload mismatch, TTL
       expiry, LRU `Done`-only eviction under `max_entries`), and GCRA `InMemoryRateLimitStore`
       burst/recovery/capacity bounds.
     - **Schema-driven contract fuzzing (slow tier, `R83`):** dynamic OpenAPI 3.1 request
       generation (`just test-contract`).
   - **Low-ROI anti-patterns (keep in example-based or snapshot tests instead):**
     - Verifying static constants, error catalog tables, or exact CLI help/prose wording (better
       covered by `insta` snapshots and contract tests).
     - Mirroring production `if`/`match` logic verbatim in a property assertion without an
       independent oracle or algebraic invariant.
     - Spawning OS subprocesses, opening network sockets, or sleeping on wall-clock timers inside
       a 256-case generator loop (always inject `FakeClock`, `InMemoryCredentialStore`, or pure
       request extractors so default PBT suites finish in sub-second time).

3. **Expand default-suite property coverage immediately using existing `proptest`.**
   - **`tests/properties.rs`:** add unconditional secret redaction and 3-tier resolution precedence
     properties (running even under `--no-default-features`), `FileCredentialStore` round-trip
     properties, and `Paths` / `XDG_CONFIG_DIRS` isolation properties under `#[cfg(feature = "config")]`.
   - **`crates/web/tests/web_properties.rs`:** add a default-tier integration test binary covering
     opaque base64 cursor pagination (`pagination.rs`), stateful compare-and-set idempotency store
     model checking (`idempotency_store.rs`), and `RateLimitPolicy` `Display`/`FromStr` round-trip,
     never-panic parsing, `retry_after_seconds` ceiling arithmetic, and GCRA store invariants
     (`rate_limit.rs`).

## Alternatives Considered

- **Adopt `hegeltest` (`0.54.3`, `libhegel 0.53.3`) immediately:**
  - _Pros:_ Ergonomic imperative `tc.draw(...)` generation, `#[tokio::test]` integration,
    `#[derive(DefaultGenerator)]`, built-in `#[hegel::state_machine]`, integrated shrinking, and
    cross-language conceptual alignment with Hypothesis.
  - _Cons:_ Explicitly pre-1.0 Beta with `0.N.0` breaking minor releases (upstream
    [compatibility guidance](https://hegel.dev/compatibility) advises waiting for `1.0.0` when API
    stability matters); small Rust adoption (**117** reverse dependencies vs. `proptest`'s
    **14,694**); experimental Windows support; compute-heavy unoptimized engine overhead at
    `opt-level = 0` that forces `[profile.dev] opt-level = 1` workarounds incompatible with clean
    `cargo llvm-cov` runs; and a rewrite of the `R83` `BoxedStrategy` OpenAPI mapper.
  - _Decision:_ Deferred as the ranked runner-up pending the re-evaluation triggers below.
- **Adopt `quickcheck` (`1.1.0`, 1,606 reverse deps):**
  - _Pros:_ Mature and lightweight.
  - _Cons:_ Type-driven `Arbitrary`-only API makes constrained domain strategies cumbersome and
    produces weaker shrunk counterexamples; already rejected in `R33`.
- **Adopt `bolero` (`0.13.7`, 178 reverse deps):**
  - _Pros:_ Unified harness across PBT, `libFuzzer`, AFL, and Kani.
  - _Cons:_ Adds fuzzing-harness complexity that is unnecessary for default template tests; remains
    a strong opt-in recommendation for downstream forks implementing security-critical binary or
    protocol parsers.
- **Adopt `arbtest` (`0.3.2`, 63 reverse deps):**
  - _Pros:_ Minimal dependency footprint over `arbitrary`.
  - _Cons:_ Weak shrinking and no structured regression replay workflow.

## Consequences

- **Positive:**
  - Zero new workspace dependencies; disabling `proptest` default features
    (`default-features = false`, `features = ["std", "bit-set", "handle-panics"]`) detaches
    `proptest` from `rusty-fork`, `wait-timeout`, `quick-error`, and `fnv`, removes `fork()`
    undefined-behavior risk alongside multi-threaded Tokio, and preserves `deny.toml` compliance
    and MSRV `1.98` — enforced automatically at Tier 1 by `PbtDependencyHygieneSpec` in
    `scripts/test_ci_scripts.py`.
  - High-risk stateful and boundary modules (`secrets.rs`, `paths.rs`, `discovery.rs`,
    `pagination.rs`, `idempotency_store.rs`, `rate_limit.rs`) gain fast, deterministic generative
    verification in `just check` and `cargo test --workspace`.
  - Secret redaction and 3-tier resolution properties compile and run even under
    `--no-default-features`.
  - Contributors and stamped forks have clear, documented criteria for when to write property tests
    versus example tests.
- **Trade-offs / Risks:**
  - Complex stateful properties in the base template are written with explicit operation enums and
    reference models to avoid adding extra proc-macro dev-dependencies by default. Child
    repositories that want `rustfmt`-clean attribute PBTs or a stateful reference-model macro DSL
    do **not** need to wait for `hegeltest 1.0.0`: they can opt into mature, stable
    `test-strategy` (`#[test_strategy::proptest]`, `#[derive(Arbitrary)]`) and
    `proptest-state-machine` (`ReferenceStateMachine` / `StateMachineTest`). When using
    `proptest-state-machine`, pass a non-zero transition count range (for example `1..30`) to
    avoid upstream Issue `#671`, and note that Cargo feature unification through
    `proptest-state-machine` re-enables `proptest`'s default features in `Cargo.lock` (keep
    runtime `fork`/`timeout` disabled; `PbtDependencyHygieneSpec` accounts for this case).
  - `proptest` is pinned at `"1.12.0"` with `default-features = false` and stays current through
    Dependabot and the weekly canary.
- **Re-Evaluation Triggers (Revisit `hegeltest` when all hold):**
  1. Hegel releases stable **`1.0.0`** with a SemVer stability commitment.
  2. Windows support graduates from experimental.
  3. Dev-profile (`opt-level = 0`) execution time under `cargo llvm-cov` is verified acceptable
     without requiring `[profile.dev] opt-level = 1` overrides.
  4. A clean migration path exists for the `R83` dynamic OpenAPI 3.1 schema mapper in
     `crates/web/tests/common/mod.rs`.
  5. Support for `@precondition`-style filtering without high (`81–89%`) test-case rejection rates
     (verified in `0.54.3`; upstream Hegel Issue `#132`).
  6. Human-readable, git-reviewable regression seed files instead of opaque base64 blobs
     (verified in `0.54.3`; upstream Hegel Issue `#131`).
