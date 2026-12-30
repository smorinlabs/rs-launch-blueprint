# Raw reports carried forward; decision and audits are new

This run submitted nothing to a provider. It carries the two raw reports of the
previous R09 run forward, byte for byte, so that a fresh synthesizer can write a
reversal of the published decision. Unlike R01's carried-forward run, it does
**not** carry the decision, the audits, the evidence or the identities: those are
produced again here, by new actors.

- source run: `research/runs/R09/2026-09-26T190130Z-c43fa5d1b102` (published). Its
  `raw/` directory is no longer in the repository, so the copies were taken from
  the published reports under `research/topics/09-self-hosted-runner-indirection/raw/`.
- superseded decision: `research/topics/09-self-hosted-runner-indirection/DECISION.md`,
  revision 4, sha256 `13c727034f25b4e0c245f5ff402661ac79d7e9469416b0ff3a6810fcc95184e5`.
- precedent: R18, `docs/planning/p02/owner-decisions.md` section 4. The owner
  redirected a published decision; it was revised with a supersedes section and
  both audits were rerun, and all three raw reports were republished unchanged.
- limit: both reports were written 2026-09-26, before the owner's direction, and
  both recommend against the design this run was asked to adopt. Whether they are
  sufficient evidence is a question for the synthesizer and both auditors.

## Files copied (sha256 of the copy)

```
ff66a8232b452fb1cc5fdef273312982ef6f14e8cb2af0c77ef9ca5ac114100b  raw/muse.md
287f51a9c3db69da9362bc4c61a19851913d9e45eae4284b69f4dd0044a3346f  raw/opus.md
```
