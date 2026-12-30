#!/usr/bin/env python3
"""Diff-scoped selective test runner for Cargo workspaces (`just test-changed`).

Zero-dependency Python 3.11+ standard-library implementation. Derives the
workspace member list, root package, and reverse Cargo dependency graph
dynamically from ``cargo metadata --no-deps --offline --format-version 1``
(including non-default workspace members such as optional web crates).

Key modes:
  - Default inner loop: inspects staged + unstaged changes vs ``HEAD`` plus
    untracked files. When the working tree is clean, falls back to
    ``<merge-base>..HEAD`` resolving ``refs/remotes/origin/HEAD`` ->
    ``origin/main`` -> ``main``.
  - Explicit base: ``scripts/test_changed.py <base>`` diffs worktree +
    untracked against ``merge-base(<base>, HEAD)``.
  - Decoupled selectors: ``--list-packages`` and ``--json`` emit the computed
    plan without invoking a test runner, allowing alternate runners (such as
    sharded ``cargo test`` harnesses) to reuse the exact selection graph.
  - Pre-push outer loop: ``--prepush --remote <name> --mode <1|full>`` reads
    git ``pre-push`` ref lines on stdin, fast-skips strictly non-contract
    docs-only pushes, and runs ``just test-prepush`` (single-pass default +
    doctests) or ``just test`` (7-pass matrix when ``--mode full``).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

# Feature-invariant repository contract test binaries (matches `.config/nextest.toml`).
CONTRACT_BINARY_NAMES: tuple[str, ...] = (
    "bootstrap_acceptance",
    "contracts",
    "parity_audit",
)

CONTRACT_TEST_EXACT_FILES: frozenset[str] = frozenset(
    {
        "tests/bootstrap_acceptance.rs",
        "tests/parity_audit.rs",
    }
)

CONTRACT_TEST_PREFIXES: tuple[str, ...] = ("tests/contracts/",)

# Global config/manifest/toolchain files that force a fail-closed full workspace run.
GLOBAL_CONFIG_FILES: frozenset[str] = frozenset(
    {
        "Cargo.toml",
        "Cargo.lock",
        "rust-toolchain.toml",
        ".config/nextest.toml",
        "clippy.toml",
        "deny.toml",
        "rustfmt.toml",
        ".cargo/config.toml",
        ".cargo/audit.toml",
    }
)

# Non-`.rs` repository contract files read at runtime by `ci-contracts` suites.
CONTRACT_EXACT_FILES: frozenset[str] = frozenset(
    {
        "Justfile",
        "Makefile",
        "lefthook.yml",
        "committed.toml",
        "committed.bot.toml",
        ".gitmessage",
        "dprint.json",
        "sgconfig.yml",
        ".gitleaks.toml",
        ".gitleaksignore",
        ".editorconfig",
        ".editorconfig-checker.json",
        ".yamllint",
        "typos.toml",
        "book.toml",
        "lychee.toml",
        ".lycheeignore",
        "Dockerfile",
        ".dockerignore",
        "dist-workspace.toml",
        "mise.toml",
        "AGENTS.md",
        "CLAUDE.md",
        "CONTRIBUTORS.md",
        "EXAMPLECLI.md",
        "EXAMPLEWEB.md",
        "LICENSE",
        "LICENSE-MIT",
        "LICENSE-APACHE",
        "openapi-to-rust.toml",
        "research/CLAUDE.md",
        "zizmor.yml",
        ".gitattributes",
        ".gitignore",
    }
)

# Root files read by both repo-contract suites and `crates/web` integration tests.
WEB_CONTRACT_FILES: frozenset[str] = frozenset(
    {
        "Dockerfile",
        ".dockerignore",
        "openapi-to-rust.toml",
    }
)

CONTRACT_PREFIXES: tuple[str, ...] = (
    ".github/",
    ".devcontainer/",
    ".vscode/",
    ".claude/",
    ".flox/",
    "press/",
    "scripts/",
    "rules/",
    "ci/",
    "docs/",
    "nix/",
)

# Pure non-contract docs that require zero test execution in inner loop (exit 0).
# Note: `README.md` and `crates/core/README.md` are included via `#[cfg(doctest)]`
# and trigger `cargo test --doc` during `--prepush` (see `is_readme_doctest_path`).
DOCS_ONLY_EXACT: frozenset[str] = frozenset(
    {
        "README.md",
        "CHANGELOG.md",
        "PROJECTS.md",
    }
)

DOCS_ONLY_PREFIXES: tuple[str, ...] = (
    "projects/",
    "research/",
)

ZERO_OID_RE = re.compile(r"^0+$")


@dataclass(frozen=True)
class WorkspaceGraph:
    """Resolved Cargo workspace layout and reverse dependency map."""

    root: Path
    root_package: str | None
    package_dirs: dict[str, Path]
    reverse_deps: dict[str, set[str]]


@dataclass(frozen=True)
class SelectionPlan:
    """Computed test-impact selection independent of any specific test runner."""

    scope: str
    mode: str  # "none" | "docs_only" | "targeted" | "full_workspace"
    reason: str
    changed_files: list[str]
    packages: list[str]
    run_contracts: bool
    include_workspace_edges: bool
    root_package: str | None

    def effective_packages(self) -> list[str]:
        """Return all workspace packages with tests selected by this plan (deduplicated)."""
        pkgs = set(self.packages)
        if self.root_package is not None and (self.run_contracts or self.include_workspace_edges):
            pkgs.add(self.root_package)
        return sorted(pkgs)

    def to_dict(self) -> dict[str, object]:
        return {
            "scope": self.scope,
            "mode": self.mode,
            "reason": self.reason,
            "changed_files": self.changed_files,
            "packages": self.packages,
            "effective_packages": self.effective_packages(),
            "run_contracts": self.run_contracts,
            "include_workspace_edges": self.include_workspace_edges,
            "root_package": self.root_package,
        }


def run_git(
    repo_root: Path,
    *args: str,
    check: bool = True,
) -> subprocess.CompletedProcess[str]:
    """Run git with unquoted paths and no external diff drivers."""
    return subprocess.run(
        ["git", "-c", "core.quotePath=false", *args],
        cwd=repo_root,
        capture_output=True,
        text=True,
        check=check,
    )


def resolve_base_ref(repo_root: Path, explicit: str | None) -> str | None:
    """Resolve explicit base ref or fall back through origin/HEAD -> origin/main -> main."""
    candidates = [explicit] if explicit else ["refs/remotes/origin/HEAD", "origin/main", "main"]
    for ref in candidates:
        if not ref:
            continue
        res = run_git(repo_root, "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}", check=False)
        if res.returncode == 0:
            return ref
    return None


def collect_changed_files(
    repo_root: Path,
    explicit_base: str | None = None,
) -> tuple[str, list[str], str | None]:
    """Collect changed file paths (staged, unstaged, untracked) or clean-tree fallback range.

    Returns ``(scope_description, sorted_paths, fallback_reason)``.
    When ``fallback_reason`` is not ``None``, callers must fail closed to the full workspace.
    """
    head_ok = (
        run_git(repo_root, "rev-parse", "--verify", "--quiet", "HEAD^{commit}", check=False)
        .returncode
        == 0
    )
    if not head_ok:
        return "unborn-HEAD", [], "no HEAD commit -> full workspace fallback"

    if explicit_base is not None:
        base = resolve_base_ref(repo_root, explicit_base)
        if not base:
            return (
                f"explicit:{explicit_base}",
                [],
                f"unresolved base ref '{explicit_base}' -> full workspace fallback",
            )
        mb = run_git(repo_root, "merge-base", base, "HEAD", check=False)
        if mb.returncode != 0 or not mb.stdout.strip():
            return (
                f"explicit:{explicit_base}",
                [],
                f"no merge-base with '{base}' (shallow clone or unrelated history) -> full workspace fallback",
            )
        base_sha = mb.stdout.strip()
        diff_wt = run_git(
            repo_root,
            "diff",
            "--no-ext-diff",
            "--no-textconv",
            "--no-renames",
            "--name-only",
            base_sha,
            check=False,
        )
        diff_staged = run_git(
            repo_root,
            "diff",
            "--no-ext-diff",
            "--no-textconv",
            "--no-renames",
            "--name-only",
            "--cached",
            base_sha,
            check=False,
        )
        if diff_wt.returncode != 0 or diff_staged.returncode != 0:
            return f"explicit:{explicit_base}", [], "git diff failed -> full workspace fallback"
        untracked = run_git(repo_root, "ls-files", "--others", "--exclude-standard", check=False)
        files = sorted(
            {
                p
                for p in (
                    diff_wt.stdout.splitlines()
                    + diff_staged.stdout.splitlines()
                    + untracked.stdout.splitlines()
                )
                if p
            }
        )
        return f"worktree+untracked vs merge-base({explicit_base}={base_sha[:8]})", files, None

    # Union staged (index vs HEAD), unstaged (worktree vs index), and untracked so a staged edit
    # whose working copy was restored to HEAD is never masked by `git diff HEAD`.
    diff_staged = run_git(
        repo_root,
        "diff",
        "--no-ext-diff",
        "--no-textconv",
        "--no-renames",
        "--name-only",
        "--cached",
        "HEAD",
        check=False,
    )
    diff_unstaged = run_git(
        repo_root,
        "diff",
        "--no-ext-diff",
        "--no-textconv",
        "--no-renames",
        "--name-only",
        check=False,
    )
    if diff_staged.returncode != 0 or diff_unstaged.returncode != 0:
        return "worktree vs HEAD", [], "git diff HEAD failed -> full workspace fallback"
    untracked = run_git(repo_root, "ls-files", "--others", "--exclude-standard", check=False)
    wt_files = sorted(
        {
            p
            for p in (
                diff_staged.stdout.splitlines()
                + diff_unstaged.stdout.splitlines()
                + untracked.stdout.splitlines()
            )
            if p
        }
    )
    if wt_files:
        return "worktree(staged+unstaged+untracked) vs HEAD", wt_files, None

    # Clean working tree: fall back to <merge-base>..HEAD.
    base = resolve_base_ref(repo_root, None)
    if not base:
        return (
            "clean-tree(no-base)",
            [],
            "clean tree and no origin/HEAD, origin/main, or main ref -> full workspace fallback",
        )
    mb = run_git(repo_root, "merge-base", base, "HEAD", check=False)
    if mb.returncode != 0 or not mb.stdout.strip():
        return (
            f"clean-tree(no-merge-base:{base})",
            [],
            f"no merge-base with '{base}' (shallow clone or unrelated history) -> full workspace fallback",
        )
    base_sha = mb.stdout.strip()
    range_diff = run_git(
        repo_root,
        "diff",
        "--no-ext-diff",
        "--no-textconv",
        "--no-renames",
        "--name-only",
        f"{base_sha}..HEAD",
        check=False,
    )
    if range_diff.returncode != 0:
        return f"{base_sha[:8]}..HEAD", [], "git diff range failed -> full workspace fallback"
    committed_files = sorted({p for p in range_diff.stdout.splitlines() if p})
    return f"clean-tree {base_sha[:8]}..HEAD (base={base})", committed_files, None


def load_workspace_graph(repo_root: Path) -> WorkspaceGraph:
    """Build workspace member map and reverse dependency DAG from ``cargo metadata``."""
    raw = subprocess.check_output(
        ["cargo", "metadata", "--no-deps", "--offline", "--format-version", "1"],
        cwd=repo_root,
        text=True,
    )
    return parse_workspace_metadata(json.loads(raw))


def parse_workspace_metadata(meta: dict[str, object]) -> WorkspaceGraph:
    """Parse ``cargo metadata --no-deps --format-version 1`` JSON into a ``WorkspaceGraph``."""
    root = Path(str(meta["workspace_root"])).resolve()
    ws_ids = set(meta["workspace_members"])  # type: ignore[arg-type]
    packages = [p for p in meta["packages"] if p["id"] in ws_ids]  # type: ignore[attr-defined]

    package_dirs: dict[str, Path] = {}
    root_package: str | None = None
    member_names: set[str] = set()
    for pkg in packages:
        name = str(pkg["name"])
        member_names.add(name)
        pkg_dir = Path(str(pkg["manifest_path"])).resolve().parent
        package_dirs[name] = pkg_dir
        if pkg_dir == root:
            root_package = name

    reverse_deps: dict[str, set[str]] = {name: set() for name in member_names}
    for pkg in packages:
        dependent = str(pkg["name"])
        for dep in pkg.get("dependencies", []):
            dep_name = str(dep["name"])
            if dep_name in member_names and dep_name != dependent:
                reverse_deps[dep_name].add(dependent)

    return WorkspaceGraph(
        root=root,
        root_package=root_package,
        package_dirs=package_dirs,
        reverse_deps=reverse_deps,
    )


def transitive_reverse_deps(seeds: set[str], reverse_deps: dict[str, set[str]]) -> list[str]:
    """Return sorted transitive closure of ``seeds`` across ``reverse_deps``."""
    visited = set(seeds)
    stack = list(seeds)
    while stack:
        current = stack.pop()
        for nxt in reverse_deps.get(current, ()):
            if nxt not in visited:
                visited.add(nxt)
                stack.append(nxt)
    return sorted(visited)


def is_pure_docs_path(rel: str) -> bool:
    """Return True if ``rel`` is a non-contract documentation file."""
    # Contract exceptions always take precedence over documentation prefixes (e.g. `research/CLAUDE.md`).
    if rel in CONTRACT_EXACT_FILES or rel.startswith(CONTRACT_PREFIXES):
        return False
    if rel in DOCS_ONLY_EXACT or rel.startswith(DOCS_ONLY_PREFIXES):
        return True
    # Non-contract top-level or crate-local markdown docs (e.g. crates/core/README.md).
    return rel.endswith(".md")


def is_readme_doctest_path(rel: str) -> bool:
    """Return True if ``rel`` is a root or crate README compiled by ``#[cfg(doctest)]``."""
    if rel == "README.md":
        return True
    return rel.endswith("/README.md") and not rel.startswith(
        ("docs/", "projects/", "research/", ".claude/", "press/")
    )


def is_contract_test_path(rel: str) -> bool:
    """Return True if ``rel`` is a repo-contract integration test file."""
    return rel in CONTRACT_TEST_EXACT_FILES or rel.startswith(CONTRACT_TEST_PREFIXES)


def is_crate_local_test_path(rel: str, pkg_dir: Path, root: Path) -> bool:
    """Return True if ``rel`` only affects tests/examples/benches of its owning crate."""
    if pkg_dir == root:
        return rel.startswith(("tests/", "examples/", "benches/"))
    rel_in_pkg = (root / rel).resolve(strict=False).relative_to(pkg_dir).as_posix()
    return rel_in_pkg.startswith(("tests/", "examples/", "benches/"))


def _find_web_package(graph: WorkspaceGraph) -> str | None:
    for name, pdir in sorted(graph.package_dirs.items()):
        rel = pdir.relative_to(graph.root).as_posix() if pdir != graph.root else "."
        if rel == "crates/web" or name.endswith("-web"):
            return name
    return None


def classify_changes(
    scope: str,
    files: list[str],
    fallback_reason: str | None,
    graph: WorkspaceGraph,
) -> SelectionPlan:
    """Map changed repository paths to affected Cargo packages and/or ``ci-contracts``."""
    all_packages = sorted(graph.package_dirs)

    if fallback_reason is not None:
        return SelectionPlan(
            scope=scope,
            mode="full_workspace",
            reason=fallback_reason,
            changed_files=files,
            packages=all_packages,
            run_contracts=True,
            include_workspace_edges=True,
            root_package=graph.root_package,
        )

    if not files:
        return SelectionPlan(
            scope=scope,
            mode="none",
            reason="no changed files",
            changed_files=[],
            packages=[],
            run_contracts=False,
            include_workspace_edges=False,
            root_package=graph.root_package,
        )

    # Longest relative path first so nested crates (e.g. crates/core) beat workspace root `.`.
    sorted_pkgs = sorted(
        graph.package_dirs.items(),
        key=lambda kv: len(kv[1].relative_to(graph.root).parts) if kv[1] != graph.root else 0,
        reverse=True,
    )
    web_pkg = _find_web_package(graph)

    direct_pkgs: set[str] = set()
    self_only_pkgs: set[str] = set()
    run_contracts = False
    include_workspace_edges = False
    only_docs = True

    for rel in files:
        if rel in GLOBAL_CONFIG_FILES or rel.startswith(".cargo/"):
            return SelectionPlan(
                scope=scope,
                mode="full_workspace",
                reason=f"global config '{rel}'",
                changed_files=files,
                packages=all_packages,
                run_contracts=True,
                include_workspace_edges=True,
                root_package=graph.root_package,
            )

        if is_contract_test_path(rel):
            run_contracts = True
            only_docs = False
            continue

        if rel in WEB_CONTRACT_FILES:
            run_contracts = True
            if web_pkg is not None:
                direct_pkgs.add(web_pkg)
            only_docs = False
            continue

        if rel in CONTRACT_EXACT_FILES or rel.startswith(CONTRACT_PREFIXES):
            run_contracts = True
            only_docs = False
            continue

        if rel in DOCS_ONLY_EXACT or rel.startswith(DOCS_ONLY_PREFIXES):
            continue

        if rel.startswith("openapi/"):
            if web_pkg is not None:
                direct_pkgs.add(web_pkg)
                only_docs = False
                continue
            return SelectionPlan(
                scope=scope,
                mode="full_workspace",
                reason=f"openapi path '{rel}' with no web crate -> full workspace fallback",
                changed_files=files,
                packages=all_packages,
                run_contracts=True,
                include_workspace_edges=True,
                root_package=graph.root_package,
            )

        # Match changed path to owning workspace crate (handles deleted files without stat).
        abs_path = (graph.root / rel).resolve(strict=False)
        matched_pkg: str | None = None
        matched_dir: Path | None = None
        for name, pdir in sorted_pkgs:
            if pdir == graph.root:
                if rel.startswith(("src/", "tests/", "examples/", "benches/")) or rel == "build.rs":
                    matched_pkg = name
                    matched_dir = pdir
                    break
            else:
                try:
                    abs_path.relative_to(pdir)
                    matched_pkg = name
                    matched_dir = pdir
                    break
                except ValueError:
                    pass

        if matched_pkg is not None and matched_dir is not None:
            if rel.endswith(".md"):
                continue
            only_docs = False
            if is_crate_local_test_path(rel, matched_dir, graph.root):
                self_only_pkgs.add(matched_pkg)
            else:
                direct_pkgs.add(matched_pkg)
            if (rel.startswith(("src/", "crates/core/src/")) and rel.endswith(".rs")) or rel.endswith(
                ("/Cargo.toml", "/clippy.toml", "/LICENSE", "/LICENSE-MIT", "/LICENSE-APACHE")
            ):
                include_workspace_edges = True
        elif is_pure_docs_path(rel):
            continue
        else:
            return SelectionPlan(
                scope=scope,
                mode="full_workspace",
                reason=f"unclassified file '{rel}' (fail-closed)",
                changed_files=files,
                packages=all_packages,
                run_contracts=True,
                include_workspace_edges=True,
                root_package=graph.root_package,
            )

    if only_docs and not direct_pkgs and not self_only_pkgs and not run_contracts:
        return SelectionPlan(
            scope=scope,
            mode="docs_only",
            reason=f"docs-only ({len(files)} file(s))",
            changed_files=files,
            packages=[],
            run_contracts=False,
            include_workspace_edges=False,
            root_package=graph.root_package,
        )

    affected = sorted(set(transitive_reverse_deps(direct_pkgs, graph.reverse_deps)) | self_only_pkgs)
    touched_pkgs = direct_pkgs | self_only_pkgs
    reason_parts: list[str] = []
    if touched_pkgs:
        reason_parts.append(f"{len(files)} file(s) touching {','.join(sorted(touched_pkgs))}")
    if run_contracts:
        reason_parts.append("repo-contract inputs")
    return SelectionPlan(
        scope=scope,
        mode="targeted",
        reason="; ".join(reason_parts) or f"{len(files)} changed file(s)",
        changed_files=files,
        packages=affected,
        run_contracts=run_contracts,
        include_workspace_edges=include_workspace_edges,
        root_package=graph.root_package,
    )


def build_nextest_command(plan: SelectionPlan) -> list[str] | None:
    """Build a single feature-unification-preserving ``cargo nextest`` command."""
    if plan.mode in ("none", "docs_only"):
        return None

    base_cmd = [
        "cargo",
        "nextest",
        "run",
        "--locked",
        "--workspace",
        "--profile",
        "tdd",
        "--no-tests=pass",
    ]
    if plan.mode == "full_workspace":
        return base_cmd

    all_contracts_regex = "|".join(CONTRACT_BINARY_NAMES)
    root = plan.root_package

    clauses: list[str] = []
    if plan.packages:
        pkg_expr = " | ".join(f"package(={pkg})" for pkg in plan.packages)
        if root is not None and root in plan.packages and not plan.run_contracts:
            clauses.append(
                f"(({pkg_expr}) & not (package(={root}) & binary(/^({all_contracts_regex})$/)))"
            )
        else:
            clauses.append(f"({pkg_expr})")

    if plan.run_contracts and root is not None:
        if root not in plan.packages:
            clauses.append(f"(package(={root}) & binary(/^({all_contracts_regex})$/))")
    elif plan.include_workspace_edges and root is not None:
        clauses.append(f"(package(={root}) & binary(=contracts) & test(/^workspace_edges::/))")

    if not clauses:
        return base_cmd

    filter_expr = " | ".join(clauses)
    return [*base_cmd, "-E", filter_expr]


def format_rationale(plan: SelectionPlan) -> str:
    """Format the mandatory single-line rationale printed before running tests."""
    if plan.mode == "none":
        return f"[test-changed] scope={plan.scope} | reason={plan.reason} | targets=none (exit 0)"
    if plan.mode == "docs_only":
        return f"[test-changed] scope={plan.scope} | reason={plan.reason} | targets=none (exit 0)"
    if plan.mode == "full_workspace":
        return f"[test-changed] scope={plan.scope} | reason={plan.reason} | targets=--workspace"

    targets: list[str] = []
    if plan.packages:
        targets.append("crates=" + ",".join(plan.packages))
    if plan.run_contracts:
        targets.append("ci-contracts")
    elif plan.include_workspace_edges:
        targets.append("workspace_edges")
    return f"[test-changed] scope={plan.scope} | reason={plan.reason} | targets={' + '.join(targets)}"


def collect_pushed_files(
    repo_root: Path,
    remote: str,
    stdin_text: str,
) -> tuple[str, list[str], bool, str | None]:
    """Collect files modified by commits being pushed in a git ``pre-push`` hook.

    Returns ``(scope, files, deletion_only, fallback_reason)``.
    """
    lines = [ln.strip() for ln in stdin_text.splitlines() if ln.strip()]
    if not lines:
        # Manual `lefthook run pre-push` without stdin: compare merge-base..HEAD.
        base = resolve_base_ref(repo_root, None)
        if not base:
            return "pre-push(no-stdin)", [], False, "no stdin refs and no base ref"
        mb = run_git(repo_root, "merge-base", base, "HEAD", check=False)
        if mb.returncode != 0 or not mb.stdout.strip():
            return "pre-push(no-stdin)", [], False, f"no merge-base with '{base}'"
        base_sha = mb.stdout.strip()
        diff = run_git(
            repo_root,
            "diff",
            "--no-ext-diff",
            "--no-textconv",
            "--no-renames",
            "--name-only",
            f"{base_sha}..HEAD",
            check=False,
        )
        if diff.returncode != 0:
            return f"pre-push({base_sha[:8]}..HEAD)", [], False, "git diff failed"
        files = sorted({p for p in diff.stdout.splitlines() if p})
        return f"pre-push {base_sha[:8]}..HEAD", files, False, None

    known = "--remotes"
    if remote:
        has_remote_refs = run_git(
            repo_root, "for-each-ref", "--count=1", f"refs/remotes/{remote}/", check=False
        )
        if has_remote_refs.returncode == 0 and has_remote_refs.stdout.strip():
            known = f"--remotes={remote}"

    changed: set[str] = set()
    non_deletion_refs = 0
    for line in lines:
        parts = line.split()
        if len(parts) < 4:
            return "pre-push(malformed-stdin)", [], False, f"malformed pre-push ref line '{line}'"
        _local_ref, local_oid, _remote_ref, remote_oid = parts[:4]
        if ZERO_OID_RE.match(local_oid):
            continue
        non_deletion_refs += 1

        if (
            not ZERO_OID_RE.match(remote_oid)
            and run_git(
                repo_root, "cat-file", "-e", f"{remote_oid}^{{commit}}", check=False
            ).returncode
            == 0
        ):
            diff = run_git(
                repo_root,
                "diff",
                "--no-ext-diff",
                "--no-textconv",
                "--no-renames",
                "--name-only",
                f"{remote_oid}..{local_oid}",
                check=False,
            )
            if diff.returncode != 0:
                return "pre-push", [], False, f"git diff {remote_oid[:8]}..{local_oid[:8]} failed"
            changed.update(p for p in diff.stdout.splitlines() if p)
            continue

        rev_list = run_git(repo_root, "rev-list", local_oid, "--not", known, check=False)
        if rev_list.returncode != 0:
            return "pre-push", [], False, f"git rev-list {local_oid[:8]} failed"
        commits = [c for c in rev_list.stdout.splitlines() if c]
        if not commits:
            continue
        log = run_git(
            repo_root,
            "log",
            "--no-ext-diff",
            "--no-textconv",
            "--no-renames",
            "--name-only",
            "--pretty=format:",
            "-m",
            local_oid,
            "--not",
            known,
            check=False,
        )
        if log.returncode != 0:
            return "pre-push", [], False, f"git log {local_oid[:8]} failed"
        paths = [p for p in log.stdout.splitlines() if p]
        if not paths:
            return "pre-push", [], False, f"empty path list for {len(commits)} pushed commit(s)"
        changed.update(paths)

    if non_deletion_refs == 0:
        return "pre-push(delete-only)", [], True, None
    return f"pre-push({non_deletion_refs} ref(s))", sorted(changed), False, None


def run_prepush(repo_root: Path, remote: str, mode: str, dry_run: bool) -> int:
    """Execute the outer-loop ``pre-push`` gate with docs-only fast-skip."""
    stdin_text = "" if sys.stdin.isatty() else sys.stdin.read()
    scope, files, deletion_only, fallback_reason = collect_pushed_files(
        repo_root, remote, stdin_text
    )

    if deletion_only:
        print(f"[pre-push] scope={scope} | deleting remote ref(s) only -> skipping tests")
        return 0

    if fallback_reason is None and not files:
        print(f"[pre-push] scope={scope} | no new files in pushed commits -> skipping tests")
        return 0

    if fallback_reason is None and all(is_pure_docs_path(f) for f in files):
        readme_doctests = [f for f in files if is_readme_doctest_path(f)]
        if not readme_doctests:
            print(
                f"[pre-push] scope={scope} | strictly docs-only ({len(files)} file(s)) -> skipping tests"
            )
            return 0
        if mode != "full":
            print(
                f"[pre-push] scope={scope} | README doctest change ({', '.join(readme_doctests)}) "
                "| running `cargo test --doc --locked --workspace`",
                flush=True,
            )
            if dry_run:
                return 0
            return subprocess.call(
                ["cargo", "test", "--doc", "--locked", "--workspace"],
                cwd=repo_root,
            )

    recipe = "test" if mode == "full" else "test-prepush"
    reason = fallback_reason or f"{len(files)} non-doc file(s) changed"
    print(f"[pre-push] scope={scope} | reason={reason} | running `just {recipe}`", flush=True)
    if dry_run:
        return 0
    return subprocess.call(["just", recipe], cwd=repo_root)


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="test_changed.py",
        description="Diff-scoped selective test runner for Cargo workspaces.",
    )
    parser.add_argument(
        "base",
        nargs="?",
        default=None,
        help="Optional base git ref (overrides default working-tree + clean-tree merge-base detection).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print rationale and resolved command without executing tests.",
    )
    parser.add_argument(
        "--list-packages",
        action="store_true",
        help="Print affected workspace package names (one per line) and exit 0.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="emit_json",
        help="Print the structured selection plan as JSON and exit 0.",
    )
    parser.add_argument(
        "--prepush",
        action="store_true",
        help="Run outer-loop pre-push docs-only fast-skip check and test gate.",
    )
    parser.add_argument(
        "--remote",
        default="",
        help="Remote name passed by git pre-push hook (used with --prepush).",
    )
    parser.add_argument(
        "--mode",
        default="1",
        choices=("1", "true", "yes", "on", "full"),
        help="Pre-push test mode: default single-pass+doctests (1) or full 7-pass matrix (full).",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None, repo_root: Path | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    root = (repo_root or Path.cwd()).resolve()

    if args.prepush:
        return run_prepush(root, remote=args.remote, mode=args.mode, dry_run=args.dry_run)

    scope, files, fallback_reason = collect_changed_files(root, explicit_base=args.base)
    graph = load_workspace_graph(root)
    plan = classify_changes(scope, files, fallback_reason, graph)
    cmd = build_nextest_command(plan)

    if args.emit_json:
        payload = plan.to_dict()
        payload["command"] = cmd
        print(json.dumps(payload, indent=2))
        return 0

    if args.list_packages:
        for pkg in plan.effective_packages():
            print(pkg)
        return 0

    print(format_rationale(plan), flush=True)
    if cmd is None:
        return 0

    if args.dry_run:
        print(f"[test-changed] dry-run command: {' '.join(cmd)}")
        return 0

    env = os.environ.copy()
    return subprocess.call(cmd, cwd=root, env=env)


if __name__ == "__main__":
    sys.exit(main())
