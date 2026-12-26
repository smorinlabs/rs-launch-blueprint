"""Zero-dependency Tier-1 unit tests and repository hygiene guards for CI scripts.

Runs in under a second via Python 3.11+ standard library only:
    python3 -m unittest discover -s scripts -p 'test_ci_scripts.py' -v

Every repository-level guard derives workspace members, package names, and
paths dynamically from ``Cargo.toml`` so this suite passes unmodified in both
the template repository and any stamped child repository.
"""

from __future__ import annotations

import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import textwrap
import time
import tomllib
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))


def _expand_workspace_paths(repo_root: Path, patterns: list[str]) -> list[str]:
    """Expand literal or glob workspace member/exclude patterns to POSIX paths."""
    resolved: list[str] = []
    for pattern in patterns:
        if any(ch in pattern for ch in "*?["):
            matched = sorted(
                p.relative_to(repo_root).as_posix()
                for p in repo_root.glob(pattern)
                if (p / "Cargo.toml").is_file()
            )
            resolved.extend(matched)
        else:
            resolved.append(Path(pattern).as_posix())
    return resolved


@unittest.skipUnless(
    (SCRIPTS_DIR / "sync_generated.py").is_file(),
    "scripts/sync_generated.py removed (optional web/OpenAPI codegen opted out)",
)
class SyncGeneratedSpec(unittest.TestCase):
    """Tests for ``scripts/sync_generated.py`` (RP-09)."""

    def test_cold_generation_noop_mtime_preservation_and_drift_regeneration(self) -> None:
        import sync_generated

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            spec_file = root / "schema.json"
            spec_file.write_text('{"version": 1}\n', encoding="utf-8")
            extra_dir = root / "inputs"
            extra_dir.mkdir()
            (extra_dir / "a.txt").write_text("alpha\n", encoding="utf-8")

            out_dir = root / "generated" / "client"
            stamp = root / "target" / ".client-gen.sha256"
            calls: list[bool] = []

            def fake_gen(_repo_root: Path) -> None:
                calls.append(out_dir.exists())
                (out_dir / "src").mkdir(parents=True, exist_ok=True)
                (out_dir / "Cargo.toml").write_text(
                    '[package]\nname = "gen_client"\nversion = "0.0.0"\n',
                    encoding="utf-8",
                )
                (out_dir / "src" / "lib.rs").write_text("// generated\n", encoding="utf-8")

            # 1. Cold generation writes canonical JSON stamp and target/CACHEDIR.TAG.
            res1 = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res1.generated)
            self.assertFalse(res1.skipped_by_env)
            self.assertEqual(calls, [False])
            self.assertTrue(stamp.is_file())
            self.assertTrue((root / "target" / "CACHEDIR.TAG").is_file())
            stamp_data = json.loads(stamp.read_text(encoding="utf-8"))
            self.assertEqual(stamp_data, {"inputs": res1.inputs_hash, "output": res1.output_hash})

            # 2. Verified match skips generator and preserves file mtimes.
            gen_lib = out_dir / "src" / "lib.rs"
            old_mtime = int(time.time()) - 120
            os.utime(gen_lib, (old_mtime, old_mtime))

            res2 = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertFalse(res2.generated)
            self.assertEqual(len(calls), 1)
            self.assertEqual(int(gen_lib.stat().st_mtime), old_mtime)

            # 3. Output tampering (extra file, edit, deletion) triggers clean wipe + regen.
            stale = out_dir / "stale.rs"
            stale.write_text("// stale\n", encoding="utf-8")
            res_extra = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_extra.generated)
            self.assertEqual(calls[-1], False)
            self.assertFalse(stale.exists())

            gen_lib.write_text("// tampered\n", encoding="utf-8")
            res_tamper = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_tamper.generated)
            self.assertEqual(gen_lib.read_text(encoding="utf-8"), "// generated\n")

            gen_lib.unlink()
            res_del = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_del.generated)
            self.assertTrue(gen_lib.is_file())

            # 4. Input content edit triggers regeneration.
            spec_file.write_text('{"version": 2}\n', encoding="utf-8")
            res_edit = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_edit.generated)
            self.assertNotEqual(res_edit.inputs_hash, res_del.inputs_hash)

            # 5. Input rename (identical content, new path) triggers regeneration.
            (extra_dir / "a.txt").rename(extra_dir / "b.txt")
            res_rename = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_rename.generated)

            # 6. Input deletion triggers regeneration.
            (extra_dir / "b.txt").unlink()
            res_rm = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.0.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_rm.generated)

            # 7. Tool-version bump alone triggers regeneration.
            res_ver = sync_generated.sync_generated(
                root,
                inputs=["schema.json", "inputs"],
                output_dir="generated/client",
                stamp_file="target/.client-gen.sha256",
                run_generator=fake_gen,
                tool_version="codegen 1.1.0",
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_ver.generated)
            self.assertNotEqual(res_ver.inputs_hash, res_rm.inputs_hash)

            # 8. Failed generator must NOT advance the stamp.
            prev_stamp = stamp.read_text(encoding="utf-8")
            spec_file.write_text('{"version": 3}\n', encoding="utf-8")

            def failing_gen(_repo_root: Path) -> None:
                raise RuntimeError("generator boom")

            with self.assertRaisesRegex(RuntimeError, "generator boom"):
                sync_generated.sync_generated(
                    root,
                    inputs=["schema.json", "inputs"],
                    output_dir="generated/client",
                    stamp_file="target/.client-gen.sha256",
                    run_generator=failing_gen,
                    tool_version="codegen 1.1.0",
                    required_files=["Cargo.toml"],
                )
            self.assertEqual(stamp.read_text(encoding="utf-8"), prev_stamp)

    def test_corrupt_stamps_symlinks_traversal_and_missing_required_file(self) -> None:
        import sync_generated

        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = base / "repo"
            outside = base / "outside"
            root.mkdir()
            outside.mkdir()
            precious = outside / "precious.txt"
            precious.write_text("do not touch\n", encoding="utf-8")
            (root / "spec.json").write_text("{}\n", encoding="utf-8")

            out_dir = root / "clients" / "rust"
            stamp = root / "target" / ".client.sha256"
            calls = 0

            def good_gen(_repo_root: Path) -> None:
                nonlocal calls
                calls += 1
                (out_dir / "src").mkdir(parents=True, exist_ok=True)
                (out_dir / "Cargo.toml").write_text(
                    '[package]\nname = "gen"\nversion = "0.0.0"\n', encoding="utf-8"
                )
                (out_dir / "src" / "lib.rs").write_text("// ok\n", encoding="utf-8")

            sync_generated.sync_generated(
                root,
                inputs=["spec.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                run_generator=good_gen,
                required_files=["Cargo.toml"],
            )
            self.assertEqual(calls, 1)

            # 1. Corrupt non-UTF-8 and legacy plain-text stamps recover cleanly.
            for raw_stamp in (b"\xff\xfe\x00bad-utf8", b"deadbeef\n", b"{not-json"):
                stamp.write_bytes(raw_stamp)
                res = sync_generated.sync_generated(
                    root,
                    inputs=["spec.json"],
                    output_dir="clients/rust",
                    stamp_file="target/.client.sha256",
                    run_generator=good_gen,
                    required_files=["Cargo.toml"],
                )
                self.assertTrue(res.generated)
            self.assertEqual(calls, 4)

            # 2. Symlink inside output_dir invalidates hash and cleans safely.
            (out_dir / "escape").symlink_to(outside)
            self.assertIsNone(
                sync_generated.compute_output_hash(out_dir, required_files=["Cargo.toml"])
            )
            res_sym = sync_generated.sync_generated(
                root,
                inputs=["spec.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                run_generator=good_gen,
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_sym.generated)
            self.assertTrue(precious.is_file())

            # 3. Symlinked output_dir itself is unlinked without touching target.
            shutil.rmtree(out_dir)
            out_dir.symlink_to(outside)
            self.assertIsNone(
                sync_generated.compute_output_hash(out_dir, required_files=["Cargo.toml"])
            )
            res_dir_sym = sync_generated.sync_generated(
                root,
                inputs=["spec.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                run_generator=good_gen,
                required_files=["Cargo.toml"],
            )
            self.assertTrue(res_dir_sym.generated)
            self.assertFalse(out_dir.is_symlink())
            self.assertTrue(precious.is_file())

            # 4. Generator omitting a required file fails closed without advancing stamp.
            prev_stamp = stamp.read_text(encoding="utf-8")

            def incomplete_gen(_repo_root: Path) -> None:
                (out_dir / "src").mkdir(parents=True, exist_ok=True)
                (out_dir / "src" / "lib.rs").write_text("// no manifest\n", encoding="utf-8")

            with self.assertRaisesRegex(RuntimeError, "valid output"):
                sync_generated.sync_generated(
                    root,
                    inputs=["spec.json"],
                    output_dir="clients/rust",
                    stamp_file="target/.client.sha256",
                    run_generator=incomplete_gen,
                    required_files=["Cargo.toml"],
                    force=True,
                )
            self.assertEqual(stamp.read_text(encoding="utf-8"), prev_stamp)

            # 5. Generator creating a symlink inside output_dir fails closed.
            def symlink_gen(_repo_root: Path) -> None:
                good_gen(_repo_root)
                (out_dir / "sneaky").symlink_to(outside)

            with self.assertRaisesRegex(RuntimeError, "valid output"):
                sync_generated.sync_generated(
                    root,
                    inputs=["spec.json"],
                    output_dir="clients/rust",
                    stamp_file="target/.client.sha256",
                    run_generator=symlink_gen,
                    required_files=["Cargo.toml"],
                    force=True,
                )

            # 6. Output dir outside repo root, parent traversal, repo root, or symlink ancestor refused.
            (root / "linked_parent").symlink_to(outside)
            for bad_out in (
                str(outside),
                "../outside",
                ".",
                "",
                "linked_parent/child",
            ):
                with self.assertRaises(ValueError, msg=f"expected ValueError for {bad_out!r}"):
                    sync_generated.sync_generated(
                        root,
                        inputs=["spec.json"],
                        output_dir=bad_out,
                        stamp_file="target/.client.sha256",
                        run_generator=good_gen,
                    )
            self.assertTrue(precious.is_file())

    def test_sync_excludes_ignore_build_artifacts_and_preserve_them_on_regeneration(self) -> None:
        import sync_generated

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            spec = root / "openapi.json"
            spec.write_text('{"v": 1}\n', encoding="utf-8")
            out_dir = root / "clients" / "rust"
            gen_calls = 0

            def gen(_repo_root: Path) -> None:
                nonlocal gen_calls
                gen_calls += 1
                (out_dir / "src").mkdir(parents=True, exist_ok=True)
                (out_dir / "Cargo.toml").write_text(
                    '[package]\nname = "c"\nversion = "0.0.0"\n',
                    encoding="utf-8",
                )
                (out_dir / "src" / "lib.rs").write_text(
                    f"// v={spec.read_text(encoding='utf-8').strip()}\n",
                    encoding="utf-8",
                )

            # 1. Cold sync succeeds with excludes configured.
            r1 = sync_generated.sync_generated(
                root,
                inputs=["openapi.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                run_generator=gen,
                required_files=["Cargo.toml"],
                excludes=["target", "Cargo.lock"],
            )
            self.assertTrue(r1.generated)
            self.assertEqual(gen_calls, 1)

            # 2. Local client builds create Cargo.lock and target/; sync and --check stay up to date.
            (out_dir / "Cargo.lock").write_text("# lockfile\n", encoding="utf-8")
            (out_dir / "target" / "debug").mkdir(parents=True)
            build_artifact = out_dir / "target" / "debug" / "libclient.rlib"
            build_artifact.write_bytes(b"cached-build")

            r_check = sync_generated.sync_generated(
                root,
                inputs=["openapi.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                required_files=["Cargo.toml"],
                excludes=["target", "Cargo.lock"],
                check=True,
            )
            self.assertFalse(r_check.generated)

            r2 = sync_generated.sync_generated(
                root,
                inputs=["openapi.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                run_generator=gen,
                required_files=["Cargo.toml"],
                excludes=["target", "Cargo.lock"],
            )
            self.assertFalse(r2.generated)
            self.assertEqual(gen_calls, 1)
            self.assertTrue(build_artifact.is_file())
            self.assertTrue((out_dir / "Cargo.lock").is_file())

            # 3. Input change regenerates, removes stale generated files, and preserves excluded paths.
            stale_generated = out_dir / "src" / "obsolete.rs"
            stale_generated.write_text("// stale\n", encoding="utf-8")
            spec.write_text('{"v": 2}\n', encoding="utf-8")

            r3 = sync_generated.sync_generated(
                root,
                inputs=["openapi.json"],
                output_dir="clients/rust",
                stamp_file="target/.client.sha256",
                run_generator=gen,
                required_files=["Cargo.toml"],
                excludes=["target", "Cargo.lock"],
            )
            self.assertTrue(r3.generated)
            self.assertEqual(gen_calls, 2)
            self.assertFalse(stale_generated.exists())
            self.assertEqual(build_artifact.read_bytes(), b"cached-build")
            self.assertEqual((out_dir / "Cargo.lock").read_text(encoding="utf-8"), "# lockfile\n")

            # 4. Invalid or conflicting excludes are rejected.
            for bad_ex in ("", ".", "../escape", "/abs/path"):
                with self.assertRaises(ValueError, msg=f"expected ValueError for exclude {bad_ex!r}"):
                    sync_generated.compute_output_hash(out_dir, excludes=[bad_ex])
            with self.assertRaisesRegex(ValueError, "cannot be excluded"):
                sync_generated.compute_output_hash(
                    out_dir,
                    required_files=["Cargo.toml"],
                    excludes=["Cargo.toml"],
                )

    def test_cli_check_force_gen_cmd_argv_version_cmd_and_sync_env_var(self) -> None:
        import sync_generated

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "spec.json").write_text('{"v": 1}\n', encoding="utf-8")
            marker = root / "gen_count.txt"
            py = sys.executable

            gen_snippet = (
                "import pathlib, sys; "
                "out = pathlib.Path('generated/pkg'); "
                "(out / 'src').mkdir(parents=True, exist_ok=True); "
                "(out / 'Cargo.toml').write_text('[package]\\nname = \"p\"\\nversion = \"0.0.0\"\\n'); "
                "(out / 'src' / 'lib.rs').write_text('// gen\\n'); "
                "m = pathlib.Path('gen_count.txt'); "
                "m.write_text(str(int(m.read_text()) + 1) if m.exists() else '1')"
            )
            gen_cmd = f"{shlex.quote(py)} -c {shlex.quote(gen_snippet)}"
            ver_snippet = 'import sys; sys.stderr.write("tool 0.17.0\\n")'
            ver_cmd = f"{shlex.quote(py)} -c {shlex.quote(ver_snippet)}"

            base_args = [
                "--repo-root",
                str(root),
                "--inputs",
                "spec.json",
                "--output-dir",
                "generated/pkg",
                "--stamp",
                "target/.pkg.sha256",
                "--version-cmd",
                ver_cmd,
                "--required-file",
                "Cargo.toml",
                "--sync-env-var",
                "TEST_SYNCED_FLAG",
            ]

            # 1. --check fails before initial generation without creating output/stamp.
            err_buf = io.StringIO()
            with redirect_stderr(err_buf):
                rc = sync_generated.main([*base_args, "--check"])
            self.assertEqual(rc, 1)
            self.assertFalse((root / "generated" / "pkg").exists())
            self.assertFalse((root / "target" / ".pkg.sha256").exists())

            # 2. Cold sync via --gen-cmd succeeds and runs generator once.
            out_buf = io.StringIO()
            with mock.patch.dict(os.environ, {}, clear=False), redirect_stdout(out_buf):
                os.environ.pop("TEST_SYNCED_FLAG", None)
                rc = sync_generated.main([*base_args, "--gen-cmd", gen_cmd])
            self.assertEqual(rc, 0)
            self.assertIn("regenerated", out_buf.getvalue())
            self.assertEqual(marker.read_text(encoding="utf-8"), "1")

            # 3. --check passes when up to date (also when --gen-cmd is passed alongside --check).
            out_check = io.StringIO()
            with redirect_stdout(out_check):
                rc = sync_generated.main([*base_args, "--gen-cmd", gen_cmd, "--check"])
            self.assertEqual(rc, 0)
            self.assertIn("up to date", out_check.getvalue())
            self.assertEqual(marker.read_text(encoding="utf-8"), "1")

            # 4. --sync-env-var=1 skips immediately even if input drifted.
            (root / "spec.json").write_text('{"v": 2}\n', encoding="utf-8")
            out_skip = io.StringIO()
            with (
                mock.patch.dict(os.environ, {"TEST_SYNCED_FLAG": "1"}, clear=False),
                redirect_stdout(out_skip),
            ):
                rc = sync_generated.main([*base_args, "--gen-cmd", gen_cmd])
            self.assertEqual(rc, 0)
            self.assertIn("skipped", out_skip.getvalue())
            self.assertEqual(marker.read_text(encoding="utf-8"), "1")

            # 5. --check still detects drift even when TEST_SYNCED_FLAG=1.
            err_check = io.StringIO()
            with (
                mock.patch.dict(os.environ, {"TEST_SYNCED_FLAG": "1"}, clear=False),
                redirect_stderr(err_check),
            ):
                rc = sync_generated.main([*base_args, "--check"])
            self.assertEqual(rc, 1)

            # 6. --force overrides TEST_SYNCED_FLAG=1 and supports trailing `-- <argv>`.
            out_force = io.StringIO()
            with (
                mock.patch.dict(os.environ, {"TEST_SYNCED_FLAG": "1"}, clear=False),
                redirect_stdout(out_force),
            ):
                rc = sync_generated.main(
                    [*base_args, "--force", "--", py, "-c", gen_snippet]
                )
            self.assertEqual(rc, 0)
            self.assertIn("regenerated", out_force.getvalue())
            self.assertEqual(marker.read_text(encoding="utf-8"), "2")


class CiStepSummarySpec(unittest.TestCase):
    """Tests for ``scripts/ci_step_summary.py`` (RP-05, PR #32 regression guards)."""

    def test_headlines_prerequisites_results_dir_and_cancelled_steps(self) -> None:
        import ci_step_summary

        step_map = textwrap.dedent(
            """\
            fmt|Formatting|just format-check|
            docs|Docs check|just docs-check|non-doc change
            """
        )

        # 1. All passed + skipped with reason.
        ok = ci_step_summary._render_job_summary(
            "hygiene",
            {"fmt": {"outcome": "success"}, "docs": {"outcome": "skipped"}},
            step_map,
            None,
            [],
            emit_junit_annotations=False,
        )
        self.assertIn("### `hygiene` — ✅ all passed", ok)
        self.assertIn("| Formatting | ✅ pass | — | `just format-check` |", ok)
        self.assertIn("| Docs check | ⏭️ skip (non-doc change) | — | `just docs-check` |", ok)

        # 2. Unmapped cancelled prerequisite MUST NOT render all passed (8e2ccba5 regression).
        cancelled_prereq = ci_step_summary._render_job_summary(
            "hygiene",
            {"tools": {"outcome": "cancelled"}, "fmt": {"outcome": "skipped"}},
            step_map,
            None,
            [],
            emit_junit_annotations=False,
        )
        self.assertIn("### `hygiene` — 🚫 1 cancelled", cancelled_prereq)
        self.assertNotIn("all passed", cancelled_prereq)
        self.assertIn("| Prerequisite (tools) | 🚫 cancel | — | — |", cancelled_prereq)

        # 3. Mixed failure + cancellation.
        mixed = ci_step_summary._render_job_summary(
            "check",
            {
                "tools": {"outcome": "failure"},
                "fmt": {"outcome": "cancelled"},
                "docs": {"outcome": "skipped"},
            },
            step_map,
            None,
            [],
            emit_junit_annotations=False,
        )
        self.assertIn("### `check` — ❌ 1 failed, 1 cancelled", mixed)

        # 4. Pattern B parallel-phase TSV + failure tail rendering.
        with tempfile.TemporaryDirectory() as tmp:
            res_dir = Path(tmp)
            log_ok = res_dir / "ok.log"
            log_ok.write_text("all good\n", encoding="utf-8")
            log_fail = res_dir / "fail.log"
            log_fail.write_text("line 1\nerror: typo found\n", encoding="utf-8")
            (res_dir / "0-dprint.tsv").write_text(
                f"dprint\t0\t1200\tjust check-files\t{log_ok}\n",
                encoding="utf-8",
            )
            (res_dir / "1-typos.tsv").write_text(
                f"typos\t1\t400\tjust check-hygiene\t{log_fail}\n",
                encoding="utf-8",
            )
            rendered = ci_step_summary._render_job_summary(
                "hygiene",
                {"fmt": {"outcome": "success"}},
                "fmt|Formatting|just format-check|\n",
                res_dir,
                [],
                emit_junit_annotations=False,
            )
            self.assertIn("### `hygiene` — ❌ 1 failed", rendered)
            self.assertIn("| dprint | ✅ pass | 1.2s | `just check-files` |", rendered)
            self.assertIn("| typos | ❌ fail (exit 1) | 0.4s | `just check-hygiene` |", rendered)
            self.assertIn("error: typo found", rendered)

    def test_junit_valid_malformed_missing_and_cli_rendering(self) -> None:
        import ci_step_summary

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            valid_junit = root / "valid.xml"
            valid_junit.write_text(
                textwrap.dedent(
                    """\
                    <?xml version="1.0" encoding="UTF-8"?>
                    <testsuites>
                      <testsuite name="unit">
                        <testcase classname="pkg::mod" name="passes"/>
                        <testcase classname="pkg::mod" name="skips"><skipped/></testcase>
                        <testcase classname="pkg::mod" name="fails">
                          <failure message="boom: 100%, line1&#10;line2">stack trace</failure>
                        </testcase>
                        <testcase classname="pkg::mod" name="errors">
                          <error message="panic">detail</error>
                        </testcase>
                      </testsuite>
                    </testsuites>
                    """
                ),
                encoding="utf-8",
            )
            malformed_junit = root / "corrupt.xml"
            malformed_junit.write_text("<testsuites><testcase", encoding="utf-8")
            missing_junit = root / "does-not-exist.xml"

            # 1. Mixed valid + malformed + missing JUnit renders valid stats AND warning row.
            annotations = io.StringIO()
            with redirect_stdout(annotations):
                rendered = ci_step_summary._render_job_summary(
                    "check",
                    {},
                    "",
                    None,
                    [valid_junit, malformed_junit, missing_junit],
                    emit_junit_annotations=True,
                )
            self.assertIn("### `check` — ❌ 1 failed", rendered)
            self.assertIn(
                "| Test results (1 passed, 2 failed, 1 skipped) | ❌ fail | — | `just test` |",
                rendered,
            )
            self.assertIn(
                "| JUnit report (corrupt.xml) | ⚠️ report unavailable | — | `just test` |",
                rendered,
            )
            self.assertIn("JUnit report unavailable (corrupt.xml)", rendered)
            ann_out = annotations.getvalue()
            self.assertIn("::error title=Test failed%3A pkg%3A%3Amod%3A%3Afails::", ann_out)
            self.assertIn("100%25", ann_out)
            self.assertIn("%0A", ann_out)

            # 2. Sole malformed JUnit must NOT render a misleading `0 passed | ✅ pass` row.
            sole_bad = ci_step_summary._render_job_summary(
                "check",
                {},
                "",
                None,
                [malformed_junit],
                emit_junit_annotations=False,
            )
            self.assertNotIn("Test results (", sole_bad)
            self.assertIn("⚠️ report unavailable", sole_bad)

            # 2b. JUnit ::error:: annotations are capped at MAX_JUNIT_ANNOTATIONS (10).
            many_failures = root / "many.xml"
            cases_xml = "\n".join(
                f'<testcase classname="pkg" name="t{i}"><failure message="err {i}"/></testcase>'
                for i in range(12)
            )
            many_failures.write_text(
                f'<?xml version="1.0" encoding="UTF-8"?><testsuite>{cases_xml}</testsuite>\n',
                encoding="utf-8",
            )
            capped_ann = io.StringIO()
            with redirect_stdout(capped_ann):
                ci_step_summary._render_job_summary(
                    "check",
                    {},
                    "",
                    None,
                    [many_failures],
                    emit_junit_annotations=True,
                )
            self.assertEqual(
                capped_ann.getvalue().count("::error title="),
                ci_step_summary.MAX_JUNIT_ANNOTATIONS,
            )

            # 3. CLI writes to GITHUB_STEP_SUMMARY and falls back to stdout when unset.
            summary_file = root / "summary.md"
            env = {
                "GITHUB_STEP_SUMMARY": str(summary_file),
                "JOB_LABEL": "hygiene",
                "STEPS_JSON": json.dumps({"fmt": {"outcome": "success"}}),
                "STEP_MAP": "fmt|Formatting|just format-check|\n",
            }
            with mock.patch.dict(os.environ, env, clear=True):
                rc = ci_step_summary.main(["--junit", str(missing_junit)])
            self.assertEqual(rc, 0)
            self.assertIn("### `hygiene` — ✅ all passed", summary_file.read_text(encoding="utf-8"))

            stdout_buf = io.StringIO()
            with (
                mock.patch.dict(os.environ, {"STEPS_JSON": "{}", "STEP_MAP": ""}, clear=True),
                redirect_stdout(stdout_buf),
            ):
                rc = ci_step_summary.main(["--job", "stdout-mode"])
            self.assertEqual(rc, 0)
            self.assertIn("### `stdout-mode` — ✅ all passed", stdout_buf.getvalue())


class CiRunParallelSpec(unittest.TestCase):
    """Tests for ``scripts/ci-run-parallel.sh`` (RP-05)."""

    SCRIPT = SCRIPTS_DIR / "ci-run-parallel.sh"

    def test_all_pass_and_non_interleaving_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res_dir = Path(tmp) / "results"
            slot_a = "for i in 1 2 3 4 5; do echo alpha-$i; sleep 0.01; done"
            slot_b = "for i in 1 2 3 4 5; do echo beta-$i; sleep 0.01; done"
            proc = subprocess.run(
                [
                    "bash",
                    str(self.SCRIPT),
                    str(res_dir),
                    "--",
                    f"alpha|echo alpha|{slot_a}",
                    f"beta|echo beta|{slot_b}",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)

            # Verify each ::group::PASS block contains strictly its own lines without interleaving.
            groups = re.findall(
                r"::group::PASS (\S+) \([^)]+\)\n(.*?)::endgroup::\n",
                proc.stdout,
                flags=re.DOTALL,
            )
            self.assertEqual([name for name, _ in groups], ["alpha", "beta"])
            self.assertEqual(
                groups[0][1].splitlines(),
                ["alpha-1", "alpha-2", "alpha-3", "alpha-4", "alpha-5"],
            )
            self.assertEqual(
                groups[1][1].splitlines(),
                ["beta-1", "beta-2", "beta-3", "beta-4", "beta-5"],
            )

            tsvs = sorted(res_dir.glob("*.tsv"))
            self.assertEqual(len(tsvs), 2)
            for tsv in tsvs:
                parts = tsv.read_text(encoding="utf-8").rstrip("\n").split("\t")
                self.assertEqual(len(parts), 5)
                self.assertEqual(parts[1], "0")
                self.assertTrue(Path(parts[4]).is_file())

    def test_failing_slot_propagates_nonzero_exit_and_usage_guards(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res_dir = Path(tmp) / "results"
            proc = subprocess.run(
                [
                    "bash",
                    str(self.SCRIPT),
                    str(res_dir),
                    "--",
                    "ok-check|just ok|echo passed",
                    "bad-check|just bad|echo 'error: synthetic failure'; exit 7",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("::group::PASS ok-check", proc.stdout)
            self.assertIn("FAIL: bad-check (exit 7,", proc.stdout)
            self.assertIn("Local repro: just bad", proc.stdout)
            self.assertIn("::error title=bad-check failed::", proc.stdout)

            bad_tsv = next(res_dir.glob("*bad-check*.tsv"))
            parts = bad_tsv.read_text(encoding="utf-8").rstrip("\n").split("\t")
            self.assertEqual(parts[0], "bad-check")
            self.assertEqual(parts[1], "7")
            self.assertEqual(parts[3], "just bad")

            # Empty spec list exits 0; missing args exits 2.
            empty = subprocess.run(
                ["bash", str(self.SCRIPT), str(res_dir), "--"],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(empty.returncode, 0)

            usage_err = subprocess.run(
                ["bash", str(self.SCRIPT), str(res_dir)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(usage_err.returncode, 2)


class ResetWorkspaceVersionSpec(unittest.TestCase):
    """Tests for ``scripts/reset_workspace_version.py`` (RP-05)."""

    def test_resets_package_and_path_deps_without_mangling_external_deps(self) -> None:
        import reset_workspace_version

        sample = textwrap.dedent(
            """\
            [package]
            name = "sample-app"
            version = "2.4.1"
            edition = "2024"

            [dependencies]
            sample-core = { version = "2.4.1", path = "crates/core", default-features = false }
            sample-util = { path = "../util", version = "2.4.1" }
            serde = { version = "1.0.228", features = ["derive"] }
            ureq = "3.4.2"
            tracing.workspace = true

            [dev-dependencies]
            sample-test = { version = "2.4.1", path = "crates/test" }
            tempfile = "3.27.0"

            [build-dependencies]
            sample-build = { path = "crates/build", version = "2.4.1" }

            [target.'cfg(unix)'.dependencies]
            sample-unix = { version = "2.4.1", path = "crates/unix" }
            libc = "0.2.170"
            """
        )

        with tempfile.TemporaryDirectory() as tmp:
            manifest = Path(tmp) / "Cargo.toml"
            manifest.write_text(sample, encoding="utf-8")

            rc = reset_workspace_version.main(["reset_workspace_version.py", str(manifest)])
            self.assertEqual(rc, 0)

            parsed = tomllib.loads(manifest.read_text(encoding="utf-8"))
            self.assertEqual(parsed["package"]["version"], "0.1.0")
            self.assertEqual(parsed["dependencies"]["sample-core"]["version"], "0.1.0")
            self.assertEqual(parsed["dependencies"]["sample-util"]["version"], "0.1.0")
            self.assertEqual(parsed["dependencies"]["serde"]["version"], "1.0.228")
            self.assertEqual(parsed["dependencies"]["ureq"], "3.4.2")
            self.assertTrue(parsed["dependencies"]["tracing"]["workspace"])
            self.assertEqual(parsed["dev-dependencies"]["sample-test"]["version"], "0.1.0")
            self.assertEqual(parsed["dev-dependencies"]["tempfile"], "3.27.0")
            self.assertEqual(parsed["build-dependencies"]["sample-build"]["version"], "0.1.0")
            unix_deps = parsed["target"]["cfg(unix)"]["dependencies"]
            self.assertEqual(unix_deps["sample-unix"]["version"], "0.1.0")
            self.assertEqual(unix_deps["libc"], "0.2.170")

            # Idempotent on already-0.1.0 manifest (preserves file mtime).
            old_mtime = int(time.time()) - 120
            os.utime(manifest, (old_mtime, old_mtime))
            rc2 = reset_workspace_version.main(["reset_workspace_version.py", str(manifest)])
            self.assertEqual(rc2, 0)
            self.assertEqual(int(manifest.stat().st_mtime), old_mtime)

        with self.assertRaises(SystemExit):
            reset_workspace_version.reset_manifest_text('[package]\nname = "no-ver"\n')
        with self.assertRaises(SystemExit):
            reset_workspace_version.main(["reset_workspace_version.py"])


class PbtDependencyHygieneSpec(unittest.TestCase):
    """PBT dependency and fork/timeout hygiene guard (RP-04)."""

    DEV_ONLY_PBT_CRATES = frozenset({"proptest", "test-strategy", "proptest-state-machine"})
    DISALLOWED_PBT_CRATES = frozenset(
        {"hegeltest", "bolero", "arbtest", "quickcheck", "proptest-derive"}
    )
    DISALLOWED_PROPTEST_FEATURES = frozenset(
        {"default", "fork", "timeout", "default-code-coverage"}
    )
    DISALLOWED_PROPTEST_LOCK_DEPS = frozenset({"rusty-fork", "wait-timeout"})

    # Preserve double-quoted string literals verbatim (so `//` inside URLs is not
    # stripped as a comment) while replacing Rust line/block comments with space.
    RUST_TOKEN_RE = re.compile(
        r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/',
        re.DOTALL,
    )
    PROPTEST_FORK_ENABLE_RE = re.compile(
        r"\bPROPTEST_(?:FORK|TIMEOUT)\b"
        r"|#\[[^\]]*proptest\([^\]]*\b(?:fork\s*=\s*true|timeout\s*=\s*(?!0(?:\b|_0*\b))[A-Za-z0-9_]+)\b"
        r"|proptest_config\([^)]*\b(?:fork\s*:\s*true|timeout\s*:\s*(?!0(?:\b|_0*\b))[A-Za-z0-9_]+)\b",
        re.DOTALL,
    )
    PROPTEST_EXPLICIT_CONFIG_START_RE = re.compile(
        r"\b(?:(?:proptest::)?test_runner::Config|(?:proptest::prelude::)?ProptestConfig)\s*\{"
    )
    PROPTEST_BARE_CONFIG_START_RE = re.compile(r"\bConfig\s*\{")
    PROPTEST_TEST_RUNNER_REF_RE = re.compile(
        r"\bproptest::(?:test_runner\b|\{[^;]*\btest_runner\b)",
        re.DOTALL,
    )
    PROPTEST_CONFIG_NAME_REF_RE = re.compile(r"\bProptestConfig\b")
    PROPTEST_CONFIG_BODY_VIOLATION_RE = re.compile(
        r"\b(?:fork\s*:\s*true|timeout\s*:\s*(?!0(?:\b|_0*\b))[^\s,}\n]+)"
    )
    PROPTEST_FIELD_MUTATION_RE = re.compile(
        r"\.\s*(?:fork\s*=\s*true|timeout\s*=\s*(?!0(?:\b|_0*\b))[A-Za-z0-9_]+)\b"
    )
    ENV_FORK_RE = re.compile(r"\bPROPTEST_(?:FORK|TIMEOUT)\b")

    @staticmethod
    def _dep_entries(
        table: object, ws_pkg_by_key: dict[str, str] | None = None
    ) -> list[tuple[str, str, object]]:
        if not isinstance(table, dict):
            return []
        entries: list[tuple[str, str, object]] = []
        for dep_key, spec in table.items():
            pkg: str | None = None
            if isinstance(spec, dict):
                raw_pkg = spec.get("package")
                if isinstance(raw_pkg, str):
                    pkg = raw_pkg
                elif spec.get("workspace") is True and ws_pkg_by_key is not None:
                    pkg = ws_pkg_by_key.get(dep_key)
            entries.append((dep_key, pkg if pkg is not None else dep_key, spec))
        return entries

    def _assert_no_disallowed_proptest_features(self, spec: object, context: str) -> None:
        if not isinstance(spec, dict):
            return
        features = spec.get("features")
        if features is None:
            return
        self.assertIsInstance(features, list, f"expected list for proptest features in {context}")
        for feat in features:
            self.assertNotIn(
                feat,
                self.DISALLOWED_PROPTEST_FEATURES,
                f"disallowed proptest feature {feat!r} in {context}",
            )

    def _validate_pbt_dependency_hygiene(
        self,
        root_cargo: dict,
        member_cargos: dict[str, dict],
        lock_data: dict,
    ) -> None:
        ws_deps = root_cargo.get("workspace", {}).get("dependencies", {})
        ws_entries = self._dep_entries(ws_deps)
        ws_pkg_by_key = {dep_key: pkg for dep_key, pkg, _ in ws_entries}

        proptest_specs = [spec for _, pkg, spec in ws_entries if pkg == "proptest"]
        if proptest_specs:
            self.assertEqual(
                len(proptest_specs),
                1,
                f"expected at most one workspace proptest entry, found {len(proptest_specs)}",
            )
            proptest_spec = proptest_specs[0]
            self.assertTrue(
                isinstance(proptest_spec, dict) and proptest_spec.get("default-features") is False,
                f"workspace proptest must set default-features = false: {proptest_spec!r}",
            )
            self._assert_no_disallowed_proptest_features(
                proptest_spec, "Cargo.toml [workspace.dependencies]"
            )
        for _, pkg, _ in ws_entries:
            self.assertNotIn(
                pkg,
                self.DISALLOWED_PBT_CRATES,
                f"disallowed PBT crate {pkg!r} in [workspace.dependencies]",
            )

        manifests = [("Cargo.toml", root_cargo), *member_cargos.items()]
        for label, manifest in manifests:
            section_tables: list[tuple[str, object, bool]] = [
                ("dependencies", manifest.get("dependencies"), False),
                ("build-dependencies", manifest.get("build-dependencies"), False),
                ("dev-dependencies", manifest.get("dev-dependencies"), True),
            ]
            targets = manifest.get("target", {})
            if isinstance(targets, dict):
                for cfg, tbl in targets.items():
                    if isinstance(tbl, dict):
                        section_tables.extend(
                            [
                                (f"target.{cfg}.dependencies", tbl.get("dependencies"), False),
                                (
                                    f"target.{cfg}.build-dependencies",
                                    tbl.get("build-dependencies"),
                                    False,
                                ),
                                (
                                    f"target.{cfg}.dev-dependencies",
                                    tbl.get("dev-dependencies"),
                                    True,
                                ),
                            ]
                        )

            for section_name, table, is_dev in section_tables:
                context = f"{label} [{section_name}]"
                for _, pkg, spec in self._dep_entries(table, ws_pkg_by_key):
                    self.assertNotIn(
                        pkg,
                        self.DISALLOWED_PBT_CRATES,
                        f"disallowed PBT crate {pkg!r} in {context}",
                    )
                    if not is_dev:
                        self.assertNotIn(
                            pkg,
                            self.DEV_ONLY_PBT_CRATES,
                            f"PBT crate {pkg!r} must stay in [dev-dependencies], found in {context}",
                        )
                    elif pkg == "proptest":
                        if isinstance(spec, dict) and spec.get("workspace") is True:
                            self.assertNotEqual(
                                spec.get("default-features"),
                                True,
                                f"workspace proptest dev-dependency in {context} must not re-enable default-features",
                            )
                        else:
                            self.assertTrue(
                                isinstance(spec, dict) and spec.get("default-features") is False,
                                f"direct proptest dev-dependency in {context} must set default-features = false",
                            )
                        self._assert_no_disallowed_proptest_features(spec, context)

        packages = lock_data.get("package", [])
        self.assertIsInstance(packages, list, "expected [[package]] list in Cargo.lock")
        # Upstream `proptest-state-machine` unconditionally depends on `proptest` with
        # `default-features = true` (`fork` + `timeout`), so Cargo feature unification
        # records `rusty-fork` / `wait-timeout` under `proptest` in `Cargo.lock` whenever
        # `proptest-state-machine` is explicitly present in dev-dependencies.
        has_state_machine_in_lock = any(
            isinstance(pkg, dict) and pkg.get("name") == "proptest-state-machine"
            for pkg in packages
        )
        for pkg in packages:
            if not isinstance(pkg, dict):
                continue
            name = pkg.get("name")
            self.assertNotIn(
                name,
                self.DISALLOWED_PBT_CRATES,
                f"disallowed PBT crate {name!r} resolved in Cargo.lock",
            )
            if not has_state_machine_in_lock:
                self.assertNotEqual(
                    name,
                    "rusty-fork",
                    "rusty-fork must not be resolved in Cargo.lock without proptest-state-machine",
                )
            deps = pkg.get("dependencies", [])
            if name == "proptest" and not has_state_machine_in_lock:
                for dep in deps:
                    dep_name = dep.split()[0] if isinstance(dep, str) else ""
                    self.assertNotIn(
                        dep_name,
                        self.DISALLOWED_PROPTEST_LOCK_DEPS,
                        f"proptest in Cargo.lock must not enable fork/timeout dep {dep_name!r}",
                    )
            elif not has_state_machine_in_lock:
                # Non-PBT test harnesses (e.g. `assert_cmd`) may legitimately depend on
                # `wait-timeout`; forbid `rusty-fork` across all non-state-machine packages.
                for dep in deps:
                    dep_name = dep.split()[0] if isinstance(dep, str) else ""
                    self.assertNotEqual(
                        dep_name,
                        "rusty-fork",
                        f"unexpected package {name!r} depends on 'rusty-fork' in Cargo.lock",
                    )

    @classmethod
    def _strip_rust_comments(cls, text: str) -> str:
        def _repl(match: re.Match[str]) -> str:
            tok = match.group(0)
            return tok if tok.startswith('"') else " "

        return cls.RUST_TOKEN_RE.sub(_repl, text)

    @classmethod
    def _extract_brace_body(cls, code: str, open_brace_idx: int) -> str:
        depth = 0
        for idx in range(open_brace_idx, len(code)):
            ch = code[idx]
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    return code[open_brace_idx + 1 : idx]
        return code[open_brace_idx + 1 :]

    @classmethod
    def _find_proptest_fork_violation(cls, text: str) -> str | None:
        code = cls._strip_rust_comments(text)
        match = cls.PROPTEST_FORK_ENABLE_RE.search(code)
        if match is not None:
            return match.group(0)
        for cfg_match in cls.PROPTEST_EXPLICIT_CONFIG_START_RE.finditer(code):
            body = cls._extract_brace_body(code, cfg_match.end() - 1)
            body_hit = cls.PROPTEST_CONFIG_BODY_VIOLATION_RE.search(body)
            if body_hit is not None:
                return f"Config {{ ... {body_hit.group(0)} ... }}"
        has_test_runner = bool(cls.PROPTEST_TEST_RUNNER_REF_RE.search(code))
        if has_test_runner:
            for cfg_match in cls.PROPTEST_BARE_CONFIG_START_RE.finditer(code):
                body = cls._extract_brace_body(code, cfg_match.end() - 1)
                body_hit = cls.PROPTEST_CONFIG_BODY_VIOLATION_RE.search(body)
                if body_hit is not None:
                    return f"Config {{ ... {body_hit.group(0)} ... }}"
        if has_test_runner or cls.PROPTEST_CONFIG_NAME_REF_RE.search(code):
            mut_match = cls.PROPTEST_FIELD_MUTATION_RE.search(code)
            if mut_match is not None:
                return mut_match.group(0)
        return None

    @staticmethod
    def _iter_workspace_rust_files(repo_root: Path, members: list[str]) -> list[Path]:
        seen: set[Path] = set()
        results: list[Path] = []

        def _scan_dir(directory: Path) -> None:
            if not directory.is_dir():
                return
            for dirpath, dirnames, filenames in os.walk(directory):
                dirnames[:] = sorted(d for d in dirnames if d != "target")
                for fname in sorted(filenames):
                    if fname.endswith(".rs"):
                        full = (Path(dirpath) / fname).resolve()
                        if full not in seen:
                            seen.add(full)
                            results.append(Path(dirpath) / fname)

        for root_sub in ("src", "tests", "examples", "benches"):
            _scan_dir(repo_root / root_sub)
        build_rs = repo_root / "build.rs"
        if build_rs.is_file():
            seen.add(build_rs.resolve())
            results.append(build_rs)

        for member in members:
            _scan_dir(repo_root / member)

        return results

    def _validate_no_proptest_fork_enabled_in_sources(
        self, repo_root: Path, members: list[str]
    ) -> None:
        for rs_file in self._iter_workspace_rust_files(repo_root, members):
            text = rs_file.read_text(encoding="utf-8")
            hit = self._find_proptest_fork_violation(text)
            if hit is not None:
                self.fail(
                    f"proptest fork/timeout must never be enabled in "
                    f"{rs_file.relative_to(repo_root)} (matched {hit!r})"
                )

        wf_dir = repo_root / ".github" / "workflows"
        actions_dir = repo_root / ".github" / "actions"
        candidates: list[Path] = [
            repo_root / "Justfile",
            repo_root / "justfile",
            repo_root / ".cargo" / "config.toml",
        ]
        if wf_dir.is_dir():
            candidates.extend(sorted(wf_dir.glob("*.yml")))
            candidates.extend(sorted(wf_dir.glob("*.yaml")))
        if actions_dir.is_dir():
            candidates.extend(sorted(actions_dir.glob("*/action.yml")))
            candidates.extend(sorted(actions_dir.glob("*/action.yaml")))

        scanned: set[Path] = set()
        for extra in candidates:
            if not extra.is_file():
                continue
            resolved = extra.resolve()
            if resolved in scanned:
                continue
            scanned.add(resolved)
            lines = [
                line
                for line in extra.read_text(encoding="utf-8").splitlines()
                if not line.lstrip().startswith("#")
            ]
            match = self.ENV_FORK_RE.search("\n".join(lines))
            if match is not None:
                self.fail(
                    f"proptest fork/timeout env var forbidden in "
                    f"{extra.relative_to(repo_root)} (matched {match.group(0)!r})"
                )

    def test_live_workspace_pbt_hygiene(self) -> None:
        root_cargo = tomllib.loads((REPO_ROOT / "Cargo.toml").read_text(encoding="utf-8"))
        lock_data = tomllib.loads((REPO_ROOT / "Cargo.lock").read_text(encoding="utf-8"))
        raw_members = root_cargo.get("workspace", {}).get("members", [])
        members = _expand_workspace_paths(REPO_ROOT, raw_members)
        member_cargos = {
            f"{m}/Cargo.toml": tomllib.loads(
                (REPO_ROOT / m / "Cargo.toml").read_text(encoding="utf-8")
            )
            for m in members
        }
        self._validate_pbt_dependency_hygiene(root_cargo, member_cargos, lock_data)
        self._validate_no_proptest_fork_enabled_in_sources(REPO_ROOT, members)

    def test_synthetic_pbt_dependency_and_source_guards(self) -> None:
        valid_root = {
            "workspace": {
                "dependencies": {
                    "proptest": {
                        "version": "1.12.0",
                        "default-features": False,
                        "features": ["std", "bit-set", "handle-panics"],
                    },
                    "test-strategy": "0.4.5",
                }
            }
        }
        valid_member = {"dev-dependencies": {"proptest": {"workspace": True}}}
        # Unrelated non-PBT crate (`assert_cmd`) may legitimately depend on `wait-timeout`.
        valid_lock = {
            "package": [
                {"name": "proptest", "dependencies": ["bit-set 0.11.1"]},
                {"name": "assert_cmd", "dependencies": ["wait-timeout 0.2.1"]},
            ]
        }
        self._validate_pbt_dependency_hygiene(
            valid_root, {"crates/a/Cargo.toml": valid_member}, valid_lock
        )

        # Dev-only PBT crates leaked into dependencies / build-dependencies / target.*.dependencies.
        with self.assertRaisesRegex(AssertionError, r"must stay in \[dev-dependencies\]"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": {"dependencies": {"proptest": {"workspace": True}}}},
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, r"must stay in \[dev-dependencies\]"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {
                    "crates/a/Cargo.toml": {
                        "build-dependencies": {"test-strategy": {"workspace": True}}
                    }
                },
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, r"must stay in \[dev-dependencies\]"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {
                    "crates/a/Cargo.toml": {
                        "target": {
                            "cfg(unix)": {
                                "dependencies": {
                                    "p": {
                                        "package": "proptest-state-machine",
                                        "version": "0.9.0",
                                    }
                                }
                            }
                        }
                    }
                },
                valid_lock,
            )

        # Renamed workspace alias inherited via `workspace = true` in normal dependencies.
        renamed_ws_root = {
            "workspace": {
                "dependencies": {
                    "proptest": {"version": "1.12.0", "default-features": False},
                    "pt": {"package": "proptest-state-machine", "version": "0.9.0"},
                }
            }
        }
        with self.assertRaisesRegex(AssertionError, r"must stay in \[dev-dependencies\]"):
            self._validate_pbt_dependency_hygiene(
                renamed_ws_root,
                {"crates/a/Cargo.toml": {"dependencies": {"pt": {"workspace": True}}}},
                valid_lock,
            )

        # Missing `default-features = false` or re-enabling default/fork/timeout features.
        with self.assertRaisesRegex(AssertionError, "default-features = false"):
            self._validate_pbt_dependency_hygiene(
                {"workspace": {"dependencies": {"proptest": "1.12.0"}}},
                {"crates/a/Cargo.toml": valid_member},
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, "default-features = false"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": {"dev-dependencies": {"proptest": "1.12.0"}}},
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, "must not re-enable default-features"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {
                    "crates/a/Cargo.toml": {
                        "dev-dependencies": {
                            "proptest": {"workspace": True, "default-features": True}
                        }
                    }
                },
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, "disallowed proptest feature 'default'"):
            self._validate_pbt_dependency_hygiene(
                {
                    "workspace": {
                        "dependencies": {
                            "proptest": {
                                "version": "1.12.0",
                                "default-features": False,
                                "features": ["default"],
                            }
                        }
                    }
                },
                {"crates/a/Cargo.toml": valid_member},
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, "disallowed proptest feature 'fork'"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {
                    "crates/a/Cargo.toml": {
                        "dev-dependencies": {
                            "proptest": {"workspace": True, "features": ["fork", "timeout"]}
                        }
                    }
                },
                valid_lock,
            )

        # Disallowed PBT crates in manifests and Cargo.lock.
        with self.assertRaisesRegex(AssertionError, "disallowed PBT crate 'quickcheck'"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": {"dev-dependencies": {"quickcheck": "1.0"}}},
                valid_lock,
            )
        with self.assertRaisesRegex(AssertionError, "disallowed PBT crate 'hegeltest'"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": valid_member},
                {
                    "package": [
                        {"name": "proptest", "dependencies": ["bit-set 0.11.1"]},
                        {"name": "hegeltest", "dependencies": []},
                    ]
                },
            )

        # Cargo.lock checks for `rusty-fork` and `wait-timeout` under `proptest`.
        with self.assertRaisesRegex(AssertionError, "fork/timeout dep 'rusty-fork'"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": valid_member},
                {"package": [{"name": "proptest", "dependencies": ["rusty-fork 0.3.1"]}]},
            )
        with self.assertRaisesRegex(AssertionError, "fork/timeout dep 'wait-timeout'"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": valid_member},
                {"package": [{"name": "proptest", "dependencies": ["wait-timeout 0.2.1"]}]},
            )
        with self.assertRaisesRegex(AssertionError, "rusty-fork"):
            self._validate_pbt_dependency_hygiene(
                valid_root,
                {"crates/a/Cargo.toml": valid_member},
                {
                    "package": [
                        {"name": "proptest", "dependencies": ["bit-set 0.11.1"]},
                        {"name": "rusty-fork", "dependencies": []},
                    ]
                },
            )

        # Opt-in `proptest-state-machine` in dev-deps permits Cargo feature unification in lockfile.
        self._validate_pbt_dependency_hygiene(
            valid_root,
            {
                "crates/a/Cargo.toml": {
                    "dev-dependencies": {
                        "proptest": {"workspace": True},
                        "proptest-state-machine": "0.9.0",
                    }
                }
            },
            {
                "package": [
                    {
                        "name": "proptest",
                        "dependencies": [
                            "bit-set 0.11.1",
                            "rusty-fork 0.3.1",
                            "wait-timeout 0.2.1",
                        ],
                    },
                    {"name": "proptest-state-machine", "dependencies": ["proptest 1.12.0"]},
                    {"name": "rusty-fork", "dependencies": ["wait-timeout 0.2.1"]},
                ]
            },
        )

        # Rust source scanner positive & negative cases.
        for bad_src in (
            "use proptest::test_runner::Config;\nConfig { fork: true, ..Config::default() }",
            "use proptest::test_runner::Config;\nConfig { timeout: 1000, ..Config::default() }",
            "use proptest::test_runner::Config;\nConfig { timeout: 1_000, ..Config::default() }",
            "use proptest::test_runner::Config;\nConfig { timeout: TIMEOUT_MS, ..Config::default() }",
            'use proptest::test_runner::Config;\nlet u = "http://x"; let c = Config { fork: true, ..Config::default() };',
            "use proptest::test_runner::Config;\nConfig { failure_persistence: Some(Box::new(X {})), fork: true, .. }",
            "proptest::test_runner::Config { timeout: 500, ..Default::default() }",
            "use proptest::{prelude::*, test_runner::Config};\nConfig { fork: true, ..Config::default() }",
            "use proptest::{prelude::*, test_runner::Config};\nlet mut c = Config::default(); c.timeout = 100;",
            "use proptest::test_runner;\ntest_runner::Config { timeout: 500, ..Default::default() }",
            "ProptestConfig { fork: true, ..ProptestConfig::default() }",
            "proptest::prelude::ProptestConfig { timeout: 250, ..Default::default() }",
            "#[proptest(cases = 16, fork = true)]",
            "#[proptest(cases = 16, timeout = 500)]",
            "use proptest::test_runner::Config;\nlet mut c = Config::default(); c.fork = true;",
            "use proptest::test_runner::Config;\nlet mut c = Config::default(); c.timeout = 100;",
            "use proptest::prelude::*;\nlet mut c = ProptestConfig::default(); c.timeout = 100;",
            'std::env::var("PROPTEST_FORK")',
            'std::env::var("PROPTEST_TIMEOUT")',
        ):
            self.assertIsNotNone(
                self._find_proptest_fork_violation(bad_src),
                f"expected fork/timeout violation in: {bad_src!r}",
            )

        for ok_src in (
            "// Never set PROPTEST_FORK or fork = true",
            "/* proptest::test_runner::Config { fork: true, timeout: 1000 } */",
            "use proptest::test_runner::Config;\nConfig { fork: false, timeout: 0, ..Config::default() }",
            "ProptestConfig { fork: false, timeout: 0, ..ProptestConfig::default() }",
            "SessionTarget { fork: true }",
            "struct Config { timeout: Duration }\nlet c = Config { timeout: Duration::from_secs(5) };",
            "use proptest::prelude::*;\nlet c = Config { timeout: Duration::from_secs(5) };",
        ):
            self.assertIsNone(
                self._find_proptest_fork_violation(ok_src),
                f"unexpected fork/timeout false positive in: {ok_src!r}",
            )

        # Workflow / Justfile / .cargo/config.toml env-var scanner negative test.
        with tempfile.TemporaryDirectory() as tmp:
            syn_root = Path(tmp)
            (syn_root / "Justfile").write_text("test:\n    PROPTEST_FORK=1 cargo test\n", encoding="utf-8")
            with self.assertRaisesRegex(AssertionError, "PROPTEST_FORK"):
                self._validate_no_proptest_fork_enabled_in_sources(syn_root, [])


class CompositeActionAndWorkflowGuardSpec(unittest.TestCase):
    """Composite-action ``bash -n`` linter and unconditional-step guard (RP-05)."""

    UNCONDITIONAL_STEP_GUARD_RE = re.compile(r"(?m)^\s*(?:-\s+)?(if|continue-on-error):")
    CONTINUE_ON_ERROR_RE = re.compile(r"(?m)^\s*(?:-\s+)?continue-on-error:")
    ALLOWED_HYGIENE_IF_RE = re.compile(
        r"(?m)^\s*(?:-\s+)?if:\s*\$\{\{\s*!cancelled\(\)"
        r"(?:\s*&&\s*steps\.[A-Za-z0-9_-]+\.outcome\s*==\s*'success')*\s*\}\}\s*$"
    )
    RUN_STEP_RE = re.compile(r"(?m)^[ \t]*(?:-[ \t]+)?run:[ \t]*(.*)$")
    SHELL_LINE_RE = re.compile(r"(?m)^[ \t]*(?:-[ \t]+)?shell:[ \t]*(\S+)")

    @staticmethod
    def _yaml_section(text: str, header: str) -> str:
        lines = text.splitlines()
        for idx, line in enumerate(lines):
            if line == header:
                base_indent = len(line) - len(line.lstrip(" "))
                body = [line]
                for sub in lines[idx + 1 :]:
                    if not sub.strip():
                        body.append(sub)
                        continue
                    sub_indent = len(sub) - len(sub.lstrip(" "))
                    if sub_indent <= base_indent:
                        break
                    body.append(sub)
                return "\n".join(body)
        raise AssertionError(f"YAML section {header!r} not found")

    @staticmethod
    def _yaml_steps(section_text: str) -> list[str]:
        lines = section_text.splitlines()
        steps_idx = None
        steps_indent = 0
        for idx, line in enumerate(lines):
            if line.strip() == "steps:":
                steps_idx = idx
                steps_indent = len(line) - len(line.lstrip(" "))
                break
        if steps_idx is None:
            raise AssertionError("steps: block not found")

        item_indent = None
        blocks: list[list[str]] = []
        for line in lines[steps_idx + 1 :]:
            if not line.strip():
                if blocks:
                    blocks[-1].append(line)
                continue
            indent = len(line) - len(line.lstrip(" "))
            if indent <= steps_indent:
                break
            if item_indent is None:
                item_indent = indent
            if indent == item_indent and line.lstrip(" ").startswith("- "):
                blocks.append([line])
            elif blocks:
                blocks[-1].append(line)
        return ["\n".join(b) for b in blocks]

    @staticmethod
    def _yaml_block_scalar_text(section_text: str, key: str) -> str:
        lines = section_text.splitlines()
        header_re = re.compile(rf"^(?:-\s+)?{re.escape(key)}:\s*\|[+-]?$")
        for idx, line in enumerate(lines):
            stripped = line.lstrip(" ")
            if header_re.match(stripped):
                key_col = line.index(f"{key}:")
                raw: list[str] = []
                for sub in lines[idx + 1 :]:
                    if not sub.strip():
                        raw.append("")
                        continue
                    sub_indent = len(sub) - len(sub.lstrip(" "))
                    if sub_indent <= key_col:
                        break
                    raw.append(sub)
                while raw and raw[-1] == "":
                    raw.pop()
                return textwrap.dedent("\n".join(raw)) + "\n"
        raise AssertionError(f"block scalar {key!r} not found")

    @classmethod
    def _extract_step_run_script(cls, step: str) -> str:
        match = cls.RUN_STEP_RE.search(step)
        if match is None:
            raise AssertionError(f"step has no run: field:\n{step}")
        inline = match.group(1).strip()
        if inline in ("|", "|-", "|+"):
            return cls._yaml_block_scalar_text(step, "run")
        raise AssertionError(
            f"expected literal block scalar (|, |-, |+) for run: field, "
            f"got {inline!r} in step:\n{step}"
        )

    def _assert_bash_syntax_ok(self, script: str, context: str) -> None:
        res = subprocess.run(
            ["bash", "-n"],
            input=script,
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(
            res.returncode,
            0,
            f"bash -n failed on {context}:\n{script}\nstderr: {res.stderr}",
        )

    def _lint_composite_action_text(self, label: str, text: str) -> int:
        steps = self._yaml_steps(text)
        checked = 0
        for idx, step in enumerate(steps, start=1):
            if not self.RUN_STEP_RE.search(step):
                continue
            shell_match = self.SHELL_LINE_RE.search(step)
            shell = shell_match.group(1).strip("'\"") if shell_match else "bash"
            if shell not in {"bash", "sh"}:
                continue
            script = self._extract_step_run_script(step)
            self._assert_bash_syntax_ok(script, f"{label} step #{idx}")
            checked += 1
        return checked

    def _assert_mandatory_hygiene_gate_step(self, step: str, label: str) -> None:
        self.assertNotRegex(
            step,
            self.CONTINUE_ON_ERROR_RE,
            f"mandatory gate {label} must never set continue-on-error",
        )
        if self.UNCONDITIONAL_STEP_GUARD_RE.search(step):
            self.assertRegex(
                step,
                self.ALLOWED_HYGIENE_IF_RE,
                f"mandatory gate {label} may only guard on !cancelled() / prerequisite outcomes:\n{step}",
            )

    def test_composite_actions_pass_bash_syntax_lint(self) -> None:
        actions_dir = REPO_ROOT / ".github" / "actions"
        action_files: list[Path] = []
        if actions_dir.is_dir():
            action_files = sorted(
                [*actions_dir.glob("*/action.yml"), *actions_dir.glob("*/action.yaml")]
            )
        for action_file in action_files:
            rel = action_file.relative_to(REPO_ROOT).as_posix()
            self._lint_composite_action_text(rel, action_file.read_text(encoding="utf-8"))

        # Synthetic positive cases: heredocs with indentation/blank lines, dash-form, |- and |+.
        heredoc_step = (
            "    - name: Example heredoc\n"
            "      shell: bash\n"
            "      run: |\n"
            "        cat <<'EOF'\n"
            "          indented body\n"
            "\n"
            "        EOF\n"
        )
        extracted = self._extract_step_run_script(heredoc_step)
        self.assertEqual(extracted, "cat <<'EOF'\n  indented body\n\nEOF\n")
        self._assert_bash_syntax_ok(extracted, "synthetic heredoc")

        dash_step = (
            "    - run: |-\n"
            "        cat <<'EOF'\n"
            "          body\n"
            "        EOF\n"
            "      shell: bash\n"
        )
        self.assertEqual(self._extract_step_run_script(dash_step), "cat <<'EOF'\n  body\nEOF\n")

        # Synthetic negative cases: malformed bash and non-literal run: forms.
        malformed_action = textwrap.dedent(
            """\
            name: broken
            runs:
              using: composite
              steps:
                - name: Broken bash
                  shell: bash
                  run: |
                    if true; then
                      echo missing_fi
            """
        )
        with self.assertRaisesRegex(AssertionError, "bash -n failed"):
            self._lint_composite_action_text("broken/action.yml", malformed_action)

        for bad_step in (
            "    - name: Folded strip\n      run: >-\n        if then fi ((( broken\n",
            "    - name: Folded\n      run: >\n        if then fi ((( broken\n",
            '    - name: Quoted\n      run: "if then fi ((( broken"\n',
            "    - name: Empty\n      run:\n      shell: bash\n",
        ):
            with self.assertRaisesRegex(AssertionError, "expected literal block scalar"):
                self._extract_step_run_script(bad_step)

    def test_ci_mandatory_steps_guard_against_silent_skips_and_continue_on_error(self) -> None:
        ci_text = (REPO_ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")

        # 1. Surface detector (`plan.detect`) and aggregate gate (`ci-ok`) must be unconditional.
        plan_section = self._yaml_section(ci_text, "  plan:")
        self.assertNotRegex(
            plan_section,
            r"(?m)^    if:",
            "plan job must not carry a job-level if; skipping plan bypasses downstream gating",
        )
        plan_steps = self._yaml_steps(plan_section)
        detect_steps = [s for s in plan_steps if re.search(r"(?m)^\s+id:\s*detect\s*$", s)]
        self.assertEqual(len(detect_steps), 1, "expected id: detect step in plan job")
        self.assertNotRegex(detect_steps[0], self.UNCONDITIONAL_STEP_GUARD_RE)

        ci_ok_steps = self._yaml_steps(self._yaml_section(ci_text, "  ci-ok:"))
        self.assertGreaterEqual(len(ci_ok_steps), 1, "expected aggregate fold step in ci-ok job")
        for step in ci_ok_steps:
            self.assertNotRegex(step, self.UNCONDITIONAL_STEP_GUARD_RE)

        # 2. Hygiene job and prerequisites must be unconditional; mandatory security/hygiene gates
        #    must never gain `continue-on-error:` or skip-conditions beyond !cancelled()/prereq checks.
        hygiene_section = self._yaml_section(ci_text, "  hygiene:")
        self.assertNotRegex(
            hygiene_section,
            r"(?m)^    if:",
            "hygiene job must not carry a job-level if; a skipped job passes ci-ok",
        )
        hygiene_steps = self._yaml_steps(hygiene_section)
        for prereq_id in ("toolchain", "install-action-tools"):
            found = [s for s in hygiene_steps if re.search(rf"(?m)^\s+id:\s*{prereq_id}\s*$", s)]
            self.assertEqual(len(found), 1, f"expected unconditional id: {prereq_id} in hygiene")
            self.assertNotRegex(found[0], self.UNCONDITIONAL_STEP_GUARD_RE)

        tools_steps = [
            s
            for s in hygiene_steps
            if re.search(r"(?m)^\s+id:\s*tools\s*$", s) or "setup-ci-tools" in s
        ]
        self.assertGreaterEqual(len(tools_steps), 1, "expected hygiene tools setup step")
        for step in tools_steps:
            self.assertNotRegex(step, self.UNCONDITIONAL_STEP_GUARD_RE)

        for gate_id in (
            "rustfmt",
            "security",
            "zizmor",
            "workflow_lint",
            "hygiene_parallel",
            "lychee",
        ):
            found = [s for s in hygiene_steps if re.search(rf"(?m)^\s+id:\s*{gate_id}\s*$", s)]
            self.assertEqual(len(found), 1, f"expected mandatory gate id: {gate_id} in hygiene")
            self._assert_mandatory_hygiene_gate_step(found[0], f"hygiene.{gate_id}")

        # 3. Synthetic positive/negative tests for UNCONDITIONAL_STEP_GUARD_RE & hygiene validator.
        self.assertRegex("      - if: false\n        run: true\n", self.UNCONDITIONAL_STEP_GUARD_RE)
        self.assertRegex(
            "      - continue-on-error: true\n        run: true\n",
            self.UNCONDITIONAL_STEP_GUARD_RE,
        )
        self.assertRegex("        if: false\n", self.UNCONDITIONAL_STEP_GUARD_RE)
        self.assertRegex("        continue-on-error: true\n", self.UNCONDITIONAL_STEP_GUARD_RE)
        self.assertNotRegex(
            "      - name: Lint\n        run: echo if:\n",
            self.UNCONDITIONAL_STEP_GUARD_RE,
        )

        self._assert_mandatory_hygiene_gate_step(
            "      - name: Audit\n"
            "        if: ${{ !cancelled() && steps.tools.outcome == 'success' }}\n"
            "        run: true\n",
            "valid-pattern-c",
        )
        for bad_gate in (
            "      - name: Audit\n        continue-on-error: true\n        run: true\n",
            "      - continue-on-error: true\n        run: true\n",
            "      - name: Audit\n        if: false\n        run: true\n",
            "      - if: ${{ needs.plan.outputs.code == 'true' }}\n        run: true\n",
        ):
            with self.assertRaises(AssertionError, msg=f"expected rejection for:\n{bad_gate}"):
                self._assert_mandatory_hygiene_gate_step(bad_gate, "synthetic-bad")


class WorkspaceMemberCoverageSpec(unittest.TestCase):
    """Dynamic workspace member partition and manifest hygiene guard (RP-10)."""

    def _validate_workspace(self, repo_root: Path) -> set[str]:
        root_manifest_path = repo_root / "Cargo.toml"
        self.assertTrue(root_manifest_path.is_file(), f"missing {root_manifest_path}")
        root_cargo = tomllib.loads(root_manifest_path.read_text(encoding="utf-8"))

        ws = root_cargo.get("workspace")
        self.assertIsInstance(ws, dict, "root Cargo.toml must declare [workspace]")
        resolver = ws.get("resolver")
        self.assertIn(resolver, {"2", "3"}, f"expected workspace resolver 2 or 3, got {resolver!r}")

        raw_members = ws.get("members", [])
        self.assertIsInstance(raw_members, list)
        self.assertTrue(raw_members, "[workspace].members must be non-empty")
        members = _expand_workspace_paths(repo_root, raw_members)
        self.assertEqual(
            len(members),
            len(set(members)),
            f"duplicate workspace member paths: {members}",
        )

        raw_exclude = ws.get("exclude", [])
        self.assertIsInstance(raw_exclude, list)
        excluded = set(_expand_workspace_paths(repo_root, raw_exclude))

        seen_pkg_names: set[str] = set()
        manifests_to_check: list[tuple[str, dict]] = []
        has_root_pkg = isinstance(root_cargo.get("package"), dict)
        if has_root_pkg:
            manifests_to_check.append(("Cargo.toml", root_cargo))

        for member in members:
            manifest_path = repo_root / member / "Cargo.toml"
            self.assertTrue(
                manifest_path.is_file(),
                f"workspace member {member!r} missing Cargo.toml at {manifest_path}",
            )
            manifests_to_check.append(
                (f"{member}/Cargo.toml", tomllib.loads(manifest_path.read_text(encoding="utf-8")))
            )

        for label, manifest in manifests_to_check:
            pkg = manifest.get("package")
            self.assertIsInstance(pkg, dict, f"{label} must declare [package]")
            name = pkg.get("name")
            self.assertTrue(
                isinstance(name, str) and bool(name.strip()),
                f"{label} must declare a non-empty string [package].name",
            )
            self.assertNotIn(
                name,
                seen_pkg_names,
                f"duplicate workspace package name {name!r} in {label}",
            )
            seen_pkg_names.add(name)

            version = pkg.get("version")
            valid_version = (isinstance(version, str) and bool(version.strip())) or (
                isinstance(version, dict) and version.get("workspace") is True
            )
            self.assertTrue(
                valid_version,
                f"{label} must declare [package].version (literal or workspace = true)",
            )

            lints = manifest.get("lints")
            self.assertTrue(
                isinstance(lints, dict) and lints.get("workspace") is True,
                f"{label} must inherit workspace lints via `[lints] workspace = true`",
            )

        default_members = ws.get("default-members")
        if default_members is not None:
            self.assertIsInstance(default_members, list)
            valid_defaults = set(members)
            if has_root_pkg:
                valid_defaults.add(".")
            for entry in default_members:
                norm = "." if entry in {".", "./"} else Path(entry).as_posix()
                self.assertIn(
                    norm,
                    valid_defaults,
                    f"[workspace].default-members entry {entry!r} not in workspace members",
                )

        # Every crate under crates/*/Cargo.toml must be listed in members or exclude.
        crates_dir = repo_root / "crates"
        if crates_dir.is_dir():
            known = set(members) | excluded
            for child_manifest in sorted(crates_dir.glob("*/Cargo.toml")):
                rel_dir = child_manifest.parent.relative_to(repo_root).as_posix()
                self.assertIn(
                    rel_dir,
                    known,
                    f"crate {rel_dir!r} exists under crates/ but is omitted from "
                    "[workspace].members and [workspace].exclude",
                )

        return seen_pkg_names

    def test_live_workspace_members_have_valid_metadata_and_workspace_lints(self) -> None:
        pkgs = self._validate_workspace(REPO_ROOT)
        self.assertGreaterEqual(len(pkgs), 1)

    def test_synthetic_workspace_member_guards(self) -> None:
        def _write_ws(
            root: Path,
            *,
            root_toml: str,
            crates: dict[str, str],
        ) -> None:
            (root / "Cargo.toml").write_text(root_toml, encoding="utf-8")
            for rel_dir, body in crates.items():
                target = root / rel_dir
                target.mkdir(parents=True, exist_ok=True)
                (target / "Cargo.toml").write_text(body, encoding="utf-8")

        # 1. Valid renamed child repo with extra member and excluded generated crate.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_ws(
                root,
                root_toml=textwrap.dedent(
                    """\
                    [workspace]
                    members = ["crates/alpha", "crates/beta"]
                    exclude = ["crates/generated_sdk"]
                    default-members = [".", "crates/alpha"]
                    resolver = "3"

                    [package]
                    name = "acme-kit"
                    version = "0.1.0"

                    [lints]
                    workspace = true
                    """
                ),
                crates={
                    "crates/alpha": '[package]\nname = "acme-alpha"\nversion = "0.1.0"\n[lints]\nworkspace = true\n',
                    "crates/beta": '[package]\nname = "acme-beta"\nversion = "0.1.0"\n[lints]\nworkspace = true\n',
                    "crates/generated_sdk": '[package]\nname = "gen_sdk"\nversion = "0.0.0"\n',
                },
            )
            self.assertEqual(
                self._validate_workspace(root),
                {"acme-kit", "acme-alpha", "acme-beta"},
            )

        # 2. Missing `[lints] workspace = true` fails.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_ws(
                root,
                root_toml='[workspace]\nmembers = ["crates/a"]\nresolver = "3"\n',
                crates={"crates/a": '[package]\nname = "a"\nversion = "0.1.0"\n'},
            )
            with self.assertRaisesRegex(AssertionError, "workspace = true"):
                self._validate_workspace(root)

        # 3. Orphan crate under crates/ omitted from members & exclude fails.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_ws(
                root,
                root_toml='[workspace]\nmembers = ["crates/a"]\nresolver = "3"\n',
                crates={
                    "crates/a": '[package]\nname = "a"\nversion = "0.1.0"\n[lints]\nworkspace = true\n',
                    "crates/orphan": '[package]\nname = "orphan"\nversion = "0.1.0"\n[lints]\nworkspace = true\n',
                },
            )
            with self.assertRaisesRegex(AssertionError, "omitted from"):
                self._validate_workspace(root)

        # 4. Dangling default-members entry fails.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_ws(
                root,
                root_toml=(
                    '[workspace]\nmembers = ["crates/a"]\n'
                    'default-members = ["crates/missing"]\nresolver = "3"\n'
                ),
                crates={
                    "crates/a": '[package]\nname = "a"\nversion = "0.1.0"\n[lints]\nworkspace = true\n'
                },
            )
            with self.assertRaisesRegex(AssertionError, "default-members"):
                self._validate_workspace(root)

        # 5. Duplicate package name fails.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_ws(
                root,
                root_toml='[workspace]\nmembers = ["crates/a", "crates/b"]\nresolver = "3"\n',
                crates={
                    "crates/a": '[package]\nname = "dup"\nversion = "0.1.0"\n[lints]\nworkspace = true\n',
                    "crates/b": '[package]\nname = "dup"\nversion = "0.1.0"\n[lints]\nworkspace = true\n',
                },
            )
            with self.assertRaisesRegex(AssertionError, "duplicate workspace package name"):
                self._validate_workspace(root)


if __name__ == "__main__":
    unittest.main()
