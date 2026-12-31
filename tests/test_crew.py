"""Offline cross-checks for the crew's roles: what crew role records and refuses, and what a session gets back."""

import os
import re
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CREW = ROOT / ".agents/skills/crew"
AGAIN = "`orca orchestration brief --dispatch ctx_1` prints your assignment"


class Crew(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(TemporaryDirectory())).resolve()
        self.home = self.root / "crew"
        self.mission = self.root / "mission.md"
        self.mission.write_text("Mission text.\n")
        orca = self.root / "orca"
        orca.write_text("""#!/bin/sh
[ "$*" = "orchestration worker-show --dispatch $4 --full --json" ] && [ "$4" != ctx_gone ] || { echo "$4 not found"; exit 1; }
echo '{"result": {"dispatch": {"depth": '${4#ctx_}', "processIncarnation": "structured:mine"}}}'
""")
        orca.chmod(0o755)
        # The session's own identity must not leak into a selection that names another harness.
        self.env = {name: value for name, value in os.environ.items()
                    if name not in {"CLAUDE_CODE_SESSION_ID", "CODEX_THREAD_ID", "ANTIGRAVITY_CONVERSATION_ID",
                                    "ORCA_AGENT_SESSION_ID"}}
        self.env |= {"CREW_HOME": str(self.home), "ORCA_CLI_COMMAND": str(orca)}

    def role(self, *args, session="claude", **env):
        return subprocess.run([ROOT / "bin/crew", "role", *args, "--session", session, "s1"], text=True, cwd=self.root,
                              env=self.env | env, capture_output=True)

    def lines(self, *args, **options):
        done = self.role(*args, **options)
        self.assertEqual((done.returncode, done.stderr), (0, ""))
        return done.stdout.splitlines()

    def restore(self, code=0):
        """What the hooks run, with the interpreter and the isolation they use."""
        done = subprocess.run(["python3", "-IB", ROOT / "bin/roles.py", "restore", "s1", self.root], text=True, env=self.env,
                              capture_output=True)
        self.assertEqual((done.returncode, done.stderr), (code, ""))
        return done.stdout

    def recovered(self):
        """The one line and the text the hooks get."""
        _, line, text = self.restore().split("\n", 2)
        return line, text

    def test_architect_record(self):
        file, mission = f"Role file: {CREW}/architect.md", f"Mission: {self.mission}"
        for harness, guide in (("claude", "claude-code"), ("codex", "codex"), ("antigravity", "antigravity")):
            with self.subTest(harness=harness):
                self.assertEqual(self.lines("set", "architect", "--mission", "mission.md", session=harness), [
                    f"Role set: architect ({harness} s1)", file, mission, f"Host guide: {CREW}/hosts/{guide}.md"])
                self.assertTrue((CREW / f"hosts/{guide}.md").is_file())
        active = ["Role active: architect (claude s1)", file]
        self.assertEqual(self.lines("status"), [*active, mission])
        self.mission.unlink()
        self.assertEqual(self.lines("status")[-1], f"{mission} (missing)")
        self.lines("clear")
        self.assertEqual(self.lines("status"), ["Role not set (claude s1)"])

    def test_marker_without_a_mission(self):
        """It would bring back a role that no mission ends."""
        mission = self.mission.rename(self.root / "a real path keeps its last space ")
        self.lines("set", "architect", "--mission", mission)
        self.assertIn(f"Your mission, {mission}:\n\nMission text.\n", self.recovered()[1])
        for left in ("architect\n", "architect\nmission \n", "architect\nmission   \n"):
            with self.subTest(left):
                (self.home / "roles/claude-s1").write_text(left)
                self.assertEqual(self.lines("status"), ["Role not set (claude s1)"])
                self.assertEqual(self.restore(code=1), "")

    def test_driver_record_and_refusals(self):
        driver = ("set", "driver", "--mission", "mission.md", "--dispatch")
        for args, session, reason in (
            ((*driver, "ctx_2"), "mine", "only an Architect opens a Driver"),
            ((*driver, "ctx_1"), "other", "belongs to Orca session mine"),
            ((*driver, "ctx_gone"), "mine", "ctx_gone not found"),
            (driver[:-1], "mine", "needs --dispatch"),
            (("set", "architect"), "mine", "required: --mission"),
            (("set", "architect", "--mission", "nowhere.md"), "mine", f"no mission file at {self.root}/nowhere.md"),
        ):
            with self.subTest(reason):
                done = self.role(*args, ORCA_AGENT_SESSION_ID=session)
                self.assertEqual((done.returncode, done.stdout), (2, ""))
                self.assertIn(reason, done.stderr)
                self.assertFalse(self.home.exists())
        self.assertEqual(self.lines(*driver, "ctx_1", ORCA_AGENT_SESSION_ID="mine")[1:4], [
            f"Role file: {CREW}/driver.md", f"Mission: {self.mission}", "Dispatch: ctx_1"])
        self.assertEqual(self.lines("status")[2:], [f"Mission: {self.mission}", "Dispatch: ctx_1"])

    def test_generic_agent_takes_the_role_without_a_marker(self):
        """OpenCode and other hosts without role hooks."""
        out = subprocess.check_output([ROOT / "bin/crew", "role", "set", "architect", "--mission", self.mission, "--agent", "generic"],
                                      text=True, env=self.env)
        self.assertEqual(out.splitlines(), [
            "Role set: architect (generic)",
            f"Role file: {CREW}/architect.md",
            f"Mission: {self.mission}",
            "Host guide: none (no host hooks installed; keep state in artifacts on disk)",
        ])
        self.assertFalse(self.home.exists())

    def test_recovered_role_is_whole_and_resumable(self):
        for role, extra in (("architect", ()), ("driver", ("--dispatch", "ctx_1"))):
            with self.subTest(role):
                self.lines("set", role, "--mission", self.mission, *extra)
                line, text = self.recovered()
                body = (CREW / f"{role}.md").read_text().strip()
                self.assertEqual(text, f"<crew-role>\n{line}\n\n{body}\n\nYour mission, {self.mission}:\n\nMission text.\n</crew-role>\n")
                self.assertIn(f"read it whole from {CREW}/{role}.md", line)
                self.assertIn("## " + re.search(r'"([^"]+)" section', line)[1], body.splitlines())
                self.assertEqual(AGAIN in line, role == "driver")

    def test_mission_that_cannot_follow_the_role(self):
        self.lines("set", "architect", "--mission", self.mission)
        room = 10_000 - (len(self.recovered()[1]) - 1 - len("Mission text."))
        for size, whole in ((room, True), (room + 1, False)):
            # One character outside the basic plane counts as two in Claude Code.
            self.mission.write_text("\U0001f6a2" + "x" * (size - 2))
            line, text = self.recovered()
            self.assertEqual(("xxx" in text, f"read {self.mission} whole before you act" in line), (whole, not whole))
            self.assertLessEqual(len(text.strip().encode("utf-16-le")), 20_000)
        self.mission.unlink()
        self.assertIn(f"{self.mission} cannot be read: {CREW}/mission.md says", self.recovered()[0])

    def test_antigravity_gets_one_line_with_the_same_paths(self):
        self.lines("set", "driver", "--mission", self.mission, "--dispatch", "ctx_1", session="antigravity")
        line, text = self.recovered()
        self.assertEqual(text, f"<crew-role>{line}</crew-role>\n")
        for part in (f"{CREW}/driver.md", str(self.mission), AGAIN):
            self.assertIn(part, line)
