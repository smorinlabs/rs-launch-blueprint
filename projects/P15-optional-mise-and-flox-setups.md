# P15 — Optional mise and Flox setups

**References**
- **Trunk:** [PROJECTS.md](../PROJECTS.md)
- **Depends on:** P04
- **Design:** [ADR 0003](../docs/adr/0003-optional-mise-and-flox-setups.md)

**Status:** `[x]` done, merged as #47

**Goal/Requirement**: Let people who use mise or Flox install this repository's tools at the pinned versions, and fail the checks when the lists differ.
- Both setups are optional. Every existing command works without them.
- Projects made from the template get the same files and the same check.

**Out of Scope**
- Installing Rust through mise or Flox
- Running recipes or CI through either one

### Tests & Tasks
- [x] [P15-TS01] Test the check with different, missing, inexact, and out-of-date versions (`scripts/test_tool_drift.py`)
- [x] [P15-TS02] Test that `just check` runs it, and that other version files are still not allowed (`tests/justfile_contract.rs`)
- [x] [P15-T01] Publish a Flox recipe for `ryl`, and install it by its GitHub address
- [x] [P15-T02] Add `mise.toml` and the Flox environment
- [x] [P15-T03] Add `just check-tool-drift`, and run it in `just check` and CI
- [x] [P15-T04] Give projects made from the template their own recipe, and document the one step that Flox users need after the first push
- [x] [P15-T05] Record the decision and document both setups
- [x] Regression Test Status
      2026-12-22, macOS arm64: `just check`, `just ci-hygiene`, and `just press-verify` pass. In a copy of the environment, the step after the first push updated the lock file and `ryl` ran. The Flox environment has not been run on Linux.

### Deliverable
```bash
mise install            # or: flox activate
just check-tool-drift
```

### Automated Verification
- `just check` and `just press-verify` pass

### Manual Verification
- `flox activate` in a new clone finds every tool in the `Justfile` table
