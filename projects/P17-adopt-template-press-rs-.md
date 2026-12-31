# P17 — Adopt template-press-rs

Switch to Rust template-press v6, then retry press-verify on ubuntu-slim

### Open questions

- Does 6.0.0 give the same `press verify` and `press rebrand` results as 5.0.0 on this repository?
- Is `press-verify` fast enough on `ubuntu-slim` with 6.0.0 to justify the cheaper runner?

### Notes

**Why:** `template-press-rs` is the Rust port of `template-press`. It ships to
PyPI under the same package name and keeps the `press` command. Its README
benchmark for `press verify` on this repository is 120.93s with Python 5.0.0 and
12.60s with the Rust version, about 9.6× faster.
This repository gains the most because its `research/` tree is large.

**Blocked on:** the `template-press` 6.0.0 release. Its release PR,
[template-press-rs #24](https://github.com/smorinlabs/template-press-rs/pull/24),
was still open on 2026-12-30, and PyPI's latest version was 5.0.0. Start when
<https://pypi.org/project/template-press/> lists 6.0.0 or later.

**Current state (2026-12-30):** `press/requirements.in` pins
`template-press==5.0.0`, and `press/requirements.txt` holds the hashes.
`press-verify.yml` defaults to `ubuntu-latest`. PR #35 tried `ubuntu-slim` and
reverted it: the job took 7m04s there, against 2m10s–3m05s on `ubuntu-latest`.

**Next steps, once unblocked:**

1. Run `press verify` with 5.0.0 and 6.0.0 on the same commit and compare the findings.
2. Change the pin in `press/requirements.in`, then regenerate
   `press/requirements.txt` with `uv pip compile --generate-hashes`.
3. Update the 5.0.0 references in `tests/bootstrap_acceptance.rs`,
   `.claude/skills/new-rust-project/SKILL.md`, and `docs/about/design-decisions.md`.
4. Merge the version change on `ubuntu-latest` first, and record the new job time.
5. In a second PR, retry the cheaper runner: set `press-verify.yml` to
   `${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}` and update the matching assertion
   in `tests/contracts/press_source.rs`. `scripts/check_runner_labels.py` already allows that label.
6. Keep `ubuntu-slim` only if the measured job time is acceptable. Otherwise
   revert and record the time here.

**Done when:** the pin is 6.0.0 or later, `press-verify` and bootstrap
acceptance pass, and the runner choice is recorded with its measured time.

**Sibling entries:** P13 in `py-launch-blueprint` and P16 in `ts-launch-blueprint`.

<!-- Idea state. Minimal by convention.
     Promote with `project-refine P17` when ready. -->
