# 2026-12-30 — R09 — self-hosted-runner-indirection (bundle, Focused) — decision (revision 5)

Actor `synth-fable-2026-12-30T065922Z-358f5e0a1424-r5`, model `claude-fable-5-2`. This is a fresh synthesis context: the actor produced none of R09's raw reports, earlier decisions or audits. Item kind `bundle`, effort tier `focused` (two engines), run `2026-12-30T065922Z-358f5e0a1424`.

**This revision reverses a published decision.** Revision 4 (dated 2026-09-26, published 2026-09-27) told `rs-launch-blueprint` to write fixed GitHub-hosted runner labels, and to reject runner labels read from repository variables. The owner has since directed the opposite. This revision adopts the variable design, states what the evidence does and does not support, and lists what argues against it. Revision 4 is preserved byte for byte in the final section of this file.

**Terms used throughout.**

- A *runner label* is the value of a job's `runs-on`. It selects the machine the job runs on. `ubuntu-latest` and `macos-latest` are labels of runners that GitHub hosts.
- A *repository variable* is a named plain-text setting of a repository, read in a workflow as `vars.NAME`.
- `BEFORE` is commit `2e59ff78`, where this run started. `AFTER` is commit `adfeef6a`, the merge of pull request 73 into `main`.
- Tags such as `L10`, `B09`, `A12`, `R04` and `S11` name checks in the three scripts under `review/evidence/`. `## Empirical check` gives the commands.

Fitness gates 1–6 are inapplicable: no crate is proposed or consumed.

## Decision

**Status.** This decision is a proposal validated in the implementation phase (owner ruling of 2026-09-10, carried from revision 4). The implementation is already ahead of this record:

- When this run started, `main` was `BEFORE`. It had fixed labels and a contract test that forbids `vars.RUNNER_` (`B02`, `B03`, `B07`).
- Pull request 73 was merged as `AFTER` at 2026-12-30T07:22:32Z, while this revision was being written (`G01`, `R02`). The brief for this revision described the pull request as unmerged. That was true at the start of the run and stopped being true during it.
- `main` therefore implements the design below, while the published R09 is still revision 4, which rejects it. The merge changed no file under `research/`, `docs/port/` or `docs/planning/`. It records the departure as `OVERRIDE (OV-22)` in `docs/adr/0006-runner-labels-from-repository-variables.md` (`A18`).

This revision does not ratify that merge. It tests the design against the evidence. "What argues against this reversal" below applies whether or not the code is merged.

**What changed since revision 4.** No new evidence prompted the reversal. The owner gave a direction on a new premise: the owner now pays for a third-party runner provider in private repositories. The public templates leave every runner variable unset. The source is `review/OWNER-DIRECTION.md`, the controller's relayed summary. The purpose, that a repository changes provider through its settings without an edit to any workflow, is stated by ADR 0006 and not by that summary. The owner's own words are not yet recorded in `docs/planning/p02/owner-decisions.md`.

This is **not a fired trigger.** Revision 4 named three conditions for adopting its runner-up, and none is recorded as met:

| Condition in revision 4 | Recorded state |
|---|---|
| The owner funds faster runners for this repository | Not met: the funding is for private repositories |
| Larger GitHub-hosted runners are considered and ruled out first | No record found in this repository |
| The owner accepts self-hosted-class runners for pull requests from forks | Not met, and not asked for: public repositories leave the variables unset |

**What the two raw reports say.** Both date from 2026-09-26 and are carried forward byte for byte (`review/CARRIED-FROM.md`). Both recommend **against** this design and rank it runner-up:

- `raw/muse.md:366-374` gives the winning condition as an owner-run fleet "for the template's own repo", with larger GitHub-hosted runners "ruled out first".
- `raw/opus.md:215-217` says the case would change if the owner funded faster runners "for the template repository itself" and accepted self-hosted-class execution of fork pull requests, or made the repository private.

Neither condition describes today. The reports cover the variable mechanism, its lint behaviour and its cost. They do not cover three things this revision depends on:

- the split between ordinary and protected variables, which is in neither report;
- the private-repository premise;
- this repository's workflows, which did not exist on 2026-09-26.

**Recommendation: the pattern `variable-selected runners, hosted defaults, unset protected set`.**

1. Every job's `runs-on` is an exact expression that names a repository variable and a GitHub-hosted default label. The default applies when the variable is unset. The design needs four forms:

   ```text
   ordinary   ${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
   ordinary   ${{ matrix.os == 'macos' && (vars.RUNNER_MACOS || 'macos-latest') || vars.RUNNER_UBUNTU || 'ubuntu-latest' }}
   protected  ${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}
   protected  ${{ matrix.os == 'macos' && (vars.RUNNER_PROTECTED_MACOS || 'macos-latest') || vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}
   ```

   `main` carries two more forms, which default small jobs to `ubuntu-slim`: `${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}` and `${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-slim' }}`. This decision records those two and does not adopt them. `ubuntu-slim` is outside the registered `target-os-matrix`, it entered `main` before this reversal, and nothing here authorises it (see `## Parameters`).

2. A job that can receive a configured secret, or that publishes, uses a protected expression. `RUNNER_PROTECTED_UBUNTU` and `RUNNER_PROTECTED_MACOS` stay unset in every repository, so those jobs stay on GitHub-hosted runners.
3. A public repository, this template included, leaves all four variables unset. A private repository that wants another provider sets `RUNNER_UBUNTU` or `RUNNER_MACOS` on that one repository, never on the organization.
4. `.github/actionlint.yaml` lists under `config-variables` every `vars.*` name that any workflow reads: ten names today. It has no `self-hosted-runner` key. It keeps one `paths:` entry for each workflow that invokes `actions/create-github-app-token@`: two files today.
5. A label guard beside `actionlint` is part of the design, not an extra. `actionlint` cannot see a misspelled default label or a missing default (`L10`, `L13`). The guard on `main` accepts only the six expressions listed above, plus a fixed label in one named file, and rejects an ordinary expression in any workflow that names a configured secret.

`review/evidence/actionlint.candidate.yml` holds a complete `.github/actionlint.yaml` of this shape. It has the same ten names and the same two `paths:` entries as the file on `main` at `AFTER` (`A03`, `A07`), and it lints both trees clean (`B10`, `A06`). In outline, with the `paths:` values abbreviated:

```text
config-variables:
  - RUNNER_UBUNTU
  - RUNNER_MACOS
  - RUNNER_PROTECTED_UBUNTU      # leave unset in every repository
  - RUNNER_PROTECTED_MACOS       # leave unset in every repository
  - ANTHROPIC_FEDERATION_RULE_ID
  - ANTHROPIC_ORGANIZATION_ID
  - ANTHROPIC_SERVICE_ACCOUNT_ID
  - CI_PR_MODE
  - CI_PR_OS_MATRIX
  - CRATES_IO_TRUSTED_PUBLISHING
paths:
  .github/workflows/release-please.yml: {ignore: [two stale-metadata messages]}
  .github/workflows/release.yml: {ignore: [the same two messages]}
```

**Ledger rows this decision settles: F031, F056, F057, F058** (`docs/port/COMMONALITY.md`). The verdict column stays `DIVERGENT` for all four. Each row now resolves as follows:

| Row | Revision 4 | Revision 5 |
|---|---|---|
| F031, runner selection through repository variables | rs does not adopt | rs adopts, with a protected set that stays unset |
| F056, `self-hosted-runner.labels` in `actionlint.yaml` | absent | absent, unchanged. Labels reach `runs-on` only inside expressions, where that block does nothing (`L15`–`L17`) |
| F057, `config-variables` in `actionlint.yaml` | absent | present: every `vars.*` name any workflow reads, ten today (`A03`) |
| F058, suppression scope for `create-github-app-token` | one `paths:` entry per invoking workflow; one file | the same rule; two files today, `release-please.yml` and `release.yml` (`A07`) |

No `BASELINE-REVIEW:` finding is raised. Revision 4's three follow-ons for the Python and TypeScript templates stand. One of them, O3, now bears on this decision and is item 3 below.

**What argues against this reversal.** None of these stops the design from working in this repository. Each is a cost or a risk the owner accepts by directing it.

1. **Both engines recommended against it, and no surveyed project uses it.** Neither survey found a runner label read from `vars`: 0 of 7 Rust projects (`raw/muse.md:31`) and 0 of 12 (`raw/opus.md:211`). The only new input is the owner's premise.
2. **No recorded condition was met.** In particular, nothing records that larger GitHub-hosted runners were considered for the private repositories before a third-party provider.
3. **Fork safety now rests on settings discipline, and the last recorded observation of that discipline was negative.** Under fixed labels, no setting could move a public repository's jobs. Under this design, one variable set on a public repository, or on the organization, moves every ordinary job. The Opus leg's live read on 2026-09-26 found the Python template, which is public, with `RUNNER_*` variables set to third-party labels (revision 4, follow-on O3). That state was not re-read here.
4. **Nothing enforces "stays unset".** No linter or test can see a variable's value, and no workflow on `main` checks one. ADR 0006 says so itself: someone could set a `RUNNER_PROTECTED_*` variable to a third party and "nothing in CI prevents that" (`A18`). A fixed label on the protected jobs would be immune to that mistake. ADR 0006 rejects fixed labels there because a provider's migration command rewrites fixed labels and leaves expressions alone. That is the pull request author's claim and was not verified here.
5. **Lint coverage is lost.** A misspelled variable value is invisible to every check (`L12`). ADR 0006 says the job then waits for a runner that does not exist; that was not run here. A misspelled default label and a missing default pass `actionlint` (`L10`, `L13`). Only a repository-specific guard catches them, and every generated repository must keep that guard.
6. **"Jobs that publish" has no mechanical detector.** The guard recognises a protected job only by a configured secret in the same workflow file. Three existing publishing jobs in two workflows fall outside that rule: `docs-deploy`, `publish-version` and `promote-latest`. Rust tests pin `docs-deploy` by name and the other two by a count over `publish-container.yml` (`A14`, `A15`, `A17`). A new workflow that publishes with an identity token and no configured secret passes the guard on an ordinary variable (`A16`).
7. **"Keys" leaves out the built-in token.** The guard exempts `GITHUB_TOKEN`. Four jobs on an ordinary variable declare one write scope each for that token: `security-events`, `issues`, and `pull-requests` twice (`A19`). In a private repository that sets `RUNNER_UBUNTU`, those jobs and their tokens run on the provider. No job on an ordinary variable may request an identity token: `id-token: write` is declared on four jobs, all protected (`A19`).
8. **The public template gains nothing itself.** All four variables stay unset here. The template carries an expression on 50 of its 51 `runs-on` lines (`A02`) so that private copies can differ by settings alone. Every public repository generated from it carries the same cost.
9. **The record trails the code.** The implementation was merged before this reversal was audited, and the direction is so far recorded only as a relayed summary.
10. **The protected set bounds where a job runs, not where its inputs were produced.** Two flows at `AFTER` cross it. In `docs.yml`, `docs-build` runs on the ordinary variable and uploads the Pages artifact that the protected `docs-deploy` publishes. In `audit-triage.yml`, the protected job `triage` holds a key and reads the logs of failed `weekly-audit` jobs, which run on the ordinary variable. Where these jobs run in a private repository that sets `RUNNER_UBUNTU`, the provider's machine produces both inputs.

### Principles and implementation

**Shared requirement.** CI runner selection that keeps every required check meaningful on any copy of the template, keeps untrusted and key-holding work on GitHub-hosted runners, and lets a private repository change provider without an edit to a workflow. The last clause is new in this revision and comes from ADR 0006.

The five principles are revision 4's. The third column is what changed.

| # | Principle | How it holds under this design | Evidence and limit |
|---|---|---|---|
| P1 | Every job resolves to a runner in the owner-fixed OS families | **By default only.** The four forms this decision needs default to `ubuntu-latest` and `macos-latest`. A set variable can name any label | `A02`. Nine lines on `main` default to `ubuntu-slim`, which this decision does not adopt: see `## Parameters` |
| P2 | Pull-request code from forks of a public repository runs only on GitHub-hosted runners | **By settings discipline, no longer by construction.** It holds while `RUNNER_UBUNTU` and `RUNNER_MACOS` resolve to nothing in every public repository | All 37 recorded jobs that ran did so in the runner group `GitHub Actions` (`R01`, `R02`). See "Residual risk to P2" |
| P3 | The lint configuration declares exactly what the workflows use | **By construction of the list.** `config-variables` equals the set of names read, and there is no inert labels block | `A03`, `A04`, `L15` |
| P4 | A known false positive is suppressed per file and per message, with a removal trigger | **Unchanged.** The `paths:` entries equal the files that invoke the action | `A07`, `L18`–`L21` |
| P5 | A repository generated from the template works with no repository configuration | **By construction for repository variables.** They are not copied into a generated repository (`raw/opus.md:178`), so every job takes its default. An organization-level variable would still reach a repository generated into that organization | `S02`; defaults observed in `R01`–`R04` |

**What must agree, and what may vary.** P2 and P5 must hold as outcomes in every public repository of the family. P3 and P4 are properties of each repository's lint file. The names and the expressions should be identical across repositories, because the purpose in ADR 0006 is that a provider change is a setting and not a workflow edit. The `paths:` entries and the other variable names vary with each repository's workflows. The Python template already uses the ordinary half of this mechanism and the TypeScript template uses fixed labels (revision 4 and both raw reports; neither repository was re-read). Bringing them into line remains the follow-on project's call.

**Alternatives compared.**

| Alternative | Fork safety (P2) | Provider change in a private repository | Verdict |
|---|---|---|---|
| A1, fixed labels (revision 4) | By construction | Edit about ten workflows, their tests and the docs, and the same again to return (ADR 0006) | Superseded by the owner's direction. Still the stronger design for a repository that will never leave GitHub-hosted runners |
| **A2 with a protected set (this revision)** | By settings discipline | One variable per OS family; key-holding and publishing jobs do not move | **Adopted** |
| A2 without a protected set (the Python template's shape) | By settings discipline | One variable moves every job, including those that hold keys | Rejected: no boundary around keys |
| A2 with fixed labels on protected jobs | By settings discipline for ordinary jobs; by construction for protected jobs | As adopted | Not chosen. It is safer against a settings mistake (item 4 above). The direction names the variable form, and the reason given against this alternative is unverified |
| A3 to A6 (identity guard, larger or vendor labels as literals, self-hosted) | As scored in revision 4 | Not applicable | Unchanged from revision 4 |

**What enforces each rule.**

| Rule | Enforced by | Not enforced |
|---|---|---|
| Only the listed expressions appear | Label guard: `scripts/check_runner_labels.py` on `main`, exit 0 on the tree and exit 1 on a misspelled default, a missing default and a misspelled variable name (`A11`, `A12`, `A20`) | `actionlint` alone accepts any expression (`L10`, `L12`, `L13`) |
| A variable name is spelled correctly | `actionlint` with `config-variables` (`L08`, `A09`) | Without the list the misspelling passes and the job silently takes its default (`L09`, `A10`) |
| A workflow that names a configured secret uses protected expressions only | Label guard (`A13`); true of all nine such workflows (`A14`) | — |
| A job that publishes without a configured secret uses a protected expression | Three jobs: `docs-deploy` pinned by name in `tests/workflows_contract.rs`, and both jobs of `publish-container.yml` pinned by count in `tests/release_contract.rs` (`A17`; the text was read, the tests were not run) | A new job of this kind is unpinned until someone adds it by name (`A15`, `A16`) |
| A protected variable stays unset; a public repository sets nothing | Nothing in the repository | Entirely the owner's discipline |

**Lint coverage, before and after.** Revision 4 measured these on fixtures as `A2`, `A6a`, `A11` and `A11b`. Those four names are revision 4's own checks: they are neither this revision's `A` checks nor the alternative A2. This revision re-measures them on fixtures and on the real trees.

| Mistake | Fixed labels | This design, `actionlint` with the list | This design, with the label guard |
|---|---|---|---|
| Misspelled label | Caught (`L11`) | **Not caught** when it is the default (`L10`) | Caught (`A12`) |
| Misspelled variable name | Cannot occur | Caught (`L08`, `A09`) | Caught (`A20`) |
| Variable with no default | Cannot occur | **Not caught** (`L13`) | Caught (`A20`) |
| Misspelled variable value | Cannot occur | **Cannot be seen** (`L12`) | **Cannot be seen** |
| A variable read by any workflow but missing from the list | Cannot occur | Fails the lint for the whole repository (`L06`, `B09`, `A08`) | — |

The last row is the cost of the list. It is one list for all workflows, so the six names that have nothing to do with runners must be on it too, and a new workflow that reads a new variable fails until its name is added.

**What an unset variable does.** GitHub's documentation says an unset configuration variable reads as an empty string (`S02`), that an empty string is falsy (`S05`), and that `vars` is available in `runs-on` (`S03`, `S04`). It does not say what value `||` yields (`S06`). That step rests on observation instead. The record holds 39 jobs: 18 at the head of pull request 73 and 21 on `main` at `AFTER`. One of them is the fixed-label job in `difftree-pr-comment.yml`. Each of the other 38 was given a label that its workflow writes as a default inside an expression (`R03`). The 37 jobs that ran did so in the runner group `GitHub Actions`. The other 2 were skipped: the record shows their default label and no runner (`R01`, `R02`). Three of the jobs that ran sit behind a protected variable (`R04`). These records cover `pull_request` runs from a branch of the same repository and `push` runs, at one moment. They do not show that the variables are unset: nobody read them, and a variable set to its own default would look the same.

**Residual risk to P2.**

- A repository-level or organization-level `RUNNER_UBUNTU` or `RUNNER_MACOS` that reaches a public repository moves its ordinary jobs. A repository-level value overrides an organization-level one (`S07`), so the organization level is the wider hazard: one value would reach every repository in its scope, public templates included.
- GitHub recommends self-hosted runners for private repositories only, and says they should almost never be used for public ones (`S08`, `S09`). Revision 4 and both raw reports treat a third-party provider's runners as belonging to that class.
- The claim this revision can support is narrow: with the variables unset, the committed expressions resolve to GitHub-hosted labels. It does not claim that fork code cannot reach another runner. A fork can propose changes to the workflows themselves (`S10`), so under any design the real bound is whether a runner of that class is registered where a public repository can reach it. That was not checkable here.
- On the last recorded observation, the first `re-verify:` trigger below is already true: a read on 2026-09-26 found the Python template public with `RUNNER_*` variables set (item 3 above).
- A private repository that has set a variable and later becomes public meets the same trigger with nobody setting anything.
- **Gap G1, carried from revision 4 and still unproven:** whether `vars` is populated in a `pull_request` run that comes from a fork. The eleven documentation sources snapshotted here are silent, and no wider search of GitHub's documentation is recorded. The three variables pages, the `vars` example and the `vars` section of the contexts page never mention forks (`S11`), and the rule about forks names secrets only (`S12`, `S13`). The rule for secrets must not be read across to variables. G1 does not affect this template while its variables are unset, because the outcome is the default either way. It decides how bad a mistakenly set variable on a public repository would be. One run would prove it: open a pull request from a fork against a repository that has a runner variable set, and read the labels its jobs were given.

**Acceptance criteria.**

| # | Criterion | State |
|---|---|---|
| AC1 | With no runner variable set, every job is given a GitHub-hosted label | Observed for 38 jobs in 10 of the 21 workflows that carry an expression (`R01`–`R04`). The other 11 have no recorded run with these expressions |
| AC2 | `actionlint` exits 0 on the tree with the adopted configuration, and exits 1 on a misspelled variable name | `A05`, `A06`, `A09` |
| AC3 | The label guard exits 0 on the tree, and exits 1 on a misspelled default and on an ordinary expression beside a configured secret | `A11`–`A13` |
| AC4 | Every job that can receive a configured secret or that publishes uses a protected expression | `A14`, plus `A17` by text |
| AC5 | No public repository of the family, and not the organization, has any of the four variables set | **Not verified.** It needs a read of repository and organization settings |
| AC6 | The `paths:` entries equal the workflows that invoke `create-github-app-token` | `A07` |

**Reference implementations.**

- `main` at `AFTER`. Of its 51 `runs-on` values, 50 are one of the six expressions listed above: 41 in the four needed forms and 9 in the two `ubuntu-slim` forms. The exception is a literal `ubuntu-latest` in `difftree-pr-comment.yml`, which ADR 0006 describes as an unmodified copy of a shared file (`A02`).
- The Python template uses the ordinary half (carried from revision 4 and the raw reports).
- GitHub's own example of the `vars` context sets `runs-on: ${{ vars.RUNNER }}` (`S03`).

**The prompt's five questions, as they now stand.**

1. *Does the TypeScript template's rationale against a third-party provider on a public template apply to rs?* Yes, and this design is meant to keep its outcome: public templates leave the variables unset, so they are not meant to run on the provider. That is unverified as a setting (AC5). All 37 recorded jobs that ran here did so in the runner group `GitHub Actions`. What is reversed is the mechanism that rationale rejected.
2. *Does `actionlint.yaml` shrink to zero entries for F056 and F057?* For F056, yes. For F057, no: the list has ten names, four of them runner names.
3. *What must agree across the three templates?* P2 and P5 as outcomes. Revision 4 found the argument independent of language. Whether the Python and TypeScript templates follow this direction is the follow-on project's call; neither was re-read.
4. *The idiomatic shape if the indirection is adopted.* The shape above. It differs from revision 4's sketch in two ways: the protected names, and the three variables the workflows read today that postdate the raw reports.
5. *F058 scope.* The census rule, unchanged.

**Confidence.** High that the design works as described in this repository with the variables unset: it is merged, linted and observed. High for the lint and guard measurements. Low for every statement about settings, because none was read. The decision to adopt is the owner's; the evidence neither requires it nor forbids it.

re-verify: when any RUNNER_UBUNTU, RUNNER_MACOS or RUNNER_PROTECTED variable is set on a public repository of the family or on the organization; when a workflow gains a job that publishes or receives a key; when actionlint releases a version after 1.7.12; or when GitHub documents how the vars context behaves in runs from forks

## Parameters

- assumes msrv-policy = stable minus 2 minor versions, raised only in a minor release, declared as rust-version in Cargo.toml and tested in CI
- assumes rust-edition = 2024
- assumes target-os-matrix = ubuntu-latest, macos-latest
- assumes license = MIT OR Apache-2.0
- owns: none

Each `assumes` line is the registry value from `inputs/PARAMETERS.md`, written by script. That file is byte-identical to the live `docs/port/PARAMETERS.md`. This item owns no parameter. Its outputs are the four ledger resolutions above.

**No `CONFLICT:` line is raised.** Neither raw report raises one. The four forms this decision needs default to `ubuntu-latest` and `macos-latest`, so the recommendation needs no registered value changed. Two points of friction with registered values are recorded here, so that nobody mistakes silence for agreement:

- **`target-os-matrix` and `ubuntu-slim`.** The registered value is `ubuntu-latest, macos-latest`. `main` defaults nine `runs-on` lines to `ubuntu-slim`: as fixed labels at `BEFORE` (`B02`) and inside expressions at `AFTER` (`A02`). That departure predates the reversal and is not caused by it. This decision does not adopt it. The Opus leg judged that `ubuntu-slim` "would need the fixed parameter changed" (`raw/opus.md:183`), and no owner record authorising it was found, other than one sentence in ADR 0006. It needs its own owner decision: either the registry admits `ubuntu-slim`, or those nine lines return to `ubuntu-latest`. A variable set in a private repository can also name a label outside the registered pair. That is the purpose of the design, and it is outside this template's own matrix.
- **`ci-job-structure`, owned by R11.** R09 does not consume it: the prompt's `- consumes:` line is empty and names R11 only as related. R11's value places several jobs "on ubuntu-latest". Under this design that phrase means "defaults to `ubuntu-latest`". With the variables unset, the jobs land where R11 says, apart from the `ubuntu-slim` jobs above. R11's decision and acceptance hashes match this run's `inputs/prerequisites.json`. R11 is now at revision 8.

## Empirical check

**Host and toolchain, every version read from the tool.** macOS 27.2.1 on `arm64` (`Darwin 27.2.0 arm64`). `actionlint` 1.7.12, the same version revision 4 used. `shellcheck` 0.11.0. `bash` 5.3.20 for the logged runs, and the system `/bin/bash` 3.2.57 for one rerun. `python3` 3.15.3. `git` 2.54.0.

**Working directory.** The repository root of a worktree checked out at `BEFORE` on branch `docs/reverse-r09-runner-decision`. The scripts do not depend on the working directory: each finds its inputs from its own location, and `r09r5-repo.sh` finds the repository with `git rev-parse --show-toplevel`.

**Commands, from the repository root.** `E` stands for `research/runs/R09/2026-12-30T065922Z-358f5e0a1424/review/evidence`.

| Command | Exit | Checks | Log |
|---|---|---|---|
| `bash E/r09r5-lint.sh` | 0 | 21 PASS, 0 FAIL | `E/r09r5-lint.log` |
| `bash E/r09r5-repo.sh` | 0 | 37 PASS, 0 FAIL | `E/r09r5-repo.log` |
| `bash E/r09r5-sources.sh` | 0 | 13 PASS, 0 FAIL | `E/r09r5-sources.log` |
| `shellcheck E/r09r5-lint.sh E/r09r5-repo.sh E/r09r5-sources.sh` | 0 | no findings | — |

That is 71 checks. Every check asserts on content and can fail. No check uses the network, a credential, or any file under `inputs/`, `raw/` or the published topic directory.

| Script | What it measures |
|---|---|
| `r09r5-lint.sh` | `actionlint` on fixtures: the six expressions found on `main` lint clean (`L03`–`L05`); the list is global (`L06`, `L07`); what is and is not caught (`L08`–`L14`); the labels block acts on literal labels only (`L15`–`L17`); the two `create-github-app-token` false positives and their per-file suppression (`L18`–`L21`) |
| `r09r5-repo.sh` | This repository at three pinned commits, read with `git archive`: the commits (`G01`–`G03`); the tree at `BEFORE` (`B01`–`B10`); the tree at `AFTER`, with planted mistakes (`A01`–`A20`); and the runner labels that recorded jobs were given (`R01`–`R04`) |
| `r09r5-sources.sh` | Snapshots of GitHub's documentation: an unset variable, the expression, precedence, GitHub's position on self-hosted runners, and silence on forks (`S01`–`S13`) |

The scripts and their logs call the six expressions on `main` "adopted". They mean adopted on `main`. This decision adopts four of them and records the other two (item 1 of the recommendation).

**Reruns.** Each script was run to produce its log, run again under `bash` 5.3.20 from the repository root, and run a third time under `/bin/bash` 3.2.57 from a different working directory. Each rerun was compared with its log by `diff`, and all six comparisons were empty. Nothing varies between runs. The logs hold no date, no path outside the repository, and no host detail except the line `INFO: actionlint 1.7.12`. A different `actionlint` version would fail `L01` and could change the findings quoted in the logs.

**Sources read over the network, outside the pass/fail checks.** All were read without credentials on 2026-12-30 (UTC). `E/snapshots/PROVENANCE.md` gives each address, and `E/SHA256SUMS` guards each file (`S01`).

- Eleven Markdown sources of GitHub's documentation, from `github/docs` at commit `4810584f`.
- Two extracts of the GitHub REST API for this public repository: the workflow runs and jobs at the head of pull request 73, and those on `main` at `AFTER`.

**One-off commands, run from the repository root.**

| Command | Result |
|---|---|
| `git diff --name-only 2e59ff78 adfeef6a -- research docs/port docs/planning` | exit 0, no output: the merge changed nothing there |
| `cmp research/runs/R09/2026-12-30T065922Z-358f5e0a1424/inputs/PARAMETERS.md docs/port/PARAMETERS.md` | exit 0: identical |
| `python3 -B`, calling `check_history` from `scripts/research_runner.py` with the published `DECISION.md` and this file's bytes | returned without raising. With the final 100 bytes of this file removed, it raised, as it should |
| `python3 -B`, calling `reverify_of` from `scripts/research_package.py` on this file | returned the trigger text of the `re-verify:` line |
| `python3 -B`, calling `_validate_decision_text` from `scripts/research_validation.py` on this file, with that trigger text as the expected value | reported no error |

**Not run.** The Rust contract tests (`cargo test`), `just check`, and `scripts/check-research-tree.sh`, which revision 4 records as taking the publication lock. No GitHub Actions job was started for this revision.

**What no check here establishes.**

- Whether any runner variable is set on this repository, on another repository of the family, or on the organization.
- Gap G1.
- That a job runs on the third-party provider when a variable is set, or that protected jobs stay on GitHub-hosted runners in a repository that sets one.
- The label that jobs of the 11 workflows with no recorded run will be given. They include `release.yml`, `publish.yml` and `publish-container.yml`.
- Anything about the Python or TypeScript templates today.

## Engines

- muse `raw/muse.md`: 1,082 lines, sha256 `ff66a8232b452fb1cc5fdef273312982ef6f14e8cb2af0c77ef9ca5ac114100b`. Family Meta. It stands in for Codex under the `engine_overrides` entry of `research/EXECUTION.json`.
- opus `raw/opus.md`: 952 lines, sha256 `287f51a9c3db69da9362bc4c61a19851913d9e45eae4284b69f4dd0044a3346f`. Family Anthropic. It self-reports `claude-opus-5-5`.

**Each engine's position.** Both recommend fixed labels and rank the variable design runner-up. Neither was asked about the owner's new premise, and neither describes a protected set. This revision does not claim either engine supports the reversal.

**Provenance of the carried reports.**

- The Opus report records the prompt hash `a06202eb…`. This run's prompt hash is `f112cb8d…`. The two prompt texts differ in two lines, both about the engine list: `- engines: codex, opus` became `- engines: muse, opus`, and one sentence about that substitution was added. The questions are identical.
- The Muse report read R11 at decision hash `410e88e5…`. R11 is now revision 8, hash `2018fcdb…`. Nothing this revision takes from the Muse report depends on R11's text.

**Revision 4's six disagreements, and what the reversal does to each.**

| # | Disagreement | Revision 4 | Now |
|---|---|---|---|
| D1 | `BASELINE-REVIEW:` lines: none (Muse) or three (Opus) | None raised for rs; three follow-ons O1 to O3 for the other templates | Unchanged. O3, the Python template's set variables, now contradicts the stated policy for public templates and needs an owner review |
| D2 | Does the variable design need a labels block? | No: the block does nothing under expressions | Unchanged: no labels block. Re-measured (`L15`–`L17`) |
| D3 | What `config-variables` holds | Five names: two runner names and three read by the review workflows | The same rule, every name read, now gives ten: two protected names and three names that postdate the reports (`A03`) |
| D4 | A comment documenting the escape hatch | One line, narrowed | Moot: the escape hatch is now the mechanism, documented in ADR 0006 and `AGENTS.md` |
| D5 | Is `ci-job-structure` an `assumes` line? | No | Unchanged; see `## Parameters` |
| D6 | Larger GitHub-hosted runners as the first speed lever | Outside the fixed matrix | A variable can hold a larger GitHub-hosted label as easily as a third-party one, so this is no longer a design question. No record shows it was considered for the private repositories |

**ADR 0006's account of revision 4.** The ADR says R09 "judged that the indirection bought nothing, because every repository would run on GitHub anyway". Revision 4's case also rested on fork safety and on lint coverage. The ADR's risk section covers both a mistyped value and a protected variable being set, so nothing is hidden, but its summary of the earlier decision is partial.

**Gaps.**

- G1, described under "Residual risk to P2". Unproven.
- The state of every runner variable in the family and in the organization. Unread.
- Whether the provider's migration command behaves as ADR 0006 says. Unverified.
- The owner's own words for this direction. Not yet recorded.

**What the implementation phase must validate.**

1. The first run of each of the 11 workflows with no recorded run is given a GitHub-hosted label. `release.yml` matters most: it is the only user of the protected macOS expression.
2. A read of repository and organization variables shows none of the four names set for any public repository of the family. The Python template's state of 2026-09-26 needs this first.
3. The run that settles G1.
4. The Rust contract tests pass, since they alone pin the three publishing jobs that hold no configured secret.
5. In a private repository that sets a variable: the next run's ordinary jobs carry the provider's label, and its protected jobs still run on GitHub-hosted runners.
6. The owner's direction is recorded in `docs/planning/p02/owner-decisions.md`, including whether larger GitHub-hosted runners were considered.
7. The registry wording for `target-os-matrix` and `ci-job-structure` is reconciled with the `ubuntu-slim` defaults.
8. Two controls that could check the settings mechanically are tried. Neither has been run, and `github.event.repository.private` is not shown to be populated for every trigger. The first is a step that fails when a protected variable is non-empty, or when the repository is public and an ordinary variable is non-empty. The second is an expression that reads the variable only in a private repository, of the form `${{ github.event.repository.private && vars.RUNNER_UBUNTU || 'ubuntu-latest' }}`.

## Supersedes

**Revision 4, dated 2026-09-26 and published 2026-09-27 in commit `e23a8e15`, sha256 `13c727034f25b4e0c245f5ff402661ac79d7e9469416b0ff3a6810fcc95184e5`, superseded 2026-12-30 by owner direction.** It recommended fixed GitHub-hosted runner labels and no `config-variables` key, and it ranked the variable design runner-up.

**What revision 5 reversed**, in one line each:

- F031: from "rs does not adopt" to "rs adopts, with a protected set that stays unset".
- F057: from an absent `config-variables` key to a list of every `vars.*` name the workflows read.

**What revision 5 kept:** F056 absent, and the F058 census rule.

The complete revision-4 entry follows, preserved verbatim.

# 2026-09-26 — R09 — self-hosted-runner-indirection (bundle, Focused) — decision (revision 4)

Actor `synth-r09-2026-09-26T190130Z-c43fa5d1b102-r4` (fresh resynthesis context; produced neither raw report nor any audit for this item), item kind `bundle`, effort tier `focused` (two engines). Nothing has been published for R09, so there is no `## Supersedes`.

**Revision note, revision 4.** This is fix round 3, against revision 3 (sha256 `246e5e17f39c5bd7b509ad15c4974b73e29612172fca273ff0a7156dce09ced6`, preserved byte-identical at `review/R09-r3-snapshot.md`). The revision-3 judgment audit (`review/audit-fable.r3.md`) rejected it with findings JF-9-1 and JF-4-1. Neither finding reopens the recommendation, and revision 4 moves nothing in it: the stack, the candidate `actionlint.yaml` bytes (`I17`), the F031/F056/F057/F058 resolutions and the ranking of A2 as runner-up are unchanged. **Evidence did change.** Three scripts were edited: `r09-actionlint.sh` (the A6a/A6b/A7 fixtures gain R18's step `with:` reads; new checks `A6c`, `A6d`, `A6e`), `r09-sources.sh` (`S7` also asserts the optional third variable) and `r09-inputs.sh` (`I11` now requires exactly one bare `re-verify: ` line). `r09-scratch.sh` and `actionlint.candidate.yml` are byte-unchanged. `SHA256SUMS` was regenerated. All four scripts were rerun against this revision and all four logs were reinstalled from that run: 58 checks, 0 FAIL.

| Finding | What the audit found | Disposition in revision 4 |
|---|---|---|
| JF-9-1 (`audit-fable.r3.md`) | The `re-verify:` label was written in backticks, so `scripts/research_package.py` `reverify_of` refused the decision ("needs exactly one 're-verify:' line"); `I11` passed only because it grepped for the backticked form | The trigger line in `## Decision` is now a bare `re-verify: …` line, the only line in the file that begins with `re-verify:`. `I11` now requires exactly one line matching `^re-verify: ` and no other line beginning `re-verify:`. `reverify_of` was run read-only on this revision and returned the value (`## Empirical check`) |
| JF-4-1 (`audit-fable.r3.md`) | The MEDIUM `config-variables` list claimed completeness but omitted `ANTHROPIC_SERVICE_ACCOUNT_ID`, which R18's accepted fixtures read as a step input; the D3 adjudication and the "Opus leg's shape" sentence rested on that false claim | The MEDIUM list gains `ANTHROPIC_SERVICE_ACCOUNT_ID`. This restores the Opus leg's own snippet (`raw/opus.md:262-273`), which already listed it; revision 3 had dropped it. Completeness is now executed against R18's accepted fixtures: `A6c` reproduces the audit's rejection of revision 3's four-name list, `A6d` lints both accepted fixtures green under the five-name list, and `A6e` shows they read exactly three `vars.*` names. `S7` asserts the third name at R18 `DECISION.md:26`. The D3 adjudication and the sentence after the MEDIUM snippet are rewritten to cite these checks |

The audit's non-blocking JF-3 note (the Q17.A date) is addressed: `## Engines` now states the date gap explicitly.

**Revision note, revision 3.** This is fix round 2, against revision 2 (sha256 `a5e5a569f22b778b1d435bbf1e70c0857390a73d6f0ded0942ea23b6ff9e3006`, preserved byte-identical at `review/R09-r2-snapshot.md`). The revision-2 judgment audit (`review/audit-fable.r2.md`) rejected it with finding JF-4-1. The revision-2 empirical audit (`review/audit-claude.r2.md`) approved it with three non-blocking observations; that approval binds revision 2 only, so revision 3 needs both audits afresh. No finding reopens the recommendation, and revision 3 moves nothing in it: the stack, the candidate `actionlint.yaml` bytes (`I17`), the F031/F056/F057/F058 resolutions, the ranking of A2 as runner-up and every executed figure are unchanged. The fixes are provenance and citation repairs. No evidence script, log or `SHA256SUMS` entry changed.

| Finding | What the audit found | Disposition in revision 3 |
|---|---|---|
| JF-4-1 (`audit-fable.r2.md`) | The provenance sentence for carried survey figures claimed one source (`api.github.com`) and one date (2026-09-26) for all of them, and cited only `raw/muse.md:1065-1069` for the Muse survey. The Muse leg's crates.io, tokio and clap rows are instead R11 revision-2 snapshots fetched from `raw.githubusercontent.com` on 2026-09-22 | `## Empirical check`, "What no check here establishes", now states two provenances separately, each with its own citations, including `raw/muse.md:76-93` and `:441-442`. The "Minor" paragraph of `## Engines` adds that crates.io also rests on the 2026-09-22 snapshot. Revision 2's own JF-4 row below ("all come from `api.github.com`") overstated the same point for those three rows; it is left byte-identical as history and corrected here. Substance is unchanged: the Muse leg states zero `vars.` matches for all three rows (`raw/muse.md:77-82`) |
| Observation 1 (`audit-claude.r2.md`) | The Opus census citation `raw/opus.md:104-117` stops one line before the zed row | Corrected to `raw/opus.md:104-118` |
| Observation 2 (`audit-claude.r2.md`) | One more `$TMPDIR` entry, `r09-opus.s7PN65`, exists beside the six leaked extractions | Added to the gaps paragraph as Opus-leg residue that no evidence script created |

The empirical audit's observation 3 (Q17.A is dated 2026-09-27, after run creation) confirms a gap already disclosed in `## Engines` and needs no change.

**Revision note, revision 2.** This is fix round 1, against revision 1 (sha256 `3320a92511e1a9efa831bfcaba12437e2cd27d5b29a42b7c79af134569d774c6`, preserved byte-identical at `review/R09-r1-snapshot.md`). Both revision-1 audits rejected it: the judgment audit (`review/audit-fable.md`) with five findings, and the empirical audit (`review/audit-claude.md`) with finding EA-1. No finding reopens the recommendation, and revision 2 moves nothing in it: the stack, the candidate `actionlint.yaml` bytes (`I17`), the F031/F056/F057/F058 resolutions and the ranking of A2 as runner-up are unchanged. The fixes are fidelity and execution-truth repairs.

| Finding | What the audit found | Disposition in revision 2 |
|---|---|---|
| JF-1 (`audit-fable.md` 1) | D6 said larger SKUs join the `re-verify:` line ahead of the A2 runner-up; neither the `re-verify:` line nor the Recommendation said so | `re-verify:` gains the larger-SKU owner disposition, explicitly ordered before A2; the Recommendation's runner-up sentence is conditioned on larger SKUs being ruled out first (the Muse leg's own condition, `raw/muse.md:373-374`) |
| JF-3 (`audit-fable.md` 2) | "The Opus census subsumes the Muse survey" is false: `rust-lang/crates.io` and `serde-rs/serde` appear only in the Muse survey | Replaced with the exact overlap: five shared repositories, a union of 14, and which figures rest on one leg only (`## Engines`, "Minor"; HIGH question 1) |
| JF-3/JF-9 (`audit-fable.md` 3) | Muse's model family and its substitution for the Codex leg the pinned prompt requires were unrecorded | `## Engines` records Muse as the Meta family, substituted for Codex under `engine_overrides` R09 = `muse, opus` (owner decisions Q9.B and Q17.A), states that the pinned inputs predate the override, and states that the resolved Muse model is not recorded; new check `I21` executes the three facts |
| JF-4 (`audit-fable.md` 4) | The variable-name-typo claim cited `A11`, which misspells only the fallback label | New check `A11b` misspells the variable name: exit 0 silent with no config, rejected once `config-variables` lists the correct names. The A2 row now cites `A11` for label typos and `A2`/`A11b` for variable-name typos |
| JF-4 (`audit-fable.md` 5) | Carried figures labelled "crates.io / GitHub API"; all come from `api.github.com` | Relabelled "GitHub API figures" (`## Empirical check`, "What no check here establishes") |
| EA-1 (`audit-claude.md`) | "Every script … removes it on exit" was false: `r09-sources.sh` extracted ts into `$SCRATCH-ts`, which its trap never removed, leaving one ts extraction per run | `r09-sources.sh` now extracts py and ts under `$SCRATCH/py` and `$SCRATCH/ts` inside its single `mktemp -d` directory; new script `r09-scratch.sh` (`X1`–`X3`) proves no run leaves a new entry; `SHA256SUMS` regenerated; all four scripts rerun green and logs reinstalled; the sentence now says "each script that needs scratch space". The six directories already leaked are listed under gaps |

The empirical audit's non-blocking note ("ts's shape" for a matrix that ts does not use) is also addressed: the Recommendation now says "ts's hardcoded-literal shape" and states that ts has no matrix (`S4`).

**Fitness gates 1–6 are `inapplicable` for every candidate in this bundle**: no crate is proposed or consumed; every candidate is workflow YAML text plus `actionlint` configuration, with no license surface, no MSRV, no dependency tree or `unsafe`, no build, no features or runtime, and no binary. Licence compatibility is additionally out of scope per owner ruling 2026-09-12 (Q7.B). The linter itself (`rhysd/actionlint`, a Go binary) is inherited context, not selected here.

## Decision

**Status.** This decision is a **proposal validated in the implementation phase** (owner ruling, 2026-09-10). `rs-launch-blueprint` has no `.github/` tree today. P02 is research; P03 builds the template and its CI proves or disproves what is recorded here. Nothing below has run on a GitHub-hosted runner: no workflow was dispatched and no check was required. A recommendation that does not survive implementation is **revised against this recorded research**, not researched again from scratch.

**Recommendation — one stack: the named pattern `hosted-literal runners, census-scoped suppression`.** `rs-launch-blueprint` does **not** adopt the repo-variable runner indirection. Every job's `runs-on:` is the literal `ubuntu-latest`, the literal `macos-latest`, or `${{ matrix.os }}` over exactly those two literals (ts's hardcoded-literal shape; ts itself has no matrix and writes all 11 of its `runs-on:` lines as the literal `ubuntu-latest`, `S4`). `.github/actionlint.yaml` carries **no** `self-hosted-runner:` key (F056 resolves to absent) and **no** `config-variables:` key (F057 resolves to absent), and exactly one `paths:` entry per workflow file that invokes `actions/create-github-app-token@` — today only `.github/workflows/release-please.yml` — ignoring both stale-metadata messages, with removal trigger "first actionlint release whose bundled metadata accepts `client-id`" (`rhysd/actionlint#648`). No `RUNNER_*` variable is defined or referenced anywhere. Ranked runner-up, if the owner ever funds faster runners for this repository, larger first-party GitHub-hosted SKUs have been considered and ruled out first (Disagreement D6), **and** the owner accepts self-hosted-class execution of fork pull requests: the repo-variable indirection in the corrected form under `### Principles and implementation` (Disagreement D3).

The recommended `.github/actionlint.yaml` is committed byte-identical as `review/evidence/actionlint.candidate.yml` (`I17`) and quoted here:

<!-- r09-candidate-begin -->
```yaml
# actionlint <= 1.7.12 bundles pre-v3 metadata for
# actions/create-github-app-token, so the client-id form trips two false
# positives (rhysd/actionlint#648, #669; fixes #652, #668 unmerged).
# Scope rule (R09): one paths: entry per workflow file that invokes the
# action -- keep the keys equal to
# `grep -l 'uses: actions/create-github-app-token@' .github/workflows/*.yml`.
# Delete this block on the first actionlint release whose bundled metadata
# accepts client-id. No self-hosted-runner or config-variables key: every
# runs-on is a GitHub-hosted label (F031 rejected, ts's shape).
paths:
  .github/workflows/release-please.yml:
    ignore:
      - >-
        input "client-id" is not defined in action
        "actions/create-github-app-token@v3"
      - >-
        missing input "app-id" which is required by action
        "actions/create-github-app-token@v3"
```
<!-- r09-candidate-end -->

**Ledger rows this decision settles: F031, F056, F057, F058** (`docs/port/COMMONALITY.md`, all `ci-workflows`, all `DIVERGENT`, all `Item: R09`; check `I8`). F031 resolves to "rs does not adopt"; F056 and F057 resolve to "absent key", not "empty list"; F058 resolves to the census rule, `release-please.yml` only today.

**No `BASELINE-REVIEW:` finding is raised by this decision.** F031/F056/F057/F058 are `DIVERGENT` rows this item is appointed to decide, not inherited baselines (the Muse leg's position, adopted for rs — Disagreement D1). The Opus leg's three `BASELINE-REVIEW:` lines target py/ts source state, not rs baselines, and are carried below as **follow-on dispositions**; the py/ts changes themselves remain a follow-on project.

| # | Follow-on disposition (py/ts, not rs) | Evidence |
|---|---|---|
| O1 | py should drop its `self-hosted-runner.labels` block: it is inert because no py workflow names a fleet label literally | `S1` (zero literal labels on py `runs-on:` lines), `S2` (block exists), `A5` (block inert under expression-only `runs-on:`) |
| O2 | ts should drop its `publish.yml` suppression entry: the file never invokes the action, and actionlint never reports an unused ignore | `S5` (listed but non-invoking), `A9b` (verdict 0 with and without the entry) |
| O3 | Owner review of py's live `RUNNER_*` repository variables, which point a public template's jobs at self-hosted-class runners | Carried from the Opus leg's live read (2026-09-26); severity qualified by gap G1 |

### Principles and implementation

**Shared requirement.** CI runner selection that keeps every required check meaningful on any clone of the template while covering exactly the owner-fixed OS matrix.

| # | Principle | Source | Agreement level |
|---|---|---|---|
| P1 | Every CI job resolves to a runner in the owner-fixed OS families `ubuntu-latest, macos-latest` | `target-os-matrix` (fixed, owner 2026-09-02) | **Policy — fixed.** Must agree across all three repos in effect |
| P2 | Untrusted pull-request code from forks of a *public* repository runs only on ephemeral GitHub-hosted runners | GitHub's `self-hosted-runner-security.md`; ts D-022(1) (`S6`) | **Policy.** Must agree for every public repository in the family |
| P3 | The workflow linter's configuration declares exactly what the workflows use: nothing required is missing, nothing present is inert | Prompt value test; actionlint maintainer docs | **Standard** (a correctness property of the config file); literal contents vary per repo |
| P4 | A known linter false positive is suppressed as narrowly as possible — per file and per message — with a removal trigger | py/ts suppression headers | **Standard**; the file list varies with each repo's pipeline |
| P5 | A repository generated from the template works with zero repository configuration | Template purpose; py's own fleet comment (`S9`) | **Capability** — must agree |

What must agree: P1, P2, P5 as outcomes; P3 and P4 as properties of the config file. What may vary: the concrete `paths:` keys and whether an owner funds faster runners for a private downstream copy. (The Muse leg's "fork-operability / fixed matrix / lint-clean" framing is the same three outcomes under other names; no adjudication needed.)

**Architectural alternatives compared before any configuration detail** (mechanism is the architecture here; there are no libraries):

| Alternative | P1 | P2 | P3 lint coverage | P5 zero-config | Verdict |
|---|---|---|---|---|---|
| **A1 literal / `${{ matrix.os }}`** | By construction | Yes — hosted, ephemeral | **Full**: every literal and matrix value validated (`A11`) | Yes | **Recommended** |
| A2 `vars.RUNNER_*` with hosted fallback (py) | Only by owner discipline | **No** once any variable resolves to a fleet label | **Reduced**: fallback-label typos pass (`A11`) and variable-name typos pass (`A2`, `A11b`); `config-variables` recovers only the variable-name half (`A11b`), and only as a global allow-list (`A6a`) | Yes — variables are not copied into generated repos | Ranked runner-up |
| A3 identity guard (astral) | Only by owner discipline | **No** for PRs to the guarded repo (`github.repository` is the base repo) | Reduced as A2 | Functionally, but every copy inherits upstream's slug and vendor label as dead text | Rejected |
| A4/A6 larger or vendor labels as literals | **Fails** — label outside the fixed matrix | Vendor fails; larger passes | Full | **No** — generated repos without that runner queue | Excluded (Disagreement D6 for larger SKUs) |
| A5 self-hosted / ARC | Only by operator discipline | **No** — the exact case GitHub's recommendation addresses | Needs labels block | No | Excluded |

**HIGH question 1 — does D-022(1) apply equally to rs?** Yes. ts's org judgment ("Blacksmith explicitly not reused for a public template", `S6`) turns on who pays and who configures, not on minutes saved: for the zero-config consumer all mechanisms run the identical public label, so the indirection buys nothing while costing a per-job expression on every current and future job plus the whole-repo strict-`vars` coupling (`A6a`). Rust build times justify documenting the escape hatch (a one-line comment, `A12e`), not adopting the indirection. Both legs agree; the Opus leg's five reasons and the Muse leg's cost-benefit analysis converge. The observed Rust field agrees at every scale: the Opus leg's 12-repository census and the Muse leg's 7-repository survey overlap on five repositories, cover 14 distinct repositories together, and report **zero** `vars.*` runner indirections in any of the 14, including in the slowest-building projects surveyed (uv solves speed with literal premium labels and conditionals, not indirection).

**HIGH question 2 — does `actionlint.yaml` shrink to zero F056/F057 entries?** Yes, zero, **by omitting both keys**, not by writing empty lists. `A1` (hardcoded tree, no config file at all) and `A12a` (full recommended tree plus R18-shaped `vars.*` reads) exit 0 silent; `A2` proves even an expression tree needs no declaration by default. Writing `config-variables: []` is not "zero entries": it bans every `vars.*` read and rejects R18's accepted federation variables (`A7`, `S7`).

**HIGH question 3 — agreement across py, ts, rs.** The evidence supports the same hardcoded tradeoff in all three repos, because the driver — public-template zero-config service (P5) plus the platform's public-repo rule (P2) — is ecosystem-independent. py's indirection is chronological drift (it predates the Synthesis #8 judgment D-022(1) records), not a justified Python-ecosystem difference: nothing about Python makes self-hosted execution of public pull requests safer, and py's own fallback branch concedes hardcoded public labels are correct out-of-org. ts's hardcoded shape matches the recommended rs shape. Whether py converges and ts trims its dead entry is the follow-on project's call (O1–O3); this answer supplies its rationale.

**MEDIUM — the idiomatic adopted shape, for the record.** Conditional on a member-1 reversal that this decision does not recommend:

```yaml
# Only if A2 is adopted. config-variables is GLOBAL: every vars.* name
# used by ANY workflow must be listed (A6a), not just RUNNER_*.
config-variables:
  - RUNNER_UBUNTU
  - RUNNER_MACOS
  - ANTHROPIC_FEDERATION_RULE_ID   # R18 (S7)
  - ANTHROPIC_ORGANIZATION_ID      # R18 (S7)
  - ANTHROPIC_SERVICE_ACCOUNT_ID   # R18 (S7), optional
# NO self-hosted-runner.labels block: labels are checked only when written
# literally in runs-on:, and A2 writes them only in settings (A5).
```

No `RUNNER_WINDOWS`: Windows is outside the fixed matrix. **The list is complete against every `vars.*` read in an accepted rs workflow fixture.** R18's two accepted fixtures are the only rs candidate workflows in this programme that read `vars.*`. A recursive search of `research/` for `vars.` in `*.yml` and `*.yaml` files, run 2026-09-27 by this resynthesis (not a scripted check), finds only R18's fixture generations plus source snapshots: py's workflows under R11 and R12, and third-party workflows under R35 and R72; no published topic directory holds such a file. R18's fixtures read exactly three names: `ANTHROPIC_FEDERATION_RULE_ID` and `ANTHROPIC_ORGANIZATION_ID` in the preflight job's `env:` block, and all three, including `ANTHROPIC_SERVICE_ACCOUNT_ID`, as `with:` inputs to the action step (`research/runs/R18/2026-09-16T224802Z-41e1cb8604e0/review/evidence/candidate-claude-code-review.r5.yml:129-130,208-210`; `candidate-claude.r5.yml:129-130,205-207`). Executed: `A6e` extracts exactly those three names from both fixtures; `A6d` lints both fixtures, located through R18's `acceptance.json`, with exit 0 and no output under this list; `A6b` does the same for the inline fixture; and `A6c` shows that dropping `ANTHROPIC_SERVICE_ACCOUNT_ID` fails on the `with:` read. If a later decision adds a workflow reading another `vars.*` name, the list must grow with it; that is the global coupling `A6a` executes. This is the Opus leg's snippet, name for name (`raw/opus.md:262-273`), adopted over the Muse leg's snippet, which lists only `RUNNER_*` and is incomplete as literal YAML (Disagreement D3).

**LOW — F058 scope.** A rule, not a file list: *one `paths:` entry per workflow file that contains `uses: actions/create-github-app-token@`, and no other entry.* Applied today: `release-please.yml` only. py's narrower scope matches the rule at its pin (`S3`); ts's `publish.yml` entry breaks it (`S5`, dead per `A9b`). rs's release pipeline invokes the action once, in `release-please.yml` (F072 inherits the mechanism `COMMON → REUSE`); R21's contributors action mints its own token (`S8`); if R68 later adds an invoking workflow, the census adds that file — never speculatively. The pair itself is executed fact on 1.7.12: `A8` reproduces exactly the two stale-schema diagnostics on the invoking file and zero on the non-invoking one. Two wiring facts matter: `paths:` keys match only the bare repository-relative form — a `./`-prefixed path argument bypasses them (`A10`) — so R11's `workflow-lint` job must invoke actionlint bare from the repo root (or with un-prefixed relative paths); and while suppressed, a step missing its id input entirely would be masked by the "missing `app-id`" ignore — the accepted price of a temporary suppression.

**Observable acceptance criteria** (all executed here, re-runnable by audit):

- AC1 (P1, P5): every `runs-on:` is `ubuntu-latest`, `macos-latest`, or `${{ matrix.os }}` — the runner guard prints nothing (`A12c`).
- AC2 (P2): no expression can redirect any job to a non-GitHub-hosted runner — follows from AC1 (no `vars.*`, no guard conditional in any `runs-on:`).
- AC3 (P3): bare `actionlint` exits 0 on the recommended tree (`A12a`); the F056/F057 keys are absent, not empty (`A12b`).
- AC4 (P4): the `paths:` keys equal the files invoking the action — the census is equal (`A12d`).

**Migration implications (file-level, all proposed — no rs workflows exist yet).** Every `runs-on:` line R11's structure produces is written literally: `ubuntu-latest` for `plan`, `hygiene`, `workflow-lint`, `msrv-floor`, `install-smoke` and every single-job workflow file; `${{ matrix.os }}` for the os-matrix `check` job; `macos-latest` wherever a job structure names a macOS-only leg. The `check` job carries the one-line escape-hatch comment on its own line above `runs-on:` (`A12e`; own-line placement keeps the guard regex exact). New file `.github/actionlint.yaml` holds exactly the candidate bytes above. No `vars.RUNNER_*` appears anywhere; no repository variable is created. Proposed for R11's `workflow-lint` job (not run in CI here): bare `actionlint` from the repo root plus the runner-guard and census steps whose bodies `A12c`/`A12d` execute. No `Cargo.toml`, source, hook, or Justfile change: this item touches only `.github/`.

**Confidence: high** for rejecting the indirection and for zero F056/F057 entries (binding org judgment, two practice surveys with zero counter-examples, and executed zero-config proofs converge); **high** for narrow-over-broad F058 scope (invocation maps verified in both sources plus executed proof of deadness); **medium** for the exact F058 diagnostic strings (versioned to actionlint 1.7.12's schema bundle — they shift exactly when the block should be deleted) and for the F058 file list (correct today, moves with R68).

re-verify: an actionlint release after 1.7.12, or closure of `rhysd/actionlint#648` (re-run `A8`; if the pair no longer fires, delete the `paths:` block and the file with it); R68 or any item adding a workflow that invokes `actions/create-github-app-token` (census adds its entry); an owner decision to widen `target-os-matrix` to larger first-party GitHub-hosted SKUs (considered before the A2 runner-up — Disagreement D6; the substitution needs no indirection, variable or config entry); an owner decision to fund non-GitHub-hosted runners for this repository, to make it private, or otherwise to change `target-os-matrix`; R11 changing the job or matrix shape (re-derive label placement); GitHub retiring `ubuntu-latest`/`macos-latest` or changing the public-repository runner terms; or actionlint changing `[runner-label]`, strict-`vars`, or `paths:` semantics (re-run the A-series on the new release).

## Parameters

- assumes msrv-policy = stable minus 2 minor versions, raised only in a minor release, declared as rust-version in Cargo.toml and tested in CI
- assumes rust-edition = 2024
- assumes target-os-matrix = ubuntu-latest, macos-latest
- assumes license = MIT OR Apache-2.0
- owns: none

Each `assumes` line above is byte-identical to the live registry row in `docs/port/PARAMETERS.md` (`I1`–`I5`); exactly four such lines exist (`I20`). This item owns no parameter: the prompt's Couplings list no owned parameter, and this item's outputs are the F031/F056/F057/F058 verdicts.

**No `CONFLICT:` line is raised.** Neither raw report raises one (`I12`), and the recommendation needs no registered value changed. The `ci-job-structure` value is **not** an `assumes` line: this prompt's `- consumes:` is empty and names R11 only as related, not a registry dependency (`I16`), and an `assumes` line may not be invented (R11 precedent). R11 — like R18 and R21 — is read as prose:

| Decision | What this item reads from it | Accepted revision | Live state (2026-09-26) |
|---|---|---|---|
| R11 ci-workflow-job-structure | the os-matrix `check` shape, the single-runner `ubuntu-latest` rule (`I13`), the `workflow-lint` occupant, the `workflows` containment of `.github/actionlint.ya?ml` | revision 7 | accepted; decision + acceptance hashes match this run's `prerequisites.json` (`I6`) |
| R18 ai-assisted-review-workflows | federation reads `vars.ANTHROPIC_FEDERATION_RULE_ID`, `vars.ANTHROPIC_ORGANIZATION_ID` and the optional `vars.ANTHROPIC_SERVICE_ACCOUNT_ID` (`S7`; accepted fixtures linted in `A6d`, names extracted in `A6e`) — the global-allow-list proof's second party | accepted | accepted; decision hash matches its `acceptance.json` (`A6d`) |
| R21 contributors-bot-credential-source | the contributors action mints its own token (`S8`) — bounds today's F058 census | accepted | accepted |

## Empirical check

**Host and toolchain, every version read from the tool.** macOS 26.4 on `arm64` (`Darwin 25.4.0 arm64`). `actionlint` **1.7.12** at `/opt/homebrew/bin/actionlint` (`A0`). `bash` **5.3.20** runs every script. `git` **2.50.1** (Apple Git-155) for the pin extractions. `shellcheck` **0.11.0** at `/Users/stevemorin/.local/bin/shellcheck`. `python3` **3.14.7** parses the three JSON files `I21` reads and R18's `acceptance.json`, which `A6d` reads. **No `rustc` or `cargo` was run**: this item recommends no crate and builds nothing. **No network was used**: every check runs offline against inline fixtures or local `git archive` extractions at the programme pins. Each script that needs scratch space (`r09-actionlint.sh`, `r09-sources.sh`) creates exactly one directory with `mktemp -d` under `$TMPDIR`, keeps every fixture and extraction inside it (`r09-sources.sh` extracts py into `$SCRATCH/py` and ts into `$SCRATCH/ts`), and removes it with an `EXIT` trap. `r09-inputs.sh` creates no directory (`X3`), and `r09-scratch.sh` creates nothing of its own. `X1` and `X2` re-execute the two scratch-using scripts and prove that neither leaves a new `r09-actionlint.*` or `r09-sources.*` entry under `$TMPDIR`. Revision 1's `r09-sources.sh` did leak: see the gaps at the end of `## Engines`. Outside `review/`, the revision-2 resynthesis wrote only disposable trial logs under `/tmp/r09r2/` (its own scratch, not evidence) and, before the fix, one more leaked extraction (`r09-sources.8JDqoo-ts`) from a baseline rerun of the revision-1 script, recorded under the gaps. The revision-3 resynthesis wrote nothing outside `review/`: it reran `r09-inputs.sh` against revision 3 to standard output only and observed `SUMMARY: PASS=21 FAIL=0 SKIP=0`, exit 0, with every check line identical to the log then installed, from the revision-2 run. It installed no log and reran no other script, because the other three scripts do not read this file. **Revision 4 reran all four scripts** from the repository root against this revision, after editing three of them and regenerating `SHA256SUMS`, and installed all four logs from that run. The revision-4 resynthesis's only writes outside `review/` were two scratch directories: `/tmp/r09r4.6uFyeq`, holding trial fixtures and trial script output, and `/tmp/r09r4b.*`, holding one intermediate rerun's logs. Both were removed before this revision was hashed. The final rerun wrote each script's output directly to its installed log. It also ran `scripts/research_package.py`'s `reverify_of` read-only on this revision under `python3 -B`, so no bytecode was written; the call returned the value of the `re-verify:` line without error.

**Working directory: the repository root `/Users/stevemorin/c/rs-launch-blueprint-p02-plan`.** Every script resolves paths relative to its own `$0`.

| Script | Checks | Result | What it decides |
|---|---|---|---|
| `review/evidence/r09-actionlint.sh` | 24 | PASS=24 FAIL=0 SKIP=0 | zero-config proof (`A1`); vars-needs-no-declaration (`A2`); the labels key's exact trigger and remedy (`A3`, `A4`); its inertness under expression-only `runs-on:` (`A5`, decides D2); the global allow-list (`A6a`); the five-name list green on a fixture with R18's `env:` and `with:` reads (`A6b`); revision 3's four-name list rejected on exactly the `with:` read of `vars.ANTHROPIC_SERVICE_ACCOUNT_ID` (`A6c`); R18's accepted fixtures green with no config and under the five-name list (`A6d`); those fixtures read exactly three `vars.*` names (`A6e`) — `A6a`–`A6e` decide D3; the empty-list trap, five diagnostics for five reads (`A7`); the stale pair, exactly and only on the invoking file (`A8`); narrow suppression and the dead `publish.yml` entry (`A9a`, `A9b`); the `./` invocation bypass (`A10`); literal-vs-expression fallback-label typo visibility (`A11`); variable-name typo invisible without config and caught by `config-variables` (`A11b`); the recommended tree green with guard silent and census equal (`A12a`–`A12e`) |
| `review/evidence/r09-sources.sh` | 10 | PASS=10 FAIL=0 SKIP=0 | pins resolve (`S0`); py's vars fleet with zero literal labels (`S1`); py's runner keys (`S2`); py's narrow invocation map (`S3`); ts's all-literal labels (`S4`); ts's dead `publish.yml` entry (`S5`); D-022(1) (`S6`); R18's three federation variable names, the third optional (`S7`); R21's own-token mint (`S8`); py's no-fleet comment (`S9`) |
| `review/evidence/r09-inputs.sh` | 21 | PASS=21 FAIL=0 SKIP=0 | registry identity (`I1`–`I5`, `I20`); prerequisite and prompt hashes (`I6`, `I7`); ledger rows (`I8`); raw presence (`I9`); this decision's shape, including exactly one bare `re-verify: ` line (`I10`, `I11`, `I15`, `I19`); no conflicts (`I12`); R11 reliance (`I13`); raw shape gates (`I14`); empty consumes (`I16`); candidate bytes (`I17`); evidence integrity (`I18`); the Muse-for-Codex substitution record (`I21`) |
| `review/evidence/r09-scratch.sh` | 3 | PASS=3 FAIL=0 SKIP=0 | no new scratch entry after `r09-actionlint.sh` (`X1`) or `r09-sources.sh` (`X2`); `r09-inputs.sh` creates no directory (`X3`) |
| **total** | **58** | **PASS=58 FAIL=0 SKIP=0** | |

**Commands, run from the repository root:**

```
bash research/runs/R09/2026-09-26T190130Z-c43fa5d1b102/review/evidence/r09-actionlint.sh
bash research/runs/R09/2026-09-26T190130Z-c43fa5d1b102/review/evidence/r09-sources.sh
bash research/runs/R09/2026-09-26T190130Z-c43fa5d1b102/review/evidence/r09-inputs.sh
bash research/runs/R09/2026-09-26T190130Z-c43fa5d1b102/review/evidence/r09-scratch.sh
```

Each exits **0** and fails the process on any `FAIL`. Each script's output is installed beside it as `<name>.log` from the run this decision describes. `r09-scratch.sh` re-executes `r09-actionlint.sh` and `r09-sources.sh` with their output discarded; its own log records only the before/after entry counts. All four scripts are `shellcheck` 0.11.0 clean at default severity. They carry two `# shellcheck disable=SC2016` directives, each with its inline reason: `$` and `${{ }}` on the runner-guard line are actionlint/grep syntax under test, not expansion, and the backticks in the `S7` patterns are literal Markdown in R18's decision, not command substitution. `I11` no longer contains backticks, so revision 3's third directive is gone. `review/evidence/SHA256SUMS` pins the four scripts and `actionlint.candidate.yml`, verified by `I18`.

**The repository's structural checker** (`scripts/check-research-tree.sh`) was **not** run: it takes the publication lock by creating `research/runs/.publication.lock`, a write outside this synthesis's permitted `review/` set. This decision's shape is asserted by `I10`, `I11`, `I15` and `I19` instead. The raw-answer shape gate it fronts for was run directly on both raw reports (`I14`).

**What no check here establishes.** No GitHub Actions job ran, so the fresh-fork acceptance and the `workflow-lint` steps are proposed. The practice-survey and GitHub figures are **carried** from the raw legs and were not re-fetched over the network. They come from two retrievals. First, these are `api.github.com` reads made on 2026-09-26: the Opus leg's 12-repository `runs-on:` census (`raw/opus.md:97-118`); the Muse leg's ripgrep, axum, serde and uv rows (`raw/muse.md:83-95`, `:1072-1076`); actionlint's standing, namely 4,265 stars, 143 open issues via the search endpoint, and `v1.7.12` published 2026-03-30 (`raw/opus.md:917-920`, `raw/muse.md:1064-1071`); and py's live variable values (`raw/opus.md:335`, `:936-939`). Both legs agree on every such figure both report. Second, the Muse leg's `rust-lang/crates.io`, `tokio-rs/tokio` and `clap-rs/clap` rows are carried from R11's revision-2 snapshots (`raw/muse.md:77-82`, `:441-442`). Each is a single `ci.yml`, fetched once from `raw.githubusercontent.com` at a pinned commit on 2026-09-22 UTC (`research/runs/R11/2026-09-18T215915Z-7fbece2a29a7/review/evidence/snapshots/r2/PROVENANCE.md:4,12-14`). The whole Muse survey is `raw/muse.md:76-93`. No figure in this decision comes from the crates.io registry: actionlint is a Go binary. The `rust-lang/crates.io` row above is that project's GitHub workflow file. Whether configuration variables are populated in fork-originated `pull_request` runs is unresolved (gap G1). No wall-clock measurement of a Rust workspace on public versus paid runners was taken (gap G3); the recommendation does not rest on one.

## Engines

| Engine | Report | Identity |
|---|---|---|
| Muse | `raw/muse.md` (1,082 lines, sha256 `ff66a823…`) | Family **Meta**, substituted for Codex (see below). Self-reports actor `research-muse-2026-09-26T190130Z-c43fa5d1b102`; resolved model **not recorded** (`operations/` is empty and the report names none); 4 bundle members; checks E1–E6 executed on actionlint 1.7.12 at `/opt/homebrew/bin/actionlint` |
| Opus | `raw/opus.md` (952 lines, sha256 `287f51a9…`) | Family Anthropic. Self-reports `claude-opus-5-5` via Claude Code CLI, prompt sha256 verified against `manifest.json`; independent leg, other report unopened; 3 bundle members; 13 checks in `run-check.sh` (`FAILS=0`) on actionlint 1.7.12 via mise shim |

**Engine substitution: Muse (Meta) stands in for the Codex leg.** The run's pinned prompt names `- engines: codex, opus` (`inputs/prompt.md:22`), the pinned policy lists R09 `engines` as `codex, opus` with no `engine_overrides` entry for R09 (`inputs/EXECUTION.json`), and `manifest.json` lists `required_engines` `codex, opus`. The live policy in the working tree at run time, `research/EXECUTION.json`, sets `engine_overrides` R09 = `muse, opus`. `research/RUNBOOK.md:69-77` records the authority: owner decision Q9.B retired Codex from P02 ("legs Muse, synthesis/judgment/empirical Claude"), and Q17.A "extends the substitution to the research wave R08, R09, …" (secondary record: `docs/planning/p02/execution-ledger.md`, the Q9.B and Q17.A entries). The pinned inputs therefore predate the override; they were frozen at run creation (2026-09-26T19:01:30Z) and this resynthesis does not re-freeze them. `I21` executes all three facts. The consequence for this decision: the two legs still come from different model families (Meta and Anthropic), but the Codex leg's `openai` family (`docs/planning/p02/acceptance-schema.md:157`) named by the pinned inputs is absent. **The dates do not line up, and this synthesis cannot reconcile them.** `research/RUNBOOK.md:73` dates Q17.A to 2026-09-27. The run was created 2026-09-26T19:01:30Z, and both raw legs are dated 2026-09-26. So the recorded authority for the Muse substitution on R09 is dated one day after the Muse leg ran. Whether the override was authorized for this run before the Muse leg ran is a controller and ledger question, not a synthesis one.

Both reports pass the bundle answer-shape gate (`I14`). **No leg is demoted on shape.** The member-count difference (4 vs 3) is subdivision, not substance: both legs cover F031, F056, F057 and F058 with full member fields.

**Each engine's position.** Both legs recommend the identical stack: reject the `vars.RUNNER_*` indirection (ts's hardcoded shape per D-022(1)); zero F056/F057 entries by omitting both keys; F058 narrow scope (`release-please.yml` only) under the entry-iff-invocation rule. Both raise no `CONFLICT:` (`I12`). The disagreements are six, all adjudicated below with executed evidence.

**Disagreement D1 — `BASELINE-REVIEW:`: none (Muse) vs three lines (Opus).** Adopted as compatible: **no** `BASELINE-REVIEW:` finding is raised by this decision (Muse is correct for rs — `DIVERGENT` rows under decision are not inherited baselines), and the Opus leg's three lines are carried as py/ts **follow-on dispositions O1–O3**, not dropped. Muse's own text supplies the same rationale in prose ("whether py converges its labels and ts trims its dead entry is the follow-on project's call; this answer supplies its rationale"), so nothing in either leg contradicts the combined disposition. O1 and O2 rest on re-executed evidence (`S1`/`S2`/`A5`, `S5`/`A9b`); O3 is carried from the Opus leg's live read with gap G1 stated.

**Disagreement D2 — does the adopted runner-up need a `labels` block?** The Muse leg's runner-up includes a literal label inventory, validated by E3 (exit 0 with the block). The Opus leg says the block is inert when every label arrives through an expression (step 2 on py's own tree: delete the block, still exit 0). **Adjudicated for Opus.** E3 proves sufficiency, not necessity — and the Muse leg's trigger probe (E2) used a *literal* label, not an expression, so it never tested the adopted shape. `A5` executes the adopted shape both ways (0 without, 0 with), and `A3`/`A4` bound the key's exact trigger to literal labels. The MEDIUM shape above therefore carries no labels block.

**Disagreement D3 — the runner-up `config-variables` content.** The Muse leg's snippet lists only `RUNNER_UBUNTU` + `RUNNER_MACOS` (`raw/muse.md:685-689`); the Opus leg's snippet adds R18's three `ANTHROPIC_*` variables, the third marked optional, because the key is a global allow-list (`raw/opus.md:262-273`). **Adjudicated for Opus, on executed completeness.** `A6a` shows a `RUNNER_*`-only list rejects R18's reads. `A6e` shows R18's accepted fixtures read exactly three `vars.*` names, and `A6d` lints both of those fixtures green under the Opus leg's five-name list. `A6c` shows why the third name is needed: without `ANTHROPIC_SERVICE_ACCOUNT_ID`, the list fails on R18's `with:` read, which is the error revision 3 made when it copied the Opus leg's shape with that name missing. The Muse leg's own text concedes the global coupling ("declare every other `vars.*` the repo uses", `raw/muse.md:630-631`); its snippet is incomplete as literal YAML, and the MEDIUM shape above, which is the Opus leg's snippet unchanged, corrects it.

**Disagreement D4 — escape-hatch comment (Muse for; Opus ships no documentation).** **Adjudicated for Muse, narrowed.** The adopted comment is one line, on its **own line** above `check`'s `runs-on:` — `A12e` proves it present and `A12c` proves the runner-guard regex still matches exactly, so the placement is load-bearing, not stylistic. Rationale comments in `ci.yml` are programme precedent (R11's fixture embeds slot comments throughout), and a comment adds zero lint or config surface, so the Opus leg's "no shipped scaffolding" concern — aimed at variables and expressions — is unviolated. No docs section and no opt-in scaffolding ship.

**Disagreement D5 — `assumes ci-job-structure` (Opus) vs related-not-consumed (Muse).** **Adjudicated for Muse.** This prompt's `- consumes:` is empty and names R11 only as related, explicitly "not a registry dependency" (`I16`); an `assumes` line may not be invented (R11 `## Parameters` precedent), and `I15` asserts its absence. R11 is read as prose in the table above — which changes nothing substantive, since the Opus leg's assumed value and the prose reading describe the same accepted decision.

**Disagreement D6 — larger first-party SKUs as a no-approval speed lever (Muse) vs outside the fixed matrix (Opus).** **Adjudicated for Opus on authority, with the Muse leg's mechanism point preserved.** The fixed value names the literal labels `ubuntu-latest, macos-latest` (`I4`); substituting `ubuntu-latest-16-cores` changes the matrix, which this item has no authority to do (prompt `## Out of scope`). The Muse leg's narrower claim survives conditionally: *if* the owner widens the matrix, the substitution still needs no indirection, no variable, and no config entry. Larger SKUs join the `re-verify:` line as an owner disposition, ordered ahead of the A2 runner-up; the Recommendation's runner-up sentence carries the same order, matching the Muse leg's condition that "the larger-SKU substitution … must be ruled out first" (`raw/muse.md:373-374`).

**Minor, adopted without contest.** F058 diagnostic strings and order are the executed `A8` bytes both legs agree on in substance. The two practice surveys are complementary, not nested. The Opus leg's census (`raw/opus.md:104-118`) covers 12 repositories: rust, cargo, tokio, axum, ripgrep, clap, bevy, nushell, deno, uv, ruff and zed. The Muse leg's survey (`raw/muse.md:76-93`) covers 7: crates.io, tokio, clap, ripgrep, axum, serde and uv. They overlap on five (tokio, clap, ripgrep, axum, uv); their union is 14 repositories, and neither leg reports a `vars.*` runner indirection in any of them. Two of the 14 rest on the Muse leg alone: `rust-lang/crates.io` (zero `vars.` matches stated) and `serde-rs/serde` (label forms listed, no explicit `vars.` count). The crates.io row also rests on R11's 2026-09-22 snapshot of one `ci.yml`, not on a 2026-09-26 read (`raw/muse.md:77-78`); so do the Muse leg's tokio and clap rows, which the Opus census independently read on 2026-09-26. The Muse leg's uv count covers only `ci.yml` and `test.yml`; the Opus leg's 179-line uv count is the fuller one. The Muse leg's "7-of-7" phrase (`raw/muse.md:296`) lists the Cargo Book guide in place of uv and is not adopted. All survey figures are carried, not re-fetched. The fuller upstream tracking (`#648`, `#669`, PRs `#652`/`#668`, all open per the Opus leg) is adopted. The `./`-prefix bypass (`A10`) and the census/guard steps proposed for `workflow-lint` are the Opus leg's executed details, consistent with the Muse leg's bare-run note.

**Gaps, carried and own.** G1 (both legs): whether `vars` is populated in fork-originated `pull_request` runs — affects only O3's severity, not rs. G2 (Opus): Blacksmith's public-repo/fork policy — immaterial without a fleet. G3 (both legs): no public-vs-paid wall-clock measurement — the recommendation holds at any speed (P2/P5). G4 (Opus): surveyed repos' `actionlint.yaml` files unread — the zero-entry answer rests on the documented default plus `A1`/`A12a`, not on adoption counts. G5 (Opus): py's lint pins `v1.7.12` but passes `version: "1.7.7"` — bears on py's tree only. Own: no GitHub-hosted workflow execution exists anywhere in this evidence chain, and no synthesis check used the network — API figures are carried attributions (see `## Empirical check`). Own (revision 2): the resolved Muse model is unknown (no operation record); the pinned `inputs/` still name `codex, opus` because this resynthesis may not re-freeze them. Own (revision 2, EA-1 residue): six ts extractions leaked by revision 1's `r09-sources.sh` remain under `$TMPDIR` (`/var/folders/23/311glm5s6f918wv29gx_0xzm0000gn/T/`): `r09-sources.32hHR3-ts`, `r09-sources.dY4If2-ts`, `r09-sources.lfGqWu-ts`, `r09-sources.LrA5T4-ts` and `r09-sources.ZzaATq-ts` from revision-1-era runs, and `r09-sources.8JDqoo-ts` from this resynthesis's baseline rerun of the revision-1 script before the fix. This synthesis may not write outside `review/`, so their removal is left to the controller; the fixed script leaks nothing (`X2`). Own (revision 3, empirical-audit observation 2): one further entry, `r09-opus.s7PN65`, sits in the same `$TMPDIR`; its name marks it as Opus-leg residue, and the empirical audit's before/after listing shows that no evidence script created it. Its removal is also left to the controller.
