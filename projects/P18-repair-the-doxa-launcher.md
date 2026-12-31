# P18 — Repair the Doxa launcher

**References**
- **Trunk:** [PROJECTS.md](../PROJECTS.md)
- **Depends on:** P02

**Status:** `[x]` done

**Goal/Requirement**: Make `scripts/doxa_no_retry.py` start again with the installed Doxa 3.3.1, and keep every paid submission to a single attempt.
- The launcher crashed on every command, including `--version`. It patched `PerplexityProvider._submit_async_with_retry`, which Doxa removed in `e20d9c8` (2026-10-01) when it moved Perplexity background research to the Agent API.
- The new Perplexity path posts once and never retries, so it needs no patch.

**Out of Scope**
- Any paid provider call
- Updating the P02 documents that describe the old Perplexity API (see Known gap)

### Tests & Tasks
- [x] [P18-TS01] Test that a Perplexity background submission posts once when the request times out, using a stub transport
- [x] [P18-TS02] Test that the launcher refuses to run when Doxa has a retrying provider method that it does not patch
- [x] [P18-T01] Remove the deleted method from the launcher, and add the refusal
- [x] Regression Test Status
      2026-12-30, macOS arm64: `scripts/test-doxa-no-retry.py` passes 8 of 8 with Doxa 3.3.1. CI does not run this file, because it needs the local Doxa environment.

### Known gap
Before the next paid Perplexity run, update the P02 documents for the Agent API:
- `docs/planning/p02/paid-envelope.md` and `docs/planning/p02/doxa-usage-guide.md` give costs measured on the old API. Doxa now sends the Agent preset `high` by default.
- The same two files and `research/RUNBOOK.md` section 3 rely on the old API's request list to find a submission whose outcome is unknown. Doxa now says to check the Perplexity dashboard.

### Automated Verification
- `scripts/test-doxa-no-retry.py` passes

### Manual Verification
- `scripts/doxa_no_retry.py --verify --json`, run with the Doxa environment's Python, reports one attempt for every method
