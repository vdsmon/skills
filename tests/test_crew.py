"""Offline cross-checks for role selection, its delivery after a compaction and the brief cutter."""

import json
import os
import re
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
ARCHITECT = ROOT / ".agents/skills/architect"


class Crew(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.home = self.root / "crew"
        # The session's own identity must not leak into a selection that names another harness.
        self.env = {name: value for name, value in os.environ.items()
                    if name not in {"CLAUDE_CODE_SESSION_ID", "CODEX_THREAD_ID", "ANTIGRAVITY_CONVERSATION_ID",
                                    "CREW_KEEP_ARCHITECT", "CREW_KEEP_CHIEF"}}
        self.env.update(CREW_HOME=str(self.home), ORCA_STRUCTURED_SESSION="", ORCA_CLI_COMMAND="")

    def run_text(self, *command, **options):
        return subprocess.check_output(command, text=True, cwd=self.root, env=self.env, **options)

    def role_set(self, *args):
        return self.run_text(ROOT / "bin/crew", "role", "set", *args).splitlines()

    def keep(self, session, event="SessionStart"):
        return self.run_text(ROOT / "hooks/keep-architect.sh", input=json.dumps(
            {"session_id": session, "source": "compact", "hook_event_name": event, "cwd": str(self.root)}))

    def test_role_set_marks_a_hooked_session_and_names_its_guide(self):
        for harness in ("claude", "codex", "antigravity"):
            with self.subTest(harness=harness):
                self.assertEqual(self.role_set("--session", harness, f"test-{harness}"), [
                    f"Role set: architect ({harness} test-{harness})",
                    f"Host guide: {ARCHITECT}/hosts/{harness}.md",
                ])
                self.assertTrue((ARCHITECT / f"hosts/{harness}.md").is_file())
                self.assertEqual((self.home / f"roles/{harness}-test-{harness}").read_text().splitlines()[0], "architect")

    def test_generic_agent_takes_the_role_without_a_marker(self):
        """OpenCode and other hosts without crew hooks."""
        self.assertEqual(self.role_set("--agent", "generic"), [
            "Role set: architect (generic)",
            "Host guide: none (no host hooks installed; keep state in artifacts on disk)",
        ])
        self.assertEqual(list(self.home.glob("roles/*")), [])

    def test_delivered_role_is_whole_and_resumable(self):
        path = ARCHITECT / "SKILL.md"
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
                self.assertIn(path.read_text().split("---", 2)[2].strip(), body)
                section = re.search(r'Follow its "([^"]+)" section', header)[1]
                self.assertIn("## " + section, body.splitlines())

    def test_codex_delivers_once_on_the_prompt_after_a_compaction(self):
        self.role_set("--session", "codex", "test")
        self.assertEqual(self.keep("test", "UserPromptSubmit"), "")
        self.assertEqual(self.keep("test", "PostCompact"), "")
        context = json.loads(self.keep("test", "UserPromptSubmit"))["hookSpecificOutput"]
        self.assertEqual(context["hookEventName"], "UserPromptSubmit")
        self.assertIn("## After a compaction", context["additionalContext"].splitlines())
        self.assertEqual(self.keep("test", "UserPromptSubmit"), "")

    def test_briefs_cut_from_a_plan(self):
        plan = self.root / "lean/plan.md"
        plan.parent.mkdir()
        plan.write_text("""# lean

## Principle
Show the detected units.

## Decisions
- Keep the units visible. Why: the two formats look alike.

## Every brief
Keep both formats readable.

## The ladder
None, because this change only edits explanatory text.

## Work
### Work item 1 Text (builder)
- For: Explain the units.
- After: nothing.
- Done when: Both examples show units.

### Work item 2 Ship (architect)
- For: Deliver the reviewed edit.
- After: Work item 1.
- Done when: The edit is installed.
""")
        out = plan.parent / "briefs"
        self.run_text("python3", ARCHITECT / "build/scripts/cut_briefs.py", plan, out)
        self.assertEqual([path.name for path in out.iterdir()], ["work-item-1.md"])
        brief = (out / "work-item-1.md").read_text()
        for text in ("Explain the units.", "Show the detected units.", "Both examples show units.",
                     "Keep both formats readable."):
            self.assertIn(text, brief)
        self.assertNotIn("Deliver the reviewed edit.", brief)
