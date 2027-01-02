"""Zero-dependency Tier-1 unit tests for ``scripts/test_changed.py``.

Runs in under a second via Python 3.11+ standard library only:
    python3 -m unittest discover -s scripts -p 'test_test_changed.py' -v

Uses synthetic ``example-*`` fixture package names with zero repository
identity literals so this suite passes both here and in stamped children.
"""

from __future__ import annotations

import io
import json
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import test_changed  # noqa: E402


def _fake_workspace_metadata(root: Path) -> dict[str, object]:
    """Build a 4-crate library-first Cargo metadata fixture (with non-default web crate)."""
    r = root.resolve()
    return {
        "workspace_root": str(r),
        "workspace_members": [
            "example-app 0.1.0 (path+file:///root)",
            "example-core 0.1.0 (path+file:///core)",
            "example-cli 0.1.0 (path+file:///cli)",
            "example-web 0.1.0 (path+file:///web)",
        ],
        "workspace_default_members": [
            "example-app 0.1.0 (path+file:///root)",
            "example-core 0.1.0 (path+file:///core)",
            "example-cli 0.1.0 (path+file:///cli)",
        ],
        "packages": [
            {
                "id": "example-app 0.1.0 (path+file:///root)",
                "name": "example-app",
                "manifest_path": str(r / "Cargo.toml"),
                "dependencies": [{"name": "example-core", "kind": None}],
            },
            {
                "id": "example-core 0.1.0 (path+file:///core)",
                "name": "example-core",
                "manifest_path": str(r / "crates/core/Cargo.toml"),
                "dependencies": [],
            },
            {
                "id": "example-cli 0.1.0 (path+file:///cli)",
                "name": "example-cli",
                "manifest_path": str(r / "crates/cli/Cargo.toml"),
                "dependencies": [{"name": "example-app", "kind": None}],
            },
            {
                "id": "example-web 0.1.0 (path+file:///web)",
                "name": "example-web",
                "manifest_path": str(r / "crates/web/Cargo.toml"),
                "dependencies": [{"name": "example-app", "kind": None}],
            },
        ],
    }


def _git(cwd: Path, *args: str) -> str:
    proc = subprocess.run(
        [
            "git",
            "-c",
            "user.name=Test User",
            "-c",
            "user.email=test@example.invalid",
            "-c",
            "commit.gpgSign=false",
            "-c",
            "tag.gpgSign=false",
            "-c",
            "core.hooksPath=/dev/null",
            *args,
        ],
        cwd=cwd,
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout.strip()


def _init_repo(root: Path) -> None:
    _git(root, "init", "-q", "-b", "main")
    for rel, content in [
        ("Cargo.toml", "[workspace]\nmembers = [\"crates/core\", \"crates/cli\", \"crates/web\"]\n"),
        ("README.md", "# Example\n"),
        ("lefthook.yml", "pre-commit:\n  jobs: []\n"),
        ("src/lib.rs", "pub fn root() {}\n"),
        ("crates/core/Cargo.toml", "[package]\nname = \"example-core\"\n"),
        ("crates/core/src/lib.rs", "pub fn core() {}\n"),
        ("crates/cli/Cargo.toml", "[package]\nname = \"example-cli\"\n"),
        ("crates/cli/src/lib.rs", "pub fn cli() {}\n"),
        ("crates/web/Cargo.toml", "[package]\nname = \"example-web\"\n"),
        ("crates/web/src/lib.rs", "pub fn web() {}\n"),
    ]:
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    _git(root, "add", "-A")
    _git(root, "commit", "-q", "-m", "chore: initial")


class ClassificationSpec(unittest.TestCase):
    """Verify reverse-DAG, web-inclusion, contract-routing, and fail-closed rules."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name).resolve()
        self.graph = test_changed.parse_workspace_metadata(_fake_workspace_metadata(self.root))

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_leaf_cli_edit_selects_only_cli(self) -> None:
        plan = test_changed.classify_changes("wt", ["crates/cli/src/exit.rs"], None, self.graph)
        self.assertEqual(plan.mode, "targeted")
        self.assertEqual(plan.packages, ["example-cli"])
        self.assertFalse(plan.run_contracts)
        self.assertFalse(plan.include_workspace_edges)
        cmd = test_changed.build_nextest_command(plan)
        assert cmd is not None
        self.assertIn("--workspace", cmd)
        self.assertIn("--profile", cmd)
        self.assertIn("tdd", cmd)
        self.assertIn("--no-tests=pass", cmd)
        self.assertIn("(package(=example-cli))", cmd)

    def test_core_edit_includes_non_default_web_and_workspace_edges(self) -> None:
        plan = test_changed.classify_changes("wt", ["crates/core/src/service.rs"], None, self.graph)
        self.assertEqual(plan.mode, "targeted")
        self.assertEqual(plan.packages, ["example-app", "example-cli", "example-core", "example-web"])
        self.assertFalse(plan.run_contracts)
        self.assertTrue(plan.include_workspace_edges)
        cmd = test_changed.build_nextest_command(plan)
        assert cmd is not None
        filter_expr = cmd[cmd.index("-E") + 1]
        self.assertIn("package(=example-web)", filter_expr)
        # Non-code contracts excluded, while contracts::workspace_edges::* stays included!
        self.assertIn("binary(/^(bootstrap_acceptance|contracts|parity_audit)$/)", filter_expr)
        self.assertIn(
            "(package(=example-app) & binary(=contracts) & test(/^workspace_edges::/))",
            filter_expr,
        )

    def test_web_and_openapi_edits_select_web_crate(self) -> None:
        for changed in (["crates/web/src/cors.rs"], ["openapi/openapi.json"]):
            plan = test_changed.classify_changes("wt", changed, None, self.graph)
            self.assertEqual(plan.mode, "targeted")
            self.assertEqual(plan.packages, ["example-web"])

    def test_non_rs_repo_contract_routes_to_ci_contracts(self) -> None:
        for rel in ("lefthook.yml", "Justfile", "docs/SUMMARY.md", "press/press-source.toml", ".github/workflows/ci.yml"):
            plan = test_changed.classify_changes("wt", [rel], None, self.graph)
            self.assertEqual(plan.mode, "targeted", rel)
            self.assertEqual(plan.packages, [], rel)
            self.assertTrue(plan.run_contracts, rel)
            cmd = test_changed.build_nextest_command(plan)
            assert cmd is not None
            filter_expr = cmd[cmd.index("-E") + 1]
            self.assertIn("package(=example-app)", filter_expr)
            self.assertIn("binary(/^(bootstrap_acceptance|contracts|parity_audit)$/)", filter_expr)

    def test_docs_only_readme_exits_without_nextest(self) -> None:
        plan = test_changed.classify_changes("wt", ["README.md", "projects/P01.md"], None, self.graph)
        self.assertEqual(plan.mode, "docs_only")
        self.assertEqual(plan.packages, [])
        self.assertIsNone(test_changed.build_nextest_command(plan))
        self.assertIn("exit 0", test_changed.format_rationale(plan))

    def test_global_config_and_unknown_files_fail_closed(self) -> None:
        for rel in ("Cargo.toml", "Cargo.lock", "rust-toolchain.toml", ".config/nextest.toml", "mystery.bin"):
            plan = test_changed.classify_changes("wt", [rel], None, self.graph)
            self.assertEqual(plan.mode, "full_workspace", rel)
            self.assertEqual(plan.packages, ["example-app", "example-cli", "example-core", "example-web"])
            cmd = test_changed.build_nextest_command(plan)
            assert cmd is not None
            self.assertNotIn("-E", cmd)

    def test_member_manifest_edit_includes_workspace_edges(self) -> None:
        plan = test_changed.classify_changes("wt", ["crates/cli/Cargo.toml"], None, self.graph)
        self.assertEqual(plan.mode, "targeted")
        self.assertEqual(plan.packages, ["example-cli"])
        self.assertEqual(plan.effective_packages(), ["example-app", "example-cli"])
        self.assertTrue(plan.include_workspace_edges)
        cmd = test_changed.build_nextest_command(plan)
        assert cmd is not None
        filter_expr = cmd[cmd.index("-E") + 1]
        self.assertIn(
            "(package(=example-app) & binary(=contracts) & test(/^workspace_edges::/))",
            filter_expr,
        )

    def test_root_integration_and_contract_test_routing(self) -> None:
        # Root integration test edit scopes to root package only (no reverse-dep fan-out, no contracts).
        integ = test_changed.classify_changes(
            "wt", ["tests/integration/error_contract.rs"], None, self.graph
        )
        self.assertEqual(integ.mode, "targeted")
        self.assertEqual(integ.packages, ["example-app"])
        self.assertFalse(integ.run_contracts)
        self.assertFalse(integ.include_workspace_edges)
        cmd_integ = test_changed.build_nextest_command(integ)
        assert cmd_integ is not None
        filt_integ = cmd_integ[cmd_integ.index("-E") + 1]
        self.assertIn("package(=example-app)", filt_integ)
        self.assertIn("not (package(=example-app) & binary(/^(bootstrap_acceptance|contracts|parity_audit)$/))", filt_integ)
        self.assertNotIn("example-cli", filt_integ)
        self.assertNotIn("example-web", filt_integ)
        self.assertNotIn("workspace_edges", filt_integ)

        # Contract module and standalone template-only contract edits route strictly to contract binaries.
        for rel in (
            "tests/contracts/main.rs",
            "tests/contracts/repo_hygiene.rs",
            "tests/contracts/workspace_edges.rs",
            "tests/bootstrap_acceptance.rs",
            "tests/parity_audit.rs",
        ):
            plan = test_changed.classify_changes("wt", [rel], None, self.graph)
            self.assertEqual(plan.mode, "targeted", rel)
            self.assertEqual(plan.packages, [], rel)
            self.assertTrue(plan.run_contracts, rel)
            self.assertFalse(plan.include_workspace_edges, rel)
            self.assertEqual(plan.effective_packages(), ["example-app"], rel)
            cmd = test_changed.build_nextest_command(plan)
            assert cmd is not None
            filt = cmd[cmd.index("-E") + 1]
            self.assertEqual(
                filt,
                "(package(=example-app) & binary(/^(bootstrap_acceptance|contracts|parity_audit)$/))",
                rel,
            )

    def test_license_contributors_and_research_index_route_to_contracts(self) -> None:
        for rel in ("LICENSE", "LICENSE-MIT", "LICENSE-APACHE", "CONTRIBUTORS.md", "research/CLAUDE.md"):
            plan = test_changed.classify_changes("wt", [rel], None, self.graph)
            self.assertEqual(plan.mode, "targeted", rel)
            self.assertTrue(plan.run_contracts, rel)
            self.assertFalse(test_changed.is_pure_docs_path(rel), rel)
            self.assertEqual(plan.effective_packages(), ["example-app"], rel)
        # Other files under research/ remain pure non-contract docs.
        plan_res = test_changed.classify_changes("wt", ["research/topics/01/notes.md"], None, self.graph)
        self.assertEqual(plan_res.mode, "docs_only")
        self.assertTrue(test_changed.is_pure_docs_path("research/topics/01/notes.md"))

    def test_web_shared_contract_files_select_web_and_contracts(self) -> None:
        for rel in ("Dockerfile", ".dockerignore", "openapi-to-rust.toml"):
            plan = test_changed.classify_changes("wt", [rel], None, self.graph)
            self.assertEqual(plan.mode, "targeted", rel)
            self.assertEqual(plan.packages, ["example-web"], rel)
            self.assertTrue(plan.run_contracts, rel)
            self.assertEqual(plan.effective_packages(), ["example-app", "example-web"], rel)
            cmd = test_changed.build_nextest_command(plan)
            assert cmd is not None
            filter_expr = cmd[cmd.index("-E") + 1]
            self.assertIn("package(=example-web)", filter_expr)
            self.assertIn("package(=example-app)", filter_expr)


class GitScopeAndEdgeCasesSpec(unittest.TestCase):
    """Verify staged, unstaged, untracked, deleted, renames, detached HEAD, shallow clones, and fallbacks."""

    def test_staged_unstaged_untracked_deleted_and_no_renames(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            _init_repo(repo)

            # Unstaged edit, staged edit, untracked test, deleted file, and rename (must appear as both paths).
            (repo / "crates/cli/src/lib.rs").write_text("pub fn cli() { let _ = 1; }\n", encoding="utf-8")
            (repo / "crates/web/src/lib.rs").write_text("pub fn web() { let _ = 1; }\n", encoding="utf-8")
            _git(repo, "add", "crates/web/src/lib.rs")
            (repo / "crates/cli/tests").mkdir(parents=True, exist_ok=True)
            (repo / "crates/cli/tests/brand_new.rs").write_text("// new\n", encoding="utf-8")
            (repo / "README.md").rename(repo / "README_MOVED.md")
            _git(repo, "add", "-A", "README.md", "README_MOVED.md")

            scope, files, fallback = test_changed.collect_changed_files(repo)
            self.assertIsNone(fallback)
            self.assertIn("worktree", scope)
            self.assertIn("crates/cli/src/lib.rs", files)
            self.assertIn("crates/web/src/lib.rs", files)
            self.assertIn("crates/cli/tests/brand_new.rs", files)
            # --no-renames reports both old and new paths for a renamed file.
            self.assertIn("README.md", files)
            self.assertIn("README_MOVED.md", files)

    def test_staged_edit_survives_restored_working_copy(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            _init_repo(repo)

            # Stage a Rust edit, restore working copy to HEAD, and edit README.md.
            cli_src = repo / "crates/cli/src/lib.rs"
            orig = cli_src.read_text(encoding="utf-8")
            cli_src.write_text("pub fn cli() { let _ = 77; }\n", encoding="utf-8")
            _git(repo, "add", "crates/cli/src/lib.rs")
            cli_src.write_text(orig, encoding="utf-8")
            (repo / "README.md").write_text("# changed readme\n", encoding="utf-8")

            _, files, fallback = test_changed.collect_changed_files(repo)
            self.assertIsNone(fallback)
            self.assertIn("crates/cli/src/lib.rs", files)
            self.assertIn("README.md", files)

    def test_clean_tree_fallback_chain_and_detached_head(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bare = root / "remote.git"
            repo = root / "repo"
            bare.mkdir()
            repo.mkdir()
            _git(bare, "init", "-q", "--bare", "-b", "main")
            _init_repo(repo)
            _git(repo, "remote", "add", "origin", str(bare))
            _git(repo, "push", "-q", "-u", "origin", "main")
            _git(repo, "remote", "set-head", "origin", "main")

            _git(repo, "checkout", "-q", "-b", "feat/work")
            (repo / "crates/cli/src/lib.rs").write_text("pub fn cli() { let _ = 2; }\n", encoding="utf-8")
            _git(repo, "add", "crates/cli/src/lib.rs")
            _git(repo, "commit", "-q", "-m", "feat: cli")

            # Clean tree resolves refs/remotes/origin/HEAD -> origin/main.
            scope, files, fallback = test_changed.collect_changed_files(repo)
            self.assertIsNone(fallback)
            self.assertIn("refs/remotes/origin/HEAD", scope)
            self.assertEqual(files, ["crates/cli/src/lib.rs"])

            # Detached HEAD still resolves clean-tree merge-base..HEAD cleanly.
            _git(repo, "checkout", "-q", "--detach", "HEAD")
            scope2, files2, fallback2 = test_changed.collect_changed_files(repo)
            self.assertIsNone(fallback2)
            self.assertIn("clean-tree", scope2)
            self.assertEqual(files2, ["crates/cli/src/lib.rs"])

            # Explicit base ref works and unresolved base ref fails closed.
            _, files3, fallback3 = test_changed.collect_changed_files(repo, explicit_base="main")
            self.assertIsNone(fallback3)
            self.assertEqual(files3, ["crates/cli/src/lib.rs"])

            _, _, fallback4 = test_changed.collect_changed_files(repo, explicit_base="does-not-exist")
            self.assertIsNotNone(fallback4)
            assert fallback4 is not None
            self.assertIn("full workspace fallback", fallback4)

    def test_missing_base_ref_and_shallow_unrelated_history_fail_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            _git(repo, "init", "-q", "-b", "custom-only")
            (repo / "README.md").write_text("# hi\n", encoding="utf-8")
            _git(repo, "add", "README.md")
            _git(repo, "commit", "-q", "-m", "chore: init")

            # No origin/HEAD, origin/main, or main -> clean tree fails closed.
            _, _, fallback = test_changed.collect_changed_files(repo)
            self.assertIsNotNone(fallback)

            # Orphan branch named `main` has no merge-base with `custom-only` (simulates shallow/unrelated).
            _git(repo, "checkout", "-q", "--orphan", "main")
            (repo / "README.md").write_text("# orphan\n", encoding="utf-8")
            _git(repo, "add", "README.md")
            _git(repo, "commit", "-q", "-m", "chore: orphan")
            _git(repo, "checkout", "-q", "custom-only")

            _, _, fallback_mb = test_changed.collect_changed_files(repo)
            self.assertIsNotNone(fallback_mb)
            assert fallback_mb is not None
            self.assertIn("no merge-base", fallback_mb)


class CliAndPrepushSpec(unittest.TestCase):
    """Verify decoupled --list-packages/--json output and --prepush fast-skip behavior."""

    def test_list_packages_and_json_decoupling_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            _init_repo(repo)
            (repo / "crates/core/src/lib.rs").write_text("pub fn core() { let _ = 9; }\n", encoding="utf-8")
            graph = test_changed.parse_workspace_metadata(_fake_workspace_metadata(repo))

            with mock.patch.object(test_changed, "load_workspace_graph", return_value=graph):
                buf = io.StringIO()
                with redirect_stdout(buf):
                    rc = test_changed.main(["--list-packages"], repo_root=repo)
                self.assertEqual(rc, 0)
                self.assertEqual(
                    buf.getvalue().splitlines(),
                    ["example-app", "example-cli", "example-core", "example-web"],
                )

                buf_json = io.StringIO()
                with redirect_stdout(buf_json):
                    rc2 = test_changed.main(["--json"], repo_root=repo)
                self.assertEqual(rc2, 0)
                payload = json.loads(buf_json.getvalue())
                self.assertEqual(payload["mode"], "targeted")
                self.assertEqual(
                    payload["packages"],
                    ["example-app", "example-cli", "example-core", "example-web"],
                )
                self.assertEqual(
                    payload["effective_packages"],
                    ["example-app", "example-cli", "example-core", "example-web"],
                )
                self.assertTrue(payload["include_workspace_edges"])
                self.assertIsInstance(payload["command"], list)

                # Contract-only and member-manifest edits include root_package in --list-packages.
                (repo / "crates/core/src/lib.rs").write_text("pub fn core() {}\n", encoding="utf-8")
                (repo / "lefthook.yml").write_text("pre-commit:\n  jobs: []\n# edited\n", encoding="utf-8")
                buf_contract = io.StringIO()
                with redirect_stdout(buf_contract):
                    rc3 = test_changed.main(["--list-packages"], repo_root=repo)
                self.assertEqual(rc3, 0)
                self.assertEqual(buf_contract.getvalue().splitlines(), ["example-app"])

                (repo / "lefthook.yml").write_text("pre-commit:\n  jobs: []\n", encoding="utf-8")
                (repo / "crates/cli/Cargo.toml").write_text(
                    '[package]\nname = "example-cli"\n# edited\n', encoding="utf-8"
                )
                buf_manifest = io.StringIO()
                with redirect_stdout(buf_manifest):
                    rc4 = test_changed.main(["--list-packages"], repo_root=repo)
                self.assertEqual(rc4, 0)
                self.assertEqual(
                    buf_manifest.getvalue().splitlines(), ["example-app", "example-cli"]
                )

    def test_prepush_docs_skip_deletion_skip_and_code_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bare = root / "remote.git"
            repo = root / "repo"
            bare.mkdir()
            repo.mkdir()
            _git(bare, "init", "-q", "--bare", "-b", "main")
            _init_repo(repo)
            _git(repo, "remote", "add", "origin", str(bare))
            _git(repo, "push", "-q", "-u", "origin", "main")
            base_oid = _git(repo, "rev-parse", "HEAD")

            # 1a. Pure non-doctest docs commit -> fast-skip, zero subprocess call.
            _git(repo, "checkout", "-q", "-b", "docs-only")
            (repo / "CHANGELOG.md").write_text("# Changelog\n", encoding="utf-8")
            _git(repo, "add", "CHANGELOG.md")
            _git(repo, "commit", "-q", "-m", "docs: update changelog")
            docs_oid = _git(repo, "rev-parse", "HEAD")

            stdin_docs = f"refs/heads/docs-only {docs_oid} refs/heads/docs-only {'0' * 40}\n"
            with mock.patch("sys.stdin", io.StringIO(stdin_docs)), mock.patch.object(
                subprocess, "call"
            ) as mock_call:
                buf = io.StringIO()
                with redirect_stdout(buf):
                    rc = test_changed.main(["--prepush", "--remote", "origin", "--mode", "1"], repo_root=repo)
                self.assertEqual(rc, 0)
                mock_call.assert_not_called()
                self.assertIn("strictly docs-only", buf.getvalue())

            # 1b. README.md commit -> runs doctests (not skipped!), while --mode full runs `just test`.
            _git(repo, "checkout", "-q", "-b", "readme-doctest", "main")
            (repo / "README.md").write_text("# Updated readme\n", encoding="utf-8")
            _git(repo, "add", "README.md")
            _git(repo, "commit", "-q", "-m", "docs: update readme")
            readme_oid = _git(repo, "rev-parse", "HEAD")
            stdin_readme = f"refs/heads/readme-doctest {readme_oid} refs/heads/readme-doctest {'0' * 40}\n"

            with mock.patch("sys.stdin", io.StringIO(stdin_readme)), mock.patch.object(
                subprocess, "call", return_value=0
            ) as mock_call:
                rc = test_changed.main(["--prepush", "--remote", "origin", "--mode", "1"], repo_root=repo)
                self.assertEqual(rc, 0)
                mock_call.assert_called_once_with(
                    ["cargo", "test", "--doc", "--locked", "--workspace"],
                    cwd=repo.resolve(),
                )

            with mock.patch("sys.stdin", io.StringIO(stdin_readme)), mock.patch.object(
                subprocess, "call", return_value=0
            ) as mock_call:
                rc = test_changed.main(["--prepush", "--remote", "origin", "--mode", "full"], repo_root=repo)
                self.assertEqual(rc, 0)
                mock_call.assert_called_once_with(["just", "test"], cwd=repo.resolve())

            # 2. Branch deletion -> fast-skip, zero subprocess call.
            stdin_del = f"(delete) {'0' * 40} refs/heads/old {base_oid}\n"
            with mock.patch("sys.stdin", io.StringIO(stdin_del)), mock.patch.object(
                subprocess, "call"
            ) as mock_call:
                rc = test_changed.main(["--prepush", "--remote", "origin", "--mode", "1"], repo_root=repo)
                self.assertEqual(rc, 0)
                mock_call.assert_not_called()

            # 3. Code commit -> default mode invokes `just test-prepush`, full mode invokes `just test`.
            _git(repo, "checkout", "-q", "-b", "code-change", "main")
            (repo / "crates/cli/src/lib.rs").write_text("pub fn cli() { let _ = 42; }\n", encoding="utf-8")
            _git(repo, "add", "crates/cli/src/lib.rs")
            _git(repo, "commit", "-q", "-m", "feat: cli tweak")
            code_oid = _git(repo, "rev-parse", "HEAD")
            stdin_code = f"refs/heads/code-change {code_oid} refs/heads/code-change {'0' * 40}\n"

            for mode, expected_recipe in (("1", "test-prepush"), ("full", "test")):
                with mock.patch("sys.stdin", io.StringIO(stdin_code)), mock.patch.object(
                    subprocess, "call", return_value=0
                ) as mock_call:
                    buf = io.StringIO()
                    with redirect_stdout(buf):
                        rc = test_changed.main(
                            ["--prepush", "--remote", "origin", "--mode", mode], repo_root=repo
                        )
                    self.assertEqual(rc, 0)
                    mock_call.assert_called_once_with(["just", expected_recipe], cwd=repo.resolve())


if __name__ == "__main__":
    unittest.main()
