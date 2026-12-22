"""Read small Antigravity transcripts through the command the hook runs."""

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

SCRIPT = Path(__file__).resolve().parents[1] / "bin/context_health.py"
ADVICE = "Consider a clean handoff to a fresh Architect at a good milestone."
COMPACTED = "CHECKPOINT"


class ContextHealth(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "transcript.jsonl"

    def write(self, *steps, path=None):
        rows = [{"type": COMPACTED} if step == COMPACTED else
                {"type": "PLANNER_RESPONSE", "input_tokens": 1000, "cache_read_tokens": step - 1000} for step in steps]
        (path or self.path).write_text("".join(json.dumps(row) + "\n" for row in rows))

    def check(self, path=None, **limits):
        env = {name: value for name, value in os.environ.items() if not name.startswith("CREW_")}
        proc = subprocess.run([sys.executable, "-IB", SCRIPT, path or self.path], env=dict(env, **limits),
                              capture_output=True, text=True)
        self.assertEqual((proc.returncode, proc.stderr), (0, ""))
        return proc.stdout.strip()

    def test_latest_call_counts_cached_tokens(self):
        self.write(450_000, 399_999)
        self.assertEqual(self.check(), "")
        self.write(30_000, 400_000)
        self.assertEqual(self.check(), f"Context check: ~400k tokens. {ADVICE}")

    def test_high_floor_after_a_compaction(self):
        self.write(300_000, COMPACTED, 50_000, 60_000, COMPACTED, 125_000, 180_000)
        self.assertEqual(self.check(), "Context check: ~180k tokens (2 compactions, "
                                       f"post-compaction floor ~125k). {ADVICE}")
        self.write(300_000, COMPACTED, 125_000, COMPACTED, 50_000, 180_000)
        self.assertEqual(self.check(), "")

    def test_counts_from_before_a_compaction_do_not_warn_after_it(self):
        """The hook runs before the first model call that follows a compaction."""
        self.write(500_000, COMPACTED)
        self.assertEqual(self.check(), "")

    def test_limits_from_the_environment(self):
        self.write(5_000, COMPACTED, 2_000)
        self.assertIn("~2k tokens (1 compactions", self.check(CREW_CONTEXT_WARN_TOKENS="2000"))
        self.assertIn("floor ~2k", self.check(CREW_FLOOR_WARN_TOKENS="2000"))
        self.assertEqual(self.check(CREW_CONTEXT_WARN_TOKENS="many"), "")

    def test_prefers_the_lean_sibling(self):
        full = self.path.with_name("transcript_full.jsonl")
        self.write(500_000, path=full)
        self.assertIn("~500k", self.check(full))
        self.write(10_000)
        self.assertEqual(self.check(full), "")

    def test_unreadable_input_is_silent(self):
        self.assertEqual(self.check(self.path.with_name("missing")), "")
        self.assertEqual(self.check(self.path.parent), "")
        self.write(500_000)
        with self.path.open("ab") as f:
            f.write(b'\n["PLANNER_RESPONSE"]\n{"type": "PLANNER_RESPONSE", "input_tokens": "x"}\n{"type": "CHECKPOINT\xff\n')
        self.assertIn("~500k", self.check())


if __name__ == "__main__":
    unittest.main()
