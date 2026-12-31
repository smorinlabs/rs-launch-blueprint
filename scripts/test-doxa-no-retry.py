#!/usr/bin/env python3
"""Regression tests for scripts/doxa_no_retry.py.

The launcher must run under the Doxa virtual environment. The interpreter is
taken from DOXA_PYTHON or the recorded default; the tests are skipped with an
explicit reason when it is absent so the offline suite stays green elsewhere.
"""

from __future__ import annotations

import json
import os
import pathlib
import subprocess
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
LAUNCHER = ROOT / "scripts" / "doxa_no_retry.py"
DOXA_PYTHON = pathlib.Path(
    os.environ.get("DOXA_PYTHON", "/Users/stevemorin/c/doxa-research/.venv/bin/python")
)
PATCHED_TARGETS = {
    "OpenAIProvider._submit_with_retry",
    "GeminiProvider._deep_research_submit_with_retry",
    "GeminiProvider._submit_with_retry",
    "PerplexityProvider._submit_with_retry",
}


def _verify(*flags: str) -> dict:
    result = subprocess.run(
        [str(DOXA_PYTHON), str(LAUNCHER), "--verify", "--json", *flags],
        capture_output=True,
        text=True,
        timeout=120,
        check=True,
    )
    return json.loads(result.stdout)


@unittest.skipUnless(DOXA_PYTHON.exists(), f"Doxa interpreter not found: {DOXA_PYTHON}")
class NoRetryLauncherTests(unittest.TestCase):
    def test_unpatched_settings_show_the_hidden_retries(self):
        report = _verify("--no-patch")
        self.assertFalse(report["patched"])
        self.assertEqual(report["openai_sdk_max_retries"], 2)
        self.assertEqual(set(report["tenacity_submit_attempts"]), PATCHED_TARGETS)
        self.assertTrue(all(n == 3 for n in report["tenacity_submit_attempts"].values()))

    def test_patched_settings_allow_exactly_one_create_attempt(self):
        report = _verify()
        self.assertTrue(report["patched"])
        self.assertEqual(report["openai_sdk_max_retries"], 0)
        self.assertEqual(set(report["tenacity_submit_attempts"]), PATCHED_TARGETS)
        self.assertTrue(all(n == 1 for n in report["tenacity_submit_attempts"].values()))
        self.assertEqual(report["google_genai_sdk_attempts"], 1)
        self.assertIn("openai", report["versions"])

    def test_unknown_verify_flag_is_a_usage_error(self):
        result = subprocess.run(
            [str(DOXA_PYTHON), str(LAUNCHER), "--verify", "--bogus"],
            capture_output=True,
            text=True,
            timeout=120,
        )
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stdout, "")

    def test_cli_passthrough_reaches_doxa_without_a_provider_call(self):
        result = subprocess.run(
            [str(DOXA_PYTHON), str(LAUNCHER), "--version"],
            capture_output=True,
            text=True,
            timeout=120,
            check=True,
        )
        self.assertIn("Doxa Research", result.stdout)

    def test_replacement_model_is_treated_as_deep_research_when_patched(self):
        # Doxa recognised gpt-5.6-sol natively from 3.3.0 (smorinlabs/doxa-research
        # PR 147, "migrate to gpt-5.6-sol after the deep-research shutdown"), so
        # the unpatched result is a fact about the installed Doxa, not the shim:
        # False below 3.3.0 (the shim was load-bearing), True from 3.3.0 on.
        unpatched = _verify("--no-patch")
        doxa_version = tuple(int(x) for x in unpatched["versions"]["doxa-research"].split(".")[:3])
        self.assertEqual(unpatched["background_model_gpt_5_6_sol"], doxa_version >= (3, 3, 0))
        report = _verify()
        self.assertTrue(report["background_model_gpt_5_6_sol"])
        self.assertEqual(report["deep_research_replacements"], ["gpt-5.6-sol"])
        self.assertTrue(report["responses_create_shim"])

    def test_responses_create_shim_rewrites_gpt5_requests_only(self):
        code = (
            "import asyncio, json, sys\n"
            "sys.path.insert(0, 'scripts')\n"
            "import doxa_no_retry\n"
            "captured = []\n"
            "async def fake_create(self, **kw):\n"
            "    captured.append(kw); return 'ok'\n"
            "shim = doxa_no_retry.shim_responses_create(fake_create)\n"
            "asyncio.run(shim(None, model='gpt-5.6-sol', temperature=0.7, tools=[{'type': 'web_search_preview'}, {'type': 'code_interpreter'}], background=True))\n"
            "asyncio.run(shim(None, model='o3', temperature=0.7, tools=[{'type': 'web_search_preview'}]))\n"
            "print(json.dumps(captured))\n"
        )
        result = subprocess.run(
            [str(DOXA_PYTHON), "-c", code],
            capture_output=True,
            text=True,
            timeout=120,
            check=True,
            cwd=ROOT,
        )
        first, second = json.loads(result.stdout)
        self.assertNotIn("temperature", first)
        self.assertEqual(first["tools"], [{"type": "web_search"}, {"type": "code_interpreter"}])
        self.assertTrue(first["background"])
        self.assertEqual(second["temperature"], 0.7)
        self.assertEqual(second["tools"], [{"type": "web_search_preview"}])

    def _run_code(self, code: str, check: bool = True) -> subprocess.CompletedProcess:
        return subprocess.run(
            [str(DOXA_PYTHON), "-B", "-c", "import sys\nsys.path.insert(0, 'scripts')\n" + code],
            capture_output=True,
            text=True,
            timeout=120,
            check=check,
            cwd=ROOT,
        )

    def test_launcher_refuses_a_retrying_submit_it_does_not_patch(self):
        result = self._run_code(
            "import doxa_no_retry as d\n"
            "d.PATCH_TARGETS = tuple(t for t in d.PATCH_TARGETS if t[1] != 'PerplexityProvider')\n"
            "d.main(['--version'])\n",
            check=False,
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("PerplexityProvider._submit_with_retry", result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        self.assertNotIn("Doxa Research", result.stdout)

    def test_perplexity_background_submit_posts_once_on_an_ambiguous_timeout(self):
        # Offline: the transport is a stub, so no request leaves this machine.
        result = self._run_code(
            "import asyncio, httpx2, doxa_no_retry\n"
            "doxa_no_retry.apply_patches()\n"
            "from doxa_research.providers.perplexity import PerplexityProvider\n"
            "posts = []\n"
            "def handler(request):\n"
            "    posts.append(request.url.path)\n"
            "    raise httpx2.ReadTimeout('stub', request=request)\n"
            "async def go():\n"
            "    p = PerplexityProvider('stub', {'kind': 'background', 'model': 'sonar-deep-research'})\n"
            "    p._async_http = httpx2.AsyncClient(\n"
            "        base_url='https://stub.invalid', transport=httpx2.MockTransport(handler))\n"
            "    try:\n"
            "        await p.submit('q', 'deep_research')\n"
            "    except Exception as exc:\n"
            "        print(type(exc).__name__, exc)\n"
            "asyncio.run(go())\n"
            "print(posts)\n"
        )
        self.assertIn("['/v1/agent']", result.stdout)
        self.assertIn("no retry was made", result.stdout)


if __name__ == "__main__":
    unittest.main()
