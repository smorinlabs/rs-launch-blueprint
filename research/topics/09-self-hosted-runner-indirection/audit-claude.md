# R09 revision 5 — empirical audit

decision-sha256: 2c3ebfa4485c406abd51051271e16cbd2c16f36fd174f4e36ab86731de350fd6
actor: audit-claude-2026-12-30T065922Z-358f5e0a1424-r5
model: claude-opus-5-6
family: anthropic
verdict: approve
unresolved-findings: none

Family limit: `research/EXECUTION.json` `empirical_auditor_overrides` puts this seat on `claude` for R09. The auditor and the synthesizer are therefore both Anthropic models. This rerun is independent work by a fresh context, but it is not a cross-family check. The Opus raw report is from the same family too.

## Rerun

Working directory: the repository root of the worktree, at `2e59ff78`. `E` is `research/runs/R09/2026-12-30T065922Z-358f5e0a1424/review/evidence`. Complete output: `review/evidence/audit-r09r5.log`.

Toolchain: macOS 27.2.1 (`Darwin 27.2.0 arm64`), `actionlint` 1.7.12, `shellcheck` 0.11.0, `bash` 5.3.20, `/bin/bash` for the second pass, `python3` 3.15.3, `git` 2.54.0. These match the decision.

| argv | Exit | Result | Matches the decision |
|---|---|---|---|
| `bash E/r09r5-lint.sh` | 0 | 21 PASS, 0 FAIL | Yes; `diff` with the committed log is empty |
| `bash E/r09r5-repo.sh` | 0 | 37 PASS, 0 FAIL | Yes; `diff` empty |
| `bash E/r09r5-sources.sh` | 0 | 13 PASS, 0 FAIL | Yes; `diff` empty |
| `shellcheck` on the three scripts | 0 | no findings | Yes |
| `git diff --name-only 2e59ff78 adfeef6a -- research docs/port docs/planning` | 0 | no output | Yes |
| `cmp` of `inputs/PARAMETERS.md` and `docs/port/PARAMETERS.md` | 0 | identical | Yes |
| `python3 -B`: `check_history`, `reverify_of`, `_validate_decision_text` | 0 | accepted; the copy cut by 100 bytes raised; no validation error | Yes |

The three scripts were also run with `/bin/bash` from `/`. All exited 0 with an empty `diff`.

**Can the checks fail?** Yes. Eleven perturbations of copies in a temporary clone each made the script under test exit 1 at the relevant check, and an unmodified control exited 0. They covered the candidate configuration, the pinned commit, both run records, three snapshots and two fixtures. The log lists each one.

**Supersedes bytes.** The decision ends with the exact bytes of `research/topics/09-self-hosted-runner-indirection/DECISION.md` (sha256 `13c72703…`), directly after the introduction.

## Findings

No blocking finding. Each item below is NON-BLOCKING under RUNBOOK section 7.1: none moves the recommendation, a load-bearing claim, or the sufficiency of the evidence for either.

- **EA-1 (non-blocking, wording): the count of unpinned-by-guard publishing jobs is three, not two.** The decision says "Two existing publishing jobs" (item 6 of "What argues against this reversal"), "Two jobs pinned by name" (enforcement table) and "the two publishing jobs that hold no configured secret" (validation step 4). `A14` prints `docs.yml 1 of 2` and `publish-container.yml 2 of 2`: three jobs in two workflows, namely `docs-deploy`, `publish-version` and `promote-latest`. The Rust test covers every `runs-on` in `publish-container.yml` by count, not by job name. The gap described is real and the protection is not overstated, so only the number and "by name" are wrong.
- **EA-2 (non-blocking, evidence description): the guard has two more blind spots than the decision lists.** At `AFTER`, `scripts/check_runner_labels.py` exits 0 on an ordinary variable beside `toJSON(secrets)`, and on a job written as a flow mapping, `{runs-on: vendor-4cpu, ...}`. "Accepts only the six expressions" and "rejects an ordinary expression in any workflow that names a configured secret" hold for the block style and the `secrets.NAME` form that the repository uses. No workflow at `AFTER` uses `toJSON(secrets)`. `main` has since moved two commits past `AFTER`, to `a85f70ca`: pull request 74 changes only the guard and `tests/workflows_contract.rs`, under the title "treat toJSON(secrets) as key use". This audit did not run that version. The decision pins `AFTER`, so its measurements remain correct for that commit.
- **EA-3 (non-blocking, evidence description): a protected job can publish what an ordinary job built.** `docs-build` runs on the ordinary variable and uploads the Pages artifact that the protected `docs-deploy` publishes. In a private repository that sets `RUNNER_UBUNTU`, the provider's machine would produce the published content. The decision does not mention it. It does not affect this template while the variables are unset.
- **EA-4 (non-blocking, wording): the `ubuntu-slim` search result is incomplete.** The decision says no owner record authorising it was found "other than one sentence in ADR 0006". `docs/tasks/ci-cd-and-security.md:18` and `:204` also describe `ubuntu-slim` jobs. Neither is an owner authorisation, so the conclusion stands.
- **EA-5 (non-blocking, wording): one absolute has no evidence tag.** "Under fixed labels, no setting could move a public repository's jobs" is a reasonable reading of the design, but no recorded check or source establishes it.
- **EA-6 (observation, drift): GitHub now lists more runs than the snapshots.** The API today returns 9 runs for the pull-request head and 10 for the merge. The additions are skipped jobs with no runner. The job counts the decision states for `pull_request` and `push` runs that executed still reproduce: 18 and 19, all in runner group `GitHub Actions`.

### Citations and repository claims checked

- `curl` fetched all eleven `github/docs` sources at commit `4810584f`. Each returned 200 and equals its snapshot byte for byte. Four of the rendered `docs.github.com` pages also returned 200; their text was not compared.
- The GitHub API confirms that pull request 73 merged at 2026-12-30T07:22:32Z as `adfeef6a`, from head `03e0bdbe`, in a public repository. It also gives `v1.7.12` as the latest `actionlint` release and issue 648 as open.
- All six `raw/` file:line citations support the text that cites them. Both raw hashes equal the published copies. The prompt differs from `a06202eb…` in the two lines described. R11's hash and its revision number, 8, match.
- The workflow counts reproduce: 22 files, 51 `runs-on` lines, 50 expressions (41 and 9), ten variable names, and 10 of 21 expression-carrying workflows with a recorded run. A separate `grep` of write permissions agrees with `A19`.

### Strength of claims

- **Carried raws:** stated correctly as recommending against the design, as predating the premise, and as silent on the protected split. A search finds no "protected" in either report.
- **Owner direction:** stated as a relayed summary not yet recorded in the owner's words, matching `OWNER-DIRECTION.md`. This audit cannot confirm the direction itself.
- **Trigger conditions:** the three conditions match revision 4's runner-up sentence. All three are recorded as unmet, and the decision says this is not a fired trigger.
- **Fork safety:** claimed only for unset variables. The decision says the variables were not read, that no fork run was observed, and that gap G1 is open.
- **Not checkable here:** the private repository said to run this design, and every variable value. The decision labels both as unverified.

## Assessment

The recorded commands reproduce exactly, the checks can fail, the configuration lints the real trees, and the sources say what is cited. The recommendation rests on an owner direction rather than on new evidence, and the decision says so and lists the evidence against it. Statements about settings, forks and provider behaviour are recorded as unproven, with the run or read that would settle each. EA-1 to EA-5 deserve a wording repair if the file is edited for another reason; none requires a new round.

## Controller adjudication (2026-12-30, runbook sections 7.5 and 7.6)

Added by the controller (`controller-opus-r09-reversal-2026-12-29`), not by the auditor. Everything above this heading is the auditor's text, unchanged except for the hash on the `decision-sha256` line.

- **Disposition.** The file verdict was approve with no unresolved findings, and it stays so. No verdict, finding or recommendation text was changed.
- **Re-binding.** The hash moved from `3c5a74815c138e5f5f176bec3e1ac2c26d9fd697121e5b1cba3ee0952316d389` to `2c3ebfa4485c406abd51051271e16cbd2c16f36fd174f4e36ab86731de350fd6`. The first is the decision this auditor read. The auditor did not read the repaired bytes; the approval transfers under section 7.5.
- **Authority.** The owner approved these wording repairs in a question dialog on 2026-12-30, relayed to the controller by the session that launched it.
- **Verification.** The pre-repair bytes are in `review/R09-r5-prerepair.md`. A script applied each clause below, matching each find text exactly once above the `Supersedes` heading. Undoing the clauses reproduces the pre-repair bytes, and the preserved revision 4 is unchanged.
- **Findings of this audit.** EA-1 is repaired by three clauses. EA-3 is covered by the JA-5 clause. EA-2, EA-4 and EA-5 stay open as non-blocking wording, and EA-6 is an observation. After this audit, pull request 74 (merge `a85f70ca`) closed the `toJSON(secrets)` gap that EA-2 describes; the decision still describes `AFTER`.
- **Now superseded in this file.** The private-repository statement that "Not checkable here" mentions was deleted (JA-9).

**The exact repair, twelve clauses.** `[JA-n]` and `[EA-n]` name the finding each one answers. Where a clause adds a list item, its find text is the neighbouring item, repeated unchanged.

~~~text
[JA-1a]
FIND:    No workflow, linter or test can see a variable's value.
REPLACE: No linter or test can see a variable's value, and no workflow on `main` checks one.

[JA-1b]
FIND:    7. The registry wording for `target-os-matrix` and `ci-job-structure` is reconciled with the `ubuntu-slim` defaults.
REPLACE: 7. The registry wording for `target-os-matrix` and `ci-job-structure` is reconciled with the `ubuntu-slim` defaults.
8. Two controls that could check the settings mechanically are tried. Neither has been run, and `github.event.repository.private` is not shown to be populated for every trigger. The first is a step that fails when a protected variable is non-empty, or when the repository is public and an ordinary variable is non-empty. The second is an expression that reads the variable only in a private repository, of the form `${{ github.event.repository.private && vars.RUNNER_UBUNTU || 'ubuntu-latest' }}`.

[JA-3a]
FIND:    the owner now pays for a third-party runner provider in private repositories, and a repository should change provider through its settings, without an edit to any workflow.
REPLACE: the owner now pays for a third-party runner provider in private repositories.

[JA-3b]
FIND:    The source is `review/OWNER-DIRECTION.md`, the controller's relayed summary.
REPLACE: The source is `review/OWNER-DIRECTION.md`, the controller's relayed summary. The purpose, that a repository changes provider through its settings without an edit to any workflow, is stated by ADR 0006 and not by that summary.

[JA-3c]
FIND:    The last clause is new in this revision and comes from the owner's direction.
REPLACE: The last clause is new in this revision and comes from ADR 0006.

[JA-3d]
FIND:    because the owner's purpose is that one settings change works everywhere.
REPLACE: because the purpose in ADR 0006 is that a provider change is a setting and not a workflow edit.

[JA-5]
FIND:    9. **The record trails the code.** The implementation was merged before this reversal was audited, and the direction is so far recorded only as a relayed summary.
REPLACE: 9. **The record trails the code.** The implementation was merged before this reversal was audited, and the direction is so far recorded only as a relayed summary.
10. **The protected set bounds where a job runs, not where its inputs were produced.** Two flows at `AFTER` cross it. In `docs.yml`, `docs-build` runs on the ordinary variable and uploads the Pages artifact that the protected `docs-deploy` publishes. In `audit-triage.yml`, the protected job `triage` holds a key and reads the logs of failed `weekly-audit` jobs, which run on the ordinary variable. Where these jobs run in a private repository that sets `RUNNER_UBUNTU`, the provider's machine produces both inputs.

[JA-7]
FIND:    - **Gap G1, carried from revision 4 and still unproven:**
REPLACE: - On the last recorded observation, the first `re-verify:` trigger below is already true: a read on 2026-09-26 found the Python template public with `RUNNER_*` variables set (item 3 above).
- A private repository that has set a variable and later becomes public meets the same trigger with nobody setting anything.
- **Gap G1, carried from revision 4 and still unproven:**

[JA-9]
FIND:    - A private repository of the same owner already runs this design: its own decision record marks it accepted and merged. This is not publicly checkable. Only that record was read; whether its jobs ran on the provider afterwards was not checked.
REPLACE: (deleted)

[EA-1a]
FIND:    Two existing publishing jobs fall outside that rule and are pinned by name in Rust tests (`A14`, `A15`, `A17`).
REPLACE: Three existing publishing jobs in two workflows fall outside that rule: `docs-deploy`, `publish-version` and `promote-latest`. Rust tests pin `docs-deploy` by name and the other two by a count over `publish-container.yml` (`A14`, `A15`, `A17`).

[EA-1b]
FIND:    Two jobs pinned by name in `tests/workflows_contract.rs` and `tests/release_contract.rs`
REPLACE: Three jobs: `docs-deploy` pinned by name in `tests/workflows_contract.rs`, and both jobs of `publish-container.yml` pinned by count in `tests/release_contract.rs`

[EA-1c]
FIND:    since they alone pin the two publishing jobs that hold no configured secret.
REPLACE: since they alone pin the three publishing jobs that hold no configured secret.
~~~
