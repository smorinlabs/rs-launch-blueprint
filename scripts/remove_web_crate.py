#!/usr/bin/env python3
"""Idempotently remove the optional web service crate and coupled files (TP-05).

Works both in the blueprint repository and in stamped child repositories without
hardcoding project identity names.
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
import tomllib
from pathlib import Path

REMOVE_PATHS: tuple[str, ...] = (
    "crates/web",
    "Dockerfile",
    ".dockerignore",
    "openapi",
    "openapi-to-rust.toml",
    "EXAMPLEWEB.md",
    ".github/workflows/publish-container.yml",
    "scripts/publish_container.py",
    "scripts/sync_generated.py",
    "docs/reference/web-api-reference.md",
)


def _read_web_package_names(root: Path) -> set[str]:
    names: set[str] = set()
    web_manifest = root / "crates/web/Cargo.toml"
    if web_manifest.is_file():
        doc = tomllib.loads(web_manifest.read_text(encoding="utf-8"))
        name = doc.get("package", {}).get("name")
        if isinstance(name, str) and name:
            names.add(name)
    source_cfg = root / "press/press-source.toml"
    if source_cfg.is_file():
        doc = tomllib.loads(source_cfg.read_text(encoding="utf-8"))
        identity = doc.get("identity", {})
        for key in ("repo_name", "package_name"):
            val = identity.get(key)
            if isinstance(val, str) and val:
                names.add(f"{val}-web")
    return names


def _strip_cargo_web_member(text: str) -> str:
    # 1. Remove standalone multiline array entries with or without trailing comma.
    updated = re.sub(
        r'^[ \t]*"crates/web",[ \t]*\r?\n', "", text, flags=re.MULTILINE
    )
    updated = re.sub(
        r',([ \t]*\r?\n)[ \t]*"crates/web"[ \t]*(?=\r?\n[ \t]*\])',
        r"\1",
        updated,
        flags=re.MULTILINE,
    )
    updated = re.sub(
        r'^[ \t]*"crates/web"[ \t]*\r?\n', "", updated, flags=re.MULTILINE
    )
    # 2. Remove inline array entries inside members / default-members lists.
    def strip_inline_array(match: re.Match[str]) -> str:
        prefix, body, suffix = match.group(1), match.group(2), match.group(3)
        if '"crates/web"' not in body and "'crates/web'" not in body:
            return match.group(0)
        items = [item.strip() for item in body.split(",") if item.strip()]
        kept = [item for item in items if item not in ('"crates/web"', "'crates/web'")]
        return f"{prefix}{', '.join(kept)}{suffix}"

    updated = re.sub(
        r"^([ \t]*(?:default-)?members[ \t]*=[ \t]*\[)([^\r\n\]]*)(\][ \t]*)$",
        strip_inline_array,
        updated,
        flags=re.MULTILINE,
    )
    doc = tomllib.loads(updated)
    workspace = doc.get("workspace", {})
    for field in ("members", "default-members"):
        vals = workspace.get(field)
        if isinstance(vals, list) and "crates/web" in vals:
            raise ValueError(
                f"Cargo.toml workspace.{field} still contains 'crates/web' after stripping"
            )
    return updated


# press:template-only start
def _strip_press_rules_web_edit(text: str) -> str:
    pattern = re.compile(
        r'\[\[edit\]\]\r?\nfile = "crates/web/Cargo\.toml"\r?\n'
        r"(?:(?!\[)[^\r\n]+\r?\n)*(?:[ \t]*\r?\n)*"
    )
    return pattern.sub("", text)


# press:template-only end
def _strip_dependabot_docker(text: str) -> str:
    # Remove only the rust-and-images entry under multi-ecosystem-groups:, keeping
    # sibling groups intact and dropping the top-level header only when empty.
    meg_re = re.compile(
        r"((?:#[^\n]*\r?\n)*)(multi-ecosystem-groups:\r?\n)((?:[ \t]+[^\n]*\r?\n|\r?\n)*)"
    )

    def strip_meg(match: re.Match[str]) -> str:
        comments, header, body = match.group(1), match.group(2), match.group(3)
        lines = body.splitlines(keepends=True)
        kept_lines: list[str] = []
        skip_indent: int | None = None
        for line in lines:
            stripped = line.lstrip(" \t")
            if not stripped.strip():
                if skip_indent is None:
                    kept_lines.append(line)
                continue
            indent = len(line) - len(stripped)
            if skip_indent is not None:
                if indent > skip_indent:
                    continue
                skip_indent = None
            if re.match(r"rust-and-images\s*:", stripped):
                skip_indent = indent
                continue
            kept_lines.append(line)
        kept_body = "".join(kept_lines)
        if any(ln.strip() and not ln.lstrip().startswith("#") for ln in kept_lines):
            return f"{comments}{header}{kept_body}"
        return ""

    text = meg_re.sub(strip_meg, text, count=1)

    # Remove the docker ecosystem block (and its adjacent comment line).
    text = re.sub(
        r"(?:[ \t]*#[^\n]*Dockerfile[^\n]*\r?\n)?"
        r'[ \t]*- package-ecosystem: ["\']docker["\']\r?\n'
        r"(?:[ \t]{4,}[^\n]*\r?\n)*\r?\n?",
        "",
        text,
    )
    # Convert rust-toolchain from multi-ecosystem-group to standalone weekly schedule
    # with commit-message prefix and grouped patterns so commitlint_bot passes.
    rt_pattern = re.compile(
        r'([ \t]*- package-ecosystem: ["\']rust-toolchain["\']\r?\n'
        r'[ \t]+directory: ["\']/["\']\r?\n)'
        r'[ \t]+multi-ecosystem-group: ["\']rust-and-images["\']\r?\n'
        r'(?:[ \t]+patterns:[^\n]*\r?\n)?'
    )
    text = rt_pattern.sub(
        r"\1"
        '    schedule:\n'
        '      interval: "weekly"\n'
        '      day: "monday"\n'
        '    commit-message:\n'
        '      prefix: "chore"\n'
        '      include: "scope"\n'
        '    groups:\n'
        '      rust-toolchain:\n'
        '        applies-to: version-updates\n'
        '        patterns: ["*"]\n',
        text,
    )
    return text


def _strip_summary_web_ref(text: str) -> str:
    return re.sub(
        r"^[^\n]*\(reference/web-api-reference\.md\)[^\n]*\r?\n",
        "",
        text,
        flags=re.MULTILINE,
    )


def _strip_example_cli_web_row(text: str) -> str:
    return re.sub(
        r"^\|[ \t]*`crates/web/`[^\n]*\r?\n",
        "",
        text,
        flags=re.MULTILINE,
    )


def _strip_readme_web_refs(text: str) -> str:
    # Blueprint layout: remove the Optional Web Service section up to the next H2.
    text = re.sub(
        r"^## Optional Web Service[^\n]*\r?\n.*?(?=^## |\Z)",
        "",
        text,
        flags=re.MULTILINE | re.DOTALL,
    )
    # Stamped stub layout: remove the crates/web bullet line.
    text = re.sub(
        r"^[ \t]*-[ \t]+`crates/web/`[^\n]*\r?\n",
        "",
        text,
        flags=re.MULTILINE,
    )
    # Clean residual crates/web mention in the bacon bullet and any stray EXAMPLEWEB link line.
    text = text.replace("for `crates/web` and ", "for ")
    text = re.sub(
        r"^[^\n]*\[EXAMPLEWEB\.md\]\(EXAMPLEWEB\.md\)[^\n]*\r?\n",
        "",
        text,
        flags=re.MULTILINE,
    )
    return text


# press:template-only start
def _strip_stub_readme_web_line(text: str) -> str:
    return re.sub(
        r"^[ \t]*-[ \t]+`crates/web/`[^\n]*\r?\n",
        "",
        text,
        flags=re.MULTILINE,
    )


# press:template-only end
def _strip_publish_yml_web_manifest(text: str) -> str:
    return re.sub(
        r'^[ \t]*"crates/web/Cargo\.toml",[ \t]*\r?\n',
        "",
        text,
        flags=re.MULTILINE,
    )


def _strip_packed_guard_web_pkg(text: str, web_names: set[str]) -> str:
    if web_names:
        block_re = re.compile(
            r"(non_publishable_workspace_packages=\(\r?\n)(.*?)(\))",
            flags=re.DOTALL,
        )

        def replace_block(match: re.Match[str]) -> str:
            body = match.group(2)
            kept = [
                line
                for line in body.splitlines(keepends=True)
                if line.strip().strip("\"'") not in web_names
            ]
            return f"{match.group(1)}{''.join(kept)}{match.group(3)}"

        text = block_re.sub(replace_block, text, count=1)

    # Ensure Bash 3.2 `set -u` safety when the private package array becomes empty.
    unguarded = re.compile(
        r'^(for private_pkg in "\$\{non_publishable_workspace_packages\[@\]\}"; do\r?\n'
        r".*?\r?\ndone\r?\n)",
        flags=re.MULTILINE | re.DOTALL,
    )
    if 'if [ "${#non_publishable_workspace_packages[@]}" -gt 0 ]; then' not in text:
        def guard_loop(match: re.Match[str]) -> str:
            indented = "".join(
                f"  {ln}" if ln.strip() else ln
                for ln in match.group(1).splitlines(keepends=True)
            )
            return (
                'if [ "${#non_publishable_workspace_packages[@]}" -gt 0 ]; then\n'
                f"{indented}"
                "fi\n"
            )

        text = unguarded.sub(guard_loop, text, count=1)
    return text


def remove_web_crate(root: Path, *, dry_run: bool = False) -> list[str]:
    """Remove optional web crate files and update coupled manifests/docs."""
    actions: list[str] = []
    web_names = _read_web_package_names(root)

    # Compute and validate coupled edits BEFORE deleting any files so a custom
    # package name in crates/web/Cargo.toml is never lost on a partial failure.
    file_edits: tuple[tuple[str, str | None], ...] = (
        (
            "Cargo.toml",
            _strip_cargo_web_member(
                (root / "Cargo.toml").read_text(encoding="utf-8")
            )
            if (root / "Cargo.toml").is_file()
            else None,
        ),
        # press:template-only start
        (
            "press/press-rules.toml",
            _strip_press_rules_web_edit(
                (root / "press/press-rules.toml").read_text(encoding="utf-8")
            )
            if (root / "press/press-rules.toml").is_file()
            else None,
        ),
        # press:template-only end
        (
            ".github/dependabot.yml",
            _strip_dependabot_docker(
                (root / ".github/dependabot.yml").read_text(encoding="utf-8")
            )
            if (root / ".github/dependabot.yml").is_file()
            else None,
        ),
        (
            ".github/workflows/publish.yml",
            _strip_publish_yml_web_manifest(
                (root / ".github/workflows/publish.yml").read_text(encoding="utf-8")
            )
            if (root / ".github/workflows/publish.yml").is_file()
            else None,
        ),
        (
            "docs/SUMMARY.md",
            _strip_summary_web_ref(
                (root / "docs/SUMMARY.md").read_text(encoding="utf-8")
            )
            if (root / "docs/SUMMARY.md").is_file()
            else None,
        ),
        (
            "EXAMPLECLI.md",
            _strip_example_cli_web_row(
                (root / "EXAMPLECLI.md").read_text(encoding="utf-8")
            )
            if (root / "EXAMPLECLI.md").is_file()
            else None,
        ),
        (
            "README.md",
            _strip_readme_web_refs(
                (root / "README.md").read_text(encoding="utf-8")
            )
            if (root / "README.md").is_file()
            else None,
        ),
        # press:template-only start
        (
            "press/stubs/readme.md",
            _strip_stub_readme_web_line(
                (root / "press/stubs/readme.md").read_text(encoding="utf-8")
            )
            if (root / "press/stubs/readme.md").is_file()
            else None,
        ),
        # press:template-only end
        (
            "scripts/check-packed-artifacts.sh",
            _strip_packed_guard_web_pkg(
                (root / "scripts/check-packed-artifacts.sh").read_text(
                    encoding="utf-8"
                ),
                web_names,
            )
            if (root / "scripts/check-packed-artifacts.sh").is_file()
            else None,
        ),
    )

    for rel, updated in file_edits:
        if updated is None:
            continue
        target = root / rel
        original = target.read_text(encoding="utf-8")
        if updated != original:
            actions.append(f"update {rel}")
            if not dry_run:
                target.write_text(updated, encoding="utf-8")

    for rel in REMOVE_PATHS:
        path = root / rel
        if path.is_symlink() or path.is_file():
            actions.append(f"remove file {rel}")
            if not dry_run:
                path.unlink()
        elif path.is_dir():
            actions.append(f"remove dir {rel}/")
            if not dry_run:
                shutil.rmtree(path)

    return actions


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        default=Path("."),
        help="Repository root directory (default: current directory).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print planned removals and edits without modifying files.",
    )
    args = parser.parse_args(argv)
    root = args.root.resolve()
    actions = remove_web_crate(root, dry_run=args.dry_run)
    prefix = "would " if args.dry_run else ""
    if not actions:
        print("No web crate files or coupled entries found (already removed).")
        return 0
    for action in actions:
        print(f"{prefix}{action}")
    if not args.dry_run:
        print(
            "Next: remove any custom web/docker-web/oasdiff steps from "
            ".github/workflows/ci.yml, Justfile, and contract tests, then run "
            "`cargo update --workspace --offline && just check && just lib-check`."
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
