# Testing and Coverage

`rs-launch-blueprint` pairs `cargo-nextest` for fast isolated test execution
with property-based tests, golden snapshots, hand-written fakes, built-binary
CLI verification, OpenAPI contract fuzzing, and LLVM source-based coverage
gates (`R32`–`R35`, `R48`, `R83`).

## Test Suites & Commands

```bash
just test-changed         # Fast inner loop: diff-scoped nextest (`[profile.tdd]`, docs-only exit 0)
just test-prepush         # Outer loop: single-pass `--workspace` tests + doctests (`live` excluded)
just test                 # Full 7-pass matrix: minimal, default, all-features + 4 doctest passes
just test-stress          # Repeat workspace suite 3x via nextest --stress-count to surface flakes
just test-slow            # Ignored slow tests (`slow::` filter)
just test-live            # Ignored live tests (`live::`, e.g. Template Press acceptance)
just test-contract        # R83 OpenAPI 3.1 proptest contract fuzzing (`contract_fuzz`)
just test-all             # Full suite including slow, live, and doc tests
```

Filter a single test binary or module via `just test`, or invoke `cargo nextest` directly
for filter expressions containing parentheses (so the shell preserves quotes):

```bash
just test --test integration error_contract::
cargo nextest run --locked --workspace -E 'test(idempotency)'
```

## Test Tiers & Doubles (`R32`, `R33`, `R48`)

- **Unit & domain tests:** live alongside modules in `crates/core`, `crates/cli`,
  `crates/web`, and `src/`, using the shipped `InMemoryProjectsPort` and
  `RecordingPort<P>` spy rather than mocking HTTP clients.
- **Root library integration binary (`tests/integration/main.rs`):** consolidates
  `config_and_secrets_contract`, `error_contract`, `http_adapter_boundary` (`httpmock 0.8.3`),
  `library_api_contract`, `ports_contract`, and `properties` (`proptest 1.12.0`) into one
  Matklad multi-module binary with exact feature gates (`config`, `http`).
- **Built-binary CLI integration binary (`crates/cli/tests/cli/main.rs`):** invokes the
  compiled `CARGO_BIN_EXE_rslbp` binary via `assert_cmd` and `predicates` alongside
  `contracts`, `telemetry_contract`, and `insta` golden `help_snapshots`.
- **Web service integration tests (`crates/web/tests/`):** consolidates `web` router,
  `contract_mapper`, `telemetry_contract`, `web_properties`, and
  `web_serve_contract` into `crates/web/tests/web/main.rs`, keeping `openapi.rs`,
  `contract_fuzz.rs`, `otel_contract.rs`, and `metrics.rs` standalone for targeted
  `--test` runs and process-global OTel/Prometheus recorder isolation.
- **Property-based testing (`tests/integration/properties.rs`, `crates/web/tests/web/web_properties.rs`):**
  exercises invariants across generated inputs with `proptest 1.12.0`
  (`default-features = false`, `features = ["std", "bit-set", "handle-panics"]`;
  see [ADR 0002](../adr/0002-property-based-testing-scope-and-hegel-evaluation.md)).
- **Optional trait mocking (`--features mock`):** enables `mockall 0.15.0`
  automock support on `ProjectsPort` without adding `mockall` to default builds.
- **Repository contract & hygiene meta-tests (`tests/contracts/main.rs`):** consolidates
  `workspace_edges`, `justfile_contract`, `repo_hygiene`, `workflows_contract`,
  `release_contract`, `community_contract`, `press_source`, and `docs_contract` into
  one `contracts` binary; template-only `tests/bootstrap_acceptance.rs` and
  `tests/parity_audit.rs` stay standalone so Template Press strips them cleanly.
- **Timeouts & CI/TDD profiles:** `.config/nextest.toml` sets a 60-second
  per-test timeout and defines `tdd` (terse failure-only output for
  `just test-changed`), `ci` (JUnit XML output), `ci-code` (feature-sensitive
  library, CLI, and web tests), and `ci-contracts` (feature-invariant
  repo/workflow/docs/packaging contract suites run 1x on `ubuntu-latest`).

## Property-Based Testing Hygiene & Opt-In Stateful PBT

Property-based testing follows the scope and engine contract recorded in
[ADR 0002](../adr/0002-property-based-testing-scope-and-hegel-evaluation.md):

- **Minimal `proptest` features (no `fork`/`timeout`):** `[workspace.dependencies]`
  declares `proptest = { version = "1.12.0", default-features = false, features = ["std", "bit-set", "handle-panics"] }`.
  Disabling default features detaches `proptest` from `rusty-fork`, `wait-timeout`,
  `quick-error`, and `fnv` and eliminates `fork()` undefined-behavior risk alongside
  multi-threaded Tokio (`crates/web`), while `"std"` retains `regex-syntax` for
  regex strategies.
- **Automated Tier-1 enforcement (`PbtDependencyHygieneSpec`):**
  `scripts/test_ci_scripts.py` verifies on every CI run (in `<1 s`, before compilation)
  that PBT crates live strictly in `[dev-dependencies]`, disallowed PBT engines
  (`hegeltest`, `bolero`, `arbtest`, `quickcheck`, `proptest-derive`) stay absent
  from manifests and `Cargo.lock`, `proptest` keeps `default-features = false`, and
  `fork`/`timeout` settings (`fork: true`, non-zero `timeout`, `#[proptest(fork = true)]`,
  `PROPTEST_FORK`, `PROPTEST_TIMEOUT`) never appear in Rust sources, workflows,
  `Justfile`, or `.cargo/config.toml`.
- **Consolidated integration binaries & inline `#[cfg(test)]`:** Public-API
  properties live inside the consolidated `tests/integration/main.rs`
  (`properties.rs`) and `crates/web/tests/web/main.rs` (`web_properties.rs`)
  binaries so adding PBTs does not multiply integration-test link cost. As a
  stamped child workspace grows to 10+ crates, continue consolidating per-crate
  integration suites or placing internal PBTs in inline `#[cfg(test)]` modules.
- **Committed regression seeds (`proptest-regressions/*.txt`):** Commit generated
  `proptest-regressions/*.txt` files whenever `proptest` shrinks a failure (never
  gitignore them) so CI replays every historical counterexample deterministically
  before drawing fresh cases.
- **Opt-in `test-strategy` and `proptest-state-machine`:** Child repositories that
  want `rustfmt`-clean attribute PBTs (`#[test_strategy::proptest]`,
  `#[derive(Arbitrary)]`) or stateful reference-model checking
  (`ReferenceStateMachine` / `StateMachineTest` with `transitions()`,
  `preconditions()`, `check_invariants()`, and `teardown()`) can opt into stable
  `test-strategy` and `proptest-state-machine` in `[dev-dependencies]` without
  waiting for `hegeltest 1.0.0`. Always pass a non-zero transition range (such as
  `1..30`) to avoid upstream Issue `#671` on empty transition lists, and note that
  Cargo feature unification via `proptest-state-machine` re-enables `proptest`'s
  default crates in `Cargo.lock` (keep runtime `fork`/`timeout` disabled).

## Process-Environment Isolation & the `cargo-nextest --list` Trap

Under `R06` (`unsafe_code = "forbid"`), prefer dependency injection (`MapEnv`,
`WebSettings::from_vars`) so configuration and environment logic stays pure and
parallelizable.

When a child crate must test real process-environment mutation
(`std::env::set_var` / `std::env::remove_var`, both `unsafe` in Rust 2024 because
concurrent environment reads race with mutation):

1. **Dedicated single-threaded `harness = false` integration binary:** Declare
   `[[test]] name = "env_scrub" harness = false` in that crate's `Cargo.toml` so
   `fn main()` executes single-threaded **before** constructing any Tokio runtime
   or spawning worker threads.
2. **Subprocess isolation unit tests (`Command::get_envs()`):** Pair real
   process-env tests with fast unit tests that build child `std::process::Command`
   instances and inspect `Command::get_envs()` to verify scrubbed or injected
   variables without mutating global state or spawning OS processes.

> [!WARNING]
> **The `cargo-nextest --list` trap:** During test discovery (`cargo nextest list`
> and `cargo nextest run`), `cargo-nextest` invokes every integration test binary —
> including `harness = false` targets — with `--list --format terse`. A plain
> `fn main()` that ignores `--list` will either crash discovery with **exit code 104**
> (on non-conforming stdout) or **silently execute its real side effects during
> discovery** and then report `0 tests`, omitting the target from execution and
> JUnit XML. Handle this explicitly by either:
>
> - Supporting `--list` (or using `libtest-mimic`) in the custom harness so
>   `nextest` discovers and schedules its cases cleanly, **or**
> - Excluding the target from `nextest` via `-E 'not binary(<target>)'` (and
>   documenting the filter in `.config/nextest.toml`) while running it explicitly
>   with `cargo test --test <target>`.

## Deterministic Async Sync, Stress Testing & Offline Doubles

- **Stress testing (`just test-stress`):** Run `just test-stress`
  (`cargo nextest run --workspace --all-features --stress-count 3`, or pass a
  custom count) to catch race conditions and scheduling flakes before merging
  concurrency changes. When wiring stress commands into CI or scripts, assert a
  non-zero pass count rather than exit code `0` alone so misconfigured filters
  cannot pass vacuously.
- **Deterministic `Notify` handshakes:** Replace `tokio::time::sleep(...)` waits in
  async tests with `Arc<tokio::sync::Notify>` barriers (signal readiness from a
  fake/adapter step and `await` the notification before triggering cancellation or
  asserting state transitions).
- **Low-vCPU `test-threads` tuning:** On 2-vCPU CI runners, default CPU-count
  parallelism can under-utilize I/O-heavy integration suites. Tuning `test-threads`
  in `.config/nextest.toml` (or `RUST_TEST_THREADS=6` under `cargo test`, which cut
  an I/O-heavy 15-crate suite from `88.1 s` to `49.1 s` on 2-vCPU ARM runners)
  reduces wall clock without upgrading runner tiers.
- **Offline `FakeEnvironment` doubles:** Keep tests for external CLIs, permissions,
  or container tooling fast and offline by isolating OS side effects behind a
  pure-stdlib `FakeEnvironment` test double (for example, modeling POSIX UIDs,
  file copies, and exit codes in-memory without Docker or network access).

## Linux Daemon & Subprocess Hardening Notes

Child repositories that spawn detached daemons or helper subprocesses on Linux
(see the fd-inheritance note in `crates/cli/src/clipboard.rs`) should account for
three Linux-specific pitfalls:

- **`FD_CLOEXEC` extra-fd sweep:** Detached children can inherit open pipes
  (`fd >= 3`) created without `O_CLOEXEC`, causing parent `Command::output()` calls
  or CI runner steps to hang waiting for EOF after the child exits. In low-level
  crates that allow controlled `unsafe`, sweep descriptors `>= 3` in `pre_exec`
  via `close_range` (falling back to `/proc/self/fd` or `RLIMIT_NOFILE`) or set
  `FD_CLOEXEC`. Under `R06` (`unsafe_code = "forbid"`), `pre_exec` is unavailable:
  rely on Rust stdlib's default `O_CLOEXEC` behavior and avoid C libraries that
  open non-`CLOEXEC` descriptors concurrently with subprocess spawns.
- **Explicit `file.unlock()` in RAII `Drop` guards:** On Unix, advisory `flock`
  locks remain held if a child process inherits the descriptor (or duplicates it
  via `try_clone()`), even after the owning handle is dropped. Call `file.unlock()`
  explicitly inside `Drop` before closing the file, and pair it with a
  `try_clone()` inherited-fd test proving the lock releases while a cloned fd
  remains open.
- **Bounded `ETXTBSY` retry:** On Linux, executing a freshly written script or
  binary immediately after closing its write handle can race with concurrent
  threads' `fork()`/`exec()` calls and fail transiently with `ETXTBSY`
  (`os error 26`). Wrap spawns of freshly generated executables in a short bounded
  backoff retry on `ETXTBSY`.
- **`R06` trade-off:** Keep `unsafe_code = "forbid"` at the workspace root for pure
  Rust crates. If a child crate genuinely requires POSIX `pre_exec` or `libc`
  calls, isolate them in one dedicated low-level crate overriding
  `unsafe_code = "deny"` (keeping `#![forbid(unsafe_code)]` on all other crates);
  the workspace already pre-arms `undocumented_unsafe_blocks`,
  `multiple_unsafe_ops_per_block`, and `unnecessary_safety_comment = "deny"`.

## Coverage (`cargo-llvm-cov`, `R35`)

Coverage thresholds live in exactly one place — `coverage_fail_under` in
`Justfile` (`95%` lines, `95%` functions, `90%` regions):

```bash
just coverage          # Full workspace coverage (--workspace --all-features)
just coverage non-web  # Non-web crates (core, root, cli) without compiling crates/web
```

`just coverage` cleans stale profraw files, runs one instrumented nextest pass
under `NEXTEST_PROFILE=ci-code`, generates HTML (`target/llvm-cov/html/index.html`)
and LCOV (`target/llvm-cov/lcov.info`) reports, and enforces the floors last so
reports are always written even when a threshold fails. In CI, PRs that do not
touch `crates/web` or `openapi/` run `just coverage non-web`, while web PRs,
`merge_group`, and `main` run full `just coverage`.

## Mutation Testing (`cargo-mutants`)

Coverage shows that a line ran. Mutation testing shows whether a test would notice
that line breaking: it makes small deliberate bugs in `crates/core`, one at a time,
and runs the tests on each.

```bash
just install-tool cargo-mutants@27.1.0             # Once: this tool is optional
just mutants                                       # All of crates/core, about 20 minutes
just mutants --file crates/core/src/secrets.rs     # One file
```

Run it by hand after larger changes to `crates/core`. It is not part of `just check` or
CI, and missed bugs do not make it fail. Read `target/mutants.out/missed.txt`
afterwards. Add a test where a missed bug would matter, and skip those that do not
change behavior.

## Weekly Freshness Canary (`R34`)

`.github/workflows/canary.yml` runs every Tuesday (`05:17 UTC`) and on manual
`workflow_dispatch` with no cache and no PR trigger across three legs:

1. `latest-deps-linux` (`ubuntu-latest`, `stable` after `cargo update`)
2. `latest-deps-macos` (`macos-latest`, `stable` after `cargo update`)
3. `next-toolchain-linux` (`ubuntu-latest`, `beta` against locked `Cargo.lock`)

Scheduled failures open or update a single issue labeled `canary`.
