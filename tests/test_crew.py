"""Offline cross-checks for role selection and its delivery after a compaction."""

import json
import os
import re
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CREW = ROOT / ".agents/skills/crew"


class Crew(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.home = self.root / "crew"
        # The session's own identity must not leak into a selection that names another harness.
        self.env = {name: value for name, value in os.environ.items()
                    if name not in {"CLAUDE_CODE_SESSION_ID", "CODEX_THREAD_ID", "ANTIGRAVITY_CONVERSATION_ID",
                                    "CREW_KEEP_ARCHITECT"}}
        self.env["CREW_HOME"] = str(self.home)

    def run_text(self, *command, **options):
        return subprocess.check_output(command, text=True, cwd=self.root, env=self.env, **options)

    def role_set(self, *args):
        return self.run_text(ROOT / "bin/crew", "role", "set", *args).splitlines()

    def keep(self, session):
        return self.run_text(ROOT / "hooks/keep-architect.sh", input=json.dumps(
            {"session_id": session, "source": "compact", "hook_event_name": "SessionStart", "cwd": str(self.root)}))

    def test_role_set_marks_a_hooked_session_and_names_its_guide(self):
        for harness, guide in (("claude", "claude-code"), ("codex", "codex"), ("antigravity", "antigravity")):
            with self.subTest(harness=harness):
                self.assertEqual(self.role_set("--session", harness, f"test-{harness}"), [
                    f"Role set: architect ({harness} test-{harness})",
                    f"Role file: {CREW}/architect.md",
                    f"Host guide: {CREW}/hosts/{guide}.md",
                ])
                self.assertTrue((CREW / f"hosts/{guide}.md").is_file())
                self.assertEqual((self.home / f"roles/{harness}-test-{harness}").read_text().splitlines()[0], "architect")

    def test_generic_agent_takes_the_role_without_a_marker(self):
        """OpenCode and other hosts without role hooks."""
        self.assertEqual(self.role_set("--agent", "generic"), [
            "Role set: architect (generic)",
            f"Role file: {CREW}/architect.md",
            "Host guide: none (no host hooks installed; keep state in artifacts on disk)",
        ])
        self.assertEqual(list(self.home.glob("roles/*")), [])

    def test_delivered_role_is_whole_and_resumable(self):
        path = CREW / "architect.md"
        for harness in ("claude", "codex"):
            with self.subTest(harness=harness):
                self.role_set("--session", harness, f"test-{harness}")
                output = self.keep(f"test-{harness}")
                if harness == "codex":
                    context = json.loads(output)["hookSpecificOutput"]
                    self.assertEqual(context["hookEventName"], "SessionStart")
                    output = context["additionalContext"]
                self.assertLess(len(output), 10000)
                header, body = output.split("\n\n", 1)
                self.assertIn(str(path), header)
                self.assertIn(path.read_text().strip(), body)
                section = re.search(r'Follow its "([^"]+)" section', header)[1]
                self.assertIn("## " + section, body.splitlines())
