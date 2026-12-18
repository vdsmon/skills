"""Offline cross-checks for role delivery and the chat-only planning path."""

import os
import re
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / ".agents/skills"


class Crew(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.env = dict(os.environ, CREW_HOME=str(self.root / "crew"), CREW_PLANS=str(self.root),
                        ORCA_STRUCTURED_SESSION="", ORCA_CLI_COMMAND="", CREW_KEEP_CHIEF="1")

    def plans(self, *args):
        return subprocess.check_output(
            [ROOT / "bin/crew", "plans", *args, "--session", "claude", "test"],
            text=True, cwd=self.root, env=self.env,
        )

    def test_delivered_resume_reference(self):
        for command, role in (("chief", "chief-engineer"), ("lab", "lab-lead")):
            with self.subTest(command=command):
                self.plans(command)
                output = subprocess.check_output(
                    [ROOT / "hooks/keep-chief.sh"], text=True, cwd=self.root, env=self.env,
                    input='{"session_id":"test","source":"compact","hook_event_name":"SessionStart"}',
                )
                self.assertLess(len(output), 10000)
                header, body = output.split("\n\n", 1)
                path = SKILLS / role / "SKILL.md"
                self.assertIn(str(path), header)
                self.assertIn(path.read_text().split("---", 2)[2].strip(), body)
                section = re.search(r'Follow its "([^"]+)" section', header)[1]
                self.assertIn("## " + section, body.splitlines())

    def test_lean_plan_through_close_without_page(self):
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

### Work item 2 Ship (chief engineer)
- For: Deliver the reviewed edit.
- After: Work item 1.
- Done when: The edit is installed.
""")
        self.plans("hold", plan)
        self.plans("phase", plan, "awaiting approval")
        self.plans("phase", plan, "building")
        self.plans("progress", plan)
        out = plan.parent / "briefs"
        subprocess.check_output(["python3", SKILLS / "plan/scripts/cut_briefs.py", plan, out], env=self.env)
        self.assertIn("Keep both formats readable.", (out / "work-item-1.md").read_text())
        for item in ("1", "2"):
            self.plans("item", plan, item, "done")
        self.plans("close", plan, "done", "Installed.")
        self.assertIn("Phase: done.", plan.read_text())
        self.assertFalse((plan.parent / "page").exists())
        self.assertFalse((plan.parent / "page.html").exists())
