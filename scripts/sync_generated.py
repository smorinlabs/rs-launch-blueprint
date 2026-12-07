#!/usr/bin/env python3
"""Dual-hash idempotent synchronization for generated code directories.

Verifies both:
1. the SHA-256 of the declared input files/directories plus optional generator
   tool version output, and
2. the SHA-256 of every generated file inside ``--output-dir``.

When both hashes match the canonical JSON stamp (``{"inputs": ..., "output": ...}``),
the output directory is already up to date and regeneration is skipped completely,
preserving all file mtimes so incremental downstream builds (such as Cargo) stay
fresh. On any input edit, rename, deletion, generator version upgrade, output
tampering, missing required file, symlink, or corrupt stamp, this script cleanly
wipes ``--output-dir`` before re-running the generator and updates the stamp only
after the regenerated output passes validation.

Uses Python 3.11+ standard library only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path


class StaleGeneratedError(RuntimeError):
    """Raised in ``--check`` mode when generated output is missing or out of date."""


@dataclass(frozen=True)
class SyncResult:
    """Result returned by :func:`sync_generated`."""

    inputs_hash: str
    output_hash: str
    generated: bool
    skipped_by_env: bool = False


def _shell_executable() -> str | None:
    return shutil.which("bash")


def detect_tool_version(repo_root: Path, version_cmd: str) -> str:
    """Run ``version_cmd`` and return its non-empty stdout/stderr version string."""
    proc = subprocess.run(
        version_cmd,
        shell=True,
        executable=_shell_executable(),
        cwd=repo_root,
        check=True,
        capture_output=True,
        text=True,
    )
    parts = [part for part in (proc.stdout.strip(), proc.stderr.strip()) if part]
    version = "\n".join(parts)
    if not version:
        raise RuntimeError(f"version command produced empty output: {version_cmd!r}")
    return version


def _validate_output_dir(repo_root: Path, output_dir: Path) -> Path:
    """Validate that ``output_dir`` stays strictly inside ``repo_root`` without traversal."""
    resolved_root = repo_root.resolve()
    raw = str(output_dir).strip()
    if not raw:
        raise ValueError("output_dir must not be empty")
    if ".." in output_dir.parts:
        raise ValueError(f"output_dir must not contain parent traversal ('..'): {output_dir}")

    if not output_dir.is_absolute():
        if not output_dir.parts:
            raise ValueError("output_dir must be a subdirectory strictly inside repo_root")
        cur = resolved_root
        for part in output_dir.parts[:-1]:
            cur = cur / part
            if cur.is_symlink():
                raise ValueError(f"output_dir ancestor must not be a symlink: {cur}")
        candidate = resolved_root / output_dir
    else:
        candidate = output_dir

    if not candidate.name or candidate.name == ".":
        raise ValueError("output_dir must be a subdirectory strictly inside repo_root")

    parent_resolved = candidate.parent.resolve()
    checked = parent_resolved / candidate.name
    if checked == resolved_root or not checked.is_relative_to(resolved_root):
        raise ValueError(
            f"output_dir {output_dir} escapes repository root {resolved_root}"
        )
    return checked


def _validate_stamp_file(repo_root: Path, stamp_file: Path) -> Path:
    raw = str(stamp_file).strip()
    if not raw:
        raise ValueError("stamp path must not be empty")
    return stamp_file if stamp_file.is_absolute() else repo_root / stamp_file


def _validate_required_file(relpath: str) -> Path:
    if not relpath or not relpath.strip():
        raise ValueError("required_file must not be empty")
    rel = Path(relpath)
    if rel.is_absolute() or ".." in rel.parts:
        raise ValueError(f"required_file must be a relative path inside output_dir: {relpath!r}")
    return rel


def _validate_exclude(relpath: str) -> str:
    if not relpath or not relpath.strip():
        raise ValueError("exclude path must not be empty")
    rel = Path(relpath)
    if rel.is_absolute() or ".." in rel.parts or not rel.parts or rel.as_posix() == ".":
        raise ValueError(f"exclude path must be a relative path inside output_dir: {relpath!r}")
    return rel.as_posix()


def _is_excluded(rel_posix: str, excluded_set: frozenset[str]) -> bool:
    if not excluded_set:
        return False
    if rel_posix in excluded_set:
        return True
    return any(rel_posix.startswith(f"{prefix}/") for prefix in excluded_set)


def _clean_output_dir(output_dir: Path, excluded_set: frozenset[str]) -> None:
    """Remove generated files in ``output_dir`` while preserving ``excluded_set`` paths."""
    if output_dir.is_symlink():
        output_dir.unlink()
        return
    if not output_dir.exists():
        return
    if not output_dir.is_dir():
        raise ValueError(f"output_dir exists and is not a directory: {output_dir}")
    if not excluded_set:
        shutil.rmtree(output_dir)
        return

    preserve_ancestors: set[str] = set()
    for ex in excluded_set:
        parts = Path(ex).parts
        for idx in range(1, len(parts)):
            preserve_ancestors.add(Path(*parts[:idx]).as_posix())

    def _prune(cur: Path, rel_prefix: str) -> None:
        for entry in list(cur.iterdir()):
            rel = entry.name if not rel_prefix else f"{rel_prefix}/{entry.name}"
            if rel in excluded_set:
                continue
            if rel in preserve_ancestors and entry.is_dir() and not entry.is_symlink():
                _prune(entry, rel)
            elif entry.is_symlink() or not entry.is_dir():
                entry.unlink(missing_ok=True)
            else:
                shutil.rmtree(entry)

    _prune(output_dir, "")


def compute_inputs_hash(
    repo_root: Path,
    inputs: Sequence[Path | str],
    *,
    tool_version: str | None = None,
) -> str:
    """Compute a deterministic SHA-256 over optional ``tool_version`` and all ``inputs``."""
    resolved_root = repo_root.resolve()
    if not inputs:
        raise ValueError("at least one input path is required")

    file_map: dict[str, Path] = {}
    for raw_input in inputs:
        inp_path = Path(raw_input)
        resolved = inp_path if inp_path.is_absolute() else resolved_root / inp_path
        if resolved.is_file():
            collected = [resolved]
        elif resolved.is_dir():
            collected = []
            for dirpath, dirnames, filenames in os.walk(resolved, followlinks=False):
                dirnames.sort()
                filenames.sort()
                base = Path(dirpath)
                for fname in filenames:
                    entry = base / fname
                    if entry.is_file():
                        collected.append(entry)
        else:
            raise FileNotFoundError(f"missing input path: {resolved}")

        for path in collected:
            resolved_file = path.resolve()
            if resolved_file.is_relative_to(resolved_root):
                key = resolved_file.relative_to(resolved_root).as_posix()
            else:
                key = resolved_file.as_posix()
            file_map[key] = resolved_file

    hasher = hashlib.sha256()
    if tool_version is not None:
        ver_bytes = tool_version.strip().encode("utf-8")
        hasher.update(
            b"version:" + str(len(ver_bytes)).encode("ascii") + b":" + ver_bytes + b"\0"
        )

    for key in sorted(file_map):
        key_bytes = key.encode("utf-8")
        data = file_map[key].read_bytes()
        hasher.update(str(len(key_bytes)).encode("ascii") + b":" + key_bytes + b"\0")
        hasher.update(str(len(data)).encode("ascii") + b":" + data + b"\0")
    return hasher.hexdigest()


def compute_output_hash(
    output_dir: Path,
    *,
    required_files: Sequence[str] = (),
    excludes: Sequence[str] = (),
) -> str | None:
    """Compute a deterministic SHA-256 over generated files under ``output_dir``.

    Paths listed in ``excludes`` (relative to ``output_dir``, e.g. ``target`` or
    ``Cargo.lock``) are ignored so local build artifacts do not trigger spurious
    regeneration or drift failures.

    Returns ``None`` if ``output_dir`` is missing, empty, missing any required file,
    or contains any non-excluded symlink (including ``output_dir`` itself).
    """
    validated_required = [_validate_required_file(req) for req in required_files]
    excluded_set = frozenset(_validate_exclude(ex) for ex in excludes)
    for req_rel in validated_required:
        if _is_excluded(req_rel.as_posix(), excluded_set):
            raise ValueError(f"required_file {req_rel.as_posix()!r} cannot be excluded")

    if output_dir.is_symlink() or not output_dir.is_dir():
        return None

    for req_rel in validated_required:
        cur = output_dir
        for part in req_rel.parts:
            cur = cur / part
            if cur.is_symlink():
                return None
        if not cur.is_file():
            return None

    files: list[Path] = []
    for dirpath, dirnames, filenames in os.walk(output_dir, followlinks=False):
        dirnames.sort()
        filenames.sort()
        base = Path(dirpath)
        rel_dir = base.relative_to(output_dir)
        rel_prefix = "" if rel_dir == Path(".") else rel_dir.as_posix()

        kept_dirs: list[str] = []
        for dname in dirnames:
            d_rel = dname if not rel_prefix else f"{rel_prefix}/{dname}"
            if _is_excluded(d_rel, excluded_set):
                continue
            if (base / dname).is_symlink():
                return None
            kept_dirs.append(dname)
        dirnames[:] = kept_dirs

        for fname in filenames:
            f_rel = fname if not rel_prefix else f"{rel_prefix}/{fname}"
            if _is_excluded(f_rel, excluded_set):
                continue
            entry = base / fname
            if entry.is_symlink():
                return None
            if entry.is_file():
                files.append(entry)

    if not files:
        return None

    files.sort(key=lambda p: p.relative_to(output_dir).as_posix())
    hasher = hashlib.sha256()
    for path in files:
        rel = path.relative_to(output_dir).as_posix().encode("utf-8")
        data = path.read_bytes()
        hasher.update(str(len(rel)).encode("ascii") + b":" + rel + b"\0")
        hasher.update(str(len(data)).encode("ascii") + b":" + data + b"\0")
    return hasher.hexdigest()


def _read_stamp(stamp_file: Path) -> tuple[str, str] | None:
    if not stamp_file.is_file():
        return None
    try:
        data = json.loads(stamp_file.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    inputs_hash = data.get("inputs")
    output_hash = data.get("output")
    if (
        isinstance(inputs_hash, str)
        and inputs_hash
        and isinstance(output_hash, str)
        and output_hash
    ):
        return inputs_hash, output_hash
    return None


def _write_stamp_atomic(stamp_file: Path, inputs_hash: str, output_hash: str) -> None:
    stamp_file.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps({"inputs": inputs_hash, "output": output_hash}, sort_keys=True) + "\n"
    fd, tmp_name = tempfile.mkstemp(
        prefix=f".{stamp_file.name}.",
        suffix=".tmp",
        dir=stamp_file.parent,
    )
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(payload)
        os.replace(tmp_path, stamp_file)
    except BaseException:
        tmp_path.unlink(missing_ok=True)
        raise


def _maybe_ensure_cachedir_tag(repo_root: Path, stamp_file: Path) -> None:
    target_dir = repo_root / "target"
    stamp_parent = stamp_file.parent.resolve()
    if stamp_parent == target_dir or stamp_parent.is_relative_to(target_dir):
        target_dir.mkdir(parents=True, exist_ok=True)
        cachedir_tag = target_dir / "CACHEDIR.TAG"
        if not cachedir_tag.exists():
            cachedir_tag.write_text(
                "Signature: 8a477f597d28d172789f06886806bc55\n"
                "# This file is a cache directory tag created by sync_generated.py.\n",
                encoding="utf-8",
            )


def _make_subprocess_generator(
    gen_cmd: str | None,
    gen_argv: Sequence[str] | None,
) -> Callable[[Path], None]:
    if gen_cmd is not None and gen_argv:
        raise ValueError("specify either --gen-cmd or trailing generator argv, not both")
    if gen_cmd is not None:
        if not gen_cmd.strip():
            raise ValueError("--gen-cmd must not be empty")

        def _run_shell(root: Path) -> None:
            subprocess.run(
                gen_cmd,
                shell=True,
                executable=_shell_executable(),
                cwd=root,
                check=True,
            )

        return _run_shell

    if gen_argv:
        argv = list(gen_argv)

        def _run_argv(root: Path) -> None:
            subprocess.run(argv, cwd=root, check=True)

        return _run_argv

    raise ValueError("a generator command is required unless --check is set")


def sync_generated(
    repo_root: Path,
    *,
    inputs: Sequence[Path | str],
    output_dir: Path | str,
    stamp_file: Path | str,
    run_generator: Callable[[Path], None] | None = None,
    gen_cmd: str | None = None,
    gen_argv: Sequence[str] | None = None,
    version_cmd: str | None = None,
    tool_version: str | None = None,
    required_files: Sequence[str] = (),
    excludes: Sequence[str] = (),
    sync_env_var: str | None = None,
    force: bool = False,
    check: bool = False,
) -> SyncResult:
    """Synchronize ``output_dir`` against ``inputs`` and optional generator version."""
    if force and check:
        raise ValueError("--force and --check are mutually exclusive")

    if sync_env_var and not force and not check and os.environ.get(sync_env_var) == "1":
        return SyncResult(inputs_hash="", output_hash="", generated=False, skipped_by_env=True)

    resolved_root = repo_root.resolve()
    validated_output = _validate_output_dir(resolved_root, Path(output_dir))
    validated_stamp = _validate_stamp_file(resolved_root, Path(stamp_file))
    excluded_set = frozenset(_validate_exclude(ex) for ex in excludes)

    resolved_version = tool_version
    if resolved_version is None and version_cmd is not None:
        resolved_version = detect_tool_version(resolved_root, version_cmd)

    current_inputs_hash = compute_inputs_hash(
        resolved_root,
        inputs,
        tool_version=resolved_version,
    )
    previous = None if force else _read_stamp(validated_stamp)
    if previous is not None and previous[0] == current_inputs_hash:
        current_output_hash = compute_output_hash(
            validated_output,
            required_files=required_files,
            excludes=excludes,
        )
        if current_output_hash is not None and current_output_hash == previous[1]:
            if not check:
                _maybe_ensure_cachedir_tag(resolved_root, validated_stamp)
            return SyncResult(
                inputs_hash=current_inputs_hash,
                output_hash=current_output_hash,
                generated=False,
            )

    if check:
        raise StaleGeneratedError(
            f"generated output at {validated_output} is missing, stale, or modified "
            f"(expected inputs={current_inputs_hash[:12]})"
        )

    generator = run_generator or _make_subprocess_generator(gen_cmd, gen_argv)

    _clean_output_dir(validated_output, excluded_set)

    generator(resolved_root)

    new_output_hash = compute_output_hash(
        validated_output,
        required_files=required_files,
        excludes=excludes,
    )
    if new_output_hash is None:
        raise RuntimeError(
            f"generator did not produce valid output at {validated_output} "
            "(missing required files, empty output, or contains symlinks)"
        )

    _maybe_ensure_cachedir_tag(resolved_root, validated_stamp)
    _write_stamp_atomic(validated_stamp, current_inputs_hash, new_output_hash)
    return SyncResult(
        inputs_hash=current_inputs_hash,
        output_hash=new_output_hash,
        generated=True,
    )


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Dual-hash idempotent generated-code synchronizer.",
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path.cwd(),
        help="Repository root directory (defaults to cwd).",
    )
    parser.add_argument(
        "--inputs",
        "--input",
        dest="inputs",
        action="append",
        default=[],
        required=True,
        help="Input file or directory to hash (repeatable).",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        required=True,
        help="Generated output directory inside the repository root.",
    )
    parser.add_argument(
        "--stamp",
        type=Path,
        required=True,
        help="Canonical JSON stamp file path (e.g. target/.client-gen.sha256).",
    )
    parser.add_argument(
        "--version-cmd",
        default=None,
        help="Optional command whose stdout/stderr pins the generator tool version.",
    )
    parser.add_argument(
        "--gen-cmd",
        default=None,
        help="Shell command to invoke when regeneration is required.",
    )
    parser.add_argument(
        "--required-file",
        dest="required_files",
        action="append",
        default=[],
        help="Relative path required inside --output-dir (repeatable).",
    )
    parser.add_argument(
        "--exclude",
        dest="excludes",
        action="append",
        default=[],
        help=(
            "Relative path inside --output-dir to ignore during hashing and preserve "
            "across regeneration (repeatable, e.g. target, Cargo.lock)."
        ),
    )
    parser.add_argument(
        "--sync-env-var",
        default=None,
        help="Skip sync immediately when this environment variable equals '1'.",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Bypass stamp match and force clean regeneration.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify freshness without modifying files; exit non-zero on drift.",
    )
    parser.add_argument(
        "gen_argv",
        nargs=argparse.REMAINDER,
        help="Optional generator command argv after `--` (alternative to --gen-cmd).",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    gen_argv = list(args.gen_argv)
    if gen_argv and gen_argv[0] == "--":
        gen_argv = gen_argv[1:]

    if args.force and args.check:
        parser.error("--force and --check are mutually exclusive")
    if args.gen_cmd is not None and gen_argv:
        parser.error("specify either --gen-cmd or trailing `-- <cmd...>`, not both")
    if not args.check and args.gen_cmd is None and not gen_argv:
        parser.error("either --gen-cmd or trailing `-- <cmd...>` is required unless --check is set")

    try:
        result = sync_generated(
            args.repo_root,
            inputs=args.inputs,
            output_dir=args.output_dir,
            stamp_file=args.stamp,
            gen_cmd=args.gen_cmd,
            gen_argv=gen_argv or None,
            version_cmd=args.version_cmd,
            required_files=args.required_files,
            excludes=args.excludes,
            sync_env_var=args.sync_env_var,
            force=args.force,
            check=args.check,
        )
    except StaleGeneratedError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    except (ValueError, FileNotFoundError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    if result.skipped_by_env:
        print(f"generated output sync skipped ({args.sync_env_var}=1)")
    elif result.generated:
        print(
            f"generated output synced: regenerated "
            f"(inputs={result.inputs_hash[:12]}, output={result.output_hash[:12]})"
        )
    else:
        print(
            f"generated output synced: up to date "
            f"(inputs={result.inputs_hash[:12]}, output={result.output_hash[:12]})"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
