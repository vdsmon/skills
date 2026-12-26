import os
import signal
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

CREW = Path(__file__).resolve().parents[1] / "bin/crew"


class Jobs(unittest.TestCase):
    def setUp(self):
        self.tmp = self.enterContext(TemporaryDirectory())
        self.env = {**os.environ, "TMPDIR": self.tmp, "PATH": f"{self.tmp}:{os.environ['PATH']}"}

    def start(self, script):
        command = [CREW, "job", "start", "/bin/sh", "-c", script]
        return Path(subprocess.check_output(command, env=self.env, text=True).strip())

    def ends_with_7(self, folder):
        watch = subprocess.run([CREW, "job", "wait", folder], capture_output=True, text=True, timeout=30)
        self.assertEqual((watch.returncode, watch.stdout), (7, "crew job: ended with exit status 7\n"))

    def test_compound_command(self):
        folder = self.start("echo one && exit 7")
        self.ends_with_7(folder)
        self.assertEqual((folder / "log").read_text(), "one\n")

    def test_watch_before_the_job_is_up(self):
        slow = Path(self.tmp, "sh")
        slow.write_text('#!/bin/sh\nsleep 1\nexec /bin/sh "$@"\n')
        slow.chmod(0o755)
        self.ends_with_7(self.start("exit 7"))

    def test_kill_of_the_starting_group(self):
        script = f"'{CREW}' job start sh -c 'sleep 2; exit 7'; sleep 60"
        with subprocess.Popen(script, shell=True, env=self.env, stdout=subprocess.PIPE, start_new_session=True) as caller:
            folder = caller.stdout.readline().strip()
            os.killpg(caller.pid, signal.SIGKILL)
        self.ends_with_7(folder)

    def test_stall_leaves_job(self):
        held = Path(self.tmp, "on")
        held.touch()
        folder = self.start(f"for i in 1 2 3 4 5; do echo $i; sleep 1; done; while [ -e '{held}' ]; do sleep 1; done; exit 7")
        watch = subprocess.run([CREW, "job", "wait", folder, "--stall", "0.04"], capture_output=True, text=True, timeout=30)
        self.assertEqual((watch.returncode, watch.stdout, (folder / "log").read_text()), (75, "", "1\n2\n3\n4\n5\n"))
        self.assertIn("stalled: still running", watch.stderr)
        held.unlink()
        self.ends_with_7(folder)
