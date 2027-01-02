# P17 — Adopt template-press-rs

**References**
- **Trunk:** [PROJECTS.md](../PROJECTS.md)
- **Depends on:** P12
- **Tracking:** [template-press-rs](https://github.com/smorinlabs/template-press-rs)

**Status:** `[x]` done

**Goal/Requirement**: Run the Rust release of `template-press` everywhere, then retry the cheaper CI runner.
- `press/requirements.in` pins `template-press==7.1.0`, and the generated `press/requirements.txt` holds a hash for each of its seven wheels.
- Every install instruction is correct for 7.1.0, including on Linux ARM64.
- 6.0.0 is not usable: its release failed, and no registry has it.

**Out of Scope**
- Changes to `template-press-rs` itself
- P13 in `py-launch-blueprint` and P16 in `ts-launch-blueprint`, which make the same change there

### Tests & Tasks
- [x] [P17-TS01] Compare `press verify` and `press rebrand` between 5.0.0 and 6.0.2 on the same commit
- [x] [P17-T01] Pin 6.0.2 in `press/requirements.in` and regenerate `press/requirements.txt`
- [x] [P17-T02] Update the version in `tests/bootstrap_acceptance.rs`, the `new-rust-project` skill, and `docs/about/design-decisions.md`
- [x] [P17-T03] Document the Linux ARM64 limit, and print the alternative when `just press-verify` cannot install the wheel
- [x] [P17-T04] Record the new `press-verify` job time on `ubuntu-latest`
- [x] Regression Test Status
      2026-12-31, macOS arm64: `just check` and both live tests in `tests/bootstrap_acceptance.rs` pass with 6.0.2.
- [x] [P17-T05] In a second pull request, set `press-verify.yml` to `${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}` and update the matching assertion in `tests/contracts/press_source.rs`. `scripts/check_runner_labels.py` already allows that label.
- [x] [P17-T06] Keep `ubuntu-slim` only if the measured job time is acceptable. Otherwise revert, and record the time here.
- [x] [P17-T07] Move the pin, hashes and instructions to 7.0.0. It removes sample commands this repository never used; `press verify --json` output is identical to 6.1.0.
- [x] [P17-T08] Move the pin, hashes and instructions to 7.1.0. `press verify` now checks the rules and warns about the package name limit that P19 records.

### Runner choice (2026-12-31)

`press-verify` stays on `ubuntu-slim`. With 6.0.2 the job takes 37–38s there
(3 runs), against 22s on `ubuntu-latest`. PR #35 tried `ubuntu-slim` with 5.0.0
and reverted it: the job took 7m04s.

### Comparison result (2026-12-31, commit `ef341cdd`, macOS arm64)

6.0.2 gives the same results as 5.0.0 on this repository:

| Check | Result |
| --- | --- |
| `press verify` | Same JSON output and exit code 0 |
| `press verify` with planted leaks | Same 13 findings in 3 files, exit code 1 |
| `press rebrand` | Same output tree and file modes; only the receipt's `completed_at` time differs |
| `press verify` in the stamped project | Same JSON output and exit code 0 |
| `press clean` | Same files removed |

One message differs. When every file in a top-level folder is rewritten and no
rule covers the folder, `press rebrand` prints an advisory warning. 6.0.2 no
longer prints it for `.config/`, `ci/`, and `examples/`, which are normal in a
Cargo project. It still prints it for other folders.

| Time | 5.0.0 | 6.0.2 |
| --- | ---: | ---: |
| `press verify`, local (other work was running) | 135.88s | 14.70s |
| `press rebrand`, local (other work was running) | 181.94s | 20.46s |
| `press-verify` job on `ubuntu-latest` | 127–222s (last 6 runs) | 22s (2 runs) |

### Linux ARM64

6.1.0 (2027-01-01) adds Linux ARM64 wheels, so `uv pip sync` works there and the
workaround below is gone from the instructions. Windows ARM64 still has no wheel
and still needs `cargo install --locked template-press-cli --version 7.1.0`.

The limit in 6.0.2, for the record:

6.0.2 has wheels for macOS, Linux x86_64, and Windows x64, and no source
package. 5.0.0 was pure Python and ran anywhere. On Linux ARM64, `uv pip sync`
fails, so `just press-verify`, `just ci-local`, and the skill's step 4 need
`cargo install --locked template-press-cli --version 6.0.2` first. `just setup`
and the dev container do not install `template-press`, so they are not affected.

Tested on Ubuntu 24.04 ARM64: the wheel install fails, the `cargo install` build
takes 54s, and `press verify` then passes on this repository.

### Automated Verification
- `press-verify` and bootstrap acceptance pass in CI

### Manual Verification
- The runner choice is recorded here with its measured time
