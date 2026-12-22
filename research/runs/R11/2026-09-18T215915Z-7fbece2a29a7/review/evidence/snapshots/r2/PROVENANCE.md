# Provenance of the non-JSON revision-2 snapshots

Every JSON snapshot in this directory carries its own `endpoint` and `retrieved_utc`.
The files below are verbatim copies; each was fetched once on 2026-09-22 (UTC) from
the address shown. `SHA256SUMS-r2` one directory up guards every file here.

| File | Fetched from |
|---|---|
| `dorny-paths-filter-README.md` | `https://raw.githubusercontent.com/dorny/paths-filter/ceb8a2b8f2d89434be7ff52d3de7ec3738c5cc9d/README.md` |
| `dorny-paths-filter-action.yml` | `https://raw.githubusercontent.com/dorny/paths-filter/ceb8a2b8f2d89434be7ff52d3de7ec3738c5cc9d/action.yml` |
| `dorny-paths-filter-filter.ts` | `https://raw.githubusercontent.com/dorny/paths-filter/ceb8a2b8f2d89434be7ff52d3de7ec3738c5cc9d/src/filter.ts` |
| `cratesio-ci.yml` | `https://raw.githubusercontent.com/rust-lang/crates.io/5723cfaf552efd5e870d25c71f2bb5193b21a958/.github/workflows/ci.yml` |
| `tokio-ci.yml` | `https://raw.githubusercontent.com/tokio-rs/tokio/cf782c5b917b7ea21b6f97f07104ebf16d35f5f8/.github/workflows/ci.yml` |
| `clap-ci.yml` | `https://raw.githubusercontent.com/clap-rs/clap/8542fea5f9bd1de89fcac7eeb5724b565743c6fb/.github/workflows/ci.yml` |
| `cargo-guide-continuous-integration.md` | `https://raw.githubusercontent.com/rust-lang/cargo/98a09e7e7d62850f14e5b6132101fc1edd19a16f/doc/book/src/guide/continuous-integration.md` (the `master` head at retrieval) |
| `cargo-reference-manifest.md` | `https://raw.githubusercontent.com/rust-lang/cargo/98a09e7e7d62850f14e5b6132101fc1edd19a16f/doc/book/src/reference/manifest.md` (the same cargo commit; fetched 2026-09-23 UTC for revision 3, audit F3) |
| `github-expressions.md` | `https://raw.githubusercontent.com/github/docs/1fa3a6df3560daedd7c8a69e8eff1a730b58c1af/content/actions/reference/workflows-and-actions/expressions.md` (the `github/docs` commit revision 1 pins; fetched 2026-09-23T05:50:51Z UTC for revision 4, audit F1; byte-identical to the copy the revision-3 judgment audit fetched) |
| `py-ci.yml`, `py-lint.yml` | `git -C /Users/stevemorin/c/py-launch-blueprint show b08bccfb55d05f15e46a83b52c5660b1881d19f5:.github/workflows/<file>` |
| `ts-ci.yml` | `git -C /Users/stevemorin/c/ts-launch-blueprint show cb1cbcb2e88b898e8c081b0abbfabc1630079c00:.github/workflows/ci.yml` |

`../vendor/picomatch-2.3.1/` holds `index.js`, `package.json`, `LICENSE` and `lib/*.js`
from `https://raw.githubusercontent.com/micromatch/picomatch/5467a5a9638472610de4f30709991b9a56bb5613/<file>`,
the commit `GET https://api.github.com/repos/micromatch/picomatch/git/ref/tags/2.3.1` named
on 2026-09-22. The npm tarball could not be fetched (`registry.npmjs.org` timed out), so
its `sha512` integrity from dorny's lockfile was not compared.
