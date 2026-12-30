# Owner direction for this run, as relayed

Written by the controller (`controller-opus-r09-reversal-2026-12-29`) from the
task message of the session that launched it. It is a relayed summary, not the
owner's own words, which are not yet recorded in
`docs/planning/p02/owner-decisions.md`.

- Reverse R09 through the repository's own runbook, with two fresh independent
  audits. Stop if an audit rejects the reversal.
- The new decision adopts alternative A2: runner labels come from repository
  variables (`vars.RUNNER_*`) with GitHub-hosted defaults. Jobs that can receive
  keys or that publish read only `RUNNER_PROTECTED_*` variables, which stay unset.
- New premise: the owner now pays for a third-party runner provider, in private
  repositories. The public templates leave every runner variable unset.

## Compared with the conditions revision 4 recorded

Revision 4's runner-up sentence set three conditions, and none is recorded as met:

1. The owner funds faster runners **for this repository**. Not met: the funding is
   for private repositories.
2. Larger GitHub-hosted runners are considered and ruled out **first**. No record
   that this was done was found in this repository.
3. The owner accepts self-hosted-class runners for pull requests from forks. Not
   met, and not asked for: public repositories leave the variables unset.

This is therefore an owner direction on a new premise, not a fired trigger.
