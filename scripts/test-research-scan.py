#!/usr/bin/env python3
"""Offline checks that the scan reads the empirical audit from the item's recorded seat."""

import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import research_scan as scan


class EmpiricalSeatTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.review = self.root / "research/runs/R09/run-1/review"
        self.review.mkdir(parents=True)
        (self.root / "docs/port").mkdir(parents=True)
        (self.root / "docs/port/PARAMETERS.md").write_text("")
        (self.review.parent / "manifest.json").write_text(
            json.dumps({"item": "R09", "state": "collected", "operations": {}})
        )
        (self.review / "DECISION.md").write_text("# R09 revision 2\n")
        patcher = mock.patch.object(scan, "ROOT", self.root)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_scan(self, seats, audits):
        (self.root / "research/EXECUTION.json").write_text(
            json.dumps({"schema_version": 1, "items": {}, "empirical_auditor_overrides": seats})
        )
        digest = scan.sha256(self.review / "DECISION.md")
        for name, verdict in audits.items():
            (self.review / name).write_text(f"decision-sha256: {digest}\nverdict: {verdict}\n")
        return scan.scan_run(self.review.parent)

    def test_claude_seat_reads_the_claude_audit(self):
        run = self.run_scan({"R09": "claude"}, {"audit-claude.md": "approve"})
        self.assertEqual(run["audits"]["empirical"]["verdict"], "approve")
        self.assertTrue(run["audits"]["empirical"]["binds_current_decision"])
        self.assertEqual(scan.next_action("open", run), "judgment audit")

    def test_claude_seat_ignores_a_leftover_codex_audit(self):
        run = self.run_scan({"R09": "claude"}, {"audit-claude.md": "approve", "audit-codex.md": "reject"})
        self.assertEqual(run["audits"]["empirical"]["verdict"], "approve")

    def test_item_without_an_override_still_reads_only_the_codex_audit(self):
        run = self.run_scan({}, {"audit-claude.md": "approve"})
        self.assertNotIn("empirical", run["audits"])
        run = self.run_scan({}, {"audit-codex.md": "approve"})
        self.assertEqual(run["audits"]["empirical"]["verdict"], "approve")


if __name__ == "__main__":
    unittest.main(verbosity=2)
