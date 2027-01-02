"""Unit tests for scripts/remove_web_crate.py (TP-05)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "remove_web_crate.py"


def _write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _make_fixture(root: Path) -> None:
    _write(
        root / "press/press-source.toml",
        '[identity]\nrepo_name = "demo-app"\npackage_name = "demo_app"\n',
    )
    _write(
        root / "crates/web/Cargo.toml",
        '[package]\nname = "demo-app-web"\nversion = "0.1.0"\n',
    )
    _write(root / "crates/web/src/lib.rs", "pub fn web() {}\n")
    _write(root / "Dockerfile", "FROM scratch\n")
    _write(root / ".dockerignore", "target/\n")
    _write(root / "openapi/openapi.json", "{}\n")
    _write(root / "openapi-to-rust.toml", "schema = 'openapi/openapi.json'\n")
    _write(root / "EXAMPLEWEB.md", "# Web\n")
    _write(root / ".github/workflows/publish-container.yml", "name: Publish\n")
    _write(root / "scripts/publish_container.py", "print('publish')\n")
    _write(root / "scripts/sync_generated.py", "print('sync')\n")
    _write(root / "docs/reference/web-api-reference.md", "# Web API\n")
    _write(
        root / "Cargo.toml",
        '[workspace]\nmembers = [\n    "crates/core",\n    "crates/cli",\n    "crates/web",\n]\n',
    )
    # press:template-only start
    _write(
        root / "press/press-rules.toml",
        '[[edit]]\nfile = "crates/cli/Cargo.toml"\nexpect = \'version = "0.1.0"\'\n\n'
        '[[edit]]\nfile = "crates/web/Cargo.toml"\nexpect = \'version = "0.1.0"\'\n\n'
        '[[regenerate]]\nfile = "Cargo.lock"\n',
    )
    # press:template-only end
    _write(
        root / ".github/dependabot.yml",
        "version: 2\n\n"
        "# Grouped updates.\n"
        "multi-ecosystem-groups:\n"
        "  rust-and-images:\n"
        "    schedule:\n"
        '      interval: "weekly"\n'
        '      day: "monday"\n\n'
        "updates:\n"
        '  - package-ecosystem: "cargo"\n'
        '    directory: "/"\n'
        "    cooldown:\n"
        "      default-days: 5\n"
        "    open-pull-requests-limit: 5\n"
        '    versioning-strategy: "increase-if-necessary"\n'
        "    groups:\n"
        "      cargo:\n"
        "        applies-to: version-updates\n"
        '        patterns: ["*"]\n\n'
        '  - package-ecosystem: "github-actions"\n'
        '    directory: "/"\n'
        "    cooldown:\n"
        "      default-days: 5\n\n"
        "  # Base images in the Dockerfile. Remove this entry if you delete the Dockerfile.\n"
        '  - package-ecosystem: "docker"\n'
        '    directory: "/"\n'
        '    multi-ecosystem-group: "rust-and-images"\n'
        '    patterns: ["*"]\n'
        "    cooldown:\n"
        "      default-days: 5\n\n"
        "  # The Rust version in rust-toolchain.toml.\n"
        '  - package-ecosystem: "rust-toolchain"\n'
        '    directory: "/"\n'
        '    multi-ecosystem-group: "rust-and-images"\n'
        '    patterns: ["*"]\n'
        "    cooldown:\n"
        "      default-days: 5\n",
    )
    _write(
        root / "docs/SUMMARY.md",
        "# Summary\n  - [CLI Reference](reference/cli-reference.md)\n"
        "  - [Web API Reference](reference/web-api-reference.md)\n",
    )
    _write(
        root / "EXAMPLECLI.md",
        "| `crates/cli/` | `demo-app-cli` | CLI |\n"
        "| `crates/web/` | `demo-app-web` | See [EXAMPLEWEB.md](EXAMPLEWEB.md). |\n",
    )
    _write(
        root / "README.md",
        "## CLI\n\nCLI text.\n\n"
        "## Optional Web Service (`demo-serve`)\n\n"
        "See [EXAMPLEWEB.md](EXAMPLEWEB.md).\n\n"
        "## Acceleration\n\n"
        "Live reload for `crates/web` and clippy edit loops.\n",
    )
    # press:template-only start
    _write(
        root / "press/stubs/readme.md",
        "- `crates/cli/` — command-line binary\n"
        "- `crates/web/` — optional internal Axum HTTP service\n",
    )
    # press:template-only end
    _write(
        root / ".github/workflows/publish.yml",
        '              "crates/cli/Cargo.toml",\n'
        '              "crates/web/Cargo.toml",\n',
    )
    _write(
        root / "scripts/check-packed-artifacts.sh",
        "set -euo pipefail\n"
        "non_publishable_workspace_packages=(\n  demo-app-web\n)\n"
        'for private_pkg in "${non_publishable_workspace_packages[@]}"; do\n'
        '  echo "$private_pkg"\n'
        "done\n",
    )


class RemoveWebCrateTest(unittest.TestCase):
    def test_dry_run_remove_and_idempotency(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _make_fixture(root)

            dry = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root), "--dry-run"],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertIn("would remove dir crates/web/", dry.stdout)
            self.assertIn("would update Cargo.toml", dry.stdout)
            self.assertTrue((root / "crates/web").is_dir())
            self.assertIn('"crates/web"', (root / "Cargo.toml").read_text())

            run = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertIn("remove dir crates/web/", run.stdout)
            self.assertFalse((root / "crates/web").exists())
            self.assertFalse((root / "Dockerfile").exists())
            self.assertFalse((root / "openapi").exists())
            self.assertFalse((root / "EXAMPLEWEB.md").exists())
            self.assertFalse(
                (root / ".github/workflows/publish-container.yml").exists()
            )
            self.assertFalse((root / "scripts/publish_container.py").exists())
            self.assertFalse((root / "scripts/sync_generated.py").exists())
            self.assertFalse(
                (root / "docs/reference/web-api-reference.md").exists()
            )

            cargo_toml = (root / "Cargo.toml").read_text(encoding="utf-8")
            self.assertNotIn("crates/web", cargo_toml)
            self.assertIn('"crates/cli"', cargo_toml)

            # press:template-only start
            rules = (root / "press/press-rules.toml").read_text(encoding="utf-8")
            self.assertNotIn("crates/web/Cargo.toml", rules)
            self.assertIn("crates/cli/Cargo.toml", rules)
            self.assertIn("[[regenerate]]", rules)

            # press:template-only end
            dependabot = (root / ".github/dependabot.yml").read_text(
                encoding="utf-8"
            )
            eco_count = sum(
                1
                for line in dependabot.splitlines()
                if line.lstrip().startswith("- package-ecosystem:")
            )
            self.assertEqual(eco_count, 3)
            self.assertNotIn('"docker"', dependabot)
            self.assertNotIn("multi-ecosystem-group", dependabot)
            self.assertIn('interval: "weekly"', dependabot)
            self.assertIn('package-ecosystem: "rust-toolchain"', dependabot)
            rt_section = dependabot.split('package-ecosystem: "rust-toolchain"')[1]
            self.assertIn('prefix: "chore"', rt_section)
            self.assertIn('include: "scope"', rt_section)
            self.assertIn("rust-toolchain:", rt_section)
            self.assertIn("applies-to: version-updates", rt_section)
            self.assertNotIn('\n    patterns: ["*"]', rt_section)

            summary = (root / "docs/SUMMARY.md").read_text(encoding="utf-8")
            self.assertNotIn("web-api-reference.md", summary)
            self.assertIn("cli-reference.md", summary)

            example_cli = (root / "EXAMPLECLI.md").read_text(encoding="utf-8")
            self.assertNotIn("EXAMPLEWEB.md", example_cli)
            self.assertNotIn("crates/web/", example_cli)
            self.assertIn("crates/cli/", example_cli)

            readme = (root / "README.md").read_text(encoding="utf-8")
            self.assertNotIn("EXAMPLEWEB.md", readme)
            self.assertNotIn("Optional Web Service", readme)
            self.assertNotIn("crates/web", readme)
            self.assertIn("## Acceleration", readme)
            self.assertIn("Live reload for clippy edit loops.", readme)

            # press:template-only start
            stub_readme = (root / "press/stubs/readme.md").read_text(encoding="utf-8")
            self.assertNotIn("crates/web/", stub_readme)
            self.assertIn("crates/cli/", stub_readme)

            # press:template-only end
            publish_yml = (root / ".github/workflows/publish.yml").read_text(
                encoding="utf-8"
            )
            self.assertNotIn("crates/web/Cargo.toml", publish_yml)
            self.assertIn("crates/cli/Cargo.toml", publish_yml)

            guard = (root / "scripts/check-packed-artifacts.sh").read_text(
                encoding="utf-8"
            )
            self.assertNotIn("demo-app-web", guard)
            self.assertIn(
                'if [ "${#non_publishable_workspace_packages[@]}" -gt 0 ]; then',
                guard,
            )
            subprocess.run(
                ["bash", "-u", str(root / "scripts/check-packed-artifacts.sh")],
                check=True,
                capture_output=True,
                text=True,
            )

            second = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertIn("already removed", second.stdout)

    def test_inline_and_nocomma_cargo_members_and_sibling_dependabot_group(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _make_fixture(root)
            _write(
                root / "Cargo.toml",
                '[workspace]\nmembers = ["crates/core", "crates/web", "crates/cli"]\n'
                'default-members = [\n    "crates/core",\n    "crates/web"\n]\n',
            )
            _write(
                root / ".github/dependabot.yml",
                "version: 2\n\n"
                "multi-ecosystem-groups:\n"
                "  rust-and-images:\n"
                "    schedule:\n"
                '      interval: "weekly"\n'
                '      day: "monday"\n'
                "  frontend:\n"
                "    schedule:\n"
                '      interval: "weekly"\n'
                '      day: "tuesday"\n\n'
                "updates:\n"
                '  - package-ecosystem: "npm"\n'
                '    directory: "/"\n'
                '    multi-ecosystem-group: "frontend"\n\n'
                '  - package-ecosystem: "docker"\n'
                '    directory: "/"\n'
                '    multi-ecosystem-group: "rust-and-images"\n\n'
                '  - package-ecosystem: "rust-toolchain"\n'
                '    directory: "/"\n'
                '    multi-ecosystem-group: "rust-and-images"\n'
                '    patterns: ["*"]\n',
            )

            subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                check=True,
                capture_output=True,
                text=True,
            )
            cargo = (root / "Cargo.toml").read_text(encoding="utf-8")
            self.assertNotIn("crates/web", cargo)
            self.assertIn('members = ["crates/core", "crates/cli"]', cargo)
            self.assertIn('"crates/core"', cargo)

            dependabot = (root / ".github/dependabot.yml").read_text(encoding="utf-8")
            self.assertNotIn("rust-and-images", dependabot)
            self.assertIn("multi-ecosystem-groups:", dependabot)
            self.assertIn("  frontend:", dependabot)
            self.assertIn('multi-ecosystem-group: "frontend"', dependabot)

    def test_custom_web_package_name_kept_if_edit_fails_before_delete(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _make_fixture(root)
            _write(
                root / "crates/web/Cargo.toml",
                '[package]\nname = "demo-http"\nversion = "0.1.0"\n',
            )
            _write(
                root / "scripts/check-packed-artifacts.sh",
                "non_publishable_workspace_packages=(\n  demo-http\n)\n",
            )
            # Invalid TOML in Cargo.toml makes coupled-edit validation fail before deletion.
            _write(root / "Cargo.toml", "[workspace\nmembers = [\"crates/web\"]\n")

            proc = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertTrue((root / "crates/web/Cargo.toml").is_file())

    # press:template-only start
    def test_press_rules_web_edit_preserves_adjacent_table(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _make_fixture(root)
            _write(
                root / "press/press-rules.toml",
                '[[edit]]\nfile = "crates/cli/Cargo.toml"\nexpect = \'version = "0.1.0"\'\n'
                '[[edit]]\nfile = "crates/web/Cargo.toml"\nexpect = \'version = "0.1.0"\'\n'
                '[[regenerate]]\nfile = "Cargo.lock"\n',
            )
            subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                check=True,
                capture_output=True,
                text=True,
            )
            rules = (root / "press/press-rules.toml").read_text(encoding="utf-8")
            self.assertNotIn("crates/web/Cargo.toml", rules)
            self.assertIn("crates/cli/Cargo.toml", rules)
            self.assertIn('[[regenerate]]\nfile = "Cargo.lock"\n', rules)


    # press:template-only end
if __name__ == "__main__":
    unittest.main()
