import os
import signal
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

JOB = Path(__file__).resolve().parents[1] / ".agents/skills/coordination/scripts/job.py"


class Jobs(unittest.TestCase):
    def setUp(self):
        self.tmp = self.enterContext(TemporaryDirectory())
        self.env = {**os.environ, "HOME": self.tmp, "PATH": f"{self.tmp}:{os.environ['PATH']}"}

    def start(self, script):
        command = [JOB, "start", "/bin/sh", "-c", script]
        return Path(subprocess.check_output(command, env=self.env, text=True).strip())

    def ends_with_7(self, folder):
        watch = subprocess.run([JOB, "wait", folder], capture_output=True, text=True, timeout=30)
        self.assertEqual((watch.returncode, watch.stdout), (7, "job.py: ended with exit status 7\n"))

    def test_compound_command(self):
        folder = self.start("echo one && exit 7")
        self.ends_with_7(folder)
        self.assertEqual((folder / "log").read_text(), "one\n")
        self.assertEqual(folder.parent, Path(self.tmp, ".agents/state/jobs"))
        # A job that started elsewhere can still be watched.
        self.ends_with_7(folder.rename(Path(self.tmp, "elsewhere")))

    def test_watch_before_the_job_is_up(self):
        slow = Path(self.tmp, "sh")
        slow.write_text('#!/bin/sh\nsleep 1\nexec /bin/sh "$@"\n')
        slow.chmod(0o755)
        self.ends_with_7(self.start("exit 7"))

    def test_kill_of_the_starting_group(self):
        script = f"'{JOB}' start sh -c 'sleep 2; exit 7'; sleep 60"
        with subprocess.Popen(script, shell=True, env=self.env, stdout=subprocess.PIPE, start_new_session=True) as caller:
            folder = caller.stdout.readline().strip()
            os.killpg(caller.pid, signal.SIGKILL)
        self.ends_with_7(folder)

    def test_stall_leaves_job(self):
        held = Path(self.tmp, "on")
        held.touch()
        folder = self.start(f"for i in 1 2 3 4 5; do echo $i; sleep 1; done; while [ -e '{held}' ]; do sleep 1; done; exit 7")
        watch = subprocess.run([JOB, "wait", folder, "--stall", "0.04"], capture_output=True, text=True, timeout=30)
        self.assertEqual((watch.returncode, watch.stdout, (folder / "log").read_text()), (75, "", "1\n2\n3\n4\n5\n"))
        self.assertIn("stalled: still running", watch.stderr)
        held.unlink()
        self.ends_with_7(folder)
