"""Resolve models from fake Orca catalogs. No provider is asked."""

import io
import json
import os
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))
import models


def entry(agent, *ids, efforts=("low", "high")):
    return {"agent": agent, "models": [{"id": name, "efforts": [{"value": e} for e in efforts]} for name in ids]}


CATALOG = [
    entry("claude", "opus", "claude-opus-5", "claude-opus-5-9", "claude-opus-5-10", "claude-haiku-4-5-20251001",
          "claude-haiku-5-5"),
    entry("codex", "gpt-6.2-astra", "gpt-6.10-astra", "gpt-6-astra", "gpt-6.2-sol"),
    entry("antigravity", "gemini-neon", "gemini-4-neon", "gemini-helium", "gemini-pro-orchestrator-neon",
          "claude-opus-9-9"),
]


class Models(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.orca = self.root / "orca"
        env = patch.dict(os.environ, ORCA_CLI_COMMAND=str(self.orca), CODEX_HOME=str(self.root))
        env.start()
        self.addCleanup(env.stop)
        self.answer({"ok": True, "result": CATALOG})

    def answer(self, response, code=0):
        (self.root / "response").write_text(json.dumps(response))
        self.orca.write_text(f'#!/bin/sh\n[ "$*" = "agent models --environment local --json" ] || exit 9\ncat "{self.root}/response"\nexit {code}\n')
        self.orca.chmod(0o700)

    def run_cli(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = models.main(list(args))
        return code, out.getvalue().strip(), err.getvalue()

    def newest(self, *names, catalog=CATALOG):
        return (models.resolve(*names, catalog=catalog) or {}).get("id")

    def test_versions_compare_as_numbers(self):
        self.assertEqual(self.newest("opus"), "claude-opus-5-10")
        self.assertEqual(self.newest("astra"), "gpt-6.10-astra")
        self.assertEqual(self.newest("neon"), "gemini-4-neon")
        self.assertEqual(self.newest("helium"), "gemini-helium")

    def test_dated_snapshot_never_beats_its_version(self):
        self.assertEqual(self.newest("haiku"), "claude-haiku-5-5")
        both = [entry("claude", "claude-haiku-5-5", "claude-haiku-5-5-20270101")]
        self.assertEqual(self.newest("haiku", catalog=both), "claude-haiku-5-5")
        self.assertEqual(self.newest("haiku", catalog=[entry("claude", "claude-haiku-4-5-20251001")]),
                         "claude-haiku-4-5-20251001")

    def test_family_and_agent_names(self):
        for name, agent in (("claude", "claude"), ("gpt", "codex"), ("codex", "codex"),
                            ("gemini", "antigravity"), ("antigravity", "antigravity")):
            self.assertEqual(models.normalize_agent(name), agent)
        with self.assertRaises(ValueError):
            models.normalize_agent("mistral")
        self.assertEqual(models.resolve("codex", "sol", CATALOG), {
            "family": "gpt", "agent": "codex", "alias": "sol", "id": "gpt-6.2-sol", "efforts": ["low", "high"]})
        self.assertIsNone(models.resolve("claude", "astra", CATALOG))
        self.assertIsNone(models.resolve("luna", catalog=CATALOG))

    def test_model_agent_reads_the_maker_not_the_host(self):
        for name, agent in (("claude-opus-9-9", "claude"), ("fable", "claude"), ("gpt-6.2-astra", "codex"), ("sol", "codex"),
                            ("gemini-pro-orchestrator", "antigravity"), ("neon", "antigravity"), ("custom", None), ("", None)):
            self.assertEqual(models.model_agent(name), agent, name)

    def test_effort_is_clamped_to_what_the_model_lists(self):
        for efforts, preferred, wanted in (
            (["low", "high", "max"], "high", "high"), (["high", "low", "medium"], "xhigh", "high"),
            (["low", "medium", "high", "xhigh", "ultra"], "max", "xhigh"), (["max", "xhigh"], "high", "xhigh"),
            (["unheard-of", "low"], "high", "low"), ([], "high", ""),
        ):
            self.assertEqual(models.choose_effort(efforts, preferred), wanted, (efforts, preferred))

    def test_choose_a_model_and_effort_to_launch(self):
        self.assertEqual(models.choose("claude", "opus", "xhigh"), ("claude-opus-5-10", "high"))
        self.assertEqual(models.choose("claude", "opus", "xhigh", effort="max"), ("claude-opus-5-10", "max"))
        self.assertEqual(models.choose("antigravity", "neon", "max", "claude-opus-9-9"), ("claude-opus-9-9", "high"))
        # Antigravity lists this ID, Claude does not: another agent's list says nothing about it.
        self.assertEqual(models.choose("claude", "opus", "xhigh", "claude-opus-9-9"), ("claude-opus-9-9", "xhigh"))
        self.assertEqual(models.choose("gpt", "luna", "high", effort="low"), ("", ""))
        self.answer({"ok": True, "result": [entry("codex", "gpt-7-astra", efforts=())]})
        self.assertEqual(models.choose("gpt", "astra", "max"), ("gpt-7-astra", ""))

    def test_one_tier(self):
        self.assertEqual(self.run_cli("opus")[:2], (0, "claude claude-opus-5-10 efforts: low, high"))
        self.assertEqual(self.run_cli("gemini", "neon", "--id")[:2], (0, "gemini-4-neon"))
        self.assertEqual(json.loads(self.run_cli("gpt", "astra", "--json")[1])["id"], "gpt-6.10-astra")

    def test_groups(self):
        found = json.loads(self.run_cli("--json")[1])
        self.assertEqual({family: list(tiers) for family, tiers in found.items()},
                         {"claude": ["opus", "haiku"], "gpt": ["astra", "sol"], "gemini": ["neon", "helium"]})
        code, text, _ = self.run_cli("codex")
        self.assertEqual((code, text.splitlines()), (0, [
            "gpt", "  astra: codex gpt-6.10-astra efforts: low, high", "  sol: codex gpt-6.2-sol efforts: low, high"]))

    def test_exit_codes(self):
        for args in (["mistral"], ["claude", "astra"], ["luna", "--id"]):
            self.assertEqual(self.run_cli(*args)[:2], (1, ""), args)
        for args in (["--id"], ["claude", "--id"], ["opus", "--id", "--json"], ["opus", "--new"], ["gpt", "astra", "x"]):
            self.assertEqual(self.run_cli(*args)[:2], (2, ""), args)

    def test_codex_cache_only_without_orca(self):
        (self.root / "models_cache.json").write_text(json.dumps({"models": [
            {"slug": "gpt-8-astra", "visibility": "list", "supported_reasoning_levels": [{"effort": "max"}]},
            {"slug": "gpt-9-astra", "visibility": "hide"},
        ]}))
        self.assertEqual(self.run_cli("astra", "--id")[1], "gpt-6.10-astra")
        # Orca answered, so a family it does not list stays unresolved.
        self.answer({"ok": True, "result": CATALOG[:1]})
        self.assertEqual(self.run_cli("astra")[0], 1)
        for break_orca in (lambda: self.answer({"ok": False, "error": {"code": "selector_not_found"}}, 1), self.orca.unlink):
            break_orca()
            clean = {k: v for k, v in os.environ.items() if k not in models.STALE_WORKSPACE_VARS}
            with patch.dict(os.environ, clean, clear=True):
                code, text, err = self.run_cli("astra")
                self.assertEqual((code, text), (0, "codex gpt-8-astra efforts: max"))
                self.assertIn("Orca listed no models", err)
                self.assertEqual(self.run_cli("opus")[0], 1)

    def test_stale_workspace_env_retries_local_host_catalog(self):
        (self.root / "catalog.json").write_text(json.dumps({"ok": True, "result": CATALOG}))
        self.orca.write_text(
            '#!/bin/sh\n'
            'if [ -n "${ORCA_WORKTREE_ID:-}" ]; then\n'
            '  echo \'{"ok":false,"error":{"code":"selector_not_found"}}\'\n'
            '  exit 1\n'
            'fi\n'
            f'cat "{self.root}/catalog.json"\n'
        )
        self.orca.chmod(0o700)
        with patch.dict(os.environ, ORCA_WORKTREE_ID="deleted-worktree"):
            code, text, err = self.run_cli("opus", "--id")
        self.assertEqual((code, text, err), (0, "claude-opus-5-10", ""))


if __name__ == "__main__":
    unittest.main()
