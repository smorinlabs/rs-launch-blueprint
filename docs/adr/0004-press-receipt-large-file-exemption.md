# ADR 0004 — Press Receipt Large-File Exemption (`OVERRIDE (OV-20)`)

- **Status:** Accepted
- **Date:** 2026-12-26
- **Related:** [Design Decisions](../about/design-decisions.md) (`R14`),
  [Bootstrap Skill Guide](../skills/new-rust-project.md)

## Context

`R14` caps committed Git blobs at 1 MiB (`1048576` bytes) via `scripts/check-large-files.sh` and
originally stated that `.gitattributes` ships no active `large-file-ok` path exemption at
baseline. When `template-press` stamps a child repository from `rs-launch-blueprint`, it removes
`research/` (`9,530` files) and writes an audit receipt at `press/press-receipt.toml` enumerating
every removed file and SHA-256 (~1.16 MiB). Without an exact-path exemption, `just
check-large-files` and `lefthook` `pre-commit` reject the freshly stamped repository (`TP-06`).

## Decision

Record **`OVERRIDE (OV-20)`**, which supersedes only the "no active entry" baseline clause of
`R14` to allow `press/press-receipt.toml large-file-ok` in `.gitattributes`.

**Argument:** The press receipt is an auditable plain-text TOML control file required by
`just press-verify` in every stamped child repository, not a binary asset suited for Git LFS.
Scoping `large-file-ok` strictly to the single exact path `press/press-receipt.toml` and checking
every introduced `(blob, path)` pair in `scripts/check-large-files.sh` keeps the 1 MiB ceiling
fail-closed for every other path.

**Options:**

- **Exact-path `press/press-receipt.toml large-file-ok` in `.gitattributes` (chosen):** keeps the
  1 MiB gate intact for all other files and lets stamped repositories pass `just check-large-files`
  with zero manual edits.
- **Keep `R14` unchanged and exempt manually per child repository:** leaves baseline clean, but
  breaks zero-manual-edit stamping and makes `pre-commit` reject the initial stamped commit.
- **Raise the global 1 MiB limit in `scripts/check-large-files.sh`:** weakens `R14` across the
  entire tree instead of scoping the exception to the one control file.
- **Track `press/press-receipt.toml` in Git LFS:** breaks `template-press verify` and offline
  hash-pinned receipt checks.

## Consequences

- **Positive:** Stamped child repositories pass `just check-large-files`, `lefthook` `pre-commit`,
  and CI range checks immediately without manual `.gitattributes` edits.
- **Trade-offs / Risks:** One baseline path is exempted from the 1 MiB check. Checking each
  introduced `(blob, path)` pair in `scripts/check-large-files.sh --range` prevents an unexempt
  copy sharing the same blob SHA from piggybacking on the exemption.
- **Reversal:** Remove `press/press-receipt.toml large-file-ok` from `.gitattributes` (and its
  allow-list clause in `tests/repo_hygiene.rs`) if `template-press` stops embedding full removal
  enumerations inline in `press/press-receipt.toml`.
