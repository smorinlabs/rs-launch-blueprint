# Architecture Decision Records (ADRs)

An Architecture Decision Record (ADR) captures **one architecturally significant
decision** — its context, the chosen design, alternatives rejected, and
consequences — so key choices remain auditable and are not re-litigated.

## Conventions (`F354`)

- **Filename:** `NNNN-kebab-title.md` (zero-padded, sequential, starting at `0001`).
- **Status lifecycle:** `Proposed` -> `Accepted` -> (`Superseded by NNNN` | `Deprecated`).
- **One decision per file:** keep ADRs focused and link to any related design
  spec in `docs/design/` or research note in `docs/research/`.
- **Immutable once accepted:** supersede with a new ADR rather than rewriting
  accepted history.

Start new records from [template.md](template.md) and register them in
`docs/SUMMARY.md` and the index table below.

## Index

| ADR                                                               | Title                                                             | Status   |
| ----------------------------------------------------------------- | ----------------------------------------------------------------- | -------- |
| [0001](0001-library-first-workspace-topology.md)                  | Library-First Workspace Topology (`OVERRIDE (OV-18)`)             | Accepted |
| [0002](0002-property-based-testing-scope-and-hegel-evaluation.md) | Property-Based Testing Scope and Hegel Evaluation                 | Accepted |
| [0003](0003-optional-mise-and-flox-setups.md)                     | Optional mise and Flox Setups (`OVERRIDE (OV-19)`)                | Accepted |
| [0004](0004-press-receipt-large-file-exemption.md)                | Press Receipt Large-File Exemption (`OVERRIDE (OV-20)`)           | Accepted |
| [0005](0005-default-on-prepush-and-diff-scoped-tia.md)            | Default-ON Pre-Push Gate and Diff-Scoped TIA (`OVERRIDE (OV-21)`) | Accepted |
| [0006](0006-runner-labels-from-repository-variables.md)           | Runner Labels from Repository Variables (`OVERRIDE (OV-22)`)      | Accepted |
