# ADR 0003 — Optional mise and Flox Setups (`OVERRIDE (OV-19)`)

- **Status:** Accepted
- **Date:** 2026-12-22
- **Related:** [Design Decisions](../about/design-decisions.md) (`R42`),
  [Development Workflow](../tasks/development-workflow.md)

## Context

`R42` keeps one authoritative table of development tools in `Justfile`, and it ruled out files for
tool managers such as mise and Flox. It gave two reasons:

1. Nothing would keep a second list of versions the same as the table.
2. Contributors should not have to install a tool manager, or type its prefix in every command.

Some contributors already use mise or Flox, and want this repository's tools at the right versions
without `just setup` installing its own copies.

## Decision

Record **`OVERRIDE (OV-19)`**, which supersedes only the rule in `R42` against `mise.toml` and
`.flox/`. Other version files, such as `.tool-versions`, are still not allowed, because the check
below does not read them.

**Argument:** Both reasons for that rule can be met without it. A check now fails when a second list
differs from the table, and recipes still need neither tool manager.

The decision has five parts:

1. Ship `mise.toml` and a Flox environment in `.flox/`. Both are optional.
2. Keep the `Justfile` table authoritative. Recipes still run every tool by its bare name, with no
   `mise exec` or `flox activate` prefix, so that part of `R42` stands.
3. Compare the versions with `scripts/check_tool_drift.py`, which `just check` and CI run. It checks
   `mise.toml`, the Flox environment and its lock file, the `Justfile` table, CI pins, and install
   scripts. It only reads files, so it needs neither mise nor Flox.
4. Leave Rust to `rustup` and `rust-toolchain.toml`.
5. Install `ryl`, which Flox's catalog lacks, through a recipe in `nix/ryl/flake.nix`. The manifest
   names the recipe by its GitHub address and a fixed commit.

**Options:**

- **Ship both files with a check (chosen):** repeated versions, but a missed update fails.
- **Keep `R42` unchanged:** no extra files, but contributors who use mise or Flox maintain their own
  lists, which nothing checks.
- **Generate both files from the table:** no repeated versions, but the names differ between
  catalogs, so the generator would need its own mapping. A check is simpler.
- **Replace `ryl` with `yamllint`, which Flox has:** no recipe to maintain, but a different YAML
  checker from the one hooks and CI use.

## Consequences

- **Positive:** mise and Flox users get the pinned versions with one command, and a missed update
  fails `just check` and CI.
- **Trade-offs / Risks:** A version change now edits up to three lists, plus the lock file, which
  only Flox can update. Someone without Flox needs help with that step. The Flox environment does
  not support Intel Macs, because `ryl` has no release for them.
  `.editorconfig-checker.json` no longer names a version: Flox's build reports `4.0.2` and the
  official one `v4.0.2`, and the file accepts only one spelling.
- **Projects made from this template:** Stamping rewrites the recipe's address to the new project,
  which has no such commit yet. `flox activate` fails there until someone does the one-time step in
  the Post-Initialization Notes. mise and the drift check work right away.
- **Reversal:** Delete `mise.toml`, `.flox/`, `nix/`, the check, and its tests.
