"""Offline checks of the Coordinator's role: what role.py records and refuses, and what a session gets back."""

import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

SKILL = Path(__file__).resolve().parents[1] / ".agents/skills/coordination"
AGAIN = "`orca orchestration brief --dispatch ctx_1` prints your assignment"
VICTOR, CALLER = "you answer to Victor.", "you answer to whoever delegated it."


class Role(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(TemporaryDirectory())).resolve()
        self.home = self.root / "home"
        self.roles = self.home / ".agents/state/roles"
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
        self.env |= {"HOME": str(self.home), "ORCA_CLI_COMMAND": str(orca), "PYTHONDONTWRITEBYTECODE": "1"}

    def role(self, *args, session="claude", skill=SKILL, **env):
        return subprocess.run([skill / "scripts/role.py", *args, "--session", session, "s1"], text=True, cwd=self.root,
                              env=self.env | env, capture_output=True)

    def lines(self, *args, **options):
        done = self.role(*args, **options)
        self.assertEqual((done.returncode, done.stderr), (0, ""))
        return done.stdout.splitlines()

    def restore(self, code=0):
        """What the hooks run, with the interpreter and the isolation they use."""
        done = subprocess.run(["python3", "-IB", SKILL / "scripts/role.py", "restore", "s1"], text=True, env=self.env,
                              capture_output=True)
        self.assertEqual((done.returncode, done.stderr), (code, ""))
        return done.stdout

    def recovered(self):
        """The one line and the text the hooks get."""
        _, line, text = self.restore().split("\n", 2)
        return line, text

    def test_record(self):
        guide, mission = f"Guide: {SKILL}/coordinator.md", f"Mission: {self.mission}"
        for harness, host in (("claude", "claude-code"), ("codex", "codex"), ("antigravity", "antigravity")):
            with self.subTest(harness=harness):
                self.assertEqual(self.lines("set", "--mission", "mission.md", session=harness), [
                    f"Role set: coordinator ({harness} s1)", guide, mission, f"Host guide: {SKILL}/hosts/{host}.md"])
                self.assertTrue((SKILL / f"hosts/{host}.md").is_file())
        marker = self.roles / "claude-s1"
        self.assertEqual(marker.read_text(), f"coordinator\nmission {self.mission}\nguide {SKILL}/coordinator.md\n")
        self.assertEqual([path.stat().st_mode & 0o777 for path in (marker, self.roles)], [0o600, 0o700])
        active = ["Role active: coordinator (claude s1)", guide]
        self.assertEqual(self.lines("status"), [*active, mission])
        self.mission.unlink()
        self.assertEqual(self.lines("status"), [*active, f"{mission} (missing)"])
        self.lines("clear")
        self.assertEqual(self.lines("status"), ["Role not set (claude s1)"])

    def test_marker_that_is_no_role(self):
        """Without a mission it would bring back a role that nothing ends."""
        mission = self.mission.rename(self.root / "a real path keeps its last space ")
        self.lines("set", "--mission", mission)
        self.assertIn(f"Your mission, {mission}:\n\nMission text.\n", self.recovered()[1])
        for left in ("coordinator\n", "coordinator\nmission \n", "coordinator\nmission   \n", f"worker\nmission {mission}\n", ""):
            with self.subTest(left):
                (self.roles / "claude-s1").write_text(left)
                self.assertEqual(self.lines("status"), ["Role not set (claude s1)"])
                self.assertEqual(self.restore(code=1), "")

    def test_delegated_record_and_refusals(self):
        part = ("set", "--mission", "mission.md", "--dispatch")
        for args, session, reason in (
            ((*part, "ctx_2"), "mine", "ctx_2 is at depth 2"),
            ((*part, "ctx_1"), "other", "belongs to Orca session mine"),
            ((*part, "ctx_gone"), "mine", "ctx_gone not found"),
            ((*part, ""), "mine", "Orca did not show dispatch"),
            (("set",), "mine", "required: --mission"),
            (("set", "--mission", "nowhere.md"), "mine", f"no mission file at {self.root}/nowhere.md"),
        ):
            with self.subTest(reason):
                done = self.role(*args, ORCA_AGENT_SESSION_ID=session)
                self.assertEqual((done.returncode, done.stdout), (2, ""))
                self.assertIn(reason, done.stderr)
                self.assertFalse(self.home.exists())
        held = [f"Guide: {SKILL}/coordinator.md", f"Mission: {self.mission}", "Dispatch: ctx_1"]
        self.assertEqual(self.lines(*part, "ctx_1", ORCA_AGENT_SESSION_ID="mine")[1:4], held)
        self.assertEqual(self.lines("status")[1:], held)

    def test_generic_agent_takes_the_role_without_a_marker(self):
        """OpenCode and other hosts without role hooks."""
        out = subprocess.check_output([SKILL / "scripts/role.py", "set", "--mission", self.mission, "--agent", "generic"],
                                      text=True, env=self.env)
        self.assertEqual(out.splitlines(), [
            "Role set: coordinator (generic)",
            f"Guide: {SKILL}/coordinator.md",
            f"Mission: {self.mission}",
            "Host guide: none (no host hooks installed; keep state in artifacts on disk)",
        ])
        self.assertFalse(self.home.exists())

    def test_recovered_role_is_whole_and_resumable(self):
        guide = (SKILL / "coordinator.md").read_text().strip()
        # As long as the brief of a delegated part may get.
        brief = ("Every limit counts. " * 275).strip()
        self.assertGreaterEqual(len(brief) + 1, 5_500)
        for mission, dispatch, caller, other in (("Mission text.", (), VICTOR, CALLER),
                                                 (brief, ("--dispatch", "ctx_1"), CALLER, VICTOR)):
            with self.subTest(caller):
                self.mission.write_text(mission + "\n")
                self.lines("set", "--mission", self.mission, *dispatch)
                line, text = self.recovered()
                self.assertEqual(text, f"<session-role>\n{line}\n\n{guide}\n\nYour mission, {self.mission}:\n\n{mission}\n</session-role>\n")
                self.assertIn(caller, line)
                self.assertNotIn(other, line)
                self.assertIn(f"read it whole from {SKILL}/coordinator.md", line)
                self.assertIn("No guide or summary grants a permission.", line)
                self.assertIn("## " + re.search(r'"([^"]+)" section', line)[1], guide.splitlines())
                self.assertEqual(AGAIN in line, bool(dispatch))

    def test_mission_that_cannot_follow_the_guide(self):
        self.lines("set", "--mission", self.mission)
        room = 10_000 - (len(self.recovered()[1]) - 1 - len("Mission text."))
        for size, whole in ((room, True), (room + 1, False)):
            # One character outside the basic plane counts as two in Claude Code.
            self.mission.write_text("\U0001f6a2" + "x" * (size - 2))
            line, text = self.recovered()
            self.assertEqual(("xxx" in text, f"read {self.mission} whole before you act" in line), (whole, not whole))
            self.assertLessEqual(len(text.strip().encode("utf-16-le")), 20_000)
        self.mission.unlink()
        self.assertIn(f"{self.mission} cannot be read: {SKILL}/mission.md says", self.recovered()[0])
        self.lines("clear")
        self.mission.touch()
        self.lines("set", "--mission", self.mission, "--dispatch", "ctx_1")
        self.mission.unlink()
        self.assertIn(f"{self.mission} cannot be read: ask whoever delegated this part", self.recovered()[0])

    def test_antigravity_gets_one_line_with_the_same_paths(self):
        for dispatch, parts in (((), (VICTOR,)), (("--dispatch", "ctx_1"), (CALLER, AGAIN))):
            self.lines("set", "--mission", self.mission, *dispatch, session="antigravity")
            line, text = self.recovered()
            self.assertEqual(text, f"<session-role>{line}</session-role>\n")
            for part in (f"{SKILL}/coordinator.md", str(self.mission), "No guide or summary grants a permission.", *parts):
                self.assertIn(part, line)

    def test_guide_of_the_copy_that_set_the_role(self):
        """A session that edits this skill in a worktree gets its own draft back, until the worktree is gone."""
        draft = self.root / "worktree/coordination"
        shutil.copytree(SKILL, draft)
        (draft / "coordinator.md").write_text("The draft.\n")
        for session in ("claude", "antigravity"):
            with self.subTest(session):
                self.assertIn(f"Guide: {draft}/coordinator.md", self.lines("set", "--mission", self.mission, skill=draft, session=session))
                self.assertIn(f"Guide: {draft}/coordinator.md", self.lines("status", session=session))
                line, text = self.recovered()
                self.assertIn(f"{draft}/coordinator.md", line)
                self.assertEqual("\n\nThe draft.\n\n" in text, session == "claude")
                gone = draft.rename(self.root / "gone")
                line, text = self.recovered()
                self.assertIn(f"{SKILL}/coordinator.md", line)
                self.assertNotIn(str(draft), text)
                self.assertEqual((SKILL / "coordinator.md").read_text().strip() in text, session == "claude")
                gone.rename(draft)
                self.lines("clear", session=session)


if __name__ == "__main__":
    unittest.main()
