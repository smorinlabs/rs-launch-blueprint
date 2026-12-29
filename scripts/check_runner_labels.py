#!/usr/bin/env python3
"""Check that every job picks its runner through a repository variable (R09, OV-22).

Changing runner provider must be a settings change, never an edit to a workflow. Each
`runs-on` must therefore be one of the exact expressions below, which fall back to a
GitHub-hosted runner when the variable is unset. Jobs in a workflow that can receive a
configured secret may use only `RUNNER_PROTECTED_*`, which stay unset. So may the jobs that
publish without one, but only `tests/contracts/workflows_contract.rs` checks those.

Usage: check_runner_labels.py [workflow-directory]
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ORDINARY = {
    "${{ vars.RUNNER_UBUNTU || 'ubuntu-latest' }}",
    "${{ vars.RUNNER_UBUNTU || 'ubuntu-slim' }}",
    "${{ matrix.os == 'macos' && (vars.RUNNER_MACOS || 'macos-latest')"
    " || vars.RUNNER_UBUNTU || 'ubuntu-latest' }}",
}
PROTECTED = {
    "${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}",
    "${{ vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-slim' }}",
    "${{ matrix.os == 'macos' && (vars.RUNNER_PROTECTED_MACOS || 'macos-latest')"
    " || vars.RUNNER_PROTECTED_UBUNTU || 'ubuntu-latest' }}",
}
# Copied unchanged from smorinlabs/difftree-action, whose header asks for this exception.
LITERAL_EXCEPTIONS = {"difftree-pr-comment.yml": {"ubuntu-latest"}}

RUNS_ON = re.compile(r"^\s*(?:-\s+)?[\"']?runs-on[\"']?\s*:\s*(.*?)\s*$")
# Any configured secret, or the whole context as in `toJSON(secrets)`.
CONFIGURED_SECRET = re.compile(
    r"\bsecrets\s*(?:\.\s*(?!GITHUB_TOKEN\b)\w|\[|:\s*inherit\b)"
    r"|\$\{\{[^}]*\bsecrets\s*[)}]"
)


def check_workflow(name: str, text: str) -> list[str]:
    """Return one message for each `runs-on` that breaks the rule."""
    code = [
        (number, line)
        for number, line in enumerate(text.splitlines(), 1)
        if not line.lstrip().startswith("#")
    ]
    protected_only = any(CONFIGURED_SECRET.search(line) for _, line in code)
    allowed = PROTECTED if protected_only else ORDINARY | PROTECTED
    allowed = allowed | LITERAL_EXCEPTIONS.get(name, set())
    problems = []
    for number, line in code:
        match = RUNS_ON.match(line)
        if match is None:
            continue
        value = re.sub(r"\s+#.*$", "", match.group(1))
        if value in allowed:
            continue
        reason = (
            "this workflow can receive a configured secret, so use a RUNNER_PROTECTED_* variable"
            if protected_only
            else "use a RUNNER_* repository variable with a GitHub-hosted default"
        )
        problems.append(f"{name}:{number}: runs-on `{value}`: {reason} (R09, docs/adr/0006)")
    return problems


def main(argv: list[str]) -> int:
    directory = Path(argv[1]) if len(argv) > 1 else Path(".github/workflows")
    files = sorted([*directory.glob("*.yml"), *directory.glob("*.yaml")])
    if not files:
        print(f"FAIL [R09 runner labels]: no workflows in {directory}", file=sys.stderr)
        return 1
    problems = [p for f in files for p in check_workflow(f.name, f.read_text(encoding="utf-8"))]
    for problem in problems:
        print(f"FAIL [R09 runner labels]: {problem}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
