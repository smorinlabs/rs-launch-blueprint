# P19 — Prove real presses in CI

**References**
- **Trunk:** [PROJECTS.md](../PROJECTS.md)
- **Depends on:** P12, P17

**Status:** `[~]` in progress

**Goal/Requirement**: CI fails when `press verify` passes but `press rebrand` fails, or when the new project fails its own checks.
- Press real copies with several shapes of names, then build and test each new project.
- Make `bootstrap-acceptance` safe to use as a required check.

**Out of Scope**
- Changes to `press` itself
- P14 in `py-launch-blueprint` and P17 in `ts-launch-blueprint`, which make the same change there

### Name sets

Each of the first three runs the full check, in its own CI job.

| Name set     | Shape                                                                        |
| ------------ | ---------------------------------------------------------------------------- |
| `same-shape` | Short command name, and a package named after the repository                 |
| `unrelated`  | As above, but the command and display name share nothing with the repository |
| `one-word`   | Every name is the same word                                                  |
| Refused      | `zephyr` with the repository `zephyr-service-monorepo`                       |

### Decision: do not declare `[identity.cargo_names]`

The root crate takes its name from both `repo_name` and `package_name`, so `press` needs them to match.
Tested 2027-01-01 with `template-press` 7.0.0: with the table declared, `press` still refuses the pair
above, and it also refuses every answers file without the table. The limit stays documented in the
`new-rust-project` skill, and CI checks that the refusal exits with 2 and changes nothing.

### Tests & Tasks
- [x] [P19-TS01] Press with each name set, then run the full check on the new project
- [x] [P19-TS02] Check that `press` refuses a package name that does not match the repository
- [x] [P19-TS03] Test the skip decision, the final result, and that the workflow runs every name set
- [x] [P19-T01] Run each name set in parallel and report one result that always exists
- [x] [P19-T02] Explain the package name limit in the `new-rust-project` skill
- [ ] [P19-T03] Make `bootstrap-acceptance` a required check, once the owner agrees
- [ ] [P19-T04] Move to template-press 7.1.0 after its release
