#!/usr/bin/env python3
"""Reset a workspace Cargo manifest and intra-workspace path dependency pins to 0.1.0.

Invoked by Template Press (`press/press-rules.toml` `[[edit]]` rules) during
stamping so newly generated repositories always start at `0.1.0` even after the
blueprint template advances to `0.2.0`, `1.0.0`, or later releases.
"""

from __future__ import annotations

import re
import sys
import tomllib
from pathlib import Path

TARGET_VERSION = "0.1.0"
SECTION_RE = re.compile(r"^\s*\[([^\[\]]+)\]\s*(?:#.*)?$")
PACKAGE_VERSION_RE = re.compile(r'^(\s*version\s*=\s*")[^"]+(".*)$')
INLINE_PATH_DEP_RE = re.compile(
    r'^(?P<prefix>.*\{[^}]*\bversion\s*=\s*")[^"]+(?P<mid>"[^}]*\bpath\s*=\s*"[^"]+"[^}]*\}.*)$'
)
INLINE_PATH_FIRST_RE = re.compile(
    r'^(?P<prefix>.*\{[^}]*\bpath\s*=\s*"[^"]+"[^}]*\bversion\s*=\s*")[^"]+(?P<suffix>"[^}]*\}.*)$'
)


def is_deps_section(section: str) -> bool:
    """Return True for any Cargo dependency table header."""
    leaf = section.rsplit(".", 1)[-1].strip()
    return leaf in {"dependencies", "dev-dependencies", "build-dependencies"}


def reset_manifest_text(text: str) -> str:
    """Reset `[package].version` and intra-workspace path dep versions to 0.1.0."""
    section = ""
    out_lines: list[str] = []
    for line in text.splitlines(keepends=True):
        sec_match = SECTION_RE.match(line)
        if sec_match:
            section = sec_match.group(1).strip()
            out_lines.append(line)
            continue

        if section == "package":
            ver_match = PACKAGE_VERSION_RE.match(line)
            if ver_match:
                out_lines.append(
                    f"{ver_match.group(1)}{TARGET_VERSION}{ver_match.group(2)}\n"
                    if line.endswith("\n")
                    else f"{ver_match.group(1)}{TARGET_VERSION}{ver_match.group(2)}"
                )
                continue

        if is_deps_section(section):
            dep_match = INLINE_PATH_DEP_RE.match(line)
            if dep_match:
                newline = "\n" if line.endswith("\n") else ""
                out_lines.append(
                    f"{dep_match.group('prefix')}{TARGET_VERSION}{dep_match.group('mid')}{newline}"
                )
                continue
            path_first_match = INLINE_PATH_FIRST_RE.match(line)
            if path_first_match:
                newline = "\n" if line.endswith("\n") else ""
                out_lines.append(
                    f"{path_first_match.group('prefix')}{TARGET_VERSION}{path_first_match.group('suffix')}{newline}"
                )
                continue

        out_lines.append(line)

    updated = "".join(out_lines)
    parsed = tomllib.loads(updated)
    pkg_ver = parsed.get("package", {}).get("version")
    if pkg_ver != TARGET_VERSION:
        raise SystemExit(
            f"expected [package].version == {TARGET_VERSION!r}, got {pkg_ver!r}"
        )
    return updated


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        raise SystemExit("usage: reset_workspace_version.py <Cargo.toml path>")
    path = Path(argv[1])
    original = path.read_text(encoding="utf-8")
    updated = reset_manifest_text(original)
    if updated != original:
        path.write_text(updated, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
