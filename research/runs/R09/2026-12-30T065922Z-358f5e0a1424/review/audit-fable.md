# R09 revision 5 — judgment audit

decision-sha256: 2c3ebfa4485c406abd51051271e16cbd2c16f36fd174f4e36ab86731de350fd6
actor: audit-fable-2026-12-30T065922Z-358f5e0a1424-r5
model: claude-fable-5-2
family: anthropic
verdict: approve
unresolved-findings: none

**What this file is.** The judgment audit of `review/DECISION.md` revision 5 for research item R09 (`self-hosted-runner-indirection`). Revision 5 reverses the published revision 4: it adopts runner labels read from repository variables, where revision 4 required fixed labels. This audit asks three things: whether the governing principle survives at its declared agreement level, whether each design claim matches its evidence, and whether the record is complete. It does not rerun the evidence scripts. The empirical audit `review/audit-claude.md` (sha256 `c7207eb76afee6983dc69557080200bfc3ebb67dc8bb20e83a15ff6b9817cc20`) did that.

**Result.** Approve. No finding meets the blocking bar of `research/RUNBOOK.md` section 7.1, which reserves "blocking" for a finding that moves the recommendation, breaks a load-bearing claim, or removes the evidence for either. Eleven non-blocking findings and one observation are recorded under `## Findings`. Seven of the findings carry a suggested repair for the controller under runbook section 7.5. One open item lies outside the decision text: the owner's direction exists only as a relayed summary (finding JA-2).

**Independence, and its limits.** This is a fresh context. It produced none of R09's raw reports, decisions or audits. `shasum -a 256 review/DECISION.md` returned the value above before the read and again before this file was written. Three limits apply:

- The synthesizer, the empirical auditor and this auditor are all Anthropic models, and the synthesizer and this auditor share one model ID. `research/EXECUTION.json` `empirical_auditor_overrides` and runbook section 7.7 put R09's empirical seat on `claude`, so the cross-family check is absent by recorded policy. The only non-Anthropic input, `raw/muse.md`, recommends against the adopted design.
- Nothing here read a repository or organization setting. Every statement about a variable's state is unverified, as the decision itself says.
- The tree named `AFTER` (`adfeef6a`) was read from the local object store. `main` has since moved to `a85f70ca`; that commit was not audited.

**Read in full.** `inputs/prompt.md`; `raw/muse.md` (1,082 lines) and `raw/opus.md` (952 lines); the current entry of `review/DECISION.md`; `review/audit-claude.md`; `review/OWNER-DIRECTION.md`; `review/CARRIED-FROM.md`; the three evidence logs and `snapshots/PROVENANCE.md`; `research/RUNBOOK.md`; spec section 2; `docs/planning/p02/owner-decisions.md` section 4; R18's run manifest. At `AFTER`: `scripts/check_runner_labels.py` and `docs/adr/0006-runner-labels-from-repository-variables.md`.

**Read in part.** The preserved revision 4, for its principles table, recommendation, disagreements D1 and D6 and `re-verify:` line. Spec sections 6.5 and 10, for the `force` disposition and the append-only rule. The `ci-job-structure` registry row, for every passage that names a runner, a matrix or `runs-on`. R18's three raw reports and revision 6, by search for each report's recommendation and for revision 6's account of the direction. At `AFTER`: the 22 workflows, classified by script and read closely in `docs.yml`, `audit-triage.yml`, `codeql.yml` and the `ci.yml` matrix; `AGENTS.md` lines 30 to 43; the cited lines of the two contract tests.

## Principle and agreement level

**The principle in question.** P2: pull-request code from forks of a public repository runs only on GitHub-hosted runners.

**Its declared level is kept.** Revision 4 declared P2 as "Policy. Must agree for every public repository in the family". Revision 5 says "P2 and P5 must hold as outcomes in every public repository of the family". The scope and the kind of agreement are the same. Spec section 2 lets the mechanism differ while the principle holds, so replacing fixed labels with variables does not by itself lower the level.

**What changed is how the outcome is secured, and the decision says so.** Under revision 4 the workflow text secured P2. Under revision 5 it holds only while `RUNNER_UBUNTU` and `RUNNER_MACOS` resolve to nothing in every public repository. The decision states this in the P2 row ("By settings discipline, no longer by construction"), in the alternatives table, in the enforcement table ("Entirely the owner's discipline") and in item 3 of "What argues against this reversal".

**The outcome itself is unverified, and the decision says that too.** Acceptance criterion AC5 is marked "Not verified". The last recorded observation of the family is negative: the Opus report's live read of 2026-09-26 found the Python template public with runner variables set. Revision 4 carried the same observation as follow-on O3, but under fixed labels it could not reach this repository. Under revision 5 this repository is exposed to the same class of mistake.

**The residual risk is stated fairly in the main, with three corrections.** The decision names the organization-level hazard, GitHub's recommendation against self-hosted runners on public repositories, the unproven gap G1 (whether `vars` is populated in a pull-request run from a fork), and the bound that a fork can edit a workflow under any design. Three points need correcting:

1. The decision overstates how irreducible the risk is (finding JA-1).
2. It omits a way the risk arises with nobody setting anything, and its first `re-verify:` trigger is already true on the record (finding JA-7).
3. It omits what the protected set does not protect (finding JA-5).

**P1 lost its stated level in passing.** Revision 4 held P1 (every job resolves to a runner in the owner-fixed OS families) as "Policy — fixed. Must agree across all three repos in effect". Revision 5 drops the agreement-level column, says "The five principles are revision 4's", and leaves P1 out of its must-agree sentence, while its P1 row says "By default only". This is not a breach of the fixed parameter, on two grounds. The registry value binds this template's own runs, and those take the two registered labels while the variables are unset. Revision 4 already listed "whether an owner funds faster runners for a private downstream copy" as something that may vary. Revision 4's D6 read the registered value as the two literal labels, which is stricter than the prompt's "OS families"; the two grounds hold under either reading. What remains is a gap in the wording (finding JA-4).

**The new third clause.** The shared requirement gains "lets a private repository change provider without an edit to a workflow", attributed to the owner's direction. It binds nothing on the public family, so it lowers no existing level. Its attribution is finding JA-3.

## Design and evidence

**Question 1: may this decision be reversed on carried-forward raw reports that both recommend against the adopted design?** Yes. Fresh or supplementary research is not required first. Four provisions bear on it:

| Provision | What it requires | Met here |
|---|---|---|
| Spec section 10, "Append-only decisions"; runbook sections 4 and 5 | A reversal adds a dated entry, preserves the prior entry under `## Supersedes`, and needs both audits anew | Yes. The final bytes of the file equal the published revision 4 (sha256 `13c72703…`) |
| Runbook section 3, row "Changed prompt, policy, parameter or prerequisite" | Invalidate the acceptance and revalidate against current inputs | Not triggered. The row concerns a run's inputs, and "policy" there is the execution policy `research/EXECUTION.json`. The run's snapshot of it equals the live file, and the decision shows the parameters and prerequisites unchanged. The row gives no rule for an owner direction |
| Runbook section 3, row "Missing substantive evidence" | Bounded supplementary research | Not triggered: see the table of claims below |
| Runbook section 6, "Rerun the affected item through the same gates" | Applies when a re-verification trigger fires | No trigger fired, as the decision says. Synthesis, the empirical gate and both audits were rerun; only provider submission was not |

Spec section 6.5 (`force <tool>`) is the nearest written analogue of an owner-forced choice. It turns the research into a fitness check that is "still executed". It governs the review before research, not an amendment to a published decision, so it does not bind here. It does show where revision 5 is thin: no engine was asked whether the forced design is fit.

**The R18 precedent is on point.** `docs/planning/p02/owner-decisions.md` section 4 records an owner direction that changed published R18. R18 revision 6 "implements that direction rather than re-researching the item". Its run manifest records a carried-forward republication with no provider submission, and its three raw reports are byte-identical copies. Those reports did not converge on the directed design. The Codex report recommended shipping neither workflow. The Opus report recommended an enable variable that the direction removed. The Doxa report's provider sections split: one chose "No active workflow, maintained opt-in examples", and another recommended both workflows "present in the template repository but intentionally inert" until secrets are configured, which is near the directed design. Both audits were rerun. So R18 is a precedent for the procedure: an owner direction, carried reports, no new research, fresh audits. R09 differs in four ways:

| Difference | R18 | R09 | Bears on |
|---|---|---|---|
| Where the direction is recorded | In `owner-decisions.md`, before the revision | Only in the run directory, as a relayed summary | The record (JA-2), not the evidence |
| What prompted it | An answer to a question the programme had put to the owner | An unprompted direction on a new premise | Neither |
| Its effect on safety | Accepted one residual and tightened one control | Trades a structural guarantee for a procedural one | The weight of the owner record (JA-2) |
| How far the reports opposed it | Split, with one provider section near the directed design | Both recommend against | The evidence: answered in the next paragraph |

**The carried reports are sufficient for what the decision claims.** Both reports rank the variable design runner-up. Neither excludes it by a gate. They establish that it works and what it costs, and they prefer another design on the premise of 2026-09-26. Choosing the runner-up on a new owner premise stays inside what the research mapped. Each claim the recommendation needs has a support class:

| Claim the recommendation needs | Support | Class |
|---|---|---|
| An unset variable yields the default label | `S02`–`S05`; 37 jobs observed in the runner group `GitHub Actions`, including `check (macos)` on `macos-latest` and three protected jobs (`R01`–`R04`) | Executed in revision 5 |
| The `config-variables` list and its lint behaviour | `L01`–`L21`, `A05`–`A09`; consistent with both reports' own `actionlint` runs | Executed in revision 5 |
| A guard recovers the lost label checks | `A11`–`A13`, `A20` | Executed in revision 5, with the limits in EA-2 |
| A protected job does not move when an ordinary variable is set | The expressions name different variables | By the text; no run in a repository with a variable set (validation item 5) |
| A generated repository receives no repository variable | `raw/opus.md:178` | Carried report |
| Fork safety while the variables are unset | Documentation is silent on G1 | Declared unproven, with the proving run named |
| The owner directed this design | `review/OWNER-DIRECTION.md` | Owner premise, relayed |

No claim lacks a class. The reports also do real work for revision 5: they supply the mechanism analysis, the strict-list lint behaviour, the one merit (P5) and the hazard list. The decision uses them as the case against, which is their honest use. It claims only what they establish: "the evidence neither requires it nor forbids it".

**What new research could still add.** Four questions remain that research could answer: whether the provider's migration command behaves as ADR 0006 says; whether any project splits ordinary from protected variables; whether GitHub's wider documentation settles G1; and whether the two controls in JA-1 work at run time. None supports a claim the decision makes. The first and last bear on the one alternative the decision concedes is safer. They suit the implementation phase or one bounded supplementary question, at the owner's choice.

**Question 2: is the owner direction represented accurately?** Yes in three respects, and no in one.

- The three conditions match revision 4's runner-up sentence exactly, and each recorded state matches `review/OWNER-DIRECTION.md`.
- "Not a fired trigger" is correct, and the decision does not dress the direction as one.
- The relayed provenance is stated plainly in four places: the account of what changed, item 9 of the case against, the gaps list and validation item 6. The decision also records that pull request 73 merged during the run and that it "does not ratify that merge".
- Three sentences attribute to the owner a purpose that the relayed summary does not contain (finding JA-3).

**Question 4: were the alternatives compared on their merits?** They were compared honestly, and the choice among the A2 variants was decided by the direction, not by merit. The decision says so. Its row for "A2 with fixed labels on protected jobs" concedes that this alternative "is safer against a settings mistake" and that "the reason given against this alternative is unverified". The relayed summary does name the protected variables, so the row represents the direction correctly. The comparison leaves three merit points unstated (finding JA-6), and it misses two controls that would narrow the gap between the adopted form and the safer one (finding JA-1).

**The design claims match the tree.** My own read of `AFTER` agrees with the decision: 51 `runs-on` lines, all in block style; 50 are one of the six expressions and one is a literal in `difftree-pr-comment.yml`; nine workflows name a configured secret and use protected forms only; `id-token: write` appears on four jobs, all protected; no protected workflow uses a cache action.

## Completeness

| Requirement | State |
|---|---|
| Required H2s and fields | Present: `## Decision` with `### Principles and implementation` and one bare `re-verify:` line, `## Parameters`, `## Empirical check`, `## Engines`, `## Supersedes` |
| Ledger rows settled | F031, F056, F057, F058, each with its revision 4 and revision 5 resolution |
| Assumed and owned parameters | Four `assumes` lines equal the registry; `owns: none` is correct |
| `CONFLICT:` handling | Correct. Neither report raises one. The registered `ci-job-structure` value fixes "a strategy matrix over os alone" and where jobs land, not the spelling of the matrix values, so the new matrix form needs no registered value changed (see JA-8) |
| `BASELINE-REVIEW:` handling | Correct. The Opus report's three lines stay follow-ons O1 to O3, as revision 4 adjudicated, and O3 is escalated for owner review |
| Fitness gates | Stated inapplicable with the reason: no crate is proposed or consumed |
| Source dates | Reports dated 2026-09-26; network sources read 2026-12-30 and pinned to one `github/docs` commit |
| Consumers | No topic's `acceptance.json` records R09 as a prerequisite, and R09 owns no parameter, so no descendant needs reopening |
| Empirical audit | Bound to the same decision hash; reran all 71 checks; its account is consistent with the decision |
| Declared as not run | The cargo contract tests, `just check` and `scripts/check-research-tree.sh`. Validation item 4 covers the tests |

## Findings

**Blocking findings: none.**

**Non-blocking findings.** Each is tagged with its class. "Repair" marks a change suited to runbook section 7.5.

- **JA-1 (NON-BLOCKING, evidence description; repair).** Item 4 of "What argues against this reversal" says "No workflow, linter or test can see a variable's value". That is true of a linter and a test. It is false of a workflow: the design itself reads the value in `runs-on`. The decision's own snapshot of GitHub's contexts table lists `vars` at `jobs.<job_id>.if`, at `steps.if` and at `steps.run`, and lists `github` beside `vars` at `runs-on`. ADR 0006, the cited source (`A18`), says only that "nothing in CI prevents that", which describes the current workflows and not what is possible. Two controls follow, and the decision considers neither:
  - a step that fails when a protected variable is non-empty, or when the repository is public and an ordinary variable is non-empty;
  - an expression that consults the variable only in a private repository, of the form `${{ github.event.repository.private && vars.RUNNER_UBUNTU || 'ubuntu-latest' }}`.

  As my own check, outside the evidence pack and in a scratch directory, `actionlint` 1.7.12 with the candidate configuration exits 0 on a fixture holding both. That shows both can be written at those keys. It does not show run-time behaviour: `github.event.repository.private` is not shown to be populated for every trigger, and the step detects at the next run and does not prevent. The effect on the decision is that "Nothing enforces" and "Entirely the owner's discipline" describe `main` correctly but read as a limit of the design. This does not move the recommendation. Both controls are refinements inside the adopted pattern and would strengthen it. Suggested repair: change the sentence to "No linter or test can see a variable's value, and no workflow on `main` checks one", and add both controls to "What the implementation phase must validate".

- **JA-2 (NON-BLOCKING, record; for the controller and the owner, not a change to the decision).** The direction that carries the whole recommendation is recorded only as the controller's relayed summary. The decision reports this accurately and cannot cure it. Publicly, ADR 0006 is marked accepted and is merged on `main`, which shows the design was accepted in code. It does not record the owner's reasons for reversing R09. Runbook section 1 says a change to an explicit owner requirement "needs that specific owner disposition". That clause asks for the disposition, not for a place to record it, and the run's manifest carries an authorization reference that states the relay. The gap is in where the owner's words are kept. The decision cannot change that, so it is no finding against the decision under section 7.1. R18's direction was recorded in `docs/planning/p02/owner-decisions.md` before its revision was written. I recommend the same record before or with publication, and that it state three things: whether larger GitHub-hosted runners were considered (revision 4's second condition); that the owner chooses protected variables over fixed labels on protected jobs, knowing the stated reason is unverified; and that the owner accepts P2 resting on settings. This approval covers the decision text. It does not stand in for that record.

- **JA-3 (NON-BLOCKING, wording; repair).** Three sentences give the owner a purpose that `review/OWNER-DIRECTION.md` does not contain: "without an edit to any workflow", the new clause that "comes from the owner's direction", and "the owner's purpose is that one settings change works everywhere". The summary's three bullets state a mechanism and a premise. The purpose text traces to ADR 0006, which is the pull request author's argument. No principle rests on it alone: the summary names the variables, and the cross-repository sentence says "should" and leaves the other templates to the follow-on project. Suggested repair: attribute the purpose to ADR 0006.

- **JA-4 (NON-BLOCKING, wording; repair).** The agreement levels are carried by reference to revision 4, and P1 is silently absent from the must-agree sentence. Suggested repair: one sentence stating that P1 must hold in effect in every public repository of the family, where the variables are unset, and holds in a private repository only by the convention that a variable names a runner of the family in its name.

- **JA-5 (NON-BLOCKING, evidence description; repair).** The protected set bounds where a job runs, not where its inputs were produced. Two flows at `AFTER` cross it. In `docs.yml`, `docs-build` runs on the ordinary variable and uploads the Pages artifact that the protected `docs-deploy` publishes (the empirical audit's EA-3). In `audit-triage.yml`, the protected job `triage` holds a key and reads the logs of failed `weekly-audit` jobs, and those jobs run on the ordinary variable. In a private repository that sets `RUNNER_UBUNTU`, the provider's machine produces both inputs. No protected workflow uses a cache action at `AFTER`, and nothing keeps that so. Recommendation item 2 is scoped to where jobs run, so no claim is false. The limit is undisclosed. Suggested repair: add it as a tenth item under "What argues against this reversal".

- **JA-6 (NON-BLOCKING, wording).** The row for "A2 with fixed labels on protected jobs" leaves out three points. First, `AGENTS.md` at `AFTER` forbids running the provider's migration command, so the reason ADR 0006 gives against fixed labels is a second defence against a prohibited act. Second, a rewritten fixed label shows in a diff and to a guard, while a set variable shows nowhere. Third, the protected variables must stay unset in every repository, so a protected expression equals a fixed label in every permitted state. The two forms differ only in a forbidden state, where the fixed label is safer, and under the migration command, where the claim is unverified. The verdict in the row is the owner's to make (JA-2).

- **JA-7 (NON-BLOCKING, wording; repair).** Two gaps concern the first `re-verify:` trigger. On the last recorded observation it is already true: the Python template was public with runner variables set. The decision reports that state in item 3 and under D1 but does not connect it to the trigger, so the controller's first trigger check after publication would fire. Separately, a private repository that has set a variable and later becomes public meets the trigger with nobody setting anything. The decision does not name that path, although `codeql.yml` at `AFTER` already carries a `public` trigger. Suggested repair: one sentence for each beside "Residual risk to P2", or complete validation item 2 before publication.

- **JA-8 (NON-BLOCKING, wording; repair).** The matrix forms test `matrix.os == 'macos'`, so they depend on matrix values that are family names. At `BEFORE` the values were labels and `runs-on` was the bare `${{ matrix.os }}` (`B02`). `AFTER` changed the `plan` job's `check_matrix` output to `ubuntu` and `macos`, and `tests/workflows_contract.rs` pins it. With label values the macOS leg would resolve to the Ubuntu default, and macOS coverage could be lost without a failure. The decision never states the dependency, and the Opus report's corrected form used `matrix.os == 'macos-latest'`. The run record supports the adopted form. Suggested repair: state the dependency in recommendation item 1, and add the registry phrase "substituting the matrix os expression into runs-on" to validation item 7.

- **JA-9 (NON-BLOCKING, evidence description; repair).** The reference-implementation bullet that cites a private repository of the same owner has no evidence tag and cannot be checked. The prompt's `## Out of scope` says of the owner's other Rust repositories: "do not look for or cite it". If that repository is a Rust repository, the bullet is out of scope; the decision does not say. Nothing rests on the bullet. Suggested repair: delete it.

- **JA-10 (NON-BLOCKING, wording).** "No job on an ordinary variable may request an identity token" reads as a rule. It is an observation of four jobs, and `A16` shows the guard does not enforce it. "Requests" would be exact.

- **JA-11 (NON-BLOCKING, wording).** Accepted decisions of other items carry fixtures with fixed `runs-on` labels. No rule reaches them, because no item consumes R09. One sentence saying that the adopted forms replace fixed labels in those fixtures at implementation would prevent a misreading.

- **JA-12 (observation).** The independence limits listed at the top of this file. They are recorded policy and no fault of the decision.

**Question 5: the empirical audit's observations, re-judged.** None deserves a blocking grade. Two deserve more weight than they were given.

| Observation | Its grade there | My judgment |
|---|---|---|
| EA-1: three unpinned publishing jobs in two workflows, not two; one is pinned by a count, not by name | Non-blocking, wording | Agree. Confirmed in `tests/workflows_contract.rs` and `tests/release_contract.rs` |
| EA-2: the guard at `AFTER` misses `toJSON(secrets)` and a job written as a flow mapping | Non-blocking, evidence description | Agree on the grade; more weight. The guard's pattern requires `runs-on` to begin its line. It follows that the "—" in the enforcement table's "Not enforced" column and "accepts only the six expressions" in recommendation item 5 are each too strong. No job at `AFTER` is a flow mapping, so the tree is unaffected. Repair with JA-5 |
| EA-3: `docs-build` produces what `docs-deploy` publishes | Non-blocking, evidence description | Agree on the grade; more weight. It is one instance of a wider limit: see JA-5 |
| EA-4: the `ubuntu-slim` search is incomplete | Non-blocking, wording | Agree. Neither extra mention is an owner authorisation |
| EA-5: "no setting could move a public repository's jobs" has no evidence tag | Non-blocking, wording | Agree. Any error here weakens the case against the adopted design, so it cannot inflate the recommendation |
| EA-6: the API now lists more runs | Observation, drift | Agree. Runbook section 7.7 says drift is disclosed, never re-rounded |

## Assessment

Revision 5 is an honest record of a decision the evidence did not make. It says that both engines recommended against the design, that no condition revision 4 set was met, that the direction is relayed, that the code was merged before the audits, and that fork safety now rests on settings nobody has read. It argues the case against itself in nine numbered items and concedes that one rejected alternative is safer. It claims only that the design works in this repository with the variables unset, and 71 rerun checks and 37 observed jobs support that claim.

The reversal is legitimate under the runbook on carried-forward reports. The spec's reversal rule and runbook sections 4 and 5 call for a new dated entry and fresh audits, and nothing in them calls for new research. R18 set the procedural precedent, although its reports were split where R09's both recommend against. Every claim the recommendation needs is supported by a carried report, by a check executed for this revision, or by the owner's premise, or is declared unproven with the run that would prove it.

No finding moves the recommendation. The most useful one, JA-1, cuts in the design's favour: the decision calls the settings risk unenforceable, and two cheap controls could turn part of it back into a mechanical check. The implementation phase should try them before anyone concludes that P2 must rest on discipline alone.

Two things should happen before or with publication, and neither is a change this audit requires of the decision. The owner's direction should be recorded in `docs/planning/p02/owner-decisions.md`, with the three confirmations listed in JA-2. The seven suggested repairs (JA-1, JA-3, JA-4, JA-5 with EA-2, JA-7, JA-8 and the deletion in JA-9) are clause-level and can be applied by the controller under runbook section 7.5.

## Controller adjudication (2026-12-30, runbook sections 7.5 and 7.6)

Added by the controller (`controller-opus-r09-reversal-2026-12-29`), not by the auditor. Everything above this heading is the auditor's text, unchanged except for the hash on the `decision-sha256` line.

- **Disposition.** The file verdict was approve with no unresolved findings, and it stays so. No verdict, finding or recommendation text was changed.
- **Re-binding.** The hash moved from `3c5a74815c138e5f5f176bec3e1ac2c26d9fd697121e5b1cba3ee0952316d389` to `2c3ebfa4485c406abd51051271e16cbd2c16f36fd174f4e36ab86731de350fd6`. The first is the decision this auditor read. The auditor did not read the repaired bytes; the approval transfers under section 7.5.
- **Authority.** The owner approved these wording repairs in a question dialog on 2026-12-30, relayed to the controller by the session that launched it.
- **Verification.** The pre-repair bytes are in `review/R09-r5-prerepair.md`. A script applied each clause below, matching each find text exactly once above the `Supersedes` heading. Undoing the clauses reproduces the pre-repair bytes, and the preserved revision 4 is unchanged.
- **Findings of this audit.** JA-1, JA-3, JA-5, JA-7 and JA-9 are repaired. JA-4, JA-6, JA-8, JA-10 and JA-11 stay open as non-blocking wording, and JA-12 is an observation. JA-2 is answered outside the decision, by section 14 of `docs/planning/p02/owner-decisions.md`. That record says the owner accepts fork safety depending on unset variables and accepts the reversal although larger GitHub-hosted runners were not evaluated. It gives no reason for choosing protected variables over fixed labels.
- **Now superseded in this file.** The case against the reversal has ten numbered items, not nine. The empirical audit's file hash quoted above is its hash before re-binding.
- **Left as written in the decision.** It still says the owner's words are not yet recorded. That was true when it was written, and correcting it was not among the approved repairs.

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
