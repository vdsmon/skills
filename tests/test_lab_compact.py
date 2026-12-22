"""Replay structured chat events without a live model or Orca profile."""

import json
import os
import re
import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from uuid import uuid4

BIN = Path(__file__).resolve().parents[1] / "bin"
sys.path.insert(0, str(BIN))
import lab_compact as lab


class Replay(unittest.TestCase):
    def setUp(self):
        root = TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.root = Path(root.name).resolve()
        self.session, self.tid = str(uuid4()), str(uuid4())
        env = patch.dict(os.environ, {
            "ORCA_AGENT_SESSION_ID": self.session, "CODEX_THREAD_ID": self.tid,
            "CREW_HOME": str(self.root), "ORCA_STRUCTURED_SESSION": "1",
            "ORCA_CLI_COMMAND": "/bin/false", "ORCA_PROVIDER_TREE": "local",
            "PYTHONDONTWRITEBYTECODE": "1",
        })
        env.start()
        self.addCleanup(env.stop)
        self.notebook = self.root / "notebook.md"
        self.notebook.touch()
        self.rpc, self.messages = [], []
        self.audit = lab.Audit(self.rpc.append)
        self.audit.schedule = self.schedule
        self.start()

    def schedule(self, stage, text):
        self.audit.stage = stage
        self.messages.append((stage, text))

    def bind(self, book=None):
        return subprocess.run([BIN / "crew", "role", "set", "--agent", "codex", "--notebook",
                        book or self.notebook], check=True, capture_output=True, text=True).stdout

    def send(self, method, **params):
        self.audit.incoming({"method": method, "params": {"threadId": self.tid, **params}})

    def event(self, method, **params):
        self.audit.outgoing({"method": method, "params": {"threadId": self.tid, "turnId": "a", **params}})

    def item(self, kind, **params):
        self.event("item/completed", item={"type": kind, **params})

    def start(self):
        self.send("turn/start")
        self.event("turn/started", turn={"id": "a"})
        self.item("userMessage", content=[])

    def usage(self, used):
        self.event("thread/tokenUsage/updated", tokenUsage={
            "modelContextWindow": 258400, "last": {"totalTokens": used}
        })

    def request(self):
        self.bind()
        self.usage(232559)
        self.assertFalse(self.messages)
        self.usage(232560)
        self.usage(240000)
        self.assertEqual([s for s, _ in self.messages], ["audit"])
        self.assertIn(str(self.notebook), self.messages[0][1])
        notice = [{"text": self.audit.notice}]
        self.send("turn/steer", input=notice)
        self.item("userMessage", content=notice)

    def finish(self, marker="READY", save=True, status="completed"):
        if save:
            self.audit.path.write_text("Resume from the verified decision in the notebook.")
        self.item("agentMessage", text=f"AUDIT-{marker}-{self.audit.ticket}", phase="final_answer")
        self.event("turn/completed", turn={"id": "a", "status": status})

    def compact(self, retained, marker="READY"):
        self.request()
        self.finish(marker)
        self.assertEqual(len(self.rpc), 1)
        self.assertEqual(json.loads(self.rpc[0])["params"]["threadId"], self.tid)
        self.assertEqual(self.audit.stage, "pending")
        self.assertFalse(self.audit.consume_reply({"id": "unrelated", "result": {}}))
        self.assertTrue(self.audit.consume_reply({"id": self.audit.rpc, "result": {}}))
        self.assertEqual(self.audit.stage, "compact")
        self.event("turn/started", turn={"id": "c"})
        self.event("thread/tokenUsage/updated", turnId="c", tokenUsage={"last": {
            "totalTokens": retained, "inputTokens": 0, "outputTokens": 0}})
        self.event("item/completed", turnId="c", item={"type": "contextCompaction"})
        self.event("turn/completed", turn={"id": "c", "status": "completed"})
        self.assertIn(str(self.audit.path), self.messages[-1][1])

    def test_unmarked_or_role_only(self):
        self.usage(244000)
        self.select()
        self.usage(244000)
        self.assertFalse(self.messages)
        self.assertFalse(lab.state().exists())

    def test_other_session_or_workspace(self):
        self.bind()
        self.assertIsNone(lab.current(str(uuid4()), self.tid))
        with patch.object(Path, "cwd", return_value=self.root):
            self.usage(245000)
        self.assertFalse(self.messages)

    def test_successor_and_separate_question(self):
        self.request()
        other = self.root / "another" / "notebook.md"
        other.parent.mkdir()
        other.touch()
        with patch.dict(os.environ, CODEX_THREAD_ID=str(uuid4()), ORCA_AGENT_SESSION_ID=str(uuid4())):
            self.bind(other)
            self.assertTrue(self.audit.bound())
            self.bind()
        self.finish()
        self.assertFalse(self.rpc)
        self.assertFalse(self.audit.bound())

    def test_no_checkpoint(self):
        self.request()
        self.finish(save=False)
        self.assertFalse(self.rpc)

    def test_wrong_marker(self):
        self.request()
        self.finish("OTHER")
        self.assertFalse(self.rpc)

    def test_rpc_rejected(self):
        self.request()
        self.finish()
        self.assertTrue(self.audit.consume_reply({"id": self.audit.rpc, "error": {"code": -1}}))
        self.assertIsNone(self.audit.stage)
        self.assertEqual(len(self.messages), 1)

    def select(self):
        subprocess.run([BIN / "crew", "role", "set", "--agent", "codex"], check=True, capture_output=True)

    def test_binding_marks_the_role_and_names_its_folder(self):
        lines = self.bind().splitlines()
        self.assertEqual(lines[0], f"Role set: architect (codex {self.tid})")
        self.assertEqual(lines[2], f"Checkpoint dir: {lab.question(self.notebook) / self.tid}")
        self.assertEqual(len(lines), 3)
        self.assertEqual(lab.roles.read("codex", self.tid)[0], "architect")

    def test_plain_role_discards_authority(self):
        self.request()
        self.select()
        self.assertFalse(self.audit.bound())
        self.assertIsNone(lab.current(self.session, self.tid))
        self.bind()
        self.finish()
        self.assertFalse(self.rpc)
        self.assertTrue(self.audit.bound())

    def test_invalid_binding_preserves_role(self):
        self.select()
        with self.assertRaises(subprocess.CalledProcessError):
            self.bind(self.root / "missing")
        self.assertEqual(lab.roles.read("codex", self.tid), ("architect", ""))

    def test_interrupt(self):
        self.request()
        self.send("turn/interrupt")
        self.finish()
        self.assertFalse(self.rpc)

    def test_other_input(self):
        self.request()
        self.send("turn/steer", input=[{"text": "stop"}])
        self.finish()
        self.assertFalse(self.rpc)

    def test_disabled(self):
        self.request()
        (lab.state() / "disabled").touch()
        self.finish()
        self.assertFalse(self.rpc)

    def test_native_compaction(self):
        self.request()
        self.item("contextCompaction")
        self.finish()
        self.assertFalse(self.rpc)
        self.assertEqual(len(self.messages), 1)

    def test_defer_final(self):
        self.bind()
        self.item("agentMessage", phase="final_answer", text="done")
        self.usage(244000)
        self.assertFalse(self.messages)
        self.start()
        self.assertEqual(self.messages[0][0], "audit")

    def test_rearm(self):
        self.compact(40000)
        self.assertEqual(self.messages[-1][0], "resume")
        self.start()
        self.usage(49000)
        self.usage(235000)
        self.assertEqual([s for s, _ in self.messages], ["audit", "resume", "audit"])

    def test_handoff_model(self):
        with patch.dict(os.environ, CODEX_HOME=str(self.root), LAB_HANDOFF_MODEL="", LAB_HANDOFF_EFFORT=""):
            self.assertEqual(lab.handoff_options(), [])
            for efforts, options in ((["high", "max", "ultra"], ["--effort", "max"]), (["high"], ["--effort", "high"]), ([], [])):
                (self.root / "models_cache.json").write_text(json.dumps({"models": [
                    {"slug": "gpt-8-astra", "visibility": "list",
                     "supported_reasoning_levels": [{"effort": effort} for effort in efforts]},
                    {"slug": "gpt-9-astra", "visibility": "hide"},
                ]}))
                self.assertEqual(lab.handoff_options(), ["--model", "gpt-8-astra", *options])
                with patch.dict(os.environ, LAB_HANDOFF_MODEL="gpt-8-astra"):
                    self.assertEqual(lab.handoff_options(), ["--model", "gpt-8-astra", *options])
                with patch.dict(os.environ, LAB_HANDOFF_EFFORT="low"):
                    self.assertEqual(lab.handoff_options(), ["--model", "gpt-8-astra", "--effort", "low"])
            with patch.dict(os.environ, LAB_HANDOFF_MODEL="custom"):
                self.assertEqual(lab.handoff_options(), ["--model", "custom", "--effort", "max"])
                with patch.dict(os.environ, LAB_HANDOFF_EFFORT="high"):
                    self.assertEqual(lab.handoff_options(), ["--model", "custom", "--effort", "high"])

    def test_handoff_cancelled_while_models_are_listed(self):
        launched = self.root / "launched"
        orca = self.root / "orca"
        orca.write_text(f'#!/bin/sh\necho "$@" >> "{launched}"\n')
        orca.chmod(0o700)
        self.compact(40001)
        stage, text = self.messages[-1]
        ticket = self.audit.ticket

        def interrupted(event):
            def options():
                event()
                return []
            return options

        with patch.dict(os.environ, ORCA_CLI_COMMAND=str(orca)):
            for event in (lambda: self.send("turn/start"), lambda: self.send("turn/interrupt"), self.select):
                self.audit.stage, self.audit.ticket = stage, ticket
                with patch.object(lab, "handoff_options", interrupted(event)):
                    self.audit.send(text, stage, ticket)
                self.assertFalse(launched.exists())
            self.bind()
            self.audit.attach()
            self.audit.stage, self.audit.ticket = stage, ticket
            with patch.object(lab, "handoff_options", list):
                self.audit.send(text, stage, ticket)
        self.assertIn("agent launch --agent codex", launched.read_text())

    def test_successor(self):
        self.compact(40001)
        self.assertEqual(self.messages[-1][0], "handoff")
        self.assertIn(str(lab.skill_dir() / "SKILL.md"), self.messages[-1][1])

    def test_notice_points_at_a_section_of_the_skill(self):
        self.request()
        heading, path = re.search(r"and the (.+?) section in (\S+\.md)", self.audit.notice).groups()
        self.assertEqual(Path(path).parents[1], lab.skill_dir())
        if not lab.skill_dir().is_dir():
            self.skipTest("the architect skill is not in this checkout")
        self.assertIn("## " + heading, Path(path).read_text().splitlines())
        self.assertTrue((lab.skill_dir() / "SKILL.md").is_file())

    def test_tied_work(self):
        self.compact(47000, "LOCAL")
        self.assertEqual(self.messages[-1][0], "resume")
        self.assertIn("47000", self.messages[-1][1])

    def test_stock_arguments_and_stdio(self):
        exe = self.root / "codex"
        exe.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\ncat\n')
        exe.chmod(0o700)
        data = b'{"method":"turn/start","params":{}}\ninvalid\n'
        with patch.dict(os.environ, PATH=str(self.root) + os.pathsep + os.environ["PATH"]):
            for args in (["app-server", "--stdio"], ["--version"]):
                proc = subprocess.run([BIN / "lab-codex", *args], input=data, capture_output=True,
                                      check=True, timeout=8)
                self.assertEqual(proc.stdout, ("\n".join(args) + "\n").encode() + data)
        self.assertFalse(lab.state().exists())


if __name__ == "__main__":
    unittest.main()
