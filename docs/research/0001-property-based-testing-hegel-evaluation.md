# Research Note 0001 — Property-Based Testing & Hegel Engine Evaluation

- **Date:** 2026-12-06
- **Status:** Complete (non-normative evaluation; binding decision recorded in
  [ADR 0002](../adr/0002-property-based-testing-scope-and-hegel-evaluation.md))
- **Related:** [ADR 0002](../adr/0002-property-based-testing-scope-and-hegel-evaluation.md),
  [Design Decisions](../about/design-decisions.md),
  [Testing and Coverage](../tasks/testing-and-coverage.md)

## Research Question

Should `rs-launch-blueprint` adopt [Hegel](https://hegel.dev) (`hegeltest`) — or another Rust
property-based testing (PBT) crate — in place of its current `proptest 1.11.0` dependency (`R33`,
`R83`), and which blueprint modules deliver the highest return on investment for generative
property tests?

## Context

`rs-launch-blueprint` currently uses `proptest 1.11.0` across two surfaces:

1. **Core serialization and configuration properties (`R33`):** `tests/properties.rs` verifies JSON
   wire round-trips (`Project`, `ErrorEnvelope`), enum `Display`/`FromStr` round-trips, and
   comment-preserving TOML writes.
2. **OpenAPI 3.1 contract fuzzing (`R83`):** `crates/web/tests/common/mod.rs` dynamically compiles
   parsed `oas3` schemas into `proptest::strategy::BoxedStrategy<serde_json::Value>` generators for
   `crates/web/tests/contract_mapper.rs` and the slow-tier `crates/web/tests/contract_fuzz.rs`
   harness (`just test-contract`).

In December 2026, the creators of Hypothesis at Antithesis released **Hegel**, a cross-language PBT
engine sharing a single Rust core (`libhegel`) across eight official language frontends. Because
`rs-launch-blueprint` is maintained alongside `smorinlabs/py-launch-blueprint` and
`smorinlabs/ts-launch-blueprint`, this note evaluates Hegel and the surrounding Rust PBT ecosystem
against empirical registry data collected on **2026-12-06**.

## Empirical Evidence (Verified 2026-12-06)

### Reproducible Registry & Release Probes

All version, MSRV, license, and reverse-dependency figures below were queried directly against
public package registries and GitHub releases on 2026-12-06:

```bash
# crates.io metadata (latest version, reverse deps, edition, rust-version, creation date)
for crate in hegeltest proptest quickcheck bolero arbtest; do
  curl -fsSL -H 'User-Agent: rs-launch-blueprint-eval' \
    "https://crates.io/api/v1/crates/${crate}" \
    | jq '{name: .crate.id, max_version: .crate.max_version, created_at: .crate.created_at, rev_deps: .crate.reverse_dependencies}'
done

# Hegel core and frontend releases
gh release list --repo hegeldev/hegel --limit 15

# Cross-blueprint sibling registries (PyPI and npm)
curl -fsSL https://pypi.org/pypi/hegeltest/json | jq '{name: .info.name, version: .info.version}'
curl -fsSL https://registry.npmjs.org/@hegeldev/hegel/latest | jq '{name, version}'
```

### Hegel Architecture & Release Snapshot

- **Project & License:** [Hegel](https://hegel.dev)
  ([`hegeldev/hegel`](https://github.com/hegeldev/hegel)), MIT license.
- **Core Engine:** Shared Rust core `libhegel` **`0.53.3`**, exposed over a C ABI (`hegeltest-c`
  crate).
- **Official Frontends (8, all released `2026-12-01`):** `python` (PyPI `hegeltest` **`0.5.4`**),
  `typescript` (npm `@hegeldev/hegel` **`0.6.3`**), `rust` (crates.io `hegeltest` **`0.54.3`**),
  `go`, `cpp`, `java`, `csharp`/`fsharp`, and `ocaml`.
- **Stability Policy:** Explicitly **Beta** (`0.N.0` breaking minor releases). The upstream
  [Hegel compatibility policy](https://hegel.dev/compatibility) advises waiting for `1.0.0` if API
  stability matters.

### Rust Frontend (`hegeltest` `0.54.3`) Technical Profile

- **Crate Identity:** Published on crates.io as [`hegeltest`](https://crates.io/crates/hegeltest)
  `0.54.3` (imported in Rust code as `hegel`); created `2026-03-16`; **117** reverse dependencies.
- **Toolchain Fit:** `edition = "2024"`, `rust-version = "1.86"` — compatible with this workspace's
  `edition = "2024"` and `rust-version = "1.98"` MSRV policy.
- **Key Capabilities:**
  - Imperative `tc.draw(...)` generator API (Hypothesis-style dependent generation without nested
    `prop_flat_map` combinators).
  - `#[hegel::test]` macro compatible with `#[tokio::test]` (Tokio ≥ 1.39).
  - `#[derive(DefaultGenerator)]` derive macro for custom domain types.
  - Built-in stateful testing via `#[hegel::state_machine]` with `#[rule]` and `#[invariant]`.
  - Integrated shrinking driven by the shared `libhegel` choice-sequence engine.
  - Opaque failure database paired with `#[hegel::reproduce_failure]` replay attributes.
  - Optional crate features for `serde_json`, `chrono`, `jiff`, `time`, and `rand`.
- **Observed Operational Caveats:**
  - **Pre-1.0 churn:** Breaking `0.N.0` minor releases conflict with a low-maintenance template
    blueprint stamped into downstream repositories.
  - **Platform maturity:** Windows support is currently marked experimental.
  - **Unoptimized dev-profile overhead & coverage conflict:** The shared `libhegel` engine is
    compute-heavy at `opt-level = 0`. Hegel's own workspace sets `[profile.dev] opt-level = 1`,
    which degrades source-based LLVM coverage instrumentation unless overridden back to
    `opt-level = 0` under `cargo llvm-cov` (`just coverage`, `R35`).
  - **R83 mapper coupling:** Our `R83` OpenAPI 3.1 contract mapper (`crates/web/tests/common/mod.rs`)
    recursively constructs `proptest::strategy::BoxedStrategy<serde_json::Value>` values from
    parsed `oas3` schemas. Migrating to imperative `tc.draw(...)` requires rewriting that dynamic
    schema compiler and its unit test suite (`crates/web/tests/contract_mapper.rs`).

### Rust PBT Ecosystem Comparison (2026-12-06)

| Crate                                               | Latest Version                                           | Reverse Deps | API Style                           | Shrinking Quality   | Fitness for `rs-launch-blueprint`                                                    |
| --------------------------------------------------- | -------------------------------------------------------- | ------------ | ----------------------------------- | ------------------- | ------------------------------------------------------------------------------------ |
| [`proptest`](https://crates.io/crates/proptest)     | `1.12.0` (`1.11.0` min in `Cargo.toml`, `1.12.0` locked) | **14,694**   | Combinator strategies (`Strategy`)  | Strong              | **Keep (chosen):** stable, dominant ecosystem, git-friendly regressions, R83 wired   |
| [`hegeltest`](https://crates.io/crates/hegeltest)   | `0.54.3`                                                 | 117          | Imperative (`tc.draw`) + state mach | Strong (integrated) | **Ranked runner-up:** compelling UX & stateful DSL, but pre-1.0 beta + dev perf cost |
| [`quickcheck`](https://crates.io/crates/quickcheck) | `1.1.0`                                                  | 1,606        | Type-driven `Arbitrary` trait       | Weak                | **Rejected (`R33`):** awkward constrained domains, weaker shrinking                  |
| [`bolero`](https://crates.io/crates/bolero)         | `0.13.7`                                                 | 178          | Unified PBT + libFuzzer/AFL/Kani    | Engine-dependent    | **Specialized:** strong for untrusted parsers in forks; heavy for default blueprint  |
| [`arbtest`](https://crates.io/crates/arbtest)       | `0.3.2`                                                  | 63           | Minimal `arbitrary` random loop     | Weak                | **Rejected:** lacks regression replay and rich shrinking                             |

### Cross-Blueprint Context

Consistent with the repository's native-idiom principle (preferring each ecosystem's mature default
over forced cross-language uniformity):

- **`smorinlabs/py-launch-blueprint`:** keeps `hypothesis` (`6.170.29`) + `schemathesis` (`4.35.0`).
- **`smorinlabs/ts-launch-blueprint`:** keeps `fast-check` (`4.11.0`).
- **`rs-launch-blueprint`:** keeps `proptest` (`"1.11.0"` in `Cargo.toml`, locked to `1.12.0`),
  tracking `hegeltest` as the top candidate for future re-evaluation at `1.0.0`.

## High-ROI Seams Identified for Immediate Expansion

Even without changing engines, audit of the workspace showed five high-value invariant seams that
were previously covered only by example-based tests:

1. **Secret redaction & 3-tier credential precedence (`crates/core/src/secrets.rs`):** `Token`
   `Debug`/`Display`, `ResolvedToken`, and `TokenResolutionInputs` must never leak raw secret bytes,
   and `resolve_token` must strictly enforce explicit token file/stdin > `RSLBP_TOKEN` > stored
   credential with fail-closed missing/empty file handling.
2. **XDG / platform path resolution (`crates/core/src/paths.rs`, `crates/core/src/config/discovery.rs`):**
   absolute overrides always namespace under `<override>/<app>`, while relative or empty
   `XDG_CONFIG_DIRS` entries never escape `/etc/xdg` defaults.
3. **Opaque base64 cursor pagination (`crates/web/src/pagination.rs`):** non-empty UTF-8 IDs
   round-trip through unpadded URL-safe base64 cursors; arbitrary/corrupted/truncated inputs never
   panic and reject cleanly; full cursor walks across arbitrary scrambled project sets (`0..60`) and
   limits (`1..=100`) reproduce the exact ascending dataset with zero duplicates or drops.
4. **Compare-and-set stateful idempotency store (`crates/web/src/idempotency_store.rs`):**
   arbitrary operation sequences (`begin`, `complete`, `abandon`, `FakeClock::advance`) must match a
   reference state machine for monotonic `ClaimToken` ownership, in-flight conflict, payload
   fingerprint mismatch, TTL/in-flight expiry, and LRU `Done`-only eviction under `max_entries`.
5. **Rate-limit policy parsing & GCRA bounds (`crates/web/src/rate_limit.rs`):** valid
   `<count>/<unit>` policies round-trip `Display`/`FromStr`, arbitrary strings never panic,
   `retry_after_seconds` is a positive tight ceiling, and `InMemoryRateLimitStore` enforces burst
   admission, recovery, and bounded fail-open capacity.

## Recommendation & Re-Evaluation Triggers

- **Recommendation:** Keep `proptest` (`1.11.0`) as the sole PBT dependency in
  `rs-launch-blueprint`, expand property coverage across the five seams above (in
  `tests/properties.rs` and `crates/web/tests/web_properties.rs`), and record the formal boundary
  in [ADR 0002](../adr/0002-property-based-testing-scope-and-hegel-evaluation.md).
- **Re-evaluation triggers for `hegeltest`:**
  1. Hegel ships stable **`1.0.0`** (ending breaking `0.N.0` minor releases).
  2. Windows support graduates from experimental.
  3. Dev-profile (`opt-level = 0`) runtime cost under `cargo llvm-cov` is benchmarked and confirmed
     acceptable without profile overrides that compromise coverage accuracy.
  4. A clean migration path exists for the `R83` OpenAPI 3.1 dynamic schema mapper
     (`crates/web/tests/common/mod.rs`).
